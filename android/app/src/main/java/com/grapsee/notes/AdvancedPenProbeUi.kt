package com.grapsee.notes

import android.view.MotionEvent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInteropFilter
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.*

internal data class PenEventSample(val x:Float,val y:Float,val pressure:Double,val tilt:Double,val timeMs:Long,val historical:Boolean)
internal object AdvancedPenEvents{
    fun isPen(event:MotionEvent,i:Int)=i in 0 until event.pointerCount&&(event.getToolType(i)==MotionEvent.TOOL_TYPE_STYLUS||event.getToolType(i)==MotionEvent.TOOL_TYPE_ERASER)
    /** Every batched sample carries its own coordinates, time, force and tilt.
     * Internal pressure and tilt normalization is identical to DrawingCanvas. */
    fun samples(event:MotionEvent,i:Int):List<PenEventSample>{
        if(!isPen(event,i))return emptyList()
        val n=event.historySize;val result=ArrayList<PenEventSample>(n+1)
        for(h in 0..n){
            val hist=h<n
            val x=if(hist)event.getHistoricalX(i,h)else event.getX(i);val y=if(hist)event.getHistoricalY(i,h)else event.getY(i)
            val pressure=(if(hist)event.getHistoricalPressure(i,h)else event.getPressure(i)).toDouble()
            val tilt=(if(hist)event.getHistoricalAxisValue(MotionEvent.AXIS_TILT,i,h)else event.getAxisValue(MotionEvent.AXIS_TILT,i)).toDouble()/(PI/2)
            if(x.isFinite()&&y.isFinite()&&pressure.isFinite()&&tilt.isFinite())result+=PenEventSample(x,y,pressure,tilt,if(hist)event.getHistoricalEventTime(h)else event.eventTime,hist)
        }
        return result
    }
}
private data class PenTracePoint(val point:DrawingPoint,val raw:PenEventSample,val newSegment:Boolean)
@OptIn(ExperimentalComposeUiApi::class)
@Composable internal fun AdvancedPenProbe(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,engine:DrawingEngine,settings:AdvancedInputSettings,
    update:(AdvancedInputSettings)->Boolean){
    val context=LocalContext.current;val slop=remember(context){android.view.ViewConfiguration.get(context).scaledTouchSlop}
    val doc=engine.document;var active by remember(doc.id,doc.width,doc.height){mutableStateOf(false)}
    var calibration by remember(doc.id,doc.width,doc.height){mutableStateOf(AdvancedPenCalibration())}
    var expanded by remember{mutableStateOf(false)};var receipt by remember{mutableStateOf<String?>(null)}
    var trace by remember{mutableStateOf(emptyList<PenTracePoint>())};var count by remember{mutableIntStateOf(0)}
    var historical by remember{mutableIntStateOf(0)};var rawReport by remember{mutableStateOf<PenTracePoint?>(null)}
    fun resetSession(){active=false;calibration=AdvancedPenCalibration()}
    fun begin(){active=!active;calibration=AdvancedPenCalibration();receipt=if(active)"Tap all three highlighted targets with your pen."else "Calibration cancelled; the previous offset is unchanged."}
    @Composable fun pad(mod:Modifier,tag:String){
        var measured by remember{mutableStateOf(IntSize.Zero)}
        var penId by remember{mutableIntStateOf(-1)}
        var downPoint by remember{mutableStateOf<GeometryPoint?>(null)}
        var downAt by remember{mutableStateOf<Offset?>(null)}
        var dragged by remember{mutableStateOf(false)};var firstInStroke by remember{mutableStateOf(true)}
        val latest by rememberUpdatedState(settings)
        Canvas(mod.advPanel(p,m.radius).testTag(tag).semantics{
            contentDescription=if(active)"Three-point stylus calibration pad"else"Real pressure and tilt sample pad"
            stateDescription=if(active)"Target ${calibration.accepted.size+1} of 3"else "$count pen samples · $historical historical"
        }.onSizeChanged{if(measured!=IntSize.Zero&&measured!=it&&active){calibration=AdvancedPenCalibration();receipt="Pad size changed; start again at target 1."};measured=it}
        .pointerInteropFilter{ev->
            val viewport=PenPadViewport(measured.width.toDouble(),measured.height.toDouble(),doc.width,doc.height)
            val a=ev.actionMasked;val idx=ev.actionIndex
            if(a==MotionEvent.ACTION_CANCEL){penId=-1;downPoint=null;downAt=null;return@pointerInteropFilter true}
            if(a==MotionEvent.ACTION_DOWN||a==MotionEvent.ACTION_POINTER_DOWN){
                if(AdvancedPenEvents.isPen(ev,idx)&&penId<0){
                    penId=ev.getPointerId(idx);downPoint=viewport.onPaper(ev.getX(idx).toDouble(),ev.getY(idx).toDouble());downAt=Offset(ev.getX(idx),ev.getY(idx));dragged=false;firstInStroke=true
                    trace=emptyList();count=0;historical=0
                }else if(active&&penId<0)receipt="Use a stylus. A finger does not change your offset."
            }
            if(penId<0)return@pointerInteropFilter true
            val i=ev.findPointerIndex(penId)
            if(i<0||!AdvancedPenEvents.isPen(ev,i))return@pointerInteropFilter true
            val up=(a==MotionEvent.ACTION_UP||a==MotionEvent.ACTION_POINTER_UP)&&ev.getPointerId(idx)==penId
            if(!up&&a!=MotionEvent.ACTION_MOVE&&!(a==MotionEvent.ACTION_DOWN||a==MotionEvent.ACTION_POINTER_DOWN&&idx==i))return@pointerInteropFilter true
            val samples=AdvancedPenEvents.samples(ev,i);val added=ArrayList<PenTracePoint>()
            for(sample in samples){
                downAt?.let{if(hypot((sample.x-it.x).toDouble(),(sample.y-it.y).toDouble())>slop)dragged=true}
                val q=viewport.onPaper(sample.x.toDouble(),sample.y.toDouble());if(q==null){firstInStroke=true;continue}
                val mapped=latest.calibrated(DrawingPoint(q.x,q.y,sample.pressure.coerceIn(0.0,1.0),abs(sample.tilt).coerceIn(0.0,1.0)),doc.width,doc.height,true)
                val mark=PenTracePoint(mapped,sample,firstInStroke);added+=mark;firstInStroke=false
            }
            if(added.isNotEmpty()){trace=(trace+added).takeLast(384);count+=added.size;historical+=added.count{it.raw.historical};rawReport=added.last()}
            if(up){
                if(active){
                    if(dragged)receipt="Lift and tap a single target; a drag is not a calibration sample."
                    else{val step=calibration.sample(downPoint,true,doc.width,doc.height);calibration=step.next
                        receipt=step.message;step.offset?.let{off->if(update(latest.copy(offsetX=off.x,offsetY=off.y)))active=false else receipt="Could not apply calibration. Previous offset retained."}}
                }
                penId=-1;downPoint=null;downAt=null
            }
            true
        }){
            val vp=PenPadViewport(size.width.toDouble(),size.height.toDouble(),doc.width,doc.height)
            fun pos(q:GeometryPoint)=vp.onPad(q).let{Offset(it.x.toFloat(),it.y.toFloat())}
            val paper=Size((vp.scale*doc.width).toFloat(),(vp.scale*doc.height).toFloat())
            drawRect(p.low,Offset(vp.left.toFloat(),vp.top.toFloat()),paper);drawRect(p.edge,Offset(vp.left.toFloat(),vp.top.toFloat()),paper,style=Stroke(1.dp.toPx()))
            if(!active){
                var prev:Offset?=null
                trace.forEach{point->val here=pos(GeometryPoint(point.point.x,point.point.y));val w=(.75+point.point.pressure*7+point.point.tilt*2).toFloat().dp.toPx()
                    val last=prev;if(!point.newSegment&&last!=null)drawLine(p.olive,last,here,w,cap=StrokeCap.Round)else drawCircle(p.olive,w/2,here);prev=here}
            }
            if(active||trace.isEmpty()){
                val center=pos(if(active)calibration.target else GeometryPoint(.5,.5));val r=(minOf(paper.width,paper.height)*.135f).coerceIn(5.dp.toPx(),20.dp.toPx())
                listOf(.38f,.7f,1f).forEach{drawCircle(p.olive,r*it,center,style=Stroke(1.dp.toPx()))}
                drawLine(p.gold,center-Offset(r*1.3f,0f),center+Offset(r*1.3f,0f),1.dp.toPx())
                drawLine(p.gold,center-Offset(0f,r*1.3f),center+Offset(0f,r*1.3f),1.dp.toPx())
            }
        }
    }
    fun f(v:Double)="%.3f".format(java.util.Locale.ROOT,v)
    @Composable fun controls(suffix:String){
        AdvButton(p,m,if(active)"Target ${calibration.accepted.size+1} of 3 · Cancel"else"Calibrate Pen","advanced-stylus-calibrate"+suffix,::begin,Modifier.fillMaxWidth(),StudioGlyph.Select,chosen=active)
        AdvButton(p,m,"Reset Calibration","advanced-stylus-calibration-reset"+suffix,{if(update(settings.copy(offsetX=0.0,offsetY=0.0))){resetSession();receipt="Application offset reset."}},Modifier.fillMaxWidth(),StudioGlyph.Undo)
        AdvText("Offset ${f(settings.offsetX)}, ${f(settings.offsetY)} drawing px",p,m,16,Modifier.testTag("advanced-stylus-offset"+suffix),maxLines=2)
    }
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
        pad(Modifier.width(m.d(167,90f)).height(m.d(118,70f)),"advanced-stylus-calibration-target")
        Column(Modifier.weight(1f)){controls("")}
    }
    AdvButton(p,m,"Open larger pen test pad","advanced-stylus-probe-expand",{resetSession();trace=emptyList();expanded=true},Modifier.fillMaxWidth(),StudioGlyph.Zoom)
    @Composable fun readout(suffix:String){
        rawReport?.let{v->AdvText("Event pressure ${f(v.raw.pressure)} → ${f(v.point.pressure)} · tilt ${f(v.raw.tilt*90)}° → ${f(v.point.tilt*90)}° · $count samples ($historical historical)",
            p,m,16,Modifier.testTag("advanced-stylus-probe-readout"+suffix),muted=true,maxLines=5)}
        receipt?.let{AdvText(it,p,m,16,Modifier.testTag("advanced-stylus-probe-status"+suffix),muted=true,maxLines=4)}
    }
    readout("")
    if(expanded)AdvDialog(p,m,"Pen test and calibration","advanced-stylus-probe-expanded",{expanded=false;resetSession()}){
        AdvText("Use a real stylus on the outlined paper. Tests do not add ink to your drawing. Some devices report fixed axis defaults; this changes app coordinates, not hardware.",p,m,17,muted=true,maxLines=4)
        pad(Modifier.fillMaxWidth().height(m.d(310,145f)),"advanced-stylus-probe-large-pad");controls("-large");readout("-large")
    }
}
