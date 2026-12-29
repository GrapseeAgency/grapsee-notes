package com.grapsee.notes

import org.junit.Test
import org.junit.Assert.*

class PaperScanQueueTest {
    private val draftId="00000000-0000-4000-8000-000000000002"
    private val token="00000000-0000-4000-8000-000000000003"
    private val page="00000000-0000-4000-8000-000000000004"
    private val attachmentId="00000000-0000-4000-8000-000000000005"
    private val attachment=NoteAttachment(attachmentId,"Scan","image/jpeg",42,"content://private/file",123,NoteAttachmentKind.SCAN)
    private val base=PaperScanQueue(draftId,token,listOf(page),listOf("0,0,0,0,1,1"),0,true)
    @Test fun exactPreparedIdsAndUrisNeededForRecoveryReceipt(){
        assertTrue(base.valid());assertFalse(base.committedIn(Draft(null,"Title","Body",draftId=draftId)))
        val prepared=base.copy(prepared=listOf(attachment.id to attachment.uri))
        val actual=Draft(null,"Title","Body",draftId=draftId,attachments=listOf(attachment))
        assertTrue(prepared.valid());assertTrue(prepared.committedIn(actual))
        assertFalse(prepared.committedIn(actual.copy(draftId=token)))
        assertFalse(prepared.committedIn(actual.copy(attachments=listOf(attachment.copy(uri="content://private/other")))))
    }
    @Test fun malformedPageIdentitiesAndMetadataRejected(){
        assertFalse(base.copy(pages=listOf(page,page),edits=listOf("a","b")).valid())
        assertFalse(base.copy(pages=listOf("../unrelated.jpg")).valid())
        assertFalse(base.copy(edits=emptyList()).valid())
        assertFalse(base.copy(prepared=listOf(attachment.id to "file:///unrelated")).valid())
    }

    @Test fun exactPrivateFileCasRejectsStaleOrWrongOwnerAndPreservesOriginals(){
        val dir=java.nio.file.Files.createTempDirectory("paper-scan-cas").toFile()
        try{
            val second="00000000-0000-4000-8000-000000000006"
            val firstFile=java.io.File(dir,"$page.jpg").apply{writeBytes(byteArrayOf(1,2))}
            val secondFile=java.io.File(dir,"$second.jpg").apply{writeBytes(byteArrayOf(3,4))}
            val extra=java.io.File(dir,"unrelated.jpg").apply{writeBytes(byteArrayOf(9))}
            val store=PaperScanQueueFileStore(dir){it.startsWith("content://private/")}
            store.saveExpected(null,base)
            val newer=base.copy(pages=listOf(page,second),edits=listOf("0,0,0,0,1,1","90,2,0,0,1,1"),current=1)
            store.saveExpected(base,newer)
            fun changed(action:()->Unit){try{action();fail("Expected exact checkpoint conflict")}catch(_:PaperScanQueueChanged){}}
            changed{store.saveExpected(base,base.copy(review=false))}
            changed{store.saveExpected(null,base.copy(draftId=attachmentId))}
            changed{store.saveExpected(newer,newer.copy(draftId=attachmentId))}
            changed{store.removeExpected(base)}
            assertEquals(newer,store.load(token));assertTrue(firstFile.isFile);assertTrue(secondFile.isFile)
            val prepared=newer.copy(prepared=listOf(attachment.id to attachment.uri))
            store.saveExpected(newer,prepared)
            changed{store.saveExpected(prepared,newer)}
            assertEquals(prepared,store.load(token))
            store.saveExpected(prepared,newer,clearPrepared=true)
            store.removeExpected(newer)
            assertNull(store.load(token));assertFalse(firstFile.exists());assertFalse(secondFile.exists())
            assertTrue(extra.isFile)
        }finally{dir.deleteRecursively()}
    }
    @Test fun currentPreviewIdentityIncludesPageAndExactEdits(){
        val a=PaperScanPreviewIdentity(page)
        val original=PaperScanPreviewIdentity(page,ScanEdits().encode())
        val rotated=PaperScanPreviewIdentity(page,ScanEdits(rotation=90).encode())
        val filtered=PaperScanPreviewIdentity(page,ScanEdits(filter=1).encode())
        assertNotEquals(a,original);assertNotEquals(original,rotated);assertNotEquals(original,filtered)
        assertNotEquals(original,original.copy(pageId=token));assertEquals(original,original.copy())
    }
}
