package com.grapsee.notes

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID
import kotlin.math.roundToInt

private val paperAnimationReceiptSaver=listSaver<AdvancedAnimationExportReceipt?,Any>(
    save={r->if(r==null)emptyList()else listOf(r.file.absolutePath,r.format,r.width,r.height,r.frames,r.sourceDurationMs,r.encodedDurationMs,r.note)},
    restore={if(it.size!=8)null else AdvancedAnimationExportReceipt(File(it[0] as String),it[1] as String,it[2] as Int,it[3] as Int,it[4] as Int,it[5] as Int,it[6] as Int,it[7] as String)})
private val paperVideoFormats=setOf("mp4","webm")
private val paperAnimatedFormats=paperVideoFormats+setOf("gif","png-sequence")
internal fun paperTransferPreviewRequest(doc:DrawingDocument,timeline:AdvancedAnimationState,format:String,
    staticDocument:DrawingDocument,staticTransparent:Boolean):PaperPreviewRequest{
    val owner=PaperPreviewOwner(doc,timeline,timeline.activeSceneId)
    if(format in paperAnimatedFormats)return PaperPreviewRequest(owner,timeline.playheadMs,false,transferFormat=format)
    val transparent=if(format=="gdraw")staticDocument.transparentPaper==true else staticTransparent&&format!="jpg"
    return PaperPreviewRequest(owner,0,false,transferFormat=format,
        staticExport=PaperStaticExportPreviewSource(staticDocument,staticDocument.activeFrameId,transparent))
}
internal fun paperExportResolution(doc:DrawingDocument,maximum:Int,video:Boolean):Pair<Int,Int>{
    require(maximum in 64..2048)
    val factor=minOf(1.0,maximum.toDouble()/maxOf(doc.width,doc.height))
    val w=(doc.width*factor).roundToInt().coerceAtLeast(1); val h=(doc.height*factor).roundToInt().coerceAtLeast(1)
    return if(video)((w+1)/2*2) to ((h+1)/2*2) else w to h
}
/** A transfer owns its operation until actual terminal receipt/cancel.
 * Read live state at the action boundary, never only a composed disabled
 * flag; a captured route/history/segment callback may run after Start. */
/** Each accepted device/Camera/clipboard input has its exact immutable
 * drawing owner, not merely a matching persistent document ID. */
internal class PaperTransferInputRequest(val source:DrawingDocument)
internal fun paperTransferInputMatches(request:PaperTransferInputRequest?,owner:PaperTransferInputRequest?,document:DrawingDocument):Boolean=
    request!=null&&request===owner&&request.source===document
/** A decoded actual file must own the exact displayed confirmation
 * incarnation independently of the drawing's persistent or reference ID. */
internal class PaperTransferModalRequest(val input:PaperTransferInputRequest,val kind:String,val payload:Any)
internal fun paperTransferModalOwns(request:PaperTransferModalRequest?,owner:PaperTransferModalRequest?,kind:String,payload:Any?):Boolean=
    request!=null&&request===owner&&request.kind==kind&&request.payload===payload
internal fun paperTransferModalMatches(request:PaperTransferModalRequest?,owner:PaperTransferModalRequest?,kind:String,payload:Any?,document:DrawingDocument):Boolean=
    paperTransferModalOwns(request,owner,kind,payload)&&request?.input?.source===document
/** A previously rendered non-file dialog has no authority over a later
 * tracked decoded file confirmation, even on the same Drawing instance. */
internal fun paperTransferUntrackedModalOwns(paper:Boolean,renderedKind:String,currentKind:String?,owner:PaperTransferModalRequest?):Boolean=
    !paper||currentKind==renderedKind&&owner==null
internal fun paperTransferOperationBlocked(parentOwned:Boolean,encoding:Boolean,pendingDestination:Boolean):Boolean=
    parentOwned||encoding||pendingDestination
