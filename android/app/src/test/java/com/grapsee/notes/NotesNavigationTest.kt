package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.roundToInt

class NotesNavigationTest {
    @Test fun deferredRowEditRemainsBoundToActualHomeSearchAndCollectionRoute(){
        val search=listOf(ExpandedDestination.Search)
        val collection=search+ExpandedDestination.Collection("today")
        val homeEdit=PendingNoteEdit("note",NotesDestination.Home,emptyList())
        assertTrue(homeEdit.matches(NotesDestination.Home,emptyList()))
        assertFalse(homeEdit.matches(NotesDestination.Folders,emptyList()))
        assertFalse(homeEdit.matches(NotesDestination.Home,search))
        val searchEdit=PendingNoteEdit("second",NotesDestination.Home,search)
        assertTrue(searchEdit.matches(NotesDestination.Home,search))
        assertEquals("second",searchEdit.noteId)
        assertFalse(searchEdit.matches(NotesDestination.Home,collection))
        val collectionEdit=PendingNoteEdit("third",NotesDestination.Home,collection)
        assertTrue(collectionEdit.matches(NotesDestination.Home,collection))
        assertFalse(collectionEdit.matches(NotesDestination.Home,search))
    }

    @Test fun foldersSelectionIsIdempotentAndRestorable() {
        var destination:NotesDestination=NotesDestination.Home
        repeat(12) {
            destination=destination.navigate(NotesNavigation.FoldersTab)
            assertEquals(NotesDestination.Folders,destination)
            assertEquals(destination,NotesDestination.restore(destination.savedValue()))
        }
        assertEquals(NotesDestination.Home,destination.navigate(NotesNavigation.NotesTab))
    }

    @Test fun folderDetailBackAndTabSelectionReturnToFolderListNotHome() {
        val folder=NotesDestination.Folders.navigate(NotesNavigation.OpenFolder("personal"))
        assertEquals(NotesDestination.Folder("personal"),folder)
        val restored=NotesDestination.restore(folder.savedValue())
        assertEquals(folder,restored)
        assertEquals(NotesDestination.Folders,restored.navigate(NotesNavigation.Back))
        assertEquals(NotesDestination.Folders,restored.navigate(NotesNavigation.FoldersTab))
        assertEquals(NotesDestination.Home,restored.navigate(NotesNavigation.Back).navigate(NotesNavigation.Back))
    }

    @Test fun staleFolderRowCannotChangeHomeDestination() {
        val home=NotesDestination.Home
        assertEquals(home,home.navigate(NotesNavigation.OpenFolder("personal")))
        assertEquals(home,NotesDestination.restore(null))
        assertEquals(home,NotesDestination.restore("folder:"))
        assertEquals(NotesDestination.Folders,NotesDestination.Folders.navigate(NotesNavigation.OpenFolder("")))
    }

    @Test fun moreAndTagsAreIndependentStableRoots() {
        val more=selectNotesRoot("more",NotesDestination.Folder("personal"),listOf(ExpandedDestination.Detail("a")),setOf("personal"))!!
        assertEquals(NotesDestination.Home,more.base)
        assertEquals(listOf(ExpandedDestination.More),more.stack)
        assertEquals(more,selectNotesRoot("more",more.base,more.stack,setOf("personal")))
        assertEquals(ExpandedDestination.More,ExpandedDestination.restoreValue(ExpandedDestination.More.saveValue()))
        val tags=selectNotesRoot("tags",more.base,more.stack,setOf("personal"))!!
        assertEquals(listOf(ExpandedDestination.Tags),tags.stack)
        assertEquals(tags,selectNotesRoot("tags",tags.base,tags.stack,setOf("personal")))
        assertNull(selectNotesRoot("invalid",more.base,more.stack,setOf("personal")))
    }

    @Test fun searchFolderPushKeepsSearchAndBackContext() {
        val search=listOf(ExpandedDestination.More,ExpandedDestination.Search)
        val opened=selectNotesRoot("folder:work",NotesDestination.Home,search,setOf("work"))!!
        assertEquals(NotesDestination.Home,opened.base)
        assertEquals(search+ExpandedDestination.Folder("work"),opened.stack)
        assertEquals(search,opened.stack.dropLast(1))
        assertEquals(opened.stack,opened.stack.mapNotNull {ExpandedDestination.restoreValue(it.saveValue())})
        assertEquals(opened,selectNotesRoot("folder:work",opened.base,opened.stack,setOf("work")))
        assertNull(selectNotesRoot("folder:missing",opened.base,opened.stack,setOf("work")))
        val direct=selectNotesRoot("folder:work",NotesDestination.Folders,emptyList(),setOf("work"))!!
        assertEquals(NotesDestination.Folder("work"),direct.base)
        assertTrue(direct.stack.isEmpty())
    }

