package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperPendingEffectAdjustmentTest {
    @Test fun rapidDistinctFieldCallbacksKeepEveryLatestPendingAdjustmentAndEffect(){
        val actual=paperDrawingDocument(false)
        val initial=AdvancedEffectStack(AdvancedImageAdjustments(highlights=.15),listOf(AdvancedImageEffect("vivid")))
        assertTrue(initial.isValid())
        var pending=initial
        // The four actual callbacks share one rendered owner, as between
        // recompositions; each must read the latest pending state.
        val exposure:(Double)->Unit={v->pending=requireNotNull(paperUpdatePendingEffectAdjustment(actual,actual,pending){it.copy(exposure=v)})}
        val contrast:(Double)->Unit={v->pending=requireNotNull(paperUpdatePendingEffectAdjustment(actual,actual,pending){it.copy(contrast=v)})}
        val saturation:(Double)->Unit={v->pending=requireNotNull(paperUpdatePendingEffectAdjustment(actual,actual,pending){it.copy(saturation=v)})}
        val temperature:(Double)->Unit={v->pending=requireNotNull(paperUpdatePendingEffectAdjustment(actual,actual,pending){it.copy(temperature=v)})}
        exposure(.75);contrast(.25);saturation(-.2);temperature(.4);exposure(.5)
        assertEquals(AdvancedImageAdjustments(exposure=.5,contrast=.25,highlights=.15,saturation=-.2,temperature=.4),pending.adjustments)
        assertEquals(initial.effects,pending.effects);assertTrue(pending.isValid())
        assertEquals(AdvancedImageAdjustments(highlights=.15),initial.adjustments)
        assertNull(actual.activeLayer.advancedImageEffects)
    }
    @Test fun staleOrDifferentDocumentFrameLayerRejectsWithoutEvaluatingCallback(){
        val engine=DrawingEngine(paperDrawingDocument(false))
        val owner=engine.document;val pending=AdvancedEffectStack()
        var calls=0
        val change:(AdvancedImageAdjustments)->AdvancedImageAdjustments={calls++;it.copy(exposure=.75)}
        assertNull(paperUpdatePendingEffectAdjustment(owner.copy(),owner,pending,change))
        assertEquals(0,calls)
        assertTrue(engine.addFrame("Second frame"))
        assertNotEquals(owner.activeFrameId,engine.document.activeFrameId)
        assertNull(paperUpdatePendingEffectAdjustment(engine.document,owner,pending,change))
        val frameOwner=engine.document
        assertTrue(engine.addLayer("Other layer"))
        assertNotEquals(frameOwner.activeLayerId,engine.document.activeLayerId)
        assertNull(paperUpdatePendingEffectAdjustment(engine.document,frameOwner,pending,change))
        assertEquals(0,calls);assertEquals(AdvancedEffectStack(),pending)
        assertNull(engine.document.activeLayer.advancedImageEffects)
    }
    @Test fun invalidPendingFieldIsNeverAccepted(){
        val owner=paperDrawingDocument(false)
        val pending=AdvancedEffectStack(AdvancedImageAdjustments(exposure=.5,contrast=.25))
        assertNull(paperUpdatePendingEffectAdjustment(owner,owner,pending){it.copy(exposure=Double.NaN)})
        assertNull(paperUpdatePendingEffectAdjustment(owner,owner,pending){it.copy(contrast=100.0)})
        assertEquals(.5,pending.adjustments.exposure,0.0);assertEquals(.25,pending.adjustments.contrast,0.0)
    }
}
