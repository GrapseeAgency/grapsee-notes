package com.grapsee.notes

import kotlin.math.*

data class AdvancedImageOperationResult(val documentId:String,val frameId:String,val objectId:String,val original:DrawingObject,
    val pngBase64:String,val topLeft:DrawingPoint?=null,val bottomRight:DrawingPoint?=null,val cropAffine:AdvancedAffine?=null,val resetLegacyTransform:Boolean=false)
data class AdvancedPreparedImageOperation(val raster:AdvancedRasterResult,val topLeft:DrawingPoint?=null,val bottomRight:DrawingPoint?=null,
    val cropAffine:AdvancedAffine?=null,val resetLegacyTransform:Boolean=false)
object AdvancedImageOperations{
    fun sourceObject(document:DrawingDocument,id:String,operation:String):DrawingObject{
        val frame=document.activeFrame
        val matches=frame.layers.flatMap{l->l.objects.filter{it.id==id}.map{l to it}}
        require(matches.size==1){"Select one editable image or lifted pixel region."}
        val (layer,o)=matches.single()
        require(AdvancedLayerTree.visible(layer,frame)&&!AdvancedLayerTree.locked(layer,frame)&&o.objectVisible!=false){"Unlock and show the image and its layer group first."}
        require(o.kind=="image"&&o.shape!="region-cut"&&o.imageBase64!=null&&o.isValid()){"Select a valid editable image first."}
        require(layer.alphaLock!=true||operation !in setOf("crop","upscale","remove")){"Turn off Alpha Lock before changing the image geometry or alpha."}
        return o
    }
    /** Native renderer uses outer affine followed by legacy rotate/scale/shear about the image rectangle centre. */
    fun sourceAffine(document:DrawingDocument,o:DrawingObject):AdvancedAffine{
        val a=o.points.first();val b=o.points.last()
        val pivot=GeometryPoint((a.x+b.x)*document.width*.5,(a.y+b.y)*document.height*.5)
        val local=AdvancedAffine.physical(document.width,document.height,GeometryPoint(0.0,0.0),o.scaleX,o.scaleY,o.rotation,o.skewX,o.skewY,pivot)
        return (o.advancedAffine?:AdvancedAffine()).after(local).also{require(it.isValid()){"Image transform exceeds the supported affine range."}}
    }
    fun sourceMask(document:DrawingDocument,o:DrawingObject,width:Int,height:Int,selection:DrawingRasterSelection):IntArray{
        require(width in 1..2048&&height in 1..2048&&selection.isValid()){"Invalid source dimensions or raster selection."}
        val transform=sourceAffine(document,o);val a=o.points.first();val b=o.points.last()
        fun alpha(x:Int,y:Int)=if(x in 0 until selection.width&&y in 0 until selection.height) (selection.pixels[y*selection.width+x] ushr 24).toDouble() else 0.0
        return IntArray(width*height){i->
            val px=a.x+(b.x-a.x)*(i%width+.5)/width;val py=a.y+(b.y-a.y)*(i/width+.5)/height
            val q=transform.map(DrawingPoint(px,py));val sx=q.x*selection.width-.5;val sy=q.y*selection.height-.5
            if(sx< -1||sx>selection.width||sy< -1||sy>selection.height)0 else{
                val x=floor(sx).toInt();val y=floor(sy).toInt();val fx=sx-x;val fy=sy-y
                ((alpha(x,y)*(1-fx)+alpha(x+1,y)*fx)*(1-fy)+(alpha(x,y+1)*(1-fx)+alpha(x+1,y+1)*fx)*fy).roundToInt().coerceIn(0,255)
            }}
    }
    fun prepare(document:DrawingDocument,objectId:String,pixels:IntArray,width:Int,height:Int,operation:String,cropRect:GeometryRect?=null,
        selection:DrawingRasterSelection?=null,center:GeometryPoint?=null,radius:Double=24.0,strength:Double=.5):AdvancedPreparedImageOperation{
        require(width in 1..2048&&height in 1..2048&&pixels.size==width*height){"Image supports up to 2048 pixels per side."}
        require(operation in setOf("crop","upscale","restore","remove","dodge","burn")){"Unsupported image operation."}
        require(strength.isFinite()&&strength in 0.0..1.0){"Invalid adjustment strength."}
        val o=sourceObject(document,objectId,operation)
        if(operation=="crop"){
            val r=cropRect?:error("Choose a source-pixel crop rectangle.")
            require(r.x.isFinite()&&r.y.isFinite()&&r.width.isFinite()&&r.height.isFinite()&&r.x>=0&&r.y>=0&&r.width>=1&&r.height>=1&&r.x+r.width<=width&&r.y+r.height<=height){"Crop rectangle must remain inside the original image."}
            val x=floor(r.x).toInt();val y=floor(r.y).toInt();val right=ceil(r.x+r.width).toInt();val bottom=ceil(r.y+r.height).toInt();val cw=right-x;val ch=bottom-y
            require(cw<width||ch<height){"Choose a smaller crop rectangle."}
            val out=IntArray(cw*ch){i->pixels[(y+i/cw)*width+x+i%cw]};require(out.any{it ushr 24!=0}){"Crop would contain no visible pixels."}
            val a=o.points.first();val b=o.points.last()
            fun point(px:Int,py:Int)=DrawingPoint(a.x+(b.x-a.x)*px/width,a.y+(b.y-a.y)*py/height)
            val affine=sourceAffine(document,o);return AdvancedPreparedImageOperation(AdvancedRasterResult(cw,ch,out),point(x,y),point(right,bottom),affine.takeUnless{it==AdvancedAffine()},true)
        }
        if(operation=="upscale"){
            val out=AdvancedMaterialEffects.upscale2x(pixels,width,height)?:error("2× Upscale supports original images up to 1024 pixels per side.")
            return AdvancedPreparedImageOperation(out)
        }
        val mask=selection?.let{sourceMask(document,o,width,height,it)}
        if(selection!=null)require(mask!!.any{it>0}){"The raster selection does not intersect the selected image."}
        if(operation=="remove"){
            val out=AdvancedMaterialEffects.removeSelected(pixels,width,height,mask?:error("Select the actual pixels to repair first."))
                ?:error("Choose a smaller bounded repair region with surrounding source pixels.")
            require(!out.pixels.contentEquals(pixels)){"No selected pixel change."}
            return AdvancedPreparedImageOperation(out)
        }
        require(strength>0){"Increase adjustment strength first."}
        val out=pixels.copyOf()
        fun mixPixel(a:Int,b:Int,t:Double):Int{
            fun ch(sh:Int)=(((a ushr sh) and 255)+(((b ushr sh) and 255)-((a ushr sh) and 255))*t).roundToInt().coerceIn(0,255)
            return (a and 0xff000000.toInt()) or (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
        }
        if(operation=="restore"){
            require(DrawingLearnedDenoise.apply(out,width,height,strength)){"Learned Restore supports bounded image sizes."}
            if(mask!=null)for(i in out.indices)out[i]=mixPixel(pixels[i],out[i],mask[i]/255.0)
        }else{
            require(center!=null||mask!=null){"Paint a local centre or select actual pixels first."}
            if(center!=null)require(center.x.isFinite()&&center.y.isFinite()&&center.x in 0.0..width.toDouble()&&center.y in 0.0..height.toDouble()&&radius.isFinite()&&radius in 1.0..2048.0){"Choose an in-image brush centre and valid radius."}
            val target=if(operation=="dodge")0x00ffffff else 0
            for(i in out.indices){if(out[i] ushr 24==0)continue;val spatial=if(center==null)1.0 else (1-hypot(i%width+.5-center.x,i/width+.5-center.y)/radius).coerceIn(0.0,1.0).pow(2)
                val t=strength*spatial*(mask?.get(i)?.div(255.0)?:1.0)
                out[i]=mixPixel(pixels[i],target,t)}
        }
        require(!out.contentEquals(pixels)){"No actual image pixel change; adjust the region or strength."}
        return AdvancedPreparedImageOperation(AdvancedRasterResult(width,height,out))
    }
}
