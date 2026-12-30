package com.grapsee.notes

import android.graphics.Bitmap
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

private data class PaperBrushSet(val id:String,val title:String,val icon:String)
private val paperBrushSets=listOf(PaperBrushSet("favourites","Favourites","Star"),
    PaperBrushSet("inking","Inking","PenLine"),PaperBrushSet("pencils","Pencils","Pencil"),
    PaperBrushSet("watercolour","Watercolour","Droplets"),PaperBrushSet("markers","Markers","Highlighter"),
    PaperBrushSet("textures","Textures","Blend"))
// These independently rendered native samples share two bounded worker lanes.
@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
private val paperBrushPreviewWorker=Dispatchers.Default.limitedParallelism(2)
private class PaperBrushPreviewSession {
    var attempt by mutableIntStateOf(0)
        private set
    val failures=mutableStateMapOf<String,PaperBrushSampleRequest>()
    fun retry(){failures.clear();attempt++}
}

private val paperInkingOrder=listOf("advanced.paper-studio-pen","advanced.paper-fine-liner","advanced.paper-sumi-ink",
    "advanced.broad-nib","advanced.paper-dry-ink","advanced.paper-felt-pen")
private fun paperBrushGroup(profile:AdvancedBrushProfile)=when(profile.category){
    "Pens & Ink","Calligraphy"->"inking"
    "Pencils & Graphite","Charcoal & Chalk","Pastel"->"pencils"
    "Watercolour"->"watercolour"
    "Textured"->"textures"
    else->if(profile.name.contains("marker",true))"markers"else"all"
}
private fun paperBrushInitialGroup(state:AdvancedBrushState,brush:DrawingBrushPreset):String=
    if(brush.advancedBrush==null&&brush.toolId.startsWith("ink."))"inking"else paperBrushGroup(state.selectedProfile)

@Composable internal fun PaperAdvancedWorkspaceMenu(p:GrapseePaperPalette,page:AdvancedDrawingPage,onClose:()->Unit,
    onFullControls:()->Unit,onPage:(AdvancedDrawingPage)->Unit,extra:(@Composable ColumnScope.()->Unit)?=null){
    AlertDialog(onDismissRequest=onClose,containerColor=p.surface,title={PaperText("Drawing workspaces",p,18f,true)},
        text={Column(Modifier.fillMaxWidth().heightIn(max=420.dp).verticalScroll(rememberScrollState())){
            PaperAdvancedPrimary(p,"All advanced controls","paper-advanced-full-controls"){onClose();onFullControls()}
            extra?.invoke(this)
            paperDrawingWorkspaces.forEach{spec->
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("advanced-drawing-open-${spec.page.id}")
                    .clickable(role=Role.Button){onClose();onPage(spec.page)},verticalAlignment=Alignment.CenterVertically){
                    GrapseePaperIcon(spec.icon,null,Modifier.size(19.dp),tint=if(spec.page==page)p.action else p.secondary)
                    Spacer(Modifier.width(10.dp))
                    PaperText(spec.title,p,14f,spec.page==page,Modifier.weight(1f),color=if(spec.page==page)p.action else p.text,maxLines=2)
                }
            }
        }},confirmButton={TextButton(onClick=onClose){PaperText("Close",p,14f,true,color=p.action)}})
}

