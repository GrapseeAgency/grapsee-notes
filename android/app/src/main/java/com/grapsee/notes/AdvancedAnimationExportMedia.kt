package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.Color
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.os.Build
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.math.*

data class AdvancedAnimationExportReceipt(val file:File,val format:String,val width:Int,val height:Int,val frames:Int,
    val sourceDurationMs:Int,val encodedDurationMs:Int,val note:String)
object AdvancedAnimationExportMedia{
    private const val maxBytes=128L*1024*1024
    private const val maxPixels=120_000_000L
    private fun mime(format:String)=when(format){"mp4"->MediaFormat.MIMETYPE_VIDEO_AVC;"webm"->MediaFormat.MIMETYPE_VIDEO_VP8;else->error("Unsupported video format.")}
    private fun encoder(format:String,w:Int,h:Int,fps:Int):String?{
        val mime=mime(format)
        return MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.firstOrNull{info->
            info.isEncoder&&info.supportedTypes.any{it.equals(mime,true)}&&runCatching{
                val caps=info.getCapabilitiesForType(mime);MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible in caps.colorFormats&&
                    caps.videoCapabilities.areSizeAndRateSupported(w,h,fps.toDouble())
            }.getOrDefault(false)
        }?.name
    }
    fun availableVideoFormats(width:Int,height:Int,fps:Int):List<String>{
        if(width !in 2..2048||height !in 2..2048||width%2!=0||height%2!=0||fps !in AdvancedAnimationState.allowedFps)return emptyList()
        return listOf("mp4","webm").filter{encoder(it,width,height,fps)!=null}
    }
    /** Actual bounded private export. The caller supplies the native evaluated renderer and a unique private output path;
     * only after success should it offer the resulting file using a user-initiated system destination/share sheet. */
    suspend fun export(document:DrawingDocument,state:AdvancedAnimationState,format:String,maximumSide:Int,destination:File,
        renderer:(DrawingDocument,AdvancedAnimationState,String,Int,Int)->Bitmap,progress:(Double)->Unit={}):AdvancedAnimationExportReceipt=withContext(Dispatchers.Default){
        require(document.isValid()&&state.isValid()&&format in setOf("gif","png-sequence","mp4","webm")){"Choose a valid animation and supported format."}
        require(maximumSide in 64..2048){"Choose an explicit export size between 64 and 2048 pixels."}
        require(!destination.exists()&&destination.parentFile?.isDirectory==true){"Choose a new private export filename."}
        val plan=state.exportSamples(if(format=="gif")120 else 7200)?:error(if(format=="gif")"GIF supports up to 120 rendered samples. Select a lower FPS or shorter timeline." else "Animation exceeds 7200 samples.")
        require(plan.isNotEmpty());val total=plan.sumOf{it.durationMs};val first=plan.first()
        val prototype=renderer(document,state,first.sceneId,first.sceneTimeMs,maximumSide)
        val sw=prototype.width;val sh=prototype.height;prototype.recycle()
        require(sw in 1..maximumSide&&sh in 1..maximumSide){"Native renderer returned an invalid export size."}
        val video=format in setOf("mp4","webm")
        val w=if(video)(sw+1)/2*2 else sw;val h=if(video)(sh+1)/2*2 else sh
        require(w.toLong()*h*plan.size <= if(format=="gif")24_000_000L else maxPixels){"Export work exceeds the bounded pixel budget. Choose a smaller size or shorter animation."}
        val tmp=File.createTempFile("grapsee-animation-",".partial",destination.parentFile)
        val scope=currentCoroutineContext();fun checkCancellation(){scope.ensureActive()}
        fun frame(s:AdvancedExportSample):Bitmap{checkCancellation();val b=renderer(document,state,s.sceneId,s.sceneTimeMs,maximumSide)
            if(b.width!=sw||b.height!=sh){b.recycle();error("Animation frames returned inconsistent dimensions.")};return b}
        try{
            progress(0.0)
            val encoded=when(format){
                "gif"->{
                    val frames=ArrayList<DrawingGifFrame>()
                    // GIF is centisecond-based. Quantize cumulative time, not each duration
                    // independently, minimizing accumulated duration error (minimum 10ms).
                    var rounded=0
                    for((i,s) in plan.withIndex()){val b=frame(s);try{
                        val p=IntArray(sw*sh);b.getPixels(p,0,sw,0,0,sw,sh)
                        val rgba=ByteArray(p.size*4);for(j in p.indices){val v=p[j];rgba[4*j]=(v ushr 16).toByte();rgba[4*j+1]=(v ushr 8).toByte();rgba[4*j+2]=v.toByte();rgba[4*j+3]=(v ushr 24).toByte()}
                        val end=max(rounded+10,((s.globalTimeMs+s.durationMs+5)/10)*10)
                        frames+=DrawingGifFrame(DrawingRgbaRaster(sw,sh,rgba),end-rounded);rounded=end
                    }finally{b.recycle()};progress((i+1).toDouble()/plan.size*.85)}
                    checkCancellation();tmp.writeBytes(DrawingGifCodec.encode(frames));rounded
                }
                "png-sequence"->{
                    val entries=JSONArray()
                    ZipOutputStream(tmp.outputStream().buffered()).use{zip->
                        for((i,s) in plan.withIndex()){
                            val name="frame-%05d.png".format(java.util.Locale.ROOT,i+1);val b=frame(s)
                            try{zip.putNextEntry(ZipEntry(name));check(b.compress(Bitmap.CompressFormat.PNG,100,zip)){"PNG encoding failed."};zip.closeEntry()}finally{b.recycle()}
                            entries.put(JSONObject().put("file",name).put("sceneId",s.sceneId).put("frameId",s.frameId).put("sceneTimeMs",s.sceneTimeMs).put("globalTimeMs",s.globalTimeMs).put("durationMs",s.durationMs))
                            require(tmp.length()<=maxBytes){"PNG sequence exceeds the private export size budget."};progress((i+1).toDouble()/plan.size*.95)
                        }
                        zip.putNextEntry(ZipEntry("timeline.json"));zip.write(JSONObject().put("format","grapsee-animation-png-sequence").put("width",w).put("height",h).put("fps",state.fps).put("durationMs",total).put("frames",entries).toString(2).toByteArray(Charsets.UTF_8));zip.closeEntry()
                    };total
                }
                else->video(tmp,format,w,h,sw,sh,state.fps,plan,Color.parseColor(document.background),::frame,::checkCancellation,progress)
            }
            checkCancellation();require(tmp.length() in 1..maxBytes){"Export size exceeds the bounded file budget."}
            require(tmp.renameTo(destination)){"Couldn't finalize the private export file."}
            progress(1.0);AdvancedAnimationExportReceipt(destination,format,w,h,plan.size,total,encoded,
                when(format){"gif"->"GIF stores centisecond delays and uses a bounded 256-colour palette."
                    "png-sequence"->"Includes every rendered PNG and exact timeline.json durations."
                    else->"Native video is opaque; transparent paper uses the drawing background. Odd dimensions are padded by at most one pixel."})
        }finally{if(tmp.exists())tmp.delete()}
    }
    private fun video(file:File,format:String,w:Int,h:Int,sw:Int,sh:Int,fps:Int,plan:List<AdvancedExportSample>,matte:Int,
        frame:(AdvancedExportSample)->Bitmap,checkCancel:()->Unit,progress:(Double)->Unit):Int{
        val name=encoder(format,w,h,fps)?:error("No native $format encoder supports this size and frame rate on this device.")
        val codec=MediaCodec.createByCodecName(name);var muxer:MediaMuxer?=null;var started=false;var codecStarted=false
        var track=-1;var sawEnd=false
        val info=MediaCodec.BufferInfo()
        val total=plan.sumOf{it.durationMs};val formatMime=mime(format)
        try{
            val f=MediaFormat.createVideoFormat(formatMime,w,h)
            f.setInteger(MediaFormat.KEY_COLOR_FORMAT,MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            f.setInteger(MediaFormat.KEY_FRAME_RATE,fps)
            f.setInteger(MediaFormat.KEY_BIT_RATE,(w.toLong()*h*fps*18/100).coerceIn(300_000,16_000_000).toInt())
            f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL,1)
            if(Build.VERSION.SDK_INT>=29&&format=="mp4")f.setInteger(MediaFormat.KEY_MAX_B_FRAMES,0)
            codec.configure(f,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE);codec.start();codecStarted=true
            val writer=MediaMuxer(file.absolutePath,if(format=="mp4")MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4 else MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM);muxer=writer
            fun drain(wait:Boolean){
                val until=System.nanoTime()+30_000_000_000L
                while(!sawEnd){checkCancel();val index=codec.dequeueOutputBuffer(info,if(wait)10_000 else 0)
                    when{
                        index==MediaCodec.INFO_TRY_AGAIN_LATER->{if(!wait)return;require(System.nanoTime()<until){"Native video encoder did not finish."}}
                        index==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED->{require(!started){"Video encoder changed output format twice."};track=writer.addTrack(codec.outputFormat);writer.start();started=true}
                        index>=0->{try{
                            val encoded=codec.getOutputBuffer(index)?:error("Missing encoded video data.")
                            if(info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG==0&&info.size>0){require(started);encoded.position(info.offset);encoded.limit(info.offset+info.size);writer.writeSampleData(track,encoded,info)}
                            sawEnd=info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM!=0
                        }finally{codec.releaseOutputBuffer(index,false)}}
                    }
                }
            }
            fun acquire():Int{val until=System.nanoTime()+30_000_000_000L;while(true){checkCancel();drain(false);val index=codec.dequeueInputBuffer(10_000);if(index>=0)return index;require(System.nanoTime()<until){"Native video encoder did not accept input."}}}
            for((i,s) in plan.withIndex()){
                val b=frame(s);val pixels=IntArray(sw*sh)
                try{b.getPixels(pixels,0,sw,0,0,sw,sh)}finally{b.recycle()}
                val idx=acquire();val image=codec.getInputImage(idx)?:error("Native encoder has no writable flexible YUV image.")
                require(image.planes.size==3&&image.width==w&&image.height==h){"Native encoder returned incompatible YUV input."}
                fun rgb(x:Int,y:Int):Int{
                    if(x>=sw||y>=sh)return matte
                    val p=pixels[y*sw+x];val a=p ushr 24;fun c(shift:Int)=((((p ushr shift) and 255)*a+((matte ushr shift) and 255)*(255-a)+127)/255)
                    return (c(16) shl 16) or (c(8) shl 8) or c(0)
                }
                fun write(plane:Int,x:Int,y:Int,value:Int){val p=image.planes[plane];val buf=p.buffer;val at=buf.position()+y*p.rowStride+x*p.pixelStride
                    require(at in buf.position() until buf.limit()){"Native YUV stride exceeds buffer."};buf.put(at,value.coerceIn(0,255).toByte())}
                for(y in 0 until h)for(x in 0 until w){val p=rgb(x,y);val r=p ushr 16 and 255;val g=p ushr 8 and 255;val bl=p and 255;write(0,x,y,((66*r+129*g+25*bl+128) shr 8)+16)}
                for(y in 0 until h/2)for(x in 0 until w/2){var r=0;var g=0;var bl=0
                    for(dy in 0..1)for(dx in 0..1){val p=rgb(x*2+dx,y*2+dy);r+=p ushr 16 and 255;g+=p ushr 8 and 255;bl+=p and 255}
                    r=(r+2)/4;g=(g+2)/4;bl=(bl+2)/4
                    write(1,x,y,((-38*r-74*g+112*bl+128) shr 8)+128);write(2,x,y,((112*r-94*g-18*bl+128) shr 8)+128)}
                codec.queueInputBuffer(idx,0,w*h*3/2,s.globalTimeMs.toLong()*1000L,0)
                drain(false);require(file.length()<=maxBytes){"Video export exceeds the private size budget."};progress((i+1).toDouble()/plan.size*.9)
            }
            val last=acquire();codec.queueInputBuffer(last,0,0,total.toLong()*1000L,MediaCodec.BUFFER_FLAG_END_OF_STREAM);drain(true)
            require(started&&sawEnd){"Native encoder did not produce a complete video."}
            if(format=="mp4"){
                // MPEG4 muxers accept a final empty EOS sample to set the explicit last-sample duration.
                val finalInfo=MediaCodec.BufferInfo().apply{set(0,0,total.toLong()*1000L,MediaCodec.BUFFER_FLAG_END_OF_STREAM)}
                writer.writeSampleData(track,ByteBuffer.allocate(0),finalInfo)
            }
            writer.stop();started=false
        }finally{
            if(started)runCatching{muxer?.stop()};runCatching{muxer?.release()};if(codecStarted)runCatching{codec.stop()};codec.release()
        }
        val reader=MediaMetadataRetriever()
        try{reader.setDataSource(file.absolutePath);val duration=reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toIntOrNull()?:error("Native video could not be read back.")
            require(reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()==w&&reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()==h){"Encoded video dimensions differ."}
            require(abs(duration-total)<=max(120,2000/fps)){"Encoded video duration differs from the timeline."};return duration
        }finally{reader.release()}
    }
}
