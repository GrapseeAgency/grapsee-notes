package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DraftEditorTest {
    @get:Rule val folder=TemporaryFolder()
    private val book get()=Notebook(folder.root.toPath().resolve("notes.json"))
    private val drafts get()=DraftFileStore(folder.root.toPath().resolve("editor-draft.json"))
    @Test fun saveAcceptanceKeepsOneExactDraftAndUsesLatestNativeText(){
        val blank=Draft(null,"","")
        assertEquals(DraftSaveDecision.EMPTY,draftSaveDecision(blank,false))
        val accepted=acceptDraftSave(blank,null,"finish-editor-media",false)!!
        assertFalse(accepted.asDraft)
        assertNull(acceptDraftSave(blank,accepted,null,false))
        assertNull(acceptDraftSave(blank,null,"save-note",false))
        assertTrue(accepted.belongsTo(blank.copy(title="Native title",body="Final IME text")))
        val complete=blank.copy(title="Native title",body="Final IME text")
        assertEquals(DraftSaveDecision.COMMIT,draftSaveDecision(complete,false))
        assertFalse(accepted.belongsTo(Draft(null,"Other note","")))
        assertFalse(accepted.belongsTo(null))
        val blankTask=Draft(null,"","- [ ] ",checklist=true)
        assertEquals(DraftSaveDecision.EMPTY,draftSaveDecision(blankTask,false))
        assertTrue(acceptDraftSave(blankTask,null,null,true)!!.asDraft)
        val initial=book.snapshot()
        drafts.writeExpected(null,complete)
        val saved=book.commitDraft(initial,complete)
        assertEquals("Final IME text",saved.notes.single().body)
        assertEquals(saved,book.commitDraft(initial,complete))
        assertEquals(1,book.snapshot().notes.size)
        val persisted=saved.notes.single()
        assertEquals(DraftSaveDecision.UNCHANGED,draftSaveDecision(Draft(persisted,persisted.title,persisted.body),false))
    }
    @Test fun savedDraftIsNotNoteAndCommittedRetryIsIdempotent(){
        val book=book
        val original=book.snapshot()
        val tag=book.createTag(original,"Research")
        val draft=Draft(null,"Real title","Real body",tags=listOf(tag.tags.single().id),favorite=true,pinned=true,artIndex=9)
        drafts.write(draft)
        assertEquals(draft,drafts.load())
        assertTrue(book.snapshot().notes.isEmpty())
        val saved=book.commitDraft(tag,draft)
        assertEquals(draft.draftId,saved.notes.single().id)
        assertEquals(draft.draftId,saved.notes.single().committedDraftId)
        assertEquals(9,noteArtworkIndex(saved.notes.single()))
        assertTrue(saved.notes.single().favorite&&saved.notes.single().pinned)
        // Simulate crash after note commit, before checkpoint cleanup.
        assertEquals(saved,book.commitDraft(tag,drafts.load()!!))
        assertEquals(1,book.snapshot().notes.size)
        drafts.remove(draft.draftId)
        assertNull(drafts.load())
    }
    @Test fun originalEditCasAndConflictCopyPreserveActualMetadata(){
        val n=book
        val first=n.commitDraft(n.snapshot(),Draft(null,"Original","Body",artIndex=8))
        val original=first.notes.single()
        val d=Draft(original,"My draft","Changed",artIndex=9,pinned=true)
        drafts.write(d)
        val external=n.saveSnapshot(first,original.id,"External change","External")
        assertThrows(NotebookChanged::class.java){n.commitDraft(first,d)}
        assertThrows(NotebookChanged::class.java){n.commitDraft(external,d)}
        assertEquals(d,drafts.load())
        val copied=n.commitDraft(external,d,copyAsNew=true)
        assertEquals(2,copied.notes.size)
        assertEquals("External change",copied.notes.first{it.id==original.id}.title)
        assertEquals(9,noteArtworkIndex(copied.notes.first{it.id==d.draftId}))
    }
    @Test fun markdownAndChecklistOperationsPreserveProseAndOtherItems(){
        val bold=applyRichCommandCore("selected",emptyList(),emptyMap(),"bold",0,8)!!
        assertEquals("selected",bold.text)
        assertEquals(listOf(RichRun(0,8,"bold","true")),bold.runs)
        assertEquals(0,bold.selectionStart);assertEquals(8,bold.selectionEnd)
        val off=applyRichCommandCore(bold.text,bold.runs,bold.pending,"bold",0,8)!!
        assertEquals("selected",off.text);assertTrue(off.runs.isEmpty())
        val body="Intro\n- [ ] One\nProse\n- [x] Two"
        assertEquals("Intro\n- [x] One\nProse\n- [x] Two",changeChecklistLine(body,1){it.copy(checked=true)})
        assertEquals("Intro\n- [x] Two\nProse\n- [ ] One",moveChecklistLine(body,3,-1))
        assertEquals("New intro\n- [ ] One\n- [x] Two",changeChecklistIntro(body,"New intro"))
        val numbered=applyRichCommandCore("A\nB",emptyList(),emptyMap(),"numbered",0,3)!!
        assertEquals("A\nB",numbered.text)
        assertEquals(listOf(RichRun(0,3,"list","numbered")),numbered.runs)
        val noList=applyRichCommandCore(numbered.text,numbered.runs,emptyMap(),"numbered",0,3)!!
        assertEquals("A\nB",noList.text);assertTrue(noList.runs.isEmpty())
    }
    @Test fun privateMediaMetadataAndCreatedDateRoundTripWithoutFileCopy(){
        val att=NoteAttachment("real","Document photo.jpg","image/jpeg",100,"content://com.grapsee.notes.editorfiles/editor_media/real.jpg")
        val d=Draft(null,"","",attachments=listOf(att),created=1234L,modified=5678L)
        assertTrue(d.valid)
        drafts.write(d);assertEquals(d,drafts.load())
        val saved=book.commitDraft(book.snapshot(),d).notes.single()
        assertEquals(1234L,saved.created)
        assertEquals(listOf(att),saved.attachments)
        assertEquals(saved,book.snapshot().notes.single())
    }
}
