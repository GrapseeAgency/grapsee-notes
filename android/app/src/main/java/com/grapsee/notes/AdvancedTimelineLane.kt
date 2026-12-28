package com.grapsee.notes

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import kotlin.math.abs
import kotlin.math.roundToInt

/** A gesture captures the source key (not just a playhead time). Dragged keys are
 * ghosts until Up; parent scroll, second pointer, route change and system Cancel
 * never write the timeline. updatedState avoids disposing a pointer on each paint. */
@Composable internal fun AnimationTrackLane(
    p:AdvancedStudioPalette,m:AdvancedStudioMeasure,track:AdvancedAnimationTrack,durationMs:Int,time:Int,
    chosen:Boolean,selection:Set<AdvancedTimelineKeyRef>,drag:TimelineDrag?,
    onTap:(AdvancedTimelineKeyRef?,Int)->Unit,onStart:(AdvancedTimelineKeyRef)->Unit,onDelta:(Int)->Unit,onFinish:(Boolean)->Unit,
    modifier:Modifier=Modifier
){
    val tap by rememberUpdatedState(onTap);val start by rememberUpdatedState(onStart)
    val update by rememberUpdatedState(onDelta);val finish by rememberUpdatedState(onFinish)
    val liveTrack by rememberUpdatedState(track)
    val selected=selection.count{it.trackId==track.id}
    Canvas(modifier.advPanel(p,m.d(8,4f),chosen).testTag("advanced-animation-track-lane-${track.id}")
        .semantics{
            contentDescription=geometryLabel(track.channel)+" keyframes"
            stateDescription="${track.keyframes.size} keys · $selected selected"+if(track.keyframes.size<=8)" · "+track.keyframes.joinToString{ "${it.timeMs} ms" }else ""
            customActions=listOf(CustomAccessibilityAction("Select previous key"){
                track.keyframes.lastOrNull{it.timeMs<time}?.let{tap(AdvancedTimelineKeyRef(track.id,it.timeMs),it.timeMs);true}?:false
            },CustomAccessibilityAction("Select next key"){
                track.keyframes.firstOrNull{it.timeMs>time}?.let{tap(AdvancedTimelineKeyRef(track.id,it.timeMs),it.timeMs);true}?:false
            })
        }.pointerInput(track.id,durationMs){
            awaitEachGesture{
                val first=awaitFirstDown(requireUnconsumed=true)
                val width=size.width.coerceAtLeast(1)
                fun at(x:Float)=(x/width*durationMs).roundToInt().coerceIn(0,durationMs)
                val ref=AdvancedTimelineEditing.nearest(liveTrack,at(first.position.x),(12.dp.toPx()/width*durationMs).roundToInt().coerceAtLeast(1))
                var started=false;var released=false
                try{
                    while(true){
                        val event=awaitPointerEvent();val c=event.changes.firstOrNull{it.id==first.id}?:break
                        if(c.isConsumed||event.changes.any{it.id!=first.id&&it.pressed})break
                        val dx=c.position.x-first.position.x;val dy=c.position.y-first.position.y
                        if(!started&&abs(dy)>viewConfiguration.touchSlop&&abs(dy)>abs(dx))break
                        if(!started&&abs(dx)>viewConfiguration.touchSlop){
                            if(ref==null)break
                            started=true;start(ref)
                        }
                        if(started){update((dx/width*durationMs).roundToInt());c.consume()}
                        if(!c.pressed){
                            if(started){released=true;finish(true)}else{c.consume();tap(ref,ref?.timeMs?:at(c.position.x))}
                            break
                        }
                    }
                }finally{if(started&&!released)finish(false)}
            }
        }){
        for(i in 0..8){val x=size.width*i/8;drawLine(p.edge.copy(alpha=.55f),Offset(x,0f),Offset(x,size.height),.6.dp.toPx())}
        drawLine(p.soft.copy(alpha=.45f),Offset(0f,size.height/2),Offset(size.width,size.height/2),1.dp.toPx())
        track.keyframes.forEach{k->
            val ref=AdvancedTimelineKeyRef(track.id,k.timeMs)
            val selectedHere=ref in selection;val moving=drag!=null&&ref in drag.selection
            fun diamond(ms:Int,r:Float):Path{
                val x=ms.toFloat()/durationMs*size.width;val y=size.height*.5f
                return Path().apply{moveTo(x,y-r);lineTo(x+r,y);lineTo(x,y+r);lineTo(x-r,y);close()}
            }
            val r=(if(selectedHere)5.6.dp else 4.5.dp).toPx()
            drawPath(diamond(k.timeMs,r),if(moving)p.olive.copy(alpha=.35f)else if(selectedHere)p.gold else p.olive)
            if(moving){val t=k.timeMs+drag!!.delta;if(t in 0..durationMs){drawPath(diamond(t,r),p.gold);drawPath(diamond(t,r),p.edge,style=Stroke(1.dp.toPx()))}}
        }
        val x=time.toFloat()/durationMs*size.width;drawLine(p.gold.copy(alpha=.85f),Offset(x,0f),Offset(x,size.height),1.2.dp.toPx())
    }
}
