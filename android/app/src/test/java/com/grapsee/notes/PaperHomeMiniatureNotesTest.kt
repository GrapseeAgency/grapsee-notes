package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperHomeMiniatureNotesTest {
    @Test fun previewUsesExactLiveHomeRecordsWithoutPinnedDuplicatesOrArchivedNotes(){
        val newest=Note("c","Actual newer note","real content",30,pinned=false,paperCoverIndex=2)
        val second=Note("b","Actual second note","other content",25,hideCover=true)
        val pinnedNewest=Note("z","Actual pinned","pinned writing",100,pinned=true,paperCoverIndex=5)
        val pinnedSecond=Note("y","Actual second pin","more writing",90,pinned=true)
        val archived=Note("archived","Do not show archived","private archived writing",200,archived=true)
        val archivedPinned=Note("oldpin","Do not show archived pin","private archived pin",300,pinned=true,archived=true)
        val older=Note("a","Older note","older",5)
        val all=listOf(second,archived,pinnedSecond,older,archivedPinned,newest,pinnedNewest)
        val actual=paperMiniatureNotes(all)
        assertEquals(listOf(pinnedNewest,pinnedSecond),actual.pinned)
        assertEquals(recentHomeNotes(all.filterNot{it.pinned}).take(2),actual.recent)
        assertEquals(listOf(newest,second),actual.recent)
        assertTrue(actual.pinned.none{it in actual.recent});assertTrue((actual.pinned+actual.recent).none{it.archived})
        assertSame(newest,actual.recent.first());assertEquals(true,actual.recent.last().hideCover)
    }
    @Test fun emptyOrAllPinnedNotebookDoesNotInventPreviewNotes(){
        assertEquals(PaperMiniatureNotes(emptyList(),emptyList()),paperMiniatureNotes(emptyList()))
        val one=Note("only","Only saved note","",12,pinned=true)
        val actual=paperMiniatureNotes(listOf(one))
        assertEquals(listOf(one),actual.pinned);assertTrue(actual.recent.isEmpty())
    }
}
