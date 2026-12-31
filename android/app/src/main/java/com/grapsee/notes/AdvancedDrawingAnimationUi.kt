package com.grapsee.notes

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID
import kotlin.math.roundToInt

private val animationReceiptSaver=listSaver<AdvancedAnimationExportReceipt?,Any>(
    save={r->if(r==null)emptyList()else listOf(r.file.absolutePath,r.format,r.width,r.height,r.frames,r.sourceDurationMs,r.encodedDurationMs,r.note)},
    restore={if(it.size!=8)null else AdvancedAnimationExportReceipt(File(it[0] as String),it[1] as String,it[2] as Int,it[3] as Int,it[4] as Int,it[5] as Int,it[6] as Int,it[7] as String)}
)
private fun seconds(ms:Int)="%.2fs".format(java.util.Locale.ROOT,ms/1000.0)
private fun timelineTime(ms:Int)="%02d:%02d.%02d".format(java.util.Locale.ROOT,ms/60000,(ms/1000)%60,(ms%1000)/10)
@Composable private fun AnimationEasingCurve(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,id:String,modifier:Modifier,curve:AdvancedTimingCurve?=null){
    Canvas(modifier.advPanel(p,m.d(8,4f)).padding(m.d(5,3f))){
        val path=Path();for(i in 0..64){val t=i/64.0;val v=AdvancedAnimationEasing.value(id,t,if(id=="custom")curve else null)?:t;val x=size.width*t.toFloat();val y=size.height*(1-v.toFloat())
            if(i==0)path.moveTo(x,y)else path.lineTo(x,y)}
        drawPath(path,p.olive,style=Stroke(2.dp.toPx()))
    }
}
@Composable internal fun AdvancedAnimationWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier){
    val doc=engine.document
    val initial=remember(doc.id){AdvancedAnimationState.fromFrame(doc.activeFrameId)!!}
    val state=doc.advancedAnimationState?:initial
    val scene=state.activeScene
    var tab by rememberSaveable{mutableStateOf("animation")};var time by rememberSaveable(scene.id){mutableIntStateOf(state.playheadMs)}
    var playing by remember{mutableStateOf(false)}
    val onionEnabled=state.onionPrevious>0||state.onionNext>0
    var restoreOnionPrevious by rememberSaveable{mutableIntStateOf(1)}
    var restoreOnionNext by rememberSaveable{mutableIntStateOf(1)}
    var targetId by rememberSaveable{mutableStateOf<String?>(null)}
    var targetKind by rememberSaveable{mutableStateOf("layer")}
    var channelId by rememberSaveable{mutableStateOf("translation-x")}
    var easing by rememberSaveable{mutableStateOf("linear")}
    var keyCurve by rememberSaveable(stateSaver=timingCurveSaver){mutableStateOf(AdvancedTimingCurve.easeInOut)}
    var timingRequest by remember(doc.id){mutableStateOf<TimingCurveRequest?>(null)}
    var value by rememberSaveable{mutableDoubleStateOf(0.0)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var sceneName by rememberSaveable{mutableStateOf("")}
    var sceneDuration by rememberSaveable{mutableDoubleStateOf(5000.0)}
    var sceneFrame by rememberSaveable{mutableStateOf(doc.activeFrameId)}
    var clipboard by remember(doc.id){mutableStateOf<AdvancedTimelineClipboard?>(null)}
    var chosenKeys by remember(scene.id){mutableStateOf(emptySet<AdvancedTimelineKeyRef>())}
    var drag by remember(scene.id){mutableStateOf<TimelineDrag?>(null)}
    var multi by rememberSaveable{mutableStateOf(false)}
    var snap by rememberSaveable{mutableStateOf(true)}
    var replace by remember(scene.id){mutableStateOf(false)}
    var feedback by remember{mutableStateOf<String?>(null)}
    var preview by remember{mutableStateOf<Bitmap?>(null)}
    var dragProblem by remember{mutableStateOf<String?>(null)}
    var exportSize by rememberSaveable{mutableDoubleStateOf(768.0)}
    var exportFormat by rememberSaveable{mutableStateOf("gif")}
    var exportJob by remember{mutableStateOf<Job?>(null)}
    var exportBusy by remember{mutableStateOf(false)}
    var exportProgress by remember{mutableDoubleStateOf(0.0)}
    var pendingFile by rememberSaveable(stateSaver=animationReceiptSaver){mutableStateOf<AdvancedAnimationExportReceipt?>(null)}
    val exportScale=minOf(1.0,exportSize.roundToInt().toDouble()/maxOf(doc.width,doc.height))
    val exportWidth=(doc.width*exportScale).roundToInt().coerceAtLeast(1)
    val exportHeight=(doc.height*exportScale).roundToInt().coerceAtLeast(1)
    val videoWidth=(exportWidth+1)/2*2;val videoHeight=(exportHeight+1)/2*2
    val formats by produceState<List<String>>(listOf("gif","png-sequence"),videoWidth,videoHeight,state.fps){
        this.value=listOf("gif","png-sequence")+withContext(Dispatchers.Default){runCatching{AdvancedAnimationExportMedia.availableVideoFormats(videoWidth,videoHeight,state.fps)}.getOrDefault(emptyList())}
    }
    val currentFrame=doc.frames.find{it.id==scene.frameAt(time)}?:doc.activeFrame
    val channel=AdvancedAnimationChannel.fromId(channelId)?:AdvancedAnimationChannel.TranslationX
    val selectedTrack=scene.tracks.find{it.targetId==targetId&&it.targetKind==targetKind&&it.channel==channel.id}
    val selectedKey=selectedTrack?.keyframes?.find{it.timeMs==time}
    val currentScope=rememberCoroutineScope();val context=LocalContext.current
    fun saveState(next:AdvancedAnimationState?,atMs:Int=time):Boolean{
        playing=false
        if(next==null){feedback="The timeline edit would exceed supported bounds or invalidate an existing clip.";return false}
        val actual=next.seeking(atMs.coerceIn(0,next.activeScene.durationMs))?:next
        engine.clearReportedError()
        if(engine.setAdvancedAnimationState(actual)){onMutation();feedback=null;return true}
        feedback=engine.lastError?:"The timeline cannot reference missing artwork.";return false
    }
    fun commitTimeline(result:AdvancedTimelineEdit,at:Int=time):Boolean{
        if(!saveState(result.state,at))return false
        chosenKeys=result.selection;time=at;return true
    }
    fun editKeys(operation:()->AdvancedTimelineEdit):Boolean=try{commitTimeline(operation())}catch(e:IllegalArgumentException){
        feedback=e.message?:"Cannot edit the selected keys.";false
    }catch(e:IllegalStateException){feedback=e.message?:"The selected track is no longer available.";false}
    fun pickTrack(track:AdvancedAnimationTrack){playing=false;targetId=track.targetId;targetKind=track.targetKind;channelId=track.channel}
    fun tapLane(track:AdvancedAnimationTrack,ref:AdvancedTimelineKeyRef?,at:Int){
        pickTrack(track);time=at
        if(ref==null){if(!multi)chosenKeys=emptySet();return}
        chosenKeys=when{!multi->setOf(ref);ref in chosenKeys->chosenKeys-ref;chosenKeys.size<AdvancedTimelineEditing.maximumSelection->chosenKeys+ref
            else->{feedback="Select at most ${AdvancedTimelineEditing.maximumSelection} keys.";chosenKeys}}
    }
    fun beginDrag(track:AdvancedAnimationTrack,key:AdvancedTimelineKeyRef){
        pickTrack(track)
        val movable=when{key in chosenKeys->chosenKeys;multi&&chosenKeys.size<AdvancedTimelineEditing.maximumSelection->chosenKeys+key;else->setOf(key)}
        dragProblem=null;chosenKeys=movable;drag=TimelineDrag(engine.document,state,movable,key)
    }
    fun finishDrag(commit:Boolean){
        val before=drag?:return;drag=null;dragProblem=null
        if(!commit||before.delta==0)return
        try{
            val result=before.proposed(engine.document,replace)
            commitTimeline(result,before.grabbed.timeMs+before.delta)
        }catch(e:IllegalArgumentException){feedback=e.message?:"The selected keys cannot move there."}
    }
    fun copyKeys(cut:Boolean){
        if(chosenKeys.isEmpty())return
        try{
            val result=AdvancedTimelineEditing.copy(state,scene.id,chosenKeys)
            if(!cut||editKeys{AdvancedTimelineEditing.remove(state,scene.id,chosenKeys)}){
                clipboard=result;feedback=(if(cut)"Cut" else "Copied")+" ${result.entries.size} keyframes."
            }
        }catch(e:IllegalArgumentException){feedback=e.message}
    }
    fun pasteKeys(retarget:Boolean){
        val c=clipboard?:return
        val id=if(retarget)targetId?:return else null;val kind=if(retarget)targetKind else null
        val targets=c.entries.map{(id?:it.targetId) to (kind?:it.targetKind)}.toSet()
        if(!targets.all{(objectId,type)->doc.frames.any{f->f.layers.any{l->if(type=="layer")l.id==objectId else l.objects.any{it.id==objectId}}}}){
            feedback="An original artwork target is missing. Choose a compatible destination.";return
        }
        editKeys{AdvancedTimelineEditing.paste(state,scene.id,c,time,replace,id,kind)}
    }
    LaunchedEffect(scene.tracks){val present=scene.tracks.flatMap{t->t.keyframes.map{AdvancedTimelineKeyRef(t.id,it.timeMs)}}.toSet();chosenKeys=chosenKeys.intersect(present)}
    LaunchedEffect(scene.id){time=state.playheadMs;targetId=null}
    LaunchedEffect(targetId,channelId,time,selectedTrack){
        value=selectedTrack?.valueAt(time)?:channel.neutral
        selectedKey?.let{k->easing=k.easing;keyCurve=k.timingCurve?:AdvancedTimingCurve.easeInOut}
    }
    val currentTimeKey=if(playing)-1 else time
    LaunchedEffect(doc,state.activeSceneId,playing,currentTimeKey,onionEnabled,drag,replace){
        try{
            if(!playing){
                val draft=drag
                if(draft!=null)delay(80)
                if(draft==null||draft.delta==0){
                    preview=withContext(Dispatchers.Default){DrawingRaster.renderAdvancedAnimation(doc,state,scene.id,time,768,onionEnabled)};dragProblem=null
                }else{
                    val candidate=withContext(Dispatchers.Default){runCatching{draft.proposed(doc,replace)}}
                    val edit=candidate.getOrNull()
                    if(edit==null){dragProblem=candidate.exceptionOrNull()?.message?:"Occupied destination."}
                    else{dragProblem=null;preview=withContext(Dispatchers.Default){DrawingRaster.renderAdvancedAnimation(doc,edit.state,scene.id,draft.grabbed.timeMs+draft.delta,768,onionEnabled)}}
                }
            }else{
                val projection=withContext(Dispatchers.Default){AdvancedAnimationMedia.prepare(doc,state)}
                val start=SystemClock.elapsedRealtime();val initialTime=time
                while(isActive){
                    val frameTime=(initialTime+SystemClock.elapsedRealtime()-start).coerceAtMost(scene.durationMs.toLong()).toInt()
                    val actual=withContext(Dispatchers.Default){DrawingRaster.renderAdvancedAnimationPlan(projection.project(scene.id,frameTime),768)}
                    preview=actual;time=frameTime
                    if(frameTime>=scene.durationMs){playing=false;break}
                    delay((1000/state.fps).toLong().coerceAtLeast(1))
                }
            }
        }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){feedback=e.message?.take(150)?:"Could not render animation.";playing=false}
        catch(_:OutOfMemoryError){feedback="Not enough memory to preview this animation.";playing=false}
    }
    fun sendExport(uri:android.net.Uri?){
        val receipt=pendingFile?:return;pendingFile=null
        if(uri==null){receipt.file.delete();feedback="Export destination cancelled.";return}
        currentScope.launch{
            try{withContext(NonCancellable+Dispatchers.IO){
                require(receipt.file.canonicalPath.startsWith(context.cacheDir.canonicalPath+"/advanced-animation-exports/")&&receipt.file.isFile&&receipt.file.length()>0)
                val n=context.contentResolver.openOutputStream(uri,"w")?.use{out->receipt.file.inputStream().use{it.copyTo(out)}}?:error("Could not write selected destination.")
                require(n==receipt.file.length()){"Animation copy was incomplete."}}
                feedback="Exported ${receipt.frames} actual frames · ${receipt.width}×${receipt.height}. ${receipt.note}"}
            catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){feedback=e.message?.take(180)?:"Could not write animation."}
            finally{receipt.file.delete()}
        }
    }
    val gifPicker=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/gif"),::sendExport)
    val zipPicker=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/zip"),::sendExport)
    val mp4Picker=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("video/mp4"),::sendExport)
    val webmPicker=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("video/webm"),::sendExport)
    fun startExport(){
        if(exportBusy)return;playing=false
        if(exportFormat !in formats){feedback="The device has no compatible encoder for this exact format and dimensions. Choose an available format or size.";return}
        val snapshot=engine.document;val timeline=state
        exportBusy=true;exportProgress=0.0;feedback=null
        exportJob=currentScope.launch{
            val ext=when(exportFormat){"png-sequence"->"zip";else->exportFormat}
            val directory=File(context.cacheDir,"advanced-animation-exports").apply{mkdirs()}
            val file=File(directory,"animation-${UUID.randomUUID()}.$ext")
            try{
                val projection=withContext(Dispatchers.Default){AdvancedAnimationMedia.prepare(snapshot,timeline)}
                val receipt=AdvancedAnimationExportMedia.export(snapshot,timeline,exportFormat,exportSize.roundToInt(),file,
                    {_,_,id,t,maximum->DrawingRaster.renderAdvancedAnimationPlan(projection.project(id,t),maximum)},
                    progress={v->exportProgress=v.coerceIn(0.0,1.0)})
                require(receipt.file.isFile&&receipt.file.length()>0){"Encoder produced no actual file."};pendingFile=receipt;dialog=null
                val name="Grapsee-Animation.$ext"
                when(exportFormat){"gif"->gifPicker.launch(name);"png-sequence"->zipPicker.launch(name);"mp4"->mp4Picker.launch(name);"webm"->webmPicker.launch(name)}
            }catch(e:kotlinx.coroutines.CancellationException){file.delete();throw e}
            catch(e:Exception){file.delete();feedback=e.message?.take(190)?:"Animation export failed."}
            catch(_:OutOfMemoryError){file.delete();feedback="Not enough memory. Choose a smaller animation export size."}
            finally{exportBusy=false}
        }
    }
    fun effectiveRefs():Set<AdvancedTimelineKeyRef> = when{
        (chosenKeys.size>1||multi)&&chosenKeys.isNotEmpty()->chosenKeys
        selectedKey!=null && selectedTrack!=null->setOf(AdvancedTimelineKeyRef(selectedTrack.id,selectedKey.timeMs))
        else->chosenKeys
    }
    fun openTiming(initialId:String){
        playing=false
        val targets=effectiveRefs()
        val selectedFirst=scene.tracks.firstNotNullOfOrNull{t->t.keyframes.firstOrNull{k->AdvancedTimelineKeyRef(t.id,k.timeMs) in targets}}
        timingRequest=TimingCurveRequest(engine.document,state,scene.id,targets,initialId,selectedFirst?.timingCurve?:keyCurve)
        feedback=null;dialog="timing"
    }
    fun addKey(){val id=targetId?:run{feedback="Choose actual layer or object first.";return}
        val next=state.upsertingKeyframe(scene.id,id,targetKind,channel.id,time,value,easing,if(easing=="custom")keyCurve else null)
        if(saveState(next)){val t=next?.activeScene?.tracks?.find{it.targetId==id&&it.targetKind==targetKind&&it.channel==channel.id}
            if(t!=null)chosenKeys=setOf(AdvancedTimelineKeyRef(t.id,time))}}
    fun removeKey(){selectedTrack?.let{saveState(state.removingKeyframe(scene.id,it.id,time))}}
    fun jump(next:Boolean){val keys=selectedTrack?.keyframes.orEmpty();time=if(next)keys.firstOrNull{it.timeMs>time}?.timeMs?:scene.durationMs else keys.lastOrNull{it.timeMs<time}?.timeMs?:0}
    fun navigate(id:String){playing=false;when(id){"canvas"->onClose();"tools"->onPageChange(AdvancedDrawingPage.BrushLibrary)
        else->AdvancedDrawingPage.fromId(id)?.let(onPageChange)?:onPortraitTool(id)}}
    AdvancedStudioFrame("11.18  Animation & Timeline",AdvancedDrawingPage.Animation.id,dark,{playing=false;onClose()},modifier,modern=true,
        actions={p,m->
            AdvIcon(p,m,StudioGlyph.Undo,"Undo timeline edit","advanced-drawing-undo",{playing=false;engine.undo();onMutation()},enabled=engine.canUndo)
            AdvIcon(p,m,StudioGlyph.Redo,"Redo timeline edit","advanced-drawing-redo",{playing=false;engine.redo();onMutation()},enabled=engine.canRedo)
            AdvIcon(p,m,if(playing)StudioGlyph.Pause else StudioGlyph.Play,"Play or pause animation","advanced-animation-play-header",{if(!playing&&time>=scene.durationMs)time=0;playing=!playing},playing)
            AdvButton(p,m,"Export Animation","advanced-animation-export",{playing=false;dialog="export"},glyph=StudioGlyph.Export,chosen=true)
            AdvButton(p,m,"Save","advanced-drawing-save",{if(saveState(state.seeking(time)))onSave()},glyph=StudioGlyph.Check)
        }
    ){p,m->
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("tools","Pen",StudioGlyph.Ink),AdvTab("vector-paths","Path",StudioGlyph.Vector),
                AdvTab("shapes","Shape",StudioGlyph.Shapes),AdvTab("typography","Text",StudioGlyph.Text),AdvTab("layers","Layers",StudioGlyph.Layers),
                AdvTab("animation","Animation",StudioGlyph.Animation),AdvTab("materials","Assets",StudioGlyph.Layers),AdvTab("import-export","Export",StudioGlyph.Export)),
                "animation",{if(it=="animation")tab="animation"else navigate(it)},Modifier.weight(.055f),tag="advanced-animation-rail")
            Column(Modifier.weight(.195f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                Column(Modifier.weight(.44f).fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                    Row(verticalAlignment=Alignment.CenterVertically){AdvText("Scene Timeline",p,m,23,Modifier.weight(1f),strong=true,serif=false)
                        AdvIcon(p,m,StudioGlyph.Plus,"Add Scene","advanced-animation-add-scene",{sceneName="Scene ${state.scenes.size+1}";sceneDuration=5000.0;sceneFrame=doc.activeFrameId;dialog="scene"})}
                    LazyColumn(Modifier.weight(1f).fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                        items(state.scenes,key={it.id}){item->
                            Row(Modifier.fillMaxWidth().advPanel(p,m.radius,item.id==scene.id).padding(m.d(6,3f)).testTag("advanced-animation-scene-${item.id}").clickable{
                                playing=false;time=0;saveState(state.selectingScene(item.id))
                            },verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvancedArtworkThumb(p,m,doc,Modifier.width(m.d(75,44f)).height(m.d(46,30f)),"advanced-animation-scene-thumb-${item.id}",frameId=item.clips.first().frameId)
                                Column(Modifier.weight(1f)){AdvText(item.name,p,m,18,chosen=item.id==scene.id,maxLines=2,serif=false);AdvText(seconds(item.durationMs),p,m,15,muted=true,chosen=item.id==scene.id)}
                            }
                        }
                    }
                    AdvButton(p,m,"Add Scene","advanced-animation-scene-add",{sceneName="Scene ${state.scenes.size+1}";sceneDuration=5000.0;sceneFrame=doc.activeFrameId;dialog="scene"},Modifier.fillMaxWidth(),StudioGlyph.Plus,true)
                    AdvButton(p,m,"Scene properties","advanced-animation-scene-properties",{sceneName=scene.name;sceneDuration=scene.durationMs.toDouble();dialog="scene-edit"},Modifier.fillMaxWidth(),StudioGlyph.Sliders)
                }
                Column(Modifier.weight(.56f).fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvSectionTitle(p,m,"Layers (${scene.name})")
                    LazyColumn(Modifier.weight(1f).fillMaxWidth().testTag("advanced-animation-targets"),verticalArrangement=Arrangement.spacedBy(m.d(4,2f))){
                        items(currentFrame.layers.reversed(),key={it.id}){layer->
                            AdvButton(p,m,layer.name,"advanced-animation-layer-${layer.id}",{targetId=layer.id;targetKind="layer"},Modifier.fillMaxWidth(),StudioGlyph.Layers,
                                chosen=targetId==layer.id,compact=true)
                            layer.objects.filter{it.objectVisible!=false&&it.kind !in setOf("erase","blend")&&it.shape!="region-cut"}.forEachIndexed{index,obj->
                                AdvButton(p,m,obj.advancedAssetName?:if(obj.kind=="text")obj.text.take(32)else"${geometryLabel(obj.kind)} ${index+1}","advanced-animation-object-${obj.id}",
                                    {targetId=obj.id;targetKind="object"},Modifier.fillMaxWidth().padding(start=m.d(13,7f)),StudioGlyph.Select,chosen=targetId==obj.id,compact=true)
                            }
                        }
                    }
                    AdvButton(p,m,"Edit base artwork","advanced-animation-edit-artwork",{playing=false;suspendAnimationView(engine,currentFrame.id,onMutation,onClose)},Modifier.fillMaxWidth(),StudioGlyph.Edit)
                }
            }
            Column(Modifier.weight(.52f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                Column(Modifier.weight(.49f).fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                    Box(Modifier.weight(1f).fillMaxWidth().advPanel(p,m.d(12,6f)).testTag("advanced-animation-preview"),contentAlignment=Alignment.Center){
                        preview?.let{Image(it.asImageBitmap(),"Actual evaluated animation frame",Modifier.fillMaxSize(),contentScale=ContentScale.Fit)}
                            ?:AdvText("Rendering actual scene…",p,m,18,muted=true)
                    }
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvIcon(p,m,StudioGlyph.Back,"Beginning","advanced-animation-start",{playing=false;time=0},px=38)
                        AdvIcon(p,m,StudioGlyph.Up,"Previous frame","advanced-animation-prev-frame",{playing=false;time=(time-1000/state.fps).coerceAtLeast(0)},px=38)
                        AdvIcon(p,m,if(playing)StudioGlyph.Pause else StudioGlyph.Play,"Play animation","advanced-animation-play",{if(!playing&&time>=scene.durationMs)time=0;playing=!playing},playing)
                        AdvIcon(p,m,StudioGlyph.Down,"Next frame","advanced-animation-next-frame",{playing=false;time=(time+1000/state.fps).coerceAtMost(scene.durationMs)},px=38)
                        val d=drag
                        val positionLabel=if(d==null)"${timelineTime(time)} / ${timelineTime(scene.durationMs)}" else
                            dragProblem?:"${d.selection.size} keys → ${d.grabbed.timeMs+d.delta} ms"
                        AdvText(positionLabel,p,m,17,Modifier.weight(1f),serif=false,maxLines=2)
                        AdvButton(p,m,"${state.fps} FPS","advanced-animation-fps-menu",{dialog="fps"},glyph=StudioGlyph.Chevron,compact=true)
                    }
                }
                Column(Modifier.weight(.51f).fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvIcon(p,m,StudioGlyph.Edit,"Cut selected keys","advanced-animation-key-cut",{copyKeys(true)},enabled=chosenKeys.isNotEmpty(),px=36)
                        AdvIcon(p,m,StudioGlyph.Duplicate,"Copy selected keys","advanced-animation-key-copy",{copyKeys(false)},enabled=chosenKeys.isNotEmpty(),px=36)
                        AdvIcon(p,m,StudioGlyph.Plus,"Paste keys at playhead","advanced-animation-key-paste",{pasteKeys(false)},enabled=clipboard!=null,px=36)
                        AdvIcon(p,m,StudioGlyph.Trash,"Delete selected keys","advanced-animation-key-delete",{editKeys{AdvancedTimelineEditing.remove(state,scene.id,chosenKeys)}},enabled=chosenKeys.isNotEmpty(),px=36)
                        AdvButton(p,m,"Edit keys (${chosenKeys.size})","advanced-animation-key-edit",{playing=false;dialog="keys"},glyph=StudioGlyph.Sliders,compact=true)
                        AdvButton(p,m,"Add frame clip","advanced-animation-add-clip",{dialog="clip"},glyph=StudioGlyph.Plus,compact=true)
                        AdvButton(p,m,"Physics Motion","advanced-animation-physics",{playing=false;dialog="physics"},glyph=StudioGlyph.Transform,enabled=targetId!=null,compact=true)
                        AdvButton(p,m,"Motion Path","advanced-animation-motion",{dialog="motion"},glyph=StudioGlyph.Vector,enabled=targetId!=null,compact=true)
                    }
                    AdvSlider(p,m,"Playhead","advanced-animation-playhead",time.toDouble(),0.0..scene.durationMs.toDouble(),{playing=false;time=it.roundToInt()},format={timelineTime(it.roundToInt())})
                    Row(horizontalArrangement=Arrangement.spacedBy(m.d(4,2f))){
                        scene.clips.forEach{clip->AdvButton(p,m,"${doc.frames.find{it.id==clip.frameId}?.name.orEmpty()} · ${seconds(clip.durationMs)}","advanced-animation-clip-${clip.startMs}",
                            {playing=false;time=clip.startMs},Modifier.weight(clip.durationMs.toFloat().coerceAtLeast(1f)),compact=true)}
                    }
                    LazyColumn(Modifier.weight(1f).fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                        if(scene.tracks.isEmpty())item{AdvText("Select an actual layer or object and add a keyframe.",p,m,17,muted=true,maxLines=3)}
                        items(scene.tracks,key={it.id}){track->
                            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvButton(p,m,geometryLabel(track.channel),"advanced-animation-track-${track.id}",{targetId=track.targetId;targetKind=track.targetKind;channelId=track.channel},
                                    Modifier.weight(.33f),StudioGlyph.Vector,chosen=selectedTrack?.id==track.id,compact=true)
                                AnimationTrackLane(p,m,track,scene.durationMs,time,selectedTrack?.id==track.id,chosenKeys,drag,
                                    {ref,at->tapLane(track,ref,at)},{key->beginDrag(track,key)},
                                    {dx->drag?.let{d->val delta=timelineLaneDelta(d.grabbed.timeMs,dx,state.fps,snap);if(delta!=d.delta)drag=d.copy(delta=delta)}},
                                    ::finishDrag,Modifier.weight(.67f).height(m.d(38,26f)))
                            }
                        }
                        items(scene.motionPaths,key={it.id}){path->AdvButton(p,m,"Motion path · ${seconds(path.startMs)}–${seconds(path.endMs)}","advanced-animation-motion-${path.id}",
                            {targetId=path.targetId;targetKind=path.targetKind;dialog="motion"},Modifier.fillMaxWidth(),StudioGlyph.Vector)}
                    }
                }
            }
            AdvPane(p,m,Modifier.weight(.23f),tag="advanced-animation-inspector"){
                AdvTabs(p,m,listOf(AdvTab("animation","Animation"),AdvTab("properties","Properties"),AdvTab("effects","Effects")),tab,"advanced-animation-tab",{tab=it},Modifier.fillMaxWidth())
                if(tab=="animation"){
                    AdvSectionTitle(p,m,"Onion Skin")
                    AdvToggle(p,m,"Onion Skin","advanced-animation-onion",onionEnabled){enabled->
                        if(enabled)saveState(state.settingOnion(restoreOnionPrevious,restoreOnionNext,state.onionOpacity))
                        else{restoreOnionPrevious=state.onionPrevious;restoreOnionNext=state.onionNext;saveState(state.settingOnion(0,0,state.onionOpacity))}
                    }
                    AdvSlider(p,m,"Previous Frames","advanced-animation-onion-prev",state.onionPrevious.toDouble(),0.0..8.0,
                        {saveState(state.settingOnion(it.roundToInt(),state.onionNext,state.onionOpacity))},format={it.roundToInt().toString()})
                    AdvSlider(p,m,"Next Frames","advanced-animation-onion-next",state.onionNext.toDouble(),0.0..8.0,
                        {saveState(state.settingOnion(state.onionPrevious,it.roundToInt(),state.onionOpacity))},format={it.roundToInt().toString()})
                    if(LocalGrapseePaper.current||state.onionPreviousOpacity!=null||state.onionNextOpacity!=null){
                        AdvSlider(p,m,"Previous opacity","advanced-animation-onion-opacity",state.onionPreviousOpacity?:state.onionOpacity,0.0..1.0,
                            {saveState(state.settingOnionOpacities(it,state.onionNextOpacity))})
                        AdvSlider(p,m,"Next opacity","advanced-animation-next-onion-opacity",state.onionNextOpacity?:state.onionOpacity,0.0..1.0,
                            {saveState(state.settingOnionOpacities(state.onionPreviousOpacity,it))})
                    }else AdvSlider(p,m,"Opacity","advanced-animation-onion-opacity",state.onionOpacity,0.0..1.0,{saveState(state.settingOnion(state.onionPrevious,state.onionNext,it))})
                    AdvSectionTitle(p,m,"Keyframe")
                    Row(horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                        AdvIcon(p,m,StudioGlyph.Plus,"Add or update keyframe","advanced-animation-key-add",::addKey,enabled=targetId!=null)
                        AdvIcon(p,m,StudioGlyph.Up,"Previous keyframe","advanced-animation-key-prev",{jump(false)},enabled=selectedTrack!=null)
                        AdvIcon(p,m,StudioGlyph.Down,"Next keyframe","advanced-animation-key-next",{jump(true)},enabled=selectedTrack!=null)
                        AdvIcon(p,m,StudioGlyph.Trash,"Remove keyframe","advanced-animation-key-remove",::removeKey,enabled=selectedKey!=null)
                    }
                    AdvSectionTitle(p,m,"Easing / Interpolation")
                    AnimationEasingCurve(p,m,easing,Modifier.fillMaxWidth().height(m.d(61,36f)).testTag("advanced-animation-edit-timing")
                        .semantics{stateDescription=if(easing=="custom")"Custom: "+curveDescription(keyCurve) else geometryLabel(easing)}
                        .clickable(onClickLabel="Edit timing curve"){openTiming(easing)},keyCurve)
                    AdvTabs(p,m,AdvancedAnimationEasing.editableIds.map{AdvTab(it,geometryLabel(it))},easing,"advanced-animation-easing",{id->
                        if(id=="custom"||effectiveRefs().isNotEmpty())openTiming(id)
                        else{easing=id;keyCurve=AdvancedTimingCurve.easeInOut}
                    },Modifier.fillMaxWidth(),scrollable=true)
                }
                if(tab!="effects"){
                    AdvSectionTitle(p,m,"Transform (Selected)")
                    AdvTabs(p,m,AdvancedAnimationChannel.entries.map{AdvTab(it.id,geometryLabel(it.id))},channel.id,"advanced-animation-channel",{channelId=it},
                        Modifier.fillMaxWidth(),scrollable=true)
                    AdvSlider(p,m,geometryLabel(channel.id),"advanced-animation-key-value",value.coerceIn(channel.minimum,channel.maximum),channel.minimum..channel.maximum,{value=it},
                        format={v->if(channel.id=="rotation")"%.1f°".format(java.util.Locale.ROOT,v)else "%.3f".format(java.util.Locale.ROOT,v)})
                    AdvButton(p,m,if(selectedKey!=null)"Update Keyframe"else"Add Keyframe","advanced-animation-key-apply",::addKey,Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=targetId!=null)
                    AdvText("Translation values are relative to the actual canvas. Scale and opacity are multiplicative.",p,m,15,muted=true,maxLines=4)
                }else AdvButton(p,m,"Edit actual visual effects","advanced-animation-effects",{navigate("effects")},Modifier.fillMaxWidth(),StudioGlyph.Effects)
                feedback?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
            }
        }
        dialog?.let{id->AdvDialog(p,m,when(id){"scene"->"Add Scene";"scene-edit"->"Scene Properties";"keys"->"Edit keyframes";"fps"->"Frame rate";"clip"->"Add frame clip";"motion"->"Motion Path";"timing"->"Timing curve";"physics"->"Physics motion";else->"Export Animation"},
            "advanced-animation-dialog-$id",{if(!exportBusy)dialog=null}){
            when(id){
                "timing"->{
                    val request=timingRequest
                    if(request==null){AdvText("The previous curve draft was not applied. Close and reopen the curve editor.",p,m,17,maxLines=3)}
                    else{
                        var choice by remember(request){mutableStateOf(request.initialId)}
                        var candidate by remember(request){mutableStateOf(request.initialCurve)}
                        var reason by remember(request){mutableStateOf<String?>(null)}
                        val sample=remember(request){request.segment()}
                        AdvText(if(request.selection.isEmpty())"For the next keyframe. No existing key will be changed."
                            else "Edit the outgoing timing of ${request.selection.size} selected keyframe(s).",p,m,17,strong=true,maxLines=3)
                        AdvTabs(p,m,AdvancedAnimationEasing.editableIds.map{AdvTab(it,geometryLabel(it))},choice,"advanced-timing-mode",{next->
                            choice=next;if(next!="custom")candidate=AdvancedTimingCurve.easeInOut
                        },Modifier.fillMaxWidth(),scrollable=true)
                        if(choice=="custom")AdvancedTimingCurveEditor(p,m,"advanced-timing",candidate,{candidate=it}){fraction->
                            sample?.let{(t,i)->
                                val left=t.keyframes[i];val right=t.keyframes[i+1]
                                val actual=left.value+(right.value-left.value)*(candidate.value(fraction)?:fraction)
                                geometryLabel(t.channel)+" "+("%.3f".format(java.util.Locale.ROOT,actual))
                            }
                        }else AnimationEasingCurve(p,m,choice,Modifier.fillMaxWidth().height(m.d(140,65f)))
                        if(request.selection.isNotEmpty()&&sample==null)AdvText("These are the last keys on their tracks. The timing will affect a later key when you add one.",p,m,15,muted=true,maxLines=4)
                        reason?.let{AdvText(it,p,m,16,maxLines=3)}
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            AdvButton(p,m,"Cancel","advanced-timing-cancel",{dialog=null},Modifier.weight(1f))
                            AdvButton(p,m,if(request.selection.isEmpty())"Use for next key"else "Apply timing","advanced-timing-apply",{
                                try{
                                    val custom=if(choice=="custom")candidate else null
                                    val edit=request.edit(engine.document,choice,custom)
                                    if(edit==null||edit.state==state||commitTimeline(edit)){
                                        easing=choice;keyCurve=custom?:AdvancedTimingCurve.easeInOut;dialog=null
                                    }else reason=feedback?:"Could not apply timing."
                                }catch(e:IllegalArgumentException){reason=e.message}
                            },Modifier.weight(1f),StudioGlyph.Check,true)
                        }
                    }
                }
                "keys"->{
                    TimelineEditControls(p,m,state,scene,selectedTrack,chosenKeys,time,multi,{multi=it},snap,{snap=it},replace,{replace=it},
                        {chosenKeys=it;feedback=null},{reason->feedback=reason},::editKeys,
                        clipboard!=null&&targetId!=null&&clipboard!!.entries.map{it.targetId to it.targetKind}.distinct().size==1,{pasteKeys(true)},{key->selectedTrack?.let{tapLane(it,key,key.timeMs)}})
                    feedback?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
                }
                "scene","scene-edit"->{
                    AdvField(p,m,sceneName,{sceneName=it.takeCompleteGraphemes(80)},"advanced-animation-scene-name",Modifier.fillMaxWidth(),"Scene name")
                    AdvNumber(p,m,sceneDuration,40.0..120000.0,"Duration ms","advanced-animation-scene-duration",{sceneDuration=it},Modifier.fillMaxWidth(),
                        formatter={"${it.roundToInt()} ms"})
                    if(id=="scene")doc.frames.forEach{frame->AdvButton(p,m,frame.name,"advanced-animation-scene-frame-${frame.id}",{sceneFrame=frame.id},Modifier.fillMaxWidth(),StudioGlyph.Animation,chosen=sceneFrame==frame.id)}
                    AdvButton(p,m,"Apply","advanced-animation-scene-apply",{
                        val next=if(id=="scene")state.addingScene(sceneFrame,sceneName,sceneDuration.roundToInt())else{
                            val duration=sceneDuration.roundToInt();val last=scene.clips.last()
                            val edited=scene.copy(name=sceneName.trim(),durationMs=duration,clips=scene.clips.dropLast(1)+last.copy(durationMs=duration-last.startMs))
                            state.copy(scenes=state.scenes.map{if(it.id==scene.id)edited else it},playheadMs=time.coerceAtMost(duration)).takeIf{it.isValid()}
                        }
                        if(id=="scene")time=0
                        if(saveState(next))dialog=null
                    },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=sceneName.isNotBlank())
                    if(id=="scene-edit"){
                        val index=state.scenes.indexOf(scene)
                        AdvButton(p,m,"Move Scene Up","advanced-animation-scene-up",{if(saveState(state.reorderingScene(scene.id,index-1)))dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Up,enabled=index>0)
                        AdvButton(p,m,"Move Scene Down","advanced-animation-scene-down",{if(saveState(state.reorderingScene(scene.id,index+1)))dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Down,enabled=index<state.scenes.lastIndex)
                        AdvButton(p,m,"Remove Scene","advanced-animation-scene-remove",{if(saveState(state.removingScene(scene.id)))dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Trash,enabled=state.scenes.size>1,danger=true)
                    }
                }
                "fps"->AdvancedAnimationState.allowedFps.forEach{fps->AdvButton(p,m,"$fps FPS","advanced-animation-fps-$fps",{if(saveState(state.settingFps(fps)))dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Animation,chosen=state.fps==fps)}
                "clip"->{
                    AdvText("Insert an actual drawing frame at the playhead. Existing earlier timing is preserved.",p,m,17,muted=true,maxLines=3)
                    doc.frames.forEach{frame->AdvButton(p,m,frame.name,"advanced-animation-clip-frame-${frame.id}",{
                        val at=time.coerceAtMost(scene.durationMs-1)
                        val after=scene.clips.firstOrNull{it.startMs>at}?.startMs?:scene.durationMs
                        val before=scene.clips.filter{it.startMs<at}.map{if(it.startMs+it.durationMs>at)it.copy(durationMs=at-it.startMs)else it}
                        val updated=before+AdvancedFrameClip(frame.id,at,after-at)+scene.clips.filter{it.startMs>at}
                        if(saveState(state.clips(scene.id,updated)))dialog=null
                    },Modifier.fillMaxWidth(),StudioGlyph.Animation)}
                }
                "physics"->AdvancedPhysicsMotionDialog(p,m,state,scene,targetId,targetKind,time){next->if(saveState(next))dialog=null}
                "motion"->AdvancedMotionPathEditor(p,m,doc,{engine.document},scene,targetId,targetKind,easing,keyCurve,{path->if(saveState(state.settingMotionPath(scene.id,path)))dialog=null},{
                    id0->if(saveState(state.removingMotionPath(scene.id,id0)))dialog=null
                })
                "export"->{
                    AdvText("Actual timeline export · formats are determined by on-device encoders.",p,m,17,maxLines=3)
                    AdvTabs(p,m,listOf("gif","png-sequence","mp4","webm").map{AdvTab(it,if(it in formats)it.uppercase() else "${it.uppercase()} · unavailable")},exportFormat,"advanced-animation-export-format",{exportFormat=it},Modifier.fillMaxWidth(),scrollable=true)
                    AdvSlider(p,m,"Maximum side","advanced-animation-export-size",exportSize,64.0..2048.0,{exportSize=it},format={"${it.roundToInt()} px"})
                    AdvText("Actual output: ${if(exportFormat in setOf("mp4","webm"))videoWidth else exportWidth} × ${if(exportFormat in setOf("mp4","webm"))videoHeight else exportHeight} pixels",p,m,17,strong=true,maxLines=2)
                    AdvText(if(exportFormat=="gif")"GIF supports at most120 rendered samples. Choose a shorter animation or lower FPS."else if(exportFormat in setOf("mp4","webm"))
                        "Fixed-rate video timing is accurately quantized to the selected FPS. Actual codec availability is checked during export."else"PNG sequence ZIP contains actual frame images and timing manifest.",p,m,15,muted=true,maxLines=4)
                    if(exportBusy){AdvText("${(exportProgress*100).roundToInt()}% rendered",p,m,17);AdvButton(p,m,"Cancel export","advanced-animation-export-cancel",{exportJob?.cancel()},Modifier.fillMaxWidth(),StudioGlyph.Close)}
                    else AdvButton(p,m,"Export actual animation","advanced-animation-export-start",::startExport,Modifier.fillMaxWidth(),StudioGlyph.Export,true,enabled=exportFormat in formats)
                    feedback?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
                }
            }
        }}
    }
}
private fun suspendAnimationView(engine:DrawingEngine,frameId:String,onMutation:()->Unit,onClose:()->Unit){
    if(engine.selectFrame(frameId)){onMutation();onClose()}
}
@Composable private fun AdvancedMotionPathEditor(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,document:DrawingDocument,currentDocument:()->DrawingDocument,scene:AdvancedAnimationScene,
    targetId:String?,targetKind:String,easing:String,fromKey:AdvancedTimingCurve,save:(AdvancedMotionPath)->Unit,remove:(String)->Unit){
    if(targetId==null){AdvText("Choose an actual layer or object first.",p,m,18,muted=true);return}
    val existing=scene.motionPaths.find{it.targetId==targetId&&it.targetKind==targetKind}
    var start by remember{mutableDoubleStateOf(existing?.startMs?.toDouble()?:0.0)}
    var end by remember{mutableDoubleStateOf(existing?.endMs?.toDouble()?:scene.durationMs.toDouble())}
    val source=remember(scene.id,targetId,targetKind){document}
    var error by remember{mutableStateOf<String?>(null)}
    var motionEasing by remember{mutableStateOf(existing?.easing?:easing)}
    var motionCurve by remember{mutableStateOf(existing?.timingCurve?:if(existing==null&&easing=="custom")fromKey else AdvancedTimingCurve.easeInOut)}
    val segments=remember(existing){mutableStateListOf<AdvancedMotionSegment>().apply{addAll(existing?.segments?:listOf(
        AdvancedMotionSegment(AdvancedMotionPoint(0.0,0.0),AdvancedMotionPoint(.1,0.0),AdvancedMotionPoint(.2,.1),AdvancedMotionPoint(.3,.15))))}}
    var index by remember{mutableIntStateOf(0)}
    AdvText("Cubic motion coordinates are relative to actual document width/height. Each segment joins the previous endpoint.",p,m,17,maxLines=4,muted=true)
    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvNumber(p,m,start,0.0..(scene.durationMs-1).toDouble(),"Start ms","advanced-animation-motion-start",{start=it},Modifier.weight(1f))
        AdvNumber(p,m,end,1.0..scene.durationMs.toDouble(),"End ms","advanced-animation-motion-end",{end=it},Modifier.weight(1f))
    }
    AdvTabs(p,m,AdvancedAnimationEasing.editableIds.map{AdvTab(it,geometryLabel(it))},motionEasing,"advanced-animation-motion-easing",{mode->
        motionEasing=mode;if(mode!="custom")motionCurve=AdvancedTimingCurve.easeInOut
    },Modifier.fillMaxWidth(),scrollable=true)
    val motionId=remember(existing?.id){existing?.id?:UUID.randomUUID().toString()}
    fun path()=AdvancedMotionPath(motionId,targetId,targetKind,start.roundToInt(),end.roundToInt(),motionEasing,segments.toList(),if(motionEasing=="custom")motionCurve else null)
    if(motionEasing=="custom")AdvancedTimingCurveEditor(p,m,"advanced-motion-timing",motionCurve,{motionCurve=it}){fraction->
        val proposed=path()
        if(!proposed.isValid(scene.durationMs))null else{
            val at=proposed.startMs+(fraction*(proposed.endMs-proposed.startMs)).roundToInt()
            val position=proposed.pointAt(at);"Path (%.3f, %.3f)".format(java.util.Locale.ROOT,position.x,position.y)
        }
    }
    val segment=segments[index.coerceIn(segments.indices)]
    listOf(segment.start,segment.control1,segment.control2,segment.end).forEachIndexed{i,point->
        AdvLabelRow(p,m,listOf("Start","Control 1","Control 2","End")[i]){
            fun set(next:AdvancedMotionPoint){
                val selected=segments[index];segments[index]=when(i){0->selected.copy(start=next);1->selected.copy(control1=next);2->selected.copy(control2=next);else->selected.copy(end=next)}
                if(i==0&&index>0)segments[index-1]=segments[index-1].copy(end=next)
                if(i==3&&index<segments.lastIndex)segments[index+1]=segments[index+1].copy(start=next)
            }
            AdvNumber(p,m,point.x,-3.0..3.0,"X","advanced-animation-motion-point-$i-x",{set(point.copy(x=it))},Modifier.weight(1f),formatter={"%.3f".format(java.util.Locale.ROOT,it)})
            AdvNumber(p,m,point.y,-3.0..3.0,"Y","advanced-animation-motion-point-$i-y",{set(point.copy(y=it))},Modifier.weight(1f),formatter={"%.3f".format(java.util.Locale.ROOT,it)})
        }
    }
    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvButton(p,m,"Prev","advanced-animation-motion-prev",{index=(index-1).coerceAtLeast(0)},Modifier.weight(1f),enabled=index>0,compact=true)
        AdvButton(p,m,"Next","advanced-animation-motion-next",{index=(index+1).coerceAtMost(segments.lastIndex)},Modifier.weight(1f),enabled=index<segments.lastIndex,compact=true)
        AdvButton(p,m,"Add segment","advanced-animation-motion-add-segment",{
            val end0=segments.last().end;segments.add(AdvancedMotionSegment(end0,end0,AdvancedMotionPoint((end0.x+.05).coerceAtMost(3.0),end0.y),AdvancedMotionPoint((end0.x+.1).coerceAtMost(3.0),(end0.y+.1).coerceAtMost(3.0))))
            index=segments.lastIndex
        },Modifier.weight(1f),enabled=segments.size<32,compact=true)
    }
    AdvButton(p,m,"Apply Motion Path","advanced-animation-motion-apply",{
        if(currentDocument()!==source)error="Artwork changed. Reopen the path; nothing was applied."
        else{val candidate=path();if(candidate.isValid(scene.durationMs))save(candidate)else error="Choose a valid path and timing."}
    },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=start<end)
    error?.let{AdvText(it,p,m,16,maxLines=3)}
    if(existing!=null)AdvButton(p,m,"Remove Motion Path","advanced-animation-motion-remove",{
        if(currentDocument()===source)remove(existing.id)else error="Artwork changed. Reopen the path."
    },Modifier.fillMaxWidth(),StudioGlyph.Trash)
}


