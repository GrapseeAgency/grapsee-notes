package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class AdvancedTimelineGestureTest{
    @Test fun exactFrameSnapWhenEnabledOnly(){
        assertEquals(1083-1000,timelineLaneDelta(1000,78,24,true))
        assertEquals(78,timelineLaneDelta(1000,78,24,false))
        assertEquals(0,timelineLaneDelta(1001,0,24,true))
        assertEquals(-250,timelineLaneDelta(500,-248,60,true))
    }
    @Test fun manyArtworkPreviewsOneWriteOneUndoAndNoRepeatRelease(){
        val e=DrawingEngine(DrawingDocument(width=800,height=600))
        var s=AdvancedAnimationState.fromFrame(e.document.activeFrameId,durationMs=1000)!!
        s=s.upsertingKeyframe(s.activeSceneId,e.document.activeLayerId,"layer","opacity",200,.42,"ease-in")!!
        s=s.upsertingKeyframe(s.activeSceneId,e.document.activeLayerId,"layer","opacity",800,.91,"linear")!!
        assertTrue(e.setAdvancedAnimationState(s))
        val original=e.document;val ref=AdvancedTimelineKeyRef(s.activeScene.tracks.single().id,200)
        val down=TimelineDrag(original,s,setOf(ref),ref)
        (10..100 step 10).forEach{ms->assertEquals(200+ms,down.copy(delta=ms).proposed(e.document).selection.single().timeMs);assertSame(original,e.document)}
        assertThrows(IllegalArgumentException::class.java){down.copy(delta=600).proposed(e.document)}
        assertSame(original,e.document)
        val released=down.copy(delta=334)
        assertTrue(e.setAdvancedAnimationState(released.proposed(e.document).state))
        assertEquals(listOf(534,800),e.document.advancedAnimationState!!.activeScene.tracks.single().keyframes.map{it.timeMs})
        assertThrows(IllegalArgumentException::class.java){released.proposed(e.document)}
        assertTrue(e.undo());assertEquals(original,e.document)
    }
}
