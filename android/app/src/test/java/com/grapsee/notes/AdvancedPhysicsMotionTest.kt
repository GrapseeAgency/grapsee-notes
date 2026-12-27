package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject
import kotlin.math.*

class AdvancedPhysicsMotionTest{
    private fun track(settings:AdvancedPhysicsMotionSettings,start:Int=0,end:Int=3000)=AdvancedAnimationTrack(targetId="shape",targetKind="object",channel="translation-y",keyframes=AdvancedPhysicsMotion.keyframes(start,end,settings))
    @Test fun actualAnalyticGravityBounceAndRestitution(){
        val t=track(AdvancedPhysicsMotionSettings(destination=.5,gravity=1.0,restitution=.5),100,3100)
        assertTrue(t.isValid(3100));assertEquals(100,t.keyframes.first().timeMs);assertEquals(3100,t.keyframes.last().timeMs)
        for((ms,v) in listOf(100 to 0.0,600 to .125,1100 to .5,1600 to .375,2100 to .5,2350 to .46875,2600 to .5))assertEquals("Analytic collision/apex $ms",v,t.valueAt(ms),1e-8)
        assertTrue(t.keyframes.all{it.value<=.5&&it.easing=="linear"})
        val rest=track(AdvancedPhysicsMotionSettings(startValue=.6,destination=.6,initialVelocity=-1.0,gravity=2.0,restitution=0.0))
        assertEquals(.35,rest.valueAt(500),1e-8);assertEquals(.6,rest.valueAt(1000),1e-8);assertEquals(.6,rest.valueAt(2500),1e-8)
        val impact=track(AdvancedPhysicsMotionSettings(startValue=.6,destination=.6,initialVelocity=1.0,gravity=2.0,restitution=.5))
        assertEquals(.5375,impact.valueAt(250),1e-8);assertEquals(.6,impact.valueAt(500),1e-8)
    }
    @Test fun undampedCriticalAndOverdampedSpringClosedFormOracles(){
        val u=track(AdvancedPhysicsMotionSettings(kind="damped-spring",startValue=.4,destination=0.0,frequencyHz=1.0,dampingRatio=0.0),end=1000)
        for((ms,value) in listOf(0 to .4,250 to 0.0,500 to -.4,750 to 0.0,1000 to .4))assertEquals(value,u.valueAt(ms),1e-8)
        // Unit natural frequency omega=1: closed form x(t)=0.5(1+t)e^-t for critical damping.
        val critical=track(AdvancedPhysicsMotionSettings(kind="damped-spring",startValue=.5,destination=0.0,frequencyHz=1/(2*PI),dampingRatio=1.0),end=2000)
        assertEquals(exp(-1.0),critical.valueAt(1000),1e-8);assertEquals(1.5*exp(-2.0),critical.valueAt(2000),1e-8)
        val over=track(AdvancedPhysicsMotionSettings(kind="damped-spring",startValue=.5,destination=0.0,frequencyHz=1/(2*PI),dampingRatio=2.0),end=2000)
        val expected=.5*exp(-2.0)*(cosh(sqrt(3.0))+2/sqrt(3.0)*sinh(sqrt(3.0)))
        assertEquals(expected,over.valueAt(1000),1e-8);assertTrue(over.keyframes.zipWithNext().all{it.first.value>=it.second.value})
    }
    @Test fun adaptiveInterpolationMatchesIndependentAnalyticValuesAtEveryMillisecond(){
        val ballistic=track(AdvancedPhysicsMotionSettings(destination=2.0,gravity=2.0,sampleHz=12),end=600)
        assertTrue(ballistic.keyframes.size>9)
        for(ms in 0..600){val t=ms/1000.0;assertEquals(t*t,ballistic.valueAt(ms),.00105)}
        val spring=track(AdvancedPhysicsMotionSettings(kind="damped-spring",startValue=.3,destination=0.0,frequencyHz=4.0,dampingRatio=0.0,sampleHz=12),end=1000)
        assertTrue(spring.keyframes.size>13&&spring.keyframes.size<=512)
        for(ms in 0..1000){assertEquals("Spring $ms",.3*cos(8*PI*ms/1000),spring.valueAt(ms),.0011)}
    }
    @Test fun boundedAndConflictSafeTimelineBakePreservesOtherData(){
        val base=AdvancedAnimationState.fromFrame("paper",durationMs=5000)!!;val id=base.activeSceneId
        var old=base.upsertingKeyframe(id,"shape","object","translation-y",0,.1,"hold")!!
        old=old.upsertingKeyframe(id,"shape","object","translation-y",2000,.2,"ease-out")!!.upsertingKeyframe(id,"shape","object","translation-y",5000,.3,"linear")!!
        old=old.upsertingKeyframe(id,"shape","object","opacity",0,.8,"hold")!!
        val originalTrack=old.activeScene.tracks.first{it.channel=="translation-y"};val settings=AdvancedPhysicsMotionSettings(destination=.8)
        assertThrows(IllegalArgumentException::class.java){AdvancedPhysicsMotion.bake(old,id,"shape","object","translation-y",1000,3000,settings)}
        val baked=AdvancedPhysicsMotion.bake(old,id,"shape","object","translation-y",1000,3000,settings,true)
        val after=baked.activeScene.tracks.first{it.channel=="translation-y"};assertEquals(originalTrack.id,after.id)
        assertEquals(originalTrack.keyframes.first(),after.keyframes.first());assertEquals(originalTrack.keyframes.last(),after.keyframes.last());assertEquals(old.activeScene.tracks.last(),baked.activeScene.tracks.last())
        assertTrue(baked.isValid());assertEquals(baked,AdvancedAnimationCodec.decode(JSONObject(AdvancedAnimationCodec.encode(baked).toString())))
        assertEquals(.8,baked.evaluate(id,1500)!!.motions.single().opacity,1e-9);assertEquals(.1,old.evaluate(id,1500)!!.motions.single().translationY,1e-9)
        assertThrows(IllegalArgumentException::class.java){AdvancedPhysicsMotion.bake(old,id,"shape","object","rotation",1000,3000,settings)}
        assertThrows(IllegalArgumentException::class.java){AdvancedPhysicsMotion.bake(old,id,"shape","object","translation-x",1000,6000,settings)}
        assertThrows(IllegalArgumentException::class.java){AdvancedPhysicsMotion.keyframes(0,120000,settings)}
        assertThrows(IllegalArgumentException::class.java){AdvancedPhysicsMotion.keyframes(0,3000,settings.copy(startValue=-2.9,initialVelocity=-2.0,gravity=1.0))}
        assertThrows(IllegalArgumentException::class.java){AdvancedPhysicsMotion.keyframes(0,1000,settings.copy(kind="damped-spring",startValue=2.95,destination=2.95,initialVelocity=6.0,frequencyHz=.1))}
        assertThrows(IllegalArgumentException::class.java){AdvancedPhysicsMotion.keyframes(0,1000,settings.copy(gravity=Double.NaN))}
    }
    @Test fun actualDrawingEngineProjectionAndOneUndoForBothObjectAndLayer(){
        val e=DrawingEngine(DrawingDocument(width=256,height=128));val art=DrawingObject(kind="shape",toolId="shape.rectangle",shape="rectangle",points=listOf(DrawingPoint(.2,.2),DrawingPoint(.4,.4)))
        assertTrue(e.insertObjects(listOf(art)));val initial=AdvancedAnimationState.fromFrame(e.document.activeFrameId,durationMs=2000)!!
        assertTrue(e.setAdvancedAnimationState(initial));val before=e.document;val settings=AdvancedPhysicsMotionSettings(destination=.5,gravity=1.0,restitution=.5)
        val state=AdvancedPhysicsMotion.bake(initial,initial.activeSceneId,art.id,"object","translation-y",0,2000,settings)
        assertTrue(e.setAdvancedAnimationState(state));assertEquals(art,e.document.activeLayer.objects.single())
        val projected=AdvancedAnimationMedia.project(e.document,state,state.activeSceneId,500)
        assertEquals(.125,projected.document.activeLayer.objects.single().advancedAffine!!.ty,1e-9);assertEquals(0.0,projected.document.activeLayer.objects.single().advancedAffine!!.tx,1e-9)
        assertTrue(e.undo());assertEquals(before,e.document);assertTrue(e.redo());assertEquals(state,e.advancedAnimationState)
        val saved=e.document;val layered=AdvancedPhysicsMotion.bake(state,state.activeSceneId,e.document.activeLayerId,"layer","translation-x",0,2000,settings)
        assertTrue(e.setAdvancedAnimationState(layered));val plan=AdvancedAnimationMedia.project(e.document,layered,layered.activeSceneId,500)
        assertEquals(.125,plan.layerAffines.getValue(e.document.activeLayerId).tx,1e-9);assertEquals(art,e.document.activeLayer.objects.single())
        assertTrue(e.undo());assertEquals(saved,e.document)
        val invalid=AdvancedPhysicsMotion.bake(state,state.activeSceneId,"missing-target","object","translation-y",0,1000,settings)
        assertFalse(e.setAdvancedAnimationState(invalid));assertEquals(saved,e.document)
    }
}
