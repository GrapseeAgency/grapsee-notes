import Foundation

private func animIDValid(_ s:String)->Bool{(1...120).contains(s.utf8.count)&&s.utf8.allSatisfy{(48...57).contains($0)||(65...90).contains($0)||(97...122).contains($0)||[UInt8(45),UInt8(46),UInt8(95)].contains($0)}}
private func animNameValid(_ s:String)->Bool{!s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty&&s.utf8.count<=240}
private func animFinite(_ v:Double,_ lo:Double,_ hi:Double)->Bool{v.isFinite&&(lo...hi).contains(v)}
public enum AdvancedAnimationChannel:String,CaseIterable,Sendable{
    case translationX="translation-x",translationY="translation-y",scaleX="scale-x",scaleY="scale-y",rotation,opacity
    public var minimum:Double{switch self{case .translationX,.translationY:return -3;case .scaleX,.scaleY:return 0.01;case .rotation:return -3600;case .opacity:return 0}}
    public var maximum:Double{switch self{case .translationX,.translationY:return 3;case .scaleX,.scaleY:return 16;case .rotation:return 3600;case .opacity:return 1}}
    public var neutral:Double{switch self{case .translationX,.translationY,.rotation:return 0;default:return 1}}
}
/// Monotonic custom timing curve. Time and progress controls are normalized without overshoot.
public struct AdvancedTimingCurve:Codable,Equatable,Sendable{
    public var x1,y1,x2,y2:Double
    public init(x1:Double,y1:Double,x2:Double,y2:Double){self.x1=x1;self.y1=y1;self.x2=x2;self.y2=y2}
    public static let easeInOut=Self(x1:0.42,y1:0,x2:0.58,y2:1)
    public var isValid:Bool{[x1,y1,x2,y2].allSatisfy{animFinite($0,0,1)} && x1<=x2 && y1<=y2}
    private func component(_ t:Double,_ a:Double,_ b:Double)->Double{let q=1-t;return 3*q*q*t*a+3*q*t*t*b+t*t*t}
    public func value(fraction:Double)->Double?{
        guard isValid,fraction.isFinite else{return nil}
        let f=min(1,max(0,fraction));if f==0||f==1{return f}
        var lo=0.0,hi=1.0;for _ in 0..<42{let mid=(lo+hi)*0.5;if component(mid,x1,x2)<f{lo=mid}else{hi=mid}}
        return min(1,max(0,component((lo+hi)*0.5,y1,y2)))
    }
}
public enum AdvancedAnimationEasing{
    public static let ids=["linear","ease-in","ease-out","ease-in-out","hold"]
    public static let editableIds=ids+["custom"]
    public static func isValid(_ id:String,curve:AdvancedTimingCurve?)->Bool{id=="custom" ? curve?.isValid==true:ids.contains(id) && curve==nil}
    private static func bezier(_ t:Double,_ p1:Double,_ p2:Double)->Double{let q=1-t;return 3*q*q*t*p1+3*q*t*t*p2+t*t*t}
    public static func value(_ id:String,fraction:Double,curve:AdvancedTimingCurve?=nil)->Double?{
        guard isValid(id,curve:curve),fraction.isFinite else{return nil};if id=="custom"{return curve?.value(fraction:fraction)};let x=max(0,min(1,fraction));if x==0||x==1||id=="linear"{return x};if id=="hold"{return 0}
        let a:Double,b:Double;switch id{case "ease-in":a=0.42;b=1;case "ease-out":a=0;b=0.58;default:a=0.42;b=0.58}
        var lo=0.0,hi=1.0;for _ in 0..<36{let m=(lo+hi)*0.5;if bezier(m,a,b)<x{lo=m}else{hi=m}}
        return max(0,min(1,bezier((lo+hi)*0.5,0,1)))
    }
}
public struct AdvancedAnimationKeyframe:Codable,Equatable,Sendable{
    public var timeMs:Int;public var value:Double;public var easing:String;public var timingCurve:AdvancedTimingCurve?
    public init(timeMs:Int,value:Double,easing:String="linear",timingCurve:AdvancedTimingCurve?=nil){self.timeMs=timeMs;self.value=value;self.easing=easing;self.timingCurve=timingCurve}
}
public struct AdvancedAnimationTrack:Codable,Equatable,Sendable,Identifiable{
    public var id,targetId,targetKind,channel:String;public var keyframes:[AdvancedAnimationKeyframe]
    public init(id:String=UUID().uuidString.lowercased(),targetId:String,targetKind:String,channel:String,keyframes:[AdvancedAnimationKeyframe]){
        self.id=id;self.targetId=targetId;self.targetKind=targetKind;self.channel=channel;self.keyframes=keyframes}
    public func isValid(durationMs:Int)->Bool{
        guard let c=AdvancedAnimationChannel(rawValue:channel),animIDValid(id),animIDValid(targetId),["object","layer"].contains(targetKind),(1...512).contains(keyframes.count)else{return false}
        return zip(keyframes,keyframes.dropFirst()).allSatisfy{$0.0.timeMs<$0.1.timeMs}&&keyframes.allSatisfy{(0...durationMs).contains($0.timeMs)&&animFinite($0.value,c.minimum,c.maximum)&&AdvancedAnimationEasing.isValid($0.easing,curve:$0.timingCurve)}
    }
    public func valueAt(_ timeMs:Int)->Double{
        guard let first=keyframes.first,let last=keyframes.last else{return AdvancedAnimationChannel(rawValue:channel)?.neutral ?? 0}
        if timeMs<=first.timeMs{return first.value};if timeMs>=last.timeMs{return last.value}
        let i=max(1,keyframes.firstIndex{$0.timeMs>=timeMs} ?? keyframes.count-1),a=keyframes[i-1],b=keyframes[i]
        if timeMs==b.timeMs{return b.value};let f=Double(timeMs-a.timeMs)/Double(b.timeMs-a.timeMs)
        return a.value+(b.value-a.value)*(AdvancedAnimationEasing.value(a.easing,fraction:f,curve:a.timingCurve) ?? f)
    }
}
public struct AdvancedMotionPoint:Codable,Equatable,Sendable{
    public var x,y:Double
    public init(x:Double,y:Double){self.x=x;self.y=y}
    public var isValid:Bool{animFinite(x,-3,3)&&animFinite(y,-3,3)}
    public func distance(_ p:Self)->Double{hypot(x-p.x,y-p.y)}
}
public struct AdvancedMotionSegment:Codable,Equatable,Sendable{
    public var start,control1,control2,end:AdvancedMotionPoint
    public init(start:AdvancedMotionPoint,control1:AdvancedMotionPoint,control2:AdvancedMotionPoint,end:AdvancedMotionPoint){self.start=start;self.control1=control1;self.control2=control2;self.end=end}
    public var isValid:Bool{[start,control1,control2,end].allSatisfy{$0.isValid}&&start.distance(control1)+control1.distance(control2)+control2.distance(end)>0.000001}
    public func pointAt(_ t:Double)->AdvancedMotionPoint{
        let u=max(0,min(1,t)),q=1-u
        func p(_ a:Double,_ b:Double,_ c:Double,_ d:Double)->Double{let ab=q*q*q*a+3*q*q*u*b;let cd=3*q*u*u*c+u*u*u*d;return ab+cd}
        return .init(x:p(start.x,control1.x,control2.x,end.x),y:p(start.y,control1.y,control2.y,end.y))
    }
}
public struct AdvancedMotionPath:Codable,Equatable,Sendable,Identifiable{
    public var id,targetId,targetKind:String;public var startMs,endMs:Int;public var easing:String;public var segments:[AdvancedMotionSegment];public var timingCurve:AdvancedTimingCurve?
    public init(id:String=UUID().uuidString.lowercased(),targetId:String,targetKind:String,startMs:Int,endMs:Int,easing:String="linear",segments:[AdvancedMotionSegment],timingCurve:AdvancedTimingCurve?=nil){
        self.id=id;self.targetId=targetId;self.targetKind=targetKind;self.startMs=startMs;self.endMs=endMs;self.easing=easing;self.segments=segments;self.timingCurve=timingCurve}
    public func isValid(durationMs:Int)->Bool{
        guard animIDValid(id),animIDValid(targetId),["object","layer"].contains(targetKind),startMs>=0,startMs<durationMs,endMs>startMs,endMs<=durationMs,
            AdvancedAnimationEasing.isValid(easing,curve:timingCurve),(1...32).contains(segments.count),segments.allSatisfy({$0.isValid})else{return false}
        return zip(segments,segments.dropFirst()).allSatisfy{$0.0.end.distance($0.1.start)<0.000001}
    }
    public func pointAt(_ timeMs:Int)->AdvancedMotionPoint{
        guard let first=segments.first,let last=segments.last else{return .init(x:0,y:0)}
        if timeMs<=startMs{return first.start};if timeMs>=endMs{return last.end}
        let f=AdvancedAnimationEasing.value(easing,fraction:Double(timeMs-startMs)/Double(endMs-startMs),curve:timingCurve) ?? 0
        struct Sample{let i:Int;let t:Double;let p:AdvancedMotionPoint;let length:Double}
        var previous=first.start,length=0.0;var samples=[Sample(i:0,t:0,p:previous,length:0)]
        for i in segments.indices{for step in 1...32{let t=Double(step)/32,p=segments[i].pointAt(t);length+=previous.distance(p);samples.append(Sample(i:i,t:t,p:p,length:length));previous=p}}
        let j=max(1,samples.firstIndex{$0.length>=f*length} ?? samples.count-1),a=samples[j-1],b=samples[j]
        let q=b.length>a.length ? (f*length-a.length)/(b.length-a.length):0
        return segments[b.i].pointAt(a.i==b.i ? a.t+(b.t-a.t)*q:b.t*q)
    }
}
public struct AdvancedFrameClip:Codable,Equatable,Sendable{
    public var frameId:String;public var startMs,durationMs:Int
    public init(frameId:String,startMs:Int,durationMs:Int){self.frameId=frameId;self.startMs=startMs;self.durationMs=durationMs}
    public func isValid(sceneDuration:Int)->Bool{animIDValid(frameId)&&startMs>=0&&durationMs>=1&&startMs<=sceneDuration&&durationMs<=sceneDuration-startMs}
}
public struct AdvancedAnimationScene:Codable,Equatable,Sendable,Identifiable{
    public var id,name:String;public var durationMs:Int;public var clips:[AdvancedFrameClip];public var tracks:[AdvancedAnimationTrack];public var motionPaths:[AdvancedMotionPath]
    public init(id:String=UUID().uuidString.lowercased(),name:String,durationMs:Int,clips:[AdvancedFrameClip],tracks:[AdvancedAnimationTrack]=[],motionPaths:[AdvancedMotionPath]=[]){
        self.id=id;self.name=name;self.durationMs=durationMs;self.clips=clips;self.tracks=tracks;self.motionPaths=motionPaths}
    public var isValid:Bool{
        guard animIDValid(id),animNameValid(name),(40...120000).contains(durationMs),(1...120).contains(clips.count),clips.first?.startMs==0,
              clips.allSatisfy({$0.isValid(sceneDuration:durationMs)}),tracks.count<=256,motionPaths.count<=32 else{return false}
        let ordered=zip(clips,clips.dropFirst()).allSatisfy{$0.0.startMs+$0.0.durationMs<=$0.1.startMs}
        let keys=tracks.map{$0.targetKind+"|"+$0.targetId+"|"+$0.channel},paths=motionPaths.map{$0.targetKind+"|"+$0.targetId}
        return ordered&&Set(tracks.map{$0.id}).count==tracks.count&&Set(keys).count==tracks.count&&tracks.allSatisfy{$0.isValid(durationMs:durationMs)}  &&
            tracks.reduce(0){$0+$1.keyframes.count}<=8192 && Set(motionPaths.map{$0.id}).count==motionPaths.count&&Set(paths).count==motionPaths.count&&motionPaths.allSatisfy{$0.isValid(durationMs:durationMs)}
    }
    public func frameAt(_ timeMs:Int)->String{let t=max(0,min(durationMs,timeMs));return clips.last{$0.startMs<=t}?.frameId ?? clips.first?.frameId ?? ""}
}
public struct AdvancedEvaluatedMotion:Equatable,Sendable{
    public var targetId,targetKind:String;public var translationX,translationY,scaleX,scaleY,rotation,opacity:Double
    public init(targetId:String,targetKind:String,translationX:Double=0,translationY:Double=0,scaleX:Double=1,scaleY:Double=1,rotation:Double=0,opacity:Double=1){
        self.targetId=targetId;self.targetKind=targetKind;self.translationX=translationX;self.translationY=translationY;self.scaleX=scaleX;self.scaleY=scaleY;self.rotation=rotation;self.opacity=opacity}
}
public struct AdvancedAnimationSample:Equatable,Sendable{public let sceneId,frameId:String;public let timeMs:Int;public let motions:[AdvancedEvaluatedMotion]}
public struct AdvancedOnionSample:Equatable,Sendable{public let sample:AdvancedAnimationSample;public let opacity:Double;public let previous:Bool}
public struct AdvancedExportSample:Equatable,Sendable{public let sceneId,frameId:String;public let sceneTimeMs,globalTimeMs,durationMs:Int}
public struct AdvancedAnimationState:Codable,Equatable,Sendable{
    public var scenes:[AdvancedAnimationScene];public var activeSceneId:String;public var fps,playheadMs,onionPrevious,onionNext:Int;public var onionOpacity:Double
    public var onionPreviousOpacity:Double?;public var onionNextOpacity:Double?;public var loopPlayback:Bool?
    public var hasPaperAnimation:Bool{onionPreviousOpacity != nil || onionNextOpacity != nil || loopPlayback != nil}
    public init(scenes:[AdvancedAnimationScene],activeSceneId:String,fps:Int=24,playheadMs:Int=0,onionPrevious:Int=1,onionNext:Int=1,onionOpacity:Double=0.4,onionPreviousOpacity:Double?=nil,onionNextOpacity:Double?=nil,loopPlayback:Bool?=nil){
        self.scenes=scenes;self.activeSceneId=activeSceneId;self.fps=fps;self.playheadMs=playheadMs;self.onionPrevious=onionPrevious;self.onionNext=onionNext;self.onionOpacity=onionOpacity;self.onionPreviousOpacity=onionPreviousOpacity;self.onionNextOpacity=onionNextOpacity;self.loopPlayback=loopPlayback}
    public static let allowedFps=[12,15,24,25,30,48,60]
    public static func fromFrame(frameId:String,name:String="Scene 1",durationMs:Int=5000)->Self?{
        let s=AdvancedAnimationScene(name:name.trimmingCharacters(in:.whitespacesAndNewlines),durationMs:durationMs,clips:[.init(frameId:frameId,startMs:0,durationMs:durationMs)])
        let r=Self(scenes:[s],activeSceneId:s.id);return r.isValid ? r:nil}
    public var activeScene:AdvancedAnimationScene?{scenes.first{$0.id==activeSceneId}}
    public var isValid:Bool{
        guard (1...16).contains(scenes.count),Set(scenes.map{$0.id}).count==scenes.count,scenes.allSatisfy({$0.isValid}),
              scenes.reduce(0,{$0+$1.durationMs})<=600000,Self.allowedFps.contains(fps),(0...8).contains(onionPrevious),(0...8).contains(onionNext),
              animFinite(onionOpacity,0,1),(onionPreviousOpacity.map{animFinite($0,0,1)} ?? true),(onionNextOpacity.map{animFinite($0,0,1)} ?? true),let s=activeScene,(0...s.durationMs).contains(playheadMs)else{return false}
        return scenes.reduce(0){a,s in a+s.tracks.reduce(0){$0+$1.keyframes.count}}<=20000
    }
    public func referencesExist(frameIds:Set<String>,objectIds:Set<String>,layerIds:Set<String>)->Bool{
        isValid&&scenes.allSatisfy{s in s.clips.allSatisfy{frameIds.contains($0.frameId)}&&s.tracks.allSatisfy{$0.targetKind=="object" ? objectIds.contains($0.targetId):layerIds.contains($0.targetId)}&&s.motionPaths.allSatisfy{$0.targetKind=="object" ? objectIds.contains($0.targetId):layerIds.contains($0.targetId)}}
    }
    private func replacing(_ s:AdvancedAnimationScene)->Self?{var r=self;r.scenes=scenes.map{$0.id==s.id ? s:$0};if activeSceneId==s.id{r.playheadMs=min(playheadMs,s.durationMs)};return r.isValid ? r:nil}
    public func addingScene(frameId:String,name:String,durationMs:Int=5000)->Self?{
        let s=AdvancedAnimationScene(name:name.trimmingCharacters(in:.whitespacesAndNewlines),durationMs:durationMs,clips:[.init(frameId:frameId,startMs:0,durationMs:durationMs)])
        var r=self;r.scenes.append(s);r.activeSceneId=s.id;r.playheadMs=0;return r.isValid ? r:nil}
    public func removingScene(_ id:String)->Self?{
        guard scenes.count>1,scenes.contains(where:{$0.id==id})else{return nil};var r=self;r.scenes.removeAll{$0.id==id};if activeSceneId==id{r.activeSceneId=r.scenes[0].id;r.playheadMs=0};return r.isValid ? r:nil}
    public func selectingScene(_ id:String)->Self?{var r=self;r.activeSceneId=id;r.playheadMs=0;return r.isValid ? r:nil}
    public func namingScene(_ id:String,name:String)->Self?{guard var s=scenes.first(where:{$0.id==id})else{return nil};s.name=name.trimmingCharacters(in:.whitespacesAndNewlines);return replacing(s)}
    public func duration(_ id:String,durationMs:Int)->Self?{guard var s=scenes.first(where:{$0.id==id})else{return nil};s.durationMs=durationMs;return replacing(s)}
    public func clips(_ id:String,clips:[AdvancedFrameClip])->Self?{guard var s=scenes.first(where:{$0.id==id})else{return nil};s.clips=clips;return replacing(s)}
    public func reorderingScene(_ id:String,index:Int)->Self?{guard scenes.indices.contains(index),let at=scenes.firstIndex(where:{$0.id==id})else{return nil};var r=self;let s=r.scenes.remove(at:at);r.scenes.insert(s,at:index);return r.isValid ? r:nil}
    public func settingFps(_ value:Int)->Self?{var r=self;r.fps=value;return r.isValid ? r:nil}
    public func seeking(_ timeMs:Int)->Self?{var r=self;r.playheadMs=timeMs;return r.isValid ? r:nil}
    public func settingOnion(previous:Int,next:Int,opacity:Double)->Self?{var r=self;r.onionPrevious=previous;r.onionNext=next;r.onionOpacity=opacity;return r.isValid ? r:nil}
    public func settingOnionOpacities(previous:Double?,next:Double?)->Self?{var r=self;r.onionPreviousOpacity=previous;r.onionNextOpacity=next;return r.isValid ? r:nil}
    public func settingLoopPlayback(_ enabled:Bool?)->Self?{var r=self;r.loopPlayback=enabled;return r.isValid ? r:nil}
    public func upsertingKeyframe(sceneId:String,targetId:String,targetKind:String,channel:String,timeMs:Int,value:Double,easing:String,timingCurve:AdvancedTimingCurve?=nil)->Self?{
        guard var s=scenes.first(where:{$0.id==sceneId})else{return nil};let k=AdvancedAnimationKeyframe(timeMs:timeMs,value:value,easing:easing,timingCurve:timingCurve)
        if let i=s.tracks.firstIndex(where:{$0.targetId==targetId&&$0.targetKind==targetKind&&$0.channel==channel}){s.tracks[i].keyframes.removeAll{$0.timeMs==timeMs};s.tracks[i].keyframes.append(k);s.tracks[i].keyframes.sort{$0.timeMs<$1.timeMs}}
        else{s.tracks.append(.init(targetId:targetId,targetKind:targetKind,channel:channel,keyframes:[k]))};return replacing(s)}
    public func removingKeyframe(sceneId:String,trackId:String,timeMs:Int)->Self?{
        guard var s=scenes.first(where:{$0.id==sceneId}),let i=s.tracks.firstIndex(where:{$0.id==trackId}),s.tracks[i].keyframes.contains(where:{$0.timeMs==timeMs})else{return nil}
        s.tracks[i].keyframes.removeAll{$0.timeMs==timeMs};if s.tracks[i].keyframes.isEmpty{s.tracks.remove(at:i)};return replacing(s)}
    public func settingMotionPath(sceneId:String,path:AdvancedMotionPath)->Self?{
        guard var s=scenes.first(where:{$0.id==sceneId})else{return nil};s.motionPaths.removeAll{$0.id==path.id||($0.targetKind==path.targetKind&&$0.targetId==path.targetId)};s.motionPaths.append(path);return replacing(s)}
    public func removingMotionPath(sceneId:String,pathId:String)->Self?{
        guard var s=scenes.first(where:{$0.id==sceneId}),s.motionPaths.contains(where:{$0.id==pathId})else{return nil};s.motionPaths.removeAll{$0.id==pathId};return replacing(s)}
    public func evaluate(sceneId:String,timeMs:Int)->AdvancedAnimationSample?{
        guard let s=scenes.first(where:{$0.id==sceneId}),s.isValid else{return nil};let time=max(0,min(s.durationMs,timeMs));var order=[String](),m=[String:AdvancedEvaluatedMotion]()
        for t in s.tracks{let k=t.targetKind+"|"+t.targetId;var r=m[k] ?? .init(targetId:t.targetId,targetKind:t.targetKind);if m[k]==nil{order.append(k)}
            let v=t.valueAt(time);switch AdvancedAnimationChannel(rawValue:t.channel){case .translationX:r.translationX=v;case .translationY:r.translationY=v;case .scaleX:r.scaleX=v;case .scaleY:r.scaleY=v;case .rotation:r.rotation=v;case .opacity:r.opacity=v;case nil:break};m[k]=r}
        for p in s.motionPaths{let k=p.targetKind+"|"+p.targetId;var r=m[k] ?? .init(targetId:p.targetId,targetKind:p.targetKind);if m[k]==nil{order.append(k)};let q=p.pointAt(time);r.translationX+=q.x;r.translationY+=q.y;m[k]=r}
        return .init(sceneId:sceneId,frameId:s.frameAt(time),timeMs:time,motions:order.compactMap{m[$0]})}
    public func onionSamples()->[AdvancedOnionSample]{
        guard isValid,let s=activeScene else{return []};var out=[AdvancedOnionSample]()
        if onionPrevious>0{for i in stride(from:onionPrevious,through:1,by:-1){let t=playheadMs-1000*i/fps;if t>=0,let r=evaluate(sceneId:activeSceneId,timeMs:t){out.append(.init(sample:r,opacity:(onionPreviousOpacity ?? onionOpacity)/Double(i+1),previous:true))}}}
        if onionNext>0{for i in stride(from:onionNext,through:1,by:-1){let t=playheadMs+1000*i/fps;if t<s.durationMs,let r=evaluate(sceneId:activeSceneId,timeMs:t){out.append(.init(sample:r,opacity:(onionNextOpacity ?? onionOpacity)/Double(i+1),previous:false))}}};return out}
    public func exportSamples(maxFrames:Int=7200)->[AdvancedExportSample]?{
        guard isValid,(1...7200).contains(maxFrames)else{return nil};var out=[AdvancedExportSample](),global=0
        for s in scenes{let n=(s.durationMs*fps+999)/1000;let starts=Set((0..<n).map{$0*1000/fps}+s.clips.map{$0.startMs}).sorted()
            guard out.count+starts.count<=maxFrames else{return nil}
            for(i,t) in starts.enumerated(){let next=i+1<starts.count ? starts[i+1]:s.durationMs;out.append(.init(sceneId:s.id,frameId:s.frameAt(t),sceneTimeMs:t,globalTimeMs:global+t,durationMs:next-t))};global+=s.durationMs};return out}
}

