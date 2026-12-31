package com.grapsee.notes

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** A new Paper timeline projects only the user's actual stored frames and
 * real durations; existing advanced projects are never rewritten. */
internal fun paperTimelineFromFrames(document:DrawingDocument):AdvancedAnimationState {
    val scenes=mutableListOf<AdvancedAnimationScene>()
    var clips=mutableListOf<AdvancedFrameClip>()
    var duration=0
    fun flush(){
        if(clips.isNotEmpty()){
            scenes+=AdvancedAnimationScene(name="Scene ${scenes.size+1}",durationMs=duration,clips=clips.toList())
            clips=mutableListOf();duration=0
        }
    }
    document.frames.forEach{frame->
        if(duration+frame.durationMs>120000)flush()
        clips+=AdvancedFrameClip(frame.id,duration,frame.durationMs)
        duration+=frame.durationMs
    }
    flush()
    val scene=scenes.first{it.clips.any{clip->clip.frameId==document.activeFrameId}}
    return AdvancedAnimationState(scenes,scene.id,fps=12,playheadMs=scene.clips.first{it.frameId==document.activeFrameId}.startMs,
        onionPrevious=1,onionNext=0,onionOpacity=.32,loopPlayback=true)
}
internal fun paperAnimationRange(state:AdvancedAnimationState,document:DrawingDocument,range:String,fps:Int):AdvancedAnimationState?{
    val actual=state.settingFps(fps)?:return null
    return when(range){
        "all"->actual
        "scene"->actual.copy(scenes=listOf(actual.activeScene)).takeIf{it.isValid()}
        "frame"->{
            val frameId=actual.activeScene.frameAt(actual.playheadMs)
            val frame=document.frames.firstOrNull{it.id==frameId}?:return null
            AdvancedAnimationState.fromFrame(frame.id,name="Selected frame",durationMs=frame.durationMs)?.settingFps(fps)
        }
        else->null
    }
}
@Composable internal fun PaperAdvancedAnimationWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPage:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,onFullControls:()->Unit,modifier:Modifier=Modifier){
    val context=LocalContext.current
    remember(context.applicationContext){DrawingRaster.initialize(context.applicationContext);true}
    val doc=remember(engine,revision){engine.document}
    val initial=remember(doc.id,doc.frames.map{it.id to it.durationMs}){paperTimelineFromFrames(doc)}
    val state=doc.advancedAnimationState?:initial
    val scene=state.activeScene
    val p=GrapseePaperPalette(dark)
    var time by rememberSaveable(scene.id){mutableIntStateOf(state.playheadMs)}
    var playing by remember{mutableStateOf(false)}
    val loop=if(state.loopPlayback==false)"once"else"forever"
    var zoom by rememberSaveable{mutableFloatStateOf(1f)}
    var focus by rememberSaveable{mutableStateOf(false)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var playbackGeneration by remember(engine){mutableIntStateOf(0)}
    var playbackReceipt by remember(engine){mutableStateOf<PaperPreviewReceipt<Bitmap>?>(null)}
    val previewGate=remember(engine){Mutex()}
    val previewDiagnostics=rememberPaperPreviewDiagnostics(engine,"animation")
    var feedback by remember{mutableStateOf<String?>(null)}
    val onion=state.onionPrevious>0||state.onionNext>0
    var restoreOnionPrevious by rememberSaveable(doc.id){mutableIntStateOf(state.onionPrevious.takeIf{it>0||state.onionNext>0}?:1)}
    var restoreOnionNext by rememberSaveable(doc.id){mutableIntStateOf(state.onionNext)}
    // Undo/redo or an externally changed scene must not leave a stale
    // out-of-range local playhead. Playback itself remains local and smooth.
    LaunchedEffect(scene.id,scene.durationMs,state.playheadMs){if(!playing)time=state.playheadMs.coerceIn(0,scene.durationMs)}
    val selectedIndex=scene.clips.indexOfLast{it.startMs<=time.coerceIn(0,scene.durationMs)}.coerceAtLeast(0)
    fun nextState(value:AdvancedAnimationState?,at:Int=time):Boolean{
        playing=false
        if(value==null){feedback="Timeline change exceeds supported limits.";return false}
        val next=value.seeking(at.coerceIn(0,value.activeScene.durationMs))?:return false
        if(!engine.setAdvancedAnimationState(next)){feedback=engine.lastError?:"Could not update actual animation.";return false}
        time=next.playheadMs;onMutation();feedback=null;return true
    }
    fun seek(at:Int){
        playing=false;time=at.coerceIn(0,scene.durationMs)
        if(engine.advancedAnimationState!=null){engine.seekAdvancedAnimation(time);onMutation()}
    }
    // Explicit Add/Duplicate publishes one genuine frame + timeline change.
    // A previously unanimated source receives its actual projected timeline
    // only as part of that same user-owned commit, never on opening.
    fun appendFrame(duplicate:Boolean){
        playing=false
        val sourceFrameId=scene.clips[selectedIndex].frameId
        engine.clearReportedError()
        if(engine.appendAdvancedAnimationFrame(duplicate,sourceFrameId,if(engine.advancedAnimationState==null)state else null)){
            time=engine.advancedAnimationState?.playheadMs?:time;onMutation();feedback=null
        }else feedback=engine.lastError?:"Could not add the editable animation frame."
    }
    val owner=PaperPreviewOwner(doc,state,scene.id)
    val requestedTime=time.coerceIn(0,scene.durationMs)
    val stillRequest=PaperPreviewRequest(owner,requestedTime,onion)
    val playbackRequest=PaperPreviewRequest(owner,requestedTime,false)
    val liveOwner by rememberUpdatedState(owner)
    val still=rememberPaperEvaluatedPreview(engine,stillRequest,!playing,previewGate,previewDiagnostics)
    val preview=if(playing)playbackReceipt?.currentFor(playbackRequest,playbackGeneration)else still.bitmap
    LaunchedEffect(engine,owner,playing,loop,playbackGeneration){
        if(!playing)return@LaunchedEffect
        val generation=playbackGeneration
        val queued=SystemClock.elapsedRealtime()
        fun current()=playing&&playbackGeneration==generation&&liveOwner==owner&&engine.document===doc
        previewDiagnostics.record("playback queued",queued)
        try{
            val projection=previewGate.withLock{withContext(Dispatchers.Default){
                previewDiagnostics.record("playback prepare start",queued)
                AdvancedAnimationMedia.prepare(doc,state).also{previewDiagnostics.record("playback prepared",queued)}
            }}
            val start=SystemClock.elapsedRealtime();val initialTime=time
            var first=true
            while(isActive&&current()){
                val elapsed=initialTime+SystemClock.elapsedRealtime()-start
                val frameTime=if(loop=="forever")(elapsed%scene.durationMs).toInt()else elapsed.coerceAtMost(scene.durationMs.toLong()).toInt()
                val request=PaperPreviewRequest(owner,frameTime,false)
                val bitmap=renderPaperPreviewBitmap(previewGate){
                    DrawingRaster.renderAdvancedAnimationPlan(projection.project(scene.id,frameTime),768)
                }
                if(!current()){bitmap.recycle();break}
                // One atomic native state publication: the displayed bitmap
                // and its real playhead cannot refer to different frames.
                Snapshot.withMutableSnapshot {
                    time=frameTime;playbackReceipt=PaperPreviewReceipt(request,generation,bitmap)
                }
                if(first){previewDiagnostics.record("playback first frame accepted",queued);first=false}
                if(loop!="forever"&&frameTime>=scene.durationMs){playing=false;break}
                delay((1000/state.fps).toLong().coerceAtLeast(1))
            }
            previewDiagnostics.record("playback stopped",queued)
        }catch(e:kotlinx.coroutines.CancellationException){previewDiagnostics.record("playback canceled",queued);throw e}
        catch(_:OutOfMemoryError){
            previewDiagnostics.record("playback memory error",queued)
            if(current()){feedback="Not enough memory for animation playback.";playing=false}
        }catch(e:Exception){
            previewDiagnostics.record("playback render error",queued)
            if(current()){feedback=e.message?.take(150)?:"Could not render actual animation.";playing=false}
        }
    }
    fun go(page:AdvancedDrawingPage){
        playing=false
        if(page==AdvancedDrawingPage.ImportExport&&!nextState(state,time))return
        onPage(page)
    }
    // The timeline is a rendered preview, never a pan-able editable canvas.
    // Canvas uses the existing Back semantics: stop actual playback and
    // retain the committed timeline; playback ticks remain transient.
    fun leavePreview(){playing=false;onClose()}
    val rail:(String)->Unit={id->when(id){"pan"->leavePreview();"brush"->go(AdvancedDrawingPage.BrushLibrary);
        "eraser"->{playing=false;onPortraitTool("erase.hard")};"workspaces"->{playing=false;dialog="pages"};else->AdvancedDrawingPage.fromId(id)?.let(::go)}}
    PaperAdvancedChrome("Animation & timeline",AdvancedDrawingPage.Animation,dark,
        PaperAdvancedActions(::leavePreview,{playing=false;engine.undo();onMutation()},{playing=false;engine.redo();onMutation()},engine.canUndo,engine.canRedo,
            zoom,{dialog="zoom"},{focus=!focus;zoom=1f},{go(AdvancedDrawingPage.Layers)},{go(AdvancedDrawingPage.ImportExport)},{playing=false;dialog="pages"},
            {playing=false;if(nextState(state,time))onSave()}),modifier){pp,regular->
        PaperAdvancedStaticSplit(pp,regular,"workspaces",rail,focused=focus,main={
            PaperAnimationLanding(pp,regular,doc,scene,preview,if(playing)null else still.error,still.retry,selectedIndex,playing,zoom,
                onPlay={
                    if(!playing){if(time>=scene.durationMs)time=0;playbackGeneration++;playbackReceipt=null;feedback=null}
                    playing=!playing
                },
                onPrev={seek(scene.clips[(selectedIndex-1).coerceAtLeast(0)].startMs)},onNext={seek(scene.clips[(selectedIndex+1).coerceAtMost(scene.clips.lastIndex)].startMs)},
                onSeek={seek(scene.clips[it].startMs)},onDuplicate={appendFrame(true)},onAdd={appendFrame(false)})
        },inspector={
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                PaperText("Playback",pp,16.5f,true,Modifier.weight(1f))
                PaperIconButton("Repeat","Toggle loop playback",pp,Modifier.testTag("paper-animation-loop-toggle"),size=19.dp,tint=if(loop=="forever")pp.action else pp.muted){nextState(state.copy(loopPlayback=loop!="forever"))}
            }
            Spacer(Modifier.height(5.dp))
            if(state.scenes.size>1)PaperAdvancedChoice(pp,"Scene",scene.id,state.scenes.map{it.id to it.name},"paper-animation-scene"){id->nextState(state.selectingScene(id),0)}
            PaperAdvancedChoice(pp,"Frame rate",state.fps.toString(),AdvancedAnimationState.allowedFps.map{it.toString() to "$it fps"},"paper-animation-fps"){nextState(state.settingFps(it.toInt()))}
            PaperAdvancedChoice(pp,"Loop",loop,listOf("once" to "Once","forever" to "Forever"),"paper-animation-loop"){nextState(state.copy(loopPlayback=it=="forever"))}
            PaperAdvancedToggle(pp,"Onion skin",onion,"paper-animation-onion"){enabled->
                if(enabled)nextState(state.settingOnion(restoreOnionPrevious,restoreOnionNext,state.onionOpacity))
                else{restoreOnionPrevious=state.onionPrevious;restoreOnionNext=state.onionNext;nextState(state.settingOnion(0,0,state.onionOpacity))}
            }
            // Preserve the measured one-slider previous-only landing. Each
            // enabled direction reads and edits its actual persisted opacity.
            val onlyNext=state.onionPrevious==0&&state.onionNext>0
            val primaryOpacity=if(onlyNext)state.onionNextOpacity?:state.onionOpacity else state.onionPreviousOpacity?:state.onionOpacity
            PaperAdvancedRange(pp,if(onlyNext)"Next frame"else"Previous frame",primaryOpacity,0.0..1.0,
                "paper-animation-onion-opacity",enabled=onion){value->
                nextState(if(onlyNext)state.settingOnionOpacities(state.onionPreviousOpacity,value)
                    else state.settingOnionOpacities(value,state.onionNextOpacity))
            }
            if(state.onionPrevious>0&&state.onionNext>0){
                PaperAdvancedRange(pp,"Next frame",state.onionNextOpacity?:state.onionOpacity,0.0..1.0,"paper-animation-next-onion-opacity"){value->
                    nextState(state.settingOnionOpacities(state.onionPreviousOpacity,value))
                }
            }
            PaperAdvancedPrimary(pp,"Export animation","advanced-animation-export"){go(AdvancedDrawingPage.ImportExport)}
            feedback?.let{PaperText(it,pp,11.5f,color=pp.destructive,maxLines=3)}
        })
    }
    when(dialog){
        "pages"->PaperAdvancedWorkspaceMenu(p,AdvancedDrawingPage.Animation,{dialog=null},onFullControls,::go)
        "zoom"->PaperAdvancedZoomDialog(p,zoom,{zoom=it},{dialog=null})
    }
}
@Composable private fun PaperAnimationLanding(p:GrapseePaperPalette,regular:Boolean,doc:DrawingDocument,scene:AdvancedAnimationScene,preview:Bitmap?,
    previewError:String?,retryPreview:()->Unit,index:Int,playing:Boolean,zoom:Float,onPlay:()->Unit,onPrev:()->Unit,onNext:()->Unit,onSeek:(Int)->Unit,onDuplicate:()->Unit,onAdd:()->Unit){
    Column(Modifier.fillMaxSize().padding(horizontal=if(regular)16.dp else 6.dp,vertical=8.dp),horizontalAlignment=Alignment.CenterHorizontally){
        Box(Modifier.weight(1f).fillMaxWidth(if(regular).75f else .96f).clip(RoundedCornerShape(5.dp)).background(p.surface).testTag("advanced-animation-preview"),contentAlignment=Alignment.Center){
            if(preview!=null)Image(preview.asImageBitmap(),"Actual evaluated animation frame",Modifier.fillMaxSize().graphicsLayer(scaleX=zoom,scaleY=zoom),contentScale=ContentScale.Fit)
            else if(previewError!=null)Column(Modifier.padding(8.dp),horizontalAlignment=Alignment.CenterHorizontally){
                PaperText(previewError,p,12f,color=p.destructive)
                PaperTextAction(p,"Retry preview","paper-animation-preview-retry",onClick=retryPreview)
            }else PaperText("Rendering actual scene…",p,12f,color=p.secondary)
        }
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
            PaperIconButton("SkipBack","Previous frame",p,Modifier.testTag("advanced-animation-prev-frame"),size=17.dp,enabled=index>0,action=onPrev)
            Box(Modifier.size(48.dp).testTag("advanced-animation-play").semantics{contentDescription=if(playing)"Pause animation"else"Play animation"}
                .clickable(role=Role.Button,onClick=onPlay),contentAlignment=Alignment.Center){
                if(!playing)GrapseePaperIcon("Play",null,Modifier.size(20.dp),tint=p.action)
                else Canvas(Modifier.size(20.dp)){for(x in listOf(.34f,.66f))drawLine(p.action,Offset(size.width*x,size.height*.2f),
                    Offset(size.width*x,size.height*.8f),3.dp.toPx(),StrokeCap.Round)}
            }
            PaperIconButton("SkipForward","Next frame",p,Modifier.testTag("advanced-animation-next-frame"),size=17.dp,enabled=index<scene.clips.lastIndex,action=onNext)
            PaperText("Frame ${index+1} of ${scene.clips.size}",p,12.5f,true,Modifier.weight(1f),maxLines=2)
            PaperIconButton("CopyPlus","Duplicate current frame",p,Modifier.testTag("paper-animation-duplicate-frame"),size=19.dp,action=onDuplicate)
            PaperIconButton("Plus","Add blank frame",p,Modifier.testTag("paper-animation-add-frame"),size=20.dp,tint=p.action,action=onAdd)
        }
        LazyRow(Modifier.fillMaxWidth().heightIn(min=58.dp).testTag("paper-animation-frames"),horizontalArrangement=Arrangement.spacedBy(5.dp)){
            itemsIndexed(scene.clips,key={i,clip->"${clip.frameId}-${clip.startMs}-$i"}){i,clip->
                PaperAnimationThumb(p,doc,clip.frameId,i,i==index,{onSeek(i)})
            }
        }
    }
}
@Composable private fun PaperAnimationThumb(p:GrapseePaperPalette,doc:DrawingDocument,frameId:String,index:Int,chosen:Boolean,action:()->Unit){
    val request=PaperThumbnailRequest(doc,frameId)
    val rendered by produceState<PaperCurrentReceipt<PaperThumbnailRequest,Bitmap>?>(null,request){
        value=null
        val bitmap=try{withContext(Dispatchers.Default){DrawingRaster.render(request.document,request.frameId,maxDimension=152)}}
        catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
        value=bitmap?.let{PaperCurrentReceipt(request,0,it)}
    }
    // produceState retains the previous value until its new producer runs.
    // Show only pixels from the exact immutable current frame source.
    val bitmap=rendered?.currentFor(request,0)
    val shape=RoundedCornerShape(6.dp)
    Box(Modifier.size(60.dp,58.dp).clip(shape).then(if(chosen)Modifier.border(1.7.dp,p.action,shape).padding(2.dp)else Modifier)
        .testTag("paper-animation-frame-$index").semantics{selected=chosen}.clickable(role=Role.Button,onClick=action),contentAlignment=Alignment.Center){
        bitmap?.let{Image(it.asImageBitmap(),"Actual frame ${index+1}",Modifier.fillMaxSize().clip(shape),contentScale=ContentScale.Crop)}
        Box(Modifier.align(Alignment.BottomStart).clip(RoundedCornerShape(5.dp)).background(if(chosen)p.primaryFill else Color(0xb0181434)).padding(horizontal=6.dp,vertical=3.dp)){
            PaperText((index+1).toString(),p,11.5f,true,color=Color.White)
        }
    }
}
