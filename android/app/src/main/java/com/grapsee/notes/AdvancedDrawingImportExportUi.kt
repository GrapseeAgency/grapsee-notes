package com.grapsee.notes

import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

private data class AdvancedExportQueueItem(val id:String=UUID.randomUUID().toString(),val title:String,val document:DrawingDocument,val spec:AdvancedExportSpec)
private object AdvancedExportSessionQueues{
    private val sessions=java.util.WeakHashMap<DrawingEngine,SnapshotStateList<AdvancedExportQueueItem>>()
    @Synchronized fun queue(engine:DrawingEngine)=sessions.getOrPut(engine){mutableStateListOf()}
}
private val advancedExportReceiptSaver=listSaver<AdvancedExportReceipt?,Any>(
    save={r->if(r==null)emptyList()else listOf(r.file.absolutePath,r.format,r.width,r.height,r.bytes)},
    restore={if(it.size!=5)null else AdvancedExportReceipt(File(it[0] as String),it[1] as String,it[2] as Int,it[3] as Int,it[4] as Long)}
)
private val paperTransferFeedbackSaver=listSaver<PaperTransferFeedback,String>(
    save={f->if(f.token==null||f.stage==null)emptyList()else listOf(f.token,f.stage.name,f.message.orEmpty())},
    restore={v->if(v.size!=3)PaperTransferFeedback()else PaperTransferFeedback(v[0],PaperExportStage.valueOf(v[1]),v[2].ifEmpty{null}).restored()}
)
private fun actualFileName(context:Context,uri:Uri):String=context.contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use{c->if(c.moveToFirst())c.getString(0)else null}
    ?:uri.lastPathSegment?.substringAfterLast('/')?:"Imported file"

