package com.grapsee.notes

import kotlin.math.hypot
import kotlin.math.min

/** Geometry shared by hit testing and painting. Preserve the contact offset
 * when picking within touch slop; coincident controls follow the chosen handle. */
internal data class TimingCurveSpace(val width:Double,val height:Double,val padding:Double){
    val inset=min(padding,min(width,height)*.24).coerceAtLeast(0.0)
    private val innerWidth=(width-2*inset).coerceAtLeast(1.0)
    private val innerHeight=(height-2*inset).coerceAtLeast(1.0)
    fun px(t:Double)=inset+t*innerWidth
    fun py(v:Double)=height-inset-v*innerHeight
    fun hit(c:AdvancedTimingCurve,x:Double,y:Double,slop:Double,preferred:Int):Int?{
        val a=hypot(px(c.x1)-x,py(c.y1)-y);val b=hypot(px(c.x2)-x,py(c.y2)-y)
        return when{min(a,b)>slop->null;kotlin.math.abs(a-b)<.01->preferred.coerceIn(1,2);a<b->1;else->2}
    }
    fun dragged(c:AdvancedTimingCurve,handle:Int,dx:Double,dy:Double):AdvancedTimingCurve{
        if(!dx.isFinite()||!dy.isFinite())return c
        return if(handle==1)c.copy(x1=(c.x1+dx/innerWidth).coerceIn(0.0,c.x2),y1=(c.y1-dy/innerHeight).coerceIn(0.0,c.y2))
        else c.copy(x2=(c.x2+dx/innerWidth).coerceIn(c.x1,1.0),y2=(c.y2-dy/innerHeight).coerceIn(c.y1,1.0))
    }
}

internal data class TimingCurveRequest(val document:DrawingDocument,val state:AdvancedAnimationState,val sceneId:String,
    val selection:Set<AdvancedTimelineKeyRef>,val initialId:String,val initialCurve:AdvancedTimingCurve){
    /** If there is no selected key this is only a draft for a future key. */
    fun edit(current:DrawingDocument,easing:String,curve:AdvancedTimingCurve?):AdvancedTimelineEdit?{
        require(current===document){"Artwork changed. Close and reopen the curve editor; nothing was applied."}
        require(AdvancedAnimationEasing.isValid(easing,curve)){"Choose a valid timing curve."}
        return if(selection.isEmpty())null else AdvancedTimelineEditing.setInterpolation(state,sceneId,selection,easing,curve)
    }
    fun segment():Pair<AdvancedAnimationTrack,Int>?{
        val scene=state.scenes.find{it.id==sceneId}?:return null
        for(track in scene.tracks)for(i in 0 until track.keyframes.lastIndex){
            if(AdvancedTimelineKeyRef(track.id,track.keyframes[i].timeMs) in selection)return track to i
        }
        return null
    }
}
