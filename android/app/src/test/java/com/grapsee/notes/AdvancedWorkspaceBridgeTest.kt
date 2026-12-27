package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test

class AdvancedWorkspaceBridgeTest{
    @Test fun actualColourPaletteAndBrushPreferencesPersist(){
        val e=DrawingEngine();val old=e.document
        assertNull(old.advancedColourState);e.setBrush(color="#112233");assertNull(e.document.advancedColourState)
        assertTrue(e.setAdvancedForeground("#b35d45",.48));assertEquals("#B35D45",e.brush.color);assertEquals(.48,e.brush.opacity,0.0)
        assertTrue(e.setAdvancedBackgroundColor("#445566"));assertEquals("#445566",e.document.secondaryColor)
        assertTrue(e.swapAdvancedColours());assertEquals("#445566",e.brush.color);assertEquals("#B35D45",e.document.secondaryColor)
        assertTrue(e.saveAdvancedPalette("Forest",listOf("#112233","#779966","#995533")))
        val id=e.advancedColourState.savedPalettes.single().id
        assertTrue(e.applyAdvancedPalette(id));assertEquals("#112233",e.brush.color);assertEquals("#779966",e.document.secondaryColor)
        e.setBrush(color="#AABBCC");assertEquals("#AABBCC",e.advancedColourState.recentColors.first())
        assertTrue(e.applyAdvancedPalette(AdvancedColourMath.libraryPalettes.first().id))
        assertTrue(e.clearAdvancedRecentColours());assertTrue(e.advancedColourState.recentColors.isEmpty())
        assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)))
        assertTrue(e.removeAdvancedPalette(id));assertTrue(e.advancedColourState.savedPalettes.isEmpty())
    }
    @Test fun measuredPaperDpiDimensionsAndUndoAreActual(){
        val e=DrawingEngine();val old=e.document
        assertTrue(e.setAdvancedPaperSurface("parchment",true));assertEquals("#E2C48D",e.document.background);assertEquals("parchment",e.document.advancedPaperSurface)
        val material=e.document
        assertTrue(e.setAdvancedPaperPreset("a4",300));assertEquals(3508,e.document.width);assertEquals(2480,e.document.height);assertEquals(300,e.document.resolutionDpi)
        assertTrue(e.undo());assertEquals(material,e.document)
        assertFalse(e.setAdvancedPaperPreset("a3",300));assertEquals(material,e.document)
        assertTrue(e.setAdvancedPaperSurface("smooth"));assertFalse(e.document.paperTexture)
        assertTrue(e.undo());assertEquals(material,e.document)
        assertTrue(e.undo());assertEquals(old,e.document)
        val legacy=DrawingDocumentCodec.encode(old);assertFalse(legacy.contains("advancedPaperSurface"));assertFalse(legacy.contains("advancedColourState"))
    }
}
