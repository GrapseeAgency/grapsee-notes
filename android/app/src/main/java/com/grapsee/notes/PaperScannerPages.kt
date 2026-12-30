package com.grapsee.notes

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.ApplicationInfo
import android.util.Log
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas as NativeCanvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.media.ExifInterface
import android.net.Uri
import android.view.TextureView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.BackHandler
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger

private fun paperScanFile(context:Context,id:String):File{
    require(id.matches(Regex("[0-9a-f-]{36}")))
    val dir=File(context.filesDir,"editor-media/paper-scans").apply{mkdirs()}
    return File(dir,"$id.jpg")
}
private fun paperScanBitmap(file:File,limit:Int=4096):Bitmap{
    val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true};BitmapFactory.decodeFile(file.path,bounds)
    require(bounds.outWidth>0&&bounds.outHeight>0)
    var sample=1;while(maxOf(bounds.outWidth,bounds.outHeight)/sample>limit||bounds.outWidth.toLong()*bounds.outHeight/sample/sample>8_000_000)sample*=2
    val bitmap=BitmapFactory.decodeFile(file.path,BitmapFactory.Options().apply{inSampleSize=sample;inPreferredConfig=Bitmap.Config.ARGB_8888})?:throw IOException("Scan is unavailable.")
    val orientation=runCatching{ExifInterface(file.path).getAttributeInt(ExifInterface.TAG_ORIENTATION,ExifInterface.ORIENTATION_NORMAL)}.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
    val matrix=Matrix()
    when(orientation){
        ExifInterface.ORIENTATION_ROTATE_90->matrix.postRotate(90f)
        ExifInterface.ORIENTATION_ROTATE_180->matrix.postRotate(180f)
        ExifInterface.ORIENTATION_ROTATE_270->matrix.postRotate(270f)
        ExifInterface.ORIENTATION_FLIP_HORIZONTAL->matrix.postScale(-1f,1f)
        ExifInterface.ORIENTATION_FLIP_VERTICAL->matrix.postScale(1f,-1f)
        ExifInterface.ORIENTATION_TRANSPOSE->{matrix.postRotate(90f);matrix.postScale(-1f,1f)}
        ExifInterface.ORIENTATION_TRANSVERSE->{matrix.postRotate(270f);matrix.postScale(-1f,1f)}
    }
    if(matrix.isIdentity)return bitmap
    return Bitmap.createBitmap(bitmap,0,0,bitmap.width,bitmap.height,matrix,true).also{if(it!==bitmap)bitmap.recycle()}
}
internal data class ScanEdits(val rotation:Int=0,val filter:Int=0,val left:Float=0f,val top:Float=0f,val right:Float=1f,val bottom:Float=1f){
    fun encode()=listOf(rotation,filter,left,top,right,bottom).joinToString(",")
    companion object{fun decode(s:String?)=s?.split(',')?.takeIf{it.size==6}?.let{runCatching{ScanEdits(it[0].toInt(),it[1].toInt(),it[2].toFloat(),it[3].toFloat(),it[4].toFloat(),it[5].toFloat())}.getOrNull()}?:ScanEdits()}
}
internal fun renderPaperScan(original:Bitmap,edits:ScanEdits):Bitmap{
    val x=(edits.left*original.width).toInt().coerceIn(0,original.width-1);val y=(edits.top*original.height).toInt().coerceIn(0,original.height-1)
    val r=(edits.right*original.width).toInt().coerceIn(x+1,original.width);val b=(edits.bottom*original.height).toInt().coerceIn(y+1,original.height)
    val rotated=Bitmap.createBitmap(original,x,y,r-x,b-y,Matrix().apply{postRotate(edits.rotation.toFloat())},true)
    if(edits.filter==0)return rotated
    val output=Bitmap.createBitmap(rotated.width,rotated.height,Bitmap.Config.ARGB_8888);val matrix=ColorMatrix()
    when(edits.filter){
        1->{matrix.setSaturation(1.12f);matrix.postConcat(ColorMatrix(floatArrayOf(1.08f,0f,0f,0f,5f,0f,1.08f,0f,0f,5f,0f,0f,1.08f,0f,5f,0f,0f,0f,1f,0f)))}
        2->matrix.setSaturation(0f)
        else->matrix.set(floatArrayOf(.2126f*2.1f,.7152f*2.1f,.0722f*2.1f,0f,-105f,.2126f*2.1f,.7152f*2.1f,.0722f*2.1f,0f,-105f,.2126f*2.1f,.7152f*2.1f,.0722f*2.1f,0f,-105f,0f,0f,0f,1f,0f))
    }
    NativeCanvas(output).drawBitmap(rotated,0f,0f,Paint(Paint.ANTI_ALIAS_FLAG).apply{colorFilter=ColorMatrixColorFilter(matrix)})
    if(edits.filter==3){val pixels=IntArray(output.width);for(y in 0 until output.height){output.getPixels(pixels,0,output.width,0,y,output.width,1);for(x in pixels.indices){pixels[x]=if((pixels[x] and 255)>=128)android.graphics.Color.WHITE else android.graphics.Color.BLACK};output.setPixels(pixels,0,output.width,0,y,output.width,1)}}
    if(rotated!==original)rotated.recycle()
    return output
}
/** Real local multi-page document, not a fake scan label or separate image
 * attachments. Each page uses its exact saved crop/rotation/filter. Original
 * capture bytes remain until the complete PDF is durably attached. */
