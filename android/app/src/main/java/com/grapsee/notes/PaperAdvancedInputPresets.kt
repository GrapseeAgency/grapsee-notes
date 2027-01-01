package com.grapsee.notes

import android.graphics.Bitmap
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.text.input.ImeAction
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.roundToInt

/** A native inspector action always edits the latest actual input
 * settings. Rapid independent controls must not replace a sibling field
 * with its older composed snapshot. */
internal fun updatePaperStylusField(engine:DrawingEngine,change:(AdvancedInputSettings)->AdvancedInputSettings):Boolean=
    engine.setAdvancedInputSettings(change(engine.advancedInputSettings))

@Composable internal fun PaperAdvancedStylusWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPage:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,onFullControls:()->Unit,modifier:Modifier=Modifier){
    val context=LocalContext.current
    remember(context.applicationContext){DrawingRaster.initialize(context.applicationContext);true}
    val settings=remember(engine,revision){engine.advancedInputSettings}
    val p=GrapseePaperPalette(dark)
    var tab by rememberSaveable{mutableStateOf("pen")}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var zoom by rememberSaveable{mutableFloatStateOf(1f)}
    var focus by rememberSaveable{mutableStateOf(false)}
    var status by remember{mutableStateOf<String?>(null)}
    fun update(change:(AdvancedInputSettings)->AdvancedInputSettings){
        engine.clearReportedError()
        if(updatePaperStylusField(engine,change)){onMutation();status=null}
        else status=engine.lastError?:"Input setting not supported."
    }
    val rail:(String)->Unit={id->paperStaticToolRailAction(id,onClose,onPage,onPortraitTool){dialog="pages"}}
    PaperAdvancedChrome("Stylus & gestures",AdvancedDrawingPage.Stylus,dark,
        PaperAdvancedActions(onClose,{engine.undo();onMutation()},{engine.redo();onMutation()},engine.canUndo,engine.canRedo,
            zoom,{dialog="zoom"},{focus=!focus;zoom=1f},{onPage(AdvancedDrawingPage.Layers)},{onPage(AdvancedDrawingPage.ImportExport)},
            {dialog="pages"},onSave),modifier){pp,regular->
        PaperAdvancedStaticSplit(pp,regular,"brush",rail,focused=focus,main={
            PaperStylusPanel(pp,regular,engine.document,settings,zoom,revision,
                onCurve={curve->update{current->current.copy(pressureCurve=curve)}})
        },inspector={
            PaperAdvancedSegment(pp,listOf("pen" to "Stylus","gestures" to "Gestures"),tab,"advanced-stylus-tab"){tab=it}
            Spacer(Modifier.height(8.dp))
            if(tab=="pen"){
                PaperAdvancedToggle(pp,"Pressure sensitivity",settings.pressureEnabled!=false,"paper-stylus-pressure-enabled"){value->update{current->current.copy(pressureEnabled=value)}}
                PaperAdvancedToggle(pp,"Tilt shading",settings.tiltEnabled!=false,"advanced-stylus-tilt-enabled"){value->update{current->current.copy(tiltEnabled=value)}}
                PaperAdvancedToggle(pp,"Palm rejection",settings.palmRejection,"advanced-stylus-palm-rejection"){value->update{current->current.copy(palmRejection=value)}}
                PaperAdvancedChoice(pp,"Double tap",settings.pencilDoubleTap?:"none",listOf("none" to "None","eraser" to "Eraser","undo" to "Undo","redo" to "Redo"),
                    "paper-stylus-double-tap"){value->update{current->current.copy(pencilDoubleTap=value)}}
                PaperAdvancedChoice(pp,"Drawing hand",settings.drawingHand?:"right",listOf("right" to "Right","left" to "Left"),
                    "paper-stylus-drawing-hand"){value->update{current->current.copy(drawingHand=value)}}
                PaperText("Double tap needs a compatible stylus event. Touch gestures are available separately.",pp,11.5f,color=pp.secondary,maxLines=3)
            }else{
                PaperAdvancedChoice(pp,"Two-finger tap",settings.twoFingerTap,listOf("none" to "None","undo" to "Undo","redo" to "Redo","fit" to "Fit canvas"),
                    "advanced-stylus-two-tap"){value->update{current->current.copy(twoFingerTap=value)}}
                PaperAdvancedToggle(pp,"Finger drawing",settings.fingerDrawing,"advanced-stylus-finger-drawing"){value->update{current->current.copy(fingerDrawing=value)}}
                PaperAdvancedToggle(pp,"Two-finger pan",settings.twoFingerPan,"advanced-stylus-two-finger-pan"){value->update{current->current.copy(twoFingerPan=value)}}
                PaperAdvancedToggle(pp,"Pinch zoom",settings.pinchZoom,"advanced-stylus-pinch"){value->update{current->current.copy(pinchZoom=value)}}
                PaperAdvancedToggle(pp,"Canvas rotation",settings.twoFingerRotate,"advanced-stylus-rotate"){value->update{current->current.copy(twoFingerRotate=value)}}
                PaperAdvancedChoice(pp,"Three-finger tap",settings.threeFingerTap,listOf("none" to "None","undo" to "Undo","redo" to "Redo","fit" to "Fit canvas"),
                    "advanced-stylus-three-tap"){value->update{current->current.copy(threeFingerTap=value)}}
                PaperAdvancedChoice(pp,"Three-finger swipe",settings.threeFingerSwipe?:"none",listOf("none" to "None","undo" to "Undo","redo" to "Redo","switch-tool" to "Switch tool"),
                    "advanced-stylus-three-swipe"){value->update{current->current.copy(threeFingerSwipe=value)}}
            }
            status?.let{PaperText(it,pp,11.5f,color=pp.destructive,maxLines=3)}
        })
    }
    when(dialog){
        "pages"->PaperAdvancedWorkspaceMenu(p,AdvancedDrawingPage.Stylus,{dialog=null},onFullControls,onPage)
        "zoom"->PaperAdvancedZoomDialog(p,zoom,{zoom=it},{dialog=null})
    }
}
@Composable private fun PaperStylusPanel(p:GrapseePaperPalette,regular:Boolean,doc:DrawingDocument,settings:AdvancedInputSettings,zoom:Float,revision:Int,onCurve:(List<Double>)->Unit){
    Column(Modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp)
        .clip(RoundedCornerShape(5.dp)).background(p.surface).padding(horizontal=if(regular)25.dp else 12.dp,vertical=6.dp)){
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
            PaperText("Pressure curve",p,16.5f,true,Modifier.weight(1f))
            TextButton(onClick={onCurve(AdvancedInputSettings().pressureCurve)},modifier=Modifier.heightIn(min=48.dp).testTag("paper-stylus-reset-curve")){
                PaperText("Reset",p,12.5f,true,color=p.action)
            }
        }
        Row(Modifier.fillMaxWidth().weight(1f),horizontalArrangement=Arrangement.spacedBy(if(regular)24.dp else 10.dp)){
            Column(Modifier.weight(.55f).fillMaxHeight(),horizontalAlignment=Alignment.CenterHorizontally){
                PaperPressureGraph(p,settings,onCurve,Modifier.weight(1f).fillMaxWidth())
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween){
                    PaperText("Light",p,11.5f,color=p.secondary);PaperText("Firm",p,11.5f,color=p.secondary)
                }
            }
            Column(Modifier.weight(.45f).fillMaxHeight(),horizontalAlignment=Alignment.CenterHorizontally){
                PaperPressureTestPad(p,doc,settings,zoom,revision,Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(13.dp)).background(p.fill))
                PaperText("Test area",p,11.5f,true,color=p.secondary)
            }
        }
        Spacer(Modifier.height(3.dp))
    }
}
@Composable private fun PaperPressureGraph(p:GrapseePaperPalette,settings:AdvancedInputSettings,onCurve:(List<Double>)->Unit,modifier:Modifier){
    val latest by rememberUpdatedState(settings)
    val change by rememberUpdatedState(onCurve)
    // Defer document preference persistence until one completed drag. The
    // actual graph remains immediate while the calibrated candidate moves.
    var draft by remember { mutableStateOf<List<Double>?>(null) }
    Canvas(modifier.clip(RoundedCornerShape(8.dp)).border(.7.dp,p.divider,RoundedCornerShape(8.dp))
        .testTag("advanced-stylus-pressure-curve").semantics{contentDescription="Actual stylus pressure curve, drag two middle points"}
        .pointerInput(Unit){
            awaitEachGesture{
                val down=awaitFirstDown(requireUnconsumed=false)
                val index=if(down.position.x<size.width/2)1 else 2
                val initial=latest.pressureCurve
                var candidate=initial
                var finished=false
                fun adjust(y:Float){
                    val value=(1.0-y.toDouble()/size.height.coerceAtLeast(1)).coerceIn(candidate[index-1],candidate[index+1])
                    candidate=candidate.mapIndexed{i,v->if(i==index)value else v}
                    draft=candidate
                }
                try{
                    adjust(down.position.y);down.consume()
                    while(true){val e=awaitPointerEvent();val t=e.changes.firstOrNull{it.id==down.id}?:break
                        if(e.changes.any{it.id!=down.id&&it.pressed}||t.isConsumed)break
                        if(!t.pressed){finished=true;break}
                        adjust(t.position.y);t.consume()
                    }
                }finally{
                    draft=null
                    if(finished&&candidate!=initial&&latest.pressureCurve==initial)change(candidate)
                }
            }
        }){
        repeat(5){i->
            val x=size.width*i/4;val y=size.height*i/4
            drawLine(p.divider,Offset(x,0f),Offset(x,size.height),.55.dp.toPx())
            drawLine(p.divider,Offset(0f,y),Offset(size.width,y),.55.dp.toPx())
        }
        val points=(draft?:settings.pressureCurve).mapIndexed{i,v->Offset(size.width*i/3,size.height*(1-v.toFloat()))}
        val line=Path().apply{points.forEachIndexed{i,pt->if(i==0)moveTo(pt.x,pt.y)else lineTo(pt.x,pt.y)}}
        val shade=Path().apply{moveTo(0f,size.height);points.forEach{lineTo(it.x,it.y)};lineTo(size.width,size.height);close()}
        drawPath(shade,p.action.copy(alpha=.11f))
        drawPath(line,p.action,style=Stroke(2.2.dp.toPx()))
        points.forEach{pt->drawCircle(p.surface,5.5.dp.toPx(),pt);drawCircle(p.action,5.5.dp.toPx(),pt,style=Stroke(1.65.dp.toPx()))}
    }
}
internal fun paperPressureSampleDocument(source:DrawingDocument,settings:AdvancedInputSettings):DrawingDocument{
    val actual=source.brush
    val tool=if(DrawingCatalog.find(actual.toolId)?.kind=="stroke")actual.toolId else "ink.fine"
    val brush=if(tool==actual.toolId)actual else actual.copy(toolId=tool,advancedBrush=null)
    val blank=DrawingDocument(width=480,height=480,background=if(source.background.lowercase()=="#ffffff")"#FFFFFF"else source.background,
        transparentPaper=true,paperTexture=false,brush=brush,advancedInputSettings=settings)
    val objects=listOf(.25,.55,.88).mapIndexed{j,raw->
        val points=(0..28).map{i->
            val t=i/28.0
            val input=DrawingPoint(.10+.80*t,.22+j*.29-.05*sin(t*PI*3),
                (raw*(.3+.7*sin(t*PI))).coerceIn(0.0,1.0),.2)
            val sample=settings.calibrated(input,480,480,true)
            sample.copy(pressure=if(brush.pressure)sample.pressure else 1.0,tilt=if(brush.tilt)sample.tilt else 0.0)
        }
        DrawingObject(kind="stroke",toolId=tool,points=points,color=brush.color,size=brush.size,opacity=brush.opacity,smoothing=brush.smoothing,
            shape=if(brush.advancedBrush!=null)"advanced-brush-v1"else"brush-v2",advancedBrush=brush.advancedBrush)
    }
    val frame=blank.activeFrame.copy(layers=listOf(blank.activeLayer.copy(objects=objects)))
    return blank.copy(frames=listOf(frame)).normalizedPaperSchema()
}
/** The calibration pad is an independent real drawing. Its background
 * follows the measured Paper test-area token, never the user's source
 * artwork or a transparent checkerboard. Brush/pressure behavior is unchanged. */
