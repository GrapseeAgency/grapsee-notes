package com.grapsee.notes

import android.content.Context
import android.graphics.pdf.PdfRenderer
import android.media.MediaMetadataRetriever
import android.net.Uri
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.Locale

internal fun paperAttachmentBytes(a:NoteAttachment):String=when{a.size<1024L->"${a.size} B";a.size<1024L*1024->"${a.size/1024} KB";else->String.format(Locale.getDefault(),"%.1f MB",a.size/(1024.0*1024))}
/** Native local file metadata only. Never infer page count or duration from
 * a filename or a reference mockup; unreadable content retains real bytes. */
internal fun paperLocalAttachmentMetadata(context:Context,a:NoteAttachment):String?{
    val uri=Uri.parse(a.uri)
    if(uri.scheme!="content")return null
    if(a.mime=="application/pdf"||a.name.endsWith(".pdf",true)){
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
@Composable internal fun paperAttachmentMetadata(a:NoteAttachment):String{
    val context=LocalContext.current.applicationContext
    val actual by produceState<String?>(null,a.id,a.uri,a.size,a.mime,a.name){
        value=null
        value=try{withContext(Dispatchers.IO){paperLocalAttachmentMetadata(context,a)}}catch(e:CancellationException){throw e}catch(_:Exception){null}
    }
    return actual?:paperAttachmentBytes(a)
}
