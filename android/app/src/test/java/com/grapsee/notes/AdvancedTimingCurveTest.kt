package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject

class AdvancedTimingCurveTest{
    private val rootCurve=AdvancedTimingCurve(0.0,1.0/3,0.0,2.0/3) // x=t^3, y=t
    private val cubeCurve=AdvancedTimingCurve(1.0/3,0.0,2.0/3,0.0) // x=t, y=t^3
    @Test fun independentlyAnalyticMonotonicTimeSolvingAndBounds(){
        assertTrue(rootCurve.isValid());assertEquals(.5,rootCurve.value(.125)!!,1e-10)
        assertEquals(.125,cubeCurve.value(.5)!!,1e-10);assertEquals(0.0,rootCurve.value(0.0)!!,0.0);assertEquals(1.0,rootCurve.value(1.0)!!,0.0)
        var previous=0.0
        for(i in 0..1000){val t=i/1000.0;val actual=rootCurve.value(t)!!;assertTrue(actual>=previous);assertEquals(Math.cbrt(t),actual,1e-9);previous=actual}
        assertFalse(AdvancedTimingCurve(.8,.2,.2,.8).isValid());assertFalse(AdvancedTimingCurve(.2,.8,.8,.2).isValid());assertFalse(AdvancedTimingCurve(.2,Double.NaN,.8,1.0).isValid())
        assertNull(AdvancedAnimationEasing.value("custom",.5));assertNull(AdvancedAnimationEasing.value("linear",.5,rootCurve));assertEquals(.5,AdvancedAnimationEasing.value("linear",.5)!!,0.0)
    }
    @Test fun realProjectedTimingPersistsInKeysClipboardRetimeAndArtworkUndo(){
        val engine=DrawingEngine(DrawingDocument(width=1024,height=640))
        assertTrue(engine.insertAdvancedVector(GeometryRegion(listOf(DrawingGeometry.shape("rectangle",GeometryRect(50.0,60.0,120.0,80.0)))),AdvancedVectorStyle(fillColor="#AA4422",strokeColor=null)))
        val layer=engine.document.activeLayerId
        var state=AdvancedAnimationState.fromFrame(engine.document.activeFrameId,durationMs=3000)!!;val scene=state.activeSceneId
        state=state.upsertingKeyframe(scene,layer,"layer","translation-y",0,0.0,"linear")!!
        state=state.upsertingKeyframe(scene,layer,"layer","translation-y",1000,.2,"linear")!!
        val track=state.activeScene.tracks.single();val picked=setOf(AdvancedTimelineKeyRef(track.id,0))
        assertTrue(engine.setAdvancedAnimationState(state));val before=engine.document
        val edit=AdvancedTimelineEditing.setInterpolation(state,scene,picked,"custom",rootCurve)
        assertTrue(engine.setAdvancedAnimationState(edit.state));val after=engine.document
        val plan=AdvancedAnimationMedia.prepare(after,edit.state).project(scene,125)
        assertEquals(.1,plan.layerAffines.getValue(layer).ty,1e-10)
        assertEquals(before.activeLayer.objects,plan.document.activeLayer.objects)
        assertTrue(engine.undo());assertEquals(before,engine.document);assertTrue(engine.redo());assertEquals(after,engine.document)
        assertEquals(after,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(after)))
        val clip=AdvancedTimelineEditing.copy(edit.state,scene,picked+AdvancedTimelineKeyRef(track.id,1000))
        assertEquals(rootCurve,clip.entries.first().timingCurve);assertNull(clip.entries.last().timingCurve)
        val pasted=AdvancedTimelineEditing.paste(edit.state,scene,clip,1500);assertEquals(rootCurve,pasted.state.activeScene.tracks.single().keyframes.first{it.timeMs==1500}.timingCurve)
        val moved=AdvancedTimelineEditing.move(pasted.state,scene,setOf(AdvancedTimelineKeyRef(track.id,1500)),200)
        assertEquals(rootCurve,moved.state.activeScene.tracks.single().keyframes.first{it.timeMs==1700}.timingCurve)
        val scaled=AdvancedTimelineEditing.scale(moved.state,scene,setOf(AdvancedTimelineKeyRef(track.id,1700)),0,.5)
        assertEquals(rootCurve,scaled.state.activeScene.tracks.single().keyframes.first{it.timeMs==850}.timingCurve)
        assertThrows(IllegalArgumentException::class.java){AdvancedTimelineEditing.setInterpolation(state,scene,picked,"custom")}
        val reset=AdvancedTimelineEditing.setInterpolation(edit.state,scene,picked,"ease-in",null)
        assertNull(reset.state.activeScene.tracks.single().keyframes.first().timingCurve)
        assertEquals("ease-in",reset.state.activeScene.tracks.single().keyframes.first().easing)
    }
    @Test fun customMotionPathAndInvalidWireAreRealAndStrict(){
        val engine=DrawingEngine();val state=AdvancedAnimationState.fromFrame(engine.document.activeFrameId,durationMs=2000)!!
        val path=AdvancedMotionPath(targetId=engine.document.activeLayerId,targetKind="layer",startMs=0,endMs=1000,easing="custom",segments=listOf(AdvancedMotionSegment(AdvancedMotionPoint(0.0,0.0),AdvancedMotionPoint(.1,0.0),AdvancedMotionPoint(.2,0.0),AdvancedMotionPoint(.3,0.0))),timingCurve=rootCurve)
        assertTrue(path.isValid(2000));assertEquals(.15,path.pointAt(125).x,1e-9);assertNull(state.settingMotionPath(state.activeSceneId,path.copy(timingCurve=null)))
        val revised=state.settingMotionPath(state.activeSceneId,path)!!;assertEquals(revised,AdvancedAnimationCodec.decode(AdvancedAnimationCodec.encode(revised)))
        val wire=AdvancedAnimationCodec.encode(revised)
        wire.getJSONArray("scenes").getJSONObject(0).getJSONArray("motionPaths").getJSONObject(0).getJSONObject("timingCurve").put("x1","0")
        assertThrows(IllegalArgumentException::class.java){AdvancedAnimationCodec.decode(wire)}
        assertFalse(AdvancedAnimationCodec.encode(state).toString().contains("timingCurve"))
    }
}
