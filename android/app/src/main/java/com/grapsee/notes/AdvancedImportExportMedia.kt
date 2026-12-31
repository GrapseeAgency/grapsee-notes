package com.grapsee.notes

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Base64
import java.util.UUID
import kotlin.math.roundToInt
import kotlin.math.max
import kotlin.math.min

internal data class AdvancedExportSpec(
    val format:String="png",val width:Int,val height:Int,val quality:Int=95,val preserveLayers:Boolean=true,
    val embedProfile:Boolean=false,val transparent:Boolean=false
)
internal data class AdvancedExportReceipt(val file:File,val format:String,val width:Int,val height:Int,val bytes:Long)
internal data class AdvancedImportedRaster(val pngBase64:String,val width:Int,val height:Int,val name:String,val kind:String)
internal data class AdvancedDrawingAsset(val frameId:String,val layerId:String,val objectId:String,val name:String,val kind:String)
internal object AdvancedImportExportMedia{
    val formats=listOf("png","jpg","svg","psd","pdf","gdraw")
    fun mime(format:String)=when(format){"png"->"image/png";"jpg"->"image/jpeg";"svg"->"image/svg+xml";"psd"->"application/octet-stream";"pdf"->"application/pdf";"gdraw"->"application/octet-stream";"zip"->"application/zip";else->error("Unsupported output format")}
    fun safeName(value:String)=value.trim().replace(Regex("[^\\p{L}\\p{N} ._-]"),"_").take(100).trim('.', ' ').ifBlank{"Drawing"}
    fun assets(document:DrawingDocument):List<AdvancedDrawingAsset> = document.frames.flatMap{frame->frame.layers.flatMap{layer->
        layer.objects.filter{it.advancedAssetName!=null||it.kind=="image"&&it.shape!="region-cut"}.map{o->
            AdvancedDrawingAsset(frame.id,layer.id,o.id,o.advancedAssetName?:layer.name,o.advancedAssetKind?:"png")
        }
    }}
    fun isolate(document:DrawingDocument,asset:AdvancedDrawingAsset):DrawingDocument{
        val f=document.frames.firstOrNull{it.id==asset.frameId}?:error("Asset frame was removed.")
        val l=f.layers.firstOrNull{it.id==asset.layerId}?:error("Asset layer was removed.")
        val obj=l.objects.firstOrNull{it.id==asset.objectId}?:error("Asset was removed.")
        val objs=if(asset.kind=="svg"&&obj.advancedAssetName!=null)l.objects.filter{it.advancedAssetName==obj.advancedAssetName&&it.advancedAssetKind=="svg"}else listOf(obj)
        val layer=l.copy(objects=objs.map{it.copy(objectVisible=null,advancedTextPathObjectId=null)},visible=true,locked=false,opacity=1.0,blendMode="normal",group="",mask=emptyList(),
            rasterMaskBase64=null,folderId=null,clippingMask=null,alphaLock=null,advancedDiagramGraph=null,advancedDiagramStyle=null,advancedMaterial=null,advancedImageEffects=null)
        val frame=f.copy(layers=listOf(layer),layerFolders=null)
        return document.copy(title=asset.name.takeCompleteGraphemes(120),frames=listOf(frame),activeFrameId=frame.id,activeLayerId=layer.id,advancedAnimationState=null,onionSkin=false,transparentPaper=true)
    }
    /** Exact default original dimensions. Intrinsic vector/project/layered
     * formats cannot be silently resized. Unsupported requests fail before
     * any system destination is created. */
    fun preflight(document:DrawingDocument,spec:AdvancedExportSpec){
        require(document.isValid()){"Invalid document"}
        require(spec.format in formats){"Unsupported output format"}
        require(spec.width in 1..4096&&spec.height in 1..4096&&spec.width.toLong()*spec.height<=16_777_216){"Export dimensions must be 1–4096px per side."}
        require(spec.quality in 1..100)
        if(spec.format in setOf("svg","gdraw","psd"))require(spec.width==document.width&&spec.height==document.height){"This editable format preserves the original dimensions."}
        if(spec.format=="psd")require(DrawingLayeredPsdCodec.validCanvas(spec.width,spec.height)){"PSD supports up to 4096 px per side and six megapixels. No automatic rescaling."}
        if(spec.embedProfile)require(spec.format in setOf("png","jpg")){"sRGB ICC embedding is supported for PNG and JPEG only."}
        if(spec.transparent)require(spec.format!="jpg"){"JPEG cannot preserve transparency."}
        if(spec.format=="gdraw")require(spec.preserveLayers&&spec.transparent==(document.transparentPaper==true)){"A project preserves the exact editable document and its paper."}
    }
    fun export(context:Context,document:DrawingDocument,spec:AdvancedExportSpec,destination:File):AdvancedExportReceipt{
        preflight(document,spec);require(!destination.exists()){"Choose a new private export path."}
        require(destination.parentFile?.mkdirs()==true||destination.parentFile?.isDirectory==true)
        val source=if(spec.format=="gdraw")document else document.copy(transparentPaper=spec.transparent)
        try{
            val bytes:ByteArray=when(spec.format){
                "gdraw"->DrawingDocumentCodec.encode(source).toByteArray(Charsets.UTF_8)
                "svg"->DrawingEditableSvg.export(source)
                "psd"->if(spec.preserveLayers)DrawingLayeredPsdMedia.encode(source)else{
                    val bitmap=DrawingRaster.render(source,maxDimension=max(spec.width,spec.height))
                    try{require(bitmap.width==spec.width&&bitmap.height==spec.height);DrawingPsdCodec.encode(StudioMedia.toRgba(bitmap))}finally{bitmap.recycle()}
                }
                else->{
                    val rendered=DrawingRaster.render(source,maxDimension=max(source.width,source.height))
                    val output=try{
                        require(rendered.width==source.width&&rendered.height==source.height){"Renderer did not produce the original requested dimensions."}
                        if(rendered.width==spec.width&&rendered.height==spec.height)rendered else{
                            // Exact destination size; proportional content fit
                            // avoids unauthorized stretching/cropping.
                            val b=Bitmap.createBitmap(spec.width,spec.height,Bitmap.Config.ARGB_8888)
                            val c=Canvas(b);if(!spec.transparent)c.drawColor(Color.parseColor(source.background))
                            val k=min(spec.width.toFloat()/rendered.width,spec.height.toFloat()/rendered.height)
                            val w=rendered.width*k;val h=rendered.height*k
                            c.drawBitmap(rendered,null,RectF((spec.width-w)/2,(spec.height-h)/2,(spec.width+w)/2,(spec.height+h)/2),Paint(Paint.FILTER_BITMAP_FLAG));b
                        }
                    }catch(t:Throwable){rendered.recycle();throw t}
                    try{
                        when(spec.format){
                            "png"->{
                                val basic=DrawingRaster.withPrintResolution(StudioMedia.png(output),source.resolutionDpi?:300)
                                if(spec.embedProfile)AdvancedPrintProfile.png(basic,context.assets.open("advanced_color_profiles/sRGB2014.icc").use{it.readBytes()})else basic
                            }
                            "jpg"->{
                                val rgb=Bitmap.createBitmap(output.width,output.height,Bitmap.Config.ARGB_8888)
                                try{Canvas(rgb).apply{drawColor(Color.parseColor(source.background));drawBitmap(output,0f,0f,null)}
                                    val basic=ByteArrayOutputStream().use{out->check(rgb.compress(Bitmap.CompressFormat.JPEG,spec.quality,out));out.toByteArray()}
                                    if(spec.embedProfile)AdvancedPrintProfile.jpeg(basic,context.assets.open("advanced_color_profiles/sRGB2014.icc").use{it.readBytes()})else basic
                                }finally{rgb.recycle()}
                            }
                            "pdf"->{
                                val dpi=source.resolutionDpi?:300;val w=(spec.width*72.0/dpi).roundToInt().coerceAtLeast(1);val h=(spec.height*72.0/dpi).roundToInt().coerceAtLeast(1)
                                val pdf=PdfDocument();try{val page=pdf.startPage(PdfDocument.PageInfo.Builder(w,h,1).create())
                                    page.canvas.drawBitmap(output,null,RectF(0f,0f,w.toFloat(),h.toFloat()),Paint(Paint.FILTER_BITMAP_FLAG));pdf.finishPage(page)
                                    ByteArrayOutputStream().use{out->pdf.writeTo(out);out.toByteArray()}}finally{pdf.close()}
                            }
                            else->error("Unsupported export format")
                        }
                    }finally{if(output!==rendered)output.recycle();rendered.recycle()}
                }
            }
            require(bytes.isNotEmpty()){"Encoder produced no output."}
            destination.outputStream().use{it.write(bytes);it.flush()}
            require(destination.length()==bytes.size.toLong()&&destination.length()>0){"Export file could not be verified."}
            return AdvancedExportReceipt(destination,spec.format,spec.width,spec.height,destination.length())
        }catch(t:Throwable){destination.delete();throw t}
    }
    /** Preserve more real scan detail for recognition than the bounded
     * editable image preview. Input bytes remain private and are never uploaded. */
    fun ocrBitmap(bytes:ByteArray):Bitmap{
        val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true};BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
        require(bounds.outWidth in 1..32768&&bounds.outHeight in 1..32768){"Unsupported scan dimensions."}
        var sample=1
        while(max(bounds.outWidth,bounds.outHeight)/sample>4096||(bounds.outWidth.toLong()/sample)*(bounds.outHeight.toLong()/sample)>8_000_000)sample*=2
        val bitmap=BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{inSampleSize=sample;inPreferredConfig=Bitmap.Config.ARGB_8888})?:error("Could not decode the original scan.")
        if(bitmap.width.toLong()*bitmap.height>8_000_000){bitmap.recycle();error("The scan exceeds the recognition pixel budget. Choose a smaller source.")}
        return bitmap
    }
    fun raster(bytes:ByteArray,name:String,kind:String):AdvancedImportedRaster{
        val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true};BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
        require(bounds.outWidth in 1..32768&&bounds.outHeight in 1..32768){"Unsupported image format or dimensions."}
        var sample=1;while(max(bounds.outWidth,bounds.outHeight)/sample>1536)sample*=2
        val bitmap=BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{inSampleSize=sample;inPreferredConfig=Bitmap.Config.ARGB_8888})?:error("Could not decode image.")
        try{return normalized(bitmap,name,kind)}finally{bitmap.recycle()}
    }
    fun normalized(bitmap:Bitmap,name:String,kind:String):AdvancedImportedRaster{
        var image=bitmap
        try{
            repeat(7){
                val bytes=StudioMedia.png(image)
                if(bytes.size<=2*1024*1024)return AdvancedImportedRaster(Base64.getEncoder().encodeToString(bytes),image.width,image.height,name.takeCompleteGraphemes(180).ifBlank{"Imported image"},kind)
                val next=Bitmap.createScaledBitmap(image,(image.width*.76).roundToInt().coerceAtLeast(1),(image.height*.76).roundToInt().coerceAtLeast(1),true)
                if(image!==bitmap&&image!==next)image.recycle();image=next
            }
            error("Image exceeds the local 2 MiB editable image budget.")
        }finally{if(image!==bitmap)image.recycle()}
    }
    fun pdfPages(context:Context,bytes:ByteArray):Int=withPdf(context,bytes){it.pageCount}
    fun pdf(context:Context,bytes:ByteArray,pageIndex:Int,name:String):AdvancedImportedRaster=withPdf(context,bytes){pdf->
        require(pageIndex in 0 until pdf.pageCount)
        pdf.openPage(pageIndex).use{page->
            val scale=min(1536.0/page.width,1536.0/page.height)
            val bitmap=Bitmap.createBitmap((page.width*scale).roundToInt().coerceAtLeast(1),(page.height*scale).roundToInt().coerceAtLeast(1),Bitmap.Config.ARGB_8888)
            try{bitmap.eraseColor(Color.WHITE);page.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);normalized(bitmap,"${name.substringBeforeLast('.')} — page ${pageIndex+1}","pdf")}finally{bitmap.recycle()}
        }
    }
    private fun <T> withPdf(context:Context,bytes:ByteArray,action:(PdfRenderer)->T):T{
        require(bytes.size in 1..20*1024*1024&&bytes.take(5).toByteArray().toString(Charsets.US_ASCII)=="%PDF-"){"Only PDF-compatible content is supported."}
        val file=File(context.cacheDir,"studio-pdf-${UUID.randomUUID()}.pdf")
        try{file.writeBytes(bytes);ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY).use{fd->PdfRenderer(fd).use{return action(it)}}}finally{file.delete()}
    }
}

/** Stream cap before allocating a whole arbitrary provider file. */
internal fun java.io.InputStream.readBytesBounded(limit:Int):ByteArray{
    require(limit>0)
    val out=java.io.ByteArrayOutputStream(minOf(16384,limit));val buf=ByteArray(16384)
    while(true){val n=read(buf);if(n<0)break;if(n==0)continue;require(out.size()+n<=limit){"Selected file exceeds the supported size limit."};out.write(buf,0,n)}
    return out.toByteArray()
}