@Composable internal fun PaperAdvancedBrushWorkspace(engine:DrawingEngine,dark:Boolean,page:AdvancedDrawingPage,revision:Int,
    onMutation:()->Unit,onPage:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onSave:()->Unit,onPortraitTool:(String)->Unit,
    onFullControls:()->Unit,modifier:Modifier=Modifier){
    // The renderer uses the active document's genuine profiles/settings. A
    // separate brush test pad never inserts its demonstration marks into it.
    val state=remember(engine,revision){engine.advancedBrushState}
    val editor=page==AdvancedDrawingPage.BrushEditor
    val selected=state.selectedProfile
    val previews=remember(engine,page){PaperBrushPreviewSession()}
    val context=LocalContext.current
    remember(context.applicationContext){DrawingRaster.initialize(context.applicationContext);true}
    var set by rememberSaveable(engine.document.id){mutableStateOf(paperBrushInitialGroup(state,engine.brush))}
    var tab by rememberSaveable{mutableStateOf("stroke")}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var zoom by rememberSaveable{mutableFloatStateOf(1f)}
    var focus by rememberSaveable{mutableStateOf(false)}
    var message by remember{mutableStateOf<String?>(null)}
    var name by rememberSaveable{mutableStateOf("")}
    var saveColour by rememberSaveable{mutableStateOf(true)}
    fun operation(block:()->Boolean):Boolean=try{
        engine.clearReportedError()
        val result=block();onMutation()
        if(!result)message=engine.lastError?:"This brush change is not available."
        result
    }catch(e:Exception){message=e.message?.take(160)?:"Brush operation failed.";false}
    fun change(f:(AdvancedBrushSettings)->AdvancedBrushSettings)=operation{engine.updateAdvancedBrushSettings(f(engine.advancedBrushState.selectedProfile.settings))}
    val p=GrapseePaperPalette(dark)
    val railAction:(String)->Unit={id->when(id){
        "pan"->{focus=!focus;zoom=1f}
        "brush"->onPage(AdvancedDrawingPage.BrushLibrary)
        "eraser"->onPortraitTool("erase.hard")
        "workspaces"->{dialog="pages"}
        else->AdvancedDrawingPage.fromId(id)?.let(onPage)
    }}
    PaperAdvancedChrome(if(editor)"Brush editor"else"Brush & pencil library",page,dark,
        PaperAdvancedActions(onClose,
            {operation{if(engine.canUndoAdvancedBrushEdit)engine.undoAdvancedBrushEdit()else engine.undo()}},
            {operation{if(engine.canRedoAdvancedBrushEdit)engine.redoAdvancedBrushEdit()else engine.redo()}},
            engine.canUndoAdvancedBrushEdit||engine.canUndo,
            engine.canRedoAdvancedBrushEdit||engine.canRedo,zoom,{dialog="zoom"},
            {focus=!focus;zoom=1f},{onPage(AdvancedDrawingPage.Layers)},{onPage(AdvancedDrawingPage.ImportExport)},
            {dialog="pages"},onSave),modifier){palette,regular->
        PaperAdvancedSplit(palette,regular,"brush",railAction,focused=focus,main={
            if(editor)PaperBrushTestPad(palette,engine,selected,zoom,revision,previews)
            else PaperBrushLibraryPanel(palette,regular,set,{set=it},state,selected,zoom,previews,
                choose={id->operation{engine.selectAdvancedBrush(id)}},favorite={id->operation{engine.toggleAdvancedBrushFavorite(id)}})
        },inspector={
            if(editor){
                PaperAdvancedSegment(palette,listOf("stroke" to "Stroke","dynamics" to "Dynamics"),tab,"paper-brush-editor-tab"){tab=it}
                if(tab=="stroke"){
                    Spacer(Modifier.height(if(regular)4.dp else 9.dp))
                    PaperAdvancedChoice(palette,"Tip shape",selected.settings.shape,AdvancedBrushCatalog.shapes.map{shape->
                        shape to when(shape){"round-soft"->"Soft round";"round-hard"->"Round";else->shape.replaceFirstChar(Char::uppercase)}
                    },"advanced-brush-shape"){shape->change{it.copy(shape=shape,tipSource=null)}}
                    PaperAdvancedRange(palette,"Spacing",selected.settings.spacing,.04..1.0,"advanced-brush-spacing"){v->change{it.copy(spacing=v)}}
                    PaperAdvancedRange(palette,"Smoothing",selected.settings.smoothing,0.0..1.0,"advanced-brush-smoothing"){v->change{it.copy(smoothing=v)}}
                    PaperAdvancedRange(palette,"Taper",selected.settings.taper?:0.0,0.0..1.0,"advanced-brush-taper"){v->change{it.copy(taper=v)}}
                    PaperAdvancedToggle(palette,"Pressure",selected.settings.pressureEnabled!=false,"advanced-brush-pressure-enabled"){on->change{it.copy(pressureEnabled=on)}}
                }else{
                    PaperAdvancedRange(palette,"Pressure width",selected.settings.pressureSize,0.0..1.0,"advanced-brush-pressure-size"){v->change{it.copy(pressureSize=v)}}
                    PaperAdvancedRange(palette,"Pressure opacity",selected.settings.pressureOpacity,0.0..1.0,"advanced-brush-pressure-opacity"){v->change{it.copy(pressureOpacity=v)}}
                    PaperAdvancedRange(palette,"Flow",selected.settings.flow,0.0..1.0,"advanced-brush-flow"){v->change{it.copy(flow=v)}}
                    PaperAdvancedRange(palette,"Scatter",selected.settings.scatter,0.0..1.0,"advanced-brush-scatter"){v->change{it.copy(scatter=v)}}
                    PaperAdvancedRange(palette,"Jitter",selected.settings.jitter,0.0..1.0,"advanced-brush-jitter"){v->change{it.copy(jitter=v)}}
                    PaperAdvancedRange(palette,"Tilt size",selected.settings.tiltSize,0.0..1.0,"advanced-brush-tilt-size"){v->change{it.copy(tiltSize=v)}}
                    PaperAdvancedRange(palette,"Speed size",selected.settings.speedSize,0.0..1.0,"advanced-brush-speed-size"){v->change{it.copy(speedSize=v)}}
                }
                PaperAdvancedPrimary(palette,"Save brush preset","advanced-brush-save"){name=selected.name;dialog="save-preset"}
                TextButton(onClick={operation{engine.resetAdvancedBrush()}},modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("advanced-brush-reset")){
                    PaperText("Reset to default",palette,13f,true,color=palette.action)
                }
            }else{
                Row(Modifier.fillMaxWidth().heightIn(min=42.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText(selected.name,palette,16f,true,Modifier.weight(1f),maxLines=2)
                    PaperBrushStar(palette,selected.id in state.favorites,"advanced-brush-preview-favourite","Favourite ${selected.name}"){operation{engine.toggleAdvancedBrushFavorite(selected.id)}}
                }
                Spacer(Modifier.height(8.dp))
                PaperBrushPreview(palette,selected,if(dark)"#BA9CFF"else"#6923DA",zoom,
                    Modifier.fillMaxWidth().height(80.dp).clip(RoundedCornerShape(13.dp)).background(palette.fill),
                    "advanced-brush-main-preview",500,180,previews)
                Spacer(Modifier.height(14.dp))
                PaperAdvancedRange(palette,"Size",selected.settings.size,.5..512.0,"advanced-brush-size",display={"${it.roundToInt()} px"},logarithmic=true){v->change{it.copy(size=v)}}
                PaperAdvancedRange(palette,"Opacity",selected.settings.opacity,0.0..1.0,"advanced-brush-opacity"){v->change{it.copy(opacity=v)}}
                Spacer(Modifier.height(if(regular)2.dp else 4.dp))
                PaperAdvancedPrimary(palette,"Edit brush","advanced-brush-open-editor"){onPage(AdvancedDrawingPage.BrushEditor)}
            }
            if(previews.failures.isNotEmpty()){
                Spacer(Modifier.height(6.dp))
                PaperText("A brush sample could not be rendered.",palette,12f,color=palette.destructive,maxLines=3)
                PaperAdvancedPrimary(palette,"Retry brush samples","paper-brush-preview-retry"){previews.retry()}
            }
            message?.let{PaperText(it,palette,12f,color=palette.destructive,maxLines=3)}
        })
    }
    when(dialog){
        "zoom"->PaperAdvancedZoomDialog(p,zoom,{zoom=it},{dialog=null})
        "pages"->PaperAdvancedWorkspaceMenu(p,page,{dialog=null},onFullControls,onPage){
            if(editor)TextButton(onClick={dialog=null;onPage(AdvancedDrawingPage.BrushLibrary)}){PaperText("Brush library",p,14f,color=p.action)}
        }
        "save-preset"->AlertDialog(onDismissRequest={dialog=null},containerColor=p.surface,title={PaperText("Save brush preset",p,18f,true)},
            text={Column(Modifier.fillMaxWidth()){
                BasicTextField(name,{name=it.take(120)},Modifier.fillMaxWidth().heightIn(min=48.dp).clip(RoundedCornerShape(12.dp)).background(p.fill)
                    .padding(12.dp).testTag("advanced-brush-name"),textStyle=GrapseePaperTypography.style(14f).copy(color=p.text),cursorBrush=SolidColor(p.action),singleLine=true)
                PaperAdvancedToggle(p,"Save current ink",saveColour,"paper-brush-save-ink"){saveColour=it}
            }},
            confirmButton={TextButton(enabled=name.isNotBlank(),onClick={if(operation{engine.saveAdvancedBrush(name.trim(),true,includeColor=saveColour)})dialog=null}){
                PaperText("Save as new",p,14f,true,color=p.action)
            }},dismissButton={TextButton(onClick={dialog=null}){PaperText("Cancel",p,14f,color=p.secondary)}})
    }
}
@Composable private fun PaperBrushLibraryPanel(p:GrapseePaperPalette,regular:Boolean,set:String,onGroup:(String)->Unit,state:AdvancedBrushState,
    selected:AdvancedBrushProfile,zoom:Float,previews:PaperBrushPreviewSession,choose:(String)->Unit,favorite:(String)->Unit){
    Row(Modifier.fillMaxSize()){
        Column(Modifier.width(if(regular)150.dp else 114.dp).fillMaxHeight().background(p.background).verticalScroll(rememberScrollState())
            .padding(horizontal=if(regular)10.dp else 6.dp,vertical=if(regular)3.dp else 10.dp).testTag("advanced-brush-categories")){
            PaperText("Brush sets",p,15.4f,true,Modifier.padding(start=8.dp,top=if(regular)2.dp else 8.dp,bottom=if(regular)2.dp else 9.dp))
            paperBrushSets.forEach{group->
                Box(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-brush-group-${group.id}")
                    .clickable(role=Role.Button){onGroup(group.id)}.semantics{this.selected=set==group.id},contentAlignment=Alignment.Center){
                    Row(Modifier.fillMaxWidth().heightIn(min=34.dp).clip(RoundedCornerShape(13.dp)).background(if(set==group.id)p.tint else Color.Transparent)
                        .padding(horizontal=10.dp),verticalAlignment=Alignment.CenterVertically){
                        GrapseePaperIcon(group.icon,null,Modifier.size(17.dp),tint=if(set==group.id)p.action else p.secondary)
                        Spacer(Modifier.width(10.dp));PaperText(group.title,p,12.6f,set==group.id,color=if(set==group.id)p.action else p.text,maxLines=2)
                    }
                }
            }
            TextButton(onClick={onGroup("all")},modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-brush-group-all")){
                PaperText("All brushes",p,12.5f,set=="all",color=if(set=="all")p.action else p.secondary)
            }
        }
        val list=state.allProfiles.filter{profile->when(set){"all"->true;"favourites"->profile.id in state.favorites;else->paperBrushGroup(profile)==set}}
            .let{profiles->if(set=="inking")profiles.sortedBy{p->paperInkingOrder.indexOf(p.id).takeIf{it>=0}?:Int.MAX_VALUE}else profiles}
        LazyColumn(Modifier.weight(1f).fillMaxHeight().padding(horizontal=if(regular)13.dp else 8.dp,vertical=if(regular)8.dp else 10.dp).testTag("advanced-brush-list"),
            verticalArrangement=Arrangement.spacedBy(2.dp)){
            items(list,key={it.id}){profile->
                val chosen=selected.id==profile.id
                PaperBrushListItem(p,profile,chosen,profile.id in state.favorites,zoom,previews,{choose(profile.id)},{favorite(profile.id)})
            }
            if(list.isEmpty())item{PaperText("No brushes in this set yet.",p,13f,modifier=Modifier.padding(14.dp),color=p.secondary,maxLines=3)}
        }
    }
}
@Composable private fun PaperBrushListItem(p:GrapseePaperPalette,profile:AdvancedBrushProfile,chosen:Boolean,favourite:Boolean,zoom:Float,previews:PaperBrushPreviewSession,
    choose:()->Unit,favorite:()->Unit){
    val shape=RoundedCornerShape(10.dp)
    Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.Center){
        Box(Modifier.fillMaxWidth().height(43.dp).clip(shape).background(if(chosen)p.tint else p.surface)
            .then(if(chosen)Modifier.border(1.dp,p.action,shape)else Modifier))
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(start=14.dp,end=4.dp),verticalAlignment=Alignment.CenterVertically){
            Row(Modifier.weight(1f).heightIn(min=48.dp).testTag("advanced-brush-profile-${profile.id}")
                .semantics{selected=chosen}.clickable(role=Role.Button,onClick=choose),verticalAlignment=Alignment.CenterVertically){
                PaperText(profile.name,p,13.6f,true,Modifier.weight(.37f),color=if(chosen)p.action else p.text,maxLines=2)
                PaperBrushPreview(p,profile,if(chosen)(if(p.dark)"#BA9CFF"else"#6923DA")else(if(p.dark)"#F9F7FF"else"#181434"),
                    zoom,Modifier.weight(.63f).height(34.dp),"advanced-brush-card-preview-${profile.id}",320,64,previews)
            }
            PaperBrushStar(p,favourite,"advanced-brush-favourite-${profile.id}","Favourite ${profile.name}",card=true,action=favorite)
        }
    }
}
@Composable private fun PaperBrushStar(p:GrapseePaperPalette,chosen:Boolean,tag:String,label:String,card:Boolean=false,action:()->Unit){
    // The approved list uses a gold solid favourite, while the inspector
    // keeps its purple outline. Both retain the genuine selected state.
    val tint=if(card&&chosen)p.amber else if(!card&&chosen)p.action else p.muted
    Box(Modifier.size(48.dp).testTag(tag).semantics{selected=chosen}.clickable(role=Role.Button,onClick=action),contentAlignment=Alignment.Center){
        GrapseePaperIcon("Star",label,Modifier.size(if(card)16.dp else 19.dp),tint=tint,fill=if(card&&chosen)p.amber else Color.Unspecified)
    }
}
@Composable private fun PaperBrushPreview(p:GrapseePaperPalette,profile:AdvancedBrushProfile,ink:String,zoom:Float,modifier:Modifier,tag:String,
    width:Int,height:Int,session:PaperBrushPreviewSession){
    val request=remember(profile,ink,width,height,session.attempt){PaperBrushSampleRequest(profile,ink,width,height,session.attempt)}
    // This cell is owned by the exact current request (including Retry).
    // Old native pixels cannot display for a new brush/ink even for one frame.
    var receipt by remember(request){mutableStateOf(PaperBrushSampleReceipt<Bitmap>(request,PaperBrushSampleOutcome.Rendering))}
    LaunchedEffect(request){
        fun complete(outcome:PaperBrushSampleOutcome<Bitmap>){
            val completion=PaperBrushSampleReceipt(request,outcome)
            val accepted=paperCompleteBrushSample(receipt,completion)
            if(accepted===completion){
                receipt=accepted
                if(outcome is PaperBrushSampleOutcome.Failed)android.util.Log.w("PaperBrushPreview","Native brush sample: ${outcome.reason}")
            }else if(outcome is PaperBrushSampleOutcome.Ready)outcome.image.recycle() // never displayed
        }
        // The native work uses two bounded lanes; an independent main-thread
        // watchdog reports a truthful failure, and late output cannot clear it.
        // Only the visible Retry action starts another request.
        val watchdog=launch{
            delay(20000)
            complete(PaperBrushSampleOutcome.Failed("Render timed out"))
        }
        try{
            val image=withContext(paperBrushPreviewWorker){DrawingRaster.advancedBrushPreview(profile,width,height,"stroke",ink)}
            complete(if(image==null)PaperBrushSampleOutcome.Failed("Renderer rejected the sample")else PaperBrushSampleOutcome.Ready(image))
        }catch(e:kotlinx.coroutines.CancellationException){throw e}
        catch(_:OutOfMemoryError){complete(PaperBrushSampleOutcome.Failed("Not enough rendering memory"))}
        catch(_:Exception){complete(PaperBrushSampleOutcome.Failed("Render failed"))}
        finally{watchdog.cancel()}
    }
    val failure=receipt.outcome is PaperBrushSampleOutcome.Failed
    DisposableEffect(tag,request,failure){
        if(failure)session.failures[tag]=request
        onDispose{if(session.failures[tag]==request)session.failures.remove(tag)}
    }
    Box(modifier.clip(RoundedCornerShape(9.dp)).testTag(tag),contentAlignment=Alignment.Center){
        when(val outcome=receipt.outcome){
            is PaperBrushSampleOutcome.Ready->Image(outcome.image.asImageBitmap(),"Rendered ${profile.name} brush sample",
                Modifier.fillMaxSize().testTag("$tag-rendered").graphicsLayer(scaleX=zoom,scaleY=zoom),contentScale=ContentScale.Fit)
            is PaperBrushSampleOutcome.Failed->PaperText("Sample unavailable",p,11f,modifier=Modifier.testTag("$tag-failed")
                .semantics{contentDescription="${profile.name} brush sample unavailable: ${outcome.reason}. Retry in the inspector."},color=p.destructive,maxLines=2)
            PaperBrushSampleOutcome.Rendering->Box(Modifier.fillMaxSize().semantics{contentDescription="Rendering ${profile.name} brush sample"})
        }
    }
}
@Composable private fun PaperBrushTestPad(p:GrapseePaperPalette,source:DrawingEngine,profile:AdvancedBrushProfile,zoom:Float,revision:Int,previews:PaperBrushPreviewSession){
    var generation by rememberSaveable(source.document.id,profile.id){mutableIntStateOf(0)}
    var sampleRevision by remember{mutableIntStateOf(0)}
    val ink=source.brush.color
    val test=remember(source.document.id,profile.id,generation){
        DrawingEngine(DrawingDocument(width=1200,height=675,background=if(p.dark)"#19192A"else"#FFFFFF",paperTexture=false,
            brush=DrawingBrushPreset(name=profile.name,toolId=profile.baseToolId,size=profile.settings.size,opacity=profile.settings.opacity,
                smoothing=profile.settings.smoothing,color=ink,advancedBrush=profile.settings),
            advancedBrushState=source.advancedBrushState))
    }
    LaunchedEffect(test,profile.settings,ink){test.updateAdvancedBrushSettings(profile.settings);test.setBrush(color=ink);sampleRevision++}
    Box(Modifier.fillMaxSize().padding(horizontal=25.dp,vertical=18.dp).clip(RoundedCornerShape(5.dp)).background(p.surface).testTag("paper-brush-test-pad")){
        DrawingCanvas(test,Modifier.fillMaxSize().testTag("paper-brush-test-canvas"),zoom,onChanged={sampleRevision++},modelRevision=sampleRevision+revision)
        if(test.document.activeFrame.layers.all{it.objects.isEmpty()}){
            Column(Modifier.fillMaxSize().padding(horizontal=36.dp,vertical=46.dp),verticalArrangement=Arrangement.spacedBy(5.dp)){
                listOf(ink,if(p.dark)"#74D8BC"else"#1A8976",if(p.dark)"#F9F7FF"else"#181434").forEachIndexed{index,color->
                    PaperBrushPreview(p,profile,color,zoom,Modifier.fillMaxWidth().weight(1f),"paper-brush-test-sample-$index",600,120,previews)
                }
            }
        }
        PaperText("Test your brush",p,12.5f,true,Modifier.align(Alignment.TopStart).padding(start=20.dp,top=18.dp),color=p.secondary)
        PaperIconButton("Eraser","Clear test strokes",p,Modifier.align(Alignment.TopEnd).padding(end=5.dp,top=3.dp).testTag("paper-brush-clear-test"),
            tint=p.secondary,action={generation++;sampleRevision++})
    }
}
