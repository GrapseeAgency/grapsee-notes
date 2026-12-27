import Foundation

/// One-dimensional creative motion. Position is relative to the selected
/// document width/height; velocity is that distance per second, acceleration
/// per second squared. Spring frequency is Hz and damping is a ratio.
public struct AdvancedPhysicsMotionSettings:Codable,Equatable,Sendable{
    public var kind:String;public var startValue,destination,initialVelocity,gravity,restitution,frequencyHz,dampingRatio:Double;public var sampleHz:Int
    public init(kind:String="gravity-bounce",startValue:Double=0,destination:Double=0.6,initialVelocity:Double=0,gravity:Double=0.8,restitution:Double=0.65,frequencyHz:Double=1.5,dampingRatio:Double=0.28,sampleHz:Int=60){
        self.kind=kind;self.startValue=startValue;self.destination=destination;self.initialVelocity=initialVelocity;self.gravity=gravity;self.restitution=restitution;self.frequencyHz=frequencyHz;self.dampingRatio=dampingRatio;self.sampleHz=sampleHz
    }
    public var isValid:Bool{
        func valid(_ x:Double,_ range:ClosedRange<Double>)->Bool{x.isFinite&&range.contains(x)}
        return ["gravity-bounce","damped-spring"].contains(kind)&&valid(startValue,-3...3)&&valid(destination,-3...3)&&valid(initialVelocity,-6...6)&&valid(gravity,0.01...20)&&valid(restitution,0...0.95)&&valid(frequencyHz,0.1...6)&&valid(dampingRatio,0...3)&&AdvancedAnimationState.allowedFps.contains(sampleHz)&&(kind != "gravity-bounce" || startValue<=destination)
    }
}
public enum AdvancedPhysicsMotionError:LocalizedError{case invalid(String);public var errorDescription:String?{switch self{case .invalid(let text):return text}}}

