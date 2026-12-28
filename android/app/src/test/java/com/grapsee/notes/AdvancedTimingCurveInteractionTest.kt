package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedTimingCurveInteractionTest{
    @Test fun handleDragUsesItsRealFittedGraphInvertsYAndClampsWithoutCrossing(){
        val s=TimingCurveSpace(500.0,180.0,12.0);val flat=AdvancedTimingCurve.easeInOut
        assertEquals(1,s.hit(flat,s.px(.42)+8,s.py(0.0)-4,22.0,2));assertNull(s.hit(flat,s.px(.46),s.py(.52),18.0,1))
        val first=s.dragged(flat,1,-95.2,-78.0)
        assertEquals(.22,first.x1,1e-9);assertEquals(.5,first.y1,1e-9)
        val tight=s.dragged(first,2,-1000.0,1200.0)
        assertTrue(tight.isValid());assertEquals(tight.x1,tight.x2,0.0);assertEquals(tight.y1,tight.y2,0.0)
        assertEquals(2,s.hit(tight,s.px(tight.x2),s.py(tight.y2),15.0,2))
        assertSame(flat,s.dragged(flat,1,Double.NaN,0.0));assertTrue(first.value(.5)!!>flat.value(.5)!!)
    }
    @Test fun selectedCurveDraftIsStaleSafeChangesRealTracksOneUndoAndPreservesNumericEdits(){
        val e=DrawingEngine(DrawingDocument(width=1024,height=640));val layer=e.document.activeLayerId
        var state=AdvancedAnimationState.fromFrame(e.document.activeFrameId,durationMs=1000)!!;val scene=state.activeSceneId
        for(channel in listOf("translation-x","translation-y")){
            state=state.upsertingKeyframe(scene,layer,"layer",channel,0,0.0,"linear")!!
            state=state.upsertingKeyframe(scene,layer,"layer",channel,1000,1.0,"linear")!!
        }
        assertTrue(e.setAdvancedAnimationState(state));val before=e.document
        val refs=state.activeScene.tracks.map{AdvancedTimelineKeyRef(it.id,0)}.toSet()
        val curve=AdvancedTimingCurve(.08,.72,.48,.89)
        val request=TimingCurveRequest(before,state,scene,refs,"custom",AdvancedTimingCurve.easeInOut)
        val proposed=request.edit(e.document,"custom",curve)!!
        assertSame(before,e.document);assertNotNull(request.segment()) // a discarded preview did not alter the canvas/history
        for(t in proposed.state.activeScene.tracks){
            assertEquals(curve.value(.5)!!,t.valueAt(500),1e-10);assertEquals(curve,t.keyframes.first().timingCurve)
            assertEquals("linear",t.keyframes.last().easing);assertNull(t.keyframes.last().timingCurve)
        }
        assertTrue(e.setAdvancedAnimationState(proposed.state));val applied=e.document
        assertEquals(applied,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(applied)))
        assertThrows(IllegalArgumentException::class.java){request.edit(e.document,"linear",null)}
        assertTrue(e.undo());assertEquals(before,e.document);assertTrue(e.redo());assertEquals(applied,e.document)
        val x=proposed.state.activeScene.tracks.first();val key=x.keyframes.first()
        val numeric=proposed.state.upsertingKeyframe(scene,layer,"layer",x.channel,0,.25,key.easing,key.timingCurve)!!
        assertEquals(curve,numeric.activeScene.tracks.first{it.id==x.id}.keyframes.first().timingCurve)
        val preset=AdvancedTimelineEditing.setInterpolation(numeric,scene,refs,"hold",null)
        assertTrue(preset.state.activeScene.tracks.all{it.keyframes.first().timingCurve==null&&it.valueAt(500)==it.keyframes.first().value})
        assertNull(request.copy(selection=emptySet()).edit(before,"custom",curve))
    }
}
