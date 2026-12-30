package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperTransferFeedbackTest {
    @Test fun completedAnimationDoesNotMaskNewStillOrLaterRealReceipt(){
        val animation=PaperTransferFeedback().begin("mp4")
            .advance("mp4",PaperExportStage.CHOOSING,null)
            .advance("mp4",PaperExportStage.WRITING,null)
            .advance("mp4",PaperExportStage.COMPLETE,"Exported 12 actual frames")
        assertEquals("Exported 12 actual frames",animation.message)
        val still=animation.begin("png")
        assertTrue(still.active);assertNull(still.message)
        assertSame(still,still.advance("mp4",PaperExportStage.COMPLETE,"late MP4"))
        val written=still.advance("png",PaperExportStage.CHOOSING,null).advance("png",PaperExportStage.WRITING,null)
            .advance("png",PaperExportStage.COMPLETE,"Exported 1920 × 1080 · 123 bytes")
        assertEquals("Exported 1920 × 1080 · 123 bytes",written.message)
        assertFalse(written.active)
        assertSame(written,written.advance("png",PaperExportStage.FAILED,"late failure"))
        assertSame(written,written.advance("mp4",PaperExportStage.CANCELLED,"old cancel"))
    }
    @Test fun inProgressOutputIsExclusiveAndOnlyRealCurrentStagesCanComplete(){
        val preparation=PaperTransferFeedback().begin("actual")
        assertSame(preparation,preparation.begin("competing"))
        assertSame(preparation,preparation.advance("actual",PaperExportStage.COMPLETE,"premature"))
        val selection=preparation.advance("actual",PaperExportStage.CHOOSING,null)
        assertSame(selection,selection.advance("actual",PaperExportStage.COMPLETE,"before write"))
        assertTrue(selection.owns("actual",PaperExportStage.CHOOSING))
        assertFalse(selection.owns("wrong",PaperExportStage.CHOOSING))
        val cancelled=selection.advance("actual",PaperExportStage.CANCELLED,"Export destination cancelled.")
        assertFalse(cancelled.active)
        assertEquals("Export destination cancelled.",cancelled.message)
        assertSame(cancelled,cancelled.advance("actual",PaperExportStage.WRITING,null))
    }
    @Test fun actualFailureAndRestoredInterruptedCoroutineCannotClaimSuccess(){
        val requested=PaperTransferFeedback().begin("actual")
        val failure=requested.advance("actual",PaperExportStage.FAILED,"Could not prepare file")
        assertEquals("Could not prepare file",failure.message)
        assertFalse(failure.active)
        val choosing=requested.advance("actual",PaperExportStage.CHOOSING,null)
        assertSame(choosing,choosing.restored())
        val writing=choosing.advance("actual",PaperExportStage.WRITING,null)
        listOf(requested,writing).forEach{old->
            val restored=old.restored()
            assertEquals(PaperExportStage.FAILED,restored.stage)
            assertFalse(restored.active)
            assertTrue(restored.message!!.contains("interrupted before confirmation"))
            assertSame(restored,restored.advance("actual",PaperExportStage.COMPLETE,"unconfirmed bytes"))
        }
    }
}