internal fun writePaperScanPdf(context:Context,pages:List<String>,choices:List<String>):NoteAttachment{
    require(pages.isNotEmpty()&&pages.size<=30&&pages.size==choices.size)
    val dir=File(context.filesDir,"editor-media").apply{mkdirs()};val file=File(dir,UUID.randomUUID().toString()+".pdf")
    val document=PdfDocument()
    try{
        pages.forEachIndexed{i,id->
            val original=paperScanBitmap(paperScanFile(context,id))
            val output=renderPaperScan(original,ScanEdits.decode(choices[i]))
            try{
                // Genuine page aspect, bounded printable PDF dimensions; no
                // stretching/letterboxing beyond a protective page limit.
                val width=if(output.width>=output.height)842 else 595
                val height=(width*output.height.toDouble()/output.width).toInt().coerceIn(180,1684)
                val page=document.startPage(PdfDocument.PageInfo.Builder(width,height,i+1).create())
                val canvas=page.canvas;canvas.drawColor(android.graphics.Color.WHITE)
                val factor=minOf(width.toFloat()/output.width,height.toFloat()/output.height)
                val w=output.width*factor;val h=output.height*factor
                canvas.drawBitmap(output,null,RectF((width-w)/2,(height-h)/2,(width+w)/2,(height+h)/2),Paint(Paint.FILTER_BITMAP_FLAG))
                document.finishPage(page)
            }finally{if(output!==original)output.recycle();original.recycle()}
        }
        FileOutputStream(file).use{out->document.writeTo(out);out.fd.sync()}
        require(file.length() in 1..10L*1024*1024){"The PDF exceeds the 10 MiB attachment limit. Your pages are retained."}
        val uri=FileProvider.getUriForFile(context,context.packageName+".editorfiles",file)
        val date=java.text.SimpleDateFormat("yyyy-MM-dd",java.util.Locale.ROOT).format(java.util.Date())
        return NoteAttachment(UUID.randomUUID().toString(),"Scan $date.pdf","application/pdf",file.length(),uri.toString(),System.currentTimeMillis(),NoteAttachmentKind.SCAN)
    }catch(e:Exception){file.delete();throw e}finally{document.close()}
}
private class PaperScanCheckpointCursor{
    val mutex=Mutex()
    var persisted:PaperScanQueue?=null // accessed only within the mutex
}
/** A decoded frame is displayed or used solely when its exact immutable
 * page and edit identity still match the live review controls. */
internal data class PaperScanPreviewIdentity(val pageId:String,val edits:String?=null)
internal data class PaperScanEditTarget(val draftId:String,val token:String,val pageId:String,val encodedEdit:String)

/** A current review action transforms only its actual selected page's exact
 * current edit. A stale page/ticket or changed edit receipt cannot apply.
 * Field-specific transforms preserve newer edits to all other fields. */
internal fun paperScanReviewEdit(queue:PaperScanQueue,target:PaperScanEditTarget,
    transform:(ScanEdits)->ScanEdits):PaperScanQueue?{
    if(!queue.valid()||!queue.review||queue.prepared.isNotEmpty()||
        queue.draftId!=target.draftId||queue.token!=target.token||
        queue.pages.getOrNull(queue.current)!=target.pageId||queue.edits.getOrNull(queue.current)!=target.encodedEdit)return null
    val next=transform(ScanEdits.decode(target.encodedEdit)).encode()
    return queue.copy(edits=queue.edits.toMutableList().also{it[queue.current]=next}).takeIf{it.valid()}
}

