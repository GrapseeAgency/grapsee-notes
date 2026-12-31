package com.grapsee.notes

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas as NativeCanvas
import android.graphics.Color as NativeColor
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.BackHandler
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream
import java.io.InputStream
import java.security.MessageDigest
import java.text.DateFormat
import java.util.Date
import java.util.UUID

internal data class PaperAttachmentRow(val note:Note,val attachment:NoteAttachment)
/** Reference-only noninteractive spacing. Do not spend the safe content
 * viewport on decorative gaps when a keyboard, large text, or compact
 * window is actually active. Native touch targets remain unchanged. */
@Composable internal fun paperCMeasuredOptics():Boolean{
    val configuration=LocalConfiguration.current
    val density=LocalDensity.current
    return configuration.screenWidthDp>=380&&configuration.screenHeightDp>=800&&
        density.fontScale<=1.05f&&WindowInsets.ime.getBottom(density)==0
}
internal fun paperAttachmentKind(a:NoteAttachment):NoteAttachmentKind=when{
    a.sourceKind==NoteAttachmentKind.SCAN->NoteAttachmentKind.SCAN
    a.sourceKind==NoteAttachmentKind.DRAWING->NoteAttachmentKind.DRAWING
    isDrawingNoteAttachment(a)->NoteAttachmentKind.DRAWING
    a.mime.startsWith("image/")->NoteAttachmentKind.IMAGE
    a.mime.startsWith("audio/")->NoteAttachmentKind.AUDIO
    else->NoteAttachmentKind.FILE
}
private fun sortedPaperAttachments(notes:List<Note>,sort:Int):List<PaperAttachmentRow>{
    val rows=notes.flatMap{n->n.attachments.map{PaperAttachmentRow(n,it)}}
    return when(sort){1->rows.sortedWith(compareBy<PaperAttachmentRow>{it.attachment.name.lowercase(java.util.Locale.ROOT)}.thenBy{it.attachment.id});2->rows.sortedWith(compareByDescending<PaperAttachmentRow>{it.attachment.size}.thenBy{it.attachment.id});else->rows.sortedWith(compareByDescending<PaperAttachmentRow>{it.attachment.addedAt?:it.note.updated}.thenBy{it.attachment.id})}
}
private fun mediaIcon(a:NoteAttachment)=when(paperAttachmentKind(a)){NoteAttachmentKind.IMAGE->"Image";NoteAttachmentKind.SCAN->"ScanText";NoteAttachmentKind.AUDIO->"AudioLines";NoteAttachmentKind.DRAWING->"PenTool";else->if(a.mime=="application/pdf")"FileText"else"Paperclip"}
/** The pigment follows the actual media kind. A scanned PDF is still a
 * scan, rather than being coloured like an ordinary PDF by its suffix. */
