package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperTransferOperationGuardTest{
    @Test fun capturedActionReadsActualLiveOwnerInsteadOfComposedBusyFlag(){
        var feedback=PaperTransferFeedback()
        var localEncoding=false;var pendingDestination=false;var importReading=false
        var routed=0;var blocked=0
        // Build callback before actual Start and invoke after ownership.
        val action={withPaperTransferOperation({feedback.active||importReading},{localEncoding},{pendingDestination},{blocked++},{routed++})}
        feedback=feedback.begin("real-request")
        assertFalse(action());assertEquals(0,routed)
        localEncoding=true;assertFalse(action())
        feedback=feedback.advance("real-request",PaperExportStage.CHOOSING,null)
        localEncoding=false;pendingDestination=true;assertFalse(action())
        feedback=feedback.advance("real-request",PaperExportStage.WRITING,null)
        pendingDestination=false;assertFalse(action())
        assertEquals(4,blocked)
        feedback=feedback.advance("real-request",PaperExportStage.COMPLETE,"Actual terminal receipt")
        assertTrue(action());assertEquals(1,routed)
        importReading=true;assertFalse(action());importReading=false
        assertTrue(action());assertEquals(2,routed)
    }
    @Test fun lateInputMustHaveExactOwnerAndImmutableDrawingNotOnlySameId(){
        val doc=DrawingDocument();val first=PaperTransferInputRequest(doc)
        assertTrue(paperTransferInputMatches(first,first,doc))
        assertFalse(paperTransferInputMatches(first,first,doc.copy()))
        val next=PaperTransferInputRequest(doc)
        assertFalse(paperTransferInputMatches(first,next,doc))
        assertFalse(paperTransferInputMatches(null,null,doc))
        assertTrue(paperTransferInputMatches(next,next,doc))
    }
    @Test fun cancellationAndFailedReceiptReleaseOnlyActualCurrentOperation(){
        var feedback=PaperTransferFeedback().begin("first")
        val owner=feedback
        feedback=feedback.advance("not-owner",PaperExportStage.CANCELLED,"Wrong request")
        assertSame(owner,feedback);assertTrue(feedback.active)
        feedback=feedback.advance("first",PaperExportStage.CANCELLED,"Actual cancel")
        assertFalse(paperTransferOperationBlocked(feedback.active,false,false))
        feedback=feedback.begin("next").advance("next",PaperExportStage.FAILED,"Actual failed")
        assertFalse(paperTransferOperationBlocked(feedback.active,false,false))
    }
    @Test fun sameDrawingNewModalOwnsOnlyItsActualDecodedProjectAndPayload(){
        val initial=DrawingDocument()
        val first=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(initial.copy(title="Source A")))
        val next=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(initial.copy(title="Source B")))
        var owner:PaperTransferModalRequest?=PaperTransferModalRequest(PaperTransferInputRequest(initial),"replace",first)
        val a=requireNotNull(owner)
        assertTrue(paperTransferModalMatches(a,owner,"replace",first,initial))
        // Capture the old modal's true intended object, then cancel and
        // open an independently decoded file against the SAME drawing.
        owner=null
        val b=PaperTransferModalRequest(PaperTransferInputRequest(initial),"replace",next);owner=b
        assertFalse(paperTransferModalOwns(a,owner,"replace",first))
        assertFalse(paperTransferModalMatches(a,owner,"replace",next,initial))
        assertFalse(paperTransferModalMatches(b,owner,"replace",first,initial))
        assertTrue(paperTransferModalMatches(b,owner,"replace",next,initial))
        assertFalse(paperTransferModalMatches(b,owner,"replace",next,initial.copy()))
        val bytes=DrawingDocumentCodec.encode(first).toByteArray()
        val copy=bytes.copyOf()
        for(kind in listOf("pdf","ocr")){
            val old=PaperTransferModalRequest(PaperTransferInputRequest(initial),kind,bytes)
            val current=PaperTransferModalRequest(PaperTransferInputRequest(initial),kind,copy)
            // Actual same-content immutable payload reference alone does
            // not grant a previous decoder/confirmation ownership.
            assertArrayEquals(bytes,copy)
            assertFalse(paperTransferModalOwns(old,current,kind,bytes))
            assertFalse(paperTransferModalMatches(old,current,kind,copy,initial))
            assertTrue(paperTransferModalMatches(current,current,kind,copy,initial))
            assertFalse(paperTransferModalMatches(current,current,kind,bytes,initial))
        }
    }
    @Test fun oldUntrackedPaperDialogCannotHideTheActualTrackedFileConfirmation(){
        val original=DrawingDocument()
        val actual=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(original.copy(title="Actual imported drawing")))
        val tracked=PaperTransferModalRequest(PaperTransferInputRequest(original),"replace",actual)
        for(kind in listOf("scan","pages","advanced","illustrator")){
            assertTrue(paperTransferUntrackedModalOwns(true,kind,kind,null))
            assertFalse(paperTransferUntrackedModalOwns(true,kind,"replace",tracked))
            assertFalse(paperTransferUntrackedModalOwns(true,kind,"ocr",null))
            assertTrue(paperTransferUntrackedModalOwns(false,kind,"ocr",tracked))
        }
    }
}