/// A selected editable key, independent of the playhead. Each operation returns
/// one validated immutable timeline and a resulting selection for atomic Undo.
public struct AdvancedTimelineKeyRef:Hashable,Sendable{
    public var trackId:String;public var timeMs:Int
    public init(trackId:String,timeMs:Int){self.trackId=trackId;self.timeMs=timeMs}
}
public struct AdvancedTimelineClipboardEntry:Equatable,Sendable{
    public var targetId,targetKind,channel:String;public var offsetMs:Int;public var value:Double;public var easing:String;public var timingCurve:AdvancedTimingCurve?
    public init(targetId:String,targetKind:String,channel:String,offsetMs:Int,value:Double,easing:String,timingCurve:AdvancedTimingCurve?=nil){self.targetId=targetId;self.targetKind=targetKind;self.channel=channel;self.offsetMs=offsetMs;self.value=value;self.easing=easing;self.timingCurve=timingCurve}
}
public struct AdvancedTimelineClipboard:Equatable,Sendable{
    public var entries:[AdvancedTimelineClipboardEntry];public init(entries:[AdvancedTimelineClipboardEntry]){self.entries=entries}
}
public struct AdvancedTimelineEdit:Sendable{
    public let state:AdvancedAnimationState;public let selection:Set<AdvancedTimelineKeyRef>
}
public enum AdvancedTimelineEditing{
    public static let maximumSelection=512
    public enum EditError:LocalizedError{case invalid(String);public var errorDescription:String?{switch self{case .invalid(let s):return s}}}
    private struct Picked{let track:AdvancedAnimationTrack;let key:AdvancedAnimationKeyframe}
    private struct Destination:Hashable{let id,kind,channel:String}
    private static func scene(_ state:AdvancedAnimationState,_ sceneId:String)throws->AdvancedAnimationScene{
        guard state.isValid,let s=state.scenes.first(where:{$0.id==sceneId})else{throw EditError.invalid("The timeline or selected scene is invalid.")};return s
    }
    private static func picked(_ scene:AdvancedAnimationScene,_ selection:Set<AdvancedTimelineKeyRef>)throws->[Picked]{
        guard (1...maximumSelection).contains(selection.count)else{throw EditError.invalid("Select 1–\(maximumSelection) actual keyframes.")}
        let result=scene.tracks.flatMap{track in track.keyframes.compactMap{key in selection.contains(.init(trackId:track.id,timeMs:key.timeMs)) ? Picked(track:track,key:key):nil}}
        guard result.count==selection.count else{throw EditError.invalid("A selected keyframe no longer exists. Select it again.")};return result
    }
    private static func updated(_ state:AdvancedAnimationState,_ scene:AdvancedAnimationScene,_ tracks:[AdvancedAnimationTrack],_ selection:Set<AdvancedTimelineKeyRef>)throws->AdvancedTimelineEdit{
        var next=state,actual=scene;actual.tracks=tracks;next.scenes=next.scenes.map{$0.id==scene.id ? actual:$0}
        guard next.isValid else{throw EditError.invalid("The timeline edit exceeds its scene or track limits.")};return .init(state:next,selection:selection)
    }
    public static func nearest(track:AdvancedAnimationTrack,timeMs:Int,toleranceMs:Int)->AdvancedTimelineKeyRef?{
        guard toleranceMs>=0,let k=track.keyframes.min(by:{a,b in let da=abs(Double(a.timeMs)-Double(timeMs)),db=abs(Double(b.timeMs)-Double(timeMs));return da==db ? a.timeMs<b.timeMs:da<db}),abs(Double(k.timeMs)-Double(timeMs))<=Double(toleranceMs)else{return nil};return .init(trackId:track.id,timeMs:k.timeMs)
    }
    public static func range(_ state:AdvancedAnimationState,sceneId:String,trackIds:Set<String>,startMs:Int,endMs:Int)throws->Set<AdvancedTimelineKeyRef>{
        let s=try scene(state,sceneId);guard startMs>=0,endMs>=startMs,endMs<=s.durationMs,!trackIds.isEmpty,trackIds.isSubset(of:Set(s.tracks.map{$0.id}))else{throw EditError.invalid("Choose existing tracks and a valid time range.")}
        let result=Set(s.tracks.filter{trackIds.contains($0.id)}.flatMap{t in t.keyframes.filter{$0.timeMs>=startMs && $0.timeMs<=endMs}.map{AdvancedTimelineKeyRef(trackId:t.id,timeMs:$0.timeMs)}})
        guard result.count<=maximumSelection else{throw EditError.invalid("Select at most \(maximumSelection) keys at once.")};return result
    }
    public static func copy(_ state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>)throws->AdvancedTimelineClipboard{
        let values=try picked(scene(state,sceneId),selection),start=values.map{$0.key.timeMs}.min()!
        return .init(entries:values.map{.init(targetId:$0.track.targetId,targetKind:$0.track.targetKind,channel:$0.track.channel,offsetMs:$0.key.timeMs-start,value:$0.key.value,easing:$0.key.easing,timingCurve:$0.key.timingCurve)})
    }
    /// Apply the real outgoing interpolation to selected keys without moving them or changing values.
    public static func setInterpolation(_ state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>,easing:String,curve:AdvancedTimingCurve?=nil)throws->AdvancedTimelineEdit{
        let s=try scene(state,sceneId);_ = try picked(s,selection)
        guard AdvancedAnimationEasing.isValid(easing,curve:curve)else{throw EditError.invalid("Choose a valid monotonic timing curve.")}
        let tracks=s.tracks.map{t->AdvancedAnimationTrack in var next=t;next.keyframes=t.keyframes.map{k->AdvancedAnimationKeyframe in guard selection.contains(.init(trackId:t.id,timeMs:k.timeMs))else{return k};var item=k;item.easing=easing;item.timingCurve=curve;return item};return next}
        return try updated(state,s,tracks,selection)
    }
    public static func remove(_ state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>)throws->AdvancedTimelineEdit{
        let s=try scene(state,sceneId);_ = try picked(s,selection)
        let tracks=s.tracks.compactMap{t -> AdvancedAnimationTrack? in var next=t;next.keyframes=t.keyframes.filter{!selection.contains(.init(trackId:t.id,timeMs:$0.timeMs))};return next.keyframes.isEmpty ? nil:next}
        return try updated(state,s,tracks,[])
    }
    public static func move(_ state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>,deltaMs:Int,replaceExisting:Bool=false)throws->AdvancedTimelineEdit{
        try transform(state,sceneId,selection,replaceExisting){time in let result=time.addingReportingOverflow(deltaMs);guard !result.overflow else{throw EditError.invalid("Keyframe time overflow.")};return result.partialValue}
    }
    public static func scale(_ state:AdvancedAnimationState,sceneId:String,selection:Set<AdvancedTimelineKeyRef>,anchorMs:Int,factor:Double,replaceExisting:Bool=false)throws->AdvancedTimelineEdit{
        let s=try scene(state,sceneId);guard (0...s.durationMs).contains(anchorMs),factor.isFinite,(0.1...10).contains(factor)else{throw EditError.invalid("Choose a valid anchor and retime factor 0.1–10.")}
        return try transform(state,sceneId,selection,replaceExisting){time in Int(floor(Double(anchorMs)+Double(time-anchorMs)*factor+0.5))}
    }
    private static func transform(_ state:AdvancedAnimationState,_ sceneId:String,_ selection:Set<AdvancedTimelineKeyRef>,_ replaceExisting:Bool,_ convert:(Int)throws->Int)throws->AdvancedTimelineEdit{
        let s=try scene(state,sceneId),chosen=try picked(s,selection),byTrack=Dictionary(grouping:chosen,by:{$0.track.id});var resultSelection=Set<AdvancedTimelineKeyRef>()
        let tracks=try s.tracks.map{t -> AdvancedAnimationTrack in guard let items=byTrack[t.id]else{return t};var keys=Dictionary(uniqueKeysWithValues:t.keyframes.filter{!selection.contains(.init(trackId:t.id,timeMs:$0.timeMs))}.map{($0.timeMs,$0)}),moved=Set<Int>()
            for item in items{let at=try convert(item.key.timeMs);guard (0...s.durationMs).contains(at)else{throw EditError.invalid("Cannot move a keyframe outside the scene.")};guard moved.insert(at).inserted else{throw EditError.invalid("The retime collapses two selected keyframes to the same time.")};guard replaceExisting || keys[at]==nil else{throw EditError.invalid("A keyframe already exists at that destination; nothing was changed.")};var k=item.key;k.timeMs=at;keys[at]=k;resultSelection.insert(.init(trackId:t.id,timeMs:at))}
            var next=t;next.keyframes=keys.values.sorted{$0.timeMs<$1.timeMs};return next}
        return try updated(state,s,tracks,resultSelection)
    }
    /// Keep the original channel/target mapping, or explicitly retarget a
    /// clipboard from just one actual source target to another selected object.
    public static func paste(_ state:AdvancedAnimationState,sceneId:String,clipboard:AdvancedTimelineClipboard,atMs:Int,replaceExisting:Bool=false,targetId:String?=nil,targetKind:String?=nil)throws->AdvancedTimelineEdit{
        let s=try scene(state,sceneId);guard (1...maximumSelection).contains(clipboard.entries.count),(0...s.durationMs).contains(atMs),(targetId==nil)==(targetKind==nil)else{throw EditError.invalid("Clipboard is empty, too large, or outside the scene.")}
        if let id=targetId{guard animIDValid(id),let kind=targetKind,["object","layer"].contains(kind),Set(clipboard.entries.map{[$0.targetId,$0.targetKind]}).count==1 else{throw EditError.invalid("Retarget only a clipboard copied from one actual source target.")}}
        let destinations=clipboard.entries.map{Destination(id:targetId ?? $0.targetId,kind:targetKind ?? $0.targetKind,channel:$0.channel)}
        var order=[Destination](),grouped=[Destination:[AdvancedTimelineClipboardEntry]]();for (dest,entry) in zip(destinations,clipboard.entries){if grouped[dest]==nil{order.append(dest)};grouped[dest,default:[]].append(entry)}
        var tracks=s.tracks,selected=Set<AdvancedTimelineKeyRef>()
        for dest in order{guard let channel=AdvancedAnimationChannel(rawValue:dest.channel),animIDValid(dest.id),["object","layer"].contains(dest.kind)else{throw EditError.invalid("Invalid clipboard target or channel.")}
            let index=tracks.firstIndex{$0.targetId==dest.id && $0.targetKind==dest.kind && $0.channel==dest.channel};var t=index.map{tracks[$0]} ?? .init(targetId:dest.id,targetKind:dest.kind,channel:dest.channel,keyframes:[])
            var keys=Dictionary(uniqueKeysWithValues:t.keyframes.map{($0.timeMs,$0)}),pasted=Set<Int>()
            for v in grouped[dest] ?? []{let sum=atMs.addingReportingOverflow(v.offsetMs);guard !sum.overflow,v.offsetMs>=0,(0...s.durationMs).contains(sum.partialValue),animFinite(v.value,channel.minimum,channel.maximum),AdvancedAnimationEasing.isValid(v.easing,curve:v.timingCurve)else{throw EditError.invalid("Clipboard contains an invalid or out-of-scene key.")};let at=sum.partialValue
                guard pasted.insert(at).inserted else{throw EditError.invalid("Clipboard contains duplicate destination keys.")};guard replaceExisting || keys[at]==nil else{throw EditError.invalid("A keyframe already exists at that destination; nothing was changed.")};keys[at] = .init(timeMs:at,value:v.value,easing:v.easing,timingCurve:v.timingCurve);selected.insert(.init(trackId:t.id,timeMs:at))}
            t.keyframes=keys.values.sorted{$0.timeMs<$1.timeMs};if let index{tracks[index]=t}else{tracks.append(t)}
        }
        return try updated(state,s,tracks,selected)
    }
}
