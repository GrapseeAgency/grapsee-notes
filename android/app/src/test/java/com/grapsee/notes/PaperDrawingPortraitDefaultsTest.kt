package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperDrawingPortraitDefaultsTest {
    @Test fun newPaperSketchesOwnValidBlankDocumentAndStoredAppearance() {
        for(dark in listOf(false,true)) {
            val doc=paperDrawingDocument(dark)
            assertTrue(doc.isValid())
            assertEquals(1200,doc.width)
            assertEquals(1600,doc.height)
            assertEquals(if(dark)"#19192A"else"#FFFFFF",doc.background)
            assertEquals(if(dark)"#BA9CFF"else"#6923DA",doc.brush.color)
            assertFalse(doc.paperTexture)
            assertEquals("ink.fine",doc.brush.toolId)
            assertEquals(6.0,doc.brush.size,0.0)
            assertEquals("advanced.paper-studio-pen",doc.advancedBrushState?.selectedId)
            assertEquals(.47,requireNotNull(doc.brush.advancedBrush?.taper),0.0)
            assertEquals(2,doc.schemaVersion)
            assertTrue(doc.paperFeatures.orEmpty().contains("brush-geometry"))
            assertEquals(true,doc.advancedInputSettings?.pressureEnabled)
            assertEquals("eraser",doc.advancedInputSettings?.pencilDoubleTap)
            assertEquals("right",doc.advancedInputSettings?.drawingHand)
            assertTrue(doc.frames.flatMap{it.layers}.all{it.objects.isEmpty()})
            assertEquals(4,doc.favorites.size)
            assertTrue(doc.favorites.all{DrawingCatalog.find(it)!=null})
            assertEquals(doc,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(doc)))
        }
        assertEquals("#181B19",DrawingDocument().background)
        assertTrue(DrawingDocument().paperTexture)
    }
    @Test fun allEighteenStudioEntriesMapToUniqueGenuineRoutesAndTools() {
        assertEquals(AdvancedDrawingPage.entries.toSet(),paperDrawingWorkspaces.map{it.page}.toSet())
        assertEquals(18,paperDrawingWorkspaces.size)
        assertEquals(18,paperDrawingWorkspaces.map{it.favouriteId}.distinct().size)
        assertTrue(paperDrawingWorkspaces.all{DrawingCatalog.find(it.favouriteId)!=null})
    }
}
