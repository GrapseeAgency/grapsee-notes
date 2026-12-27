package com.grapsee.notes

/** A transient render-only copy. Layer affines are applied to the isolated masked/effected bitmap
 * before clipping/group blending. The original editable document must never be replaced by this plan. */
data class AdvancedAnimationRenderPlan(val document:DrawingDocument,val layerAffines:Map<String,AdvancedAffine>,val sample:AdvancedAnimationSample)
/** Validate one immutable session snapshot once; playback/export may reuse this prepared projector. */
class AdvancedAnimationProjection internal constructor(private val source:DrawingDocument,private val state:AdvancedAnimationState){
    fun onionSamples(sceneId:String,timeMs:Int):List<AdvancedOnionSample>{
        val current=state.selectingScene(sceneId)?:return emptyList()
        return current.copy(playheadMs=timeMs.coerceIn(0,current.activeScene.durationMs)).onionSamples()
    }
    fun project(sceneId:String,timeMs:Int)=AdvancedAnimationMedia.projectPrepared(source,state,sceneId,timeMs)
}
object AdvancedAnimationMedia{
    private fun pivot(document:DrawingDocument,o:DrawingObject):GeometryPoint{
        val region=o.vectorRegion
        val raw=if(region!=null){
            val r=AdvancedVector.bounds(region);DrawingPoint(r.x+r.width*.5,r.y+r.height*.5)
        }else DrawingPoint((o.points.minOf{it.x}+o.points.maxOf{it.x})*.5,(o.points.minOf{it.y}+o.points.maxOf{it.y})*.5)
        val q=o.advancedAffine?.map(raw)?:raw
        return GeometryPoint(q.x*document.width,q.y*document.height)
    }
    private fun matrix(document:DrawingDocument,m:AdvancedEvaluatedMotion,origin:GeometryPoint)=AdvancedAffine.physical(
        document.width,document.height,GeometryPoint(m.translationX*document.width,m.translationY*document.height),
        m.scaleX,m.scaleY,m.rotation,0.0,0.0,origin)
    fun prepare(document:DrawingDocument,state:AdvancedAnimationState):AdvancedAnimationProjection{
        require(document.isValid()&&state.isValid()){"Drawing or animation state is invalid."}
        val ids=document.frames.flatMap{it.layers};val allObjects=ids.flatMap{it.objects}
        require(state.referencesExist(document.frames.map{it.id}.toSet(),allObjects.map{it.id}.toSet(),ids.map{it.id}.toSet())){"Timeline refers to artwork or frames that no longer exist."}
        return AdvancedAnimationProjection(document,state)
    }
    fun project(document:DrawingDocument,state:AdvancedAnimationState,sceneId:String,timeMs:Int)=prepare(document,state).project(sceneId,timeMs)
    internal fun projectPrepared(document:DrawingDocument,state:AdvancedAnimationState,sceneId:String,timeMs:Int):AdvancedAnimationRenderPlan{
        val sample=state.evaluate(sceneId,timeMs)?:error("Scene does not exist.")
        val frame=document.frames.first{it.id==sample.frameId}
        val objects=sample.motions.filter{it.targetKind=="object"}.associateBy{it.targetId}
        val layers=sample.motions.filter{it.targetKind=="layer"}.associateBy{it.targetId}
        val affines=linkedMapOf<String,AdvancedAffine>()
        val updated=frame.copy(layers=frame.layers.map{layer->
            val layerMotion=layers[layer.id]
            if(layerMotion!=null){
                val transform=matrix(document,layerMotion,GeometryPoint(document.width*.5,document.height*.5))
                if(transform!=AdvancedAffine())affines[layer.id]=transform
            }
            layer.copy(opacity=layer.opacity*(layerMotion?.opacity?:1.0),objects=layer.objects.map objectMap@{o->
                val m=objects[o.id]?:return@objectMap o
                require(o.kind !in setOf("erase","blend")&&o.shape !in setOf("canvas","region-cut")){"Animate editable artwork or its full layer, not an isolated eraser/cut."}
                val outer=matrix(document,m,pivot(document,o)).after(o.advancedAffine?:AdvancedAffine())
                require(outer.isValid()){"Animation transform exceeds the editable affine range."}
                val changed=o.copy(opacity=o.opacity*m.opacity,advancedAffine=outer.takeUnless{it==AdvancedAffine()},liftOrigin=if(outer==(o.advancedAffine?:AdvancedAffine())&&m.opacity==1.0)o.liftOrigin else null)
                // Source image bytes/geometry already validated by preparation. Only finite bounded affine
                // and opacity changed; do not re-check a multi-megabyte PNG CRC at every playback sample.
                changed
            })
        })
        val selected=if(updated.layers.any{it.id==document.activeLayerId})document.activeLayerId else updated.layers.last().id
        val copy=document.copy(frames=document.frames.map{if(it.id==frame.id)updated else it},activeFrameId=frame.id,activeLayerId=selected,onionSkin=false)
        return AdvancedAnimationRenderPlan(copy,affines,sample)
    }
}
