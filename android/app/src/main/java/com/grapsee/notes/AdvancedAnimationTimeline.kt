package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.*

private fun animId()=UUID.randomUUID().toString()
private fun animIDValid(id:String)=id.matches(Regex("[A-Za-z0-9._-]{1,120}"))
private fun animNameValid(name:String)=name.isNotBlank()&&name.toByteArray(Charsets.UTF_8).size<=240
private fun animFinite(v:Double,lo:Double,hi:Double)=v.isFinite()&&v in lo..hi

/** Translation is relative to document size; rotation is explicit turns, never shortest-angle. */
enum class AdvancedAnimationChannel(val id:String,val minimum:Double,val maximum:Double,val neutral:Double){
    TranslationX("translation-x",-3.0,3.0,0.0),TranslationY("translation-y",-3.0,3.0,0.0),
    ScaleX("scale-x",.01,16.0,1.0),ScaleY("scale-y",.01,16.0,1.0),
    Rotation("rotation",-3600.0,3600.0,0.0),Opacity("opacity",0.0,1.0,1.0);
    companion object{fun fromId(id:String)=entries.firstOrNull{it.id==id}}
}
/** Monotonic custom timing curve. Time and progress controls are normalized, without overshoot. */
data class AdvancedTimingCurve(val x1:Double,val y1:Double,val x2:Double,val y2:Double){
    companion object{val easeInOut=AdvancedTimingCurve(.42,0.0,.58,1.0)}
    fun isValid()=listOf(x1,y1,x2,y2).all{animFinite(it,0.0,1.0)}&&x1<=x2&&y1<=y2
    private fun component(t:Double,a:Double,b:Double):Double{val q=1-t;return 3*q*q*t*a+3*q*t*t*b+t*t*t}
    fun value(fraction:Double):Double?{
        if(!isValid()||!fraction.isFinite())return null
        val f=fraction.coerceIn(0.0,1.0);if(f==0.0||f==1.0)return f
        var lo=0.0;var hi=1.0
        repeat(42){val mid=(lo+hi)*.5;if(component(mid,x1,x2)<f)lo=mid else hi=mid}
        return component((lo+hi)*.5,y1,y2).coerceIn(0.0,1.0)
    }
}
object AdvancedAnimationEasing{
    val ids=listOf("linear","ease-in","ease-out","ease-in-out","hold")
    val editableIds=ids+"custom"
    fun isValid(id:String,curve:AdvancedTimingCurve?)=if(id=="custom")curve?.isValid()==true else id in ids&&curve==null
    private fun bezier(t:Double,p1:Double,p2:Double):Double{val q=1-t;return 3*q*q*t*p1+3*q*t*t*p2+t*t*t}
    fun value(id:String,fraction:Double,curve:AdvancedTimingCurve?=null):Double?{
        if(!isValid(id,curve)||!fraction.isFinite())return null
        if(id=="custom")return curve?.value(fraction)
        val x=fraction.coerceIn(0.0,1.0);if(x==0.0||x==1.0||id=="linear")return x;if(id=="hold")return 0.0
        val (x1,x2)=when(id){"ease-in"->.42 to 1.0;"ease-out"->0.0 to .58;else->.42 to .58}
        var lo=0.0;var hi=1.0;repeat(36){val m=(lo+hi)*.5;if(bezier(m,x1,x2)<x)lo=m else hi=m}
        return bezier((lo+hi)*.5,0.0,1.0).coerceIn(0.0,1.0)
    }
}
data class AdvancedAnimationKeyframe(val timeMs:Int,val value:Double,val easing:String="linear",val timingCurve:AdvancedTimingCurve?=null)
data class AdvancedAnimationTrack(val id:String=animId(),val targetId:String,val targetKind:String,val channel:String,val keyframes:List<AdvancedAnimationKeyframe>){
    fun isValid(durationMs:Int):Boolean{
        val c=AdvancedAnimationChannel.fromId(channel)?:return false
        return animIDValid(id)&&animIDValid(targetId)&&targetKind in setOf("object","layer")&&keyframes.size in 1..512&&
            keyframes.zipWithNext().all{(a,b)->a.timeMs<b.timeMs}&&keyframes.all{it.timeMs in 0..durationMs&&animFinite(it.value,c.minimum,c.maximum)&&AdvancedAnimationEasing.isValid(it.easing,it.timingCurve)}
    }
    fun valueAt(timeMs:Int):Double{
        val a0=keyframes.firstOrNull()?:return AdvancedAnimationChannel.fromId(channel)?.neutral?:0.0
        if(timeMs<=a0.timeMs)return a0.value;if(timeMs>=keyframes.last().timeMs)return keyframes.last().value
        val i=keyframes.indexOfFirst{it.timeMs>=timeMs}.coerceAtLeast(1);val a=keyframes[i-1];val b=keyframes[i]
        if(timeMs==b.timeMs)return b.value
        val f=(timeMs-a.timeMs).toDouble()/(b.timeMs-a.timeMs);return a.value+(b.value-a.value)*(AdvancedAnimationEasing.value(a.easing,f,a.timingCurve)?:f)
    }
}
data class AdvancedMotionPoint(val x:Double,val y:Double){fun isValid()=animFinite(x,-3.0,3.0)&&animFinite(y,-3.0,3.0);fun distance(p:AdvancedMotionPoint)=hypot(x-p.x,y-p.y)}
data class AdvancedMotionSegment(val start:AdvancedMotionPoint,val control1:AdvancedMotionPoint,val control2:AdvancedMotionPoint,val end:AdvancedMotionPoint){
    fun isValid()=listOf(start,control1,control2,end).all{it.isValid()}&&start.distance(control1)+control1.distance(control2)+control2.distance(end)>.000001
    fun pointAt(t:Double):AdvancedMotionPoint{val u=t.coerceIn(0.0,1.0);val q=1-u
        fun p(a:Double,b:Double,c:Double,d:Double)=q*q*q*a+3*q*q*u*b+3*q*u*u*c+u*u*u*d
        return AdvancedMotionPoint(p(start.x,control1.x,control2.x,end.x),p(start.y,control1.y,control2.y,end.y))}
}
data class AdvancedMotionPath(val id:String=animId(),val targetId:String,val targetKind:String,val startMs:Int,val endMs:Int,
    val easing:String="linear",val segments:List<AdvancedMotionSegment>,val timingCurve:AdvancedTimingCurve?=null){
    fun isValid(durationMs:Int)=animIDValid(id)&&animIDValid(targetId)&&targetKind in setOf("object","layer")&&
        startMs in 0 until durationMs&&endMs in startMs+1..durationMs&&AdvancedAnimationEasing.isValid(easing,timingCurve)&&segments.size in 1..32&&
        segments.all{it.isValid()}&&segments.zipWithNext().all{(a,b)->a.end.distance(b.start)<.000001}
    fun pointAt(timeMs:Int):AdvancedMotionPoint{
        if(segments.isEmpty())return AdvancedMotionPoint(0.0,0.0)
        if(timeMs<=startMs)return segments.first().start;if(timeMs>=endMs)return segments.last().end
        val f=AdvancedAnimationEasing.value(easing,(timeMs-startMs).toDouble()/(endMs-startMs),timingCurve)?:0.0
        data class Sample(val i:Int,val t:Double,val p:AdvancedMotionPoint,val length:Double)
        var previous=segments.first().start;var length=0.0;val list=mutableListOf(Sample(0,0.0,previous,0.0))
        for(i in segments.indices)for(step in 1..32){val t=step/32.0;val p=segments[i].pointAt(t);length+=previous.distance(p);list+=Sample(i,t,p,length);previous=p}
        val j=list.indexOfFirst{it.length>=f*length}.let{if(it<1)1 else it};val a=list[j-1];val b=list[j]
        val q=if(b.length>a.length)(f*length-a.length)/(b.length-a.length)else 0.0
        return segments[b.i].pointAt(if(a.i==b.i)a.t+(b.t-a.t)*q else b.t*q)
    }
}
data class AdvancedFrameClip(val frameId:String,val startMs:Int,val durationMs:Int){
    fun isValid(sceneDuration:Int)=animIDValid(frameId)&&startMs>=0&&durationMs>=1&&startMs.toLong()+durationMs<=sceneDuration
}
data class AdvancedAnimationScene(val id:String=animId(),val name:String,val durationMs:Int,val clips:List<AdvancedFrameClip>,
    val tracks:List<AdvancedAnimationTrack> = emptyList(),val motionPaths:List<AdvancedMotionPath> = emptyList()){
    fun isValid():Boolean=animIDValid(id)&&animNameValid(name)&&durationMs in 40..120000&&clips.size in 1..120&&
        clips.first().startMs==0&&clips.all{it.isValid(durationMs)}&&clips.zipWithNext().all{(a,b)->a.startMs+a.durationMs<=b.startMs}&&
        tracks.size<=256&&tracks.map{it.id}.distinct().size==tracks.size&&tracks.map{Triple(it.targetKind,it.targetId,it.channel)}.distinct().size==tracks.size&&
        tracks.all{it.isValid(durationMs)}&&tracks.sumOf{it.keyframes.size}<=8192&&motionPaths.size<=32&&motionPaths.map{it.id}.distinct().size==motionPaths.size&&
        motionPaths.map{it.targetKind to it.targetId}.distinct().size==motionPaths.size&&motionPaths.all{it.isValid(durationMs)}
    fun frameAt(timeMs:Int)=clips.lastOrNull{it.startMs<=timeMs.coerceIn(0,durationMs)}?.frameId?:clips.firstOrNull()?.frameId.orEmpty()
}
data class AdvancedEvaluatedMotion(val targetId:String,val targetKind:String,val translationX:Double=0.0,val translationY:Double=0.0,
    val scaleX:Double=1.0,val scaleY:Double=1.0,val rotation:Double=0.0,val opacity:Double=1.0)
