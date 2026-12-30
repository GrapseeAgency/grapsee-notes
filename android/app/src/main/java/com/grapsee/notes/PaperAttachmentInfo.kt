package com.grapsee.notes

import android.content.Context
import android.graphics.pdf.PdfRenderer
import android.media.MediaMetadataRetriever
import android.net.Uri
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.util.Locale

// The native PDF metadata decoder is accessed by one metadata request at a
// time. Waiting for the next request is cancellable, not a blocking UI lock.
private val paperPdfMetadataDecoder=Mutex()
internal class PaperAttachmentMetadataRequest(val attachment:NoteAttachment,val attempt:Int)
internal data class PaperAttachmentMetadataReceipt(val request:PaperAttachmentMetadataRequest,val label:String?)
internal fun PaperAttachmentMetadataReceipt?.forRequest(request:PaperAttachmentMetadataRequest)=
    this?.takeIf{it.request===request}
internal data class PaperAttachmentMetadataUi(val label:String,val retry:(()->Unit)?=null)

internal suspend fun paperReadAttachmentMetadataBounded(
    read:suspend ()->String?,
    pause:suspend (Long)->Unit={delay(it)}
):String?{
    repeat(3){attempt->
        currentCoroutineContext().ensureActive()
        val actual=try{read()}catch(e:CancellationException){throw e}catch(_:Exception){null}
        currentCoroutineContext().ensureActive()
        if(actual!=null)return actual
        if(attempt<2)pause(if(attempt==0)120L else 360L)
    }
    return null
}

private fun paperHasLocalPdfMetadata(a:NoteAttachment)=a.mime=="application/pdf"||a.name.endsWith(".pdf",true)
internal fun paperAttachmentBytes(a:NoteAttachment):String=when{a.size<1024L->"${a.size} B";a.size<1024L*1024->"${a.size/1024} KB";else->String.format(Locale.getDefault(),"%.1f MB",a.size/(1024.0*1024))}
/** Native local file metadata only. Never infer page count or duration from
 * a filename or a reference mockup; unreadable content retains real bytes. */
internal fun paperLocalAttachmentMetadata(context:Context,a:NoteAttachment):String?{
    val uri=Uri.parse(a.uri)
    if(uri.scheme!="content")return null
    if(paperHasLocalPdfMetadata(a)){
        val fd=context.contentResolver.openFileDescriptor(uri,"r")?:return null
        return try{PdfRenderer(fd).use{pdf->"${pdf.pageCount} ${if(pdf.pageCount==1)"page"else"pages"}"}}
        catch(e:Exception){runCatching{fd.close()};null}
    }
    if(a.mime.startsWith("audio/")){
        val reader=MediaMetadataRetriever()
        return try{reader.setDataSource(context,uri);val ms=reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()?.takeIf{it>=0}?:return null
            String.format(Locale.ROOT,"%02d:%02d",ms/60_000,(ms/1000)%60)}catch(_:Exception){null}finally{runCatching{reader.release()}}
    }
    return null
}
@Composable internal fun paperAttachmentMetadata(a:NoteAttachment):PaperAttachmentMetadataUi{
    val context=LocalContext.current.applicationContext
    val supported=Uri.parse(a.uri).scheme=="content"&&(paperHasLocalPdfMetadata(a)||a.mime.startsWith("audio/"))
    if(!supported)return PaperAttachmentMetadataUi(paperAttachmentBytes(a))
    var attempt by remember(a){mutableIntStateOf(0)}
    val request=remember(a,attempt){PaperAttachmentMetadataRequest(a,attempt)}
    val result by produceState<PaperAttachmentMetadataReceipt?>(null,request){
        val actual=withContext(Dispatchers.IO){
            paperReadAttachmentMetadataBounded({
                if(paperHasLocalPdfMetadata(a))paperPdfMetadataDecoder.withLock{paperLocalAttachmentMetadata(context,a)}
                else paperLocalAttachmentMetadata(context,a)
            })
        }
        value=PaperAttachmentMetadataReceipt(request,actual)
    }
    // A restarted producer may retain its earlier value until it runs. A
    // label (or a failed-state Retry) belongs only to this exact attachment
    // record and current request instance, never an earlier visit to a row.
    val current=result.forRequest(request)
    val retry:(()->Unit)?=if(current!=null&&current.label==null){ {if(attempt==request.attempt)attempt++} }else null
    return PaperAttachmentMetadataUi(current?.label?:paperAttachmentBytes(a),retry)
}
