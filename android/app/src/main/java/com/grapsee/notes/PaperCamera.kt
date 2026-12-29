package com.grapsee.notes

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.hardware.camera2.*
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.util.Size
import android.view.Surface
import android.view.TextureView
import androidx.core.content.ContextCompat
import kotlin.math.abs
import kotlin.math.max

/** Scope-owned native camera, confined to the explicit scanner route. No camera
 * content is retained before a real shutter or user-enabled auto capture. */
internal class PaperCamera(private val context:Context,private val onState:(Boolean,Boolean,String?)->Unit,private val onJpeg:(ByteArray)->Unit){
    private val main=Handler(context.mainLooper);private val manager=context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private var thread:HandlerThread?=null;private var handler:Handler?=null;private var texture:TextureView?=null
    private var device:CameraDevice?=null;@Volatile private var session:CameraCaptureSession?=null;private var reader:ImageReader?=null;private var surface:Surface?=null
    private var cameraId:String?=null;private var characteristics:CameraCharacteristics?=null;@Volatile private var generation=0
    private var flash=false;@Volatile private var stableFocus=false;@Volatile private var pending=false;@Volatile private var running=false
    val supportsFlash get()=characteristics?.get(CameraCharacteristics.FLASH_INFO_AVAILABLE)==true
    val ready get()=session!=null&&running
    val stable get()=stableFocus&&ready
    fun bind(view:TextureView){
        texture=view
        view.surfaceTextureListener=object:TextureView.SurfaceTextureListener{
            override fun onSurfaceTextureAvailable(surface:SurfaceTexture,w:Int,h:Int){if(running)open(surface,w,h)}
            override fun onSurfaceTextureSizeChanged(surface:SurfaceTexture,w:Int,h:Int){setTransform(w,h)}
            override fun onSurfaceTextureDestroyed(surface:SurfaceTexture):Boolean{closeHardware();return true}
            override fun onSurfaceTextureUpdated(surface:SurfaceTexture){}
        }
        if(running&&view.isAvailable)open(view.surfaceTexture!!,view.width,view.height)
    }
    fun start(){
        if(running)return
        if(ContextCompat.checkSelfPermission(context,Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED){onState(false,false,"Camera permission is disabled.");return}
        running=true;thread=HandlerThread("PaperCamera").also{it.start()};handler=Handler(thread!!.looper)
        val v=texture;if(v?.isAvailable==true)open(v.surfaceTexture!!,v.width,v.height)
    }
    private fun report(ready:Boolean,message:String?=null,mine:Int=generation){main.post{if(mine==generation&&running)onState(ready,supportsFlash,message)}}
    @SuppressLint("MissingPermission")
    private fun open(st:SurfaceTexture,w:Int,h:Int){
        val worker=handler?:return;if(!running||device!=null||reader!=null)return
        val mine=++generation
        try{
            val id=manager.cameraIdList.firstOrNull{manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING)==CameraCharacteristics.LENS_FACING_BACK}?:manager.cameraIdList.firstOrNull()?:throw IllegalStateException("No camera is available.")
            val info=manager.getCameraCharacteristics(id);cameraId=id;characteristics=info
            val configs=info.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)?:throw IllegalStateException("Camera preview is unsupported.")
            val previews=configs.getOutputSizes(SurfaceTexture::class.java).orEmpty();val stills=configs.getOutputSizes(ImageFormat.JPEG).orEmpty()
            val jpeg=stills.filter{it.width.toLong()*it.height<=8_000_000}.maxByOrNull{it.width.toLong()*it.height}?:stills.minByOrNull{it.width.toLong()*it.height}?:throw IllegalStateException("JPEG capture is unsupported.")
            val ratio=jpeg.width.toFloat()/jpeg.height
            val preview=previews.filter{it.width<=1920&&it.height<=1440}.minByOrNull{abs(it.width.toFloat()/it.height-ratio)*10000+abs(it.width-1280)}?:previews.minByOrNull{it.width.toLong()*it.height}?:throw IllegalStateException("Preview is unavailable.")
            st.setDefaultBufferSize(preview.width,preview.height);surface=Surface(st);setTransform(w,h,preview)
            val images=ImageReader.newInstance(jpeg.width,jpeg.height,ImageFormat.JPEG,2);reader=images
            images.setOnImageAvailableListener({r->val image=runCatching{r.acquireLatestImage()}.getOrNull()?:return@setOnImageAvailableListener
                try{val bytes=ByteArray(image.planes[0].buffer.remaining());image.planes[0].buffer.get(bytes);main.post{if(mine==generation&&running&&pending){pending=false;onJpeg(bytes)}}}finally{image.close()}
            },worker)
            manager.openCamera(id,object:CameraDevice.StateCallback(){
                override fun onOpened(c:CameraDevice){if(mine!=generation||!running){c.close();return};device=c
                    try{c.createCaptureSession(listOf(surface!!,images.surface),object:CameraCaptureSession.StateCallback(){
                        override fun onConfigured(s:CameraCaptureSession){if(mine!=generation||!running){s.close();return};session=s;if(repeat())report(true,mine=mine)}
                        override fun onConfigureFailed(s:CameraCaptureSession){s.close();report(false,"Camera preview could not start.",mine)}
                    },worker)}catch(e:Exception){report(false,"Camera preview unavailable.",mine)}
                }
                override fun onDisconnected(c:CameraDevice){c.close();if(mine==generation){device=null;report(false,"Camera disconnected.",mine)}}
                override fun onError(c:CameraDevice,error:Int){c.close();if(mine==generation){device=null;report(false,"Camera is unavailable.",mine)}}
            },worker)
        }catch(e:Exception){closeHardware();report(false,e.message?.take(180)?:"Camera unavailable.")}
    }
    private var previewSize:Size?=null
    private fun setTransform(w:Int,h:Int,preview:Size?=previewSize){
        if(preview!=null)previewSize=preview
        val view=texture?:return
        view.post{
            val size=previewSize?:return@post;if(w<=0||h<=0)return@post
            val rot=view.display?.rotation?:Surface.ROTATION_0
            val rotation=when(rot){Surface.ROTATION_90->90;Surface.ROTATION_180->180;Surface.ROTATION_270->270;else->0}
            val sensor=characteristics?.get(CameraCharacteristics.SENSOR_ORIENTATION)?:90
            val angle=(sensor-rotation+360)%360
            val swapped=angle%180!=0;val sourceW=if(swapped)size.height.toFloat()else size.width.toFloat();val sourceH=if(swapped)size.width.toFloat()else size.height.toFloat()
            val scale=max(w/sourceW,h/sourceH)
            val m=Matrix();m.postTranslate(-w/2f,-h/2f);m.postScale(size.width.toFloat()/w,size.height.toFloat()/h);m.postRotate(angle.toFloat());m.postScale(scale,scale);m.postTranslate(w/2f,h/2f);view.setTransform(m)
        }
    }
    private fun configure(builder:CaptureRequest.Builder){
        val af=characteristics?.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES)?:intArrayOf()
        if(CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE in af)builder.set(CaptureRequest.CONTROL_AF_MODE,CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
        builder.set(CaptureRequest.CONTROL_AE_MODE,CaptureRequest.CONTROL_AE_MODE_ON)
        if(supportsFlash)builder.set(CaptureRequest.FLASH_MODE,if(flash)CaptureRequest.FLASH_MODE_TORCH else CaptureRequest.FLASH_MODE_OFF)
    }
    private fun repeat():Boolean{
        val mine=generation
        try{
            val d=device?:return false;val s=session?:return false;val preview=surface?:return false
            val b=d.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW);b.addTarget(preview);configure(b)
            s.setRepeatingRequest(b.build(),object:CameraCaptureSession.CaptureCallback(){
                override fun onCaptureCompleted(session:CameraCaptureSession,request:CaptureRequest,result:TotalCaptureResult){
                    val af=result.get(CaptureResult.CONTROL_AF_STATE);val ae=result.get(CaptureResult.CONTROL_AE_STATE)
                    stableFocus=af in setOf(CaptureResult.CONTROL_AF_STATE_PASSIVE_FOCUSED,CaptureResult.CONTROL_AF_STATE_FOCUSED_LOCKED,CaptureResult.CONTROL_AF_STATE_INACTIVE)&&ae in setOf(CaptureResult.CONTROL_AE_STATE_CONVERGED,CaptureResult.CONTROL_AE_STATE_LOCKED)
                }
            },handler);return true
        }catch(_:Exception){report(false,"Camera preview stopped.",mine);return false}
    }
    fun setFlash(enabled:Boolean,onApplied:(Boolean)->Unit){
        val worker=handler
        if(!ready||!supportsFlash||worker==null){onApplied(false);return}
        val mine=generation
        worker.post{
            if(mine!=generation||!ready){main.post{if(mine==generation)onApplied(false)};return@post}
            flash=enabled
            val accepted=repeat()
            if(!accepted)flash=false
            main.post{if(mine==generation&&running)onApplied(accepted&&enabled)}
        }
    }
    fun capture():Boolean{
        if(!ready||pending)return false
        pending=true;val mine=generation;handler?.post{
            try{
                val d=device?:throw IllegalStateException();val s=session?:throw IllegalStateException();val output=reader?.surface?:throw IllegalStateException()
                val b=d.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE);b.addTarget(output);configure(b)
                val rotation=when(texture?.display?.rotation){Surface.ROTATION_90->90;Surface.ROTATION_180->180;Surface.ROTATION_270->270;else->0}
                val sensor=characteristics?.get(CameraCharacteristics.SENSOR_ORIENTATION)?:90;val front=characteristics?.get(CameraCharacteristics.LENS_FACING)==CameraCharacteristics.LENS_FACING_FRONT
                b.set(CaptureRequest.JPEG_ORIENTATION,(sensor+if(front)rotation else -rotation+360)%360)
                s.capture(b.build(),object:CameraCaptureSession.CaptureCallback(){
                    override fun onCaptureFailed(session:CameraCaptureSession,request:CaptureRequest,failure:CaptureFailure){main.post{if(mine==generation){pending=false;onState(ready,supportsFlash,"Capture failed. Try again.")}}}
                },handler)
                main.postDelayed({if(mine==generation&&pending){pending=false;onState(ready,supportsFlash,"Capture timed out. Try again.")}},8000)
            }catch(_:Exception){main.post{if(mine==generation){pending=false;onState(ready,supportsFlash,"Capture failed. Try again.")}}}
        };return true
    }
    fun sample():Bitmap?=if(ready)texture?.getBitmap(96,128)else null
    private fun closeHardware(){
        generation++;pending=false;stableFocus=false;runCatching{session?.stopRepeating()};runCatching{session?.close()};session=null
        runCatching{device?.close()};device=null;runCatching{reader?.close()};reader=null;runCatching{surface?.release()};surface=null
    }
    fun stop(){running=false;flash=false;closeHardware();thread?.quitSafely();thread=null;handler=null;onState(false,supportsFlash,null)}
    fun dispose(){stop();texture?.surfaceTextureListener=null;texture=null}
}
internal data class PaperDocumentBounds(val left:Float,val top:Float,val right:Float,val bottom:Float){
    fun distance(other:PaperDocumentBounds)=maxOf(abs(left-other.left),abs(top-other.top),abs(right-other.right),abs(bottom-other.bottom))
}
/** Conservative visible contrast detector. Unknown/low-contrast frames return
 * null, rather than painting invented corners or automatically taking photos. */