internal fun paperPressurePadDocument(brush:DrawingBrushPreset,settings:AdvancedInputSettings,dark:Boolean):DrawingDocument=
    DrawingDocument(width=480,height=480,background=if(dark)"#232139"else"#F2EEF1",
        transparentPaper=false,paperTexture=false,brush=brush,advancedInputSettings=settings).normalizedPaperSchema()

@Composable private fun PaperPressureTestPad(p:GrapseePaperPalette,doc:DrawingDocument,settings:AdvancedInputSettings,zoom:Float,revision:Int,modifier:Modifier){
    val sample=remember(doc.brush,doc.background,settings){paperPressureSampleDocument(doc,settings)}
    val bitmap by produceState<Bitmap?>(null,sample){
        value=null
        value=try{withContext(Dispatchers.Default){DrawingRaster.render(sample,maxDimension=480)}}
        catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
    }
    var reset by rememberSaveable(doc.id){mutableIntStateOf(0)}
    var marks by remember{mutableIntStateOf(0)}
    val pad=remember(doc.id,doc.brush,doc.background,settings,reset,p.dark){
        DrawingEngine(paperPressurePadDocument(sample.brush,settings,p.dark))
    }
    Box(modifier.testTag("paper-stylus-test"),contentAlignment=Alignment.Center){
        DrawingCanvas(pad,Modifier.fillMaxSize().testTag("paper-stylus-test-canvas"),zoom,onChanged={marks++},modelRevision=revision+marks)
        if(pad.document.activeLayer.objects.isEmpty())bitmap?.let{Image(it.asImageBitmap(),"Calibrated pressure sample",Modifier.fillMaxSize().testTag("paper-stylus-pressure-sample").graphicsLayer(scaleX=zoom,scaleY=zoom),contentScale=ContentScale.Fit)}
        PaperIconButton("Eraser","Clear test marks",p,Modifier.align(Alignment.TopEnd).testTag("paper-stylus-test-clear"),size=16.dp,action={reset++;marks++})
    }
}

