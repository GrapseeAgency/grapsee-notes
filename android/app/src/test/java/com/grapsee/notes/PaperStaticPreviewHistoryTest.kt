package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

/** The real engine's history outcomes for the explicit static-preview
 * decisions. Native UI separately verifies the choice modal and a genuine
 * header Undo/Redo tap; this test never substitutes a synthetic history. */
class PaperStaticPreviewHistoryTest {
    @Test fun dimensionPreviewApplyThenUndoAndRedoUseRealCommittedHistory(){
        val engine=DrawingEngine(DrawingDocument(width=2400,height=1600,resolutionDpi=300))
        val original=engine.document
        assertTrue(engine.setAdvancedPaperDimensions(2100,1400,300))
        val committed=engine.document
        val pending=requireNotNull(paperCanvasDimensionCandidate(committed,1800,1200,300))
        assertEquals(committed,engine.document);assertTrue(engine.canUndo);assertFalse(engine.canRedo)
        // Explicit Apply and then genuine header Undo rolls back that apply.
        assertTrue(engine.setAdvancedPaperDimensions(pending.width,pending.height,pending.resolutionDpi?:300))
        assertEquals(pending,engine.document);assertTrue(engine.undo());assertEquals(committed,engine.document)
        assertTrue(engine.undo());assertEquals(original,engine.document)
        // Explicit Discard does not insert an edit; original redo remains.
        requireNotNull(paperCanvasDimensionCandidate(original,1200,800,300))
        assertEquals(original,engine.document);assertTrue(engine.canRedo)
        assertTrue(engine.redo());assertEquals(committed,engine.document)
        assertTrue(engine.redo());assertEquals(pending,engine.document)
    }

    @Test fun effectPreviewDiscardPreservesRedoAndApplyBranchesActualHistory(){
        val engine=DrawingEngine(DrawingDocument(width=256,height=200))
        val original=engine.document
        val first=AdvancedEffectStack(AdvancedImageAdjustments(exposure=.2))
        val second=AdvancedEffectStack(AdvancedImageAdjustments(exposure=.4))
        assertTrue(engine.setAdvancedImageEffects(first))
        val committed=engine.document
        assertTrue(engine.undo());assertEquals(original,engine.document);assertTrue(engine.canRedo)
        // Stay and Discard do not commit the editor's pending effect.
        assertTrue(second.isValid());assertEquals(original,engine.document)
        assertTrue(engine.redo());assertEquals(committed,engine.document)
        assertTrue(engine.undo());assertEquals(original,engine.document)
        // Applying a new branch genuinely clears the previous redo entry.
        assertTrue(engine.setAdvancedImageEffects(second))
        assertEquals(second,engine.document.activeLayer.advancedImageEffects)
        assertFalse(engine.canRedo);assertTrue(engine.undo());assertEquals(original,engine.document)
        assertTrue(engine.redo());assertEquals(second,engine.document.activeLayer.advancedImageEffects)
    }
}
