package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperDraftDeskActionIncarnationTest {
    @Test fun freshActualRenderedReadCannotReusePreviousActionCompositionKey(){
        val owner=Any()
        val draft=Draft(null,"Actual saved draft","Real body")
        val snapshot=DraftDeskSnapshot(DraftDeskCheckpoint.Available(draft),DraftDeskCheckpoint.Missing)
        val observation=DraftDeskObservation(snapshot,true,emptySet())
        val first=DraftDeskRead.Ready(observation);val refreshed=DraftDeskRead.Ready(observation)
        assertEquals(first.observation,refreshed.observation);assertNotSame(first,refreshed)
        val key=DraftDeskActionIncarnation(owner,first,DraftDeskSource.Explicit)
        val same=DraftDeskActionIncarnation(owner,first,DraftDeskSource.Explicit)
        assertEquals(key,same);assertEquals(key.hashCode(),same.hashCode())
        assertNotEquals(key,DraftDeskActionIncarnation(owner,refreshed,DraftDeskSource.Explicit))
        assertNotEquals(key,DraftDeskActionIncarnation(owner,first,DraftDeskSource.Media))
        assertNotEquals(key,DraftDeskActionIncarnation(Any(),first,DraftDeskSource.Explicit))
        assertNotEquals(key,DraftDeskActionIncarnation(owner,DraftDeskRead.Loading,null))
        assertFalse(draftDeskRequestCurrent(first,refreshed,owner,owner,true,
            DraftDeskSource.Explicit,DraftDeskSource.Explicit,observation))
        assertTrue(draftDeskRequestCurrent(refreshed,refreshed,owner,owner,true,
            DraftDeskSource.Explicit,DraftDeskSource.Explicit,observation))
    }
}
