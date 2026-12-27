package com.grapsee.notes
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import java.util.Base64

/** Real source pixels: native decode + bounded pure operation + checked private PNG candidate.
 * Run off-main; engine commits only when document, frame and source object still match. */
object AdvancedImageMedia{
    private fun data(document:DrawingDocument,id:String,operation:String):Pair<DrawingObject,ByteArray>{
        val o=AdvancedImageOperations.sourceObject(document,id,operation)
        val bytes=Base64.getDecoder().decode(requireNotNull(o.imageBase64));require(bytes.size in 24..2097152){"Invalid editable image source."};return o to bytes
    }
    private fun size(b:ByteArray):Pair<Int,Int>{
        val opt=BitmapFactory.Options().apply{inJustDecodeBounds=true};BitmapFactory.decodeByteArray(b,0,b.size,opt)
        require(opt.outWidth in 1..2048&&opt.outHeight in 1..2048){"Editable image operations support up to 2048 pixels per side."}
        return opt.outWidth to opt.outHeight
    }
    fun dimensions(document:DrawingDocument,objectId:String)=size(data(document,objectId,"inspect").second)
    fun prepare(document:DrawingDocument,objectId:String,operation:String,cropRect:GeometryRect?=null,selection:DrawingRasterSelection?=null,
        center:GeometryPoint?=null,radius:Double=24.0,strength:Double=.5):AdvancedImageOperationResult{
        val(o,b)=data(document,objectId,operation);val(w,h)=size(b)
        val bitmap=BitmapFactory.decodeByteArray(b,0,b.size,BitmapFactory.Options().apply{inPreferredConfig=Bitmap.Config.ARGB_8888})
            ?:error("Image could not be decoded.")
        val pixels=IntArray(w*h);try{require(bitmap.width==w&&bitmap.height==h);bitmap.getPixels(pixels,0,w,0,0,w,h)}finally{bitmap.recycle()}
        val result=AdvancedImageOperations.prepare(document,objectId,pixels,w,h,operation,cropRect,selection,center,radius,strength)
        val r=result.raster;val out=Bitmap.createBitmap(r.pixels,r.width,r.height,Bitmap.Config.ARGB_8888)
        val png=try{ByteArrayOutputStream().use{stream->check(out.compress(Bitmap.CompressFormat.PNG,100,stream)){"PNG encoding failed."};stream.toByteArray()}}finally{out.recycle()}
        require(png.size<=2097152){"Result exceeds the 2 MiB editable image budget. Choose a smaller source or crop."}
        val encoded=Base64.getEncoder().encodeToString(png)
        val cropPoints=if(result.topLeft!=null&&result.bottomRight!=null)listOf(result.topLeft,result.bottomRight)else o.points
        val candidate=if(result.resetLegacyTransform)o.copy(imageBase64=encoded,points=cropPoints,liftOrigin=null,rotation=0.0,scaleX=1.0,scaleY=1.0,skewX=0.0,skewY=0.0,advancedAffine=result.cropAffine)
            else o.copy(imageBase64=encoded,points=cropPoints,liftOrigin=null)
        require(candidate.isValid()){"Operation did not produce a valid editable image."}
        return AdvancedImageOperationResult(document.id,document.activeFrameId,objectId,o,encoded,result.topLeft,result.bottomRight,result.cropAffine,result.resetLegacyTransform)
    }
}
