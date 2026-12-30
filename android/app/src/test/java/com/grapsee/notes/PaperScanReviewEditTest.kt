package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperScanReviewEditTest {
    private val draft="00000000-0000-4000-8000-000000000001"
    private val ticket="00000000-0000-4000-8000-000000000002"
    private val first="00000000-0000-4000-8000-000000000003"
    private val second="00000000-0000-4000-8000-000000000004"
    private val before=PaperScanQueue(draft,ticket,listOf(first,second),listOf(ScanEdits().encode(),ScanEdits(rotation=90).encode()),1,true)
    @Test fun currentPageAfterPreviousUsesItsActualExactEdit(){
        val page0=before.copy(current=0)
        val target=PaperScanEditTarget(draft,ticket,first,page0.edits[0])
        val selected=checkNotNull(paperScanReviewEdit(page0,target){it.copy(filter=1)})
        assertEquals(1,ScanEdits.decode(selected.edits[0]).filter)
        assertEquals(before.edits[1],selected.edits[1]);assertEquals(before.pages,selected.pages)
        assertEquals(page0,selected.copy(edits=page0.edits))
        assertNull(paperScanReviewEdit(page0,PaperScanEditTarget(draft,ticket,second,before.edits[1])){it.copy(filter=3)})
    }
    @Test fun exactCurrentFieldEditsPreserveOthersAndRejectStaleReceipt(){
        val page0=before.copy(current=0)
        val target=PaperScanEditTarget(draft,ticket,first,page0.edits[0])
        val coloured=checkNotNull(paperScanReviewEdit(page0,target){it.copy(filter=1)})
        assertNull(paperScanReviewEdit(coloured,target){it.copy(filter=2)})
        val current=target.copy(encodedEdit=coloured.edits[0])
        val cropped=checkNotNull(paperScanReviewEdit(coloured,current){it.copy(left=.04f)})
        val cropCurrent=target.copy(encodedEdit=cropped.edits[0])
        val rotated=checkNotNull(paperScanReviewEdit(cropped,cropCurrent){it.copy(rotation=90)})
        assertEquals(ScanEdits(rotation=90,filter=1,left=.04f),ScanEdits.decode(rotated.edits[0]))
        assertEquals(before.edits[1],rotated.edits[1])
        assertNull(paperScanReviewEdit(rotated,target.copy(encodedEdit=rotated.edits[0])){it.copy(left=1f)})
    }
    @Test fun wrongOwnerTicketMissingReviewOrPreparedWorkNeverChangesQueue(){
        val page0=before.copy(current=0)
        val target=PaperScanEditTarget(draft,ticket,first,page0.edits[0])
        assertNull(paperScanReviewEdit(page0,target.copy(token=second)){it.copy(filter=2)})
        assertNull(paperScanReviewEdit(page0,target.copy(draftId=second)){it.copy(filter=2)})
        assertNull(paperScanReviewEdit(page0.copy(review=false),target){it.copy(filter=2)})
        // Returning to the actual existing page while a retake choice is
        // pending must keep its independent current editing behavior.
        val pendingRetake=page0.copy(replacing=0)
        val editedRetake=checkNotNull(paperScanReviewEdit(pendingRetake,target){it.copy(filter=2)})
        assertEquals(0,editedRetake.replacing);assertEquals(2,ScanEdits.decode(editedRetake.edits[0]).filter)
        assertNull(paperScanReviewEdit(page0.copy(prepared=listOf(second to "content://private/synthetic.pdf")),target){it.copy(filter=2)})
        assertEquals(page0,checkNotNull(paperScanReviewEdit(page0,target){it}))
        assertTrue(before.valid());assertTrue(page0.valid())
    }
}
