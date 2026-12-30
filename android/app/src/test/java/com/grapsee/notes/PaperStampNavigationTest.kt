package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperStampNavigationTest{
    @Test fun sessionChoicesSurviveReturnWithoutEditingArtworkAndDoNotCrossEngines(){
        val engine=DrawingEngine(DrawingDocument())
        val other=DrawingEngine(engine.document)
        val original=engine.document
        val before=PaperStampChoiceMemory.current(engine)
        assertEquals("k6",before.key)
        assertEquals(engine.brush.size,before.size,0.0)
        val changed=PaperStampChoices("k2",137.0,.61,true)
        PaperStampChoiceMemory.remember(engine,changed)
        assertEquals(changed,PaperStampChoiceMemory.current(engine))
        assertEquals(before,PaperStampChoiceMemory.current(other))
        assertSame(original,engine.document)
        assertFalse(engine.canUndo);assertFalse(engine.canRedo)
    }
    @Test fun actualPendingPlacementGuardBlocksOnlyPaperStampNavigation(){
        var routes=0;var blocked=0
        fun tryRoute(paper:Boolean,placementActive:Boolean)=withPaperStampNavigation(paper,placementActive,{blocked++},{routes++})
        // Current transaction ownership, not the stale displayed tab.
        assertFalse(tryRoute(true,true));assertEquals(0,routes);assertEquals(1,blocked)
        assertFalse(tryRoute(true,true));assertEquals(0,routes);assertEquals(2,blocked)
        assertTrue(tryRoute(true,false));assertTrue(tryRoute(false,true))
        assertEquals(2,routes);assertEquals(2,blocked)
    }
    @Test fun invalidChoiceDoesNotReplaceCurrentSession(){
        val engine=DrawingEngine(DrawingDocument());val old=PaperStampChoiceMemory.current(engine)
        assertThrows(IllegalArgumentException::class.java){PaperStampChoiceMemory.remember(engine,old.copy(opacity=Double.NaN))}
        assertEquals(old,PaperStampChoiceMemory.current(engine))
        assertFalse(engine.canUndo)
    }
}
