package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperStaticPreviewCompletedSyncTest {
    @Test fun actualApplyThenUndoReturnsFieldsToFinalOwnerEvenWhenOriginalObservedSizeReturns(){
        val engine=DrawingEngine(DrawingDocument(width=2400,height=1600,resolutionDpi=300))
        assertTrue(engine.setAdvancedPaperDimensions(1600,1200,300))
        val committed=engine.document
        val pending=checkNotNull(paperCanvasDimensionCandidate(committed,1920,1080,300))
        var fields=paperCommittedDimensionFields(pending)
        assertEquals(PaperCommittedDimensionFields(1920,1080,300,"16:9"),fields)
        assertTrue(engine.setAdvancedPaperDimensions(pending.width,pending.height,300))
        var synchronized:DrawingDocument?=null
        completePaperStaticPreviewAction({assertTrue(engine.undo())},{engine.document}){
            synchronized=it;fields=paperCommittedDimensionFields(it)
        }
        assertEquals(committed,engine.document);assertSame(engine.document,synchronized)
        assertEquals(PaperCommittedDimensionFields(1600,1200,300,"4:3"),fields)
        assertTrue(engine.canRedo);assertTrue(engine.redo());assertEquals(pending,engine.document)
    }
    @Test fun actualDiscardThenRedoSynchronizesOnlyTheFinalLiveOwner(){
        val engine=DrawingEngine(DrawingDocument(width=1920,height=1080,resolutionDpi=300))
        val base=engine.document;assertTrue(engine.setAdvancedPaperDimensions(1600,1200,300));val committed=engine.document
        assertTrue(engine.undo());assertEquals(base,engine.document)
        var fields=paperCommittedDimensionFields(base)
        // Discard changes only the local pending value, not history.
        completePaperStaticPreviewAction({assertTrue(engine.redo())},{engine.document}){fields=paperCommittedDimensionFields(it)}
        assertEquals(committed,engine.document);assertEquals(1600,fields.width);assertEquals(1200,fields.height)
        assertTrue(engine.undo());assertEquals(base,engine.document)
    }
    @Test fun effectApplyThenUndoAlsoReturnsTheFinalActualLayerStack(){
        val engine=DrawingEngine(DrawingDocument(width=256,height=200))
        val prior=AdvancedEffectStack(AdvancedImageAdjustments(exposure=.2))
        val pending=AdvancedEffectStack(AdvancedImageAdjustments(exposure=.7))
        assertTrue(engine.setAdvancedImageEffects(prior));val committed=engine.document
        assertTrue(engine.setAdvancedImageEffects(pending))
        var local=pending
        completePaperStaticPreviewAction({assertTrue(engine.undo())},{engine.document}){live->
            local=live.activeLayer.advancedImageEffects?:AdvancedEffectStack()
        }
        assertEquals(committed,engine.document);assertEquals(prior,local)
        assertTrue(engine.canRedo);assertTrue(engine.redo());assertEquals(pending,engine.document.activeLayer.advancedImageEffects)
    }
}
