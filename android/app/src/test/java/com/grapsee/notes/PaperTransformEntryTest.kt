package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

/** Same genuine model entry helper as the Paper Transform landing. A tap
 * on existing image content must be selection, not a new brush object. */
class PaperTransformEntryTest {
    private val png="iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAfElEQVR4nBXK2UJBUQBA0WPIVCGhUAohc2Ya9P9fda3zsPbTDiGEJIQUaTJkuSFHnlCQIiVuueOeMpU4VOWBGo/UadDkKQ7P0qJNhxde6fIWh3fp0WfAB0NGjOPwKROmzJizYMkqDl+yZsOWHXsOHONwkjPf/PDLHxf+kysuRUehWLgGmgAAAABJRU5ErkJggg=="
    private fun source():DrawingDocument{
        val image=DrawingObject(kind="image",toolId="import.image",points=listOf(DrawingPoint(.247,.18),DrawingPoint(.753,.826)),imageBase64=png)
        val layer=DrawingLayer(objects=listOf(image));val frame=DrawingFrame(layers=listOf(layer))
        return DrawingDocument(width=1004,height=564,brush=DrawingBrushPreset(toolId="ink.fine",size=6.0),
            frames=listOf(frame),activeFrameId=frame.id,activeLayerId=layer.id)
    }

    @Test fun actualPaperEntrySelectsExistingArtworkWithoutInkOrHistoryThenRealTransformUndoes(){
        val engine=DrawingEngine(source())
        val original=engine.document.activeLayer.objects.single()
        assertEquals("ink.fine",engine.toolId);assertFalse(engine.canUndo);assertTrue(engine.selection.isEmpty())
        assertTrue(preparePaperTransformEntry(engine))
        assertEquals("transform.move",engine.toolId);assertEquals(listOf(original),engine.document.activeLayer.objects)
        assertTrue(engine.selection.isEmpty());assertFalse(engine.canUndo)
        assertTrue(engine.begin(DrawingPoint(.5,.5)));assertTrue(engine.end())
        assertEquals(setOf(original.id),engine.selection);assertEquals(listOf(original),engine.document.activeLayer.objects)
        assertNotNull(engine.advancedSelectionBounds);assertFalse(engine.canUndo)
        assertTrue(engine.transformAdvancedSelection(scaleX=1.25,scaleY=1.25,rotation=-7.0))
        assertEquals(original.id,engine.document.activeLayer.objects.single().id);assertNotEquals(original,engine.document.activeLayer.objects.single())
        assertTrue(engine.undo());assertEquals(listOf(original),engine.document.activeLayer.objects)
    }

    @Test fun entryPreservesGenuinePriorSelectionAndRedoHistory(){
        val engine=DrawingEngine(source());val original=engine.document.activeLayer.objects.single()
        assertTrue(engine.selectAdvancedObject(original.id))
        assertTrue(engine.transformAdvancedSelection(translation=GeometryPoint(10.0,4.0)))
        assertTrue(engine.undo());assertTrue(engine.canRedo);assertTrue(engine.selectAdvancedObject(original.id))
        val before=engine.document.frames
        assertTrue(preparePaperTransformEntry(engine))
        assertEquals(setOf(original.id),engine.selection);assertEquals(before,engine.document.frames)
        assertTrue(engine.canRedo);assertFalse(engine.canUndo)
        assertTrue(engine.redo());assertNotEquals(before,engine.document.frames)
    }
}
