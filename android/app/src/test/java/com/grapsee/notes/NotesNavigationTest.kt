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
