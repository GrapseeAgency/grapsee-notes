package com.grapsee.notes

import java.nio.file.Files
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperCollectionTagMoveTest {
    @get:Rule val tmp=TemporaryFolder()
    private val path get()=tmp.root.toPath().resolve("book.json")
    private fun book()=Notebook(path,now={1_800_000_000_000})
    private fun version()=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getInt("version")
    private fun rule(kind:PaperCollectionRuleKind,value:String)=PaperCollectionRule(kind,value)

    @Test fun pinnedTagAndAssignmentAtomicallyPreserveOtherMetadataAndLegacyVersion(){
        val b=book()
        var s=b.saveSnapshot(b.snapshot(),null,"First","Exact rich text",folderId="work")
        s=b.saveSnapshot(s,null,"Second","Keep archive")
        s=b.createTag(s,"Original",2)
        val original=s.tags.single()
        val first=s.notes.first();val second=s.notes.last()
        s=b.updateNoteMetadata(s,first.id,tags=listOf(original.id),favorite=true)
        // A pre-D archived record has no trustworthy archival timestamp.
        // Preserve that exact legacy flag while exercising B's v6->v8->v6
        // tag schema; an actual NEW archive now deliberately emits v10.
        val legacy=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8))
        val records=legacy.getJSONArray("notes")
        for(i in 0 until records.length())if(records.getJSONObject(i).getString("id")==second.id)
            records.getJSONObject(i).put("archived",true)
        val legacyBytes=legacy.toString().toByteArray()
        Files.write(path,legacyBytes);s=b.snapshot()
        assertTrue(s.notes.last().archived);assertNull(s.notes.last().archivedAt)
        assertArrayEquals(legacyBytes,Files.readAllBytes(path))
        assertEquals(6,version())
        val before=s.notes
        s=b.createTag(s,"New pinned",3,pinned=true,noteIds=listOf(first.id,second.id))
        val tag=s.tags.last()
        assertTrue(tag.pinned);assertEquals(8,version());assertEquals(s,book().snapshot())
        assertEquals(before[0].copy(tags=listOf(original.id,tag.id)),s.notes.first())
        assertEquals(before[1].copy(tags=listOf(tag.id)),s.notes.last())
        val bytes=Files.readAllBytes(path)
        assertThrows(IllegalArgumentException::class.java){b.updateTag(s,tag.id,tag.name,3,noteIds=listOf("missing"))}
        assertThrows(IllegalArgumentException::class.java){b.updateTag(s,tag.id,tag.name,3,noteIds=listOf(first.id,first.id))}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        val changed=b.updateTag(s,tag.id,"Renamed",4,pinned=false,noteIds=listOf(second.id))
        assertEquals(before.first(),changed.notes.first());assertEquals(listOf(tag.id),changed.notes.last().tags)
        assertEquals(6,version());assertFalse(changed.tags.last().pinned)
        assertThrows(NotebookChanged::class.java){b.updateTag(s,tag.id,"Stale",3)}
    }

    @Test fun actualTypedAllAnyLocationAndChecklistRulesMatchRealRecords(){
        val b=book();val now=1_800_000_000_000L
        val t=NoteTag("t","Research")
        val a=Note("a","Open","- [ ] Item",now,folderId="work",tags=listOf("t"),checklist=true)
        val c=Note("c","Completed","- [x] Item",now-86_400_000,folderId="work",checklist=true)
        val old=Note("o","Old","Text",now-10*86_400_000,folderId=null)
        val archived=Note("r","Archived","Text",now,archived=true,tags=listOf("t"),attachments=listOf(NoteAttachment("i","a","text/plain",1,"content://fixture/a")))
        val literal=Note("l","Literal","- [ ] Not a task",now,richVersion=1,checklist=false)
        val empty=Note("e","Empty task","- [ ] ",now,checklist=true)
        val s=NotebookSnapshot(listOf(a,c,old,archived,literal,empty),starterFolders,listOf(t))
        val open=rule(PaperCollectionRuleKind.CHECKLIST,"open")
        val complete=rule(PaperCollectionRuleKind.CHECKLIST,"complete")
        val folder=rule(PaperCollectionRuleKind.LOCATION,"folder:work")
        val tag=rule(PaperCollectionRuleKind.TAG,"t")
        val attachment=rule(PaperCollectionRuleKind.ATTACHMENT,"has")
        assertEquals(listOf("a"),paperCollectionPreview(s,listOf(open,folder),true,now).map{it.id})
        assertEquals(listOf("c"),paperCollectionPreview(s,listOf(complete),true,now).map{it.id})
        assertEquals(listOf("a"),paperCollectionPreview(s,listOf(tag,attachment),false,now).map{it.id})
        assertEquals(listOf("r"),paperCollectionPreview(s,listOf(rule(PaperCollectionRuleKind.LOCATION,"archived"),tag,attachment),true,now).map{it.id})
        assertEquals(listOf("a","e","l","c"),paperCollectionPreview(s,listOf(rule(PaperCollectionRuleKind.EDITED_WITHIN_DAYS,"2")),true,now).map{it.id})
        assertTrue(paperCollectionPreview(s,listOf(rule(PaperCollectionRuleKind.TAG,"nonexistent")),false,now).isEmpty())
        // Empty explicit rules match active records; default legacy semantics remain active.
        assertEquals(setOf("a","c","o","l","e"),paperCollectionPreview(s,emptyList(),false,now).map{it.id}.toSet())
        assertEquals(listOf("a"),collectionNotes(s.copy(collections=listOf(NoteCollection("legacy","Legacy",tagIds=listOf("t")))),"legacy",now).map{it.id})
    }

    @Test fun collectionRoundTripProtectiveVersionAndRealMoveKeepExactBodyCoverStamp(){
        val b=book();var s=b.createTag(b.snapshot(),"Work tag")
        val tag=s.tags.single()
        val draft=Draft(null,"Move","Actual body",folderId="work",tags=listOf(tag.id)).withPaperCover(3)!!
        s=b.commitDraft(s,draft)
        val note=s.notes.single()
        assertEquals(8,version())
        val rs=listOf(rule(PaperCollectionRuleKind.TAG,tag.id),rule(PaperCollectionRuleKind.LOCATION,"folder:work"))
        s=b.saveCollection(s,name="Actual",requireAll=true,rules=rs)
        val c=s.collections.single()
        assertEquals(listOf(tag.id),c.initialTagIds)
        assertEquals(listOf(note.id),collectionNotes(s,c.id).map{it.id})
        assertEquals(s,book().snapshot())
        val bytes=Files.readAllBytes(path)
        assertThrows(IllegalArgumentException::class.java){b.saveCollection(s,id=c.id,name=c.name,rules=listOf(rule(PaperCollectionRuleKind.LOCATION,"folder:missing")))}
        assertThrows(IllegalArgumentException::class.java){b.moveNote(s,note.id,"missing",note)}
        assertThrows(NotebookChanged::class.java){b.moveNote(s,note.id,"personal",note.copy(body="Stale"))}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        val moved=b.moveNote(s,note.id,"personal",note)
        assertEquals(note.copy(folderId="personal"),moved.notes.single())
        assertTrue(collectionNotes(moved,c.id).isEmpty())
        assertEquals(moved,book().snapshot())
        // Unrelated edit keeps typed rules; only a deliberate replacement modifies them.
        val renamed=b.saveCollection(moved,id=c.id,name="Changed name",requireAll=c.requireAll)
        assertEquals(rs,renamed.collections.single().rules)
        val raw=String(Files.readAllBytes(path),Charsets.UTF_8)
        Files.write(path,JSONObject(raw).put("version",7).toString().toByteArray())
        assertThrows(Exception::class.java){b.snapshot()}
        Files.write(path,raw.toByteArray())
        val removed=b.deleteTag(renamed,tag.id)
        assertEquals(listOf(rs.last()),removed.collections.single().rules);assertTrue(removed.notes.single().tags.isEmpty())
        assertThrows(IllegalArgumentException::class.java){b.deleteEmptyFolder(removed,"work")}
    }

    @Test fun newExplicitCoverCheckpointCannotBeReadUnderPriorVersion(){
        val b=book();val draft=Draft(null,"Real artwork","Text").withPaperCover(4)!!
        val file=tmp.root.toPath().resolve("draft.json");val store=DraftFileStore(file)
        store.writeExpected(null,draft)
        val root=JSONObject(String(Files.readAllBytes(file),Charsets.UTF_8))
        assertEquals(6,root.getInt("version"));assertEquals(draft,store.load())
        Files.write(file,root.put("version",5).toString().toByteArray())
        assertThrows(Exception::class.java){store.load()}
        val s=b.commitDraft(b.snapshot(),draft);assertEquals(8,version())
        assertEquals(4,s.notes.single().paperCoverIndex)
    }
}