internal fun findPaperDocument(bitmap:Bitmap,mode:Int=0):PaperDocumentBounds?{
    val w=bitmap.width;val h=bitmap.height;if(w<24||h<24)return null
    val pixels=IntArray(w*h);bitmap.getPixels(pixels,0,w,0,0,w,h)
    fun lum(i:Int):Int{val c=pixels[i];return ((c shr 16 and 255)*54+(c shr 8 and 255)*183+(c and 255)*19)/256}
    var edge=0L;var edgeCount=0;var center=0L;var centerCount=0
    for(y in 0 until h)for(x in 0 until w){val v=lum(y*w+x);if(x<w/8||x>=w-w/8||y<h/8||y>=h-h/8){edge+=v;edgeCount++};if(x in w/3..w*2/3&&y in h/3..h*2/3){center+=v;centerCount++}}
    val background=edge.toFloat()/edgeCount;val paper=center.toFloat()/centerCount;if(paper-background<32)return null;val threshold=(background+paper)/2
    var l=w;var r=0;var t=h;var b=0;var count=0
    for(y in 1 until h-1)for(x in 1 until w-1)if(lum(y*w+x)>threshold){l=minOf(l,x);r=maxOf(r,x);t=minOf(t,y);b=maxOf(b,y);count++}
    val area=(r-l+1)*(b-t+1);if(area<=0||r-l<(if(mode==1)w/6 else w/3)||b-t<(if(mode==2)h/4 else h/3)||l<2||t<2||r>w-3||b>h-3||count<area*.62f)return null
    val ratio=(r-l+1).toFloat()/(b-t+1);if(mode==1&&ratio>0.88f)return null
    return PaperDocumentBounds(l.toFloat()/w,t.toFloat()/h,(r+1f)/w,(b+1f)/h)
}
