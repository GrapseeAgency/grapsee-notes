package com.grapsee.notes

import android.content.Context
import android.hardware.input.InputManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.InputDevice
import android.view.MotionEvent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInteropFilter
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

internal val modernWorkspaceRail=listOf(
    AdvTab("canvas","Canvas",StudioGlyph.Fit),AdvTab("brush-library","Tools",StudioGlyph.Brush),AdvTab("layers","Layers",StudioGlyph.Layers),
    AdvTab("materials","Assets",StudioGlyph.Stamp),AdvTab("effects","Effects",StudioGlyph.Effects),AdvTab("import-export","Export",StudioGlyph.Export),
    AdvTab("stylus","Settings",StudioGlyph.Settings))
private data class DevicePen(val id:Int,val name:String,val pressure:Boolean,val tilt:Boolean,val battery:Float?)
private fun detectedPens():List<DevicePen> = InputDevice.getDeviceIds().toList().mapNotNull{ id->
    val device=InputDevice.getDevice(id)?:return@mapNotNull null
    if(device.isVirtual||!device.supportsSource(InputDevice.SOURCE_STYLUS))return@mapNotNull null
    val battery=if(Build.VERSION.SDK_INT>=31)runCatching{device.batteryState.let{if(it.isPresent&&it.capacity.isFinite()&&it.capacity in 0f..1f)it.capacity else null}}.getOrNull()else null
    DevicePen(device.id,device.name,device.motionRanges.any{it.axis==MotionEvent.AXIS_PRESSURE},device.motionRanges.any{it.axis==MotionEvent.AXIS_TILT},battery)
}
@Composable private fun rememberDetectedPens():List<DevicePen>{
    val context=LocalContext.current
    var pens by remember{mutableStateOf(detectedPens())}
    DisposableEffect(context){
        val manager=context.getSystemService(Context.INPUT_SERVICE) as InputManager
        val listener=object:InputManager.InputDeviceListener{
            override fun onInputDeviceAdded(deviceId:Int){pens=detectedPens()}
            override fun onInputDeviceRemoved(deviceId:Int){pens=detectedPens()}
            override fun onInputDeviceChanged(deviceId:Int){pens=detectedPens()}
        }
        manager.registerInputDeviceListener(listener,Handler(Looper.getMainLooper()))
        onDispose{manager.unregisterInputDeviceListener(listener)}
    }
    return pens
}
@Composable private fun PressureCurvePreview(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,points:List<Double>,modifier:Modifier){
    Canvas(modifier.advPanel(p,m.radius).padding(m.gap).testTag("advanced-stylus-pressure-curve")){
        for(i in 0..4){val x=size.width*i/4;val y=size.height*i/4
            drawLine(p.edge.copy(alpha=.55f),Offset(x,0f),Offset(x,size.height),.7.dp.toPx())
            drawLine(p.edge.copy(alpha=.55f),Offset(0f,y),Offset(size.width,y),.7.dp.toPx())
        }
        if(points.size>=2){
            val path=Path();points.forEachIndexed{i,v->val x=size.width*i/(points.size-1);val y=size.height*(1-v.toFloat().coerceIn(0f,1f))
                if(i==0)path.moveTo(x,y)else path.lineTo(x,y);drawCircle(p.olive,3.8.dp.toPx(),Offset(x,y))}
            drawPath(path,p.olive,style=Stroke(2.2.dp.toPx()))
        }
    }
}
@OptIn(ExperimentalComposeUiApi::class)
@Composable internal fun AdvancedStylusWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier){
    val settings=engine.advancedInputSettings
    val pens=rememberDetectedPens()
    var tab by rememberSaveable{mutableStateOf("pen")}
    var calibrating by rememberSaveable{mutableStateOf(false)}
    var sampleSize by remember{mutableStateOf(IntSize.Zero)}
    var livePressure by remember{mutableStateOf<Float?>(null)}
    var liveTilt by remember{mutableStateOf<Float?>(null)}
    var status by remember{mutableStateOf<String?>(null)}
    var deviceMenu by rememberSaveable{mutableStateOf(false)}
    fun update(value:AdvancedInputSettings){
        engine.clearReportedError()
        if(engine.setAdvancedInputSettings(value)){onMutation();status=null}else status=engine.lastError?:"The input setting is outside its supported range."
    }
    fun navigate(id:String){if(id=="canvas")onClose()else AdvancedDrawingPage.fromId(id)?.let(onPageChange)}
    AdvancedStudioFrame("Stylus & Gesture Settings",AdvancedDrawingPage.Stylus.id,dark,onClose,modifier,modern=true,
        actions={p,m->
            AdvIcon(p,m,StudioGlyph.Undo,"Undo settings","advanced-drawing-undo",{engine.undo();onMutation()},enabled=engine.canUndo)
            AdvIcon(p,m,StudioGlyph.Redo,"Redo settings","advanced-drawing-redo",{engine.redo();onMutation()},enabled=engine.canRedo)
            AdvButton(p,m,"Save","advanced-drawing-save",onSave,glyph=StudioGlyph.Check,chosen=true)
        }
    ){p,m->
        Column(Modifier.fillMaxSize(),verticalArrangement=Arrangement.spacedBy(m.gap)){
            Row(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                Box(Modifier.size(m.d(75,44f)).advPanel(p,m.radius,true),contentAlignment=Alignment.Center){StudioGlyphView(StudioGlyph.Pencil,p.gold,Modifier.size(m.d(43,28f)))}
                Column(Modifier.weight(1f)){AdvText("Stylus & Gesture Settings",p,m,31,strong=true,serif=false);AdvText("Fine-tune your pen, gestures and drawing experience",p,m,18,muted=true,serif=false,maxLines=2)}
                AdvText("Local input settings",p,m,15,muted=true)
            }
            Row(Modifier.weight(1f).fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                AdvRail(p,m,modernWorkspaceRail,"stylus",::navigate,Modifier.weight(.10f),tag="advanced-modern-rail")
                AdvPane(p,m,Modifier.weight(.17f),tag="advanced-stylus-category-list"){
                    listOf(Triple("pen","Stylus & Pen",StudioGlyph.Pencil),Triple("gestures","Gestures",StudioGlyph.Transform),Triple("canvas","Canvas Interaction",StudioGlyph.Transform),
                        Triple("palm","Palm Rejection",StudioGlyph.Select),Triple("advanced","Advanced",StudioGlyph.Settings)).forEach{(id,label,glyph)->
                        AdvCategoryRow(p,m,label,"advanced-stylus-tab-$id",{tab=id},glyph,tab==id)
                        if(tab==id)AdvText(when(id){"pen"->"Pressure, tilt and calibration";"gestures"->"Touch and pen shortcuts";"canvas"->"Pan, zoom and rotate";"palm"->"Avoid unintended touches";else->"Actual local input status"},p,m,15,muted=true,maxLines=3,serif=false)
                    }
                }
                Column(Modifier.weight(.73f).fillMaxHeight().verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(m.gap)){
                    Column(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            StudioGlyphView(StudioGlyph.Pencil,p.gold,Modifier.size(m.d(33,22f)))
                            AdvText("Stylus Profile",p,m,22,Modifier.weight(1f),strong=true,serif=false)
                            AdvButton(p,m,pens.firstOrNull()?.name?:"No stylus detected","advanced-stylus-device-menu",{deviceMenu=true},glyph=StudioGlyph.Chevron,compact=true)
                        }
                        if(pens.isEmpty())AdvText("Android has not exposed a connected stylus. These drawing settings still apply when supported pen input arrives.",p,m,17,muted=true,maxLines=3)
                        else pens.forEach{pen->Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            StudioGlyphView(StudioGlyph.Check,p.olive,Modifier.size(m.d(25,18f)))
                            Column(Modifier.weight(1f)){AdvText(pen.name,p,m,18,strong=true,serif=false)
                                AdvText(listOfNotNull("Detected by Android","Pressure".takeIf{pen.pressure},"Tilt".takeIf{pen.tilt}).joinToString(" · "),p,m,15,muted=true,maxLines=2,serif=false)}
                            AdvText(pen.battery?.let{"Battery ${(it*100).roundToInt()}%"}?:"Battery not reported",p,m,17,muted=true)
                        }}
                    }
                    if(tab=="pen"||tab=="advanced"){
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            Column(Modifier.weight(1f).advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvSectionTitle(p,m,"Pressure Sensitivity")
                                PressureCurvePreview(p,m,settings.pressureCurve,Modifier.fillMaxWidth().height(m.d(145,75f)))
                                val curves=mapOf("linear" to listOf(0.0,1.0/3,2.0/3,1.0),"soft" to listOf(0.0,.58,.84,1.0),"hard" to listOf(0.0,.12,.45,1.0))
                                AdvTabs(p,m,curves.keys.map{AdvTab(it,geometryLabel(it))}+AdvTab("custom","Custom"),curves.entries.firstOrNull{it.value==settings.pressureCurve}?.key?:"custom",
                                    "advanced-stylus-pressure-preset",{id->curves[id]?.let{update(settings.copy(pressureCurve=it))}},Modifier.fillMaxWidth())
                                settings.pressureCurve.indices.filter{it>0&&it<settings.pressureCurve.lastIndex}.forEach{i->
                                    AdvSlider(p,m,"Curve point $i","advanced-stylus-curve-$i",settings.pressureCurve[i],settings.pressureCurve[i-1]..settings.pressureCurve[i+1],
                                        {v->update(settings.copy(pressureCurve=settings.pressureCurve.mapIndexed{index,value->if(index==i)v else value}))})
                                }
                                AdvSlider(p,m,"Sensitivity","advanced-stylus-pressure-sensitivity",settings.pressureSensitivity,.25..2.0,{update(settings.copy(pressureSensitivity=it))})
                                AdvSlider(p,m,"Minimum Pressure","advanced-stylus-minimum-pressure",settings.minimumPressure,0.0..1.0,{update(settings.copy(minimumPressure=it))})
                            }
                            Column(Modifier.weight(1f).advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvSectionTitle(p,m,"Tilt & Angle")
                                AdvToggle(p,m,"Use pen tilt","advanced-stylus-tilt-enabled",settings.tiltEnabled!=false){update(settings.copy(tiltEnabled=it))}
                                Canvas(Modifier.fillMaxWidth().height(m.d(145,77f)).advPanel(p,m.radius).padding(m.gap)){
                                    val origin=Offset(size.width*.17f,size.height*.83f)
                                    drawLine(p.edge,origin,Offset(origin.x,size.height*.07f),1.2.dp.toPx());drawLine(p.edge,origin,Offset(size.width*.92f,origin.y),1.2.dp.toPx())
                                    val angle=Math.toRadians(settings.tiltRange*90.0);val length=minOf(size.width*.68f,size.height*.75f)
                                    drawLine(p.olive,origin,Offset(origin.x+(kotlin.math.sin(angle)*length).toFloat(),origin.y-(kotlin.math.cos(angle)*length).toFloat()),2.4.dp.toPx())
                                }
                                AdvSlider(p,m,"Tilt Sensitivity","advanced-stylus-tilt-sensitivity",settings.tiltSensitivity,.25..2.0,{update(settings.copy(tiltSensitivity=it))})
                                AdvSlider(p,m,"Tilt Range","advanced-stylus-tilt-range",settings.tiltRange,.1..1.0,{update(settings.copy(tiltRange=it))},format={"0° – ${(it*90).roundToInt()}°"})
                            }
                        }
                    }
                    if(tab in setOf("palm","pen","gestures","canvas")){
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            Column(Modifier.weight(.45f).advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvSectionTitle(p,m,"Palm Rejection")
                                AdvToggle(p,m,"Enable Palm Rejection","advanced-stylus-palm-rejection",settings.palmRejection){update(settings.copy(palmRejection=it))}
                                AdvToggle(p,m,"Allow finger drawing","advanced-stylus-finger-drawing",settings.fingerDrawing){update(settings.copy(fingerDrawing=it))}
                                AdvToggle(p,m,"Allow Two-Finger Pan","advanced-stylus-two-finger-pan",settings.twoFingerPan){update(settings.copy(twoFingerPan=it))}
                                AdvText("Actual Android gesture handling ignores unwanted palm input when a pen is active.",p,m,15,muted=true,maxLines=3)
                            }
                            Column(Modifier.weight(.55f).advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvSectionTitle(p,m,"Gesture Mappings")
                                AdvToggle(p,m,"Pinch Zoom In / Out","advanced-stylus-pinch",settings.pinchZoom){update(settings.copy(pinchZoom=it))}
                                AdvToggle(p,m,"Rotate Canvas (Two Fingers)","advanced-stylus-rotate",settings.twoFingerRotate){update(settings.copy(twoFingerRotate=it))}
                                AdvText("Two-finger tap",p,m,17)
                                AdvTabs(p,m,listOf("none","undo","redo","fit").map{AdvTab(it,geometryLabel(it))},settings.twoFingerTap,"advanced-stylus-two-tap",{update(settings.copy(twoFingerTap=it))},Modifier.fillMaxWidth())
                                AdvText("Three-finger tap",p,m,17)
                                AdvTabs(p,m,listOf("none","undo","redo","fit").map{AdvTab(it,geometryLabel(it))},settings.threeFingerTap,"advanced-stylus-three-tap",{update(settings.copy(threeFingerTap=it))},Modifier.fillMaxWidth())
                                AdvText("Three-finger swipe",p,m,17)
                                AdvTabs(p,m,listOf("none","undo","redo","switch-tool").map{AdvTab(it,geometryLabel(it))},settings.threeFingerSwipe?:"none","advanced-stylus-three-swipe",{update(settings.copy(threeFingerSwipe=it))},Modifier.fillMaxWidth())
                            }
                        }
                    }
                    Column(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvSectionTitle(p,m,"Stylus Calibration")
                        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            Canvas(Modifier.width(m.d(167,90f)).height(m.d(118,70f)).advPanel(p,m.radius).testTag("advanced-stylus-calibration-target").onSizeChanged{sampleSize=it}
                                .pointerInteropFilter{event->
                                    when(event.actionMasked){
                                        MotionEvent.ACTION_DOWN,MotionEvent.ACTION_MOVE,MotionEvent.ACTION_UP->{
                                            val isPen=event.getToolType(0) in setOf(MotionEvent.TOOL_TYPE_STYLUS,MotionEvent.TOOL_TYPE_ERASER)
                                            if(isPen){
                                                livePressure=event.pressure;liveTilt=event.getAxisValue(MotionEvent.AXIS_TILT)
                                                if(calibrating&&event.actionMasked==MotionEvent.ACTION_UP&&sampleSize.width>0&&sampleSize.height>0){
                                                    val dx=((sampleSize.width/2.0-event.x)/sampleSize.width*engine.document.width).coerceIn(-64.0,64.0)
                                                    val dy=((sampleSize.height/2.0-event.y)/sampleSize.height*engine.document.height).coerceIn(-64.0,64.0)
                                                    update(settings.copy(offsetX=dx,offsetY=dy));calibrating=false;status="Measured pen offset applied to this drawing."
                                                }
                                            }
                                            true
                                        }
                                        else->true
                                    }
                                }){
                                val pos=Offset(size.width/2,size.height/2);val r=minOf(size.width,size.height)*.35f
                                listOf(.34f,.67f,1f).forEach{drawCircle(p.olive.copy(alpha=.75f),r*it,pos,style=Stroke(.8.dp.toPx()))}
                                drawLine(p.olive,Offset(pos.x-r*1.3f,pos.y),Offset(pos.x+r*1.3f,pos.y),.8.dp.toPx())
                                drawLine(p.olive,Offset(pos.x,pos.y-r*1.3f),Offset(pos.x,pos.y+r*1.3f),.8.dp.toPx())
                                drawCircle(p.gold,5.dp.toPx(),pos)
                            }
                            Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvButton(p,m,if(calibrating)"Tap the crosshair with your pen"else"Calibrate Pen","advanced-stylus-calibrate",{calibrating=true;status="Use a real stylus to tap the centre target."},Modifier.fillMaxWidth(),StudioGlyph.Select,true)
                                AdvButton(p,m,"Reset Calibration","advanced-stylus-calibration-reset",{update(settings.copy(offsetX=0.0,offsetY=0.0));calibrating=false},Modifier.fillMaxWidth(),StudioGlyph.Undo)
                                AdvText("Drawing offset: %.2f px, %.2f px".format(java.util.Locale.ROOT,settings.offsetX,settings.offsetY),p,m,17,muted=true,maxLines=2)
                                livePressure?.let{AdvText("Observed pressure %.3f · tilt %.1f°".format(java.util.Locale.ROOT,it,Math.toDegrees((liveTilt?:0f).toDouble())),p,m,15,muted=true,maxLines=2)}
                            }
                        }
                        status?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
                    }
                }
            }
        }
        if(deviceMenu)AdvDialog(p,m,"Android stylus input","advanced-stylus-devices",{deviceMenu=false}){
            if(pens.isEmpty())AdvText("No stylus source is currently available from Android. A paired pen can appear when Android exposes it.",p,m,18,maxLines=4,muted=true)
            else pens.forEach{pen->AdvText("${pen.name} · ${pen.battery?.let{"${(it*100).roundToInt()}% battery"}?:"battery not reported"}",p,m,19,maxLines=3)}
            AdvText("This panel reports actual device capabilities, not a simulated hardware profile.",p,m,16,muted=true,maxLines=3)
        }
    }
}
