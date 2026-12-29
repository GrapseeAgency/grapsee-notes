package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperReaderTemplateCasTest{
    @Test fun readerAttachmentConfirmationRejectsSameIdReplacementAndUnrelatedNotebookChange(){
        val file=NoteAttachment("file","Original.pdf","application/pdf",42,"content://private/original")
        val note=Note("note","Title","Body",100L,attachments=listOf(file))
        val other=Note("other","Other","Keep",101L)
        val exact=NotebookSnapshot(listOf(note,other),emptyList())
        val target=PaperReaderAttachmentRemoval(exact,note.id,file)
        assertTrue(target.matches(exact))
        assertFalse(target.matches(exact.copy(notes=listOf(note.copy(attachments=listOf(file.copy(uri="content://private/replacement"))),other))))
        assertFalse(target.matches(exact.copy(notes=listOf(note,other.copy(body="Other edit")))))
        assertFalse(target.matches(exact.copy(notes=listOf(other))))
        assertFalse(PaperReaderAttachmentRemoval(exact,other.id,file).matches(exact))
    }
    @Test fun templatePreviewNeverSilentlyOverwritesNewImeInputOrAnotherDraft(){
        val template=NoteTemplate("actual","Template","Description","Title","Body",false)
        val draft=Draft(null,"Current","Existing",draftId="actual-draft",created=100L,modified=100L)
        val target=PaperTemplateUseTarget(template,draft)
        assertTrue(target.matches(template,draft))
        assertFalse(target.matches(template,draft.copy(body="Existing + IME",modified=101L)))
        assertFalse(target.matches(template,draft.copy(draftId="other")))
        assertFalse(target.matches(template.copy(body="Changed template"),draft))
        assertFalse(target.matches(template,null))
        val standalone=PaperTemplateUseTarget(template,null)
        assertTrue(standalone.matches(template,null));assertFalse(standalone.matches(template,draft))
    }
}
