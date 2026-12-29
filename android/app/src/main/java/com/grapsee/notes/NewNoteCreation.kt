package com.grapsee.notes

/** A captured folder represents an actual user destination, not a hint.
 * Null is deliberately Unfiled; an unavailable non-null destination must
 * never be silently converted to null. Recovery has its own disclosed path. */
internal const val missingNoteOriginFolderMessage="This folder is no longer available. Choose an existing folder or start an unfiled note. Nothing was created."
internal fun newDraftAtCapturedFolder(folderId:String?,folders:List<NoteFolder>,checklist:Boolean=false):Draft?{
    if(folderId!=null&&folders.none{it.id==folderId})return null
    return Draft(null,"",if(checklist)"- [ ] "else"",folderId,checklist=checklist)
}
