package com.grapsee.notes

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class NoteChooserIconTest {
    @Test fun everyRealTemplateHasOneDistinctSemanticPictogram(){
        val catalog=parseNotePersonalizationCatalog(File("src/main/assets/note-personalization.json").readText())
        assertEquals(20,catalog.templates.size)
        assertEquals(20,catalog.templates.map{templateArtworkGlyph(it.id)}.distinct().size)
        assertEquals(TemplateArtworkGlyph.Grocery,templateArtworkGlyph("grocery-list"))
        assertEquals(TemplateArtworkGlyph.Budget,templateArtworkGlyph("budget-plan"))
        assertEquals(TemplateArtworkGlyph.Research,templateArtworkGlyph("research-brief"))
        assertThrows(IllegalStateException::class.java){templateArtworkGlyph("unsupported-fake-template")}
    }
}
