package com.grapsee.notes

import android.graphics.Bitmap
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
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID
import kotlin.math.roundToInt

private val paperAnimationReceiptSaver=listSaver<AdvancedAnimationExportReceipt?,Any>(
    save={r->if(r==null)emptyList()else listOf(r.file.absolutePath,r.format,r.width,r.height,r.frames,r.sourceDurationMs,r.encodedDurationMs,r.note)},
    restore={if(it.size!=8)null else AdvancedAnimationExportReceipt(File(it[0] as String),it[1] as String,it[2] as Int,it[3] as Int,it[4] as Int,it[5] as Int,it[6] as Int,it[7] as String)})
private val paperVideoFormats=setOf("mp4","webm")
private val paperAnimatedFormats=paperVideoFormats+setOf("gif","png-sequence")
internal fun paperExportResolution(doc:DrawingDocument,maximum:Int,video:Boolean):Pair<Int,Int>{
    require(maximum in 64..2048)
    val factor=minOf(1.0,maximum.toDouble()/maxOf(doc.width,doc.height))
    val w=(doc.width*factor).roundToInt().coerceAtLeast(1); val h=(doc.height*factor).roundToInt().coerceAtLeast(1)
    return if(video)((w+1)/2*2) to ((h+1)/2*2) else w to h
}
/** Actual Paper transfer landing. Static image/document export delegates to
 * the existing authorized SAF pipeline; video uses the existing exact native
 * evaluated animation encoder and runtime device-capability decision. */
