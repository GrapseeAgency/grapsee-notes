package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

/** Bounded API35 syntax, including the neighboring unrelated-operation
 * case seen in the disposable native emulator. No actual scheduling here. */
class PaperNativeAlarmEvidenceTest {
    private val uri="grapsee-notes://local-reminder/11111111-1111-4111-8111-111111111111/22222222-2222-4222-8222-222222222222"
    private val whenMillis=1798560240000L
    private val action="com.grapsee.notes.PAPER_REMINDER_ALARM"
    private val alarm="""Current Alarm Manager state:
  2 pending alarms:
    RTC_WAKEUP #0: Alarm{abcd123 type 0 origWhen 1798560000000 whenElapsed 3407500 com.android.settings}
      tag=*walarm*:com.android.settings.battery.action.PERIODIC_JOB_UPDATE
      type=RTC_WAKEUP origWhen=2026-12-29 16:00:00.000 window=0
      operation=PendingIntent{aaaa111: PendingIntentRecord{111aaaa com.android.settings broadcastIntent}}
    RTC_WAKEUP #1: Alarm{bcda321 type 0 origWhen $whenMillis whenElapsed 3647499 com.grapsee.notes}
      tag=*walarm*:$action
      type=RTC_WAKEUP origWhen=2026-12-29 16:04:00.000 window=+44m12s831ms
      operation=PendingIntent{bbbb222: PendingIntentRecord{222bbbb com.grapsee.notes broadcastIntent}}
  Alarm Stats:
    *walarm*:$action"""
    private val intents="""  * com.android.settings: 1 items
    #0: PendingIntentRecord{111aaaa com.android.settings broadcastIntent}
      uid=1000 packageName=com.android.settings featureId=null type=broadcastIntent flags=0x4000000
      requestIntent=act=com.android.settings.battery.action.PERIODIC_JOB_UPDATE
  * com.grapsee.notes: 1 items
    #0: PendingIntentRecord{222bbbb com.grapsee.notes broadcastIntent}
      uid=10209 packageName=com.grapsee.notes featureId=null type=broadcastIntent flags=0x4000000
      requestIntent=act=$action dat=$uri cmp=com.grapsee.notes/.PaperReminderReceiver"""
    @Test fun exactActiveAlarmAndOwnedPendingIntent(){
        val proof=requireNotNull(PaperNativeAlarmEvidence.verify(alarm,intents,uri,whenMillis))
        assertEquals("222bbbb",proof.token);assertEquals(whenMillis,proof.triggerEpochMillis)
        assertFalse(proof.alarmBlock.contains("111aaaa"));assertTrue(proof.intentBlock.contains("dat=$uri"))
    }
    @Test fun rejectsAdjacentWrongOrStaleIdentity(){
        assertNull(PaperNativeAlarmEvidence.verify(alarm,intents,uri,whenMillis-1))
        assertNull(PaperNativeAlarmEvidence.verify(alarm,intents,uri+"-stale",whenMillis))
        assertNull(PaperNativeAlarmEvidence.verify(alarm,intents.replace("222bbbb","111aaaa"),uri,whenMillis))
        assertNull(PaperNativeAlarmEvidence.verify(alarm,intents.replace("PaperReminderReceiver","WrongReceiver"),uri,whenMillis))
        assertNull(PaperNativeAlarmEvidence.verify(alarm,intents.replace("packageName=com.grapsee.notes","packageName=other"),uri,whenMillis))
        assertNull(PaperNativeAlarmEvidence.verify(alarm,intents+"\n      canceled=true",uri,whenMillis))
    }
    @Test fun absenceRequiresRecognizedActualPendingSection(){
        assertTrue(PaperNativeAlarmEvidence.active("Current Alarm Manager state:\n  0 pending alarms:\n  Alarm Stats:").isEmpty())
        assertTrue(runCatching{PaperNativeAlarmEvidence.active(alarm.replace("2 pending alarms:","3 pending alarms:"))}.isFailure)
        assertTrue(runCatching{PaperNativeAlarmEvidence.active(alarm.replace("pending alarms:","unknown alarms:"))}.isFailure)
        assertTrue(runCatching{PaperNativeAlarmEvidence.active(alarm+"\n      tag=*walarm*:$action")}.isFailure)
    }
    @Test fun duplicateExactIntentCannotProveOneAlarm(){
        val own=intents.substringAfter("  * com.grapsee.notes: 1 items\n")
        assertNull(PaperNativeAlarmEvidence.verify(alarm,intents+"\n"+own,uri,whenMillis))
    }
}