    @Test fun nestedFolderLibraryRestoresAndReturnsToMore() {
        val stack=listOf(ExpandedDestination.More,ExpandedDestination.FolderLibrary,ExpandedDestination.Folder("work"))
        assertEquals(stack,stack.mapNotNull{ExpandedDestination.restoreValue(it.saveValue())})
        assertEquals(ExpandedDestination.FolderLibrary,stack.dropLast(1).last())
        assertEquals(ExpandedDestination.More,stack.dropLast(2).last())
        val root=selectNotesRoot("folders",NotesDestination.Home,stack,setOf("work"))!!
        assertEquals(NotesDestination.Folders,root.base)
        assertTrue(root.stack.isEmpty())
    }

    @Test fun referenceArtworkKeepsExactRegistration() {
        assertArrayEquals(intArrayOf(0,330,1180,1480,1684),folderSceneBands(934,1684))
    }
    @Test fun tallHandsetLiftsDeskWithoutChangingItsScaleOrWindow() {
        val width=720;val height=1604;val scale=width/934.0
        val b=folderSceneBands(width,height)
        assertEquals((330*scale).roundToInt(),b[1])
        val oldStart=(height-504*scale).roundToInt()
        assertTrue(oldStart-b[2] in 28..35)
        assertEquals((300*scale).roundToInt().toFloat(),(b[3]-b[2]).toFloat(),1f)
        assertEquals(height,b[4])
        assertTrue((0..3).all {b[it]<=b[it+1]})
        assertEquals(height,(0..3).sumOf {b[it+1]-b[it]})
        val compact=folderSceneBands(720,400)
        assertTrue((0..3).all {compact[it]<=compact[it+1]})
    }

    @Test fun repeatedSearchAndFolderRoutesHaveIndependentSavedPageState() {
        val stack=listOf(ExpandedDestination.Search,ExpandedDestination.Collection("today"),
            ExpandedDestination.Search,ExpandedDestination.Folder("personal"))
        val keys=expandedPageStateKeys(NotesDestination.Home,stack)
        assertEquals(4,keys.toSet().size)
        assertEquals(keys.take(2),expandedPageStateKeys(NotesDestination.Home,stack.take(2)))
        assertNotEquals(keys.first(),expandedPageStateKeys(NotesDestination.Folders,stack.take(1)).single())
    }
    @Test fun queuedSearchThenClearAndNewSearchRetainsUserOrdering() {
        var queue=enqueueSearchHistory(emptyList(),SearchHistoryWrite.Record("First"))
        queue=enqueueSearchHistory(queue,SearchHistoryWrite.Record("FIRST"))
        assertEquals(listOf(SearchHistoryWrite.Record("First")),queue)
        queue=enqueueSearchHistory(queue,SearchHistoryWrite.Record("Second"))
        assertEquals(2,queue.size)
        queue=enqueueSearchHistory(queue,SearchHistoryWrite.Clear)
        queue=enqueueSearchHistory(queue,SearchHistoryWrite.Record("Third"))
        assertEquals(listOf(SearchHistoryWrite.Clear,SearchHistoryWrite.Record("Third")),queue)
    }

    @Test fun externalBaseFolderRecoveryRetainsIndependentSearchQueries() {
        val stack=listOf(ExpandedDestination.Search,ExpandedDestination.Collection("today"),ExpandedDestination.Search)
        val oldKeys=expandedPageStateKeys(NotesDestination.Folder("removed"),stack)
        val newKeys=expandedPageStateKeys(NotesDestination.Folders,stack)
        val old=mapOf(oldKeys[0] to "outer",oldKeys[2] to "inner","popped" to "discard")
        assertEquals(mapOf(newKeys[0] to "outer",newKeys[2] to "inner"),rebaseSearchQueries(oldKeys,newKeys,old))
    }

}
