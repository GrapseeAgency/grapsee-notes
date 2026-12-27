package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import java.util.Base64

/** Decode one existing editable raster, run a real warp, and return its immutable result.
 * Call on a background worker; no mutation or flattening occurs here. */
object AdvancedRasterWarpMedia{
    private fun objectFor(document:DrawingDocument,id:String):DrawingObject{
        val matches=document.activeFrame.layers.flatMap{l->l.objects.filter{o->o.id==id}.map{l to it}}
        require(matches.size==1){"Select one existing editable image"}
        val (layer,obj)=matches.single()
        require(layer.visible&&!layer.locked){"Unlock and show the image's layer before warping"}
        require(obj.kind=="image"&&obj.shape!="region-cut"&&obj.imageBase64!=null&&obj.isValid()){"Select an editable raster image or lift a pixel selection first"}
        return obj
    }
    private fun bytes(obj:DrawingObject):ByteArray{
        val b=Base64.getDecoder().decode(requireNotNull(obj.imageBase64))
        require(b.size in 24..2*1024*1024){"Image source exceeds the 2 MiB editable project budget"};return b
    }
    private fun size(bytes:ByteArray):Pair<Int,Int>{
        val options=BitmapFactory.Options().apply{inJustDecodeBounds=true}
        BitmapFactory.decodeByteArray(bytes,0,bytes.size,options)
        val w=options.outWidth;val h=options.outHeight
        require(w in 1..2048&&h in 1..2048){"Raster warp supports images up to 2048 px per side; use a smaller source"}
        return w to h
    }
    fun dimensions(document:DrawingDocument,objectId:String):Pair<Int,Int> = size(bytes(objectFor(document,objectId)))
    fun prepare(document:DrawingDocument,objectId:String,mode:String,points:List<GeometryPoint> = emptyList(),columns:Int=2,rows:Int=2,
                center:GeometryPoint?=null,delta:GeometryPoint?=null,radius:Double=24.0,strength:Double=1.0):AdvancedRasterWarpResult{
        val original=objectFor(document,objectId);val bytes=bytes(original);val(w,h)=size(bytes)
        fun inside(p:GeometryPoint)=p.valid()&&p.x in 0.0..w.toDouble()&&p.y in 0.0..h.toDouble()
        require(mode in setOf("perspective","distort","mesh","liquify")){"Unsupported raster warp mode"}
        require(points.all(::inside)){"Keep control points within the source image; the editable object retains its bounds"}
        if(mode=="liquify")require(center!=null&&inside(center)&&delta!=null){"Choose the actual liquify centre and drag"}
        val bitmap=BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{inPreferredConfig=Bitmap.Config.ARGB_8888})
            ?:throw IllegalArgumentException("Image could not be decoded")
        val pixels=IntArray(w*h)
        try{require(bitmap.width==w&&bitmap.height==h){"Image dimensions changed during decoding"};bitmap.getPixels(pixels,0,w,0,0,w,h)}finally{bitmap.recycle()}
        val result=when(mode){
            "perspective","distort"->AdvancedRasterWarp.perspective(pixels,w,h,points)
            "mesh"->AdvancedRasterWarp.mesh(pixels,w,h,columns,rows,points)
            else->AdvancedRasterWarp.liquify(pixels,w,h,center!!,delta!!,radius,strength)
        }
        require(!result.contentEquals(pixels)){"No pixel changes; adjust the warp controls first"}
        require(result.any{it ushr 24 != 0}){"Warp would erase all visible pixels; adjust the controls"}
        val out=Bitmap.createBitmap(result,w,h,Bitmap.Config.ARGB_8888)
        val png=try{ByteArrayOutputStream().use{stream->check(out.compress(Bitmap.CompressFormat.PNG,100,stream)){"PNG encoding failed"};stream.toByteArray()}}finally{out.recycle()}
        require(png.size<=2*1024*1024){"Warp output exceeds the 2 MiB editable image budget; reduce source dimensions"}
        val encoded=Base64.getEncoder().encodeToString(png)
        require(original.copy(imageBase64=encoded).isValid()){"Warp output is not a valid editable image"}
        return AdvancedRasterWarpResult(objectId,original,encoded)
    }
}
