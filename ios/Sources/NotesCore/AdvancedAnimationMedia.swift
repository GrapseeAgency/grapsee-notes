import Foundation

/// A render-only snapshot; apply isolated layer affines after masks/effects and before clipping/group blending.
public struct AdvancedAnimationRenderPlan:Sendable{
    public let document:DrawingDocument
    public let layerAffines:[String:AdvancedAffine]
    public let sample:AdvancedAnimationSample
}
/// Once-validated immutable source; reuse for playback and exports.
public struct AdvancedAnimationProjection:Sendable{
    fileprivate let source:DrawingDocument
    fileprivate let state:AdvancedAnimationState
    public func onionSamples(sceneId:String,timeMs:Int)->[AdvancedOnionSample]{
        guard var current=state.selectingScene(sceneId),let scene=current.activeScene else{return []}
        current.playheadMs=min(scene.durationMs,max(0,timeMs))
        return current.onionSamples()
    }
    public func project(sceneId:String,timeMs:Int)throws->AdvancedAnimationRenderPlan{
        try AdvancedAnimationMedia.projectPrepared(document:source,state:state,sceneId:sceneId,timeMs:timeMs)
    }
}
public enum AdvancedAnimationMedia{
    public enum AnimationError:LocalizedError{case invalid(String);public var errorDescription:String?{switch self{case .invalid(let s):return s}}}
    private static func pivot(_ d:DrawingDocument,_ o:DrawingObject)throws->GeometryPoint{
        let raw:DrawingPoint
        if let region=o.vectorRegion{let r=try AdvancedVector.bounds(region);raw=DrawingPoint(x:r.x+r.width*0.5,y:r.y+r.height*0.5)}
        else{guard let x=o.points.map({$0.x}).min(),let xx=o.points.map({$0.x}).max(),let y=o.points.map({$0.y}).min(),let yy=o.points.map({$0.y}).max()else{throw AnimationError.invalid("Artwork has no geometry.")};raw=DrawingPoint(x:(x+xx)*0.5,y:(y+yy)*0.5)}
        let p=o.advancedAffine?.map(raw) ?? raw
        return GeometryPoint(x:p.x*Double(d.width),y:p.y*Double(d.height))
    }
    private static func matrix(_ d:DrawingDocument,_ m:AdvancedEvaluatedMotion,_ origin:GeometryPoint)throws->AdvancedAffine{
        try AdvancedAffine.physical(width:d.width,height:d.height,translation:GeometryPoint(x:m.translationX*Double(d.width),y:m.translationY*Double(d.height)),scaleX:m.scaleX,scaleY:m.scaleY,rotation:m.rotation,skewX:0,skewY:0,pivot:origin)
    }
    public static func prepare(document:DrawingDocument,state:AdvancedAnimationState)throws->AdvancedAnimationProjection{
        guard document.isValid,state.isValid else{throw AnimationError.invalid("Drawing or animation state is invalid.")}
        let all=document.frames.flatMap{$0.layers}
        guard state.referencesExist(frameIds:Set(document.frames.map{$0.id}),objectIds:Set(all.flatMap{$0.objects}.map{$0.id}),layerIds:Set(all.map{$0.id}))else{throw AnimationError.invalid("Timeline references missing artwork or frames.")}
        return .init(source:document,state:state)
    }
    public static func project(document:DrawingDocument,state:AdvancedAnimationState,sceneId:String,timeMs:Int)throws->AdvancedAnimationRenderPlan{
        try prepare(document:document,state:state).project(sceneId:sceneId,timeMs:timeMs)
    }
    fileprivate static func projectPrepared(document:DrawingDocument,state:AdvancedAnimationState,sceneId:String,timeMs:Int)throws->AdvancedAnimationRenderPlan{
        guard let sample=state.evaluate(sceneId:sceneId,timeMs:timeMs),var frame=document.frames.first(where:{$0.id==sample.frameId})else{throw AnimationError.invalid("Scene not found.")}
        let objects=Dictionary(uniqueKeysWithValues:sample.motions.filter{$0.targetKind=="object"}.map{($0.targetId,$0)})
        let layers=Dictionary(uniqueKeysWithValues:sample.motions.filter{$0.targetKind=="layer"}.map{($0.targetId,$0)})
        var affines=[String:AdvancedAffine]()
        for i in frame.layers.indices{
            var layer=frame.layers[i]
            if let m=layers[layer.id]{
                let transform=try matrix(document,m,GeometryPoint(x:Double(document.width)*0.5,y:Double(document.height)*0.5))
                if transform != AdvancedAffine(){affines[layer.id]=transform};layer.opacity*=m.opacity
            }
            for j in layer.objects.indices{var o=layer.objects[j];guard let m=objects[o.id]else{continue}
                guard !["erase","blend"].contains(o.kind),!["canvas","region-cut"].contains(o.shape)else{throw AnimationError.invalid("Animate editable artwork or its full layer, not an isolated eraser/cut.")}
                let existing=o.advancedAffine ?? AdvancedAffine(),outer=try matrix(document,m,pivot(document,o)).after(existing)
                guard outer.isValid else{throw AnimationError.invalid("Animation transform exceeds the editable affine range.")}
                if outer != existing||m.opacity != 1{o.liftOrigin=nil}
                o.opacity*=m.opacity;o.advancedAffine=outer==AdvancedAffine() ? nil:outer
                layer.objects[j]=o // Validated source geometry/bytes are unchanged; only bounded affine and opacity are sampled.
            }
            frame.layers[i]=layer
        }
        var copy=document;copy.frames=copy.frames.map{$0.id==frame.id ? frame:$0};copy.activeFrameId=frame.id
        if !frame.layers.contains(where:{$0.id==copy.activeLayerId}){copy.activeLayerId=frame.layers.last!.id}
        copy.onionSkin=false
        return .init(document:copy,layerAffines:affines,sample:sample)
    }
}
