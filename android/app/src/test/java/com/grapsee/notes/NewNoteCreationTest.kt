package com.grapsee.notes

import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NewNoteCreationTest {
    @get:Rule val tmp=TemporaryFolder()
    private fun book()=Notebook(tmp.root.toPath().resolve("notes.json"))
    @Test fun actualFolderNoteChecklistAndTemplateCreateKeepTheCapturedParent(){
        val b=book();val origin=b.snapshot().folders.single{it.id=="work"}
        val note=checkNotNull(newDraftAtCapturedFolder(origin.id,b.snapshot().folders)).copy(title="Actual writing")
        val first=b.commitDraft(b.snapshot(),note);assertEquals(origin.id,first.notes.single().folderId)
        val list=checkNotNull(newDraftAtCapturedFolder(origin.id,first.folders,checklist=true))
        assertEquals("- [ ] ",list.body);assertTrue(list.checklist)
        val second=b.commitDraft(first,list.copy(title="Actual checklist",body="- [ ] Write test"))
        val template=NoteTemplate("sample-template","Sample template","Actual test template","Actual template note","Private body",false)
        val templateDraft=checkNotNull(applyNoteTemplate(checkNotNull(newDraftAtCapturedFolder(origin.id,second.folders)),template))
        val third=b.commitDraft(second,templateDraft)
        assertTrue(third.notes.all{it.folderId==origin.id})
        val global=checkNotNull(newDraftAtCapturedFolder(null,third.folders)).copy(title="Global writing")
        val final=b.commitDraft(third,global)
        assertNull(final.notes.single{it.id==global.draftId}.folderId)
        assertEquals(final,book().snapshot())
    }
    @Test fun actualMissingFolderRejectsEveryNewDraftWithoutSilentUnfilingOrChangingData(){
        val path=tmp.root.toPath().resolve("notes.json");val b=Notebook(path)
        val before=b.snapshot();val removed=b.deleteEmptyFolder(before,"work")
        val exact=Files.readAllBytes(path)
        assertNull(newDraftAtCapturedFolder("work",removed.folders))
        assertNull(newDraftAtCapturedFolder("work",removed.folders,checklist=true))
        val template=NoteTemplate("sample-template","Template","Description","Title","Actual body",false)
        val wouldBeTemplate=newDraftAtCapturedFolder("work",removed.folders)?.let{applyNoteTemplate(it,template)}
        assertNull(wouldBeTemplate)
        assertEquals(removed,b.snapshot());assertArrayEquals(exact,Files.readAllBytes(path))
        assertNull(checkNotNull(newDraftAtCapturedFolder(null,removed.folders)).folderId)
    }
}
