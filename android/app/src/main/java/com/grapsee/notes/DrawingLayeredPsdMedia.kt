package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.Base64
import kotlin.math.roundToInt

/** Real platform image bridge for independent PSD layers. Both methods run
 * on the caller's IO dispatcher; they never alter a live drawing or a file. */
internal object DrawingLayeredPsdMedia {
    private const val GROUP_SEPARATOR=" / "
    private fun fail(message:String):Nothing=throw IOException(message)
    private fun raster(bitmap:Bitmap):DrawingRgbaRaster{
        val w=bitmap.width;val h=bitmap.height
        val pixels=IntArray(w*h);bitmap.getPixels(pixels,0,w,0,0,w,h)
        val rgba=ByteArray(pixels.size*4)
        for(i in pixels.indices){val p=pixels[i];rgba[i*4]=Color.red(p).toByte();rgba[i*4+1]=Color.green(p).toByte();rgba[i*4+2]=Color.blue(p).toByte();rgba[i*4+3]=Color.alpha(p).toByte()}
        return DrawingRgbaRaster(w,h,rgba)
    }
    private fun png(r:DrawingRgbaRaster):String{
        require(r.isValid)
        val pixels=IntArray(r.width*r.height){i->
            val j=i*4;Color.argb(r.rgba[j+3].toInt() and 255,r.rgba[j].toInt() and 255,r.rgba[j+1].toInt() and 255,r.rgba[j+2].toInt() and 255)
        }
        val bitmap=Bitmap.createBitmap(pixels,r.width,r.height,Bitmap.Config.ARGB_8888)
        try{
            val raw=ByteArrayOutputStream().use{buf->if(!bitmap.compress(Bitmap.CompressFormat.PNG,100,buf))fail("Unable to encode PSD layer.");buf.toByteArray()}
            if(raw.size>2*1024*1024)fail("A PSD layer exceeds the 2 MB editable-image budget; reduce that layer's resolution without changing the original file.")
            return Base64.getEncoder().encodeToString(raw)
        }finally{bitmap.recycle()}
    }
    private fun maskPng(mask:DrawingPsdMask,w:Int,h:Int):String{
        val rgba=ByteArray(w*h*4){i->if(i%4==3)mask.outside.toByte()else 255.toByte()}
        for(y in 0 until mask.height)for(x in 0 until mask.width)rgba[((y+mask.top)*w+x+mask.left)*4+3]=mask.values[y*mask.width+x]
        return png(DrawingRgbaRaster(w,h,rgba))
    }
    fun decode(bytes:ByteArray,title:String="Imported PSD"):DrawingDocument{
        val doc=DrawingLayeredPsdCodec.decode(bytes);val w=doc.width;val h=doc.height
        if(w<64||h<64)fail("PSD canvas is smaller than the editable drawing's 64-pixel minimum.")
        // PSD pass-through groups with only normal children can be represented by native isolated normal folders.
        // Other pass-through groups retain their legacy editable path without changing composite semantics.
        val actualFolders=doc.layers.filter{it.groups.isNotEmpty()}.all{it.blendMode=="normal"&&it.groups.size<=8&&it.groups.none{n->n.contains('/')}}
        val folders=linkedMapOf<List<String>,AdvancedLayerFolder>()
        fun folder(path:List<String>,order:Int):String?{
            if(!actualFolders||path.isEmpty())return null
            val parent=folder(path.dropLast(1),order)
            return folders.getOrPut(path){AdvancedLayerFolder(name=path.last(),parentId=parent,order=order)}.id
        }
        val layers=doc.layers.mapIndexed{index,l->
            val group=l.groups.joinToString(GROUP_SEPARATOR)
            if(group.length>120||l.groups.any{GROUP_SEPARATOR in it})fail("PSD group path exceeds the editable group-name budget.")
            val objects=l.raster?.let{r->listOf(DrawingObject(kind="image",toolId="import.image",
                points=listOf(DrawingPoint(l.left.toDouble()/w,l.top.toDouble()/h),DrawingPoint((l.left+r.width).toDouble()/w,(l.top+r.height).toDouble()/h)),imageBase64=png(r)))}
                ?:emptyList()
            DrawingLayer(name=l.name,visible=l.visible,locked=l.locked,opacity=l.opacity/255.0,
                blendMode=l.blendMode,objects=objects,group=group,rasterMaskBase64=l.mask?.let{maskPng(it,w,h)},folderId=folder(l.groups,index),clippingMask=l.clipping.takeIf{it},alphaLock=l.alphaLock.takeIf{it})
        }
        val active=layers.lastOrNull{it.visible&&!it.locked} ?: layers.last()
        val frame=DrawingFrame(layers=layers,layerFolders=folders.values.toList().takeIf{it.isNotEmpty()})
        val result=DrawingDocument(title=title.trim().take(240).ifBlank{"Imported PSD"},width=w,height=h,
            frames=listOf(frame),activeFrameId=frame.id,activeLayerId=active.id,paperTexture=false,transparentPaper=true)
        if(!result.isValid())fail("PSD layers exceed this editable project's lossless storage budget. Reduce image sizes/layers and try again.")
        // Actual local serialization limit checked before returning a candidate.
        DrawingDocumentCodec.encode(result)
        return result
    }
    private fun cropped(r:DrawingRgbaRaster):Triple<Int,Int,DrawingRgbaRaster?>{
        var l=r.width;var t=r.height;var right=-1;var bottom=-1
        for(y in 0 until r.height)for(x in 0 until r.width){if((r.rgba[(y*r.width+x)*4+3].toInt() and 255)>0){
            l=minOf(l,x);t=minOf(t,y);right=maxOf(right,x);bottom=maxOf(bottom,y)
        }}
        if(right<0)return Triple(0,0,null)
        val w=right-l+1;val h=bottom-t+1
        val data=ByteArray(w*h*4)
        for(y in 0 until h)r.rgba.copyInto(data,y*w*4,((t+y)*r.width+l)*4,((t+y)*r.width+l+w)*4)
        return Triple(l,t,DrawingRgbaRaster(w,h,data))
    }
    private fun exportMask(layer:DrawingLayer,w:Int,h:Int):DrawingPsdMask?{
        if(layer.mask.isEmpty()&&layer.rasterMaskBase64==null)return null
        val alpha=ByteArray(w*h){255.toByte()}
        layer.rasterMaskBase64?.let{encoded->
            val raw=Base64.getDecoder().decode(encoded)
            val bitmap=BitmapFactory.decodeByteArray(raw,0,raw.size)?:fail("The saved layer mask could not be read.")
            try{
                // Stored region masks may have been created at bounded preview
                // resolution. Match the live renderer's filtered canvas-space
                // scaling instead of rejecting or silently flattening them.
                val scaled=if(bitmap.width==w&&bitmap.height==h)bitmap else Bitmap.createScaledBitmap(bitmap,w,h,true)
                try{val p=IntArray(w*h);scaled.getPixels(p,0,w,0,0,w,h)
                    for(i in p.indices)alpha[i]=Color.alpha(p[i]).toByte()
                }finally{if(scaled!==bitmap)scaled.recycle()}
            }finally{bitmap.recycle()}
        }
        if(layer.mask.isNotEmpty()){
            val bitmap=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
            try{
                val path=Path();layer.mask.forEachIndexed{i,v->if(i==0)path.moveTo((v.x*w).toFloat(),(v.y*h).toFloat())else path.lineTo((v.x*w).toFloat(),(v.y*h).toFloat())};path.close()
                Canvas(bitmap).drawPath(path,Paint(Paint.ANTI_ALIAS_FLAG).apply{color=Color.WHITE;style=Paint.Style.FILL})
                val p=IntArray(w*h);bitmap.getPixels(p,0,w,0,0,w,h)
                for(i in p.indices)alpha[i]=((Color.alpha(p[i])*(alpha[i].toInt() and 255)+127)/255).toByte()
            }finally{bitmap.recycle()}
        }
        return DrawingPsdMask(0,0,w,h,alpha,255)
    }
    fun encode(document:DrawingDocument):ByteArray{
        if(!document.isValid())fail("The drawing is invalid.")
        val w=document.width;val h=document.height
        if(w>DrawingLayeredPsdCodec.MAX_SIDE||h>DrawingLayeredPsdCodec.MAX_SIDE)fail("Layered PSD export is limited to 2048 pixels per side; no hidden resizing.")
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty()
        if(frame.layers.any{it.alphaLock==true&&it.locked})fail("PSD full lock already includes alpha protection; export GDRAW to preserve both independent controls.")
        if(folders.any{!it.visible||it.locked||it.opacity!=1.0||it.blendMode!="normal"||it.name.contains(GROUP_SEPARATOR)})fail("This editable PSD subset cannot preserve non-neutral folder attributes. Export flattened PSD or GDRAW.")
        if(folders.groupBy{it.parentId to it.name}.values.any{it.size>1}||folders.any{f->frame.layers.none{f.id in AdvancedLayerTree.ancestors(it.folderId,folders).map{a->a.id}}})fail("PSD path representation cannot preserve empty or identically named sibling folders. Use GDRAW.")
        if(frame.layers.any{it.folderId!=null&&it.blendMode!="normal"})fail("This editable PSD subset cannot preserve isolated folder blending. Export flattened PSD or GDRAW.")
        val ordered=DrawingLayeredPsdCodec.validatedSourceLayers(document)
        if(ordered.size+(if(document.transparentPaper==true)0 else 1)>24)fail("Editable PSD supports 24 layers including opaque canvas paper.")
        val layers=ArrayList<DrawingPsdLayer>();var budget=0L
        if(document.transparentPaper!=true){
            val blank=DrawingLayer(name="Canvas paper");val frame=DrawingFrame(layers=listOf(blank))
            val paper=document.copy(frames=listOf(frame),activeFrameId=frame.id,activeLayerId=blank.id,onionSkin=false,transparentPaper=false,advancedAnimationState=null)
            val bitmap=DrawingRaster.render(paper,maxDimension=DrawingLayeredPsdCodec.MAX_SIDE)
            try{layers.add(DrawingPsdLayer("Canvas paper",raster=raster(bitmap),locked=true));budget+=w.toLong()*h}finally{bitmap.recycle()}
        }
        for(l in ordered){
            val bitmap=DrawingRaster.renderLayerForPsd(document,l.id)
            val (left,top,pixels)=try{cropped(raster(bitmap))}finally{bitmap.recycle()}
            val mask=exportMask(l,w,h)
            budget+=(pixels?.let{it.width.toLong()*it.height}?:0)+(mask?.let{it.width.toLong()*it.height}?:0)
            if(budget>DrawingLayeredPsdCodec.MAX_PIXELS)fail("Layered PSD export exceeds the bounded pixel budget; reduce layer sizes.")
            layers.add(DrawingPsdLayer(l.name,left,top,pixels,l.visible,l.locked,(l.opacity*255).roundToInt(),l.blendMode,
                if(l.folderId!=null)AdvancedLayerTree.ancestors(l.folderId,folders).asReversed().map{it.name} else if(l.group.isBlank())emptyList()else l.group.split(GROUP_SEPARATOR),mask,l.clippingMask==true,l.alphaLock==true))
        }
        val composite=DrawingRaster.render(document,maxDimension=DrawingLayeredPsdCodec.MAX_SIDE)
        try{return DrawingLayeredPsdCodec.encode(DrawingLayeredPsd(w,h,layers,raster(composite)))}finally{composite.recycle()}
    }
}
