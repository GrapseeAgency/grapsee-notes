package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class DraftExitConfirmationTest{
    private val a=Draft(null,"A","First actual draft",draftId="draft-a")
    private val b=Draft(null,"B","Second actual draft",draftId="draft-b")
    @Test fun staleEditorBackAndConfirmationCannotDiscardAnotherDraft(){
        assertEquals(EditorExitDecision.ConfirmDiscard,editorExitDecision(a.draftId,a,false,false,false))
        val old=requireNotNull(DraftExitConfirmation.forOwner(DraftExitAction.Discard,a.draftId,a,false,false,false))
        assertTrue(old.canApply(old,a,false,false,false))
        assertTrue(old.canApply(old,a.copy(body="Latest typing in the same editor"),false,false,false))
        assertFalse(old.matches(null));assertFalse(old.canApply(old,b,false,false,false))
        assertEquals(EditorExitDecision.Ignore,editorExitDecision(a.draftId,b,false,false,false))
        assertEquals(EditorExitDecision.Ignore,editorExitDecision(a.draftId,null,false,false,false))
        assertNull(DraftExitConfirmation.forOwner(DraftExitAction.Discard,a.draftId,b,false,false,false))
    }
    @Test fun cancelledOrReopenedSameEditorRequiresExactActiveInstance(){
        val first=requireNotNull(DraftExitConfirmation.forOwner(DraftExitAction.Discard,a.draftId,a,false,false,false))
        val again=requireNotNull(DraftExitConfirmation.forOwner(DraftExitAction.Discard,a.draftId,a,false,false,false))
        assertNotSame(first,again);assertEquals(first.draftId,again.draftId)
        assertFalse(first.canApply(null,a,false,false,false))
        assertFalse(first.canApply(again,a,false,false,false))
        assertFalse(again.canApply(first,a,false,false,false))
        assertTrue(again.canApply(again,a,false,false,false))
    }
    @Test fun currentOwnerRealBusySaveRecordingAndCleanBackBehaviorPreserved(){
        val clean=Draft(null,"","",draftId="clean")
        assertEquals(EditorExitDecision.CloseClean,editorExitDecision(clean.draftId,clean,false,false,false))
        assertEquals(EditorExitDecision.StopRecording,editorExitDecision(a.draftId,a,false,false,true))
        assertEquals(EditorExitDecision.Ignore,editorExitDecision(a.draftId,a,true,false,false))
        assertEquals(EditorExitDecision.Ignore,editorExitDecision(a.draftId,a,false,true,false))
        val request=requireNotNull(DraftExitConfirmation.forOwner(DraftExitAction.Discard,a.draftId,a,false,false,false))
        assertFalse(request.canApply(request,a,true,false,false));assertFalse(request.canApply(request,a,false,true,false));assertFalse(request.canApply(request,a,false,false,true))
        assertNull(DraftExitConfirmation.forOwner(DraftExitAction.Delete,a.draftId,a,false,false,false))
    }
    @Test fun deleteRequiresExactOriginalNoteAndEditorIncarnation(){
        val original=Note("saved-a","A","First",1L)
        val other=Note("saved-b","B","Second",2L)
        val edited=Draft(original,"A","Edited",draftId="edit-a")
        val reOpen=Draft(original,"A","Edited",draftId="new-edit-a")
        val another=Draft(other,"B","Edited",draftId="edit-b")
        val request=requireNotNull(DraftExitConfirmation.forOwner(DraftExitAction.Delete,edited.draftId,edited,false,false,false))
        assertTrue(request.canApply(request,edited,false,false,false));assertFalse(request.canApply(request,reOpen,false,false,false));assertFalse(request.canApply(request,another,false,false,false))
        assertFalse(request.canApply(request,edited.copy(original=other),false,false,false))
        assertFalse(request.canApply(null,edited,false,false,false))
    }
}
