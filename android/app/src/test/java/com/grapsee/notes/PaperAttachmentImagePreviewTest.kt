package com.grapsee.notes

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import java.io.IOException

class PaperAttachmentImagePreviewTest {
    private val a=NoteAttachment("attachment","Actual.png","image/png",2048,"content://private/actual",100L,NoteAttachmentKind.IMAGE)
    @Test fun retainedPixelsAndFailureCanOnlyBelongToExactCurrentRequest(){
        val identity=PaperAttachmentDecodeIdentity(a,0,360)
        val original=PaperAttachmentPreviewRequest(identity,0)
        val pixels=PaperAttachmentPreviewReceipt(original,Any())
        assertSame(pixels,pixels.forRequest(original))
        assertNull(pixels.forRequest(PaperAttachmentPreviewRequest(identity,0)))
        assertNull(pixels.forRequest(PaperAttachmentPreviewRequest(identity,1)))
        listOf(identity.copy(attachment=a.copy(uri="content://private/other")),identity.copy(attachment=a.copy(size=2049)),
            identity.copy(page=1),identity.copy(limit=1800)).forEach{assertNull(pixels.forRequest(PaperAttachmentPreviewRequest(it,0)))}
        val failure=PaperAttachmentPreviewReceipt<Any?>(original,null)
        assertNull(failure.forRequest(PaperAttachmentPreviewRequest(identity,1)))
        assertNull(failure.forRequest(PaperAttachmentPreviewRequest(identity,0)))
    }
    @Test fun transientRealDecodeRetriesAndReturnsOnlyRealResult()=runBlocking{
        val decoded=Any();var reads=0;val pauses=mutableListOf<Long>()
        val actual=paperReadImagePreviewBounded({when(++reads){1->throw IOException("temporary source failure");2->null;else->decoded}},{pauses+=it})
        assertSame(decoded,actual);assertEquals(3,reads);assertEquals(listOf(120L,360L),pauses)
    }
    @Test fun permanentFailureAndSuccessfulFirstDecodeHaveBoundedAttempts()=runBlocking{
        var reads=0;val pauses=mutableListOf<Long>()
        assertNull(paperReadImagePreviewBounded<Any>({reads++;null},{pauses+=it}))
        assertEquals(3,reads);assertEquals(listOf(120L,360L),pauses)
        reads=0;pauses.clear();val decoded=Any()
        assertSame(decoded,paperReadImagePreviewBounded({reads++;decoded},{pauses+=it}))
        assertEquals(1,reads);assertTrue(pauses.isEmpty())
    }
    @Test fun cancellationNeverBecomesAPlaceholderOrAnotherDecode()=runBlocking{
        var reads=0;var pauses=0
        try{paperReadImagePreviewBounded<Any>({reads++;throw CancellationException("current source left")},{pauses++});fail("Cancellation must propagate")}catch(_:CancellationException){}
        assertEquals(1,reads);assertEquals(0,pauses)
    }
}
