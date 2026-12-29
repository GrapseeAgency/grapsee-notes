package com.grapsee.notes

import org.junit.Test
import org.junit.Assert.*

class PaperAttachmentLifecycleTest{
    private val actual=NoteAttachment("attachment","Page.png","image/png",3,"content://private/page",123L,NoteAttachmentKind.IMAGE)
    private val note=Note(id="note",folderId=null,title="Page",body="",created=100L,updated=100L,attachments=listOf(actual))
    private val route=ExpandedDestination.AttachmentPreview(note.id,actual.id,1)
    @Test fun exactCurrentImageAndPdfPageIdentityRejectsPreviousSource(){
        val a=PaperAttachmentDecodeIdentity(actual,0,1800)
        assertNotEquals(a,a.copy(page=1))
        assertNotEquals(a,a.copy(attachment=actual.copy(uri="content://private/replacement")))
        assertNotEquals(a,a.copy(attachment=actual.copy(name="Replaced.pdf",mime="application/pdf")))
        assertEquals(a,a.copy())
    }
    @Test fun copyTicketRetainsExactOwnerSourceSortAndRejectsStaleSameId(){
        val ticket=PaperAttachmentCopyTicket(note.id,actual,1,"ab".repeat(32))
        assertEquals(ticket,PaperAttachmentCopyTicket.decode(ticket.encode()))
        assertTrue(ticket.matches(route,listOf(note)))
        assertFalse(ticket.matches(route.copy(sort=0),listOf(note)))
        assertFalse(ticket.matches(route,listOf(note.copy(attachments=listOf(actual.copy(uri="content://private/replacement"))))))
        assertFalse(ticket.matches(route,listOf(note.copy(attachments=listOf(actual.copy(size=4))))))
        assertFalse(ticket.matches(route,listOf(note.copy(id="other-note"))))
        assertFalse(ticket.matches(ExpandedDestination.Detail(note.id),listOf(note)))
        assertNull(PaperAttachmentCopyTicket.decode(ticket.encode().apply{this[2]="wrong"}))
        assertNull(PaperAttachmentCopyTicket.decode(ticket.encode().apply{add("trailing")}))
        val old=ticket.copy(attachment=actual.copy(addedAt=null,sourceKind=null))
        assertEquals(old,PaperAttachmentCopyTicket.decode(old.encode()))
    }
    @Test fun exactByteDigestAndWorkingCopyRejectChangedSizeAndDetectSameSizeReplacement(){
        val bytes=byteArrayOf(1,2,3)
        val working=java.io.ByteArrayOutputStream()
        val digest=paperAttachmentDigest(bytes.inputStream(),3,working)
        assertArrayEquals(bytes,working.toByteArray())
        assertEquals("039058c6f2c0cb492c533b0a4d14ef77cc0f78abccced5287d84a1a2011cfb81",digest)
        assertNotEquals(digest,paperAttachmentDigest(byteArrayOf(1,2,4).inputStream(),3))
        try{paperAttachmentDigest(bytes.inputStream(),4);fail("Metadata size mismatch must fail")}catch(_:java.io.IOException){}
    }
}