@Composable internal fun AdvancedImportExportWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    val context=LocalContext.current;val scope=rememberCoroutineScope()
    val paperInputs=LocalGrapseePaper.current
    val doc=engine.document
    val assets=AdvancedImportExportMedia.assets(doc)
    var tab by rememberSaveable{mutableStateOf("assets")}
    var selectedAsset by rememberSaveable{mutableStateOf<String?>(null)}
    var search by rememberSaveable{mutableStateOf("")}
    var filter by rememberSaveable{mutableStateOf("all")}
    var format by rememberSaveable{mutableStateOf("png")}
    var width by rememberSaveable(doc.id){mutableIntStateOf(doc.width)}
    var height by rememberSaveable(doc.id){mutableIntStateOf(doc.height)}
    var quality by rememberSaveable{mutableIntStateOf(95)}
    var layers by rememberSaveable{mutableStateOf(true)}
    var embedded by rememberSaveable{mutableStateOf(false)}
    var transparent by rememberSaveable(doc.id){mutableStateOf(doc.transparentPaper==true)}
    var selectedOnly by rememberSaveable{mutableStateOf(false)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var info by remember{mutableStateOf<String?>(null)}
    var busy by remember{mutableStateOf(false)}
    // Track only actual Paper landing import ownership through chooser and
    // source read. A canceled/recreated reader is not a stuck saved lock.
    var paperInputChooser by rememberSaveable{mutableStateOf(false)}
    var paperInputReading by remember{mutableStateOf(false)}
    var paperInputRequest by remember(engine){mutableStateOf<PaperTransferInputRequest?>(null)}
    // Exact source is carried across real import confirmation, not merely
    // an ID that might now refer to an edited document.
    var paperModalRequest by remember(engine){mutableStateOf<PaperTransferModalRequest?>(null)}
    var pickerKind by rememberSaveable{mutableStateOf("device")}
    var cameraFile by rememberSaveable{mutableStateOf<String?>(null)}
    var importDocument by remember{mutableStateOf<DrawingDocument?>(null)}
    var importAtId by remember{mutableStateOf<String?>(null)}
    var pdfBytes by remember{mutableStateOf<ByteArray?>(null)}
    var pdfName by remember{mutableStateOf("")}
    var pdfCount by remember{mutableIntStateOf(0)}
    var pdfIndex by rememberSaveable{mutableIntStateOf(1)}
    var pendingScan by remember{mutableStateOf<AdvancedImportedRaster?>(null)}
    var pendingScanBytes by remember{mutableStateOf<ByteArray?>(null)}
    var ocrLanguage by rememberSaveable{mutableStateOf("eng")}
    var ocrText by rememberSaveable{mutableStateOf("")}
    var pendingOutput by rememberSaveable(stateSaver=advancedExportReceiptSaver){mutableStateOf<AdvancedExportReceipt?>(null)}
    var pendingOutputToken by rememberSaveable{mutableStateOf<String?>(null)}
    var paperFeedback by rememberSaveable(doc.id,stateSaver=paperTransferFeedbackSaver){mutableStateOf(PaperTransferFeedback())}
    fun paperOperationOwned():Boolean=busy||pendingOutput!=null||paperFeedback.active||paperModalRequest!=null||
        (paperInputRequest!=null&&(paperInputChooser||paperInputReading))
    fun ownsModal(request:PaperTransferModalRequest?,kind:String,payload:Any?):Boolean=
        if(request==null)paperModalRequest==null else dialog==kind&&paperTransferModalOwns(request,paperModalRequest,kind,payload)
    fun currentModal(request:PaperTransferModalRequest?,kind:String,payload:Any?):Boolean{
        if(!ownsModal(request,kind,payload))return false
        if(request!=null&&!paperTransferModalMatches(request,paperModalRequest,kind,payload,engine.document)){
            info="The current drawing changed; reselect the file.";return false
        }
        return true
    }
    fun closeModal(request:PaperTransferModalRequest?,kind:String,payload:Any?,clear:()->Unit){
        if(ownsModal(request,kind,payload)){paperModalRequest=null;clear()}
    }
    fun closeUntracked(kind:String,after:()->Unit={}){
        if(paperTransferUntrackedModalOwns(paperInputs,kind,dialog,paperModalRequest)){dialog=null;after()}
    }
    fun guardPaperDetail(action:()->Unit){
        if(paperInputs&&paperOperationOwned()){info="Finish or cancel the current import or export first.";return}
        action()
    }
    // The true decoded payload is transient. Never resurrect an orphan
    // confirmation from saved UI state after actual Activity recreation.
    LaunchedEffect(engine,paperInputs,dialog){
        if(paperInputs&&paperModalRequest==null&&when(dialog){
            "replace"->importDocument==null;"pdf"->pdfBytes==null;"ocr"->pendingScanBytes==null;else->false
        }){dialog=null;info="The selected file is no longer open. Choose it again."}
    }
    fun beginPaperInput(chooser:Boolean):PaperTransferInputRequest?{
        if(paperOperationOwned()||paperInputChooser){
            info="Finish or cancel the previous file chooser, or return to Canvas and reopen.";return null
        }
        val request=PaperTransferInputRequest(engine.document)
        paperInputRequest=request;paperInputChooser=chooser;paperInputReading=!chooser
        return request
    }
    fun releasePaperInput(request:PaperTransferInputRequest?){
        if(paperInputRequest===request){paperInputRequest=null;paperInputChooser=false;paperInputReading=false}
    }
    fun acceptsPaperInput(request:PaperTransferInputRequest?)=paperTransferInputMatches(request,paperInputRequest,engine.document)
    fun beginPaperFeedback():String?{
        if(paperOperationOwned())return null
        val token=UUID.randomUUID().toString()
        paperFeedback=paperFeedback.begin(token)
        return token
    }
    fun publishPaperFeedback(token:String,stage:PaperExportStage,text:String?):Boolean{
        val next=paperFeedback.advance(token,stage,text)
        if(next===paperFeedback)return false
        paperFeedback=next
        return true
    }
    var receipt by remember{mutableStateOf<AdvancedExportReceipt?>(null)}
    val queue=remember(engine){AdvancedExportSessionQueues.queue(engine)}
    val asset=assets.find{it.objectId==selectedAsset}
    val selectedDocument=remember(doc,asset,selectedOnly){if(selectedOnly&&asset!=null)runCatching{AdvancedImportExportMedia.isolate(doc,asset)}.getOrNull()?:doc else doc}
    fun perform(action:()->Boolean):Boolean{engine.clearReportedError();return try{val ok=action();if(ok){onMutation();info=null}else info=engine.lastError?:"That action is not available for the active drawing.";ok}catch(e:Exception){info=e.message;false}}
    fun insert(r:AdvancedImportedRaster):Boolean{
        val fit=fitDrawingImage(r.width,r.height,engine.document.width,engine.document.height)
        return perform{engine.insertAdvancedImage(r.pngBase64,r.name,r.kind,fit.first,fit.second)}.also{if(it){selectedAsset=engine.document.activeLayer.objects.lastOrNull()?.id;info="Imported ${r.width} × ${r.height} pixels"}}
    }
    fun loadBytes(bytes:ByteArray,name:String,kind:String,paperRequest:PaperTransferInputRequest?=null){
        if(paperRequest!=null&&!acceptsPaperInput(paperRequest)){info="The drawing changed. Choose the source again.";return}
        if(busy)return
        busy=true;val snapshot=engine.document
        val tracked=paperRequest!=null
        fun currentSource():Boolean=if(tracked)engine.document===snapshot else engine.document==snapshot
        scope.launch{
            try{
                val extension=name.substringAfterLast('.',"").lowercase()
                when{
                    kind=="ocr"||kind=="scan"||kind=="camera"||kind=="clipboard"&&extension !in setOf("svg","gdraw","psd","pdf","ai","obj")->{
                        val normalized=withContext(Dispatchers.Default){AdvancedImportExportMedia.raster(bytes,name,if(kind=="ocr")"scan"else kind)}
                        check(currentSource()){"Drawing changed while opening the image."}
                        if(kind=="ocr"||kind=="scan"){paperModalRequest=paperRequest?.let{PaperTransferModalRequest(it,"ocr",bytes)};pendingScan=normalized;pendingScanBytes=bytes;if(tracked)ocrText="";dialog="ocr"}else insert(normalized)
                    }
                    extension=="gdraw"||extension=="json"&&runCatching{bytes.take(128).toByteArray().toString(Charsets.UTF_8).contains("schemaVersion")}.getOrDefault(false)->{
                        val imported=withContext(Dispatchers.Default){DrawingDocumentCodec.decode(bytes)}
                        if(tracked)check(currentSource()){"Drawing changed while decoding the project."}
                        importDocument=imported;importAtId=engine.document.id;paperModalRequest=paperRequest?.let{PaperTransferModalRequest(it,"replace",imported)};dialog="replace"
                    }
                    extension=="psd"->{
                        val imported=withContext(Dispatchers.Default){DrawingLayeredPsdMedia.decode(bytes,name.substringBeforeLast('.').takeCompleteGraphemes(120))}
                        if(tracked)check(currentSource()){"Drawing changed while decoding the layered project."}
                        importDocument=imported;importAtId=engine.document.id;paperModalRequest=paperRequest?.let{PaperTransferModalRequest(it,"replace",imported)};dialog="replace"
                    }
                    extension=="svg"->{
                        val objects=withContext(Dispatchers.Default){DrawingEditableSvg.decode(bytes,snapshot.width,snapshot.height).map{it.copy(advancedAssetName=name.takeCompleteGraphemes(180),advancedAssetKind="svg")}}
                        check(currentSource()){"Drawing changed while parsing SVG."};if(perform{engine.insertObjects(objects)})info="Imported ${objects.size} editable SVG objects"
                    }
                    extension=="pdf"||extension=="ai"->{
                        val n=withContext(Dispatchers.IO){AdvancedImportExportMedia.pdfPages(context,bytes)}
                        require(n>0){"PDF contains no pages."}
                        if(tracked)check(currentSource()){"Drawing changed while reading the PDF."}
                        paperModalRequest=paperRequest?.let{PaperTransferModalRequest(it,"pdf",bytes)};pdfBytes=bytes;pdfName=name;pdfCount=n;pdfIndex=1;dialog="pdf"
                    }
                    extension=="obj"->{
                        val raster=withContext(Dispatchers.Default){val bitmap=AdvancedObjPreview.decode(bytes);try{AdvancedImportExportMedia.normalized(bitmap,name,"3d-render")}finally{bitmap.recycle()}}
                        check(currentSource()){"Drawing changed while loading OBJ."};insert(raster)
                    }
                    else->{
                        val k=when(extension){"jpg","jpeg"->"jpeg";"webp"->"webp";"heic","heif"->"heic";else->"png"}
                        val raster=withContext(Dispatchers.Default){AdvancedImportExportMedia.raster(bytes,name,k)}
                        check(currentSource()){"Drawing changed while decoding the file."};insert(raster)
                    }
                }
            }catch(e:Exception){info=e.message?:"File import failed."}catch(e:OutOfMemoryError){info="This file exceeds available device memory. Choose a smaller source."}
            finally{busy=false}
        }
    }
    val picker=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        val tracked=paperInputChooser;val request=paperInputRequest;paperInputChooser=false
        if(tracked&&(uri==null||busy||!acceptsPaperInput(request))){
            releasePaperInput(request)
            if(uri!=null)info="The previous import no longer owns this drawing. Choose the file again."
        }else if(uri!=null&&!busy){
            if(tracked)paperInputReading=true
            val requestedKind=pickerKind
            scope.launch{try{
                val named=withContext(Dispatchers.IO){actualFileName(context,uri) to (context.contentResolver.openInputStream(uri)?.use{it.readBytesBounded(20*1024*1024)}?:error("Could not read selected file."))}
                if(tracked)check(acceptsPaperInput(request)){"The drawing changed. Choose the source again."}
                loadBytes(named.second,named.first,if(tracked)requestedKind else pickerKind,if(tracked)request else null)
            }catch(e:kotlinx.coroutines.CancellationException){if(tracked)throw e else info=e.message}
            catch(e:Exception){info=e.message}finally{if(tracked)releasePaperInput(request)}}
        }
    }
    val camera=rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()){ok->
        val tracked=paperInputChooser;val request=paperInputRequest;paperInputChooser=false
        val f=cameraFile?.let(::File);cameraFile=null
        if(tracked&&(!ok||f==null||busy||!acceptsPaperInput(request))){
            releasePaperInput(request);f?.delete()
            if(ok)info="The previous camera input no longer owns this drawing. Capture again."
        }else if(f!=null){
            if(tracked&&ok)paperInputReading=true
            val requestedKind=pickerKind
            scope.launch{try{if(ok&&f.isFile){
                val bytes=withContext(Dispatchers.IO){f.inputStream().use{it.readBytesBounded(20*1024*1024)}}
                if(tracked)check(acceptsPaperInput(request)){"The drawing changed. Capture again."}
                loadBytes(bytes,f.name,if(tracked)requestedKind else pickerKind,if(tracked)request else null)
            }}catch(e:kotlinx.coroutines.CancellationException){if(tracked)throw e else info=e.message}
            catch(e:Exception){info=e.message}finally{if(tracked)releasePaperInput(request);f.delete()}}
        }
    }
    fun pick(kind:String,trackPaper:Boolean=false){
        val request=if(trackPaper)beginPaperInput(true)?:return else null
        pickerKind=kind
        try{picker.launch(if(kind=="ocr"||kind=="scan")arrayOf("image/*")else arrayOf("*/*"))}
        catch(e:Exception){if(trackPaper)releasePaperInput(request);info=e.message}
    }
    fun capture(kind:String,trackPaper:Boolean=false){
        val request=if(trackPaper)beginPaperInput(true)?:return else null
        try{pickerKind=kind;val f=File(context.filesDir,"editor-media/advanced-camera/${UUID.randomUUID()}.jpg").apply{parentFile?.mkdirs()}
            cameraFile=f.absolutePath;camera.launch(FileProvider.getUriForFile(context,context.packageName+".editorfiles",f))
        }catch(e:Exception){if(trackPaper)releasePaperInput(request);info=e.message;cameraFile?.let{File(it).delete()};cameraFile=null}
    }
    fun clipboard(trackPaper:Boolean=false){
        val request=if(trackPaper)beginPaperInput(false)?:return else null
        var handedOff=false
        try{val clip=(context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).primaryClip?:error("Clipboard is empty.")
            val item=clip.getItemAt(0)
            if(item.uri!=null){
                handedOff=true
                scope.launch{try{
                    val named=withContext(Dispatchers.IO){actualFileName(context,item.uri) to (context.contentResolver.openInputStream(item.uri)?.use{it.readBytesBounded(20*1024*1024)}?:error("Could not open clipboard file."))}
                    if(trackPaper)check(acceptsPaperInput(request)){"The drawing changed. Choose the clipboard source again."}
                    loadBytes(named.second,named.first,"clipboard",request)
                }catch(e:kotlinx.coroutines.CancellationException){if(trackPaper)throw e else info=e.message}
                    catch(e:Exception){info=e.message}finally{if(trackPaper)releasePaperInput(request)}}
            }else{val text=item.text?.toString()?.take(2001)?:error("Clipboard has no local image or text.")
                if(trackPaper)check(acceptsPaperInput(request)){"The drawing changed. Choose the clipboard source again."}
                require(text.length<=2000){"Text exceeds the editable text object limit."};if(text.trimStart().startsWith("<svg"))loadBytes(text.toByteArray(),"Clipboard.svg","clipboard",request)
                else if(perform{engine.insertAdvancedText(text,GeometryPoint(doc.width*.2,doc.height*.4),AdvancedTextStyle(fillColor=engine.brush.color))})info="Inserted actual clipboard text"}
        }catch(e:Exception){info=e.message}
        finally{if(trackPaper&&!handedOff)releasePaperInput(request)}
    }
    fun deliverStatic(uri:Uri?,expectedFormats:Set<String>,batch:Boolean=false){
        val pending=pendingOutput
        val token=pendingOutputToken
        if(token!=null&&pending?.format !in expectedFormats)return
        fun clear(){pendingOutput=null;pendingOutputToken=null}
        if(token!=null){
            // A callback can only write the file whose real chooser is still
            // owned by this request. Retire stale private temp output without
            // opening someone else's chosen destination.
            val valid=pending!=null&&paperFeedback.owns(token,PaperExportStage.CHOOSING)
            if(!valid||(uri!=null&&!publishPaperFeedback(token,PaperExportStage.WRITING,null))){
                deliverExport(context,scope,null,pending,::clear,{},{})
                return
            }
        }
        deliverExport(context,scope,uri,pending,::clear,{actual->
            val message=if(batch)"Verified batch ZIP · ${actual.bytes} bytes"else"Exported ${actual.width} × ${actual.height} · ${actual.bytes} bytes"
            if(token==null){receipt=actual;info=message}
            else if(publishPaperFeedback(token,PaperExportStage.COMPLETE,message))receipt=actual
        },{failure->if(token==null)info=failure else publishPaperFeedback(token,PaperExportStage.FAILED,failure?:"Could not save output.")},
            cancel={if(token!=null)publishPaperFeedback(token,PaperExportStage.CANCELLED,"Export destination cancelled.")})
    }
    val pngDest=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/png")){uri->deliverStatic(uri,setOf("png"))}
    val jpgDest=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/jpeg")){uri->deliverStatic(uri,setOf("jpg"))}
    val svgDest=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/svg+xml")){uri->deliverStatic(uri,setOf("svg"))}
    val pdfDest=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/pdf")){uri->deliverStatic(uri,setOf("pdf"))}
    val binaryDest=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")){uri->deliverStatic(uri,setOf("psd","gdraw"))}
    val zipDest=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/zip")){uri->deliverStatic(uri,setOf("zip"),true)}
    fun spec():AdvancedExportSpec{
        val intrinsic=format in setOf("svg","psd","gdraw")
        return AdvancedExportSpec(format,if(intrinsic)selectedDocument.width else width,if(intrinsic)selectedDocument.height else height,quality,
            if(format=="gdraw")true else layers,embedded&&format in setOf("png","jpg"),if(format=="gdraw")selectedDocument.transparentPaper==true else transparent&&format!="jpg")
    }
    fun export(batch:Boolean,paperToken:String?=null){
        fun failed(message:String?){if(paperToken==null)info=message else publishPaperFeedback(paperToken,PaperExportStage.FAILED,message?:"Export failed.")}
        if(busy||pendingOutput!=null){if(paperToken!=null)failed("Another file is being prepared.");return}
        if(paperToken!=null&&!paperFeedback.owns(paperToken,PaperExportStage.PREPARING))return
        val items=if(batch)queue.toList()else listOf(AdvancedExportQueueItem(title=selectedDocument.title,document=selectedDocument,spec=spec()))
        try{require(items.isNotEmpty());items.forEach{AdvancedImportExportMedia.preflight(it.document,it.spec)}}catch(e:Exception){failed(e.message);return}
        busy=true;scope.launch{
            val folder=File(context.cacheDir,"advanced-export-${UUID.randomUUID()}");var keep=false
            try{
                val actual=withContext(Dispatchers.IO){
                    folder.mkdirs()
                    val results=items.mapIndexed{i,item->
                        val name=AdvancedImportExportMedia.safeName(item.title)
                        AdvancedImportExportMedia.export(context,item.document,item.spec,File(folder,"${i+1}-$name.${item.spec.format}"))
                    }
                    if(!batch)results.single()else{
                        val zip=File(folder,"Grapsee-Exports.zip")
                        ZipOutputStream(zip.outputStream()).use{out->
                            val manifest=org.json.JSONArray();results.forEach{r->out.putNextEntry(ZipEntry(r.file.name));r.file.inputStream().use{it.copyTo(out)};out.closeEntry()
                                manifest.put(org.json.JSONObject().put("file",r.file.name).put("width",r.width).put("height",r.height).put("bytes",r.bytes))}
                            out.putNextEntry(ZipEntry("manifest.json"));out.write(manifest.toString(2).toByteArray());out.closeEntry()
                        }
                        require(zip.length()>0);results.forEach{it.file.delete()};AdvancedExportReceipt(zip,"zip",0,0,zip.length())
                    }
                }
                // Destination is offered only after a real, verified nonempty file exists.
                if(paperToken!=null&&!publishPaperFeedback(paperToken,PaperExportStage.CHOOSING,null))return@launch
                pendingOutput=actual;pendingOutputToken=paperToken;keep=true
                when(actual.format){"png"->pngDest.launch(actual.file.name.substringAfter('-'));"jpg"->jpgDest.launch(actual.file.name.substringAfter('-'));"svg"->svgDest.launch(actual.file.name.substringAfter('-'))
                    "pdf"->pdfDest.launch(actual.file.name.substringAfter('-'));"zip"->zipDest.launch(actual.file.name);else->binaryDest.launch(actual.file.name.substringAfter('-'))}
            }catch(e:Exception){failed(e.message);pendingOutput=null;pendingOutputToken=null;keep=false;if(paperToken!=null&&e is kotlinx.coroutines.CancellationException)throw e}
            catch(e:OutOfMemoryError){failed("Export exceeded device memory; choose a smaller explicit output.");pendingOutput=null;pendingOutputToken=null;keep=false}
            finally{busy=false;if(!keep)folder.deleteRecursively()}
        }
    }
    if(paperNative&&LocalGrapseePaper.current&&dialog==null){
        // Any real import confirmation/scan/PDF dialog still uses the
        // original full dialog implementation below until it is dismissed.
        PaperAdvancedTransferLanding(engine,dark,revision,busy,info,paperFeedback,::beginPaperFeedback,::publishPaperFeedback,
            ::paperOperationOwned,{paperFeedback},onMutation,onPageChange,onClose,onPortraitTool,onSave,onFullControls,
            onImport={pick("device",true)},onCamera={capture("camera",true)},onClipboard={clipboard(true)},
            onImageExport={id,w,h,token->
                format=id;width=w;height=h
                if(id=="jpg")transparent=false
                if(id !in setOf("png","jpg"))embedded=false
                export(false,token)
            },staticDocument=selectedDocument,staticTransparent=transparent,modifier=modifier)
        return
    }
    AdvancedStudioFrame("11.19  Import & Export Studio","import-export",dark,{guardPaperDetail(onClose)},modifier,modern=true,
        actions={p,m->AdvButton(p,m,"Assets","advanced-assets-tab",{guardPaperDetail{tab="assets"}},chosen=tab=="assets",compact=true)
            AdvIcon(p,m,StudioGlyph.More,"Drawing workspaces","advanced-import-more",{guardPaperDetail{dialog="pages"}});AdvButton(p,m,"Save","advanced-drawing-save",{guardPaperDetail(onSave)},glyph=StudioGlyph.Check,chosen=true)}
    ){p,m->
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,listOf(AdvTab("canvas","Canvas",StudioGlyph.Home),AdvTab("brush-library","Draw",StudioGlyph.Brush),AdvTab("vector-paths","Vector",StudioGlyph.Vector),
                AdvTab("layers","Layers",StudioGlyph.Layers),AdvTab("assets","Assets",StudioGlyph.Shapes),AdvTab("import-export","Import & Export",StudioGlyph.Import),AdvTab("stylus","Settings",StudioGlyph.Settings)),
                "import-export",{id->guardPaperDetail{if(id=="canvas")onClose()else if(id=="assets")tab="assets"else if(id!="import-export")AdvancedDrawingPage.fromId(id)?.let(onPageChange)}},Modifier.weight(.065f),tag="advanced-import-rail")
            Column(Modifier.weight(.935f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                Row(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalAlignment=Alignment.CenterVertically){
                    StudioGlyphView(StudioGlyph.Import,p.olive,Modifier.size(m.d(48,28f)))
                    Column(Modifier.weight(1f).padding(start=m.gap)){AdvText("Import & Export Studio",p,m,34,strong=true);AdvText("Bring in local artwork, documents and assets. Export your real work.",p,m,17,muted=true)}
                    AdvText("Offline ready",p,m,16,muted=true)
                }
                Row(Modifier.weight(1f).fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvPane(p,m,Modifier.weight(.207f),tag="advanced-import-sources"){
                        AdvSectionTitle(p,m,"Import")
                        listOf(Triple("device","From Device",StudioGlyph.Import),Triple("cloud","From Cloud Provider",StudioGlyph.Import),Triple("camera","Camera",StudioGlyph.Shapes),
                            Triple("scan","Scan Document",StudioGlyph.Paper),Triple("ocr","OCR Text",StudioGlyph.Text),Triple("clipboard","From Clipboard",StudioGlyph.Duplicate),Triple("library","Local Asset Library",StudioGlyph.Grid),Triple("obj","OBJ 2D preview",StudioGlyph.Transform)).forEach{(id,label,glyph)->
                            AdvButton(p,m,label,"advanced-import-source-$id",{guardPaperDetail{when(id){"camera"->capture("camera",paperInputs);"scan"->dialog="scan";"clipboard"->clipboard(paperInputs);"library"->{tab="assets";filter="all"};"obj"->pick("device",paperInputs);else->pick(id,paperInputs)}}},Modifier.fillMaxWidth(),glyph,enabled=!busy)
                        }
                        AdvSectionTitle(p,m,"Supported formats")
                        AdvText("PNG · JPEG · WebP · HEIC (device support)",p,m,17,muted=true,maxLines=3)
                        AdvText("Editable SVG · layered PSD RGB8 · GDRAW",p,m,17,muted=true,maxLines=3)
                        AdvText("PDF / PDF-compatible AI page preview · OBJ 2D preview",p,m,17,muted=true,maxLines=4)
                        AdvText("English and Bengali OCR runs locally from selected scans.",p,m,17,muted=true,maxLines=4)
                    }
                    Column(Modifier.weight(.493f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                        Row(Modifier.weight(.76f).fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            AdvPane(p,m,Modifier.weight(.53f),scroll=false,tag="advanced-import-assets"){
                                AdvSectionTitle(p,m,"Asset Library",supplement=assets.size.toString())
                                AdvField(p,m,search,{search=it.take(100)},"advanced-import-search",Modifier.fillMaxWidth(),"Search assets…")
                                AdvTabs(p,m,listOf(AdvTab("all","All"),AdvTab("images","Images"),AdvTab("vector","Vector"),AdvTab("documents","Docs")),filter,"advanced-import-filter",{filter=it})
                                LazyColumn(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(m.gap)){
                                    val visible=assets.filter{it.name.contains(search,true)&&(filter=="all"||filter=="images"&&it.kind in setOf("png","jpeg","webp","heic","camera","3d-render")||filter=="vector"&&it.kind=="svg"||filter=="documents"&&it.kind in setOf("pdf","scan","project","psd"))}
                                    if(visible.isEmpty())item{AdvText("No matching imported assets. Choose a real file or capture an image.",p,m,18,muted=true,maxLines=6)}
                                    items(visible.chunked(2)){group->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                        group.forEach{a->Column(Modifier.weight(1f).advPanel(p,m.d(9,4f),a.objectId==selectedAsset).padding(m.gap)){
                                            val actual=remember(doc,a){runCatching{AdvancedImportExportMedia.isolate(doc,a)}.getOrNull()}
                                            actual?.let{AdvancedArtworkThumb(p,m,it,Modifier.fillMaxWidth().height(m.d(88,50f)),"advanced-asset-preview-${a.objectId}",maxDimension=180)}
                                            AdvButton(p,m,a.name,"advanced-asset-card-${a.objectId}",{selectedAsset=a.objectId},Modifier.fillMaxWidth(),chosen=a.objectId==selectedAsset,compact=true)
                                            AdvText(a.kind.uppercase(),p,m,14,muted=true)
                                        }};if(group.size==1)Spacer(Modifier.weight(1f))
                                    }}
                                }
                            }
                            AdvPane(p,m,Modifier.weight(.47f),tag="advanced-import-preview"){
                                AdvSectionTitle(p,m,"Asset Preview")
                                val actual=remember(doc,asset){asset?.let{runCatching{AdvancedImportExportMedia.isolate(doc,it)}.getOrNull()}?:doc}
                                AdvancedArtworkThumb(p,m,actual,Modifier.fillMaxWidth().aspectRatio(1.17f),"advanced-import-real-preview",maxDimension=480)
                                AdvText(asset?.name?:doc.title,p,m,23,strong=true,maxLines=2)
                                AdvText("${actual.width} × ${actual.height} canvas pixels",p,m,17,muted=true)
                                AdvToggle(p,m,"Export selected source asset","advanced-export-selected-asset",selectedOnly&&asset!=null){selectedOnly=it&&asset!=null}
                                asset?.let{a->AdvButton(p,m,"Open source layer","advanced-asset-open-layer",{guardPaperDetail{perform{engine.selectFrame(a.frameId);engine.selectLayer(a.layerId);engine.selectAdvancedObject(a.objectId)};onPageChange(AdvancedDrawingPage.Layers)}},Modifier.fillMaxWidth(),StudioGlyph.Layers)}
                            }
                        }
                        AdvPane(p,m,Modifier.weight(.24f),scroll=false,tag="advanced-export-queue"){
                            Row(verticalAlignment=Alignment.CenterVertically){AdvText("Batch Export Queue (${queue.size})",p,m,22,Modifier.weight(1f),strong=true)
                                AdvButton(p,m,"Add","advanced-export-queue-add",{
                                    try{val s=spec();AdvancedImportExportMedia.preflight(selectedDocument,s);require(queue.size<8){"Batch limit: 8 items."};queue.add(AdvancedExportQueueItem(title=selectedDocument.title,document=selectedDocument,spec=s));info="Queued exact snapshot."}catch(e:Exception){info=e.message}
                                },glyph=StudioGlyph.Plus);AdvButton(p,m,"Export ZIP","advanced-export-batch",{guardPaperDetail{export(true)}},glyph=StudioGlyph.Export,chosen=true,enabled=queue.isNotEmpty()&&!busy)}
                            Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                queue.forEach{q->Row(Modifier.advPanel(p,m.d(9,4f)).padding(m.gap),verticalAlignment=Alignment.CenterVertically){
                                    Column{AdvText(q.title,p,m,17,strong=true);AdvText("${q.spec.format.uppercase()} · ${q.spec.width}×${q.spec.height}",p,m,15,muted=true)}
                                    AdvIcon(p,m,StudioGlyph.Trash,"Remove queued export","advanced-export-remove-${q.id}",{queue.remove(q)},px=38)
                                }}
                            }
                        }
                    }
                    AdvPane(p,m,Modifier.weight(.30f),tag="advanced-export-inspector"){
                        AdvSectionTitle(p,m,"Export")
                        AdvText("Format",p,m,19,strong=true)
                        listOf(listOf("png","jpg","svg"),listOf("psd","ai","pdf")).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){row.forEach{f->AdvButton(p,m,f.uppercase(),"advanced-export-format-$f",{guardPaperDetail{
                            if(f=="ai")dialog="illustrator" else{
                                format=f;if(f in setOf("svg","psd","gdraw")){width=selectedDocument.width;height=selectedDocument.height};if(f=="jpg")transparent=false;if(f !in setOf("png","jpg"))embedded=false
                            }
                        }},Modifier.weight(1f),chosen=format==f)}}}
                        AdvButton(p,m,"GDRAW editable project","advanced-export-format-gdraw",{format="gdraw";width=selectedDocument.width;height=selectedDocument.height;embedded=false},Modifier.fillMaxWidth(),StudioGlyph.Save,format=="gdraw")
                        AdvText("Illustrator: actual SVG or PDF interchange, not proprietary .ai output.",p,m,14,muted=true,maxLines=4)
                        AdvSectionTitle(p,m,"Resolution")
                        val intrinsic=format in setOf("svg","psd","gdraw")
                        if(intrinsic)AdvText("Original ${selectedDocument.width} × ${selectedDocument.height} pixels",p,m,18)
                        else{
                            AdvNumber(p,m,width.toDouble(),1.0..4096.0,"Width","advanced-export-width",{width=it.toInt()})
                            AdvNumber(p,m,height.toDouble(),1.0..4096.0,"Height","advanced-export-height",{height=it.toInt()})
                            AdvButton(p,m,"Original dimensions","advanced-export-original",{width=selectedDocument.width;height=selectedDocument.height},Modifier.fillMaxWidth(),StudioGlyph.Fit)
                            AdvText("Aspect-preserving fit; no hidden crop or stretch.",p,m,14,muted=true,maxLines=3)
                        }
                        AdvSectionTitle(p,m,"Colour Profile")
                        AdvText("sRGB · actual rendered pixels",p,m,17)
                        if(format=="jpg")AdvSlider(p,m,"JPEG quality","advanced-export-quality",quality.toDouble(),1.0..100.0,{quality=it.toInt()},format={"${it.toInt()}%"})
                        if(format=="psd"){AdvToggle(p,m,"Preserve layers","advanced-export-layers",layers){layers=it};AdvText("RGB8 PSD: up to 4096 px per side and six megapixels, including original 2560 × 1600 artwork.",p,m,15,muted=true,maxLines=3)}
                        else if(format=="gdraw")AdvText("All editable document data and layers preserved.",p,m,16,muted=true,maxLines=3)
                        if(format in setOf("png","jpg"))AdvToggle(p,m,"Embed sRGB ICC profile","advanced-export-icc",embedded){embedded=it}
                        if(format!="jpg"&&format!="gdraw")AdvToggle(p,m,"Transparent background","advanced-export-transparent",transparent){transparent=it}
                        AdvButton(p,m,"Advanced Options","advanced-export-advanced",{guardPaperDetail{dialog="advanced"}},Modifier.fillMaxWidth(),StudioGlyph.Settings)
                        AdvButton(p,m,"Animation / video export","advanced-export-animation",{guardPaperDetail{onPageChange(AdvancedDrawingPage.Animation)}},Modifier.fillMaxWidth(),StudioGlyph.Animation)
                        AdvButton(p,m,if(busy)"Preparing actual file…"else"Export","advanced-export-start",{guardPaperDetail{export(false)}},Modifier.fillMaxWidth(),StudioGlyph.Export,chosen=true,enabled=!busy&&pendingOutput==null)
                        receipt?.let{AdvText("Last output: ${it.bytes} bytes · ${it.width}×${it.height}",p,m,16,muted=true,maxLines=3)}
                        info?.let{AdvText(it,p,m,16,muted=true,maxLines=7)}
                    }
                }
            }
        }
        when(dialog){
            "illustrator"->AdvDialog(p,m,"Illustrator interchange","advanced-export-illustrator-dialog",{closeUntracked("illustrator")}){
                AdvText("Proprietary Illustrator .ai editing/export is not available. Export actual editable SVG geometry where possible, or a true PDF raster page for Illustrator.",p,m,18,muted=true,maxLines=7)
                AdvButton(p,m,"SVG interchange","advanced-export-illustrator-svg",{closeUntracked("illustrator"){format="svg";width=selectedDocument.width;height=selectedDocument.height;embedded=false}},Modifier.fillMaxWidth(),StudioGlyph.Vector,chosen=true)
                AdvButton(p,m,"PDF interchange","advanced-export-illustrator-pdf",{closeUntracked("illustrator"){format="pdf";embedded=false}},Modifier.fillMaxWidth(),StudioGlyph.Paper)
            }
            "advanced"->AdvDialog(p,m,"Advanced export options","advanced-export-advanced-dialog",{closeUntracked("advanced")}){
                val current=spec()
                AdvText("Actual output: ${current.width} × ${current.height} pixels · ${current.format.uppercase()}",p,m,18,strong=true,maxLines=3)
                AdvText("Document resolution ${selectedDocument.resolutionDpi?:300} dpi. Edit original paper settings in Canvas & Paper if needed.",p,m,17,muted=true,maxLines=5)
                if(format in setOf("png","jpg"))AdvToggle(p,m,"Embed original sRGB ICC profile","advanced-export-advanced-profile",embedded){embedded=it}
                if(format=="psd")AdvToggle(p,m,"Preserve editable layers","advanced-export-advanced-layers",layers){layers=it}
                if(format!="jpg"&&format!="gdraw")AdvToggle(p,m,"Transparent paper","advanced-export-advanced-transparent",transparent){transparent=it}
                AdvButton(p,m,"Canvas & Paper Settings","advanced-export-paper",{guardPaperDetail{closeUntracked("advanced"){onPageChange(AdvancedDrawingPage.CanvasPaper)}}},Modifier.fillMaxWidth(),StudioGlyph.Paper)
                AdvButton(p,m,"Done","advanced-export-advanced-done",{closeUntracked("advanced")},Modifier.fillMaxWidth(),StudioGlyph.Check,chosen=true)
            }
            "pages"->AdvDialog(p,m,"Drawing workspaces","advanced-import-pages",{closeUntracked("pages")}){readyAdvancedDrawingPages.forEach{page->AdvButton(p,m,page.title,"advanced-import-open-${page.id}",{guardPaperDetail{closeUntracked("pages"){onPageChange(page)}}},Modifier.fillMaxWidth(),advancedPageGlyph(page))}}
            "scan"->AdvDialog(p,m,"Scan Document","advanced-scan-dialog",{closeUntracked("scan")}){
                AdvButton(p,m,"Capture with camera","advanced-scan-camera",{guardPaperDetail{closeUntracked("scan"){capture("scan",paperInputs)}}},Modifier.fillMaxWidth(),StudioGlyph.Shapes)
                AdvButton(p,m,"Select stored image","advanced-scan-picker",{guardPaperDetail{closeUntracked("scan"){pick("scan",paperInputs)}}},Modifier.fillMaxWidth(),StudioGlyph.Import)
            }
            "replace"->{
                val request=paperModalRequest;val displayed=importDocument
                fun dismiss(){closeModal(request,"replace",displayed){dialog=null;importDocument=null}}
                AdvDialog(p,m,"Replace current editable drawing?","advanced-project-replace-dialog",::dismiss){
                    AdvText("Imported project/PSD contains real layers. Replacing the current document clears its in-memory Undo history. Save the existing document first if you want to keep it.",p,m,18,muted=true,maxLines=8)
                    if(request!=null&&displayed!=null)AdvText(displayed.title+" · "+displayed.width+" × "+displayed.height,p,m,18,strong=true,maxLines=4)
                    AdvButton(p,m,"Replace with imported drawing","advanced-project-replace-confirm",{
                        val value=if(request!=null)displayed else importDocument
                        if(currentModal(request,"replace",displayed)&&value!=null&&engine.document.id==importAtId&&(request==null||(!busy&&importDocument===displayed))){
                            if(perform{engine.replaceDocument(value.copy(id=engine.document.id));true}){
                                dismiss();selectedAsset=null;width=engine.document.width;height=engine.document.height;info="Opened actual editable document"
                            }
                        }else if(request==null&&paperModalRequest==null)info="The current document changed; reselect the file."
                    },Modifier.fillMaxWidth(),chosen=true)
                    if(request!=null)info?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
                }
            }
            "pdf"->{
                val request=paperModalRequest;val displayed=pdfBytes
                fun dismiss(){closeModal(request,"pdf",displayed){dialog=null;pdfBytes=null}}
                fun current()=currentModal(request,"pdf",displayed)&&(request==null||pdfBytes===displayed)
                AdvDialog(p,m,"PDF page preview","advanced-pdf-dialog",::dismiss){
                    AdvText("$pdfName · $pdfCount pages. Imports one actual rasterized page, not proprietary Illustrator paths.",p,m,18,muted=true,maxLines=5)
                    AdvNumber(p,m,pdfIndex.toDouble(),1.0..pdfCount.coerceAtLeast(1).toDouble(),"Page","advanced-pdf-page",{
                        if(request==null&&paperModalRequest==null||request!=null&&current()&&!busy)pdfIndex=it.toInt()
                    })
                    AdvButton(p,m,"Import page","advanced-pdf-import",{
                        val bytes=if(request!=null)displayed else pdfBytes
                        if(bytes!=null&&current()&&(request==null||!busy)){
                            val page=pdfIndex;val name=pdfName
                            busy=true;scope.launch{try{
                                val raster=withContext(Dispatchers.IO){AdvancedImportExportMedia.pdf(context,bytes,if(request!=null)page-1 else pdfIndex-1,if(request!=null)name else pdfName)}
                                if(request==null&&paperModalRequest==null||request!=null&&current()&&pdfIndex==page){
                                    if(insert(raster))dismiss()
                                }
                            }catch(e:kotlinx.coroutines.CancellationException){if(request!=null)throw e else info=e.message}
                            catch(e:Exception){if(ownsModal(request,"pdf",displayed))info=e.message}
                            finally{busy=false}}
                        }
                    },Modifier.fillMaxWidth(),StudioGlyph.Import,chosen=true,enabled=!busy)
                    if(request!=null)info?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
                }
            }
            "ocr"->{
                val request=paperModalRequest;val displayed=pendingScanBytes;val scan=pendingScan
                fun dismiss(){closeModal(request,"ocr",displayed){dialog=null;pendingScan=null;pendingScanBytes=null;ocrText=""}}
                fun current()=currentModal(request,"ocr",displayed)&&(request==null||pendingScanBytes===displayed&&pendingScan===scan)
                fun ready()=current()&&(request==null||!busy)
                AdvDialog(p,m,"Offline text recognition","advanced-ocr-dialog",::dismiss){
                    val bmp by produceState<Bitmap?>(null,scan){if(request!=null)value=null;value=withContext(Dispatchers.Default){scan?.let{val b=java.util.Base64.getDecoder().decode(it.pngBase64);BitmapFactory.decodeByteArray(b,0,b.size)}}}
                    bmp?.let{Image(it.asImageBitmap(),"Actual selected scan",Modifier.fillMaxWidth().height(m.d(200,100f)),contentScale=ContentScale.Fit)}
                    AdvTabs(p,m,listOf(AdvTab("eng","English"),AdvTab("ben","Bengali"),AdvTab("eng+ben","Both")),ocrLanguage,"advanced-ocr-language",{if(ready())ocrLanguage=it})
                    AdvText("Recognizes selected scan locally using bundled Tesseract. Review recognized text before inserting.",p,m,16,muted=true,maxLines=4)
                    AdvButton(p,m,if(busy)"Recognizing…"else"Recognize text","advanced-ocr-recognize",{
                        val scanBytes=if(request!=null)displayed else pendingScanBytes
                        if(scanBytes!=null&&ready()){
                            val language=ocrLanguage;busy=true;scope.launch{try{
                                val result=withContext(Dispatchers.Default){
                                    val original=AdvancedImportExportMedia.ocrBitmap(scanBytes)
                                    try{AdvancedOfflineOcr.recognize(context,original,if(request!=null)language else ocrLanguage)}finally{original.recycle()}
                                }
                                if(current()&&(request==null||language==ocrLanguage)){
                                    ocrText=result;if(ocrText.isBlank())info="No text recognized. Try a sharper scan."
                                }
                            }catch(e:kotlinx.coroutines.CancellationException){if(request!=null)throw e else info=e.message}
                            catch(e:Exception){if(ownsModal(request,"ocr",displayed))info=e.message}
                            catch(e:LinkageError){if(ownsModal(request,"ocr",displayed))info="The bundled local OCR engine is unavailable on this device."}
                            finally{busy=false}}
                        }
                    },Modifier.fillMaxWidth(),StudioGlyph.Text,chosen=true,enabled=!busy&&pendingScanBytes!=null)
                    if(ocrText.isNotBlank()){
                        AdvSectionTitle(p,m,"Review recognized text")
                        BasicTextField(ocrText,{if(ready())ocrText=it.take(20000)},Modifier.fillMaxWidth().heightIn(min=m.d(115,65f),max=m.d(250,125f)).advPanel(p,m.radius).padding(m.gap).testTag("advanced-ocr-text"),
                            textStyle=TextStyle(color=p.ink,fontSize=m.f(18)),cursorBrush=SolidColor(p.gold),singleLine=false,minLines=4,maxLines=12,readOnly=request!=null&&busy)
                        AdvButton(p,m,"Copy all recognized text","advanced-ocr-copy",{
                            if(ready()){(context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(android.content.ClipData.newPlainText("Recognized scan text",ocrText));info="Complete recognized text copied locally."}
                        },Modifier.fillMaxWidth(),StudioGlyph.Duplicate,enabled=request==null||!busy)
                        if(ocrText.length>2000)AdvText("An editable text object supports up to 2000 characters. Copy the full result, shorten the selection or insert the original scan.",p,m,15,muted=true,maxLines=4)
                    }
                    AdvButton(p,m,"Insert recognized text","advanced-ocr-insert",{
                        if(ready()&&(request==null||ocrText.isNotBlank()&&ocrText.length<=2000)&&perform{engine.insertAdvancedText(ocrText,GeometryPoint(doc.width*.16,doc.height*.2),AdvancedTextStyle(fillColor=engine.brush.color))})dismiss()
                    },Modifier.fillMaxWidth(),enabled=ocrText.isNotBlank()&&ocrText.length<=2000&&(request==null||!busy))
                    AdvButton(p,m,"Insert original scan image","advanced-ocr-image",{
                        if(ready()&&scan!=null&&insert(scan))dismiss()
                    },Modifier.fillMaxWidth(),StudioGlyph.Import,enabled=request==null||!busy)
                    info?.let{AdvText(it,p,m,16,muted=true,maxLines=5)}
                }
            }
        }
    }
}
private fun deliverExport(context:Context,scope:kotlinx.coroutines.CoroutineScope,uri:Uri?,pending:AdvancedExportReceipt?,clear:()->Unit,
    success:(AdvancedExportReceipt)->Unit,failure:(String?)->Unit,cancel:()->Unit={}){
    clear();if(pending==null)return
    scope.launch{
        try{
            if(uri!=null){withContext(NonCancellable+Dispatchers.IO){
                require(pending.file.canonicalPath.startsWith(context.cacheDir.canonicalPath+"/advanced-export-"))
                require(pending.file.isFile&&pending.file.length()==pending.bytes&&pending.bytes>0)
                val written=context.contentResolver.openOutputStream(uri,"w")?.use{out->pending.file.inputStream().use{it.copyTo(out)}}?:error("Could not open destination.")
                require(written==pending.bytes){"Output copy was incomplete."}}
                success(pending)
            }else cancel()
        }catch(e:Exception){failure(e.message?: "Could not save output.")}
        finally{withContext(NonCancellable+Dispatchers.IO){pending.file.parentFile?.takeIf{it.canonicalPath.startsWith(context.cacheDir.canonicalPath+"/advanced-export-")}?.deleteRecursively()}}
    }
}
