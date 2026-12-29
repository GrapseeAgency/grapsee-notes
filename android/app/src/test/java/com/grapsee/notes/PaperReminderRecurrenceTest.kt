package com.grapsee.notes
import java.nio.file.Files
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.util.UUID
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperReminderRecurrenceTest {
    @get:Rule val tmp=TemporaryFolder()
    private var time=1_800_000_000_000L
    private var serial=100L
    private fun id(x:Long)=UUID(0L,x).toString()
    private val file get()=tmp.root.toPath().resolve("reminders-v1.json")
    private fun store()=PaperReminderStore(file,{time},{id(++serial)})
    private fun version()=JSONObject(String(Files.readAllBytes(file))).getInt("version")
    private fun at(date:String,zone:String)=LocalDateTime.parse(date).atZone(ZoneId.of(zone)).toInstant().toEpochMilli()

    @Test fun capturedDailyWeeklyDSTGapOverlapAndElapsedOffset(){
        val zone="America/New_York"
        val anchor=at("2026-03-07T02:30:00",zone)
        val plan=PaperReminderPlan.create(anchor,PaperReminderRepeat.DAILY,15,zone)
        val first=plan.next(anchor-3_600_000)!!
        assertEquals(anchor,first.dueAtMillis);assertEquals(anchor-900_000,first.triggerAtMillis)
        val gap=plan.next(first.triggerAtMillis)!!
        assertEquals(at("2026-03-08T03:30:00",zone),gap.dueAtMillis)
        assertEquals(gap.dueAtMillis-900_000,gap.triggerAtMillis)
        assertEquals(at("2026-03-09T02:30:00",zone),plan.next(gap.triggerAtMillis)!!.dueAtMillis)
        val weekly=PaperReminderPlan.create(at("2026-10-25T01:30:00",zone),PaperReminderRepeat.WEEKLY,60,zone)
        val next=weekly.next(weekly.dueAtMillis)!!
        val overlap=LocalDateTime.parse("2026-11-01T01:30:00").atZone(ZoneId.of(zone)).withEarlierOffsetAtOverlap().toInstant().toEpochMilli()
        assertEquals(overlap,next.dueAtMillis);assertEquals(overlap-3_600_000,next.triggerAtMillis)
        assertEquals(at("2026-11-08T01:30:00",zone),weekly.next(next.triggerAtMillis)!!.dueAtMillis)
        assertThrows(IllegalArgumentException::class.java){PaperReminderPlan.create(anchor,PaperReminderRepeat.DAILY,9,zone)}
    }

    @Test fun recurringAnchorIdempotentAfterTimeAndMissedOccurrenceNeverDelivers(){
        val s=store();val due=time+3_600_000
        val staged=s.stage(id(1),due,repeatMode=PaperReminderRepeat.DAILY,alertMinutes=15,zoneId="Asia/Dhaka")
        assertEquals(2,version());assertEquals(due-900_000,staged.triggerAtMillis);assertFalse(staged.hasUnread)
        val pending=s.promote(id(1),id(2))!!.current
        assertEquals(staged.id,pending.id);val confirmed=s.transition(pending.id,pending.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        time=due+48*3_600_000
        assertEquals(confirmed,s.createSaved(id(2),due,confirmed,true,PaperReminderRepeat.DAILY,15,"Asia/Dhaka").current)
        assertThrows(IllegalStateException::class.java){s.createSaved(id(2),due,staged,true,PaperReminderRepeat.DAILY,15,"Asia/Dhaka")}
        val next=s.advance(confirmed.id,confirmed.generation)!!
        assertEquals(due,next.dueAtMillis);assertTrue(next.triggerAtMillis>time)
        assertNotEquals(confirmed.generation,next.generation);assertFalse(next.hasUnread);assertNull(next.lastDeliveredAtMillis)
        assertNull(s.delivered(confirmed.id,confirmed.generation,time))
        assertEquals(next,store().list().single())
    }

    @Test fun actualDeliveryAndSnoozeAreSeparateGenerationGuardedSeries(){
        val s=store();val due=time+3_600_000
        val row=s.createSaved(id(2),due,repeatMode=PaperReminderRepeat.WEEKLY,alertMinutes=5,zoneId="Asia/Dhaka").current
        val scheduled=s.transition(row.id,row.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        time=scheduled.triggerAtMillis
        val delivered=s.delivered(scheduled.id,scheduled.generation,time)!!
        assertTrue(delivered.hasUnread);assertEquals(time,delivered.lastDeliveredAtMillis)
        val next=s.transition(delivered.id,delivered.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        assertFalse(s.acknowledge(next.id,next.generation));assertTrue(s.acknowledge(next.id,scheduled.generation))
        val displayed=s.list().single();assertFalse(displayed.hasUnread)
        val until=time+600_000
        val snooze=s.snooze(displayed.id,displayed.generation,until,displayed,true)
        assertEquals(displayed.nextDueAtMillis,snooze.nextDueAtMillis);assertEquals(displayed.generation,snooze.generation)
        assertThrows(IllegalStateException::class.java){s.snooze(displayed.id,displayed.generation,until+1000,displayed,true)}
        val accepted=s.settleSnooze(snooze.id,snooze.snoozeGeneration!!,true)!!
        time=until
        val receipt=s.delivered(accepted.id,accepted.snoozeGeneration!!,time)!!
        assertTrue(receipt.hasUnread);assertEquals(accepted.snoozeGeneration,receipt.lastDeliveredGeneration)
        assertEquals(next.nextDueAtMillis,receipt.nextDueAtMillis);assertNull(receipt.snoozedUntilMillis)
        assertEquals(PaperReminderStatus.SCHEDULED,receipt.status);assertEquals(receipt,store().list().single())
        s.cancel(receipt.id)
        assertNull(s.delivered(receipt.id,receipt.generation,time+1_000_000_000L))
        assertFalse(s.list().single().hasUnread)
    }

    @Test fun unconfirmedActualLateReceiptDoesNotDisruptNextSeriesRequest(){
        val s=store();val row=s.createSaved(id(3),time+3_600_000,repeatMode=PaperReminderRepeat.DAILY,zoneId="UTC").current
        val scheduled=s.transition(row.id,row.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        time=scheduled.triggerAtMillis+500
        val next=s.advance(scheduled.id,scheduled.generation,retainUnconfirmed=true)!!
        assertFalse(next.hasUnread);assertEquals(scheduled.generation,next.unconfirmedGeneration)
        val active=s.transition(next.id,next.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        val late=s.delivered(active.id,scheduled.generation,time)!!
        assertTrue(late.hasUnread);assertEquals(scheduled.generation,late.lastDeliveredGeneration)
        assertEquals(active.generation,late.generation);assertEquals(active.nextDueAtMillis,late.nextDueAtMillis)
        assertNull(late.unconfirmedGeneration);assertEquals(late,store().list().single())
    }

    @Test fun explicitCancelCannotTargetNewerDraftOrSameSeriesReceipt(){
        val s=store();val a=s.stage(id(7),time+3_600_000)
        val newer=s.stage(id(7),time+7_200_000,a,true)
        assertThrows(IllegalStateException::class.java){s.cancelDraft(id(7),a,true)}
        assertEquals(newer,s.staged(id(7)))
        s.cancelDraft(id(7),newer,true);assertNull(s.staged(id(7)))
        val row=s.createSaved(id(8),time+3_600_000,repeatMode=PaperReminderRepeat.DAILY,zoneId="UTC").current
        val updated=s.transition(row.id,row.generation,setOf(PaperReminderStatus.PENDING),PaperReminderStatus.SCHEDULED)!!
        assertThrows(IllegalStateException::class.java){s.cancel(row.id,row,true)}
        assertEquals(updated,s.list().single())
        assertEquals(updated,s.cancel(row.id,updated,true));assertEquals(PaperReminderStatus.CANCELED,s.list().single().status)
    }

    @Test fun v1UntouchedAndV2ProtectedAgainstOldOrFutureVersion(){
        val s=store()
        val legacy=s.createSaved(id(1),time+60_000).current
        assertEquals(1,version());val bytes=Files.readAllBytes(file)
        assertEquals(legacy,store().list().single());assertArrayEquals(bytes,Files.readAllBytes(file))
        val row=s.createSaved(id(2),time+3_600_000,repeatMode=PaperReminderRepeat.ONCE,alertMinutes=5,zoneId="UTC").current
        assertEquals(2,version());assertEquals(time+3_300_000,row.triggerAtMillis)
        val actual=Files.readAllBytes(file)
        for(v in listOf(1,3)){
            val invalid=JSONObject(String(actual)).put("version",v).toString().toByteArray()
            Files.write(file,invalid);assertThrows(java.io.IOException::class.java){s.list()}
            assertArrayEquals(invalid,Files.readAllBytes(file))
        }
        Files.write(file,actual);assertEquals(2,s.list().size)
    }
}
