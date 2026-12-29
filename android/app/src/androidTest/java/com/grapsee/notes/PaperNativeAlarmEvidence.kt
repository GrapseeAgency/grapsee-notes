package com.grapsee.notes

/** Test-only readback of actual Android API35 AlarmManager/ActivityManager
 * dumps. Never infer OS scheduling from an app-side status or PendingIntent
 * existence alone. An unknown/malformed pending section fails closed. */
internal object PaperNativeAlarmEvidence {
    private const val app="com.grapsee.notes"
    private const val action="com.grapsee.notes.PAPER_REMINDER_ALARM"
    private const val tag="tag=*walarm*:"+action
    private val section=Regex("""^  (\d+) pending alarms:\s*$""")
    private val alarmHeader=Regex("""^    ([A-Z_]+) #\d+: Alarm\{([0-9a-fA-F]+) type (\d+) origWhen (-?\d+) whenElapsed (-?\d+) ([^}]+)\}$""")
    private val intentHeader=Regex("""^\s+#\d+: PendingIntentRecord\{([0-9a-fA-F]+) ([^\s}]+) ([a-zA-Z]+)\}\s*$""")
    private val operation=Regex("""^operation=PendingIntent\{[0-9a-fA-F]+: PendingIntentRecord\{([0-9a-fA-F]+) com\.grapsee\.notes broadcastIntent\}\}\s*$""")
    data class Pending(val token:String,val triggerEpochMillis:Long,val block:String)
    data class Verified(val token:String,val triggerEpochMillis:Long,val alarmBlock:String,val intentBlock:String)

    fun active(dump:String):List<Pending> {
        val lines=dump.lines()
        val starts=lines.indices.filter{section.matches(lines[it])}
        require(starts.size==1){"Unknown/ambiguous actual AlarmManager pending section"}
        val start=starts.single();val count=section.matchEntire(lines[start])!!.groupValues[1].toInt()
        val end=(start+1 until lines.size).firstOrNull{lines[it].isNotBlank()&&!lines[it].startsWith("    ")}?:lines.size
        val rows=lines.subList(start+1,end)
        val heads=rows.indices.filter{alarmHeader.matches(rows[it])}
        require(heads.size==count){"Actual AlarmManager pending record count mismatch"}
        // A blocked/pending alternate section is not a clean absence either.
        // Ignore only history/stat lines whose actual tag is not a live tag field.
        require(lines.indices.none{it !in (start+1 until end)&&lines[it].trim()==tag}){"Reminder alarm present outside recognized pending store"}
        val result=mutableListOf<Pending>()
        heads.forEachIndexed{index,h->
            val parsed=alarmHeader.matchEntire(rows[h])!!
            val body=rows.subList(h,(heads.getOrNull(index+1)?:rows.size))
            if(body.none{it.trim()==tag})return@forEachIndexed
            require(parsed.groupValues[1]=="RTC_WAKEUP"&&parsed.groupValues[3]=="0"&&parsed.groupValues[6]==app)
            require(body.any{it.trim().startsWith("type=RTC_WAKEUP ")})
            val record=body.mapNotNull{operation.matchEntire(it.trim())}.singleOrNull()
                ?:error("Exact actual pending RTC_WAKEUP has no unique app broadcast PendingIntent")
            result+=Pending(record.groupValues[1],parsed.groupValues[4].toLong(),body.joinToString("\n"))
        }
        require(rows.count{it.trim()==tag}==result.size){"Actual app reminder tag not owned by a parsed active alarm"}
        return result
    }

    fun verify(alarmDump:String,intentDump:String,exactURI:String,expectedTriggerMillis:Long):Verified?{
        val pending=active(alarmDump).singleOrNull()?:return null
        if(pending.triggerEpochMillis!=expectedTriggerMillis)return null
        val lines=intentDump.lines()
        val starts=lines.indices.filter{intentHeader.matches(lines[it])}
        val matching=mutableListOf<String>()
        for((index,i) in starts.withIndex()){
            val record=intentHeader.matchEntire(lines[i])!!
            if(record.groupValues[1]!=pending.token||record.groupValues[2]!=app||record.groupValues[3]!="broadcastIntent")continue
            val next=starts.getOrNull(index+1)?:lines.size
            val end=(i+1 until next).firstOrNull{lines[it].trimStart().startsWith("* ")}?:next
            val body=lines.subList(i,end)
            if(body.any{it.contains("canceled=true")})continue
            val owner=body.any{line->line.trimStart().startsWith("uid=")&&line.trim().split(Regex("""\s+""")).contains("packageName=$app")}
            val request=body.filter{it.trimStart().startsWith("requestIntent=")}.singleOrNull()?:continue
            val tokens=request.trim().removePrefix("requestIntent=").split(Regex("""\s+"""))
            if(owner&&tokens.contains("act=$action")&&tokens.contains("dat=$exactURI")&&
                tokens.contains("cmp=$app/.PaperReminderReceiver"))matching+=body.joinToString("\n")
        }
        val matched=matching.singleOrNull()?:return null
        return Verified(pending.token,pending.triggerEpochMillis,pending.block,matched)
    }
}
