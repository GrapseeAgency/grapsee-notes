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


/** Tab roots never toggle or silently fall through to Home. A folder selected
 * from Search is a nested route; Back returns to the originating results. */
internal data class NotesRootSelection(val base:NotesDestination,val stack:List<ExpandedDestination>)
internal fun selectNotesRoot(root:String,base:NotesDestination,stack:List<ExpandedDestination>,folderIds:Set<String>):NotesRootSelection? = when {
    root=="notes" -> NotesRootSelection(NotesDestination.Home,emptyList())
    root=="folders" -> NotesRootSelection(NotesDestination.Folders,emptyList())
    root=="tags" -> NotesRootSelection(NotesDestination.Home,listOf(ExpandedDestination.Tags))
    root=="more" -> NotesRootSelection(NotesDestination.Home,listOf(ExpandedDestination.More))
    root.startsWith("folder:") -> {
        val id=root.substringAfter(':')
        if(id !in folderIds)null
        else if(stack.isEmpty())NotesRootSelection(NotesDestination.Folder(id),emptyList())
        else {
            val next=ExpandedDestination.Folder(id)
            NotesRootSelection(base,if(stack.lastOrNull()==next)stack else stack+next)
        }
    }
    else -> null
}


// Identify a pushed page by its complete route prefix, not just its type.
// Search → Collection → Search has two independent Search screen states.
internal fun expandedPageStateKeys(base:NotesDestination,stack:List<ExpandedDestination>):List<String> {
    var prefix="base:"+base.savedValue().length+":"+base.savedValue()
    return stack.map { route ->
        val value=route.saveValue()
        prefix+="|"+value.length+":"+value
        prefix
    }
}


/** Rebase surviving nested routes only on external base-folder recovery.
 * Preserve independent Search query values without resurrecting popped pages. */
internal fun rebaseSearchQueries(oldKeys:List<String>,newKeys:List<String>,queries:Map<String,String>):Map<String,String> =
    oldKeys.zip(newKeys).mapNotNull{(old,new)->queries[old]?.let{new to it}}.toMap()

internal sealed interface SearchHistoryWrite {
    data class Record(val query:String):SearchHistoryWrite
    data object Clear:SearchHistoryWrite
}
/** Clear explicitly supersedes pending, not-yet-started history additions.
 * Searches the user performs after Clear still run after it. */
internal fun enqueueSearchHistory(queue:List<SearchHistoryWrite>,write:SearchHistoryWrite):List<SearchHistoryWrite> = when(write){
    SearchHistoryWrite.Clear->listOf(SearchHistoryWrite.Clear)
    is SearchHistoryWrite.Record->{
        val last=queue.lastOrNull() as? SearchHistoryWrite.Record
        if(last?.query.equals(write.query,true))queue else queue+write
    }
}

/** An accepted row Edit belongs to the exact visible route at tap time. */
internal data class PendingNoteEdit(val noteId:String,val base:NotesDestination,val stack:List<ExpandedDestination>){
    fun matches(currentBase:NotesDestination,currentStack:List<ExpandedDestination>)=
        base==currentBase&&stack==currentStack
}