private data class PaperScanPreviewFrame(val identity:PaperScanPreviewIdentity,val bitmap:Bitmap)
@Composable internal fun PaperScannerPage(m:NotesModel,draftId:String,token:String,onClose:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val context=LocalContext.current;val scope=rememberCoroutineScope();val owner=LocalLifecycleOwner.current
    var pages by rememberSaveable(draftId){mutableStateOf(arrayListOf<String>())};var edits by rememberSaveable(draftId){mutableStateOf(arrayListOf<String>())}
    var current by rememberSaveable(draftId){mutableIntStateOf(0)};var review by rememberSaveable(draftId){mutableStateOf(false)};var replacing by rememberSaveable(draftId){mutableStateOf<Int?>(null)}
    var mode by rememberSaveable(draftId){mutableIntStateOf(0)};var auto by rememberSaveable(draftId){mutableStateOf(false)};var torch by rememberSaveable(draftId){mutableStateOf(false)}
    var active by remember{mutableStateOf(owner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))};var requested by rememberSaveable(draftId){mutableStateOf(false)};var granted by remember{mutableStateOf(ContextCompat.checkSelfPermission(context,Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED)}
    var permissionPending by rememberSaveable(draftId){mutableStateOf(false)};var closed by remember{mutableStateOf(false)}
    var ready by remember{mutableStateOf(false)};var cameraFailed by remember{mutableStateOf(false)};var canFlash by remember{mutableStateOf(false)};var flashBusy by remember{mutableStateOf(false)};var scannerSettings by rememberSaveable{mutableStateOf(false)};var working by remember{mutableStateOf(false)};var error by remember{mutableStateOf<String?>(null)};var found by remember{mutableStateOf<PaperDocumentBounds?>(null)}
    var fallbackId by rememberSaveable(draftId){mutableStateOf<String?>(null)}
    var pendingGalleryUri by rememberSaveable(token){mutableStateOf<String?>(null)}
    var pendingSystemCapture by rememberSaveable(token){mutableStateOf<String?>(null)}
    var discard by rememberSaveable{mutableStateOf(false)}
    var hydrated by remember(token){mutableStateOf(false)}
    val checkpoint=remember(token){PaperScanCheckpointCursor()}
    val reviewScroll=rememberScrollState()
    val reviewDebug=remember(token){AtomicInteger()}
    fun reviewEditDiagnostic(event:String){
        // Actual debug-only action lifecycle, bounded per live scanner.
        // No page/draft/ticket identifiers, content or edit values are logged.
        if(context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE !=0&&reviewDebug.getAndIncrement()<64)
            Log.d("PaperScanReview",event)
    }
    fun queue(prepared:List<Pair<String,String>> = emptyList())=PaperScanQueue(draftId,token,pages.toList(),edits.toList(),current.coerceIn(0,maxOf(0,pages.lastIndex)),review,replacing,prepared)
    fun ticketLive()=!closed&&m.draft?.draftId==draftId&&m.paperScanHandoffToken(draftId)==token
    suspend fun persist(next:PaperScanQueue,clearPrepared:Boolean=false)=withContext(NonCancellable){
        checkpoint.mutex.withLock{
            if(!ticketLive())throw PaperScanQueueChanged()
            withContext(Dispatchers.IO){PaperScanQueueStore.saveExpected(context,checkpoint.persisted,next,clearPrepared)}
            checkpoint.persisted=next
        }
    }
    suspend fun removeCheckpoint(requireLiveTicket:Boolean=false)=withContext(NonCancellable){
        checkpoint.mutex.withLock{
            if(requireLiveTicket&&!ticketLive())throw PaperScanQueueChanged()
            val exact=checkpoint.persisted?:throw PaperScanQueueChanged()
            withContext(Dispatchers.IO){PaperScanQueueStore.remove(context,exact)}
            checkpoint.persisted=null
        }
    }
    LaunchedEffect(token){
        try{
            val restored=withContext(Dispatchers.IO){PaperScanQueueStore.load(context,token)}
            if(!ticketLive())return@LaunchedEffect
            if(restored!=null){
                if(restored.draftId!=draftId||restored.token!=token)throw PaperScanQueueChanged()
                // A missing or changed original is not silently erased from
                // a recoverable marker; keep all readable originals intact.
                val originalsPresent=withContext(Dispatchers.IO){restored.pages.all{id->val f=paperScanFile(context,id);f.isFile&&!java.nio.file.Files.isSymbolicLink(f.toPath())}}
                if(!originalsPresent)throw IOException("One or more original scan pages are unavailable. Recovery is retained.")
                checkpoint.mutex.withLock{checkpoint.persisted=restored}
                val live=m.draft
                if(live!=null&&restored.committedIn(live)){
                    removeCheckpoint();closed=true;onClose();return@LaunchedEffect
                }
                pages=ArrayList(restored.pages);edits=ArrayList(restored.edits)
                current=restored.current;review=restored.review&&pages.isNotEmpty();replacing=restored.replacing
                // Prepared PDFs from an interrupted attempt are removable
                // only through the model's complete live/durable URI guards.
                if(restored.prepared.isNotEmpty()){
                    restored.prepared.forEach{(_,uri)->m.discardUnusedGrant(uri)}
                    persist(queue(),clearPrepared=true)
                }
            }else{
                if(pages.isNotEmpty())throw PaperScanQueueChanged()
                persist(queue())
            }
            hydrated=true
        }catch(e:Exception){
            if(e is kotlinx.coroutines.CancellationException)throw e
            error="The private scan checkpoint couldn't be opened. Your draft and original recovery files are kept."
        }
    }
    LaunchedEffect(hydrated,pages,edits,current,review,replacing,working){
        if(hydrated&&!working&&!closed)try{
            val snapshot=queue()
            withContext(NonCancellable){
                checkpoint.mutex.withLock{
                    // The older async effect may have been waiting on an
                    // accepted capture. Check live state again inside the
                    // serialized writer before any disk mutation.
                    if(!ticketLive()||working||snapshot!=queue())return@withLock
                    withContext(Dispatchers.IO){PaperScanQueueStore.saveExpected(context,checkpoint.persisted,snapshot)}
                    checkpoint.persisted=snapshot
                }
            }
        }catch(e:Exception){
            if(e is kotlinx.coroutines.CancellationException)throw e
            error="Couldn't update scan recovery. Original pages are kept."
        }
    }
    fun abandonPage(id:String){val referenced=runCatching{PaperScanQueueStore.load(context,token)?.pages?.contains(id)==true}.getOrDefault(true);if(!referenced)paperScanFile(context,id).delete()}
    suspend fun acceptPage(id:String){
        if(!ticketLive()||!hydrated){abandonPage(id);return}
        val index=replacing?.takeIf{it in pages.indices}
        if(index==null&&pages.size>=30){paperScanFile(context,id).delete();error="Up to 30 scanned pages are supported per session.";return}
        val previous=pages.toList();val nextPages=previous.toMutableList();val nextEdits=edits.toMutableList()
        if(index!=null){nextPages[index]=id;nextEdits[index]=ScanEdits().encode()}else{nextPages.add(id);nextEdits.add(ScanEdits().encode())}
        val nextIndex=index?:nextPages.lastIndex
        val next=PaperScanQueue(draftId,token,nextPages,nextEdits,nextIndex,true,null)
        persist(next)
        pages=ArrayList(nextPages);edits=ArrayList(nextEdits);current=nextIndex;replacing=null;review=true;auto=false;torch=false;error=null
        if(index!=null)paperScanFile(context,previous[index]).delete()
    }
    fun acceptBytes(bytes:ByteArray){
        if(!ticketLive()||working||!hydrated)return
        working=true;scope.launch{
            val id=UUID.randomUUID().toString();val file=paperScanFile(context,id)
            try{withContext(Dispatchers.IO){require(bytes.size in 1..20*1024*1024);FileOutputStream(file).use{it.write(bytes);it.fd.sync()};paperScanBitmap(file,128).recycle()};acceptPage(id)}
            catch(e:Exception){if(e !is PaperScanQueueChanged)abandonPage(id);if(e is kotlinx.coroutines.CancellationException)throw e;error=if(e is PaperScanQueueChanged)"Recovery changed. The captured original was kept."else"Couldn't read the captured page."}finally{working=false}
        }
    }
    val latestBytes by rememberUpdatedState<(ByteArray)->Unit>(::acceptBytes)
    val camera=remember(token){PaperCamera(context.applicationContext,{r,f,message->
        ready=r;canFlash=f;if(!r){torch=false;flashBusy=false};if(r)cameraFailed=false
        if(message!=null){error=message;if(!r)cameraFailed=true}
    },{latestBytes(it)})}
    DisposableEffect(owner,camera){
        val observer=LifecycleEventObserver{_,event->when(event){Lifecycle.Event.ON_RESUME->{active=true;granted=ContextCompat.checkSelfPermission(context,Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED};Lifecycle.Event.ON_PAUSE,Lifecycle.Event.ON_STOP->{active=false;camera.stop();found=null};else->Unit}}
        owner.lifecycle.addObserver(observer);onDispose{owner.lifecycle.removeObserver(observer);camera.dispose();closed=true}
    }
    LaunchedEffect(active,requested,granted,review,hydrated){if(active&&requested&&granted&&!review&&hydrated&&ticketLive())camera.start()else camera.stop()}
    val permission=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()){ok->
        val accepted=permissionPending;permissionPending=false;granted=ok
        if(ticketLive()&&accepted&&hydrated){requested=ok;if(!ok)error="Camera permission denied. Import an image or use the system camera."}
    }
    val gallery=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null&&ticketLive())pendingGalleryUri=uri.toString()
    }
    LaunchedEffect(pendingGalleryUri,hydrated){
        val location=pendingGalleryUri?.takeIf{hydrated}?:return@LaunchedEffect
        if(!ticketLive())return@LaunchedEffect
        working=true;val id=UUID.randomUUID().toString();val file=paperScanFile(context,id)
        try{withContext(Dispatchers.IO){val bitmap=decodePaperLocalImage(context,Uri.parse(location),4096,8_000_000);try{FileOutputStream(file).use{out->require(bitmap.compress(Bitmap.CompressFormat.JPEG,95,out));out.fd.sync()}}finally{bitmap.recycle()}};acceptPage(id);pendingGalleryUri=null}
        catch(e:Exception){if(e !is PaperScanQueueChanged)abandonPage(id);if(e is kotlinx.coroutines.CancellationException)throw e;pendingGalleryUri=null;error=if(e is PaperScanQueueChanged)"Recovery changed. The imported original was kept."else"Couldn't import the selected image."}finally{working=false}
    }
    val systemCamera=rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()){ok->
        val id=fallbackId;fallbackId=null
        if(id!=null){val file=paperScanFile(context,id);if(ok&&file.length()>0&&ticketLive())pendingSystemCapture=id else abandonPage(id)}
    }
    LaunchedEffect(pendingSystemCapture,hydrated){
        val id=pendingSystemCapture?.takeIf{hydrated}?:return@LaunchedEffect
        if(!ticketLive())return@LaunchedEffect
        working=true;val file=paperScanFile(context,id)
        try{withContext(Dispatchers.IO){paperScanBitmap(file,128).recycle()};acceptPage(id);pendingSystemCapture=null}
        catch(e:Exception){if(e !is PaperScanQueueChanged)abandonPage(id);if(e is kotlinx.coroutines.CancellationException)throw e;pendingSystemCapture=null;error=if(e is PaperScanQueueChanged)"Recovery changed. The captured original was kept."else"Camera image is unavailable."}finally{working=false}
    }
    fun discardExact(){
        if(working||m.busy||!hydrated||!ticketLive())return
        auto=false;working=true
        scope.launch{
            try{removeCheckpoint(requireLiveTicket=true);closed=true;onClose()}
            catch(e:Exception){if(e is kotlinx.coroutines.CancellationException)throw e;error="Scan recovery changed. Original pages were not discarded.";discard=false}
            finally{working=false}
        }
    }
    fun close(){
        if(working||m.busy)return
        auto=false
        if(!hydrated){closed=true;onClose();return}
        if(pages.isNotEmpty())discard=true else discardExact()
    }
    fun activate(){
        if(working||permissionPending||!hydrated||!ticketLive())return
        if(granted){
            if(requested&&cameraFailed&&active){
                // Only a new explicit tap retries native startup after
                // Camera2 genuinely reported an error. No prompt or
                // background activation is invented.
                camera.stop();cameraFailed=false;error=null;camera.start()
            }else{requested=true;cameraFailed=false;error=null}
        }else{permissionPending=true;try{permission.launch(Manifest.permission.CAMERA)}catch(_:Exception){permissionPending=false;error="Camera permission unavailable."}}
    }
    fun systemCapture(){
        if(working||!hydrated||fallbackId!=null||pages.size>=30&&replacing==null)return
        camera.stop();requested=false
        val id=UUID.randomUUID().toString();val f=paperScanFile(context,id)
        try{fallbackId=id;systemCamera.launch(FileProvider.getUriForFile(context,context.packageName+".editorfiles",f))}catch(_:Exception){fallbackId=null;f.delete();error="No system camera is available."}
    }
    LaunchedEffect(ready,auto,review,mode,active,scannerSettings,discard){
        var previous:PaperDocumentBounds?=null;var matching=0
        while(ready&&active&&!review&&!scannerSettings&&!discard){
            val sample=camera.sample()
            if(sample!=null){val result=try{findPaperDocument(sample,mode)}finally{sample.recycle()};found=result
                if(result!=null&&previous!=null&&result.distance(previous!!) < .035f&&camera.stable)matching++ else matching=0
                previous=result
                if(auto&&matching>=5&&!working&&pages.size<30){matching=0;if(camera.capture()){auto=false;error=null}}
            };delay(300)
        }
    }
    BackHandler{if(hydrated&&review&&!working)review=false else close()}
    if(hydrated&&review&&pages.isNotEmpty()){
        val index=current.coerceIn(pages.indices);val id=pages[index];val actualEdit=ScanEdits.decode(edits.getOrNull(index))
        fun samePage()=ticketLive()&&pages.getOrNull(current)==id
        fun update(transform:(ScanEdits)->ScanEdits){
            reviewEditDiagnostic("edit received")
            if(working||!samePage()||current !in edits.indices){
                reviewEditDiagnostic("edit rejected owner or page");return
            }
            // Capture the exact currently selected owner/page/edit before
            // applying the one intended field change. Never replace a
            // newer edit with a stale entire copy from previous composition.
            val before=queue()
            val target=PaperScanEditTarget(draftId,token,id,before.edits[before.current])
            val next=paperScanReviewEdit(before,target,transform)
            if(next==null||working||!samePage()||queue()!=before){
                reviewEditDiagnostic("edit rejected exact edit");return
            }
            if(next==before){reviewEditDiagnostic("edit no change");return}
            edits=ArrayList(next.edits)
            reviewEditDiagnostic("edit accepted")
        }
        // A real page switch disposes the previous page's actions as well
        // as its render slots. Preserve the actual review scroll lane so
        // small-screen users don't jump back to the top on every Next/Prev.
        key(token,id){
        PaperScanReview(p,context,id,current,pages.size,actualEdit,working,error,reviewScroll,ocrLanguage=m.paperOcrLanguage,
            onBack={if(!working)review=false},onPage={if(!working&&samePage())current=it.coerceIn(pages.indices)},onEdit=::update,
            onRetake={if(!working&&samePage()){replacing=current;review=false}},onAdd={if(!working&&samePage()&&pages.size<30){replacing=null;review=false}},onSave={
                if(working||m.busy||!samePage()||ScanEdits.decode(edits.getOrNull(current))!=actualEdit)return@PaperScanReview
                val snapshot=pages.toList();val choices=edits.toList();working=true;error=null
                scope.launch{
                    val saved=mutableListOf<NoteAttachment>()
                    try{
                        withContext(Dispatchers.IO){saved+=writePaperScanPdf(context,snapshot,choices)}
                        val preparedQueue=queue(saved.map{it.id to it.uri})
                        persist(preparedQueue)
                        if(!m.addPaperScanAttachments(draftId,token,saved))throw IOException("Draft changed.")
                        // Attachment is already durable. A cleanup conflict
                        // must not misreport the successful real PDF commit.
                        runCatching{removeCheckpoint()}
                        closed=true;pages=arrayListOf();edits=arrayListOf();onClose()
                    }catch(e:Exception){saved.forEach{m.discardUnusedGrant(it.uri)}
                        if(e is kotlinx.coroutines.CancellationException)throw e
                        runCatching{if(ticketLive()&&saved.isNotEmpty()&&checkpoint.persisted?.prepared==saved.map{it.id to it.uri})persist(queue(),clearPrepared=true)}
                        error=e.message?.takeIf{it.contains("10 MiB")}?: "Could not attach the complete PDF. Your scanned originals are kept."
                    }finally{working=false}
                }
            })
        }
    }else PaperPortraitPage(p,"paper-scanner"){
        Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.Center){
            PaperText("Scan document",p,17.2f,true,Modifier.padding(horizontal=102.dp),maxLines=2)
            PaperIconButton("X","Close scanner",p,Modifier.align(Alignment.CenterStart).padding(start=6.dp).testTag("paper-page-back"),enabled=!working,action=::close)
            Row(Modifier.align(Alignment.CenterEnd).padding(end=9.dp),verticalAlignment=Alignment.CenterVertically){
                PaperIconButton(if(torch)"Zap"else"ZapOff",if(torch)"Flash on"else"Flash off",p,Modifier.testTag("paper-scan-flash").semantics{selected=torch},enabled=ready&&canFlash&&!working&&!flashBusy,tint=if(torch)p.action else p.text){
                    flashBusy=true;camera.setFlash(!torch){applied->torch=applied;flashBusy=false}
                }
                PaperIconButton("Settings2","Scanner settings",p,Modifier.testTag("paper-scan-settings"),enabled=hydrated&&!working){scannerSettings=true}
            }
        }
        Box(Modifier.weight(1f).fillMaxWidth().padding(horizontal=12.dp).clip(RoundedCornerShape(12.dp)).background(if(ready)Color.Black else p.fill),contentAlignment=Alignment.Center){
            if(requested&&granted&&active)AndroidView(factory={TextureView(it).also(camera::bind)},modifier=Modifier.fillMaxSize().testTag(if(ready)"paper-camera-native-preview"else"paper-camera-opening"))
            if(ready){
                found?.let{bounds->Canvas(Modifier.fillMaxSize()){val l=bounds.left*size.width;val r=bounds.right*size.width;val t=bounds.top*size.height;val b=bounds.bottom*size.height;val len=24.dp.toPx();val sw=3.dp.toPx();listOf(Triple(Offset(l,t),Offset(l+len,t),Offset(l,t+len)),Triple(Offset(r,t),Offset(r-len,t),Offset(r,t+len)),Triple(Offset(l,b),Offset(l+len,b),Offset(l,b-len)),Triple(Offset(r,b),Offset(r-len,b),Offset(r,b-len))).forEach{(a,x,y)->drawLine(Color(0xffb99bff),a,x,sw);drawLine(Color(0xffb99bff),a,y,sw)}}}
                Box(Modifier.align(Alignment.TopCenter).padding(20.dp).clip(RoundedCornerShape(16.dp)).background(Color.Black.copy(alpha=.55f)).padding(horizontal=14.dp,vertical=9.dp)){PaperText(if(found!=null)"Hold steady"else"Align the document",p,13f,true,color=Color.White)}
            }else Column(Modifier.padding(22.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(10.dp)){
                GrapseePaperIcon("ScanLine",null,Modifier.size(48.dp),tint=p.action);PaperText(if(cameraFailed)"Camera unavailable"else if(requested)"Opening camera…"else"Scan a real document",p,17f,true);PaperText(error?:"Enable the device camera or import a local image.",p,13f,color=p.secondary,maxLines=4)
                PaperPrimary(p,if(cameraFailed)"Retry camera"else"Enable camera","paper-scan-activate",!permissionPending&&!working&&hydrated,"Scan",::activate)
                PaperTextAction(p,"System camera","paper-scan-system-camera",!working,::systemCapture)
            }
        }
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            Spacer(Modifier.height(14.dp));PaperSegment(p,listOf("Document","Receipt","Book"),mode,"paper-scan-mode"){mode=it}
            PaperText(when(mode){1->"Align the whole receipt within the frame.";2->"Flatten one page and align its edges.";else->"Align all four document edges."},p,12f,color=p.secondary)
            Row(Modifier.fillMaxWidth().heightIn(min=96.dp),horizontalArrangement=Arrangement.SpaceBetween,verticalAlignment=Alignment.CenterVertically){
                PaperIconButton("Images","Import image",p,Modifier.testTag("paper-scan-gallery"),size=28.dp,enabled=hydrated&&!working&&pages.size<30){gallery.launch(arrayOf("image/*"))}
                Box(Modifier.size(72.dp).testTag("paper-scan-shutter").clip(CircleShape).border(3.dp,p.action,CircleShape).clickable(enabled=hydrated&&!working&&(ready||!requested),role=Role.Button){if(ready)camera.capture()else activate()}.padding(6.dp),contentAlignment=Alignment.Center){Box(Modifier.fillMaxSize().clip(CircleShape).background(p.primaryFill))}
                Box(Modifier.size(48.dp).testTag("paper-scan-page-count").clickable(enabled=pages.isNotEmpty()){review=true},contentAlignment=Alignment.Center){PaperText(pages.size.toString(),p,17f,true)}
            }
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){PaperText("Auto capture",p,14f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,auto,ready&&!working&&(pages.size<30||replacing!=null),tag="paper-scan-auto"){auto=it}}
            if(error!=null&&ready)PaperText(error!!,p,12.5f,color=p.destructive,maxLines=3)
        }
    }
    if(scannerSettings)PaperPopupTheme(p){AlertDialog(onDismissRequest={scannerSettings=false},title={Text("Scanner settings")},text={Column(Modifier.verticalScroll(rememberScrollState())){
        PaperText("Document type",p,14.5f,true)
        listOf("Document","Receipt","Book").forEachIndexed{i,label->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-scan-settings-mode-$i").clickable(enabled=!working){mode=i},verticalAlignment=Alignment.CenterVertically){RadioButton(mode==i,onClick=null);Text(label)}}
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){PaperText("Auto capture",p,14f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,auto,ready&&!working&&(pages.size<30||replacing!=null),tag="paper-scan-settings-auto"){auto=it}}
        PaperText("Auto capture only runs while the real camera is active and a stable document is detected.",p,12.5f,color=p.secondary,maxLines=5)
        if(!ready)PaperTextAction(p,"Enable camera","paper-scan-settings-activate",!working){scannerSettings=false;activate()}
        PaperTextAction(p,"System camera","paper-scan-settings-system-camera",!working){scannerSettings=false;systemCapture()}
    }},confirmButton={TextButton(onClick={scannerSettings=false}){Text("Done")}})}
    if(discard)PaperPopupTheme(p){AlertDialog(onDismissRequest={discard=false},title={Text("Discard scans?")},text={Text("Only the current uncommitted scanner pages will be deleted. Your note remains unchanged.")},confirmButton={TextButton(enabled=!working,onClick=::discardExact){Text("Discard")}},dismissButton={TextButton(onClick={discard=false}){Text("Keep editing")}})}
}
@Composable private fun PaperScanReview(p:GrapseePaperPalette,context:Context,id:String,index:Int,count:Int,edits:ScanEdits,working:Boolean,error:String?,scroll:ScrollState,ocrLanguage:String,onBack:()->Unit,onPage:(Int)->Unit,onEdit:((ScanEdits)->ScanEdits)->Unit,onRetake:()->Unit,onAdd:()->Unit,onSave:()->Unit){
    val scope=rememberCoroutineScope()
    val originalIdentity=PaperScanPreviewIdentity(id)
    val frameIdentity=PaperScanPreviewIdentity(id,edits.encode())
    val latestFrameIdentity by rememberUpdatedState(frameIdentity)
    val latestOcrLanguage by rememberUpdatedState(ocrLanguage)
    val originalFrame by produceState<PaperScanPreviewFrame?>(null,originalIdentity){
        value=null
        value=withContext(Dispatchers.IO){runCatching{PaperScanPreviewFrame(originalIdentity,paperScanBitmap(paperScanFile(context,id),1800))}.getOrNull()}
    }
    val original=originalFrame?.takeIf{it.identity==originalIdentity}?.bitmap
    val renderedFrame by produceState<PaperScanPreviewFrame?>(null,frameIdentity,original){
        value=null
        value=original?.let{source->withContext(Dispatchers.Default){PaperScanPreviewFrame(frameIdentity,renderPaperScan(source,edits))}}
    }
    val result=renderedFrame?.takeIf{it.identity==frameIdentity}?.bitmap
    var crop by rememberSaveable(id){mutableStateOf(false)}
    var ocr by rememberSaveable(id,edits.encode(),ocrLanguage){mutableStateOf<String?>(null)}
    var ocrBusy by remember(id,edits,ocrLanguage){mutableStateOf(false)}
    PaperPortraitPage(p,"paper-scan-review"){
        PaperPageHeader(p,"Review scan",onBack,backEnabled=!working){PaperTextAction(p,if(working)"Saving…"else"Save PDF","paper-scan-save",!working&&result!=null,onSave)}
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(scroll).padding(horizontal=22.dp),horizontalAlignment=Alignment.CenterHorizontally){
            Spacer(Modifier.height(10.dp));val preview=result
            Box(Modifier.fillMaxWidth().heightIn(min=300.dp).aspectRatio(.78f).clip(RoundedCornerShape(8.dp)).background(p.fill),contentAlignment=Alignment.Center){
                if(preview!=null){Box(Modifier.fillMaxSize().testTag("paper-scan-page-$id")){Image(preview.asImageBitmap(),"Actual scanned page",Modifier.fillMaxSize().testTag("paper-scan-actual-page"),contentScale=ContentScale.Fit)}
                    Canvas(Modifier.fillMaxSize().testTag("paper-scan-review-boundary")){val scale=minOf(size.width/preview.width,size.height/preview.height);val w=preview.width*scale;val h=preview.height*scale;val l=(size.width-w)/2;val t=(size.height-h)/2;val r=l+w;val b=t+h;val corner=16.dp.toPx();val sw=2.dp.toPx();listOf(Triple(Offset(l,t),Offset(l+corner,t),Offset(l,t+corner)),Triple(Offset(r,t),Offset(r-corner,t),Offset(r,t+corner)),Triple(Offset(l,b),Offset(l+corner,b),Offset(l,b-corner)),Triple(Offset(r,b),Offset(r-corner,b),Offset(r,b-corner))).forEach{(o,x,y)->drawLine(p.action,o,x,sw);drawLine(p.action,o,y,sw)}}
                }
                else PaperText("Opening scanned page…",p,14f,color=p.secondary)
            }
            if(crop&&original!=null){val source=original
                if(source!=null)Box(Modifier.fillMaxWidth().aspectRatio(source.width.toFloat()/source.height).clip(RoundedCornerShape(6.dp))){
                    Image(source.asImageBitmap(),"Original for crop",Modifier.fillMaxSize(),contentScale=ContentScale.FillBounds)
                    Canvas(Modifier.fillMaxSize()){val l=edits.left*size.width;val t=edits.top*size.height;val r=edits.right*size.width;val b=edits.bottom*size.height;drawRect(p.action,Offset(l,t),androidx.compose.ui.geometry.Size(r-l,b-t),style=androidx.compose.ui.graphics.drawscope.Stroke(3.dp.toPx()))}
                }
                listOf("Left" to edits.left,"Top" to edits.top,"Right" to edits.right,"Bottom" to edits.bottom).forEachIndexed{i,(label,value)->PaperText(label,p,13f,modifier=Modifier.fillMaxWidth());Slider(value,{v->onEdit{live->when(i){0->live.copy(left=v.coerceAtMost(live.right-.05f));1->live.copy(top=v.coerceAtMost(live.bottom-.05f));2->live.copy(right=v.coerceAtLeast(live.left+.05f));else->live.copy(bottom=v.coerceAtLeast(live.top+.05f))}}},modifier=Modifier.fillMaxWidth().testTag("paper-scan-crop-$i"))}
                PaperTextAction(p,"Done","paper-scan-crop-done"){crop=false}
            }
            Spacer(Modifier.height(18.dp))
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(12.dp)){listOf("Original","Colour","Grey","B & W").forEachIndexed{i,label->
                val sampleIdentity=PaperScanPreviewIdentity(id,ScanEdits(filter=i).encode())
                val sampleFrame by produceState<PaperScanPreviewFrame?>(null,sampleIdentity,original){value=null;value=original?.let{source->withContext(Dispatchers.Default){val mini=Bitmap.createScaledBitmap(source,96,(96f*source.height/source.width).toInt().coerceAtLeast(1),true);val filtered=renderPaperScan(mini,ScanEdits(filter=i));if(filtered!==mini&&mini!==source)mini.recycle();PaperScanPreviewFrame(sampleIdentity,filtered)}}}
                val sample=sampleFrame?.takeIf{it.identity==sampleIdentity}?.bitmap
                Column(Modifier.width(76.dp).testTag("paper-scan-filter-$i").semantics{selected=edits.filter==i}.clickable(enabled=!working&&original!=null,role=Role.Button){onEdit{live->live.copy(filter=i)}}.padding(4.dp),horizontalAlignment=Alignment.CenterHorizontally){
                    Box(Modifier.size(58.dp,55.dp).clip(RoundedCornerShape(6.dp)).border(if(edits.filter==i)2.dp else .5.dp,if(edits.filter==i)p.action else p.divider,RoundedCornerShape(6.dp))){sample?.let{Image(it.asImageBitmap(),null,Modifier.fillMaxSize(),contentScale=ContentScale.Crop)}};PaperText(label,p,11.5f,color=if(edits.filter==i)p.action else p.secondary,maxLines=2)
                }
            }}
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp),horizontalArrangement=Arrangement.SpaceBetween,verticalAlignment=Alignment.CenterVertically){PaperIconButton("ChevronLeft","Previous page",p,Modifier.testTag("paper-scan-prev"),enabled=index>0&&!working){onPage(index-1)};PaperText("Page ${index+1} of $count",p,14f,true);PaperIconButton("ChevronRight","Next page",p,Modifier.testTag("paper-scan-next"),enabled=index+1<count&&!working){onPage(index+1)}}
            error?.let{PaperText(it,p,13f,color=p.destructive,maxLines=4)}
        }
        PaperRule(p);val actions=listOf(Triple("Retake","ScanLine",onRetake),Triple("Crop","Crop",{crop=!crop}),Triple("Rotate","RotateCw",{onEdit{live->live.copy(rotation=(live.rotation+90)%360)}}),Triple(if(ocrBusy)"Reading…"else"Text","TextSelect",{val image=result;if(image!=null&&!ocrBusy){ocrBusy=true;scope.launch{try{val text=withContext(Dispatchers.IO){AdvancedOfflineOcr.recognize(context,image,ocrLanguage)}.ifBlank{"No text recognized."};if(latestFrameIdentity==frameIdentity&&latestOcrLanguage==ocrLanguage)ocr=text}catch(e:Exception){if(e is kotlinx.coroutines.CancellationException)throw e;if(latestFrameIdentity==frameIdentity&&latestOcrLanguage==ocrLanguage)ocr="Offline text recognition unavailable for this page."}finally{ocrBusy=false}}}}),Triple("Add page","FilePlus",onAdd))
        Row(Modifier.fillMaxWidth().heightIn(min=64.dp),verticalAlignment=Alignment.CenterVertically){actions.forEachIndexed{i,(label,icon,action)->Column(Modifier.weight(1f).heightIn(min=48.dp).testTag(listOf("paper-scan-retake","paper-scan-crop","paper-scan-rotate","paper-scan-ocr","paper-scan-add-page")[i]).clickable(enabled=!working&&(i!=4||count<30)&&(i !in 1..2||original!=null)&&(i!=3||!ocrBusy&&result!=null),onClick=action),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){GrapseePaperIcon(icon,null,Modifier.size(21.dp),tint=p.text);Spacer(Modifier.height(5.dp));PaperText(label,p,11.2f,maxLines=2)}}}
        if(ocr!=null)PaperPopupTheme(p){AlertDialog(onDismissRequest={ocr=null},title={Text("Recognized text")},text={Column(Modifier.verticalScroll(rememberScrollState())){androidx.compose.foundation.text.selection.SelectionContainer{Text(ocr.orEmpty())}}},confirmButton={TextButton(onClick={ocr=null}){Text("Done")}})}
    }
}