data class AdvancedAnimationSample(val sceneId:String,val frameId:String,val timeMs:Int,val motions:List<AdvancedEvaluatedMotion>)
data class AdvancedOnionSample(val sample:AdvancedAnimationSample,val opacity:Double,val previous:Boolean)
data class AdvancedExportSample(val sceneId:String,val frameId:String,val sceneTimeMs:Int,val globalTimeMs:Int,val durationMs:Int)
data class AdvancedAnimationState(val scenes:List<AdvancedAnimationScene>,val activeSceneId:String,val fps:Int=24,val playheadMs:Int=0,
    val onionPrevious:Int=1,val onionNext:Int=1,val onionOpacity:Double=.4,
    val onionPreviousOpacity:Double?=null,val onionNextOpacity:Double?=null,val loopPlayback:Boolean?=null){
    val hasPaperAnimation get()=onionPreviousOpacity!=null||onionNextOpacity!=null||loopPlayback!=null
    companion object{
        val allowedFps=listOf(12,15,24,25,30,48,60)
        fun fromFrame(frameId:String,name:String="Scene 1",durationMs:Int=5000):AdvancedAnimationState?{
            val s=AdvancedAnimationScene(name=name.trim(),durationMs=durationMs,clips=listOf(AdvancedFrameClip(frameId,0,durationMs)))
            return AdvancedAnimationState(listOf(s),s.id).takeIf{it.isValid()}
        }
    }
    val activeScene get()=scenes.first{it.id==activeSceneId}
    fun isValid()=scenes.size in 1..16&&scenes.map{it.id}.distinct().size==scenes.size&&scenes.all{it.isValid()}&&scenes.sumOf{it.durationMs.toLong()}<=600000&&
        scenes.sumOf{s->s.tracks.sumOf{it.keyframes.size}}<=20000&&fps in allowedFps&&onionPrevious in 0..8&&onionNext in 0..8&&animFinite(onionOpacity,0.0,1.0)&&
        (onionPreviousOpacity==null||animFinite(onionPreviousOpacity,0.0,1.0))&&(onionNextOpacity==null||animFinite(onionNextOpacity,0.0,1.0))&&
        scenes.firstOrNull{it.id==activeSceneId}?.let{playheadMs in 0..it.durationMs}==true
    fun referencesExist(frameIds:Set<String>,objectIds:Set<String>,layerIds:Set<String>)=isValid()&&scenes.all{s->
        s.clips.all{it.frameId in frameIds}&&s.tracks.all{if(it.targetKind=="object")it.targetId in objectIds else it.targetId in layerIds}&&
            s.motionPaths.all{if(it.targetKind=="object")it.targetId in objectIds else it.targetId in layerIds}}
    private fun replacing(s:AdvancedAnimationScene)=copy(scenes=scenes.map{if(it.id==s.id)s else it},playheadMs=if(activeSceneId==s.id)playheadMs.coerceAtMost(s.durationMs)else playheadMs).takeIf{it.isValid()}
    fun addingScene(frameId:String,name:String,durationMs:Int=5000):AdvancedAnimationState?{
        val s=AdvancedAnimationScene(name=name.trim(),durationMs=durationMs,clips=listOf(AdvancedFrameClip(frameId,0,durationMs)))
        return copy(scenes=scenes+s,activeSceneId=s.id,playheadMs=0).takeIf{it.isValid()}}
    fun removingScene(id:String):AdvancedAnimationState?{
        if(scenes.size<=1||scenes.none{it.id==id})return null;val n=scenes.filterNot{it.id==id}
        return copy(scenes=n,activeSceneId=if(activeSceneId==id)n.first().id else activeSceneId,playheadMs=if(activeSceneId==id)0 else playheadMs).takeIf{it.isValid()}}
    fun selectingScene(id:String)=copy(activeSceneId=id,playheadMs=0).takeIf{it.isValid()}
    fun namingScene(id:String,name:String)=scenes.find{it.id==id}?.let{replacing(it.copy(name=name.trim()))}
    fun duration(id:String,durationMs:Int)=scenes.find{it.id==id}?.let{replacing(it.copy(durationMs=durationMs))}
    fun clips(id:String,clips:List<AdvancedFrameClip>)=scenes.find{it.id==id}?.let{replacing(it.copy(clips=clips))}
    fun reorderingScene(id:String,index:Int):AdvancedAnimationState?{if(index !in scenes.indices)return null;val s=scenes.find{it.id==id}?:return null
        return copy(scenes=scenes.filterNot{it.id==id}.toMutableList().apply{add(index,s)}).takeIf{it.isValid()}}
    fun settingFps(value:Int)=copy(fps=value).takeIf{it.isValid()}
    fun seeking(timeMs:Int)=copy(playheadMs=timeMs).takeIf{it.isValid()}
    fun settingOnion(previous:Int,next:Int,opacity:Double)=copy(onionPrevious=previous,onionNext=next,onionOpacity=opacity).takeIf{it.isValid()}
    fun settingOnionOpacities(previous:Double?,next:Double?)=copy(onionPreviousOpacity=previous,onionNextOpacity=next).takeIf{it.isValid()}
    fun settingLoopPlayback(enabled:Boolean?)=copy(loopPlayback=enabled).takeIf{it.isValid()}
    fun upsertingKeyframe(sceneId:String,targetId:String,targetKind:String,channel:String,timeMs:Int,value:Double,easing:String,timingCurve:AdvancedTimingCurve?=null):AdvancedAnimationState?{
        val s=scenes.find{it.id==sceneId}?:return null;val track=s.tracks.find{it.targetId==targetId&&it.targetKind==targetKind&&it.channel==channel}
        val k=AdvancedAnimationKeyframe(timeMs,value,easing,timingCurve)
        val t=track?.copy(keyframes=(track.keyframes.filterNot{it.timeMs==timeMs}+k).sortedBy{it.timeMs})?:AdvancedAnimationTrack(targetId=targetId,targetKind=targetKind,channel=channel,keyframes=listOf(k))
        return replacing(s.copy(tracks=if(track==null)s.tracks+t else s.tracks.map{if(it.id==t.id)t else it}))}
    fun removingKeyframe(sceneId:String,trackId:String,timeMs:Int):AdvancedAnimationState?{
        val s=scenes.find{it.id==sceneId}?:return null;val t=s.tracks.find{it.id==trackId}?:return null
        if(t.keyframes.none{it.timeMs==timeMs})return null;val k=t.keyframes.filterNot{it.timeMs==timeMs}
        return replacing(s.copy(tracks=if(k.isEmpty())s.tracks.filterNot{it.id==trackId}else s.tracks.map{if(it.id==trackId)t.copy(keyframes=k)else it}))}
    fun settingMotionPath(sceneId:String,path:AdvancedMotionPath)=scenes.find{it.id==sceneId}?.let{s->replacing(s.copy(motionPaths=s.motionPaths.filterNot{it.id==path.id||it.targetKind==path.targetKind&&it.targetId==path.targetId}+path))}
    fun removingMotionPath(sceneId:String,pathId:String)=scenes.find{it.id==sceneId&&it.motionPaths.any{p->p.id==pathId}}?.let{s->replacing(s.copy(motionPaths=s.motionPaths.filterNot{it.id==pathId}))}
    fun evaluate(sceneId:String,timeMs:Int):AdvancedAnimationSample?{
        val s=scenes.find{it.id==sceneId&&it.isValid()}?:return null;val time=timeMs.coerceIn(0,s.durationMs)
        val m=linkedMapOf<Pair<String,String>,AdvancedEvaluatedMotion>()
        for(t in s.tracks){val k=t.targetKind to t.targetId;val old=m[k]?:AdvancedEvaluatedMotion(t.targetId,t.targetKind);val v=t.valueAt(time)
            m[k]=when(AdvancedAnimationChannel.fromId(t.channel)){AdvancedAnimationChannel.TranslationX->old.copy(translationX=v);AdvancedAnimationChannel.TranslationY->old.copy(translationY=v);AdvancedAnimationChannel.ScaleX->old.copy(scaleX=v);AdvancedAnimationChannel.ScaleY->old.copy(scaleY=v);AdvancedAnimationChannel.Rotation->old.copy(rotation=v);AdvancedAnimationChannel.Opacity->old.copy(opacity=v);null->old}}
        for(p in s.motionPaths){val k=p.targetKind to p.targetId;val old=m[k]?:AdvancedEvaluatedMotion(p.targetId,p.targetKind);val q=p.pointAt(time);m[k]=old.copy(translationX=old.translationX+q.x,translationY=old.translationY+q.y)}
        return AdvancedAnimationSample(sceneId,s.frameAt(time),time,m.values.toList())}
    fun onionSamples():List<AdvancedOnionSample>{
        if(!isValid())return emptyList();val out=mutableListOf<AdvancedOnionSample>()
        for(i in onionPrevious downTo 1){val t=playheadMs-1000*i/fps;if(t>=0)evaluate(activeSceneId,t)?.let{out+=AdvancedOnionSample(it,(onionPreviousOpacity?:onionOpacity)/(i+1),true)}}
        for(i in onionNext downTo 1){val t=playheadMs+1000*i/fps;if(t<activeScene.durationMs)evaluate(activeSceneId,t)?.let{out+=AdvancedOnionSample(it,(onionNextOpacity?:onionOpacity)/(i+1),false)}}
        return out}
    /** Exact variable duration sample plan includes every short scene/clip boundary.
     * Fixed-rate video encoders must explicitly quantize to their timescale. */
    fun exportSamples(maxFrames:Int=7200):List<AdvancedExportSample>?{
        if(!isValid()||maxFrames !in 1..7200)return null
        val out=mutableListOf<AdvancedExportSample>();var global=0
        for(s in scenes){val n=(s.durationMs*fps+999)/1000
            val starts=((0 until n).map{it*1000/fps}+s.clips.map{it.startMs}).distinct().sorted()
            if(out.size+starts.size>maxFrames)return null
            for((i,t) in starts.withIndex())out+=AdvancedExportSample(s.id,s.frameAt(t),t,global+t,(starts.getOrNull(i+1)?:s.durationMs)-t)
            global+=s.durationMs}
        return out}
}
object AdvancedAnimationCodec{
    private fun obj(vararg p:Pair<String,Any?>)=JSONObject().apply{p.forEach{(k,v)->put(k,v)}}
    private fun pt(p:AdvancedMotionPoint)=obj("x" to p.x,"y" to p.y)
    private fun timing(c:AdvancedTimingCurve)=obj("x1" to c.x1,"y1" to c.y1,"x2" to c.x2,"y2" to c.y2)
    private fun key(k:AdvancedAnimationKeyframe)=obj("timeMs" to k.timeMs,"value" to k.value,"easing" to k.easing).apply{k.timingCurve?.let{put("timingCurve",timing(it))}}
    private fun track(t:AdvancedAnimationTrack)=obj("id" to t.id,"targetId" to t.targetId,"targetKind" to t.targetKind,"channel" to t.channel,"keyframes" to JSONArray(t.keyframes.map(::key)))
    private fun segment(s:AdvancedMotionSegment)=obj("start" to pt(s.start),"control1" to pt(s.control1),"control2" to pt(s.control2),"end" to pt(s.end))
    private fun path(p:AdvancedMotionPath)=obj("id" to p.id,"targetId" to p.targetId,"targetKind" to p.targetKind,"startMs" to p.startMs,"endMs" to p.endMs,"easing" to p.easing,"segments" to JSONArray(p.segments.map(::segment))).apply{p.timingCurve?.let{put("timingCurve",timing(it))}}
    private fun clip(c:AdvancedFrameClip)=obj("frameId" to c.frameId,"startMs" to c.startMs,"durationMs" to c.durationMs)
    private fun scene(s:AdvancedAnimationScene)=obj("id" to s.id,"name" to s.name,"durationMs" to s.durationMs,"clips" to JSONArray(s.clips.map(::clip)),"tracks" to JSONArray(s.tracks.map(::track)),"motionPaths" to JSONArray(s.motionPaths.map(::path)))
    fun encode(s:AdvancedAnimationState):JSONObject{require(s.isValid());return obj("scenes" to JSONArray(s.scenes.map(::scene)),"activeSceneId" to s.activeSceneId,"fps" to s.fps,"playheadMs" to s.playheadMs,"onionPrevious" to s.onionPrevious,"onionNext" to s.onionNext,"onionOpacity" to s.onionOpacity).apply{
        s.onionPreviousOpacity?.let{put("onionPreviousOpacity",it)};s.onionNextOpacity?.let{put("onionNextOpacity",it)};s.loopPlayback?.let{put("loopPlayback",it)}
    }}
    private fun <T> list(o:JSONObject,k:String,max:Int,fn:(JSONObject)->T):List<T>{val a=o.getJSONArray(k);require(a.length()<=max);return (0 until a.length()).map{fn(a.getJSONObject(it))}}
    private fun number(o:JSONObject,k:String):Double{val v=o.get(k);require(v is Number);return v.toDouble().also{require(it.isFinite())}}
    private fun integer(o:JSONObject,k:String):Int{val n=number(o,k);require(n>=Int.MIN_VALUE&&n<=Int.MAX_VALUE&&n==n.toInt().toDouble());return n.toInt()}
    private fun point(o:JSONObject)=AdvancedMotionPoint(number(o,"x"),number(o,"y"))
    private fun readTiming(o:JSONObject):AdvancedTimingCurve?{
        if(o.isNull("timingCurve"))return null
        val c=o.getJSONObject("timingCurve");require(c.keys().asSequence().toSet()==setOf("x1","y1","x2","y2")){"Invalid custom timing curve."}
        return AdvancedTimingCurve(number(c,"x1"),number(c,"y1"),number(c,"x2"),number(c,"y2")).also{require(it.isValid())}
    }
    private fun readSegment(o:JSONObject)=AdvancedMotionSegment(point(o.getJSONObject("start")),point(o.getJSONObject("control1")),point(o.getJSONObject("control2")),point(o.getJSONObject("end")))
    private fun readPath(o:JSONObject)=AdvancedMotionPath(o.getString("id"),o.getString("targetId"),o.getString("targetKind"),integer(o,"startMs"),integer(o,"endMs"),o.getString("easing"),list(o,"segments",32,::readSegment),readTiming(o))
    private fun readKey(o:JSONObject)=AdvancedAnimationKeyframe(integer(o,"timeMs"),number(o,"value"),o.getString("easing"),readTiming(o))
    private fun readTrack(o:JSONObject)=AdvancedAnimationTrack(o.getString("id"),o.getString("targetId"),o.getString("targetKind"),o.getString("channel"),list(o,"keyframes",512,::readKey))
    private fun readClip(o:JSONObject)=AdvancedFrameClip(o.getString("frameId"),integer(o,"startMs"),integer(o,"durationMs"))
    private fun readScene(o:JSONObject)=AdvancedAnimationScene(o.getString("id"),o.getString("name"),integer(o,"durationMs"),list(o,"clips",120,::readClip),list(o,"tracks",256,::readTrack),list(o,"motionPaths",32,::readPath))
    fun decode(o:JSONObject)=AdvancedAnimationState(list(o,"scenes",16,::readScene),o.getString("activeSceneId"),integer(o,"fps"),integer(o,"playheadMs"),integer(o,"onionPrevious"),integer(o,"onionNext"),number(o,"onionOpacity"),
        if(o.isNull("onionPreviousOpacity"))null else number(o,"onionPreviousOpacity"),
        if(o.isNull("onionNextOpacity"))null else number(o,"onionNextOpacity"),
        if(o.isNull("loopPlayback"))null else (o.get("loopPlayback") as? Boolean?:error("Invalid playback loop"))).also{require(it.isValid())}
}

