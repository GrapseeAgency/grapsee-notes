package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class NoteChooserInteractionTest {
    @Test fun arbitraryRgbMixAlwaysCreatesCanonicalHex(){
        assertEquals("#000000",noteRgbHex(0,0,0))
        assertEquals("#FFFFFF",noteRgbHex(255,255,255))
        assertEquals("#2A80C8",noteRgbHex(42,128,200))
        assertEquals("#00FF10",noteRgbHex(-1,999,16))
        assertEquals("#A10B0C",canonicalNoteColor(noteRgbHex(161,11,12)))
    }
    @Test fun onlyActualNewImportRevisionMayReplaceTheManualStage(){
        // Rotation, picker cancel, and stale candidate have the same handled
        // revision and must never override manually selected preset/Automatic.
        assertFalse(shouldStageImportedCover(7,7,true))
        assertFalse(shouldStageImportedCover(7,7,false))
        assertFalse(shouldStageImportedCover(7,8,false))
        assertTrue(shouldStageImportedCover(7,8,true))
        // A reimport of identical image is still a real fresh revision.
        assertTrue(shouldStageImportedCover(8,9,true))
    }
}
