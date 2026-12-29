package com.grapsee.notes
import java.nio.file.Files
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
class PaperHiddenCoverTest{
    @get:Rule val tmp=TemporaryFolder()
    private val path get()=tmp.root.toPath().resolve("book.json")
    private fun version()=JSONObject(String(Files.readAllBytes(path))).getInt("version")
    @Test fun removeActuallyHidesAndUnhidesOnlyOnExplicitSelection(){
        val b=Notebook(path,now={1_800_000_000_000L})
        val original=b.commitDraft(b.snapshot(),Draft(null,"Cover","Actual prose").withCover(3,null)!!)
        assertEquals(6,version());val n=original.notes.single();assertNull(n.hideCover);assertEquals(3,n.artIndex)
        val untouched=Files.readAllBytes(path);val edit=Draft(n,n.title,n.body)
        val removed=edit.withoutCover()!!
        assertTrue(removed.changed);assertEquals(true,removed.hideCover);assertNull(removed.artIndex);assertNull(removed.customCover);assertNull(removed.paperCoverIndex)
        assertEquals(3,edit.artIndex);assertArrayEquals(untouched,Files.readAllBytes(path))
        val draftPath=tmp.root.toPath().resolve("draft.json");val drafts=DraftFileStore(draftPath);drafts.writeExpected(null,removed)
        assertEquals(7,JSONObject(String(Files.readAllBytes(draftPath))).getInt("version"))
        assertEquals(removed,drafts.load())
        val saved=b.commitDraft(original,removed);val hidden=saved.notes.single()
        assertEquals(n.id,hidden.id);assertEquals(n.body,hidden.body);assertEquals(true,hidden.hideCover);assertNull(hidden.artIndex);assertEquals(10,version());assertEquals(saved,b.snapshot());assertEquals(n,saved.revisions.single().note)
        assertEquals(saved,b.commitDraft(saved,removed))
        val actual=Files.readAllBytes(path)
        for(v in listOf(8,9)){val downgraded=JSONObject(String(actual)).put("version",v).toString().toByteArray()
            Files.write(path,downgraded);assertThrows(Exception::class.java){b.snapshot()};assertArrayEquals(downgraded,Files.readAllBytes(path))};Files.write(path,actual)
        val restored=Draft(hidden,hidden.title,hidden.body).withCover(null,null)!!
        assertNull(restored.hideCover);assertNull(restored.artIndex)
        val automatic=b.commitDraft(saved,restored);assertEquals(10,version());assertNull(automatic.notes.single().hideCover);assertTrue(automatic.revisions.any{it.note.hideCover==true})
        assertNull(Draft(hidden,hidden.title,hidden.body).withPaperCover(2)!!.hideCover)
    }
    @Test fun realRevisionRestorePreservesActualHideFlagAndPriorArtwork(){
        val b=Notebook(path,now={1_800_000_000_000L})
        val initial=b.commitDraft(b.snapshot(),Draft(null,"Note","Text").withCover(5,null)!!)
        val original=initial.notes.single();val removed=b.commitDraft(initial,Draft(original,original.title,original.body).withoutCover()!!)
        val hidden=removed.notes.single();val prior=removed.revisions.single()
        assertEquals(original,prior.note);assertEquals(true,hidden.hideCover)
        val after=b.restoreRevision(removed,hidden.id,prior.id,hidden)
        assertEquals(5,after.notes.single().artIndex);assertNull(after.notes.single().hideCover)
        assertEquals(hidden,after.revisions.first().note)
        assertEquals(after,b.snapshot())
    }
    @Test fun conflictingHiddenAndSelectedOrFalseFlagFailClosed(){
        val b=Notebook(path);val s=b.saveSnapshot(b.snapshot(),null,"Original","Keep")
        val note=s.notes.single();val bytes=Files.readAllBytes(path)
        val conflict=Draft(note,note.title,note.body).copy(hideCover=true,artIndex=1)
        assertThrows(Exception::class.java){b.commitDraft(s,conflict)}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        assertThrows(Exception::class.java){b.commitDraft(s,conflict.copy(hideCover=false))}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        assertFalse(Draft(null,"","").withoutCover()!!.valid)
    }
}