@Composable internal fun PaperAdvancedTransferLanding(engine:DrawingEngine,dark:Boolean,revision:Int,busyImage:Boolean,imageInfo:String?,
    onMutation:()->Unit,onPage:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,onFullControls:()->Unit,
    onImport:()->Unit,onCamera:()->Unit,onClipboard:()->Unit,onImageExport:(String,Int,Int)->Unit,modifier:Modifier=Modifier){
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
    var info by remember{mutableStateOf<String?>(null)}
    var exporting by remember{mutableStateOf(false)}
    var progress by remember{mutableDoubleStateOf(0.0)}
    var job by remember{mutableStateOf<Job?>(null)}
    var pending by rememberSaveable(stateSaver=paperAnimationReceiptSaver){mutableStateOf<AdvancedAnimationExportReceipt?>(null)}
    val exportState=remember(timeline,doc,range,fps){paperAnimationRange(timeline,doc,range,fps)}
    val video=paperExportResolution(doc,maximum,true)
    val resolved=paperExportResolution(doc,maximum,format in paperVideoFormats)
    val codecs by produceState<List<String>?>(null,video,fps){
        value=null
        value=withContext(Dispatchers.Default){runCatching{AdvancedAnimationExportMedia.availableVideoFormats(video.first,video.second,fps)}.getOrDefault(emptyList())}
    }
    val canExport=format !in paperVideoFormats||format in codecs.orEmpty()
    val preview by produceState<Bitmap?>(null,doc,timeline,timeline.playheadMs){
        value=null
        value=try{withContext(Dispatchers.Default){DrawingRaster.renderAdvancedAnimation(doc,timeline,timeline.activeSceneId,timeline.playheadMs,768,false)}}
        catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
    }
    fun deliver(uri:Uri?){
        val result=pending?:return;pending=null
        if(uri==null){result.file.delete();info="Export destination cancelled.";return}
        scope.launch{
            try{withContext(NonCancellable+Dispatchers.IO){
                require(result.file.canonicalPath.startsWith(context.cacheDir.canonicalPath+"/paper-animation-exports/")&&result.file.isFile&&result.file.length()>0)
                val copied=context.contentResolver.openOutputStream(uri,"w")?.use{output->result.file.inputStream().use{it.copyTo(output)}}?:error("Could not open the chosen destination.")
                require(copied==result.file.length()){"Export copy was incomplete."}
            };info="Exported ${result.frames} actual frames · ${result.width} × ${result.height}. ${result.note}"}
            catch(e:kotlinx.coroutines.CancellationException){throw e}
            catch(e:Exception){info=e.message?.take(170)?:"Could not write export."}
            finally{result.file.delete()}
        }
    }
    val mp4=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("video/mp4"),::deliver)
    val webm=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("video/webm"),::deliver)
    val gif=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/gif"),::deliver)
    val zip=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/zip"),::deliver)
    fun export(){
        if(exporting||busyImage||pending!=null)return
        if(format !in paperAnimatedFormats){onImageExport(format,resolved.first,resolved.second);return}
        val actual=exportState?:run{info="The selected frame range is invalid.";return}
        if(!canExport){info="This Android device does not provide a compatible encoder at the chosen resolution and frame rate.";return}
        val snapshot=doc;val fixedFormat=format;val side=maximum;val fixedRange=range;val actualTimeline=timeline
        exporting=true;progress=0.0;info=null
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
                pending=result
                val filename=AdvancedImportExportMedia.safeName(snapshot.title)+".$ext"
                when(fixedFormat){"mp4"->mp4.launch(filename);"webm"->webm.launch(filename);"gif"->gif.launch(filename);else->zip.launch(filename)}
            }catch(e:kotlinx.coroutines.CancellationException){output.delete();throw e}
            catch(e:Exception){pending=null;output.delete();info=e.message?.take(180)?:"Animation export failed."}
            catch(_:OutOfMemoryError){pending=null;output.delete();info="Choose a smaller export size."}
            finally{exporting=false}
        }
    }
    val rail:(String)->Unit={id->when(id){"pan"->{focus=!focus;zoom=1f};"brush"->onPage(AdvancedDrawingPage.BrushLibrary);
        "eraser"->onPortraitTool("erase.hard");"workspaces"->{dialog="pages"};else->AdvancedDrawingPage.fromId(id)?.let(onPage)}}
    PaperAdvancedChrome("Import & export",AdvancedDrawingPage.ImportExport,dark,
        PaperAdvancedActions(onClose,{engine.undo();onMutation()},{engine.redo();onMutation()},engine.canUndo,engine.canRedo,zoom,{dialog="zoom"},
            {focus=!focus;zoom=1f},{onPage(AdvancedDrawingPage.Layers)},{tab="export"},{dialog="pages"},onSave),modifier){pp,regular->
        PaperAdvancedSplit(pp,regular,"workspaces",rail,focused=focus,main={
            Column(Modifier.fillMaxSize().padding(horizontal=if(regular)74.dp else 12.dp,vertical=if(regular)22.dp else 9.dp)){
                Box(Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(5.dp)).background(pp.surface).testTag("paper-export-preview"),contentAlignment=Alignment.Center){
                    preview?.let{Image(it.asImageBitmap(),"Actual drawing to export",Modifier.fillMaxSize().graphicsLayer(scaleX=zoom,scaleY=zoom),contentScale=ContentScale.Fit)}
                        ?:PaperText("Rendering actual drawing…",pp,12f,color=pp.secondary)
                }
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText(doc.title,pp,15f,true,Modifier.weight(1f),maxLines=2)
                    val clips=exportState?.scenes?.sumOf{it.clips.size}?:0
                    PaperText("$clips frames · $fps fps",pp,11.8f,color=pp.secondary,maxLines=2)
                }
            }
        },inspector={
            PaperAdvancedSegment(pp,listOf("import" to "Import","export" to "Export"),tab,"paper-transfer-tab"){tab=it}
            Spacer(Modifier.height(9.dp))
            if(tab=="import"){
                PaperAdvancedPrimary(pp,"Choose file","paper-import-device",!busyImage&&!exporting,onImport)
                PaperAdvancedPrimary(pp,"Camera","paper-import-camera",!busyImage&&!exporting,onCamera)
                PaperAdvancedPrimary(pp,"Clipboard","paper-import-clipboard",!busyImage&&!exporting,onClipboard)
                TextButton(onClick=onFullControls,modifier=Modifier.heightIn(min=48.dp).testTag("paper-import-full")){
                    PaperText("Scanner and more import tools",pp,12.5f,color=pp.action,maxLines=3)
                }
            }else{
                val names=listOf("mp4" to "MP4 video","webm" to "WebM video","gif" to "GIF animation","png-sequence" to "PNG sequence",
                    "png" to "PNG image","jpg" to "JPEG image","svg" to "SVG vector","psd" to "PSD layered","pdf" to "PDF","gdraw" to "GDRAW project")
                val choices=names.map{(id,name)->id to if(id in paperVideoFormats&&codecs!=null&&id !in codecs.orEmpty())"$name · unavailable"else name}
                PaperAdvancedChoice(pp,"Format",format,choices,"paper-export-format",enabled=!exporting&&!busyImage){format=it}
                if(format in setOf("svg","psd","gdraw"))PaperText("Original: ${doc.width} × ${doc.height}",pp,12.5f,color=pp.secondary)
                else{
                    val sizes=(listOf(480,720,1080,1920,2048,maximum)+maxOf(doc.width,doc.height).coerceIn(64,2048)).distinct().sorted()
                    PaperAdvancedChoice(pp,"Resolution",maximum.toString(),sizes.map{size->
                        val d=paperExportResolution(doc,size,format in paperVideoFormats)
                        size.toString() to "${d.first} × ${d.second}"
                    }.distinctBy{it.second}.let{opts->if(opts.none{it.first==maximum.toString()})opts+(maximum.toString() to "${resolved.first} × ${resolved.second}")else opts},
                        "paper-export-resolution",enabled=!exporting&&!busyImage){maximum=it.toInt()}
                }
                if(format in paperAnimatedFormats){
                    PaperAdvancedChoice(pp,"Frame rate",fps.toString(),AdvancedAnimationState.allowedFps.map{it.toString() to "$it fps"},
                        "paper-export-fps",enabled=!exporting){fps=it.toInt()}
                    PaperAdvancedChoice(pp,"Range",range,listOf("all" to "All frames","scene" to "Current scene","frame" to "Current frame"),
                        "paper-export-range",enabled=!exporting){range=it}
                }
                if(exporting){
                    PaperText("${(progress*100).roundToInt()}% rendered",pp,12.5f,true,color=pp.action)
                    TextButton(onClick={job?.cancel()},modifier=Modifier.heightIn(min=48.dp).testTag("paper-export-cancel")){PaperText("Cancel export",pp,13f,color=pp.destructive)}
                }else PaperAdvancedPrimary(pp,if(busyImage)"Preparing…"else if(format in paperVideoFormats)"Export video"else if(format in paperAnimatedFormats)"Export animation"else"Export",
                    "paper-export-start",!busyImage&&pending==null&&canExport,::export)
                if(format in paperVideoFormats&&codecs!=null&&!canExport)PaperText("No compatible native encoder for this choice.",pp,11.5f,color=pp.secondary,maxLines=3)
            }
            (info?:imageInfo)?.let{PaperText(it,pp,11.5f,color=pp.secondary,maxLines=5)}
        })
    }
    when(dialog){
        "pages"->PaperAdvancedWorkspaceMenu(p,AdvancedDrawingPage.ImportExport,{dialog=null},onFullControls,onPage)
        "zoom"->PaperAdvancedZoomDialog(p,zoom,{zoom=it},{dialog=null})
    }
}
