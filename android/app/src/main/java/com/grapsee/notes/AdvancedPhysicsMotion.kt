package com.grapsee.notes

import kotlin.math.*

/** One-dimensional creative motion. Position is relative to the document's
 * selected width/height; velocity is that distance per second, acceleration
 * per second squared. Spring frequency is Hz and damping is a ratio. */
data class AdvancedPhysicsMotionSettings(
    val kind:String="gravity-bounce",val startValue:Double=0.0,val destination:Double=.6,
    val initialVelocity:Double=0.0,val gravity:Double=.8,val restitution:Double=.65,
    val frequencyHz:Double=1.5,val dampingRatio:Double=.28,val sampleHz:Int=60
){
    fun isValid()=kind in setOf("gravity-bounce","damped-spring")&&startValue.isFinite()&&startValue in -3.0..3.0&&
        destination.isFinite()&&destination in -3.0..3.0&&initialVelocity.isFinite()&&initialVelocity in -6.0..6.0&&
        gravity.isFinite()&&gravity in .01..20.0&&restitution.isFinite()&&restitution in 0.0..0.95&&
        frequencyHz.isFinite()&&frequencyHz in .1..6.0&&dampingRatio.isFinite()&&dampingRatio in 0.0..3.0&&
        sampleHz in AdvancedAnimationState.allowedFps&&(kind!="gravity-bounce"||startValue<=destination)
}

/** Animates actual editable translation tracks; no hidden simulated artwork.
 * Closed-form ballistic and damped oscillator solutions are baked at exact
 * integer-millisecond sample times. Adaptive subdivision refines linear
 * interpolation; collision/apex/extrema times get explicit adjacent keys. */
object AdvancedPhysicsMotion{
    const val MAX_KEYS=512
    private const val MAX_ERROR=.001
    private data class Trajectory(val value:(Double)->Double,val events:List<Double>)
    private data class Ballistic(val t:Double,val p:Double,val v:Double,val g:Double){fun position(at:Double):Double{val dt=max(0.0,at-t);return p+v*dt+.5*g*dt*dt}}

    private fun ballistic(s:AdvancedPhysicsMotionSettings,duration:Double):Trajectory{
        val floor=s.destination;val g=s.gravity;val parts=mutableListOf<Ballistic>();val events=mutableListOf(0.0,duration)
        var t=0.0;var p=s.startValue;var v=s.initialVelocity;var impacts=0
        while(t<duration){
            if(p==floor&&abs(v)<1e-12){parts+=Ballistic(t,floor,0.0,0.0);break}
            val gap=floor-p;val speed=sqrt(v*v+2*g*gap)
            val hit=if(v>=0&&gap>0)2*gap/(speed+v) else (speed-v)/g
            val until=t+hit
            if(v<0){val apex=t-v/g;if(apex>t&&apex<min(until,duration)){events+=apex}}
            if(hit>0)parts+=Ballistic(t,p,v,g)
            if(until>=duration)break
            events+=until;t=until;p=floor;v=-s.restitution*speed
            // The next flight below one timeline millisecond settles at the
            // floor; its maximum height is <= 2.5e-6 at supported gravity.
            if(2*abs(v)/g<.001){parts+=Ballistic(t,floor,0.0,0.0);break}
            require(++impacts<=256){"Too many bounces for this bounded timeline interval. Use less restitution or a shorter interval."}
        }
        if(parts.isEmpty())parts+=Ballistic(0.0,floor,0.0,0.0)
        return Trajectory({at->val time=at.coerceIn(0.0,duration);val part=parts.lastOrNull{it.t<=time}?:parts.first();min(floor,part.position(time))},events)
    }

    private fun spring(s:AdvancedPhysicsMotionSettings,duration:Double):Trajectory{
        val w=2*PI*s.frequencyHz;val z=s.dampingRatio;val a=s.startValue-s.destination;val v=s.initialVelocity;val events=mutableListOf(0.0,duration)
        fun event(t:Double){if(t.isFinite()&&t>0&&t<duration)events+=t}
        val value:(Double)->Double
        if(abs(z-1)<1e-8){
            val b=v+w*a;value={t->s.destination+exp(-w*t)*(a+b*t)}
            if(abs(w*b)>1e-12)event(v/(w*b))
        }else if(z<1){
            val k=z*w;val d=w*sqrt(1-z*z);val b=(v+k*a)/d
            value={t->s.destination+exp(-k*t)*(a*cos(d*t)+b*sin(d*t))}
            val c=v;val q=-(k*b+d*a)
            if(hypot(c,q)>1e-12){
                val phase=atan2(-c,q);var n=ceil(-phase/PI).toInt()
                while(true){val t=(phase+n*PI)/d;if(t>=duration)break;event(t);n++;require(events.size<=2048){"Spring oscillation interval is too long."}}
            }
        }else{
            val root=sqrt(z*z-1);val r1=-w/(z+root);val r2=-w*(z+root)
            val c=(v-r2*a)/(r1-r2);val b=a-c
            value={t->s.destination+c*exp(r1*t)+b*exp(r2*t)}
            val denominator=c*r1;val numerator=-b*r2
            if(abs(denominator)>1e-12&&numerator/denominator>0)event(ln(numerator/denominator)/(r1-r2))
        }
        return Trajectory(value,events)
    }

