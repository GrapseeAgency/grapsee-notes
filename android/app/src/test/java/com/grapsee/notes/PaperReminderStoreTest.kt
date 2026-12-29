package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.nio.file.Files
import java.util.UUID

class PaperReminderStoreTest {
    @get:Rule val tmp=TemporaryFolder()
    private var now=1700000000000L
    private var serial=0L
    private fun id(n:Long)=UUID(0L,n).toString()
    private fun store()=PaperReminderStore(tmp.root.toPath().resolve("reminders-v1.json"),{now},{id(++serial+1000)})
    private val future get()=now+60000
    @Test fun stagedDraftIsNotScheduledAndSurvivesReopen(){
        val notebook=tmp.root.toPath().resolve("notes-v1.json")
        val draft=tmp.root.toPath().resolve("saved-editor-draft.json")
        val n="untouched real notebook bytes".toByteArray();val d="untouched draft bytes".toByteArray()
        Files.write(notebook,n);Files.write(draft,d)
        val staged=store().stage(id(1),future)
        assertEquals(PaperReminderStatus.STAGED,staged.status)
        assertNull(staged.noteId);assertEquals(staged,store().staged(id(1)))
        store().cancelDraft(id(1));assertTrue(store().list().isEmpty())
        assertArrayEquals(n,Files.readAllBytes(notebook));assertArrayEquals(d,Files.readAllBytes(draft))
    }
    @Test fun promotionIsIdempotentAndNeverInfersDelivery(){
        val s=store();val staged=s.stage(id(1),future)
        val first=s.promote(id(1),id(2))!!.current
        assertEquals(staged.id,first.id);assertEquals(id(2),first.noteId);assertEquals(PaperReminderStatus.PENDING,first.status)
        assertNull(s.staged(id(1)));assertEquals(first,s.promote(id(1),id(2))!!.current)
        assertEquals(1,s.list().size)
        assertNull(s.transition(first.id,staged.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED))
        val confirmed=s.transition(first.id,first.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        now+=120000;assertEquals(PaperReminderStatus.SCHEDULED,store().list().single().status)
        assertFalse(s.acknowledge(first.id));assertEquals(PaperReminderStatus.SCHEDULED,confirmed.status)
        val delivered=s.transition(first.id,first.generation,setOf(PaperReminderStatus.SCHEDULED),PaperReminderStatus.DELIVERED)!!
        assertFalse(delivered.acknowledged);assertTrue(s.acknowledge(delivered.id));assertTrue(store().list().single().acknowledged)
    }
    @Test fun explicitDenialRetryHasNewGenerationAndRetainsIdentity(){
        val s=store();val row=s.createSaved(id(8),future).current
        val failed=s.transition(row.id,row.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.FAILED,"Permission denied")!!
        assertEquals("Permission denied",failed.failure)
        val retry=s.retry(row.id);assertEquals(row.id,retry.id);assertNotEquals(row.generation,retry.generation)
        assertNull(s.transition(row.id,row.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED))
        assertEquals(PaperReminderStatus.PENDING,store().list().single().status)
    }
    @Test fun replaceCancelAndDeleteRejectStaleCallbacks(){
        val s=store();val a=s.createSaved(id(8),future).current
        val scheduled=s.transition(a.id,a.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        val b=s.createSaved(id(8),future+1000)
        assertEquals(listOf(scheduled),b.replaced);assertEquals(PaperReminderStatus.CANCELED,s.list().first{it.id==a.id}.status)
        assertNull(s.transition(a.id,a.generation,setOf(PaperReminderStatus.SCHEDULED),PaperReminderStatus.DELIVERED))
        assertEquals(listOf(b.current),s.cancelNote(id(8)))
        assertTrue(s.cancelNote(id(8)).isEmpty());assertNull(s.cancel(b.current.id))
        assertTrue(store().list().all{it.status==PaperReminderStatus.CANCELED})
    }
    @Test fun pastDraftCommitIsExpiredAndNoPermissionCanBeInferred(){
        val s=store();assertThrows(IllegalArgumentException::class.java){s.stage(id(1),now)}
        val row=s.stage(id(1),future);now+=120000
        val expired=s.promote(id(1),id(2))!!.current
        assertEquals(row.id,expired.id);assertEquals(PaperReminderStatus.EXPIRED,expired.status);assertNotNull(expired.failure)
        assertThrows(IllegalStateException::class.java){s.retry(expired.id)}
    }
    @Test fun corruptSidecarFailsClosedAndNeverOverwrites(){
        val s=store();val path=tmp.root.toPath().resolve("reminders-v1.json")
        val corrupt="{\"version\":999,\"reminders\":[]}".toByteArray();Files.write(path,corrupt)
        assertThrows(java.io.IOException::class.java){s.list()}
        assertThrows(java.io.IOException::class.java){s.stage(id(1),future)}
        assertArrayEquals(corrupt,Files.readAllBytes(path))
    }
    @Test fun pendingCannotBeMarkedDeliveredWithoutScheduleReceipt(){
        val s=store();val r=s.createSaved(id(8),future).current
        assertThrows(IllegalArgumentException::class.java){s.transition(r.id,r.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.DELIVERED)}
        assertEquals(PaperReminderStatus.PENDING,s.list().single().status)
    }
    @Test fun deferredPermissionCannotRetryNewerSameIdentity(){
        val s=store();val r=s.createSaved(id(8),future).current
        val denied=s.transition(r.id,r.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.FAILED,"Permission denied")!!
        val newer=s.retry(denied.id,denied.generation)
        val latest=s.transition(newer.id,newer.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.FAILED,"Another denied attempt")!!
        assertThrows(IllegalStateException::class.java){s.retry(denied.id,denied.generation)}
        assertEquals(latest,s.list().single())
        assertEquals(PaperReminderStatus.PENDING,s.retry(latest.id,latest.generation).status)
    }
    @Test fun identicalDueAndExactDisplayedRecordAreAtomic(){
        val s=store();val stage=s.stage(id(1),future,null,true)
        assertEquals(stage,s.stage(id(1),future,stage,true))
        val replacement=s.stage(id(1),future+1000,stage,true)
        assertThrows(IllegalStateException::class.java){s.stage(id(1),future+2000,stage,true)}
        assertThrows(IllegalStateException::class.java){s.stage(id(1),future+2000,null,true)}
        assertEquals(replacement,s.staged(id(1)))
        val row=s.createSaved(id(2),future,null,true).current
        val scheduled=s.transition(row.id,row.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        assertEquals(PaperReminderPromotion(scheduled,emptyList()),s.createSaved(id(2),future,scheduled,true))
        assertThrows(IllegalStateException::class.java){s.createSaved(id(2),future+1000,row,true)}
        assertThrows(IllegalStateException::class.java){s.createSaved(id(2),future+1000,null,true)}
        assertEquals(scheduled,s.list().single{it.noteId==id(2)})
    }
}
