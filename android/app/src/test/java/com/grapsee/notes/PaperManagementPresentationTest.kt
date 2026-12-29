package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.time.Instant
import java.time.Duration

class PaperManagementPresentationTest {
    @Test fun archiveOrderingNeverSubstitutesAnEditDateForUnknownArchiveTime(){
        fun note(id:String,title:String,edit:Long,archivedAt:Long?)=Note(id,title,"Body",edit,archived=true,archivedAt=archivedAt)
        val older=note("a","Zebra",9000,100)
        val recent=note("b","Alpha",1000,300)
        val tied=note("c","alpha",2000,300)
        val unknown=note("d","Legacy",Long.MAX_VALUE,null)
        val records=listOf(unknown,tied,recent,older)
        assertEquals(listOf("b","c","a","d"),orderPaperArchiveNotes(records,0).map{it.id})
        assertEquals(listOf("a","b","c","d"),orderPaperArchiveNotes(records,2).map{it.id})
        assertEquals(listOf("b","c","d","a"),orderPaperArchiveNotes(records,1).map{it.id})
        assertNull(unknown.archivedAt)
        assertEquals(Long.MAX_VALUE,unknown.updated)
    }
    @Test fun eligibilityUsesActualDeletionInstantAndNeverClaimsAutomaticPurge(){
        val deletedAt=Instant.parse("2027-01-01T12:00:00Z").toEpochMilli()
        val row=DeletedNote(Note("00000000-0000-4000-8000-000000000042","Actual note","Contents",deletedAt),deletedAt)
        val eligible=Instant.ofEpochMilli(deletedAt).plus(Duration.ofDays(30)).toEpochMilli()
        assertEquals("30 days until eligible",paperTrashEligibilityLabel(row,deletedAt))
        assertEquals("1 day until eligible",paperTrashEligibilityLabel(row,eligible-1))
        assertFalse(row.eligibleForPermanentDelete(eligible-1))
        assertEquals("Eligible for permanent deletion",paperTrashEligibilityLabel(row,eligible))
        assertTrue(row.eligibleForPermanentDelete(eligible))
        assertEquals("Actual note",row.note.title)
        assertEquals(deletedAt,row.deletedAt)
    }
}