/** Real bounded deterministic physics samples converted to editable
 * translation keyframes. Preview and commit use the same actual candidate;
 * the active drawing is changed by one model transaction only on Apply. */
@Composable private fun AdvancedPhysicsMotionDialog(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,state:AdvancedAnimationState,
    scene:AdvancedAnimationScene,targetId:String?,targetKind:String,time:Int,commit:(AdvancedAnimationState)->Unit){
    var kind by rememberSaveable{mutableStateOf("gravity-bounce")}
    var axis by rememberSaveable{mutableStateOf("translation-y")}
    var start by rememberSaveable(scene.id){mutableIntStateOf(minOf(time,(scene.durationMs-250).coerceAtLeast(0)))}
    var end by rememberSaveable(scene.id){mutableIntStateOf(minOf(scene.durationMs,minOf(time,(scene.durationMs-250).coerceAtLeast(0))+2000))}
    var startValue by rememberSaveable{mutableDoubleStateOf(0.0)}
    var destination by rememberSaveable{mutableDoubleStateOf(.6)}
    var velocity by rememberSaveable{mutableDoubleStateOf(0.0)}
    var gravity by rememberSaveable{mutableDoubleStateOf(.8)}
    var restitution by rememberSaveable{mutableDoubleStateOf(.65)}
    var frequency by rememberSaveable{mutableDoubleStateOf(1.5)}
    var damping by rememberSaveable{mutableDoubleStateOf(.28)}
    var sampleHz by rememberSaveable{mutableIntStateOf(30)}
    var replace by rememberSaveable{mutableStateOf(false)}
    var feedback by remember{mutableStateOf<String?>(null)}
    val settings=AdvancedPhysicsMotionSettings(kind,startValue,destination,velocity,gravity,restitution,frequency,damping,sampleHz)
    var candidate by remember(state,targetId,targetKind,axis,start,end,settings,replace){mutableStateOf<AdvancedAnimationState?>(null)}
    AdvText("Generate actual editable motion keyframes from gravity/bounce or a damped spring, on the selected real layer or object.",p,m,18,muted=true,maxLines=5)
    AdvText("X/Y positions are fractions of canvas width/height. Velocity is per second; gravity per second². Positive vertical is down. Spring frequency is Hz and damping is a ratio. Results are editable linear keyframes, not a rigid-body simulation.",p,m,16,muted=true,maxLines=7)
    AdvTabs(p,m,listOf(AdvTab("gravity-bounce","Gravity & bounce"),AdvTab("damped-spring","Damped spring")),kind,"advanced-animation-physics-kind",{kind=it},Modifier.fillMaxWidth())
    AdvTabs(p,m,listOf(AdvTab("translation-x","Horizontal X"),AdvTab("translation-y","Vertical Y")),axis,"advanced-animation-physics-axis",{axis=it},Modifier.fillMaxWidth())
    AdvNumber(p,m,start.toDouble(),0.0..scene.durationMs.toDouble(),"Start ms","advanced-animation-physics-start",{start=it.toInt()})
    AdvNumber(p,m,end.toDouble(),0.0..scene.durationMs.toDouble(),"End ms","advanced-animation-physics-end",{end=it.toInt()})
    AdvNumber(p,m,startValue,-3.0..3.0,"Start position","advanced-animation-physics-value",{startValue=it},formatter={"%.3f".format(java.util.Locale.ROOT,it)})
    AdvNumber(p,m,destination,-3.0..3.0,if(kind=="gravity-bounce")"Floor position"else"Spring equilibrium","advanced-animation-physics-destination",{destination=it},formatter={"%.3f".format(java.util.Locale.ROOT,it)})
    AdvNumber(p,m,velocity,-6.0..6.0,"Initial velocity / s","advanced-animation-physics-velocity",{velocity=it},formatter={"%.3f".format(java.util.Locale.ROOT,it)})
    if(kind=="gravity-bounce"){
        AdvSlider(p,m,"Gravity / s²","advanced-animation-physics-gravity",gravity,.01..20.0,{gravity=it},format={"%.2f".format(java.util.Locale.ROOT,it)})
        AdvSlider(p,m,"Bounce restitution","advanced-animation-physics-restitution",restitution,0.0..0.95,{restitution=it})
    }else{
        AdvSlider(p,m,"Frequency Hz","advanced-animation-physics-frequency",frequency,.1..6.0,{frequency=it},format={"%.2f Hz".format(java.util.Locale.ROOT,it)})
        AdvSlider(p,m,"Damping ratio","advanced-animation-physics-damping",damping,0.0..3.0,{damping=it},format={"%.2f".format(java.util.Locale.ROOT,it)})
    }
    AdvTabs(p,m,AdvancedAnimationState.allowedFps.map{AdvTab(it.toString(),"${it} Hz")},sampleHz.toString(),"advanced-animation-physics-rate",{sampleHz=it.toInt()},Modifier.fillMaxWidth(),scrollable=true)
    AdvToggle(p,m,"Replace existing keys only inside this interval","advanced-animation-physics-replace",replace){replace=it}
    AdvButton(p,m,"Preview generated motion","advanced-animation-physics-preview",{
        try{require(targetId!=null){"Choose an actual layer or object first."}
            candidate=AdvancedPhysicsMotion.bake(state,scene.id,targetId,targetKind,axis,start,end,settings,replace);feedback=null
        }catch(e:IllegalArgumentException){feedback=e.message?: "Physics settings are invalid.";candidate=null}
    },Modifier.fillMaxWidth(),StudioGlyph.Play,chosen=true,enabled=targetId!=null&&end>start)
    candidate?.let{actual->
        val keys=actual.scenes.find{it.id==scene.id}?.tracks?.find{it.targetId==targetId&&it.targetKind==targetKind&&it.channel==axis}?.keyframes.orEmpty().filter{it.timeMs in start..end}
        AdvText("${keys.size} actual editable keyframes",p,m,18,strong=true)
        Canvas(Modifier.fillMaxWidth().height(m.d(160,90f)).advPanel(p,m.radius).padding(m.gap).testTag("advanced-animation-physics-curve")){
            if(keys.size<2)return@Canvas
            val lo=keys.minOf{it.value};val hi=keys.maxOf{it.value};val span=(hi-lo).coerceAtLeast(.001)
            val path=Path()
            keys.forEachIndexed{i,k->val x=(k.timeMs-start).toFloat()/(end-start).coerceAtLeast(1)*size.width;val y=(1-(k.value-lo)/span).toFloat()*size.height
                if(i==0)path.moveTo(x,y)else path.lineTo(x,y)}
            drawPath(path,p.olive,style=Stroke(2.dp.toPx()))
        }
        AdvButton(p,m,"Apply editable physics keys","advanced-animation-physics-apply",{commit(actual)},Modifier.fillMaxWidth(),StudioGlyph.Check,chosen=true)
    }
    feedback?.let{AdvText(it,p,m,16,muted=true,maxLines=5)}
}
