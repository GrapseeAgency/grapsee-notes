package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperSelectionInspectorStateTest {
    @Test fun currentCountOwnerUsesExactRasterReferenceEvenWithSamePixels(){
        val pixels=IntArray(128*128){-1}
        val first=DrawingRasterSelection(128,128,pixels)
        val replacement=DrawingRasterSelection(128,128,pixels)
        assertEquals(first,replacement);assertNotSame(first,replacement)
        assertEquals(PaperSelectionRasterOwner(first),PaperSelectionRasterOwner(first))
        assertNotEquals(PaperSelectionRasterOwner(first),PaperSelectionRasterOwner(replacement))
        assertNotEquals(PaperSelectionRasterOwner(first),PaperSelectionRasterOwner(null))
        assertEquals(PaperSelectionRasterOwner(null),PaperSelectionRasterOwner(null))
    }
    @Test fun actualAsynchronousSelectionReceiptRefreshesInspectorWithoutEditingDrawing(){
        val engine=DrawingEngine(DrawingDocument(width=128,height=128))
        assertTrue(engine.setAdvancedSelection(mode="freehand",combine="add",feather=4.0))
        val original=engine.document
        val options=engine.advancedSelectionSettings
        val empty=paperSelectionInspectorState(engine)
        assertFalse(empty.selected);assertNull(empty.raster)
        val points=listOf(DrawingPoint(.2,.2),DrawingPoint(.7,.2),DrawingPoint(.7,.7),DrawingPoint(.2,.7))
        val region=requireNotNull(AdvancedSelection.prepare(null,requireNotNull(AdvancedSelection.shape(128,128,"freehand",points)),options))
        assertTrue(engine.installAdvancedSelection(null,options,region))
        val observed=paperSelectionInspectorState(engine)
        assertTrue(observed.selected);assertSame(region,observed.raster);assertFalse(observed.objectsSelected)
        assertFalse(empty.selected);assertEquals(original,engine.document)
        val wrong=DrawingRasterSelection(128,128,IntArray(128*128){-1})
        assertFalse(engine.installAdvancedSelection(null,options,wrong));assertSame(region,paperSelectionInspectorState(engine).raster)
        engine.clearSelection()
        val cleared=paperSelectionInspectorState(engine)
        assertFalse(cleared.selected);assertNull(cleared.raster);assertSame(region,observed.raster);assertEquals(original,engine.document)
    }
}
