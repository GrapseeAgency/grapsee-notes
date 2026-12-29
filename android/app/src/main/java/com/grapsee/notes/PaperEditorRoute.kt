package com.grapsee.notes

internal enum class PaperEditorRoute { BlankNote, PopulatedNote, Checklist }
/** A storage checklist may contain real prose and task runs. This visual
 * projection preserves the canonical checklist flag/body and does not use
 * title, note ID, fixture identity, or destructive conversion. */
internal fun paperEditorRoute(draft:Draft):PaperEditorRoute {
    val mixed=draft.checklist&&draft.body.lineSequence().any{line->checklistTask(line)==null&&checklistProseText(line).isNotBlank()}
    return when {
        mixed->PaperEditorRoute.PopulatedNote
        draft.checklist->PaperEditorRoute.Checklist
        draft.original!=null->PaperEditorRoute.PopulatedNote
        else->PaperEditorRoute.BlankNote
    }
}
