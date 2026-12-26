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

    @Test fun manualJumpIndicesAndTemplateShelvesUseTheActualTwentyCatalogEntries(){
        val catalog=parseNotePersonalizationCatalog(java.io.File("src/main/assets/note-personalization.json").readText())
        assertEquals(14,themeManualItemIndex(catalog.themes.size,2))
        assertEquals(24,themeManualItemIndex(catalog.themes.size,1))
        assertEquals(4,themeManualItemIndex(0,2))
        val shelves=catalog.templates.groupingBy{templateShelf(it.id)}.eachCount()
        assertEquals(mapOf(TemplateShelf.Plan to 7,TemplateShelf.Learn to 6,TemplateShelf.Life to 7),shelves)
        assertEquals(catalog.templates.size,shelves.values.sum())
    }
}
