package com.grapsee.notes

import java.nio.file.Files
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperArchiveTrashHistoryTest {
    @get:Rule val tmp=TemporaryFolder()
    private val path get()=tmp.root.toPath().resolve("book.json")
    private var time=1_800_000_000_000L
    private fun book()=Notebook(path,now={time})
    private fun version()=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getInt("version")

    @Test fun actualArchiveDateOnlyOnNewTransitionOldUnknownRemainsUnknown(){
        val b=book();val original=b.saveSnapshot(b.snapshot(),null,"Keep","Text")
        val id=original.notes.single().id
        assertEquals(6,version());assertNull(original.notes.single().archivedAt)
        val archived=b.updateNoteMetadata(original,id,archived=true)
        assertEquals(time,archived.notes.single().archivedAt);assertEquals(10,version())
        assertTrue(archived.revisions.isEmpty())
        time+=1000
        val same=b.updateNoteMetadata(archived,id,archived=true)
        assertEquals(archived,same)
        val restored=b.restoreArchived(same,same.notes)
        assertFalse(restored.notes.single().archived);assertNull(restored.notes.single().archivedAt);assertEquals(6,version())
        val raw=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8))
        raw.getJSONArray("notes").getJSONObject(0).put("archived",true)
        val old=raw.toString().toByteArray();Files.write(path,old)
        val unknown=b.snapshot();assertTrue(unknown.notes.single().archived);assertNull(unknown.notes.single().archivedAt)
        assertArrayEquals(old,Files.readAllBytes(path))
        assertEquals(unknown,b.updateNoteMetadata(unknown,id,archived=true))
        assertNull(b.snapshot().notes.single().archivedAt)
    }

    @Test fun realTrashPreservesIdentityDataHistoryReferencesAndNeverAutoPurges(){
        val b=book();val source=NoteAttachment("src","Drawing","application/vnd.grapsee.drawing+json",4,"content://fixture/old")
        val newer=source.copy(uri="content://fixture/new")
        var s=b.saveSnapshot(b.snapshot(),null,"Original","Original text",newAttachments=listOf(source))
        val id=s.notes.single().id;val original=s.notes.single()
        time+=1000;s=b.updateNoteMetadata(s,id,attachments=listOf(newer))
        val live=s.notes.single();val history=s.revisions.single()
        assertEquals(original,history.note)
        assertTrue(unreferencedAttachmentUris(NotebookSnapshot(listOf(original),s.folders),s).isEmpty())
        val deleted=b.moveToTrash(s,id,live)
        assertNull(deleted.notes.firstOrNull());assertEquals(live,deleted.deletedNotes.single().note)
        assertEquals(history,deleted.revisions.single());assertEquals(10,version())
        assertEquals(setOf(source.uri,newer.uri),deleted.referencedAttachmentUris())
        assertTrue(unreferencedAttachmentUris(s,deleted).isEmpty())
        time+=31L*86_400_000
        val reopened=book().snapshot()
        assertTrue(reopened.deletedNotes.single().eligibleForPermanentDelete(time))
        assertEquals(deleted,reopened) // expiry never actually purges
        val restored=b.restoreDeleted(reopened,id)
        assertEquals(live,restored.notes.single());assertTrue(restored.deletedNotes.isEmpty())
        val trashedAgain=b.moveToTrash(restored,id,restored.notes.single())
        val removed=b.permanentlyDelete(trashedAgain,id,trashedAgain.deletedNotes.single())
        assertTrue(removed.notes.isEmpty()&&removed.deletedNotes.isEmpty()&&removed.revisions.isEmpty())
        assertEquals(setOf(source.uri,newer.uri),unreferencedAttachmentUris(trashedAgain,removed))
        assertEquals(6,version())
    }

    @Test fun missingHistoricalFolderTagsRequireExplicitRemapAndBatchPreflight(){
        val b=book()
        var s=b.createFolder(b.snapshot(),"Removable folder")
        val f=s.folders.last()
        s=b.createTag(s,"Old tag");val tag=s.tags.single()
        s=b.saveSnapshot(s,null,"First","Keep text",folderId=f.id,newTags=listOf(tag.id))
        s=b.saveSnapshot(s,null,"Second","Other text")
        val first=s.notes[0];val second=s.notes[1]
        s=b.moveToTrashBatch(s,listOf(first,second))
        s=b.deleteEmptyFolder(s,f.id)
        s=b.deleteTag(s,tag.id)
        val raw=Files.readAllBytes(path);val before=s
        assertThrows(IllegalArgumentException::class.java){b.restoreAllDeleted(s,s.deletedNotes)}
        assertThrows(IllegalArgumentException::class.java){b.restoreDeleted(s,first.id)}
        assertArrayEquals(raw,Files.readAllBytes(path))
        s=b.restoreDeleted(s,first.id,remap=true,folderId=null,tagIds=emptyList())
        assertEquals(first.copy(folderId=null,tags=emptyList()),s.notes.single())
        assertEquals(listOf(second),s.deletedNotes.map{it.note})
        assertThrows(NotebookChanged::class.java){b.permanentlyDeleteAll(before,before.deletedNotes)}
        val exact=s.deletedNotes
        s=b.restoreDeletedBatch(s,exact)
        assertEquals(listOf(first.id,second.id),s.notes.map{it.id})
        assertTrue(s.deletedNotes.isEmpty())
    }

    @Test fun actualVersionRestoreRetainsCurrentMetadataAndCreatesPriorVersion(){
        val b=book()
        var s=b.createTag(b.snapshot(),"Context")
        val tag=s.tags.single()
        val draft=Draft(null,"First","Earlier writing",folderId="work",tags=listOf(tag.id)).withPaperCover(12)!!
        s=b.commitDraft(s,draft);val first=s.notes.single();assertEquals(10,version())
        assertTrue(s.revisions.isEmpty())
        time+=1000
        s=b.commitDraft(s,Draft(first,"Second","Current writing").withCover(1,null)!!)
        val changed=s.notes.single();val revision=s.revisions.single()
        assertEquals(first,revision.note)
        s=b.moveNote(s,changed.id,"personal",changed)
        s=b.updateNoteMetadata(s,changed.id,pinned=true,favorite=true,archived=true)
        val current=s.notes.single()
        assertEquals(listOf(revision),s.revisions)
        time+=1000
        val raw=Files.readAllBytes(path)
        assertThrows(NotebookChanged::class.java){b.restoreRevision(s,current.id,revision.id,changed)}
        assertArrayEquals(raw,Files.readAllBytes(path))
        val restored=b.restoreRevision(s,current.id,revision.id,current)
        val n=restored.notes.single()
        assertEquals(first.title,n.title);assertEquals(first.body,n.body);assertEquals(12,n.paperCoverIndex)
        assertEquals(current.id,n.id);assertEquals(current.folderId,n.folderId);assertEquals(current.tags,n.tags)
        assertTrue(n.pinned&&n.favorite&&n.archived);assertEquals(current.archivedAt,n.archivedAt)
        assertEquals(current,restored.revisions.first().note);assertEquals(revision,restored.revisions.last())
        assertEquals(restored,b.snapshot())
        val bytes=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).put("version",9).toString().toByteArray()
        Files.write(path,bytes);assertThrows(Exception::class.java){b.snapshot()}
        assertArrayEquals(bytes,Files.readAllBytes(path))
    }

    @Test fun selectedBatchPermanentDeleteNeverTouchesUnselectedHistory(){
        val b=book();var s=b.saveSnapshot(b.snapshot(),null,"A","First")
        s=b.saveSnapshot(s,null,"B","Second")
        val a=s.notes.first();val c=s.notes.last()
        s=b.saveSnapshot(s,a.id,"A changed","First edit")
        s=b.saveSnapshot(s,c.id,"B changed","Second edit")
        val live=s.notes
        s=b.moveToTrashBatch(s,live)
        val selected=s.deletedNotes.first();val other=s.deletedNotes.last()
        val after=b.permanentlyDeleteBatch(s,listOf(selected))
        assertEquals(listOf(other),after.deletedNotes);assertEquals(listOf(other.id),after.revisions.map{it.noteId})
        val raw=Files.readAllBytes(path)
        assertThrows(NotebookChanged::class.java){b.permanentlyDeleteAll(after,s.deletedNotes)}
        assertArrayEquals(raw,Files.readAllBytes(path))
        assertEquals(0,b.permanentlyDeleteAll(after,after.deletedNotes).revisions.size)
    }

    @Test fun newCoverAndArchivedOriginalDraftSchemaProtectActualMetadata(){
        val b=book()
        val d=Draft(null,"Cover","Actual writing").withPaperCover(12)!!
        val f=tmp.root.toPath().resolve("draft.json");val store=DraftFileStore(f)
        store.writeExpected(null,d)
        assertEquals(8,JSONObject(String(Files.readAllBytes(f),Charsets.UTF_8)).getInt("version"))
        val saved=b.commitDraft(b.snapshot(),d)
        val archived=b.updateNoteMetadata(saved,saved.notes.single().id,archived=true)
        val original=archived.notes.single()
        val edit=Draft(original,original.title,original.body)
        store.writeExpected(d,edit);assertEquals(edit,store.load())
        val bad=JSONObject(String(Files.readAllBytes(f),Charsets.UTF_8)).put("version",7).toString().toByteArray()
        Files.write(f,bad);assertThrows(Exception::class.java){store.load()}
        assertArrayEquals(bad,Files.readAllBytes(f))
    }
    @Test fun originalDraftAndMediaReferenceRemainProtectedUntilActualDiscard(){
        val source=NoteAttachment("old","Kept original","text/plain",1,"content://fixture/original")
        val b=book()
        val saved=b.saveSnapshot(b.snapshot(),null,"Note","Text",newAttachments=listOf(source))
        val note=saved.notes.single()
        val edited=Draft(note,note.title,note.body,attachments=emptyList())
        assertEquals(setOf(source.uri),liveEditorAttachmentUris(edited,emptyList(),emptyList()))
        val draftStore=DraftFileStore(tmp.root.toPath().resolve("draft.json"))
        val mediaStore=DraftFileStore(tmp.root.toPath().resolve("media.json"))
        draftStore.writeExpected(null,edited)
        var released=false
        assertFalse(draftStore.releaseIfUnreferenced(mediaStore,source.uri){released=true})
        assertFalse(released)
        draftStore.removeExpected(edited)
        val token=MediaHandoffTicket("00000000-0000-4000-8000-000000000004",edited.draftId,"picker")
        val handoff=MediaHandoffRecord(edited,token)
        mediaStore.writeHandoffExpected(null,handoff)
        assertFalse(draftStore.releaseIfUnreferenced(mediaStore,source.uri){released=true})
        mediaStore.removeHandoffExpected(handoff)
        assertTrue(draftStore.releaseIfUnreferenced(mediaStore,source.uri){released=true})
        assertTrue(released)
    }

}
