package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperEffectComparisonReceiptTest {
    private val draft=AdvancedEffectStack(AdvancedImageAdjustments(exposure=.5),listOf(AdvancedImageEffect("vivid")))
    private fun receipt(request:PaperEffectComparisonRequest,value:String?,failure:String?=null,attempt:Int=0)=
        PaperCurrentReceipt(request,attempt,PaperEffectComparisonFrame(value,failure))
    @Test fun genuineMatchingPairOnlyCanPresentBothHalves(){
        val doc=paperDrawingDocument(false)
        val original=PaperEffectComparisonRequest(doc,null)
        val edited=PaperEffectComparisonRequest(doc,draft)
        val a=receipt(original,"original")
        val b=receipt(edited,"actual edited")
        val good=paperCurrentEffectComparison(a,b,original,edited,0)
        assertTrue(good.ready);assertEquals("original",good.original);assertEquals("actual edited",good.edited)
        val newDraft=draft.copy(adjustments=draft.adjustments.copy(contrast=.25))
        val newEdit=PaperEffectComparisonRequest(doc,newDraft)
        val stale=paperCurrentEffectComparison(a,b,original,newEdit,0)
        assertFalse(stale.ready);assertNull(stale.original);assertNull(stale.edited);assertNull(stale.failure)
        assertTrue(paperCurrentEffectComparison(a,receipt(newEdit,"new actual edited"),original,newEdit,0).ready)
    }
    @Test fun sameIdReplacementOrWrongOriginalNeverPairsOldPixels(){
        val doc=paperDrawingDocument(false)
        val replacement=doc.copy()
        assertEquals(doc,replacement);assertNotSame(doc,replacement)
        val original=PaperEffectComparisonRequest(doc,null);val edited=PaperEffectComparisonRequest(doc,draft)
        val freshOriginal=PaperEffectComparisonRequest(replacement,null);val freshEdited=PaperEffectComparisonRequest(replacement,draft)
        val stale=paperCurrentEffectComparison(receipt(original,"old original"),receipt(freshEdited,"new edited"),freshOriginal,freshEdited,0)
        assertFalse(stale.ready);assertNull(stale.original);assertNull(stale.edited)
        assertFalse(paperCurrentEffectComparison(receipt(edited,"wrong raw"),receipt(edited,"edit"),original,edited,0).ready)
        assertTrue(paperCurrentEffectComparison(receipt(freshOriginal,"new original"),receipt(freshEdited,"new edit"),freshOriginal,freshEdited,0).ready)
    }
    @Test fun onlyCurrentFailureShowsErrorAndNewRetryInvalidatesBothReceipts(){
        val doc=paperDrawingDocument(false);val original=PaperEffectComparisonRequest(doc,null);val edited=PaperEffectComparisonRequest(doc,draft)
        val b=receipt(edited,"edited");val failure=receipt(original,null,"Actual render failed")
        val failed=paperCurrentEffectComparison(failure,b,original,edited,0)
        assertFalse(failed.ready);assertEquals("Actual render failed",failed.failure)
        val waiting=paperCurrentEffectComparison(failure,b,original,edited,1)
        assertFalse(waiting.ready);assertNull(waiting.failure)
        val fresh=receipt(original,"re-rendered original",attempt=1)
        assertFalse(paperCurrentEffectComparison(fresh,b,original,edited,1).ready)
        assertTrue(paperCurrentEffectComparison(fresh,receipt(edited,"re-rendered edited",attempt=1),original,edited,1).ready)
    }
    @Test fun realOriginalAndEditedRequestsPreserveDocumentAndSelectedLayerIdentity(){
        val doc=paperDrawingDocument(false)
        val o=paperEffectDocument(PaperEffectComparisonRequest(doc,null).document,null)
        val e=paperEffectDocument(PaperEffectComparisonRequest(doc,draft).document,draft)
        assertEquals(doc.activeFrameId,o.activeFrameId);assertEquals(doc.activeFrameId,e.activeFrameId)
        assertEquals(doc.activeLayerId,o.activeLayerId);assertEquals(doc.activeLayerId,e.activeLayerId)
        assertNull(o.activeLayer.advancedImageEffects);assertEquals(draft,e.activeLayer.advancedImageEffects)
        assertEquals(doc.activeLayer.objects,e.activeLayer.objects);assertNull(doc.activeLayer.advancedImageEffects)
        assertTrue(doc.isValid());assertTrue(o.isValid());assertTrue(e.isValid())
    }
}
