package com.grapsee.notes

import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue

/** Real last observed private recovery state, distinct from explicit Save Draft
 * and interrupted picker records. Never call an unreadable record empty. */
internal sealed interface ActiveRecoveryRead {
    data object Loading:ActiveRecoveryRead
    data object Missing:ActiveRecoveryRead
    data object Unreadable:ActiveRecoveryRead
    data class Available(val record:ActiveDraftRecovery,val notebookStatus:ActiveDraftRecoveryBaseStatus,
        val exactCheckpointBase:Boolean,val sameEditorCheckpointOwners:Boolean):ActiveRecoveryRead {
        val canResume:Boolean get()=notebookStatus==ActiveDraftRecoveryBaseStatus.EDITABLE&&exactCheckpointBase&&sameEditorCheckpointOwners
    }
}
/** A fresh read is an actual new rendered authorization, even when the
 * durable record and every displayed field compare structurally equal.
 * Compose must retain its new reference so a current modal can act and an
 * old rendered Desk/modal request cannot. This is transient UI state only. */
internal fun activeRecoveryReadState():androidx.compose.runtime.MutableState<ActiveRecoveryRead> =
    androidx.compose.runtime.mutableStateOf(ActiveRecoveryRead.Loading,androidx.compose.runtime.referentialEqualityPolicy())
internal class ActiveRecoveryPrompt(val shown:ActiveRecoveryRead)
internal sealed interface ActiveEditorRecoveryStatus {
    data object Idle:ActiveEditorRecoveryStatus
    data object Waiting:ActiveEditorRecoveryStatus
    data class Durable(val record:ActiveDraftRecovery):ActiveEditorRecoveryStatus
    data object EarlierCopyKept:ActiveEditorRecoveryStatus
    data object Changed:ActiveEditorRecoveryStatus
    data object Failed:ActiveEditorRecoveryStatus
    data object MediaKept:ActiveEditorRecoveryStatus
}

/** OCCUPIED specifically follows a verified exact shared explicit/media
 * checkpoint read and the untouched foreign journal. A retained media copy
 * for this editor is still real even if later live typing is newer. Never
 * infer a safe media source from CHANGED, FAILED or an unrelated owner. */
internal fun verifiedOccupiedMediaKept(result:ActiveRecoveryWrite,shown:Draft,media:MediaHandoffRecord?):Boolean=
    result.state==ActiveRecoveryWriteState.OCCUPIED&&media?.let{record->
        record.ticket.draftId==shown.draftId&&record.draft.draftId==shown.draftId&&record.draft.original==shown.original
    }==true

/** One transient rendered modal, never persisted across process recreation.
 * Reopening the same exact durable checkpoint after Later is a new request. */
internal class SavedCheckpointReviewScope {
    var token by androidx.compose.runtime.mutableStateOf<Any?>(null);private set
    val visible get()=token!=null
    fun setVisible(value:Boolean){
        if(value){if(token==null)token=Any()}else token=null
    }
    fun matches(shown:Any,shownOwner:Any,currentOwner:Any):Boolean=
        token===shown&&shownOwner===currentOwner
}

/** Separate explicit and picker recovery copies remain visible even when their
 * exact content was already committed. Only a readable, genuinely unsaved
 * copy can become an editor. Selecting a copy never deletes its counterpart. */
internal data class SavedCheckpointResumeSelection(
    val explicit:Draft?,val media:MediaHandoffRecord?,
    val explicitUnreadable:Boolean,val mediaUnreadable:Boolean,
    val explicitCommitted:Boolean,val mediaCommitted:Boolean
){
    val needsReview get()=explicit!=null||media!=null||explicitUnreadable||mediaUnreadable
    val hasCommittedCopy get()=explicitCommitted||mediaCommitted
    val resumeExplicit get()=explicit?.takeUnless{explicitUnreadable||explicitCommitted}
    val resumeMedia get()=media?.takeUnless{mediaUnreadable||mediaCommitted}
    val resume get()=resumeExplicit?:resumeMedia?.draft
    val discardTargetsCommitted get()=if(explicit!=null||explicitUnreadable)explicitCommitted else mediaCommitted
}
internal fun savedCheckpointResumeSelection(notes:List<Note>,explicit:Draft?,media:MediaHandoffRecord?,
    explicitUnreadable:Boolean,mediaUnreadable:Boolean):SavedCheckpointResumeSelection=
    SavedCheckpointResumeSelection(explicit,media,explicitUnreadable,mediaUnreadable,
        !explicitUnreadable&&explicit!=null&&notes.any{committedDraftMatches(it,explicit)},
        !mediaUnreadable&&media!=null&&notes.any{committedDraftMatches(it,media.draft)})
