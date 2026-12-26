package com.grapsee.notes

/** One explicit destination, saved independently of notebook loading and editor
 * state. Selecting the active Folders tab can never toggle back to Notes. */
internal sealed interface NotesDestination {
    data object Home : NotesDestination
    data object Folders : NotesDestination
    data class Folder(val id:String) : NotesDestination

    fun savedValue():String = when(this) {
        Home -> "home"
        Folders -> "folders"
        is Folder -> "folder:"+id
    }

    companion object {
        fun restore(value:String?):NotesDestination = when {
            value=="folders" -> Folders
            value!=null && value.startsWith("folder:") && value.length>7 ->
                Folder(value.substring(7))
            else -> Home
        }
    }
}
internal sealed interface NotesNavigation {
    data object NotesTab : NotesNavigation
    data object FoldersTab : NotesNavigation
    data object Back : NotesNavigation
    data class OpenFolder(val id:String) : NotesNavigation
}

/** The only transitions between Notes, Folders and Folder Detail. A delayed
 * row callback cannot navigate from Home, and repeating a Folders selection
 * is an idempotent selection, not a toggle. */
internal fun NotesDestination.navigate(event:NotesNavigation):NotesDestination = when(event) {
    NotesNavigation.NotesTab -> NotesDestination.Home
    NotesNavigation.FoldersTab -> NotesDestination.Folders
    NotesNavigation.Back -> when(this) {
        is NotesDestination.Folder -> NotesDestination.Folders
        NotesDestination.Folders,NotesDestination.Home -> NotesDestination.Home
    }
    is NotesNavigation.OpenFolder ->
        if(this == NotesDestination.Folders && event.id.isNotEmpty())
            NotesDestination.Folder(event.id)
        else this
}
