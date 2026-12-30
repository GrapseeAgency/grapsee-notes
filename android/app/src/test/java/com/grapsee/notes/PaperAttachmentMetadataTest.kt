package com.grapsee.notes

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import java.io.IOException

class PaperAttachmentMetadataTest {
    private val a=NoteAttachment("attachment","Actual.pdf","application/pdf",16384,"content://private/actual",100L,NoteAttachmentKind.FILE)
    @Test fun onlyExactSourceAndCurrentAttemptCanSupplyLabelOrFallback(){
        val request=PaperAttachmentMetadataRequest(a,0)
        val receipt=PaperAttachmentMetadataReceipt(request,"2 pages")
        assertEquals("2 pages",receipt.forRequest(request)?.label)
        assertNull(receipt.forRequest(PaperAttachmentMetadataRequest(a,0)))
        listOf(a.copy(name="Other.pdf"),a.copy(uri="content://private/other"),a.copy(size=16385),
            a.copy(mime="audio/aac"),a.copy(addedAt=101L),a.copy(sourceKind=NoteAttachmentKind.SCAN)).forEach{
            assertNull(receipt.forRequest(PaperAttachmentMetadataRequest(it,0)))
        }
        assertNull(receipt.forRequest(PaperAttachmentMetadataRequest(a,1)))
        assertNull(PaperAttachmentMetadataReceipt(request,null).forRequest(PaperAttachmentMetadataRequest(a,1)))
        assertEquals("16 KB",paperAttachmentBytes(a))
    }
    @Test fun retryUsesRealDecoderResultAfterTransientFailures()=runBlocking{
        var reads=0;val pauses=mutableListOf<Long>()
        val result=paperReadAttachmentMetadataBounded({
            when(++reads){1->throw IOException("transient");2->null;else->"2 pages"}
        },{pauses+=it})
        assertEquals("2 pages",result);assertEquals(3,reads);assertEquals(listOf(120L,360L),pauses)
    }
    @Test fun permanentFailureRemainsUnknownAndInitialSuccessDoesNotRetry()=runBlocking{
        var reads=0;val pauses=mutableListOf<Long>()
        assertNull(paperReadAttachmentMetadataBounded({reads++;null},{pauses+=it}))
        assertEquals(3,reads);assertEquals(listOf(120L,360L),pauses)
        reads=0;pauses.clear()
        assertEquals("1 page",paperReadAttachmentMetadataBounded({reads++;"1 page"},{pauses+=it}))
        assertEquals(1,reads);assertTrue(pauses.isEmpty())
    }
    @Test fun canceledDecoderNeverTurnsIntoFallbackOrAnotherRead()=runBlocking{
        var reads=0;var pauses=0
        try{
            paperReadAttachmentMetadataBounded({reads++;throw CancellationException("closed")},{pauses++})
            fail("Cancellation must propagate")
        }catch(_:CancellationException){}
        assertEquals(1,reads);assertEquals(0,pauses)
    }
}