internal fun paperAttachmentPigment(p:GrapseePaperPalette,a:NoteAttachment):Color=when(paperAttachmentKind(a)){
    NoteAttachmentKind.SCAN->p.blue
    NoteAttachmentKind.FILE->if(a.mime=="application/pdf")p.destructive else p.action
    else->p.action
}
internal fun decodePaperLocalImage(context:Context,uri:Uri,limit:Int=2048,maxPixels:Long=4_194_304):Bitmap {
    val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
    val input=context.contentResolver.openInputStream(uri)?:throw IOException("Image is unavailable.");input.use{BitmapFactory.decodeStream(it,null,bounds)}
    require(bounds.outWidth>0&&bounds.outHeight>0)
    var sample=1
    while(maxOf(bounds.outWidth,bounds.outHeight)/sample>limit||bounds.outWidth.toLong()*bounds.outHeight/sample/sample>maxPixels)sample*=2
    val bitmap=context.contentResolver.openInputStream(uri)?.use{BitmapFactory.decodeStream(it,null,BitmapFactory.Options().apply{inSampleSize=sample;inPreferredConfig=Bitmap.Config.ARGB_8888})}?:throw IOException("The image could not be decoded.")
    val orientation=runCatching{context.contentResolver.openInputStream(uri)?.use{android.media.ExifInterface(it).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION,android.media.ExifInterface.ORIENTATION_NORMAL)}}.getOrNull()?:android.media.ExifInterface.ORIENTATION_NORMAL
    val matrix=android.graphics.Matrix()
    when(orientation){android.media.ExifInterface.ORIENTATION_ROTATE_90->matrix.postRotate(90f);android.media.ExifInterface.ORIENTATION_ROTATE_180->matrix.postRotate(180f);android.media.ExifInterface.ORIENTATION_ROTATE_270->matrix.postRotate(270f);android.media.ExifInterface.ORIENTATION_FLIP_HORIZONTAL->matrix.postScale(-1f,1f);android.media.ExifInterface.ORIENTATION_FLIP_VERTICAL->matrix.postScale(1f,-1f);android.media.ExifInterface.ORIENTATION_TRANSPOSE->{matrix.postRotate(90f);matrix.postScale(-1f,1f)};android.media.ExifInterface.ORIENTATION_TRANSVERSE->{matrix.postRotate(270f);matrix.postScale(-1f,1f)}}
    return if(matrix.isIdentity)bitmap else Bitmap.createBitmap(bitmap,0,0,bitmap.width,bitmap.height,matrix,true).also{if(it!==bitmap)bitmap.recycle()}
}
private data class MediaBitmap(val bitmap:Bitmap?,val unavailable:Boolean=false,val pageCount:Int=0,val retry:(()->Unit)?=null)
internal data class PaperAttachmentDecodeIdentity(val attachment:NoteAttachment,val page:Int,val limit:Int)
internal class PaperAttachmentPreviewRequest(val identity:PaperAttachmentDecodeIdentity,val attempt:Int)
internal data class PaperAttachmentPreviewReceipt<T>(val request:PaperAttachmentPreviewRequest,val result:T)
internal fun <T> PaperAttachmentPreviewReceipt<T>?.forRequest(request:PaperAttachmentPreviewRequest)=this?.takeIf{it.request===request}
// Real native image decodes may compete for a provider stream and bitmap
// allocations when a thumbnail row enters composition together. Queue them
// cancellably off the UI thread; retry only the genuine bounded decode.
private val paperImagePreviewDecoder=Mutex()
internal suspend fun <T:Any> paperReadImagePreviewBounded(
    read:suspend ()->T?, pause:suspend (Long)->Unit={delay(it)}
):T?{
    repeat(3){attempt->
        currentCoroutineContext().ensureActive()
        val actual=try{read()}catch(e:CancellationException){throw e}catch(_:Exception){null}
        currentCoroutineContext().ensureActive()
        if(actual!=null)return actual
        if(attempt<2)pause(if(attempt==0)120L else 360L)
    }
    return null
}
@Composable private fun paperMediaBitmap(a:NoteAttachment,page:Int=0,limit:Int=1800):MediaBitmap{
    val context=LocalContext.current.applicationContext
    val identity=PaperAttachmentDecodeIdentity(a,page,limit)
    val image=a.mime.startsWith("image/")
    var attempt by remember(identity){mutableIntStateOf(0)}
    val request=remember(identity,attempt){PaperAttachmentPreviewRequest(identity,attempt)}
    val currentRequest by rememberUpdatedState(request)
    val frame by produceState<PaperAttachmentPreviewReceipt<MediaBitmap>?>(null,request){
        val decoded=try{withContext(Dispatchers.IO){
            if(image){
                val actual=paperReadImagePreviewBounded({
                    paperImagePreviewDecoder.withLock{decodePaperLocalImage(context,Uri.parse(a.uri),limit)}
                })
                MediaBitmap(actual,unavailable=actual==null)
            }
            else if(a.mime=="application/pdf"||a.name.endsWith(".pdf",true)){
                val fd=context.contentResolver.openFileDescriptor(Uri.parse(a.uri),"r")?:throw IOException("PDF is unavailable.")
                val renderer=try{PdfRenderer(fd)}catch(e:Exception){fd.close();throw e}
                renderer.use{pdf->val count=pdf.pageCount;if(page !in 0 until count)return@use MediaBitmap(null,true,count);pdf.openPage(page).use{source->
                    val ratio=minOf(1f,limit.toFloat()/maxOf(source.width,source.height));val bitmap=Bitmap.createBitmap((source.width*ratio).toInt().coerceAtLeast(1),(source.height*ratio).toInt().coerceAtLeast(1),Bitmap.Config.ARGB_8888)
                    bitmap.eraseColor(NativeColor.WHITE);source.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);MediaBitmap(bitmap,pageCount=count)
                }}
            }else MediaBitmap(null,true)
        }}catch(e:CancellationException){throw e}catch(_:Exception){MediaBitmap(null,true)}
        currentCoroutineContext().ensureActive()
        value=PaperAttachmentPreviewReceipt(request,decoded)
    }
    // A previous receipt can remain in produceState until the new native
    // request runs. Neither pixels nor failure actions belong to a different
    // source, page, visit or retry, even if the attachment ID is the same.
    val current=frame.forRequest(request)?.result?:return MediaBitmap(null)
    return if(image&&current.unavailable)current.copy(retry={if(currentRequest===request&&attempt==request.attempt)attempt++})else current
}
@Composable private fun PaperAttachmentThumb(p:GrapseePaperPalette,a:NoteAttachment,modifier:Modifier){
    val preview=paperMediaBitmap(a,limit=360);val bitmap=preview.bitmap
    Box(modifier.clip(RoundedCornerShape(11.dp)).background(p.fill),contentAlignment=Alignment.Center){
        if(bitmap!=null)Image(bitmap.asImageBitmap(),a.name,Modifier.fillMaxSize().testTag("paper-attachment-decoded-"+a.id),contentScale=ContentScale.Crop)
        else GrapseePaperIcon(mediaIcon(a),if(preview.unavailable)"Preview unavailable: ${a.name}"else"Opening ${a.name}",Modifier.size(25.dp),tint=paperAttachmentPigment(p,a))
    }
}
@Composable internal fun PaperAttachmentsPage(m:NotesModel,onBack:()->Unit,onOpen:(NoteAttachment)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());var query by rememberSaveable{mutableStateOf("")};var filter by rememberSaveable{mutableIntStateOf(0)};var sort by rememberSaveable{mutableIntStateOf(0)};var sortMenu by rememberSaveable{mutableStateOf(false)};var filterMenu by rememberSaveable{mutableStateOf(false)};var selecting by rememberSaveable{mutableStateOf(false)};var chosen by rememberSaveable{mutableStateOf(arrayListOf<String>())};var confirm by remember{mutableStateOf<Pair<NotebookSnapshot,List<Pair<String,String>>>?>(null)};var removePending by remember{mutableStateOf<List<Pair<String,String>>?>(null)};var failure by remember{mutableStateOf<String?>(null)};var menu by rememberSaveable{mutableStateOf<String?>(null)};var menuTarget by remember{mutableStateOf<PaperAttachmentRow?>(null)};val selectionTargets=remember{mutableStateMapOf<String,PaperAttachmentRow>()};val context=LocalContext.current
    LaunchedEffect(removePending,m.busy,m.notes,m.lastMutation){val pending=removePending;if(pending!=null&&!m.busy){if(pending.none{(n,a)->m.notes.any{it.id==n&&it.attachments.any{x->x.id==a}}}){chosen=arrayListOf();selecting=false;removePending=null}else if(m.lastMutation?.operation=="remove-attachments"&&m.lastMutation?.state==NotesMutationState.FAILED){failure=m.error?:"Could not remove the selected attachments.";removePending=null}}}
    val rows=sortedPaperAttachments(m.notes,sort)
    val filtered=rows.filter{row->row.attachment.name.contains(query,true)||row.note.displayTitle.contains(query,true)}.filter{row->when(filter){1->paperAttachmentKind(row.attachment)==NoteAttachmentKind.IMAGE;2->paperAttachmentKind(row.attachment)==NoteAttachmentKind.FILE;3->paperAttachmentKind(row.attachment)==NoteAttachmentKind.SCAN;4->paperAttachmentKind(row.attachment)==NoteAttachmentKind.AUDIO;5->paperAttachmentKind(row.attachment)==NoteAttachmentKind.DRAWING;else->true}}
    val images=filtered.filter{paperAttachmentKind(it.attachment)==NoteAttachmentKind.IMAGE}
    fun key(row:PaperAttachmentRow)=row.note.id+":"+row.attachment.id
    fun selectedExact():List<PaperAttachmentRow>?{
        val live=rows.filter{key(it) in chosen}
        if(live.size!=chosen.size||live.any{row->selectionTargets[key(row)]?.let{old->old.attachment==row.attachment&&old.note.id==row.note.id}!=true}){failure="Selected files changed. Select them again.";return null}
        return live
    }
    fun tap(row:PaperAttachmentRow){if(selecting){val k=key(row);if(k in chosen){chosen=ArrayList(chosen-k);selectionTargets.remove(k)}else{chosen=ArrayList(chosen+k);selectionTargets[k]=row}}else if(isDrawingNoteAttachment(row.attachment))onOpen(row.attachment)else m.showExpanded(ExpandedDestination.AttachmentPreview(row.note.id,row.attachment.id,sort))}
    val measured=paperCMeasuredOptics()
    PaperPortraitPage(p,"paper-attachments",receiptInTabs=!selecting){
        PaperPageHeader(p,"Attachments",onBack){PaperTextAction(p,if(selecting)"Done"else"Select","paper-attachments-select"){selecting=!selecting;chosen=arrayListOf();selectionTargets.clear()}}
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            if(measured)Spacer(Modifier.height(14.dp))
            PaperInputField(p,query,{query=it},"Search attachments","paper-attachments-query","Search"){
            Box{PaperIconButton("SlidersHorizontal","Attachment filters",p,Modifier.testTag("paper-attachments-filter-options"),size=19.dp){filterMenu=true}
                PaperDropdownMenu(p,filterMenu,{filterMenu=false}){listOf("All","Photos","Files","Scans","Audio","Drawings").forEachIndexed{i,label->DropdownMenuItem(text={Text(label)},leadingIcon={if(i==filter)GrapseePaperIcon("Check",null,tint=p.action)},onClick={filter=i;filterMenu=false})}}
            }
        }
            if(measured)Spacer(Modifier.height(8.dp))
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(8.dp)){
            listOf("All","Photos","Files","Scans","Audio","Drawings").forEachIndexed{i,label->Box(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("paper-attachments-filter-$i").clickable{filter=i}.semantics{selected=filter==i},contentAlignment=Alignment.Center){Box(Modifier.clip(RoundedCornerShape(14.dp)).background(if(filter==i)p.tint else p.fill).padding(horizontal=12.dp,vertical=9.dp)){PaperText(label,p,12.8f,color=if(filter==i)p.action else p.secondary)}}}
        }}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            if(images.isNotEmpty()){
                item("images-heading"){if(measured)Spacer(Modifier.height(14.dp));Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){PaperText("Images",p,19f,true,Modifier.weight(1f));if(filter==0)PaperTextAction(p,"View all","paper-attachments-view-images"){filter=1};Box{PaperIconButton("ArrowDownWideNarrow","Sort attachments",p,Modifier.testTag("paper-attachments-sort"),size=19.dp){sortMenu=true};PaperDropdownMenu(p,sortMenu,{sortMenu=false}){listOf("Last added","Name","Size").forEachIndexed{i,label->DropdownMenuItem(text={Text(label)},onClick={sort=i;sortMenu=false})}}}};if(measured)Spacer(Modifier.height(12.dp))}
                items((if(filter==0)images.take(3)else images).chunked(3),key={"images-"+key(it.first())}){row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(9.dp)){
                    row.forEach{media->key(media.note.id,media.attachment.id){Box(Modifier.weight(1f).height(117.dp).testTag("paper-attachment-image-${media.attachment.id}").clickable{tap(media)}){
                        PaperAttachmentThumb(p,media.attachment,Modifier.fillMaxSize())
                        if(selecting)Box(Modifier.align(Alignment.BottomEnd).padding(5.dp).clip(RoundedCornerShape(8.dp)).background(p.surface)){Checkbox(key(media) in chosen,onCheckedChange=null)}
                    }}};repeat(3-row.size){Spacer(Modifier.weight(1f))}
                };Spacer(Modifier.height(8.dp))}
            }
            if(filter!=1)item("recent"){if(measured&&images.isNotEmpty())Spacer(Modifier.height(3.dp));Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(top=if(images.isNotEmpty())20.dp else 0.dp),verticalAlignment=Alignment.CenterVertically){PaperText(if(filter==0)"Recent files"else listOf("","Photos","Files","Scans","Audio","Drawings")[filter],p,19f,true,Modifier.weight(1f));if(images.isEmpty())Box{PaperIconButton("ArrowDownWideNarrow","Sort attachments",p,Modifier.testTag("paper-attachments-sort"),size=19.dp){sortMenu=true};PaperDropdownMenu(p,sortMenu,{sortMenu=false}){listOf("Last added","Name","Size").forEachIndexed{i,label->DropdownMenuItem(text={Text(label)},onClick={sort=i;sortMenu=false})}}}};if(measured&&images.isNotEmpty())Spacer(Modifier.height(13.dp))}
            items(if(filter==1)emptyList()else filtered.filter{paperAttachmentKind(it.attachment)!=NoteAttachmentKind.IMAGE},key={key(it)}){row->val a=row.attachment
                val metadata=paperAttachmentMetadata(a)
                Row(Modifier.fillMaxWidth().heightIn(min=76.dp).testTag("paper-attachment-${a.id}").clickable(role=Role.Button){tap(row)},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){
                    val pigment=paperAttachmentPigment(p,a)
                    Box(Modifier.size(44.dp).clip(RoundedCornerShape(12.dp)).background(pigment.copy(alpha=34f/255f)),contentAlignment=Alignment.Center){GrapseePaperIcon(mediaIcon(a),null,Modifier.size(22.dp),tint=pigment)}
                    Column(Modifier.weight(1f)){PaperText(a.name,p,14.8f,true,maxLines=2);PaperText(metadata.label+" · "+row.note.displayTitle,p,12.1f,color=p.secondary,maxLines=2)
                        a.addedAt?.let{PaperText(DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(it)),p,11f,color=p.muted)}
                    }
                    if(selecting)Checkbox(key(row) in chosen,onCheckedChange=null)else Box{PaperIconButton("Ellipsis","Attachment options",p,Modifier.testTag("paper-attachment-options-${a.id}"),size=20.dp){menu=key(row);menuTarget=row};PaperDropdownMenu(p,menu==key(row),{menu=null}){
                        metadata.retry?.let{retry->DropdownMenuItem(text={Text("Retry file details")},modifier=Modifier.testTag("paper-attachment-metadata-retry-${a.id}"),onClick={menu=null;if(menuTarget?.attachment==row.attachment&&menuTarget?.note?.id==row.note.id&&m.notes.any{it.id==row.note.id&&row.attachment in it.attachments})retry()else failure="Attachment changed. Open options again."})}
                        DropdownMenuItem(text={Text("Open")},onClick={menu=null;if(menuTarget?.attachment==row.attachment&&menuTarget?.note?.id==row.note.id)tap(row)else failure="Attachment changed. Open options again."})
                        DropdownMenuItem(text={Text("Open note")},onClick={menu=null;if(menuTarget?.note?.id==row.note.id&&menuTarget?.attachment==row.attachment)m.showExpanded(ExpandedDestination.Detail(row.note.id))else failure="Attachment changed. Open options again."})
                        DropdownMenuItem(text={Text("Share file")},onClick={menu=null;if(menuTarget?.note?.id!=row.note.id||menuTarget?.attachment!=row.attachment)failure="Attachment changed. Open options again."else try{context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType(a.mime).putExtra(Intent.EXTRA_STREAM,Uri.parse(a.uri)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),"Share attachment"))}catch(_:Exception){failure="No sharing app is available."}})
                        DropdownMenuItem(text={Text("Remove",color=p.destructive)},onClick={menu=null;if(menuTarget?.note?.id==row.note.id&&menuTarget?.attachment==row.attachment)confirm=m.snapshot() to listOf(row.note.id to a.id)else failure="Attachment changed. Open options again."})
                    }}
                };PaperRule(p,Modifier.padding(start=57.dp))
            }
            if(filtered.isEmpty())item("empty"){PaperText("No matching attachments.",p,14f,color=p.secondary)}
            item("tail"){Spacer(Modifier.height(18.dp))}
        }
        if(selecting)Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){PaperTextAction(p,"Share ${chosen.size} selected","paper-attachment-share-selection",chosen.isNotEmpty()&&!m.busy){val actual=selectedExact();if(actual!=null)try{val uris=ArrayList(actual.map{Uri.parse(it.attachment.uri)});context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND_MULTIPLE).setType("*/*").putParcelableArrayListExtra(Intent.EXTRA_STREAM,uris).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),"Share attachments"))}catch(_:Exception){failure="No sharing app is available."}else failure="The selected files changed."};failure?.let{PaperText(it,p,13f,color=p.destructive)};PaperPrimary(p,"Remove ${chosen.size} selected","paper-attachment-delete-selection",chosen.isNotEmpty()&&!m.busy&&removePending==null,"Trash2"){val actual=selectedExact()?.map{it.note.id to it.attachment.id};if(actual!=null)confirm=m.snapshot() to actual}}
        else PaperTabs(m,p,"more",{m.open(null)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    if(failure!=null&&!selecting)PaperPopupTheme(p){AlertDialog(onDismissRequest={failure=null},title={Text("Attachment needs attention")},text={Text(failure.orEmpty())},confirmButton={TextButton(onClick={failure=null}){Text("Done")}})}
    confirm?.let{(snapshot,selected)->PaperPopupTheme(p){AlertDialog(onDismissRequest={confirm=null},title={Text("Remove ${selected.size} attachments?")},text={Text("Remove only the selected attachments from their notes. External original files are not changed.")},confirmButton={TextButton(onClick={if(m.removePaperAttachments(snapshot,selected)){removePending=selected;confirm=null}else{failure="The notebook changed. Review your selection again.";confirm=null}},enabled=!m.busy){Text("Remove")}},dismissButton={TextButton(onClick={confirm=null}){Text("Cancel")}})}}

}
internal fun writePaperImage(context:Context,bitmap:Bitmap,name:String,kind:NoteAttachmentKind):NoteAttachment{
    val dir=File(context.filesDir,"editor-media").apply{mkdirs()};val f=File(dir,UUID.randomUUID().toString()+".jpg")
    try{
        FileOutputStream(f).use{out->if(!bitmap.compress(Bitmap.CompressFormat.JPEG,92,out))throw IOException("Image write failed.");out.fd.sync()}
        require(f.length() in 1..10L*1024*1024)
        val uri=FileProvider.getUriForFile(context,context.packageName+".editorfiles",f)
        return NoteAttachment(UUID.randomUUID().toString(),name,"image/jpeg",f.length(),uri.toString(),System.currentTimeMillis(),kind)
    }catch(e:Exception){f.delete();throw e}
}
/** Metadata-only ticket for the actual explicit copy request. The digest
 * freezes the chosen source bytes before showing the native document picker.
 * A replaced same-ID file or stale route may never export to that destination. */
internal data class PaperAttachmentCopyTicket(val noteId:String,val attachment:NoteAttachment,val sort:Int,val digest:String){
    fun matches(route:ExpandedDestination?,notes:List<Note>):Boolean=
        route==ExpandedDestination.AttachmentPreview(noteId,attachment.id,sort)&&notes.any{it.id==noteId&&attachment in it.attachments}
    fun encode():ArrayList<String> =arrayListOf("paper-copy-v1",sort.toString(),digest).apply{addAll(encodePendingAttachments(listOf(noteId to attachment)))}
    companion object{
        fun decode(fields:List<String>?):PaperAttachmentCopyTicket?{
            val values=fields?:return null
            if(values.firstOrNull()!="paper-copy-v1"||values.size<4)return null
            val sort=values[1].toIntOrNull()?.takeIf{it in 0..2}?:return null
            val digest=values[2].takeIf{it.matches(Regex("[0-9a-f]{64}"))}?:return null
            val payload=values.drop(3)
            val actual=decodePendingAttachments(payload).singleOrNull()?:return null
            if(encodePendingAttachments(listOf(actual))!=payload)return null
            return PaperAttachmentCopyTicket(actual.first,actual.second,sort,digest)
        }
    }
}
internal class PaperAttachmentCopyMismatch(message:String):IOException(message)
internal fun paperAttachmentDigest(source:InputStream,expectedSize:Long,copy:OutputStream?=null):String=
    paperAttachmentDigestInternal(source,expectedSize,copy,false)
private fun paperAttachmentExactDigest(source:InputStream,expectedSize:Long,copy:OutputStream?=null):String=
    paperAttachmentDigestInternal(source,expectedSize,copy,true)
private fun paperAttachmentDigestInternal(source:InputStream,expectedSize:Long,copy:OutputStream?,exactSize:Boolean):String{
    require(expectedSize>=0L)
    val digest=MessageDigest.getInstance("SHA-256")
    // Preserve the existing unknown-size budget and larger stored originals.
    // A frozen working copy/readback instead has a known exact byte count.
    val limit=if(exactSize)expectedSize else maxOf(10L*1024*1024,expectedSize)
    var total=0L
    source.use{input->val buffer=ByteArray(32768);while(true){val n=input.read(buffer);if(n<0)break
        if(n==0)throw PaperAttachmentCopyMismatch("Attachment stream made no progress.")
        if(n.toLong()>limit-total)throw PaperAttachmentCopyMismatch("Attachment byte count changed.")
        total+=n;digest.update(buffer,0,n);copy?.write(buffer,0,n)
    }}
    if((exactSize||expectedSize>0L)&&total!=expectedSize)throw PaperAttachmentCopyMismatch("Attachment byte count changed.")
    return digest.digest().joinToString(""){"%02x".format(it.toInt() and 255)}
}
private fun paperAttachmentSourceDigest(context:Context,a:NoteAttachment,copy:OutputStream?=null):String{
    val source=context.contentResolver.openInputStream(Uri.parse(a.uri))?:throw IOException("Original attachment unavailable.")
    return paperAttachmentDigest(source,a.size,copy)
}
internal fun paperAttachmentCopyStage(context:Context,ticket:PaperAttachmentCopyTicket):File{
    val file=File.createTempFile("paper-copy-",".part",context.cacheDir)
    try{
        val digest=FileOutputStream(file).use{out->paperAttachmentSourceDigest(context,ticket.attachment,out).also{out.fd.sync()}}
        if(digest!=ticket.digest)throw IOException("The source bytes changed.")
        return file
    }catch(e:Exception){file.delete();throw e}
}
internal enum class PaperAttachmentCopyResult { VERIFIED, SAVED_UNVERIFIED }

/** Real explicit Copy only. Validate the frozen source before the single
 * destructive provider open, request truncation, and verify exact authorized
 * destination bytes when the provider supports reading. Never retry with a
 * looser write mode or delete a user-selected destination on failure. */
internal fun writePaperAttachmentCopyExact(staged:File,expectedSourceSize:Long,expectedDigest:String,
    openOutput:(String)->OutputStream?,openReadback:()->InputStream?):PaperAttachmentCopyResult{
    require(expectedSourceSize>=0L&&expectedDigest.matches(Regex("[0-9a-f]{64}")))
    val exactSize=staged.length()
    if(exactSize>maxOf(10L*1024*1024,expectedSourceSize)||expectedSourceSize>0L&&exactSize!=expectedSourceSize)
        throw PaperAttachmentCopyMismatch("Staged source size changed.")
    if(paperAttachmentExactDigest(staged.inputStream(),exactSize)!=expectedDigest)
        throw PaperAttachmentCopyMismatch("Staged source bytes changed.")
    val destination=openOutput("wt")?:throw IOException("Destination unavailable.")
    destination.use{output->
        if(paperAttachmentExactDigest(staged.inputStream(),exactSize,output)!=expectedDigest)
            throw PaperAttachmentCopyMismatch("Staged source bytes changed while writing.")
    }
    val readback=try{openReadback()}catch(_:SecurityException){null}catch(_:IOException){null}
        catch(_:UnsupportedOperationException){null}catch(_:IllegalArgumentException){null}
        ?:return PaperAttachmentCopyResult.SAVED_UNVERIFIED
    return try{
        if(paperAttachmentExactDigest(readback,exactSize)!=expectedDigest)
            throw PaperAttachmentCopyMismatch("The selected destination bytes do not match the original.")
        PaperAttachmentCopyResult.VERIFIED
    }catch(e:PaperAttachmentCopyMismatch){throw e}
    catch(_:SecurityException){PaperAttachmentCopyResult.SAVED_UNVERIFIED}
    catch(_:IOException){PaperAttachmentCopyResult.SAVED_UNVERIFIED}
    catch(_:UnsupportedOperationException){PaperAttachmentCopyResult.SAVED_UNVERIFIED}
}

/** Compare only actual URI/opaque document identities and documented Android
 * MediaStore conversions. Never guess paths, request another grant, or assume
 * two unknown providers refer to the same underlying file. */
internal fun paperAttachmentSameDestination(context:Context,original:Uri,destination:Uri):Boolean{
    if(original==destination)return true
    fun documentIdentity(uri:Uri):Pair<String,String>?=runCatching{
        if(uri.scheme=="content"&&DocumentsContract.isDocumentUri(context,uri))
            uri.authority?.let{it to DocumentsContract.getDocumentId(uri)} else null
    }.getOrNull()
    fun document(uri:Uri):Pair<String,String>?=documentIdentity(uri)?:
        if(uri.scheme=="content"&&uri.authority==MediaStore.AUTHORITY&&Build.VERSION.SDK_INT>=26)
            runCatching{MediaStore.getDocumentUri(context,uri)?.let(::documentIdentity)}.getOrNull() else null
    val originalDocument=document(original);val destinationDocument=document(destination)
    if(originalDocument!=null&&originalDocument==destinationDocument)return true
    if(Build.VERSION.SDK_INT>=29){
        fun media(uri:Uri):Uri?=when{
            uri.scheme!="content"->null
            uri.authority==MediaStore.AUTHORITY->uri
            uri.authority in setOf("com.android.externalstorage.documents","com.android.providers.media.documents")&&documentIdentity(uri)!=null->
                runCatching{MediaStore.getMediaUri(context,uri)}.getOrNull()?.takeIf{it.authority==MediaStore.AUTHORITY}
            else->null
        }
        val originalMedia=media(original);val destinationMedia=media(destination)
        if(originalMedia!=null&&originalMedia==destinationMedia)return true
    }
    return false
}
internal fun writePaperAttachmentCopy(context:Context,ticket:PaperAttachmentCopyTicket,staged:File,destination:Uri):PaperAttachmentCopyResult{
    require(destination.scheme=="content"){"Choose a document provider destination."}
    require(destination.authority!=context.packageName+".editorfiles"){"Choose a destination outside private attachment storage."}
    require(!paperAttachmentSameDestination(context,Uri.parse(ticket.attachment.uri),destination)){"Choose a different destination from the original attachment."}
    val resolver=context.contentResolver
    return writePaperAttachmentCopyExact(staged,ticket.attachment.size,ticket.digest,
        {mode->resolver.openOutputStream(destination,mode)},{resolver.openInputStream(destination)})
}
private data class PaperAttachmentEditFrame(val source:NoteAttachment,val mode:String,val bitmap:Bitmap)
@Composable private fun PaperAttachmentZoomPage(p:GrapseePaperPalette,a:NoteAttachment,preview:MediaBitmap,onBack:()->Unit){
    var magnification by remember(a){mutableFloatStateOf(1f)}
    var pan by remember(a){mutableStateOf(Offset.Zero)}
    val bitmap=preview.bitmap
    PaperPortraitPage(p,"paper-preview-zoom"){
        PaperPageHeader(p,a.name,onBack)
        Box(Modifier.weight(1f).fillMaxWidth().clip(RoundedCornerShape(4.dp)).background(p.fill).pointerInput(a,bitmap){
            if(bitmap!=null)detectTransformGestures{_,change,scale,_->magnification=(magnification*scale).coerceIn(1f,5f);pan=if(magnification==1f)Offset.Zero else pan+change}
        },contentAlignment=Alignment.Center){
            if(bitmap!=null)Image(bitmap.asImageBitmap(),a.name,Modifier.fillMaxSize().testTag("paper-preview-zoom-actual-image").graphicsLayer(scaleX=magnification,scaleY=magnification,translationX=pan.x,translationY=pan.y),contentScale=ContentScale.Fit)
            else Column(horizontalAlignment=Alignment.CenterHorizontally){
                PaperText(if(preview.unavailable)"Image preview unavailable."else"Opening attachment…",p,14f,color=p.secondary)
                preview.retry?.let{retry->PaperTextAction(p,"Retry preview","paper-preview-zoom-retry",onClick=retry)}
            }
        }
        // The unweighted, safe-inset footer owns its real touch height.
        // Even compact widths/large fonts can scroll controls horizontally
        // without clipping them vertically or shrinking a physical target.
        BoxWithConstraints(Modifier.fillMaxWidth()){
            val regular=maxWidth>=240.dp&&LocalDensity.current.fontScale<=1.2f
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).then(if(regular)Modifier else Modifier.horizontalScroll(rememberScrollState())),
                horizontalArrangement=if(regular)Arrangement.SpaceEvenly else Arrangement.spacedBy(12.dp),verticalAlignment=Alignment.CenterVertically){
                PaperIconButton("Minus","Zoom out",p,enabled=bitmap!=null&&magnification>1f){magnification=(magnification-.25f).coerceAtLeast(1f);if(magnification==1f)pan=Offset.Zero}
                PaperText("${(magnification*100).toInt()}%",p,14f)
                PaperIconButton("Plus","Zoom in",p,enabled=bitmap!=null&&magnification<5f){magnification=(magnification+.25f).coerceAtMost(5f)}
                PaperTextAction(p,"Reset","paper-preview-zoom-reset",bitmap!=null){magnification=1f;pan=Offset.Zero}
            }
        }
    }
}
@Composable internal fun PaperAttachmentPreview(m:NotesModel,noteId:String,attachmentId:String,onBack:()->Unit,onExternal:(NoteAttachment)->Unit,sort:Int=0){
    val p=GrapseePaperPalette(notesDarkTheme());val context=LocalContext.current;val note=m.notes.firstOrNull{it.id==noteId};val a=note?.attachments?.firstOrNull{it.id==attachmentId}
    if(note==null||a==null){PaperPortraitPage(p,"paper-attachment-preview"){PaperPageHeader(p,"Preview",onBack);PaperText("Attachment unavailable.",p,14f,modifier=Modifier.padding(22.dp))};return}
    var page by rememberSaveable(a.id){mutableIntStateOf(0)};var zoom by rememberSaveable(a.id){mutableFloatStateOf(1f)};var edit by rememberSaveable(a.id){mutableStateOf<String?>(null)};var editTarget by remember{mutableStateOf<NoteAttachment?>(null)};var message by remember{mutableStateOf<String?>(null)};var working by remember{mutableStateOf(false)};var delete by rememberSaveable{mutableStateOf(false)};var deleteTarget by remember{mutableStateOf<Pair<NotebookSnapshot,NoteAttachment>?>(null)};var details by rememberSaveable{mutableStateOf(false)};var pendingCopy by rememberSaveable{mutableStateOf<String?>(null)};var exportTicket by rememberSaveable{mutableStateOf<ArrayList<String>?>(null)};var zoomDialog by rememberSaveable(a.id){mutableStateOf(false)}
    val scope=rememberCoroutineScope();val preview=paperMediaBitmap(a,page);val bitmap=preview.bitmap
    val previewScroll=rememberScrollState()
    LaunchedEffect(preview.pageCount,page){if(preview.pageCount>0&&page>=preview.pageCount){page=0;zoom=1f}}
    fun stillLive(ticket:PaperAttachmentCopyTicket)=m.readable&&m.draft==null&&ticket.matches(m.expandedDestination,m.notes)
    fun canInteract()=!zoomDialog&&!working&&exportTicket==null&&m.expandedDestination==ExpandedDestination.AttachmentPreview(noteId,attachmentId,sort)&&m.notes.any{it.id==noteId&&a in it.attachments}
    fun leavePreview(){if(!working){exportTicket=null;onBack()}}
    BackHandler(enabled=working||exportTicket!=null){if(!working)leavePreview()}
    LaunchedEffect(pendingCopy,m.busy,note.attachments){val id=pendingCopy;if(id!=null&&!m.busy){if(note.attachments.any{it.id==id}){message="Edited copy added. Original kept.";pendingCopy=null}else if(m.lastMutation?.state==NotesMutationState.FAILED){message=m.error?:"Could not attach edited copy. Original kept.";pendingCopy=null}}}
    val imageCollection=sortedPaperAttachments(m.notes,sort).filter{paperAttachmentKind(it.attachment)==NoteAttachmentKind.IMAGE}
    val imageIndex=imageCollection.indexOfFirst{it.note.id==noteId&&it.attachment.id==attachmentId}
    fun browse(delta:Int){if(!canInteract())return;val target=imageCollection.getOrNull(imageIndex+delta)?:return;if(imageIndex>=0)m.replacePaperAttachmentPreview(noteId,attachmentId,target.note.id,target.attachment.id,sort)}
    val saver=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument(a.mime.ifBlank{"application/octet-stream"})){destination->
        val selected=PaperAttachmentCopyTicket.decode(exportTicket);exportTicket=null
        if(destination!=null){
            if(selected==null||!stillLive(selected)){message="The selected attachment changed or the preview was closed. No bytes were written."}
            else scope.launch{
                working=true;var staged:File?=null
                try{
                    // Re-read to a private bounded working file and verify
                    // against the digest captured at the explicit Save tap,
                    // before opening the user's selected destination.
                    withContext(Dispatchers.IO){staged=paperAttachmentCopyStage(context,selected)}
                    if(!stillLive(selected))throw IOException("The selected attachment changed.")
                    val exact=requireNotNull(staged)
                    val receipt=withContext(Dispatchers.IO){writePaperAttachmentCopy(context,selected,exact,destination)}
                    message=when(receipt){
                        PaperAttachmentCopyResult.VERIFIED->"Copy saved."
                        PaperAttachmentCopyResult.SAVED_UNVERIFIED->"Copy saved, but the provider did not allow exact readback verification."
                    }
                }catch(e:Exception){if(e is CancellationException)throw e;message="Couldn't save or verify the exact selected copy. Your note is unchanged; check the selected destination before retrying."}
                finally{staged?.delete();working=false}
            }
        }
    }
    fun beginCopy(){
        if(!canInteract()||m.busy)return
        val frozen=a;val owner=noteId;val capturedRoute=ExpandedDestination.AttachmentPreview(owner,frozen.id,sort)
        working=true;scope.launch{
            try{
                val digest=withContext(Dispatchers.IO){paperAttachmentSourceDigest(context,frozen)}
                val selected=PaperAttachmentCopyTicket(owner,frozen,sort,digest)
                if(m.expandedDestination!=capturedRoute||!stillLive(selected))throw IOException("The selected attachment changed.")
                exportTicket=selected.encode()
                try{saver.launch(frozen.name)}catch(e:Exception){exportTicket=null;throw e}
            }catch(e:Exception){if(e is CancellationException)throw e;message="Couldn't open the copy destination for the exact selected attachment."}
            finally{working=false}
        }
    }
    // The viewer is an exclusive page inside the real Activity. A second
    // edge-to-edge Dialog can be positioned below the Activity status inset
    // while still measuring to the whole screen, pushing controls below the
    // navigation bar. Use the genuine page's safe insets exactly once.
    if(zoomDialog){
        BackHandler{zoomDialog=false}
        PaperAttachmentZoomPage(p,a,preview){zoomDialog=false}
        return
    }
    val measured=paperCMeasuredOptics()
    PaperPortraitPage(p,"paper-attachment-preview"){
        PaperPageHeader(p,if(imageIndex>=0)"${imageIndex+1} of ${imageCollection.size}"else if(preview.pageCount>0)"Page ${page+1} of ${preview.pageCount}"else"Attachment",::leavePreview,backEnabled=!working){PaperIconButton("Share","Share attachment",p,Modifier.testTag("paper-attachment-share"),enabled=canInteract()){if(!canInteract())return@PaperIconButton;try{val intent=Intent(Intent.ACTION_SEND).setType(a.mime).putExtra(Intent.EXTRA_STREAM,Uri.parse(a.uri)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);context.startActivity(Intent.createChooser(intent,"Share attachment"))}catch(_:Exception){message="No sharing app is available."}}}
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(previewScroll)){
            Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){Spacer(Modifier.height(20.dp));PaperText(a.name,p,21f,true,Modifier.testTag("paper-preview-file-name"),maxLines=4);val kind=when(paperAttachmentKind(a)){NoteAttachmentKind.IMAGE->"Image";NoteAttachmentKind.SCAN->"Scan";NoteAttachmentKind.AUDIO->"Audio";NoteAttachmentKind.DRAWING->"Drawing";else->if(a.mime=="application/pdf")"PDF"else"File"};PaperText(kind+" · "+paperAttachmentBytes(a),p,12.7f,modifier=Modifier.testTag("paper-preview-file-metadata"),color=p.secondary,maxLines=3)}
            Spacer(Modifier.height(if(measured&&imageIndex>=0&&bitmap!=null)43.dp else 22.dp))
            if(bitmap!=null)Box(Modifier.fillMaxWidth().aspectRatio(1f).background(p.fill).clip(RoundedCornerShape(3.dp)).pointerInput(a.id,imageIndex,imageCollection){var drag=0f;detectHorizontalDragGestures(onDragStart={drag=0f},onDragEnd={if(zoom==1f&&kotlin.math.abs(drag)>60f)browse(if(drag<0)1 else -1)},onHorizontalDrag={change,delta->change.consume();drag+=delta})}.clickable(enabled=canInteract()){if(canInteract())zoomDialog=true},contentAlignment=Alignment.Center){
                Image(bitmap.asImageBitmap(),a.name,Modifier.fillMaxSize().testTag("paper-preview-actual-image").then(if(zoom>1f)Modifier.graphicsLayer(scaleX=zoom,scaleY=zoom)else Modifier),contentScale=ContentScale.Fit)
            }else Column(Modifier.fillMaxWidth().heightIn(min=220.dp).padding(22.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                GrapseePaperIcon(mediaIcon(a),null,Modifier.size(48.dp),tint=p.action);PaperText(if(preview.unavailable)if(a.mime.startsWith("image/"))"Image preview unavailable."else"Preview unavailable for this file type."else"Opening attachment…",p,14f,color=p.secondary)
                preview.retry?.let{retry->PaperTextAction(p,"Retry preview","paper-preview-retry",canInteract()){if(canInteract())retry()}}
                PaperTextAction(p,"Open original","paper-attachment-external",canInteract()){if(canInteract())onExternal(a)}
            }
            if(bitmap!=null)Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(horizontal=22.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.SpaceBetween){
                if(preview.pageCount>0){PaperIconButton("ChevronLeft","Previous page",p,Modifier.testTag("paper-pdf-prev"),enabled=canInteract()&&page>0){if(canInteract()){page--;zoom=1f}};PaperText("Page ${page+1} of ${preview.pageCount}",p,13f,color=p.secondary);PaperIconButton("ChevronRight","Next page",p,Modifier.testTag("paper-pdf-next"),enabled=canInteract()&&page+1<preview.pageCount){if(canInteract()){page++;zoom=1f}}}
                else if(imageIndex>=0){PaperIconButton("ChevronLeft","Previous image",p,Modifier.testTag("paper-preview-prev-image"),enabled=canInteract()&&imageIndex>0){browse(-1)};PaperText("${imageIndex+1} of ${imageCollection.size}",p,13f,modifier=Modifier.testTag("paper-preview-image-count"),color=p.secondary);PaperIconButton("Maximize2","Zoom image",p,Modifier.testTag("paper-preview-fullscreen"),enabled=canInteract()){if(canInteract())zoomDialog=true};PaperIconButton("ChevronRight","Next image",p,Modifier.testTag("paper-preview-next-image"),enabled=canInteract()&&imageIndex+1<imageCollection.size){browse(1)}}else{PaperIconButton("Minus","Zoom out",p,Modifier.testTag("paper-preview-zoom-out"),enabled=canInteract()&&zoom>1f){if(canInteract())zoom=(zoom-.25f).coerceAtLeast(1f)};PaperText("${(zoom*100).toInt()}%",p,13f,color=p.secondary);PaperIconButton("Plus","Zoom in",p,Modifier.testTag("paper-preview-zoom-in"),enabled=canInteract()&&zoom<3f){if(canInteract())zoom=(zoom+.25f).coerceAtMost(3f)}}
            }
            if(imageIndex>=0)Row(Modifier.fillMaxWidth().heightIn(min=21.dp),horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
                Row(Modifier.horizontalScroll(rememberScrollState()).testTag("paper-preview-image-dots"),horizontalArrangement=Arrangement.spacedBy(5.dp)){
                    imageCollection.indices.forEach{i->Box(Modifier.size(if(imageIndex==i)7.dp else 5.dp).clip(androidx.compose.foundation.shape.CircleShape).background(if(imageIndex==i)p.action else p.muted))}
                }
            }
            Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
                val measuredImage=measured&&imageIndex>=0&&bitmap!=null
                if(measuredImage)Spacer(Modifier.height(12.dp))
                PaperRule(p)
                if(measuredImage){
                    Spacer(Modifier.height(7.dp))
                    PaperText("In this note",p,13f,true,color=p.secondary)
                    Spacer(Modifier.height(8.dp))
                }
                Row(Modifier.fillMaxWidth().heightIn(min=70.dp).testTag("paper-preview-parent-note").clickable(enabled=canInteract()){if(canInteract())m.showExpanded(ExpandedDestination.Detail(note.id))},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)){
                    // The existing owner determines its cover and visibility.
                    // Respect the user's cover preference and never substitute
                    // the attachment being previewed for an unrelated note.
                    PaperNoteArt(note,p.dark,p,Modifier.size(55.dp,44.dp),false)
                    Column(Modifier.weight(1f)){
                        if(!measuredImage)PaperText("In this note",p,12f,color=p.secondary)
                        PaperText(note.displayTitle,p,15f,true,maxLines=2)
                        PaperText(m.folders.firstOrNull{it.id==note.folderId}?.name?:"All notes",p,12f,color=p.secondary)
                    }
                    GrapseePaperIcon("ChevronRight",null,Modifier.size(18.dp),tint=p.secondary)
                }
                message?.let{PaperText(it,p,13f,color=p.secondary,maxLines=4)}
            }
        }
        PaperRule(p);val actions=listOf(Triple("Save","Download",::beginCopy),Triple("Crop","Crop",{editTarget=a;edit="crop"}),Triple("Markup","PencilLine",{editTarget=a;edit="markup"}),Triple("Details","Info",{details=true}),Triple("Delete","Trash2",{deleteTarget=m.snapshot() to a;delete=true}))
        Row(Modifier.fillMaxWidth().heightIn(min=64.dp),verticalAlignment=Alignment.CenterVertically){actions.forEachIndexed{i,(label,icon,action)->Column(Modifier.weight(1f).heightIn(min=48.dp).testTag("paper-preview-"+label.lowercase()).clickable(enabled=canInteract()&&!m.busy&&(i !in 1..2||bitmap!=null&&a.mime.startsWith("image/")),role=Role.Button,onClick={if(canInteract())action()}),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){GrapseePaperIcon(icon,null,Modifier.size(21.dp),tint=if(i==4)p.destructive else p.text);Spacer(Modifier.height(5.dp));PaperText(label,p,11.2f,color=if(i==4)p.destructive else p.secondary)}}}
    }
    val frozenEdit=editTarget
    val editorFrame by produceState<PaperAttachmentEditFrame?>(null,frozenEdit,edit){
        value=null
        val mode=edit
        if(mode!=null&&frozenEdit!=null)value=try{withContext(Dispatchers.IO){PaperAttachmentEditFrame(frozenEdit,mode,decodePaperLocalImage(context,Uri.parse(frozenEdit.uri),4096,8_000_000))}}catch(e:CancellationException){throw e}catch(_:Exception){null}
    }
    val actualEdit=editorFrame?.takeIf{it.source==frozenEdit&&it.mode==edit}?.bitmap
    if(edit!=null&&frozenEdit==null)LaunchedEffect(edit){edit=null;message="Image editing was interrupted. Reopen the attachment."}
    if(edit!=null&&frozenEdit!=null&&actualEdit==null)PaperPopupTheme(p){AlertDialog(onDismissRequest={edit=null},title={Text("Opening original image")},text={Text("Preparing the real local image for editing. If the source cannot be decoded, cancel and reopen the attachment.")},confirmButton={TextButton(onClick={edit=null}){Text("Cancel")}})}
    if(edit!=null&&actualEdit!=null&&frozenEdit!=null)PaperImageEdit(p,actualEdit,edit!!,{if(!working){edit=null;editTarget=null}},!working&&!m.busy){output->
        if(!m.busy&&!working){
            if(m.notes.none{it.id==noteId&&frozenEdit in it.attachments}){message="The attachment changed. Reopen before editing.";edit=null;editTarget=null;return@PaperImageEdit}
            working=true;scope.launch{
                var created:NoteAttachment?=null;var queued=false
                try{
                    withContext(Dispatchers.IO){created=writePaperImage(context,output,frozenEdit.name.substringBeforeLast('.')+" edited.jpg",NoteAttachmentKind.IMAGE)}
                    val saved=requireNotNull(created)
                    if(m.expandedDestination==ExpandedDestination.AttachmentPreview(noteId,attachmentId,sort)&&m.notes.any{it.id==noteId&&frozenEdit in it.attachments}){
                        pendingCopy=saved.id;m.addAttachment(noteId,saved);queued=true;message="Saving edited copy…"
                    }else message="The original note or preview changed. Reopen it before editing."
                    edit=null
                }catch(e:Exception){if(e is CancellationException)throw e;message="Couldn't create the edited copy. Original kept."}
                finally{if(!queued)created?.let{m.discardUnusedGrant(it.uri)};if(output!==actualEdit)output.recycle();working=false}
            }
        }
    }
    if(details)PaperPopupTheme(p){AlertDialog(onDismissRequest={details=false},title={Text("Attachment details")},text={Column{PaperText(a.name,p,15f,true);PaperText(a.mime,p,13f);PaperText(paperAttachmentBytes(a),p,13f);PaperText(a.addedAt?.let{"Added "+DateFormat.getDateTimeInstance().format(Date(it))}?:"Added date unavailable",p,13f,color=p.secondary)}},confirmButton={TextButton(onClick={details=false}){Text("Done")}})}
    if(delete)PaperPopupTheme(p){AlertDialog(onDismissRequest={delete=false;deleteTarget=null},title={Text("Remove attachment?")},text={Text("Remove this exact attachment from its note. The external original is not changed.")},confirmButton={TextButton(enabled=!m.busy&&deleteTarget!=null,onClick={val target=deleteTarget;if(target!=null&&target.second==a&&m.removePaperAttachments(target.first,listOf(noteId to attachmentId)))delete=false else{message="The attachment or notebook changed. Reopen before removing.";delete=false};deleteTarget=null}){Text("Remove")}},dismissButton={TextButton(onClick={delete=false;deleteTarget=null}){Text("Cancel")}})}
}
@Composable private fun PaperImageEdit(p:GrapseePaperPalette,bitmap:Bitmap,mode:String,onClose:()->Unit,enabled:Boolean=true,onSave:(Bitmap)->Unit){
    var x by remember{mutableFloatStateOf(0f)};var y by remember{mutableFloatStateOf(0f)};var right by remember{mutableFloatStateOf(1f)};var bottom by remember{mutableFloatStateOf(1f)}
    val strokes=remember{mutableStateListOf<List<Offset>>()};var active by remember{mutableStateOf<List<Offset>>(emptyList())}
    PaperFullPageDialog(p,onClose){PaperPortraitPage(p,"paper-image-edit"){
        PaperPageHeader(p,if(mode=="crop")"Crop image"else"Markup",onClose){PaperTextAction(p,"Apply","paper-image-edit-apply",enabled){
            val result=if(mode=="crop"){val l=(x*bitmap.width).toInt().coerceIn(0,bitmap.width-1);val t=(y*bitmap.height).toInt().coerceIn(0,bitmap.height-1);val r=(right*bitmap.width).toInt().coerceIn(l+1,bitmap.width);val b=(bottom*bitmap.height).toInt().coerceIn(t+1,bitmap.height);Bitmap.createBitmap(bitmap,l,t,r-l,b-t)}
            else bitmap.copy(Bitmap.Config.ARGB_8888,true).also{out->val c=NativeCanvas(out);val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=NativeColor.rgb(123,61,208);strokeWidth=(out.width*.008f).coerceAtLeast(2f);strokeCap=Paint.Cap.ROUND}
                strokes.forEach{line->line.zipWithNext().forEach{(a,b)->c.drawLine(a.x*out.width,a.y*out.height,b.x*out.width,b.y*out.height,paint)};if(line.size==1)c.drawCircle(line[0].x*out.width,line[0].y*out.height,paint.strokeWidth/2,paint)}}
            onSave(result)
        }}
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp)){
            Box(Modifier.fillMaxWidth().aspectRatio(bitmap.width.toFloat()/bitmap.height.coerceAtLeast(1)).clip(RoundedCornerShape(8.dp))){
                Image(bitmap.asImageBitmap(),null,Modifier.fillMaxSize(),contentScale=ContentScale.FillBounds)
                Canvas(Modifier.fillMaxSize().then(if(mode=="markup")Modifier.pointerInput(bitmap){detectDragGestures(onDragStart={v->active=listOf(Offset((v.x/size.width).coerceIn(0f,1f),(v.y/size.height).coerceIn(0f,1f)))},onDragEnd={if(active.isNotEmpty())strokes.add(active);active=emptyList()},onDragCancel={active=emptyList()},onDrag={change,_->change.consume();active=active+Offset((change.position.x/size.width).coerceIn(0f,1f),(change.position.y/size.height).coerceIn(0f,1f))})}else Modifier)){
                    if(mode=="crop"){val l=x*size.width;val t=y*size.height;val r=right*size.width;val b=bottom*size.height
                        drawRect(Color.Black.copy(alpha=.40f),Offset.Zero,androidx.compose.ui.geometry.Size(size.width,t));drawRect(Color.Black.copy(alpha=.40f),Offset(0f,b),androidx.compose.ui.geometry.Size(size.width,size.height-b));drawRect(Color.Black.copy(alpha=.40f),Offset(0f,t),androidx.compose.ui.geometry.Size(l,b-t));drawRect(Color.Black.copy(alpha=.40f),Offset(r,t),androidx.compose.ui.geometry.Size(size.width-r,b-t));drawRect(p.action,Offset(l,t),androidx.compose.ui.geometry.Size(r-l,b-t),style=androidx.compose.ui.graphics.drawscope.Stroke(2.dp.toPx()))
                    }else (strokes+listOf(active)).forEach{line->line.zipWithNext().forEach{(a,b)->drawLine(Color(0xff7b3dd0),Offset(a.x*size.width,a.y*size.height),Offset(b.x*size.width,b.y*size.height),strokeWidth=size.width*.008f,cap=androidx.compose.ui.graphics.StrokeCap.Round)}}
                }
            }
            if(mode=="crop"){listOf("Left" to x,"Top" to y,"Right" to right,"Bottom" to bottom).forEachIndexed{i,(label,value)->PaperText(label,p,14f,true);Slider(value,{v->when(i){0->x=v.coerceAtMost(right-.05f);1->y=v.coerceAtMost(bottom-.05f);2->right=v.coerceAtLeast(x+.05f);3->bottom=v.coerceAtLeast(y+.05f)}},modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-image-crop-${label.lowercase()}"))}}
            else Row{PaperTextAction(p,"Undo stroke","paper-markup-undo",strokes.isNotEmpty()){strokes.removeAt(strokes.lastIndex)};PaperTextAction(p,"Clear ink","paper-markup-clear",strokes.isNotEmpty()){strokes.clear()}}
            PaperText("Apply creates a separate ${bitmap.width} × ${bitmap.height} pixel working image (cropping may reduce dimensions). Very large sources are sampled to the local 8-megapixel editing limit. The original is never overwritten.",p,13f,color=p.secondary,maxLines=6)
        }
    }}
}
