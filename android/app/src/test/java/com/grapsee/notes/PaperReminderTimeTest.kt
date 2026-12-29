package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.time.Instant
import java.time.ZoneId

class PaperReminderTimeTest {
    private val utc=ZoneId.of("UTC")
    private val now=Instant.parse("2027-01-01T00:00:00Z").toEpochMilli()
    @Test fun strictFutureLocalTimeYieldsExactInstant(){
        assertEquals(Instant.parse("2027-01-01T01:05:00Z").toEpochMilli(),paperReminderDue("2027-01-01","01:05",utc,now))
        assertEquals(Instant.parse("2027-01-01T01:05:00Z").toEpochMilli(),paperReminderDue("2027-01-01","07:05",ZoneId.of("Asia/Dhaka"),now))
    }
    @Test fun calendarUsesTheSelectedZoneAtTheActualDateBoundary(){
        val instant=Instant.parse("2027-01-01T01:00:00Z").toEpochMilli()
        val la=ZoneId.of("America/Los_Angeles");val dhaka=ZoneId.of("Asia/Dhaka")
        assertEquals(java.time.LocalDate.parse("2026-12-31"),paperReminderCalendarToday(instant,la))
        assertEquals(java.time.LocalDate.parse("2027-01-01"),paperReminderCalendarToday(instant,dhaka))
        assertNotNull(paperReminderDue("2026-12-31","18:30",la,instant))
        assertNull(paperReminderDue("2026-12-31","18:30",dhaka,instant))
    }
    @Test fun invalidAndPastTimesNeverBecomeAlarms(){
        assertNull(paperReminderDue("2027-02-29","12:00",utc,now))
        assertNull(paperReminderDue("2027-01-01","24:00",utc,now))
        assertNull(paperReminderDue("2027-01-01","00:00",utc,now))
        assertNull(paperReminderDue("2026-12-31","23:59",utc,now))
        assertNull(paperReminderDue("2027-1-2","12:00",utc,now))
    }
    @Test fun daylightSavingGapAndAmbiguousHourRequireAnotherTime(){
        val zone=ZoneId.of("America/New_York")
        assertNull(paperReminderDue("2027-03-14","02:30",zone,now))
        assertNull(paperReminderDue("2027-11-07","01:30",zone,now))
        assertEquals(Instant.parse("2027-03-14T07:30:00Z").toEpochMilli(),paperReminderDue("2027-03-14","03:30",zone,now))
    }
}
