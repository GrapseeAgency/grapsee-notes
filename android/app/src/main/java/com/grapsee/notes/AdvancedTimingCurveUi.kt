package com.grapsee.notes

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

internal val timingCurveSaver=listSaver<AdvancedTimingCurve,Double>(
    save={listOf(it.x1,it.y1,it.x2,it.y2)},
    restore={v->if(v.size!=4)null else AdvancedTimingCurve(v[0],v[1],v[2],v[3]).takeIf(AdvancedTimingCurve::isValid)}
)
private fun curveNumber(n:Double)="%.3f".format(java.util.Locale.ROOT,n)
internal fun curveDescription(c:AdvancedTimingCurve)=listOf(c.x1,c.y1,c.x2,c.y2).joinToString(", ",transform=::curveNumber)

@Composable internal fun AdvancedTimingCurveEditor(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,tag:String,
    curve:AdvancedTimingCurve,onDraft:(AdvancedTimingCurve)->Unit,readout:(Double)->String?={null}){
    var active by rememberSaveable{mutableIntStateOf(1)}
    var playhead by rememberSaveable{mutableDoubleStateOf(.5)}
    val current by rememberUpdatedState(curve);val currentHandle by rememberUpdatedState(active)
    val change by rememberUpdatedState(onDraft)
    val samples=remember(curve){List(81){i->curve.value(i/80.0)?:i/80.0}}
    AdvText("Horizontal is elapsed time; vertical is progress. Drag a handle, or enter its coordinates. The curve only takes effect when applied.",p,m,16,muted=true,maxLines=4)
    Canvas(Modifier.fillMaxWidth().height(m.d(238,114f)).advPanel(p,m.radius).testTag("$tag-graph")
        .semantics{contentDescription="Editable timing curve. Use the coordinate fields or drag either handle.";stateDescription=curveDescription(curve)}
        .pointerInput(tag){
            awaitEachGesture{
                val down=awaitFirstDown(requireUnconsumed=true)
                val space=TimingCurveSpace(size.width.toDouble(),size.height.toDouble(),13.dp.toPx().toDouble())
                val origin=current
                val h=space.hit(origin,down.position.x.toDouble(),down.position.y.toDouble(),22.dp.toPx().toDouble(),currentHandle)
                    ?:return@awaitEachGesture
                active=h;down.consume()
                var finished=false;var last=origin
                try{
                    while(true){
                        val event=awaitPointerEvent()
                        val contact=event.changes.firstOrNull{it.id==down.id}?:break
                        if(contact.isConsumed||event.changes.any{it.id!=down.id&&it.pressed})break
                        val delta=contact.position-down.position
                        val next=space.dragged(origin,h,delta.x.toDouble(),delta.y.toDouble())
                        if(next!=last){change(next);last=next}
                        contact.consume()
                        if(!contact.pressed){finished=true;break}
                    }
                }finally{if(!finished)change(origin)}
            }
        }){
        val s=TimingCurveSpace(size.width.toDouble(),size.height.toDouble(),13.dp.toPx().toDouble())
        fun pos(x:Double,y:Double)=Offset(s.px(x).toFloat(),s.py(y).toFloat())
        for(i in 0..4){val t=i*.25;drawLine(p.edge,pos(t,0.0),pos(t,1.0),1.dp.toPx());drawLine(p.edge,pos(0.0,t),pos(1.0,t),1.dp.toPx())}
        val a=pos(curve.x1,curve.y1);val b=pos(curve.x2,curve.y2)
        drawLine(p.gold,pos(0.0,0.0),a,1.5.dp.toPx());drawLine(p.gold,pos(1.0,1.0),b,1.5.dp.toPx())
        val path=Path();samples.forEachIndexed{i,y->val v=pos(i/80.0,y);if(i==0)path.moveTo(v.x,v.y)else path.lineTo(v.x,v.y)}
        drawPath(path,p.olive,style=Stroke(2.5.dp.toPx()))
        listOf(a,b).forEachIndexed{i,v->drawCircle(p.panel,7.dp.toPx(),v);drawCircle(if(i+1==active)p.gold else p.ink,7.dp.toPx(),v,style=Stroke(if(i+1==active)3.dp.toPx() else 2.dp.toPx()))}
        val probe=pos(playhead,curve.value(playhead)?:playhead)
        drawLine(p.soft.copy(alpha=.6f),pos(playhead,0.0),probe,1.dp.toPx());drawCircle(p.ink,3.dp.toPx(),probe)
    }
    AdvTabs(p,m,listOf(AdvTab("1","Start handle"),AdvTab("2","End handle")),active.toString(),"$tag-handle",{active=it.toInt()},Modifier.fillMaxWidth())
    val first=active==1;val x=if(first)curve.x1 else curve.x2;val y=if(first)curve.y1 else curve.y2
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvNumber(p,m,x,if(first)0.0..curve.x2 else curve.x1..1.0,"Time X","$tag-x",{change(if(first)curve.copy(x1=it)else curve.copy(x2=it))},Modifier.weight(1f),formatter=::curveNumber)
        AdvNumber(p,m,y,if(first)0.0..curve.y2 else curve.y1..1.0,"Progress Y","$tag-y",{change(if(first)curve.copy(y1=it)else curve.copy(y2=it))},Modifier.weight(1f),formatter=::curveNumber)
    }
    AdvSlider(p,m,"Preview time","$tag-sample",playhead,0.0..1.0,{playhead=it},format={"${(it*100).roundToInt()}%"})
    AdvText("At ${(playhead*100).roundToInt()}% time: ${curveNumber((curve.value(playhead)?:playhead)*100)}% progress"+(readout(playhead)?.let{" · $it"}?:""),p,m,16,Modifier.testTag("$tag-output"),strong=true,maxLines=4)
}
