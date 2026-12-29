package com.grapsee.notes

import org.junit.Test
import org.junit.Assert.*

class PaperMediaHandoffCodecTest {
    private val ticket=MediaHandoffTicket("00000000-0000-4000-8000-000000000001","00000000-0000-4000-8000-000000000002","scan",0,0)
    private val old=NoteAttachment("scan","Document","image/jpeg",42,"content://test/source")
    @Test fun currentAndLegacyTicketsPreserveExactAttachmentMetadata(){
        val modern=old.copy(addedAt=123456,sourceKind=NoteAttachmentKind.SCAN)
        for(fields in listOf(ticket.encode(),ticket.encode().take(5))){
            assertEquals(ticket to null,decodePaperMediaHandoffResult(fields))
            assertEquals(ticket to old,decodePaperMediaHandoffResult(fields+encodePendingAttachments(listOf(ticket.draftId to old))))
            assertEquals(ticket to modern,decodePaperMediaHandoffResult(fields+encodePendingAttachments(listOf(ticket.draftId to modern))))
        }
    }
    @Test fun malformedAndCrossDraftPayloadAreRejected(){
        val modern=old.copy(addedAt=123456,sourceKind=NoteAttachmentKind.SCAN)
        assertNull(decodePaperMediaHandoffResult(ticket.encode()+encodePendingAttachments(listOf("another" to modern))))
        assertNull(decodePaperMediaHandoffResult(ticket.encode()+encodePendingAttachments(listOf(ticket.draftId to modern)).dropLast(1)))
    }
}