    fun keyframes(startMs:Int,endMs:Int,settings:AdvancedPhysicsMotionSettings):List<AdvancedAnimationKeyframe>{
        require(settings.isValid()){ "Invalid physics values. Use normalized positions −3…3, velocity −6…6, and supported gravity, damping and sample rate." }
        require(startMs in 0..119999&&endMs in startMs+1..120000){"Choose a valid physics time range within the scene."}
        val span=endMs-startMs;val baseCount=(span.toLong()*settings.sampleHz+999)/1000
        require(baseCount+1<=MAX_KEYS){"Physics would exceed 512 editable keys. Shorten the interval or lower the initial sample rate."}
        val duration=span/1000.0
        val motion=if(settings.kind=="gravity-bounce")ballistic(settings,duration)else spring(settings,duration)
        fun actual(t:Double):Double{val v=motion.value(t);require(v.isFinite()&&v in -3.000000001..3.000000001){"Physics travels outside the −3…3 document translation range. Adjust positions or velocity."};return v.coerceIn(-3.0,3.0)}
        // Check continuous extrema, not only integer samples; do not clamp an
        // out-of-range spring overshoot or ballistic launch into fake physics.
        motion.events.forEach{actual(it)}
        val times=java.util.TreeSet<Int>();times+=0;times+=span
        for(i in 1 until baseCount.toInt())times+=min(span,i*1000/settings.sampleHz)
        motion.events.forEach{t->times+=floor(t*1000).toInt().coerceIn(0,span);times+=ceil(t*1000).toInt().coerceIn(0,span)}
        require(times.size<=MAX_KEYS){"Physics collision or spring extrema exceed 512 editable keys. Shorten the interval."}
        fun at(ms:Int)=actual(ms/1000.0)
        // Refine where the actual curve differs from linear interpolation.
        // Exact event-adjacent keys keep sharp bounce impacts bounded.
        fun refine(a:Int,b:Int){if(b-a<=1)return;val va=at(a);val vb=at(b)
            val probes=listOf(a+(b-a)/4,a+(b-a)/2,a+3*(b-a)/4).filter{it>a&&it<b}.distinct()
            if(probes.any{q->abs(at(q)-(va+(vb-va)*(q-a).toDouble()/(b-a)))>MAX_ERROR}){
                val middle=a+(b-a)/2;times+=middle;require(times.size<=MAX_KEYS){"Physics needs more than 512 keys at the supported interpolation tolerance. Shorten the interval or soften the motion."};refine(a,middle);refine(middle,b)
            }
        }
        times.toList().zipWithNext().forEach{(a,b)->refine(a,b)}
        return times.map{AdvancedAnimationKeyframe(startMs+it,at(it),"linear")}
    }

    /** The caller commits the returned state exactly once (one Undo). Only
     * the named channel's keys in this inclusive interval are replaced. */
    fun bake(state:AdvancedAnimationState,sceneId:String,targetId:String,targetKind:String,channel:String,
             startMs:Int,endMs:Int,settings:AdvancedPhysicsMotionSettings,replaceExisting:Boolean=false):AdvancedAnimationState{
        require(state.isValid()){ "Invalid animation state." }
        require(targetId.matches(Regex("[A-Za-z0-9._-]{1,120}"))&&targetKind in setOf("object","layer")&&channel in setOf("translation-x","translation-y")){"Choose a real object or layer and an X/Y translation channel."}
        val scene=state.scenes.firstOrNull{it.id==sceneId}?:throw IllegalArgumentException("Choose an existing scene.")
        require(startMs>=0&&endMs>startMs&&endMs<=scene.durationMs){"Physics interval must fit the selected scene."}
        val existing=scene.tracks.firstOrNull{it.targetId==targetId&&it.targetKind==targetKind&&it.channel==channel}
        require(replaceExisting||existing?.keyframes?.none{it.timeMs in startMs..endMs}!=false){"This interval already has translation keys. Explicitly replace that interval or choose another range."}
        val keys=keyframes(startMs,endMs,settings)
        val allKeys=((existing?.keyframes.orEmpty().filterNot{it.timeMs in startMs..endMs})+keys).sortedBy{it.timeMs}
        require(allKeys.size<=MAX_KEYS){"The existing and new translation keys exceed 512 for this track."}
        val track=existing?.copy(keyframes=allKeys)?:AdvancedAnimationTrack(targetId=targetId,targetKind=targetKind,channel=channel,keyframes=allKeys)
        val nextScene=scene.copy(tracks=if(existing==null)scene.tracks+track else scene.tracks.map{if(it.id==existing.id)track else it})
        val result=state.copy(scenes=state.scenes.map{if(it.id==scene.id)nextScene else it})
        require(result.isValid()){ "Physics exceeds the scene or document animation key limits." };return result
    }
}
