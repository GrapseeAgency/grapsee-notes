package com.grapsee.notes

import java.nio.file.Files
import java.nio.file.Path
import java.util.UUID
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NotebookStorageIntegrityTest {
    @get:Rule val temporary=TemporaryFolder()
    private val directory:Path get()=temporary.root.toPath()
    private fun rejected(action:()->Unit){
        try { action(); fail("Expected corrupt/unrepresentable input to be refused") }
        catch(e:Exception) { /* Invalid on-disk input must not authorize a mutation. */ }
    }
    private fun corruptAfterValid(path:Path):ByteArray {
        val bytes=Files.readAllBytes(path)+byteArrayOf(0)+"{\"hidden\":\"user content\"}".toByteArray()
        Files.write(path,bytes);return bytes
    }
    @Test fun notebookNulCannotMaskTrailingSavedBytes(){
        val path=directory.resolve("notebook.json")
        val book=Notebook(path)
        val before=book.saveSnapshot(book.snapshot(),null,"Keep","বাংলা 🪴")
        val corrupted=corruptAfterValid(path)
        rejected{book.snapshot()}
        rejected{book.saveSnapshot(before,before.notes.single().id,"Changed","No")}
        assertArrayEquals(corrupted,Files.readAllBytes(path))
    }
    @Test fun savedDraftNulCannotMaskTrailingSavedBytes(){
        val path=directory.resolve("draft.json")
        val store=DraftFileStore(path)
        val draft=Draft(null,"Keep","Original")
        store.writeExpected(null,draft)
        val corrupted=corruptAfterValid(path)
        rejected{store.load()}
        rejected{store.writeExpected(draft,draft.copy(body="Changed"))}
        assertArrayEquals(corrupted,Files.readAllBytes(path))
    }
    @Test fun unrepresentableNotebookAndDraftWriteCannotReplaceLastExactVersion(){
        val path=directory.resolve("notebook.json")
        val book=Notebook(path)
        val before=book.saveSnapshot(book.snapshot(),null,"Keep","Original")
        val original=Files.readAllBytes(path)
        val bad="Unpaired "+0xd800.toChar()
        rejected{book.saveSnapshot(before,before.notes.single().id,bad,"Original")}
        assertArrayEquals(original,Files.readAllBytes(path))
        assertEquals(before,Notebook(path).snapshot())
        val dp=directory.resolve("draft.json")
        val store=DraftFileStore(dp);val draft=Draft(null,"Keep","Original")
        store.writeExpected(null,draft)
        val dbytes=Files.readAllBytes(dp)
        rejected{store.writeExpected(draft,draft.copy(title=bad))}
        assertArrayEquals(dbytes,Files.readAllBytes(dp))
        assertEquals(draft,DraftFileStore(dp).load())
    }
    @Test fun danglingScannerMarkerIsCorruptNotAbsent(){
        val token=UUID.randomUUID().toString()
        val path=directory.resolve("$token.json")
        val absent=directory.resolve("not-created.json")
        Files.createSymbolicLink(path,absent)
        val store=PaperScanQueueFileStore(directory.toFile()){false}
        val queue=PaperScanQueue(UUID.randomUUID().toString(),token)
        rejected{store.load(token)}
        rejected{store.saveExpected(null,queue)}
        assertTrue(Files.isSymbolicLink(path))
        assertFalse(Files.exists(absent))
    }
    @Test fun validHistoricalAndUnicodeDataRoundTripWithoutRewritingText(){
        val path=directory.resolve("notebook.json")
        val id=UUID.randomUUID().toString()
        val historical="""{"version":1,"notes":[{"id":"$id","title":"Cafe\u0301","body":"Quote: \" and brace: {}\\nবাংলা 🪴","updatedAt":12}]}"""
        Files.write(path,historical.toByteArray())
        val book=Notebook(path);val before=book.snapshot()
        assertEquals("Cafe\u0301",before.notes.single().title)
        val next=book.createFolder(before,"New Folder")
        assertEquals(before.notes,next.notes)
        assertEquals(next,Notebook(path).snapshot())
    }

    @Test fun strictOriginalJsonRejectsDuplicateKeysEvenWithEscapeAndMalformedSyntaxWithoutWriting(){
        val path=directory.resolve("notebook.json")
        val id=UUID.randomUUID().toString()
        val valid="""{"id":"$id","title":"Keep","body":"Text","updatedAt":12}"""
        val cases=listOf(
            """{"version":1,"vers\u0069on":1,"notes":[$valid]}""",
            """{"version":1,"notes":[{"id":"$id","title":"Original","titl\u0065":"Changed","body":"Text","updatedAt":12}]}""",
            """{'version':1,'notes':[]}""",
            """{"version":01,"notes":[]}""",
            """{"version":1,"notes":[],}""",
            """{"version":1,"notes":[],"broken":[true,]}""",
            """{"version":1,"notes":[],"deep":"""+ "[".repeat(80)+"0"+"]".repeat(80)+"}",
            """{"version":1,"notes":[{"id":"$id","title":"\uD800","body":"Text","updatedAt":12}]}"""
        )
        for(raw in cases){
            val bytes=raw.toByteArray();Files.write(path,bytes)
            val book=Notebook(path)
            rejected{book.snapshot()}
            rejected{book.saveSnapshot(NotebookSnapshot(emptyList(),starterFolders),null,"No","Overwrite")}
            assertArrayEquals(raw,bytes,Files.readAllBytes(path))
        }
    }

    @Test fun escapedConformingJsonAndUnicodeRemainExact(){
        val path=directory.resolve("notebook.json")
        val id=UUID.randomUUID().toString()
        val text=""" { "version":1, "notes":[{"id":"$id","title":"\u0041\uD83D\uDC3F","body":"line\nslash\/ backslash\\ zero:\u0000","updatedAt":12}] } """
        Files.write(path,text.toByteArray())
        val book=Notebook(path);val before=book.snapshot()
        assertEquals("A🐿",before.notes.single().title)
        assertEquals("line\nslash/ backslash\\ zero:\u0000",before.notes.single().body)
        val changed=book.createFolder(before,"Extra")
        assertEquals(before.notes,changed.notes)
        assertEquals(changed,Notebook(path).snapshot())
    }

    @Test fun reminderTemplateAndScanRecoveryCannotReplaceCorruptTrailingOrCoercedData(){
        val rp=directory.resolve("reminders.json")
        val owner=UUID.randomUUID().toString()
        val now=1_800_000_000_000L
        val reminders=PaperReminderStore(rp,{now})
        reminders.stage(owner,now+60000)
        val rb=corruptAfterValid(rp)
        rejected{reminders.list()}
        rejected{reminders.cancelDraft(owner)}
        assertArrayEquals(rb,Files.readAllBytes(rp))

        val tp=directory.resolve("templates.json")
        val builtin=NoteTemplate("builtin-one","Built in","Description","Title","Body",false)
        val templates=PaperTemplateStore(tp,listOf(builtin))
        val saved=templates.setFavorite(templates.snapshot(),builtin.id,true)
        val tb=corruptAfterValid(tp)
        rejected{templates.snapshot()}
        rejected{templates.setFavorite(saved,builtin.id,false)}
        assertArrayEquals(tb,Files.readAllBytes(tp))

        val token=UUID.randomUUID().toString()
        val queue=PaperScanQueue(owner,token)
        val scan=PaperScanQueueFileStore(directory.toFile()){false}
        scan.saveExpected(null,queue)
        val qp=directory.resolve("$token.json")
        val exact=Files.readAllBytes(qp)
        assertEquals(queue,scan.load(token))
        val bad=corruptAfterValid(qp)
        rejected{scan.load(token)}
        rejected{scan.saveExpected(queue,queue.copy(review=true))}
        assertArrayEquals(bad,Files.readAllBytes(qp))
        val coerced=org.json.JSONObject(String(exact,Charsets.UTF_8)).put("current","0").toString().toByteArray()
        Files.write(qp,coerced)
        rejected{scan.load(token)}
        assertArrayEquals(coerced,Files.readAllBytes(qp))
        val tooLarge=ByteArray(64*1024+1){32}
        Files.write(qp,tooLarge)
        rejected{scan.load(token)}
        assertArrayEquals(tooLarge,Files.readAllBytes(qp))
    }

    @Test fun templateEncodingFailureDoesNotReplaceLastGoodPrivateData(){
        val path=directory.resolve("templates.json")
        val builtin=NoteTemplate("builtin-one","Built in","Description","Title","Body",false)
        val store=PaperTemplateStore(path,listOf(builtin))
        val before=store.setFavorite(store.snapshot(),builtin.id,true)
        val raw=Files.readAllBytes(path)
        val bad="broken "+0xd800.toChar()
        rejected{store.saveCustom(before,title="Custom",description="Description",noteTitle="Title",body=bad,checklist=false,runs=emptyList())}
        assertArrayEquals(raw,Files.readAllBytes(path))
        assertEquals(before,PaperTemplateStore(path,listOf(builtin)).snapshot())
    }

    @Test fun largerLegitimateNotebookPreservesExactUnicodeWithoutArbitraryNewLimit(){
        val path=directory.resolve("large.json")
        val b=Notebook(path)
        val body="Synthetic বাংলা 🪴\n".repeat(35_000)
        val start=System.nanoTime()
        val s=b.saveSnapshot(b.snapshot(),null,"Large local document",body)
        val writeMs=(System.nanoTime()-start)/1_000_000.0
        val bytes=Files.readAllBytes(path)
        assertTrue(bytes.size>500_000)
        val readStart=System.nanoTime()
        val reopened=Notebook(path).snapshot()
        val readMs=(System.nanoTime()-readStart)/1_000_000.0
        assertEquals(s,reopened)
        assertEquals(body,reopened.notes.single().body)
        assertArrayEquals(bytes,b.validatedExportBytes(reopened))
        assertArrayEquals(bytes,Files.readAllBytes(path))
        println("PRIVATE_STORAGE_LARGE_TEST bytes=${bytes.size} writeMs=$writeMs readMs=$readMs")
    }
}
