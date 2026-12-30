package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.util.Locale

class PaperReminderCalendarDaysTest{
    @Test fun realAdjacentDatesAndMondayFirstExactWeeks(){
        val jan=paperReminderCalendarDays(YearMonth.of(2027,1))
        assertEquals(35,jan.size)
        assertEquals(LocalDate.of(2026,12,28),jan.first())
        assertEquals(LocalDate.of(2027,1,31),jan.last())
        val leap=paperReminderCalendarDays(YearMonth.of(2024,2))
        assertEquals(LocalDate.of(2024,1,29),leap.first())
        assertEquals(LocalDate.of(2024,3,3),leap.last())
        assertTrue(LocalDate.of(2024,2,29) in leap)
        for(month in 1..12){
            val actual=YearMonth.of(2028,month);val days=paperReminderCalendarDays(actual)
            assertEquals(DayOfWeek.MONDAY,days.first().dayOfWeek)
            assertEquals(DayOfWeek.SUNDAY,days.last().dayOfWeek)
            assertTrue(days.size in setOf(28,35,42))
            assertTrue(days.zipWithNext().all{(a,b)->a.plusDays(1)==b})
            assertEquals(actual.lengthOfMonth(),days.count{YearMonth.from(it)==actual})
        }
    }
    @Test fun adjacentAccessibilityLabelsStateTheirActualMonthYearAndWeekday(){
        assertEquals("Monday, December 28, 2026",paperReminderCalendarLabel(LocalDate.of(2026,12,28),Locale.US))
        assertEquals("Thursday, January 7, 2027",paperReminderCalendarLabel(LocalDate.of(2027,1,7),Locale.US))
    }
}