/// Closed-form ballistic and damped-oscillator solutions baked into actual
/// editable translation tracks at integer millisecond times. Adaptive linear
/// interpolation and explicit collision/extrema samples; no invented art.
public enum AdvancedPhysicsMotion{
    public static let maxKeys=512
    private static let maxError=0.001
    private struct Trajectory{let value:(Double)->Double;let events:[Double]}
    private struct Ballistic{let t,p,v,g:Double;func position(_ at:Double)->Double{let dt=max(0,at-t);return p+v*dt+0.5*g*dt*dt}}
    private static func require(_ allowed:Bool,_ text:String)throws{guard allowed else{throw AdvancedPhysicsMotionError.invalid(text)}}
    private static func ballistic(_ s:AdvancedPhysicsMotionSettings,duration:Double)throws->Trajectory{
        let floor=s.destination,g=s.gravity;var parts=[Ballistic](),events=[0.0,duration]
        var t=0.0,p=s.startValue,v=s.initialVelocity,impacts=0
        while t<duration{
            if p==floor && abs(v)<1e-12{parts.append(.init(t:t,p:floor,v:0,g:0));break}
            let gap=floor-p,speed=sqrt(v*v+2*g*gap)
            let hit=v>=0 && gap>0 ? 2*gap/(speed+v):(speed-v)/g
            let until=t+hit
            if v<0{let apex=t-v/g;if apex>t && apex<min(until,duration){events.append(apex)}}
            if hit>0{parts.append(.init(t:t,p:p,v:v,g:g))}
            if until>=duration{break}
            events.append(until);t=until;p=floor;v = -s.restitution*speed
            // A sub-millisecond next flight settles at the floor; at the
            // supported acceleration its maximum height is <= 2.5e-6.
            if 2*abs(v)/g<0.001{parts.append(.init(t:t,p:floor,v:0,g:0));break}
            impacts+=1;try require(impacts<=256,"Too many bounces for this bounded timeline interval. Use less restitution or a shorter interval.")
        }
        if parts.isEmpty{parts.append(.init(t:0,p:floor,v:0,g:0))}
        return Trajectory(value:{at in let time=min(duration,max(0,at));let part=parts.last{$0.t<=time} ?? parts[0];return min(floor,part.position(time))},events:events)
    }
    private static func spring(_ s:AdvancedPhysicsMotionSettings,duration:Double)throws->Trajectory{
        let w=2*Double.pi*s.frequencyHz,z=s.dampingRatio,a=s.startValue-s.destination,v=s.initialVelocity
        var events=[0.0,duration]
        func event(_ t:Double){if t.isFinite && t>0 && t<duration{events.append(t)}}
        let value:(Double)->Double
        if abs(z-1)<1e-8{
            let b=v+w*a;value={t in s.destination+exp(-w*t)*(a+b*t)}
            if abs(w*b)>1e-12{event(v/(w*b))}
        }else if z<1{
            let k=z*w,d=w*sqrt(1-z*z),b=(v+k*a)/d
            value={t in s.destination+exp(-k*t)*(a*cos(d*t)+b*sin(d*t))}
            let c=v,q = -(k*b+d*a)
            if hypot(c,q)>1e-12{
                let phase=atan2(-c,q);var n=Int(ceil(-phase/Double.pi))
                while true{let t=(phase+Double(n)*Double.pi)/d;if t>=duration{break};event(t);n+=1;try require(events.count<=2048,"Spring oscillation interval is too long.")}
            }
        }else{
            let root=sqrt(z*z-1),r1 = -w/(z+root),r2 = -w*(z+root)
            let c=(v-r2*a)/(r1-r2),b=a-c
            value={t in s.destination+c*exp(r1*t)+b*exp(r2*t)}
            let denominator=c*r1,numerator = -b*r2
            if abs(denominator)>1e-12 && numerator/denominator>0{event(log(numerator/denominator)/(r1-r2))}
        }
        return Trajectory(value:value,events:events)
    }
    public static func keyframes(startMs:Int,endMs:Int,settings:AdvancedPhysicsMotionSettings)throws->[AdvancedAnimationKeyframe]{
        try require(settings.isValid,"Invalid physics values. Use normalized positions −3…3, velocity −6…6, and supported gravity, damping and sample rate.")
        try require((0...119999).contains(startMs) && endMs>startMs && endMs<=120000,"Choose a valid physics time range within the scene.")
        let span=endMs-startMs,baseCount=(span*settings.sampleHz+999)/1000
        try require(baseCount+1<=maxKeys,"Physics would exceed 512 editable keys. Shorten the interval or lower the initial sample rate.")
        let duration=Double(span)/1000
        let motion=settings.kind=="gravity-bounce" ? try ballistic(settings,duration:duration):try spring(settings,duration:duration)
        func actual(_ t:Double)throws->Double{let v=motion.value(t);try require(v.isFinite && (-3.000000001...3.000000001).contains(v),"Physics travels outside the −3…3 document translation range. Adjust positions or velocity.");return min(3,max(-3,v))}
        for t in motion.events{_=try actual(t)}
        var times:Set<Int>=[0,span]
        if baseCount>1{for i in 1..<baseCount{times.insert(min(span,i*1000/settings.sampleHz))}}
        for t in motion.events{times.insert(min(span,max(0,Int(floor(t*1000)))));times.insert(min(span,max(0,Int(ceil(t*1000)))))}
        try require(times.count<=maxKeys,"Physics collision or spring extrema exceed 512 editable keys. Shorten the interval.")
        func at(_ ms:Int)throws->Double{try actual(Double(ms)/1000)}
        func refine(_ a:Int,_ b:Int)throws{
            if b-a<=1{return}
            let va=try at(a),vb=try at(b),delta=b-a
            let probes=Set([a+delta/4,a+delta/2,a+3*delta/4]).filter{$0>a && $0<b}
            var needs=false
            for q in probes{let line=va+(vb-va)*Double(q-a)/Double(delta);if abs(try at(q)-line)>maxError{needs=true;break}}
            if needs{let mid=a+delta/2;times.insert(mid);try require(times.count<=maxKeys,"Physics needs more than 512 keys at the supported interpolation tolerance. Shorten the interval or soften the motion.");try refine(a,mid);try refine(mid,b)}
        }
        let ordered=times.sorted();for (a,b) in zip(ordered,ordered.dropFirst()){try refine(a,b)}
        return try times.sorted().map{AdvancedAnimationKeyframe(timeMs:startMs+$0,value:try at($0),easing:"linear")}
    }
    /// The caller commits this returned state exactly once for one Undo.
    /// Only the named channel's keys in the inclusive interval are replaced.
    public static func bake(state:AdvancedAnimationState,sceneId:String,targetId:String,targetKind:String,channel:String,startMs:Int,endMs:Int,settings:AdvancedPhysicsMotionSettings,replaceExisting:Bool=false)throws->AdvancedAnimationState{
        try require(state.isValid,"Invalid animation state.")
        let validID=(1...120).contains(targetId.utf8.count) && targetId.utf8.allSatisfy{(65...90).contains($0)||(97...122).contains($0)||(48...57).contains($0)||[45,46,95].contains($0)}
        try require(validID && ["object","layer"].contains(targetKind) && ["translation-x","translation-y"].contains(channel),"Choose a real object or layer and an X/Y translation channel.")
        guard var scene=state.scenes.first(where:{$0.id==sceneId})else{throw AdvancedPhysicsMotionError.invalid("Choose an existing scene.")}
        try require(startMs>=0 && endMs>startMs && endMs<=scene.durationMs,"Physics interval must fit the selected scene.")
        let existing=scene.tracks.firstIndex{$0.targetId==targetId && $0.targetKind==targetKind && $0.channel==channel}
        var track=existing.map{scene.tracks[$0]} ?? AdvancedAnimationTrack(targetId:targetId,targetKind:targetKind,channel:channel,keyframes:[])
        let hasConflict=track.keyframes.contains{$0.timeMs>=startMs && $0.timeMs<=endMs}
        try require(replaceExisting || !hasConflict,"This interval already has translation keys. Explicitly replace that interval or choose another range.")
        let keys=try keyframes(startMs:startMs,endMs:endMs,settings:settings)
        track.keyframes.removeAll{$0.timeMs>=startMs && $0.timeMs<=endMs};track.keyframes.append(contentsOf:keys);track.keyframes.sort{$0.timeMs<$1.timeMs}
        try require(track.keyframes.count<=maxKeys,"The existing and new translation keys exceed 512 for this track.")
        if let existing{scene.tracks[existing]=track}else{scene.tracks.append(track)}
        var result=state;result.scenes=result.scenes.map{$0.id==scene.id ? scene:$0}
        try require(result.isValid,"Physics exceeds the scene or document animation key limits.");return result
    }
}
