package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperStylusCurrentFieldTest{
    @Test fun oldComposedSnapshotReproducesLostSiblingRealModelSettings(){
        val engine=DrawingEngine(paperDrawingDocument(false))
        val initial=engine.advancedInputSettings
        assertTrue(initial.pressureEnabled!=false&&initial.tiltEnabled!=false&&initial.palmRejection)
        // Exact old callback sequence: separate controls captured one
        // immutable composition, each copied and replaced the full settings.
        assertTrue(engine.setAdvancedInputSettings(initial.copy(pressureEnabled=false)))
        assertTrue(engine.setAdvancedInputSettings(initial.copy(tiltEnabled=false)))
        assertTrue(engine.setAdvancedInputSettings(initial.copy(palmRejection=false)))
        assertEquals(initial.pressureEnabled,engine.advancedInputSettings.pressureEnabled)
        assertEquals(initial.tiltEnabled,engine.advancedInputSettings.tiltEnabled)
        assertFalse(engine.advancedInputSettings.palmRejection)
    }
    @Test fun currentIndependentFieldsPreserveAllOtherSettingsAndArtwork(){
        val engine=DrawingEngine(paperDrawingDocument(false))
        val frames=engine.document.frames;val initial=engine.advancedInputSettings
        assertTrue(updatePaperStylusField(engine){it.copy(pressureEnabled=false)})
        assertTrue(updatePaperStylusField(engine){it.copy(tiltEnabled=false)})
        assertTrue(updatePaperStylusField(engine){it.copy(palmRejection=false)})
        assertEquals(initial.copy(pressureEnabled=false,tiltEnabled=false,palmRejection=false),engine.advancedInputSettings)
        assertTrue(updatePaperStylusField(engine){it.copy(drawingHand="left")})
        assertEquals(initial.copy(pressureEnabled=false,tiltEnabled=false,palmRejection=false,drawingHand="left"),engine.advancedInputSettings)
        assertEquals(frames,engine.document.frames)
    }
}
