package com.grapsee.notes

import java.time.LocalDate
import java.time.Instant
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

internal fun paperReminderDue(date:String,time:String,zone:ZoneId,now:Long):Long?=runCatching{
    require(date.matches(Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}"))&&time.matches(Regex("[0-9]{2}:[0-9]{2}")))
    val local=LocalDateTime.of(LocalDate.parse(date),LocalTime.parse(time))
    // Reject both skipped and ambiguous local times rather than silently
    // scheduling a different wall-clock instant around a DST transition.
    val offset=zone.rules.getValidOffsets(local).single()
    local.toInstant(offset).toEpochMilli().takeIf{it>now}
}.getOrNull()

/** The calendar and actual wall-clock validation share the selected zone. */
internal fun paperReminderCalendarToday(nowMillis:Long,zone:ZoneId):LocalDate=Instant.ofEpochMilli(nowMillis).atZone(zone).toLocalDate()
