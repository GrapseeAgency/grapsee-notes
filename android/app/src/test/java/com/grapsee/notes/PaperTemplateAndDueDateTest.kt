package com.grapsee.notes

import java.nio.file.Files
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperTemplateAndDueDateTest {
    @get:Rule val tmp=TemporaryFolder()
    private val dir get()=tmp.root.toPath()
    private fun version(path:java.nio.file.Path)=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getInt("version")
    private val prior=NoteTemplate("old-template","Prior template","Original body","Original title","Actual old body",false)
    private val builtIns get()=listOf(prior)+paperAdditionalTemplates

    @Test fun templateArtworkPersistsAndRespectsExplicitCoverChoices(){
        val blank = Draft(null,"","")
        val expected = mapOf("paper-weekly-planner" to 5, "paper-meeting-notes" to 6, "paper-habit-tracker" to 8)
        for (template in paperAdditionalTemplates) {
            val applied = checkNotNull(applyNoteTemplate(blank,template))
            assertEquals(expected[template.id],applied.paperCoverIndex)
            val book = Notebook(dir.resolve(template.id+".json"))
            book.commitDraft(book.snapshot(),applied)
            assertEquals(expected[template.id],book.snapshot().notes.single().paperCoverIndex)
            val hidden = checkNotNull(applyNoteTemplate(blank.withoutCover()!!,template))
            assertEquals(true,hidden.hideCover)
            assertNull(hidden.paperCoverIndex)
            assertEquals(9,applyNoteTemplate(blank.withPaperCover(9)!!,template)?.paperCoverIndex)
        }
    }

    @Test fun sixRealEditableTemplateDefinitionsApplyThroughActualEditor(){
        assertEquals(listOf("paper-weekly-planner","paper-meeting-notes","paper-daily-journal","paper-habit-tracker","paper-reading-log","paper-project-brief"),paperAdditionalTemplates.map{it.id})
        assertTrue(paperAdditionalTemplates.all(::validNoteTemplate))
        assertTrue(paperAdditionalTemplates.all{it.body.isNotBlank()})
        assertTrue(paperAdditionalTemplates.any{it.runs.isNotEmpty()})
        assertTrue(paperAdditionalTemplates.single{it.id=="paper-habit-tracker"}.checklist)
        val current=Draft(null,"Original writing","Keep",folderId="work",checklistDueAt=1_800_000_000_000L).withPaperCover(9)!!
        assertNull(applyNoteTemplate(current,paperAdditionalTemplates.first()))
        val next=applyNoteTemplate(current,paperAdditionalTemplates.first(),replaceConfirmed=true)!!
        assertEquals("My week",next.title);assertEquals(paperAdditionalTemplates.first().body,next.body)
        assertEquals(current.folderId,next.folderId);assertEquals(current.checklistDueAt,next.checklistDueAt);assertEquals(9,next.paperCoverIndex)
        val book=Notebook(dir.resolve("book.json"))
        val saved=book.commitDraft(book.snapshot(),next)
        assertEquals(paperAdditionalTemplates.first().runs,saved.notes.single().runs)
        assertEquals(next.body,saved.notes.single().body)
        assertEquals(9,version(dir.resolve("book.json")))
    }

    @Test fun privateTemplateSidecarRealFavoritesCustomSaveEditAndDeleteNeverTouchesNotes(){
        val book=Notebook(dir.resolve("book.json"));book.saveSnapshot(book.snapshot(),null,"Existing note","Existing text")
        val notebook=Files.readAllBytes(dir.resolve("book.json"))
        val path=dir.resolve("paper-templates-v1.json")
        val store=PaperTemplateStore(path,builtIns)
        assertEquals(PaperTemplateSnapshot(),store.snapshot());assertFalse(Files.exists(path))
        var s=store.setFavorite(store.snapshot(),prior.id,true)
        assertEquals(listOf(prior.id),s.favoriteIds)
        val bytes=Files.readAllBytes(path)
        assertEquals(s,store.setFavorite(s,prior.id,true));assertArrayEquals(bytes,Files.readAllBytes(path))
        val runs=listOf(RichRun(0,4,"bold","true"))
        s=store.saveCustom(s,title="My custom",description="Private content",noteTitle="My note",body="Text",checklist=false,runs=runs)
        val t=s.customTemplates.single()
        assertEquals(runs,t.runs)
        assertTrue(t.id.startsWith("paper-custom-"))
        s=store.setFavorite(s,t.id,true)
        assertEquals(s,PaperTemplateStore(path,builtIns).snapshot())
        val before=s
        val snapshotBytes=Files.readAllBytes(path)
        assertThrows(IllegalArgumentException::class.java){store.saveCustom(s,title=" MY CUSTOM ",description="Duplicate",noteTitle="Title",body="Body",checklist=false,runs=emptyList())}
        assertThrows(NotebookChanged::class.java){store.saveCustom(s,id=prior.id,title="Overwrite builtin",description="Never",noteTitle="No",body="No",checklist=false,runs=emptyList())}
        assertThrows(IllegalArgumentException::class.java){store.setFavorite(s,"missing",true)}
        assertArrayEquals(snapshotBytes,Files.readAllBytes(path))
        s=store.saveCustom(s,id=t.id,title=t.title,description=t.description,noteTitle=t.noteTitle,body="New text",checklist=false,runs=emptyList())
        assertEquals(t.id,s.customTemplates.single().id);assertEquals("New text",s.customTemplates.single().body)
        assertThrows(NotebookChanged::class.java){store.setFavorite(before,t.id,false)}
        val applied=applyNoteTemplate(Draft(null,"",""),s.customTemplates.single())!!
        assertEquals("New text",applied.body)
        assertArrayEquals(notebook,Files.readAllBytes(dir.resolve("book.json")))
        val deleted=store.deleteCustom(s,t.id)
        assertEquals(listOf(prior.id),deleted.favoriteIds);assertTrue(deleted.customTemplates.isEmpty());assertEquals(builtIns,deleted.templates(builtIns))
        assertArrayEquals(notebook,Files.readAllBytes(dir.resolve("book.json")))
    }

    @Test fun unreadableFutureTemplateSidecarFailsClosed(){
        val path=dir.resolve("templates.json")
        val store=PaperTemplateStore(path,builtIns)
        val s=store.setFavorite(store.snapshot(),prior.id,true)
        val root=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).put("version",2)
        val bytes=root.toString().toByteArray();Files.write(path,bytes)
        assertThrows(Exception::class.java){store.snapshot()}
        assertThrows(Exception::class.java){store.setFavorite(s,prior.id,false)}
        assertArrayEquals(bytes,Files.readAllBytes(path))
    }

    @Test fun explicitChecklistDateAndNewCoverPersistThroughDraftMediaCommitAndClear(){
        val bpath=dir.resolve("book.json");val book=Notebook(bpath)
        val dpath=dir.resolve("draft.json");val drafts=DraftFileStore(dpath)
        val hpath=dir.resolve("media.json");val media=DraftFileStore(hpath)
        val due=1_800_000_000_000L
        val draft=Draft(null,"Actual tasks","- [ ] Item",checklist=true,checklistDueAt=due).withPaperCover(9)!!
        drafts.writeExpected(null,draft);assertEquals(7,version(dpath));assertEquals(draft,drafts.load())
        val ticket=MediaHandoffTicket("00000000-0000-4000-8000-000000000003",draft.draftId,"cover")
        val record=MediaHandoffRecord(draft,ticket)
        media.writeHandoffExpected(null,record);assertEquals(7,version(hpath));assertEquals(record,media.loadHandoff())
        val saved=book.commitDraft(book.snapshot(),draft)
        val note=saved.notes.single();assertEquals(due,note.checklistDueAt);assertEquals(9,note.paperCoverIndex);assertEquals(9,version(bpath))
        assertEquals(saved,book.commitDraft(saved,draft))
        assertThrows(NotebookChanged::class.java){book.commitDraft(saved,draft.copy(checklistDueAt=due+1))}
        assertEquals(saved,Notebook(bpath).snapshot())
        val raw=String(Files.readAllBytes(bpath),Charsets.UTF_8);Files.write(bpath,JSONObject(raw).put("version",8).toString().toByteArray())
        assertThrows(Exception::class.java){book.snapshot()};Files.write(bpath,raw.toByteArray())
        val unchanged=Draft(note,note.title,note.body);assertFalse(unchanged.changed)
        val clear=unchanged.withCover(null,null)!!.copy(checklistDueAt=null)
        assertTrue(clear.changed)
        drafts.writeExpected(draft,clear)
        assertEquals(7,version(dpath)) // original still needs protective schema
        val reset=book.commitDraft(saved,clear);assertEquals(10,version(bpath));assertEquals(note,reset.revisions.single().note)
        assertNull(reset.notes.single().checklistDueAt);assertEquals(note.id,reset.notes.single().id);assertEquals(note.body,reset.notes.single().body)
    }
    @Test fun genuineAttachmentMetadataPendingDraftAndDurableVersionsPreserveUnknownLegacy(){
        val legacy=NoteAttachment("legacy","Scanned document.pdf","application/pdf",7,"content://fixture/legacy")
        val scan=NoteAttachment("actual","Field notes.pdf","application/pdf",12,"content://fixture/scan",1_800_000_000_000L,NoteAttachmentKind.SCAN)
        assertFalse(legacy.hasPaperMetadata);assertTrue(scan.hasPaperMetadata)
        assertEquals(listOf("n" to legacy),decodePendingAttachments(encodePendingAttachments(listOf("n" to legacy))))
        val pending=listOf("n" to legacy,"n" to scan)
        assertEquals(pending,decodePendingAttachments(encodePendingAttachments(pending)))
        val b=Notebook(dir.resolve("book.json"));val drafts=DraftFileStore(dir.resolve("draft.json"))
        val d=Draft(null,"Attachments","Keep body",attachments=listOf(legacy,scan))
        drafts.writeExpected(null,d);assertEquals(7,version(dir.resolve("draft.json")))
        assertEquals(d,drafts.load())
        val s=b.commitDraft(b.snapshot(),d)
        assertEquals(9,version(dir.resolve("book.json")));assertEquals(listOf(legacy,scan),s.notes.single().attachments)
        assertEquals(s,Notebook(dir.resolve("book.json")).snapshot())
        val original=s.notes.single()
        val changed=b.removeAttachment(s,original.id,scan.id)
        assertEquals(listOf(legacy),changed.notes.single().attachments)
        assertEquals(10,version(dir.resolve("book.json")));assertEquals(original,changed.revisions.single().note)
        assertNull(changed.notes.single().attachments.single().sourceKind)
        assertEquals(original.body,changed.notes.single().body)
    }

    @Test fun atomicBatchAttachmentUnlinkPreflightsAllAndPreservesUnrelated(){
        val b=Notebook(dir.resolve("book.json"))
        val first=NoteAttachment("f1","First","text/plain",1,"content://fixture/first")
        val keep=NoteAttachment("keep","Unrelated","text/plain",1,"content://fixture/keep")
        val second=NoteAttachment("f2","Second","text/plain",1,"content://fixture/second",1_800_000_000_000L,NoteAttachmentKind.FILE)
        var s=b.saveSnapshot(b.snapshot(),null,"Note 1","First content",newAttachments=listOf(first,keep))
        s=b.saveSnapshot(s,null,"Note 2","Second content",newAttachments=listOf(second))
        val a=s.notes[0];val c=s.notes[1]
        val raw=Files.readAllBytes(dir.resolve("book.json"))
        assertThrows(NotebookChanged::class.java){b.removeAttachments(s,listOf(a.id to first.id,c.id to "missing"))}
        assertThrows(IllegalArgumentException::class.java){b.removeAttachments(s,listOf(a.id to first.id,a.id to first.id))}
        assertArrayEquals(raw,Files.readAllBytes(dir.resolve("book.json")))
        val next=b.removeAttachments(s,listOf(a.id to first.id,c.id to second.id))
        assertEquals(listOf(a.copy(attachments=listOf(keep)),c.copy(attachments=emptyList())),next.notes)
        assertEquals(next,b.snapshot())
        assertThrows(NotebookChanged::class.java){b.removeAttachments(s,listOf(a.id to keep.id))}
    }

}
