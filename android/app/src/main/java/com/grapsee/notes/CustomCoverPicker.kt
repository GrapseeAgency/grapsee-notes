package com.grapsee.notes

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Looper
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.roundToInt

private const val maxCoverSourceBytes=10*1024*1024
private const val maxSourcePixels=40_000_000L
private const val maxSourceDimension=12_000
private fun validSourceSize(width:Int,height:Int):Boolean =
    width in 1..maxSourceDimension&&height in 1..maxSourceDimension&&width.toLong()*height<=maxSourcePixels

private fun coverDimensions(width:Int,height:Int,maximum:Int):Pair<Int,Int>{
    val scale=minOf(1.0,maximum.toDouble()/max(width,height))
    return max(1,(width*scale).roundToInt()) to max(1,(height*scale).roundToInt())
}
private fun readSelectedCoverBytes(context:Context,uri:Uri):ByteArray {
    require(uri.scheme=="content"){"Choose an image from the system document picker"}
    val input=context.contentResolver.openInputStream(uri)?:throw IOException("Unable to open the selected image")
    return input.use { source->
        val output=ByteArrayOutputStream()
        val buffer=ByteArray(64*1024)
        var total=0
        while(true){
            val read=source.read(buffer)
            if(read<0)break
            if(read==0)continue
            total+=read
            if(total>maxCoverSourceBytes)throw IOException("Choose an image no larger than 10 MB")
            output.write(buffer,0,read)
        }
        if(total==0)throw IOException("The selected image is empty")
        output.toByteArray()
    }
}
private fun decodeCoverBitmap(bytes:ByteArray,maximum:Int=CustomNoteCover.maximumDimension):Bitmap {
    if(Build.VERSION.SDK_INT>=28){
        val source=ImageDecoder.createSource(ByteBuffer.wrap(bytes))
        return ImageDecoder.decodeBitmap(source){decoder,info,_->
            val width=info.size.width
            val height=info.size.height
            if(!validSourceSize(width,height))throw IOException("Selected image dimensions are too large")
            val (w,h)=coverDimensions(width,height,maximum)
            decoder.allocator=ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setTargetSize(w,h)
            decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            decoder.setOnPartialImageListener{false}
        }
    }
    // Android 26/27 path: obtain dimensions before allocation, then sample
    // and honor actual JPEG/PNG EXIF orientation where the platform supports it.
    val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
    BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
    if(!validSourceSize(bounds.outWidth,bounds.outHeight))throw IOException("Selected image is damaged or too large")
    var sample=1
    while(max(bounds.outWidth,bounds.outHeight)/sample>maximum*2)sample*=2
    val options=BitmapFactory.Options().apply{
        inSampleSize=sample
        inPreferredConfig=Bitmap.Config.ARGB_8888
        inPreferredColorSpace=ColorSpace.get(ColorSpace.Named.SRGB)
    }
    val decoded=BitmapFactory.decodeByteArray(bytes,0,bytes.size,options)?:throw IOException("Cannot decode the selected image")
    return orientPaperRasterSafe(decoded,bytes)
}
internal fun orientPaperRasterSafe(decoded:Bitmap,bytes:ByteArray):Bitmap{
    val orientation=runCatching{
        ExifInterface(ByteArrayInputStream(bytes)).getAttributeInt(ExifInterface.TAG_ORIENTATION,ExifInterface.ORIENTATION_NORMAL)
    }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
    val matrix=Matrix()
    when(orientation){
        ExifInterface.ORIENTATION_FLIP_HORIZONTAL->matrix.setScale(-1f,1f)
        ExifInterface.ORIENTATION_ROTATE_180->matrix.setRotate(180f)
        ExifInterface.ORIENTATION_FLIP_VERTICAL->matrix.setScale(1f,-1f)
        ExifInterface.ORIENTATION_TRANSPOSE->{matrix.setRotate(90f);matrix.postScale(-1f,1f)}
        ExifInterface.ORIENTATION_ROTATE_90->matrix.setRotate(90f)
        ExifInterface.ORIENTATION_TRANSVERSE->{matrix.setRotate(-90f);matrix.postScale(-1f,1f)}
        ExifInterface.ORIENTATION_ROTATE_270->matrix.setRotate(-90f)
    }
    val oriented=if(matrix.isIdentity)decoded else try{
        Bitmap.createBitmap(decoded,0,0,decoded.width,decoded.height,matrix,true)
    }catch(error:Exception){decoded.recycle();throw error}
    if(oriented!==decoded)decoded.recycle()
    return oriented
}

/** Read only the expressly selected local Documents URI, decode a real still
 * raster and encode a bounded metadata-free PNG. No permission persistence,
 * original name/path, raw provider URI or source EXIF is stored. Call on IO. */
fun normalizeCustomNoteCover(context:Context,uri:Uri):CustomNoteCover {
    check(Looper.myLooper()!=Looper.getMainLooper()){"Cover import must run off the UI thread"}
    return normalizeCustomCoverBytes(readSelectedCoverBytes(context,uri))
}
private fun normalizeCustomCoverBytes(input:ByteArray):CustomNoteCover {
    val decoded=decodeCoverBitmap(input)
    try{
        for(maximum in listOf(CustomNoteCover.maximumDimension,640,512,384,256)){
            val (width,height)=coverDimensions(decoded.width,decoded.height,maximum)
            val image=if(width==decoded.width&&height==decoded.height)decoded
                else Bitmap.createScaledBitmap(decoded,width,height,true)
            try{
                val output=ByteArrayOutputStream()
                if(!image.compress(Bitmap.CompressFormat.PNG,100,output))continue
                val normalized=output.toByteArray()
                if(normalized.size>CustomNoteCover.maximumBytes)continue
                return CustomNoteCover.fromPng(normalized,image.width,image.height)
            }finally{if(image!==decoded)image.recycle()}
        }
        throw IOException("The selected image could not be reduced to a safe cover size")
    }finally{decoded.recycle()}
}

// The ordinary photo chooser has always stripped metadata. Preserve that rule
// while using a much sharper display. Only the explicitly labeled Original
// import retains source file bytes; neither path rereads a mutable provider.
internal fun normalizePaperDeviceCover(context:Context,uri:Uri):Pair<CustomNoteCover,PaperVisualRef>{
    check(Looper.myLooper()!=Looper.getMainLooper())
    val input=readSelectedCoverBytes(context,uri)
    val legacy=normalizeCustomCoverBytes(input);var image=decodeCoverBitmap(input,1600)
    try{
        val (w,h)=coverDimensions(image.width,image.height,1600)
        if(w!=image.width||h!=image.height){val next=Bitmap.createScaledBitmap(image,w,h,true);if(next!==image)image.recycle();image=next}
        while(true){val out=ByteArrayOutputStream();check(image.compress(Bitmap.CompressFormat.PNG,100,out));val png=out.toByteArray()
            if(png.size<=4*1024*1024){val blob=PaperVisualBlob.of(png);return legacy to PaperVisualRef(blob,blob,"png",image.width,image.height,image.width,image.height,1,"Custom cover").checked()}
            val next=Bitmap.createScaledBitmap(image,max(1,(image.width*.85).toInt()),max(1,(image.height*.85).toInt()),true)
            check(next!==image);image.recycle();image=next
        }
    }finally{image.recycle()}
}