internal fun withPaperTransferOperation(parentOwned:()->Boolean,encoding:()->Boolean,pendingDestination:()->Boolean,
    onBlocked:()->Unit,action:()->Unit):Boolean{
    if(paperTransferOperationBlocked(parentOwned(),encoding(),pendingDestination())){onBlocked();return false}
    action();return true
}
/** Actual Paper transfer landing. Static image/document export delegates to
 * the existing authorized SAF pipeline; video uses the existing exact native
 * evaluated animation encoder and runtime device-capability decision. */
@Composable internal fun PaperAdvancedTransferLanding(engine:DrawingEngine,dark:Boolean,revision:Int,busyImage:Boolean,imageInfo:String?,feedback:PaperTransferFeedback,
    beginFeedback:()->String?,publishFeedback:(String,PaperExportStage,String?)->Boolean,
    parentOperationOwned:()->Boolean,currentFeedback:()->PaperTransferFeedback,
    onMutation:()->Unit,onPage:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,onFullControls:()->Unit,
    onImport:()->Unit,onCamera:()->Unit,onClipboard:()->Unit,onImageExport:(String,Int,Int,String)->Unit,
    staticDocument:DrawingDocument,staticTransparent:Boolean,modifier:Modifier=Modifier){
    val context=LocalContext.current;val scope=rememberCoroutineScope()
    remember(context.applicationContext){DrawingRaster.initialize(context.applicationContext);true}
    val doc=remember(engine,revision){engine.document}
    val initial=remember(doc.id,doc.frames.map{it.id to it.durationMs}){paperTimelineFromFrames(doc)}
    val timeline=doc.advancedAnimationState?:initial
    val p=GrapseePaperPalette(dark)
    var tab by rememberSaveable{mutableStateOf("export")}
    var format by rememberSaveable{mutableStateOf("mp4")}
    var maximum by rememberSaveable(doc.id){mutableIntStateOf(minOf(1920,maxOf(doc.width,doc.height)).coerceAtLeast(64))}
    var fps by rememberSaveable(doc.id){mutableIntStateOf(timeline.fps)}
    var range by rememberSaveable{mutableStateOf("all")}
    var zoom by rememberSaveable{mutableFloatStateOf(1f)}
    var focus by rememberSaveable{mutableStateOf(false)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var exporting by remember{mutableStateOf(false)}
    var progress by remember{mutableDoubleStateOf(0.0)}
    var job by remember{mutableStateOf<Job?>(null)}
    var pending by rememberSaveable(stateSaver=paperAnimationReceiptSaver){mutableStateOf<AdvancedAnimationExportReceipt?>(null)}
    var pendingFeedbackToken by rememberSaveable{mutableStateOf<String?>(null)}
    val transferBusy=busyImage||paperTransferOperationBlocked(parentOperationOwned(),exporting,pending!=null)
    var blockedNotice by remember{mutableStateOf<String?>(null)}
    fun operationOwned()=paperTransferOperationBlocked(parentOperationOwned(),exporting,pending!=null)
    fun guardTransfer(action:()->Unit){
        withPaperTransferOperation(parentOperationOwned,{exporting},{pending!=null},{
            blockedNotice=when{
                exporting->"An export is rendering. Cancel export or wait for it to finish."
                currentFeedback().stage==PaperExportStage.WRITING->"Saving the actual file. Wait for the result."
                currentFeedback().stage==PaperExportStage.CHOOSING->"Finish or cancel the actual destination chooser."
                else->"Please wait for the current file operation."
            }
        }){blockedNotice=null;action()}
    }
    // The OS Back action is still real; only an active Paper operation
    // blocks it. A native document chooser handles its own Back separately.
    androidx.activity.compose.BackHandler{guardTransfer(onClose)}
    LaunchedEffect(transferBusy){if(!transferBusy)blockedNotice=null}
    val selection=PaperTransferSelection(format,maximum,fps,range)
    val exportState=remember(timeline,doc,range,fps){paperAnimationRange(timeline,doc,range,fps)}
    val video=paperExportResolution(doc,maximum,true)
    val resolved=paperExportResolution(doc,maximum,format in paperVideoFormats)
    val codecRequest=PaperCodecRequest(video.first,video.second,selection.fps)
    var codecAttempt by remember(engine){mutableIntStateOf(0)}
    val codecGeneration=codecAttempt
    val codecReceipt by produceState<PaperCurrentReceipt<PaperCodecRequest,PaperCodecCheck>?>(null,codecRequest,codecGeneration){
        value=null
        val formats=try{withContext(Dispatchers.Default){
            AdvancedAnimationExportMedia.availableVideoFormats(codecRequest.width,codecRequest.height,codecRequest.fps)
        }}catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
        value=PaperCurrentReceipt(codecRequest,codecGeneration,PaperCodecCheck(formats))
    }
    val codecCheck=codecReceipt?.currentFor(codecRequest,codecGeneration)
    val codecs=codecCheck?.formats
    val canExport=format !in paperVideoFormats||format in codecs.orEmpty()
    val previewGate=remember(engine){Mutex()}
    val previewDiagnostics=rememberPaperPreviewDiagnostics(engine,"transfer")
    val previewRequest=paperTransferPreviewRequest(doc,timeline,format,staticDocument,staticTransparent)
    val livePreviewRequest by rememberUpdatedState(previewRequest)
    val preview=rememberPaperEvaluatedPreview(engine,previewRequest,true,previewGate,previewDiagnostics)
    fun deliver(uri:Uri?,expectedFormat:String){
        val result=pending?:return
        // The real launcher is format-specific. A mismatched delayed
        // callback cannot consume another format's current pending file.
        if(result.format!=expectedFormat)return
        val token=pendingFeedbackToken
        pending=null;pendingFeedbackToken=null
        if(uri==null){result.file.delete();if(token!=null)publishFeedback(token,PaperExportStage.CANCELLED,"Export destination cancelled.");return}
        if(token==null||!publishFeedback(token,PaperExportStage.WRITING,null)){result.file.delete();return}
        scope.launch{
            try{withContext(NonCancellable+Dispatchers.IO){
                require(result.file.canonicalPath.startsWith(context.cacheDir.canonicalPath+"/paper-animation-exports/")&&result.file.isFile&&result.file.length()>0)
                val copied=context.contentResolver.openOutputStream(uri,"w")?.use{output->result.file.inputStream().use{it.copyTo(output)}}?:error("Could not open the chosen destination.")
                require(copied==result.file.length()){"Export copy was incomplete."}
            };publishFeedback(token,PaperExportStage.COMPLETE,"Exported ${result.frames} actual frames · ${result.width} × ${result.height}. ${result.note}")}
            catch(e:kotlinx.coroutines.CancellationException){publishFeedback(token,PaperExportStage.FAILED,"Export interrupted before confirmation. Check the destination before retrying.");throw e}
            catch(e:Exception){publishFeedback(token,PaperExportStage.FAILED,e.message?.take(170)?:"Could not write export.")}
            finally{result.file.delete()}
        }
    }
    val mp4=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("video/mp4")){deliver(it,"mp4")}
    val webm=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("video/webm")){deliver(it,"webm")}
    val gif=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/gif")){deliver(it,"gif")}
    val zip=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/zip")){deliver(it,"png-sequence")}
    fun export(){
        if(operationOwned())return
        val token=beginFeedback()?:return
        fun fail(message:String){publishFeedback(token,PaperExportStage.FAILED,message)}
        if(engine.document!==doc||selection!=PaperTransferSelection(format,maximum,fps,range)){
            fail("Export options changed. Review and tap Export again.");return
        }
        if(selection.format !in paperAnimatedFormats){
            if(livePreviewRequest!=previewRequest){fail("The selected artwork or export settings changed. Review the current preview.");return}
            onImageExport(selection.format,resolved.first,resolved.second,token);return
        }
        val actual=exportState?:run{fail("The selected frame range is invalid.");return}
        if(selection.format in paperVideoFormats){
            // Recheck the actual current receipt at the action boundary,
            // including a retry or selection change before recomposition.
            val proven=codecReceipt?.currentFor(codecRequest,codecAttempt)
            if(selection.format !in proven?.formats.orEmpty()){
                fail(when{proven==null->"Checking encoder availability for this choice."
                    proven.formats==null->"Could not confirm encoder availability. Retry the check."
                    else->"This Android device does not provide a compatible encoder at the chosen resolution and frame rate."})
                return
            }
        }
        val snapshot=doc;val fixedFormat=selection.format;val side=selection.maximum;val fixedRange=selection.range;val actualTimeline=timeline
        exporting=true;progress=0.0
        job=scope.launch{
            val ext=if(fixedFormat=="png-sequence")"zip"else fixedFormat
            val directory=File(context.cacheDir,"paper-animation-exports").apply{mkdirs()}
            val output=File(directory,"animation-${UUID.randomUUID()}.$ext")
            try{
                val plan=withContext(Dispatchers.Default){AdvancedAnimationMedia.prepare(snapshot,if(fixedRange=="frame")actualTimeline else actual)}
                val result=AdvancedAnimationExportMedia.export(snapshot,actual,fixedFormat,side,output,
                    {_,_,id,t,maxSide->
                        val evaluated=if(fixedRange=="frame")plan.project(actualTimeline.activeSceneId,actualTimeline.playheadMs)else plan.project(id,t)
                        DrawingRaster.renderAdvancedAnimationPlan(evaluated,maxSide)
                    },
                    progress={progress=it.coerceIn(0.0,1.0)})
                require(result.file.isFile&&result.file.length()>0){"Encoder produced no verified file."}
                if(!publishFeedback(token,PaperExportStage.CHOOSING,null)){output.delete();return@launch}
                pending=result;pendingFeedbackToken=token
                val filename=AdvancedImportExportMedia.safeName(snapshot.title)+".$ext"
                when(fixedFormat){"mp4"->mp4.launch(filename);"webm"->webm.launch(filename);"gif"->gif.launch(filename);else->zip.launch(filename)}
            }catch(e:kotlinx.coroutines.CancellationException){output.delete();pending=null;pendingFeedbackToken=null;publishFeedback(token,PaperExportStage.CANCELLED,"Export cancelled.");throw e}
            catch(e:Exception){pending=null;pendingFeedbackToken=null;output.delete();fail(e.message?.take(180)?:"Animation export failed.")}
            catch(_:OutOfMemoryError){pending=null;pendingFeedbackToken=null;output.delete();fail("Choose a smaller export size.")}
            finally{exporting=false}
        }
    }
    val rail:(String)->Unit={id->guardTransfer{
        when(id){
            "pan"->onClose()
            "brush"->onPage(AdvancedDrawingPage.BrushLibrary)
            "eraser"->onPortraitTool("erase.hard")
            "workspaces"->dialog="pages"
            else->AdvancedDrawingPage.fromId(id)?.let(onPage)
        }
    }}
    PaperAdvancedChrome("Import & export",AdvancedDrawingPage.ImportExport,dark,
        PaperAdvancedActions({guardTransfer(onClose)},{guardTransfer{engine.undo();onMutation()}},{guardTransfer{engine.redo();onMutation()}},
            engine.canUndo,engine.canRedo,zoom,{guardTransfer{dialog="zoom"}},
            {guardTransfer{focus=!focus;zoom=1f}},{guardTransfer{onPage(AdvancedDrawingPage.Layers)}},
            {guardTransfer{tab="export"}},{guardTransfer{dialog="pages"}},{guardTransfer(onSave)}),modifier){pp,regular->
        // Only this real regular Transfer workspace has the measured
        // selected bottom-rail clipping defect. Compact and other pages
        // retain their existing genuine scroll behavior.
        CompositionLocalProvider(LocalPaperPinTransferWorkspaces provides regular){
        PaperAdvancedStaticSplit(pp,regular,"workspaces",rail,focused=focus,main={
            Column(Modifier.fillMaxSize().padding(horizontal=if(regular)74.dp else 12.dp,vertical=if(regular)22.dp else 9.dp)){
                Box(Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(5.dp)).background(pp.surface).testTag("paper-export-preview"),contentAlignment=Alignment.Center){
                    val bitmap=preview.bitmap;val error=preview.error
                    if(bitmap!=null)Image(bitmap.asImageBitmap(),"Actual drawing to export",Modifier.fillMaxSize().graphicsLayer(scaleX=zoom,scaleY=zoom),contentScale=ContentScale.Fit)
                    else if(error!=null)Column(Modifier.padding(8.dp),horizontalAlignment=Alignment.CenterHorizontally){
                        PaperText(error,pp,12f,color=pp.destructive)
                        PaperTextAction(pp,"Retry preview","paper-transfer-preview-retry",onClick=preview.retry)
                    }else PaperText("Rendering actual drawing…",pp,12f,color=pp.secondary)
                }
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    val still=previewRequest.staticExport
                    PaperText(still?.document?.title?:doc.title,pp,15f,true,Modifier.weight(1f),maxLines=2)
                    if(still!=null)PaperText("Active frame · ${resolved.first} × ${resolved.second}",pp,11.8f,color=pp.secondary,maxLines=2)
                    else{val clips=exportState?.scenes?.sumOf{it.clips.size}?:0
                        PaperText("$clips frames · $fps fps",pp,11.8f,color=pp.secondary,maxLines=2)}
                }
            }
        },inspector={
            PaperAdvancedSegment(pp,listOf("import" to "Import","export" to "Export"),tab,"paper-transfer-tab",enabled=!transferBusy){next->guardTransfer{tab=next}}
            Spacer(Modifier.height(9.dp))
            if(tab=="import"){
                PaperAdvancedPrimary(pp,"Choose file","paper-import-device",!transferBusy){guardTransfer(onImport)}
                PaperAdvancedPrimary(pp,"Camera","paper-import-camera",!transferBusy){guardTransfer(onCamera)}
                PaperAdvancedPrimary(pp,"Clipboard","paper-import-clipboard",!transferBusy){guardTransfer(onClipboard)}
                TextButton(onClick={guardTransfer(onFullControls)},enabled=!transferBusy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-import-full")){
                    PaperText("Scanner and more import tools",pp,12.5f,color=pp.action,maxLines=3)
                }
            }else{
                val names=listOf("mp4" to "MP4 video","webm" to "WebM video","gif" to "GIF animation","png-sequence" to "PNG sequence",
                    "png" to "PNG image","jpg" to "JPEG image","svg" to "SVG vector","psd" to "PSD layered","pdf" to "PDF","gdraw" to "GDRAW project")
                val choices=names.map{(id,name)->id to if(id in paperVideoFormats&&codecs!=null&&id !in codecs.orEmpty())"$name · unavailable"else name}
                PaperAdvancedChoice(pp,"Format",format,choices,"paper-export-format",enabled=!transferBusy){next->guardTransfer{format=next}}
                if(format in setOf("svg","psd","gdraw"))PaperText("Original: ${doc.width} × ${doc.height}",pp,12.5f,color=pp.secondary)
                else{
                    val sizes=(listOf(480,720,1080,1920,2048,maximum)+maxOf(doc.width,doc.height).coerceIn(64,2048)).distinct().sorted()
                    PaperAdvancedChoice(pp,"Resolution",maximum.toString(),sizes.map{size->
                        val d=paperExportResolution(doc,size,format in paperVideoFormats)
                        size.toString() to "${d.first} × ${d.second}"
                    }.distinctBy{it.second}.let{opts->if(opts.none{it.first==maximum.toString()})opts+(maximum.toString() to "${resolved.first} × ${resolved.second}")else opts},
                        "paper-export-resolution",enabled=!transferBusy){next->guardTransfer{maximum=next.toInt()}}
                }
                if(format in paperAnimatedFormats){
                    PaperAdvancedChoice(pp,"Frame rate",fps.toString(),AdvancedAnimationState.allowedFps.map{it.toString() to "$it fps"},
                        "paper-export-fps",enabled=!transferBusy){next->guardTransfer{fps=next.toInt()}}
                    PaperAdvancedChoice(pp,"Range",range,listOf("all" to "All frames","scene" to "Current scene","frame" to "Current frame"),
                        "paper-export-range",enabled=!transferBusy){next->guardTransfer{range=next}}
                }
                if(exporting){
                    PaperText("${(progress*100).roundToInt()}% rendered",pp,12.5f,true,color=pp.action)
                    val ownedJob=job
                    TextButton(onClick={if(exporting&&job===ownedJob)ownedJob?.cancel()},modifier=Modifier.heightIn(min=48.dp).testTag("paper-export-cancel")){PaperText("Cancel export",pp,13f,color=pp.destructive)}
                }else PaperAdvancedPrimary(pp,when{
                    feedback.stage==PaperExportStage.CHOOSING->"Choosing destination…"
                    feedback.stage==PaperExportStage.WRITING->"Saving actual file…"
                    busyImage||feedback.stage==PaperExportStage.PREPARING->"Preparing…"
                    format in paperVideoFormats&&codecCheck==null->"Checking encoder…"
                    format in paperVideoFormats->"Export video"
                    format in paperAnimatedFormats->"Export animation"
                    else->"Export"
                },"paper-export-start",!transferBusy&&canExport,::export)
                if(format in paperVideoFormats&&codecCheck!=null){
                    if(codecs==null){
                        PaperText("Could not confirm encoder availability.",pp,11.5f,color=pp.destructive,maxLines=3)
                        PaperTextAction(pp,"Retry encoder check","paper-export-codec-retry",!transferBusy){guardTransfer{codecAttempt++}}
                    }else if(!canExport)PaperText("No compatible native encoder for this choice.",pp,11.5f,color=pp.secondary,maxLines=3)
                }
            }
            if(transferBusy)blockedNotice?.let{PaperText(it,pp,11.5f,modifier=Modifier.testTag("paper-transfer-operation-busy"),color=pp.secondary,maxLines=4)}
            val ownsExportFeedback=tab=="export"&&feedback.token!=null
            (if(ownsExportFeedback)feedback.message else imageInfo)?.let{message->
                val actualStage=if(ownsExportFeedback)feedback.stage else null
                val description=when(actualStage){
                    PaperExportStage.PREPARING->"Preparing export"
                    PaperExportStage.CHOOSING->"Choosing export destination"
                    PaperExportStage.WRITING->"Saving export"
                    PaperExportStage.COMPLETE->"Export complete"
                    PaperExportStage.FAILED->"Export failed"
                    PaperExportStage.CANCELLED->"Export cancelled"
                    null->null
                }
                // Screen readers receive the genuine outcome alongside the
                // existing visible message, not a separate status element.
                val semantics=if(description==null)Modifier else Modifier.testTag("paper-transfer-feedback").semantics{stateDescription=description}
                PaperText(message,pp,11.5f,modifier=semantics,color=pp.secondary,maxLines=5)
            }
        })
        }
    }
    when(dialog){
        "pages"->PaperAdvancedWorkspaceMenu(p,AdvancedDrawingPage.ImportExport,{dialog=null},{guardTransfer(onFullControls)},{page->guardTransfer{onPage(page)}})
        "zoom"->PaperAdvancedZoomDialog(p,zoom,{next->guardTransfer{zoom=next}},{dialog=null})
    }
}