/** Existing basic presets keep their real stored ink and instrument. New
 * editable advanced presets can additionally preserve genuine source profile
 * identity and optional saved ink through the versioned core. */
private data class PaperPresetEntry(val id:String,val name:String,val brush:DrawingBrushPreset,val advanced:Boolean,val storesColour:Boolean,val sourceBrushId:String?=null)
@Composable internal fun PaperAdvancedPresetsWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPage:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,onFullControls:()->Unit,modifier:Modifier=Modifier){
    val context=LocalContext.current
    remember(context.applicationContext){DrawingRaster.initialize(context.applicationContext);true}
    val doc=remember(engine,revision){engine.document}
    val p=GrapseePaperPalette(dark)
    val list=remember(doc){
        doc.presets.map{PaperPresetEntry(it.id,it.name,it,false,true)}+
            (doc.advancedBrushState?.allProfiles.orEmpty().filter{it.origin!="built-in"}).map{profile->
                val settings=profile.settings
                PaperPresetEntry(profile.id,profile.name,DrawingBrushPreset(name=profile.name,toolId=profile.baseToolId,size=settings.size,
                    color=profile.presetColor?:doc.brush.color,opacity=settings.opacity,smoothing=settings.smoothing,advancedBrush=settings),true,profile.presetColor!=null,profile.sourceBrushId)
            }
    }
    var id by rememberSaveable(doc.id){mutableStateOf<String?>(null)}
    val selected=list.firstOrNull{it.id==id}?:list.firstOrNull()
    var size by rememberSaveable(selected?.id){mutableDoubleStateOf(selected?.brush?.size?:doc.brush.size)}
    var opacity by rememberSaveable(selected?.id){mutableDoubleStateOf(selected?.brush?.opacity?:doc.brush.opacity)}
    val profiles=remember(doc){engine.advancedBrushState.allProfiles}
    var toolId by rememberSaveable(selected?.id){mutableStateOf(selected?.brush?.toolId?:doc.brush.toolId)}
    val originalSourceId=selected?.sourceBrushId?.takeIf{id->profiles.any{it.id==id}}?:selected?.id.orEmpty()
    var sourceId by rememberSaveable(selected?.id){mutableStateOf(originalSourceId)}
    var includeColour by rememberSaveable(selected?.id){mutableStateOf(selected?.storesColour==true)}
    var saveColour by rememberSaveable{mutableStateOf(true)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var name by rememberSaveable{mutableStateOf("")}
    var query by rememberSaveable{mutableStateOf("")}
    var search by rememberSaveable{mutableStateOf(false)}
    var zoom by rememberSaveable{mutableFloatStateOf(1f)}
    var focus by rememberSaveable{mutableStateOf(false)}
    var feedback by remember{mutableStateOf<String?>(null)}
    fun operation(block:()->Boolean):Boolean=try{
        engine.clearReportedError();val ok=block();onMutation();if(!ok)feedback=engine.lastError?:"Could not apply preset.";ok
    }catch(e:Exception){feedback=e.message?: "Could not apply preset.";false}
    fun usePreset(){
        val record=selected?:return
        if(record.advanced){
            val source=profiles.firstOrNull{it.id==sourceId}
            val candidate=(if(sourceId!=originalSourceId&&source!=null)source.settings else record.brush.advancedBrush)?:return
            if(operation{engine.applyPaperBrushPreset(record.id,source?.id?.takeUnless{it==record.id},candidate.copy(size=size,opacity=opacity),includeColour&&record.storesColour)})onClose()
        }else{
            // Existing basic records retain their genuine legacy workflow.
            val priorInk=engine.brush.color
            if(operation{engine.applyPreset(record.id)}&&operation{
                if(toolId!=engine.toolId&&!engine.selectTool(toolId))false else{
                    engine.setBrush(size=size,opacity=opacity,color=if(includeColour&&record.storesColour)record.brush.color else priorInk)
                    true
                }
            })onClose()
        }
    }
    fun saveCurrent(){
        val advanced=engine.brush.advancedBrush!=null
        if(operation{if(advanced)engine.saveAdvancedBrush(name.trim(),true,includeColor=saveColour)else engine.savePreset(name.trim())}){
            id=if(advanced)engine.advancedBrushState.selectedId else engine.document.presets.lastOrNull()?.id
            dialog=null
        }
    }
    val rail:(String)->Unit={key->when(key){"pan"->{focus=!focus;zoom=1f};"brush"->onPage(AdvancedDrawingPage.BrushLibrary);
        "eraser"->onPortraitTool("erase.hard");"workspaces"->{dialog="pages"};else->AdvancedDrawingPage.fromId(key)?.let(onPage)}}
    PaperAdvancedChrome("Custom tool presets",AdvancedDrawingPage.Presets,dark,
        PaperAdvancedActions(onClose,{engine.undo();onMutation()},{engine.redo();onMutation()},engine.canUndo,engine.canRedo,zoom,{dialog="zoom"},
            {focus=!focus;zoom=1f},{onPage(AdvancedDrawingPage.Layers)},{onPage(AdvancedDrawingPage.ImportExport)},{dialog="pages"},onSave),modifier){pp,regular->
        PaperAdvancedSplit(pp,regular,"workspaces",rail,focused=focus,main={
            Column(Modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp)
                .clip(RoundedCornerShape(5.dp)).background(pp.surface).padding(horizontal=16.dp,vertical=7.dp)){
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    if(search)BasicTextField(query,{query=it.take(80)},Modifier.weight(1f).heightIn(min=48.dp).testTag("paper-preset-search"),
                        textStyle=GrapseePaperTypography.style(14f).copy(color=pp.text),cursorBrush=SolidColor(pp.action),singleLine=true)
                    else PaperText("My presets",pp,17f,true,Modifier.weight(1f))
                    PaperIconButton("Plus","Save current brush as preset",pp,Modifier.testTag("paper-preset-create"),size=18.dp,tint=pp.action){name="";dialog="create"}
                    PaperIconButton(if(search)"X"else"Search","Search presets",pp,Modifier.testTag("paper-preset-search-toggle"),size=18.dp){search=!search;if(!search)query=""}
                }
                val items=list.filter{query.isBlank()||it.name.contains(query,true)}
                if(items.isEmpty()){
                    Box(Modifier.fillMaxSize(),contentAlignment=Alignment.Center){
                        PaperText(if(list.isEmpty())"Save your current brush to create a real preset."else"No matching presets.",pp,13f,color=pp.secondary,maxLines=4)
                    }
                }else Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(12.dp)){
                    items.chunked(if(regular)2 else 1).forEach{row->
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(12.dp)){
                            row.forEach{entry->
                                PaperPresetCard(pp,entry,entry.id==selected?.id,zoom,Modifier.weight(1f),{id=entry.id},{id=entry.id;dialog="record"})
                            }
                            if(regular&&row.size==1)Spacer(Modifier.weight(1f))
                        }
                    }
                }
            }
        },inspector={
            if(selected==null){
                PaperText("Your saved tools",pp,16f,true,Modifier.padding(vertical=12.dp))
                PaperAdvancedPrimary(pp,"Save current brush","paper-preset-create-empty"){name="";dialog="create"}
            }else{
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText(selected.name,pp,16f,true,Modifier.weight(1f),maxLines=2)
                    if(selected.advanced)PaperIconButton("Star","Favourite preset",pp,Modifier.testTag("paper-preset-favourite"),size=20.dp,
                        tint=if(engine.isAdvancedToolPresetFavorite(selected.id))pp.amber else pp.action){operation{engine.toggleAdvancedToolPresetFavorite(selected.id)}}
                }
                if(selected.advanced)PaperAdvancedChoice(pp,"Brush",sourceId,profiles.map{it.id to it.name},"paper-preset-brush"){sourceId=it}
                else PaperAdvancedChoice(pp,"Brush",toolId,DrawingCatalog.categories.flatMap{category->DrawingCatalog.tools.filter{it.categoryId==category.id&&it.kind=="stroke"}}.distinctBy{it.id}.map{it.id to it.name},
                    "paper-preset-brush"){toolId=it}
                PaperAdvancedRange(pp,"Size",size,.5..512.0,"paper-preset-size",display={"${it.roundToInt()} px"},logarithmic=true){size=it}
                PaperAdvancedRange(pp,"Opacity",opacity,0.0..1.0,"paper-preset-opacity"){opacity=it}
                if(selected.storesColour)PaperAdvancedToggle(pp,"Include colour",includeColour,"paper-preset-include-colour"){includeColour=it}
                else PaperText("Uses the current ink; this brush profile has no stored colour.",pp,11.5f,color=pp.secondary,maxLines=4)
                PaperAdvancedPrimary(pp,"Use preset","paper-preset-use",true,::usePreset)
            }
            feedback?.let{PaperText(it,pp,11.5f,color=pp.destructive,maxLines=3)}
        })
    }
    when(dialog){
        "zoom"->PaperAdvancedZoomDialog(p,zoom,{zoom=it},{dialog=null})
        "pages"->PaperAdvancedWorkspaceMenu(p,AdvancedDrawingPage.Presets,{dialog=null},onFullControls,onPage)
        "create"->AlertDialog(onDismissRequest={dialog=null},containerColor=p.surface,title={PaperText("Name your preset",p,18f,true)},
            text={Column(Modifier.fillMaxWidth()){
                val focus=LocalFocusManager.current
                val keyboard=LocalSoftwareKeyboardController.current
                BasicTextField(name,{name=it.takeCompleteGraphemes(120)},Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-preset-name"),
                    textStyle=GrapseePaperTypography.style(14f).copy(color=p.text),cursorBrush=SolidColor(p.action),singleLine=true,
                    keyboardOptions=KeyboardOptions(imeAction=ImeAction.Done),
                    keyboardActions=KeyboardActions(onDone={focus.clearFocus();keyboard?.hide()}))
                if(engine.brush.advancedBrush!=null)PaperAdvancedToggle(p,"Save current ink",saveColour,"paper-preset-save-ink"){saveColour=it}
            }},
            confirmButton={TextButton(enabled=name.isNotBlank(),onClick=::saveCurrent,modifier=Modifier.heightIn(min=48.dp).widthIn(min=48.dp)){PaperText("Save",p,14f,true,color=p.action)}},
            dismissButton={TextButton(onClick={dialog=null},modifier=Modifier.heightIn(min=48.dp).widthIn(min=48.dp)){PaperText("Cancel",p,14f,color=p.secondary)}})
        "record"->AlertDialog(onDismissRequest={dialog=null},containerColor=p.surface,title={PaperText(selected?.name?:"Preset",p,18f,true)},
            text={Column(Modifier.fillMaxWidth()){
                PaperAdvancedPrimary(p,"Use preset","paper-preset-menu-use",selected!=null){dialog=null;usePreset()}
                if(selected?.advanced==true)PaperAdvancedPrimary(p,if(engine.isAdvancedToolPresetFavorite(selected.id))"Remove favourite"else"Favourite","paper-preset-menu-favourite"){operation{engine.toggleAdvancedToolPresetFavorite(selected.id)};dialog=null}
                if(selected!=null)TextButton(onClick={dialog="delete"},modifier=Modifier.heightIn(min=48.dp).testTag("paper-preset-menu-delete")){PaperText("Delete preset",p,14f,color=p.destructive)}
            }},confirmButton={TextButton(onClick={dialog=null}){PaperText("Close",p,14f,color=p.action)}})
        "delete"->AlertDialog(onDismissRequest={dialog=null},containerColor=p.surface,title={PaperText("Delete this saved preset?",p,18f,true)},
            text={PaperText("Your drawing marks won't be removed.",p,14f)},confirmButton={TextButton(onClick={
                selected?.let{record->if(operation{if(record.advanced)engine.deleteAdvancedBrush(record.id)else{engine.deletePreset(record.id);true}}){id=null;dialog=null}}
            }){PaperText("Delete",p,14f,true,color=p.destructive)}},dismissButton={TextButton(onClick={dialog=null}){PaperText("Cancel",p,14f,color=p.secondary)}})
    }
}
@Composable private fun PaperPresetCard(p:GrapseePaperPalette,entry:PaperPresetEntry,chosen:Boolean,zoom:Float,modifier:Modifier,onPick:()->Unit,onMenu:()->Unit){
    val bitmap by produceState<Bitmap?>(null,entry){
        value=null
        value=try{withContext(Dispatchers.Default){DrawingRaster.brushPreview(entry.brush,460,84,entry.brush.color)}}
        catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
    }
    val shape=RoundedCornerShape(12.dp)
    Column(modifier.heightIn(min=96.dp).clip(shape).background(if(chosen)p.tint else p.fill)
        .then(if(chosen)Modifier.border(1.dp,p.action,shape)else Modifier).padding(horizontal=12.dp,vertical=3.dp).testTag("paper-preset-${entry.id}")){
        Box(Modifier.fillMaxWidth().heightIn(min=48.dp,max=53.dp).semantics{selected=chosen}
            .clickable(role=Role.Button,onClick=onPick),contentAlignment=Alignment.Center){
            bitmap?.let{Image(it.asImageBitmap(),"Rendered ${entry.name} sample",Modifier.fillMaxWidth().height(47.dp).clip(shape).graphicsLayer(scaleX=zoom,scaleY=zoom),contentScale=ContentScale.Fit)}
        }
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
            PaperText(entry.name,p,12.6f,true,Modifier.weight(1f).heightIn(min=48.dp).clickable(role=Role.Button,onClick=onPick).padding(vertical=10.dp),maxLines=2)
            PaperIconButton("Ellipsis","Options for ${entry.name}",p,Modifier.testTag("paper-preset-menu-${entry.id}"),size=18.dp,tint=p.secondary,action=onMenu)
        }
    }
}
