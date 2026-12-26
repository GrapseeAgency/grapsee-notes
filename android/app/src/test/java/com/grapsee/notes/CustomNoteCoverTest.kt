package com.grapsee.notes

import java.nio.file.Files
import java.util.Base64
import java.util.UUID
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CustomNoteCoverTest {
    @get:Rule val temp=TemporaryFolder()
    private val red=CustomNoteCover("iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4IKLxH4QBE0sEV4QcGWEAAAAASUVORK5CYII=",2,1)
    private val green=CustomNoteCover("iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGPg2lLxH4QBEUMEa4rEBpEAAAAASUVORK5CYII=",2,1)
    @Test fun genuinePngIntegrityAndMeaningfulImageOnlyContent(){
        assertTrue(red.isValid);assertTrue(green.isValid)
        assertEquals(red,CustomNoteCover.fromPng(red.bytes(),2,1))
        assertFalse(red.copy(width=1,height=2).isValid)
        assertFalse(red.copy(width=769).isValid)
        assertFalse(red.copy(mime="image/jpeg").isValid)
        assertFalse(red.copy(data=red.data.trimEnd('=')).isValid)
        val corrupt=red.bytes().apply{this[45]=(this[45].toInt() xor 1).toByte()}
        assertFalse(red.copy(data=Base64.getEncoder().encodeToString(corrupt)).isValid)
        assertFalse(red.copy(data=Base64.getEncoder().encodeToString(red.bytes().dropLast(1).toByteArray())).isValid)
        assertFalse(red.copy(data=Base64.getEncoder().encodeToString(ByteArray(CustomNoteCover.maximumBytes+1))).isValid)
        val empty=Draft(null,"","").withCover(null,red)!!
        assertTrue(empty.valid);assertTrue(empty.attachments.isEmpty());assertTrue(empty.changed)
        assertEquals(DraftSaveDecision.COMMIT,draftSaveDecision(empty,false))
        assertNull(empty.withCover(2,red))
    }
    @Test fun explicitCustomPresetAndAutomaticSelectionIsIndependentOfThemeAttachmentsAndTemplate(){
        val before=Draft(null,"Title","Text",artIndex=19,themeIndex=15,paperColor="#ABCDEF",penColor="#112233")
        // Selecting a candidate alone cannot mutate the immutable draft.
        val candidate=red
        assertNull(before.customCover);assertEquals(19,before.artIndex)
        val applied=before.withCover(null,candidate)!!
        assertEquals(candidate,applied.customCover);assertNull(applied.artIndex)
        assertEquals(before.themeIndex,applied.themeIndex);assertEquals(before.paperColor,applied.paperColor)
        assertEquals(before.penColor,applied.penColor);assertTrue(applied.changed)
        assertEquals(before,applied.withCover(19,null))
        val automatic=applied.withCover(null,null)!!
        assertNull(automatic.customCover);assertNull(automatic.artIndex)
        assertNull(applied.withCover(20,null))
        val template=NoteTemplate("test","Template","Editable content","Starter","Starter body",false)
        assertEquals(red,applyNoteTemplate(applied,template,true)?.customCover)
    }
    @Test fun exactPrivateDraftAndCoverHandoffRoundTripNoAttachmentMerge(){
        val path=temp.root.toPath().resolve("draft.json")
        val handoffPath=temp.root.toPath().resolve("handoff.json")
        val store=DraftFileStore(path)
        val handoff=DraftFileStore(handoffPath)
        val draft=Draft(null,"Unsaved","Actual text",themeIndex=4).withCover(null,red)!!
        store.writeExpected(null,draft)
        assertEquals(draft,store.load())
        assertEquals(4,JSONObject(String(Files.readAllBytes(path))).getInt("version"))
        val ticket=MediaHandoffTicket(UUID.randomUUID().toString(),draft.draftId,"cover")
        val record=MediaHandoffRecord(draft,ticket)
        handoff.writeHandoffExpected(null,record)
        assertEquals(record,handoff.loadHandoff())
        assertEquals(draft,mergeHandoffAttachment(record,ticket,null))
        assertNull(mergeHandoffAttachment(record,ticket,NoteAttachment("id","wrong.png","image/png",10,"content://example/wrong")))
        assertNull(mergeHandoffAttachment(record,ticket.copy(token=UUID.randomUUID().toString()),null))
        val newer=draft.withCover(null,green)!!
        store.writeExpected(draft,newer)
        assertThrows(DraftCheckpointChanged::class.java){store.removeExpected(draft)}
        assertEquals(newer,store.load())
        handoff.removeHandoffExpected(record);assertNull(handoff.loadHandoff())
        assertEquals(newer,store.load())
    }
    @Test fun persistedCoverExactCommitReplayConflictCopyDeleteAndDowngrade(){
        val path=temp.root.toPath().resolve("notebook.json")
        val store=Notebook(path)
        val initial=store.snapshot()
        val draft=Draft(null,"Private cover","Actual text",themeIndex=7,
            attachments=listOf(NoteAttachment("attached","file.txt","text/plain",3,"content://example/file")))
            .withCover(null,red)!!
        val first=store.commitDraft(initial,draft)
        val saved=first.notes.single()
        assertEquals(red,saved.customCover);assertNull(saved.artIndex);assertEquals(1,saved.attachments.size)
        assertEquals(7,saved.themeIndex);assertEquals(first,store.snapshot())
        val bytes=Files.readAllBytes(path)
        assertEquals(6,JSONObject(String(bytes)).getInt("version"))
        assertEquals(first,store.commitDraft(initial,draft));assertArrayEquals(bytes,Files.readAllBytes(path))
        val changedReplay=draft.withCover(null,green)!!
        assertThrows(NotebookChanged::class.java){store.commitDraft(first,changedReplay)}
        val edit=Draft(saved,saved.title,saved.body)
        assertFalse(edit.changed);assertEquals(DraftSaveDecision.UNCHANGED,draftSaveDecision(edit,false))
        val updated=store.commitDraft(first,edit.withCover(null,green)!!)
        assertEquals(green,updated.notes.single().customCover)
        val stale=edit.copy(title="Stale",draftId=UUID.randomUUID().toString())
        assertThrows(NotebookChanged::class.java){store.commitDraft(updated,stale)}
        val copy=Draft(null,"Copy","Actual copy",customCover=red)
        val added=store.commitDraft(updated,copy,copyAsNew=true)
        assertEquals(2,added.notes.size);assertEquals(red,added.notes.first{it.id==copy.draftId}.customCover)
        val removed=store.removeSnapshot(added,copy.draftId)
        assertEquals(green,removed.notes.single().customCover)
        val file=JSONObject(String(Files.readAllBytes(path)))
        val downgraded=file.put("version",5).toString().toByteArray()
        Files.write(path,downgraded)
        assertThrows(InvalidNotebook::class.java){store.snapshot()}
        assertArrayEquals(downgraded,Files.readAllBytes(path))
    }

    @Test fun actualCoverOnlySavesAndReopensUntitledWhileBlankPresetStillInvalid(){
        val path=temp.root.toPath().resolve("image-only.json")
        val book=Notebook(path)
        val initial=book.snapshot()
        val preset=Draft(null,"","").withCover(19,null)!!
        assertFalse(preset.valid)
        assertThrows(IllegalArgumentException::class.java){book.commitDraft(initial,preset)}
        val image=preset.withCover(null,red)!!
        assertTrue(image.valid);assertFalse(image.hasWrittenContent)
        val saved=book.commitDraft(initial,image)
        assertEquals("Untitled note",saved.notes.single().displayTitle)
        assertEquals(red,book.snapshot().notes.single().customCover)
        val template=NoteTemplate("starter","Starter","Editable","Title","Body",false)
        assertEquals(red,applyNoteTemplate(image,template)?.customCover)
    }
}
