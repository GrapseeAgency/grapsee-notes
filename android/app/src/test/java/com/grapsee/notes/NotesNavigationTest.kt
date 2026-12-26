package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.roundToInt

class NotesNavigationTest {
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
}