/** An actual editable key, independent of the playhead. Selection lives in the
 * workspace; operations return one whole immutable, validated timeline for one Undo. */
data class AdvancedTimelineKeyRef(val trackId:String,val timeMs:Int)
data class AdvancedTimelineClipboardEntry(val targetId:String,val targetKind:String,val channel:String,val offsetMs:Int,val value:Double,val easing:String,val timingCurve:AdvancedTimingCurve?=null)
data class AdvancedTimelineClipboard(val entries:List<AdvancedTimelineClipboardEntry>)
data class AdvancedTimelineEdit(val state:AdvancedAnimationState,val selection:Set<AdvancedTimelineKeyRef>)
object AdvancedTimelineEditing{
    const val maximumSelection=512
    private fun scene(state:AdvancedAnimationState,sceneId:String):AdvancedAnimationScene{
        require(state.isValid()){ "The original timeline is invalid." }
        return state.scenes.firstOrNull{it.id==sceneId}?:error("The selected scene no longer exists.")
    }
    private data class Picked(val track:AdvancedAnimationTrack,val key:AdvancedAnimationKeyframe)
    private fun picked(scene:AdvancedAnimationScene,selection:Set<AdvancedTimelineKeyRef>):List<Picked>{
        require(selection.size in 1..maximumSelection){"Select 1–$maximumSelection actual keyframes."}
        val selected=scene.tracks.flatMap{track->track.keyframes.mapNotNull{key->if(AdvancedTimelineKeyRef(track.id,key.timeMs) in selection)Picked(track,key)else null}}
        require(selected.size==selection.size){"A selected keyframe no longer exists. Select it again."};return selected
    }
    private fun updated(state:AdvancedAnimationState,scene:AdvancedAnimationScene,tracks:List<AdvancedAnimationTrack>,selection:Set<AdvancedTimelineKeyRef>):AdvancedTimelineEdit{
        val result=state.copy(scenes=state.scenes.map{if(it.id==scene.id)scene.copy(tracks=tracks)else it})
        require(result.isValid()){ "The timeline edit exceeds its scene or track limits." };return AdvancedTimelineEdit(result,selection)
    }
    fun nearest(track:AdvancedAnimationTrack,timeMs:Int,toleranceMs:Int):AdvancedTimelineKeyRef?{
        if(toleranceMs<0)return null
        val k=track.keyframes.minWithOrNull(compareBy<AdvancedAnimationKeyframe>{kotlin.math.abs(it.timeMs.toLong()-timeMs)}.thenBy{it.timeMs})?:return null
        return if(kotlin.math.abs(k.timeMs.toLong()-timeMs)<=toleranceMs)AdvancedTimelineKeyRef(track.id,k.timeMs)else null
    }
    fun range(state:AdvancedAnimationState,sceneId:String,trackIds:Set<String>,startMs:Int,endMs:Int):Set<AdvancedTimelineKeyRef>{
        val s=scene(state,sceneId);require(startMs in 0..s.durationMs&&endMs in startMs..s.durationMs&&trackIds.isNotEmpty()&&s.tracks.map{it.id}.toSet().containsAll(trackIds)){"Choose an existing track and valid time range."}
        val result=s.tracks.filter{it.id in trackIds}.flatMap{t->t.keyframes.filter{it.timeMs in startMs..endMs}.map{AdvancedTimelineKeyRef(t.id,it.timeMs)}}.toSet()
        require(result.size<=maximumSelection){"Select at most $maximumSelection keys at once."};return result
    }
    fun copy(state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>):AdvancedTimelineClipboard{
        val values=picked(scene(state,sceneId),selection);val start=values.minOf{it.key.timeMs}
        return AdvancedTimelineClipboard(values.map{AdvancedTimelineClipboardEntry(it.track.targetId,it.track.targetKind,it.track.channel,it.key.timeMs-start,it.key.value,it.key.easing,it.key.timingCurve)})
    }
    /** Apply the actual outgoing interpolation to selected real keys without changing their times or values. */
    fun setInterpolation(state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>,easing:String,curve:AdvancedTimingCurve?=null):AdvancedTimelineEdit{
        val s=scene(state,sceneId);picked(s,selection);require(AdvancedAnimationEasing.isValid(easing,curve)){"Choose a valid monotonic timing curve."}
        val tracks=s.tracks.map{t->t.copy(keyframes=t.keyframes.map{k->if(AdvancedTimelineKeyRef(t.id,k.timeMs) in selection)k.copy(easing=easing,timingCurve=curve)else k})}
        return updated(state,s,tracks,selection)
    }
    fun remove(state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>):AdvancedTimelineEdit{
        val s=scene(state,sceneId);picked(s,selection)
        val tracks=s.tracks.mapNotNull{track->val keys=track.keyframes.filterNot{AdvancedTimelineKeyRef(track.id,it.timeMs) in selection};if(keys.isEmpty())null else track.copy(keyframes=keys)}
        return updated(state,s,tracks,emptySet())
    }
    fun move(state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>,deltaMs:Int,replaceExisting:Boolean=false):AdvancedTimelineEdit=
        transform(state,sceneId,selection,replaceExisting){time->time.toLong()+deltaMs.toLong()}
    fun scale(state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>,anchorMs:Int,factor:Double,replaceExisting:Boolean=false):AdvancedTimelineEdit{
        val s=scene(state,sceneId);require(anchorMs in 0..s.durationMs&&factor.isFinite()&&factor in .1..10.0){"Choose a valid anchor and retime factor 0.1–10."}
        return transform(state,sceneId,selection,replaceExisting){time->kotlin.math.floor(anchorMs+(time-anchorMs)*factor+.5).toLong()}
    }
    private fun transform(state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>,replaceExisting:Boolean,convert:(Int)->Long):AdvancedTimelineEdit{
        val s=scene(state,sceneId);val chosen=picked(s,selection);val byTrack=chosen.groupBy{it.track.id};val resultSelection=LinkedHashSet<AdvancedTimelineKeyRef>()
        val tracks=s.tracks.map{t->val items=byTrack[t.id]?:return@map t
            val retained=t.keyframes.filterNot{AdvancedTimelineKeyRef(t.id,it.timeMs) in selection}.associateBy{it.timeMs}.toMutableMap();val moved=HashSet<Int>()
            for(v in items){val raw=convert(v.key.timeMs);require(raw in 0..s.durationMs.toLong()){ "Cannot move a keyframe outside the scene." };val at=raw.toInt()
                require(moved.add(at)){"The retime collapses two selected keyframes to the same time."}
                require(replaceExisting||at !in retained){"A keyframe already exists at that destination; nothing was changed."}
                retained[at]=v.key.copy(timeMs=at);resultSelection+=AdvancedTimelineKeyRef(t.id,at)}
            t.copy(keyframes=retained.values.sortedBy{it.timeMs})}
        return updated(state,s,tracks,resultSelection)
    }
    /** Same channel and target by default. Explicit retargeting is allowed only
     * for a clipboard from one source target, and keeps all original channels. */
    fun paste(state:AdvancedAnimationState,sceneId:String,clipboard:AdvancedTimelineClipboard,atMs:Int,replaceExisting:Boolean=false,targetId:String?=null,targetKind:String?=null):AdvancedTimelineEdit{
        val s=scene(state,sceneId);require(clipboard.entries.size in 1..maximumSelection&&atMs in 0..s.durationMs){"Clipboard is empty, too large, or outside the scene."}
        require((targetId==null)==(targetKind==null)){"Choose both an actual target and its kind."}
        if(targetId!=null){require(animIDValid(targetId)&&targetKind in setOf("object","layer")&&clipboard.entries.map{it.targetId to it.targetKind}.distinct().size==1){"Retarget only a clipboard copied from one actual source target."}}
        data class Destination(val id:String,val kind:String,val channel:String)
        val grouped=clipboard.entries.groupBy{Destination(targetId?:it.targetId,targetKind?:it.targetKind,it.channel)}
        val tracks=s.tracks.toMutableList();val selected=LinkedHashSet<AdvancedTimelineKeyRef>()
        for((dest,items) in grouped){val channel=AdvancedAnimationChannel.fromId(dest.channel)?:error("Invalid clipboard channel.");require(animIDValid(dest.id)&&dest.kind in setOf("object","layer"))
            val index=tracks.indexOfFirst{it.targetId==dest.id&&it.targetKind==dest.kind&&it.channel==dest.channel}
            val track=tracks.getOrNull(index)?:AdvancedAnimationTrack(targetId=dest.id,targetKind=dest.kind,channel=dest.channel,keyframes=emptyList())
            val keys=track.keyframes.associateBy{it.timeMs}.toMutableMap();val pasted=HashSet<Int>()
            for(v in items){val raw=atMs.toLong()+v.offsetMs.toLong();require(v.offsetMs>=0&&raw in 0..s.durationMs.toLong()&&animFinite(v.value,channel.minimum,channel.maximum)&&AdvancedAnimationEasing.isValid(v.easing,v.timingCurve)){"Clipboard contains an invalid or out-of-scene key."};val at=raw.toInt()
                require(pasted.add(at)){"Clipboard contains duplicate destination keys."};require(replaceExisting||at !in keys){"A keyframe already exists at that destination; nothing was changed."}
                keys[at]=AdvancedAnimationKeyframe(at,v.value,v.easing,v.timingCurve);selected+=AdvancedTimelineKeyRef(track.id,at)}
            val next=track.copy(keyframes=keys.values.sortedBy{it.timeMs});if(index>=0)tracks[index]=next else tracks+=next}
        return updated(state,s,tracks,selected)
    }
}
