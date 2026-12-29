package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperDrawingWorkspaceModelTest {
    @Test fun suppliedNotebookSwatchesAreRealInkChoicesNotSavedUserData() {
        assertEquals(18,paperNotebookSwatches.size)
        assertEquals(18,paperNotebookSwatches.distinct().size)
        assertTrue(paperNotebookSwatches.all{AdvancedColourMath.canonical(it)==it})
        val engine=DrawingEngine(paperDrawingDocument(false))
        paperNotebookSwatches.forEach{hex->assertTrue(engine.setAdvancedForeground(hex))}
        assertEquals(paperNotebookSwatches.reversed(),engine.advancedColourState.recentColors)
        assertEquals(paperNotebookSwatches.last(),engine.brush.color)
        assertTrue(engine.advancedColourState.savedPalettes.isEmpty())
        val decoded=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document))
        assertEquals(engine.document,decoded)
    }

    @Test fun brushTestDocumentIsIsolatedAndDoesNotModifySourceMarksOrHistory() {
        val source=DrawingEngine(paperDrawingDocument(false))
        val profile=source.advancedBrushState.selectedProfile
        val before=source.document
        val pad=DrawingEngine(DrawingDocument(width=1200,height=675,background="#FFFFFF",paperTexture=false,
            brush=DrawingBrushPreset(name=profile.name,toolId=profile.baseToolId,size=profile.settings.size,
                color=source.brush.color,advancedBrush=profile.settings),advancedBrushState=source.advancedBrushState))
        assertTrue(pad.updateAdvancedBrushSettings(profile.settings.copy(size=18.0)))
        assertTrue(pad.begin(DrawingPoint(.15,.25)))
        pad.append(DrawingPoint(.7,.56))
        assertTrue(pad.end())
        assertTrue(pad.document.activeLayer.objects.isNotEmpty())
        assertEquals(before,source.document)
        assertFalse(source.canUndo)
    }
}
