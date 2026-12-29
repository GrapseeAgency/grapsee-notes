package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import java.nio.file.StandardOpenOption
import java.util.UUID
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.max

internal enum class PaperReminderRepeat { ONCE, DAILY, WEEKLY }
internal data class PaperReminderOccurrence(val dueAtMillis:Long,val triggerAtMillis:Long)
/** A captured event wall clock, not a device-relative 24h duration. Nonexistent
 * local times advance by the DST gap; repeated times use the earlier offset.
 * Offset is elapsed minutes before the resolved event instant. */
internal data class PaperReminderPlan(val dueAtMillis:Long,
    val repeatMode:PaperReminderRepeat=PaperReminderRepeat.ONCE,
    val alertMinutes:Int=0,val zoneId:String?=null){
    val extended get()=repeatMode!=PaperReminderRepeat.ONCE||alertMinutes!=0
    fun valid():Boolean=dueAtMillis>0&&alertMinutes in setOf(0,5,15,60)&&
        if(extended)zoneId?.let{it.length in 1..100&&runCatching{ZoneId.of(it)}.isSuccess}==true else zoneId==null
    fun next(afterMillis:Long):PaperReminderOccurrence?{
        require(valid())
        val offset=alertMinutes*60_000L
        if(repeatMode==PaperReminderRepeat.ONCE){
            val trigger=dueAtMillis-offset
            return if(trigger>afterMillis)PaperReminderOccurrence(dueAtMillis,trigger)else null
        }
        val zone=ZoneId.of(zoneId!!)
        val anchor=Instant.ofEpochMilli(dueAtMillis).atZone(zone).toLocalDateTime()
        val localAfter=Instant.ofEpochMilli(afterMillis).atZone(zone).toLocalDate()
        val stride=if(repeatMode==PaperReminderRepeat.DAILY)1L else 7L
        // Begin one interval before the estimated local date so DST shifts,
        // midnight offsets and an upcoming anchor are handled exactly.
        val distance=ChronoUnit.DAYS.between(anchor.toLocalDate(),localAfter)
        var ordinal=max(0L,Math.floorDiv(distance,stride)-1L)
        repeat(6){
            val event=if(ordinal==0L)dueAtMillis else anchor.plusDays(Math.multiplyExact(ordinal,stride)).atZone(zone).toInstant().toEpochMilli()
            val trigger=event-offset
            if(event>=dueAtMillis&&trigger>afterMillis)return PaperReminderOccurrence(event,trigger)
            ordinal++
        }
        return null
    }
    companion object{
        fun create(due:Long,repeat:PaperReminderRepeat,minutes:Int,zone:String):PaperReminderPlan=
            PaperReminderPlan(due,repeat,minutes,if(repeat!=PaperReminderRepeat.ONCE||minutes!=0)zone else null).also{require(it.valid())}
    }
}

/** Local, one-shot reminder state. Scheduled means the OS accepted a request,
 * not that a notification was delivered. Only actual delivery evidence may
 * change it to DELIVERED. No note content is copied into this sidecar. */
internal enum class PaperReminderStatus(val displayLabel:String){
    STAGED("Ready to schedule after saving the note"), PENDING("Scheduling not yet confirmed"),
    SCHEDULED("Scheduled on this device"), DELIVERED("Delivered"), FAILED("Not scheduled"),
    EXPIRED("Time passed; choose a new time"), CANCELED("Canceled")
}
internal data class PaperReminder(
    val id:String,val draftId:String?,val noteId:String?,val dueAtMillis:Long,
    val status:PaperReminderStatus,val acknowledged:Boolean=false,val failure:String?=null,
    // Every replacement/cancellation invalidates any stale OS callback.
    val generation:String=UUID.randomUUID().toString(),
    val repeatMode:PaperReminderRepeat=PaperReminderRepeat.ONCE,val alertMinutes:Int=0,val zoneId:String?=null,
    val nextDueAtMillis:Long?=null,val lastDeliveredAtMillis:Long?=null,val lastDeliveredGeneration:String?=null,
    val snoozedUntilMillis:Long?=null,val snoozeGeneration:String?=null,
    val snoozeStatus:PaperReminderStatus?=null,
    val unconfirmedGeneration:String?=null,val unconfirmedTriggerAtMillis:Long?=null
){
    val plan get()=PaperReminderPlan(dueAtMillis,repeatMode,alertMinutes,zoneId)
    val triggerAtMillis get()=(nextDueAtMillis?:dueAtMillis)-alertMinutes*60_000L
    val hasUnread get()=!acknowledged&&(status==PaperReminderStatus.DELIVERED||lastDeliveredAtMillis!=null)&&status!=PaperReminderStatus.CANCELED
    val extended get()=plan.extended||lastDeliveredAtMillis!=null||snoozedUntilMillis!=null
    fun samePlan(other:PaperReminderPlan)=plan==other
    fun receiptGeneration()=lastDeliveredGeneration?:generation
}

internal data class PaperReminderPromotion(val current:PaperReminder,val replaced:List<PaperReminder>)
internal class PaperReminderStore(private val file:Path,private val now:()->Long=System::currentTimeMillis,
    private val newId:()->String={UUID.randomUUID().toString()}){
    private companion object { val lock=Any();const val MAX_RECORDS=4096;const val MAX_BYTES=2*1024*1024 }
    private fun validId(id:String):Boolean=runCatching{UUID.fromString(id).toString()==id.lowercase()&&id.length==36}.getOrDefault(false)
    private fun valid(rows:List<PaperReminder>):Boolean{
        if(rows.size>MAX_RECORDS||rows.map{it.id}.distinct().size!=rows.size)return false
        if(rows.filter{it.status==PaperReminderStatus.STAGED}.map{it.draftId}.distinct().size!=rows.count{it.status==PaperReminderStatus.STAGED})return false
        val current=rows.filter{it.noteId!=null&&it.status!=PaperReminderStatus.CANCELED}
        if(current.map{it.noteId}.distinct().size!=current.size)return false
        return rows.all{r->validId(r.id)&&validId(r.generation)&&r.draftId?.let(::validId)!=false&&
            r.noteId?.let(::validId)!=false&&r.plan.valid()&&
            (r.nextDueAtMillis==null || (r.repeatMode!=PaperReminderRepeat.ONCE&&r.nextDueAtMillis>=r.dueAtMillis))&&
            ((r.lastDeliveredAtMillis==null)==(r.lastDeliveredGeneration==null))&&
            (r.lastDeliveredAtMillis?.let{it>0}!=false)&&(r.lastDeliveredGeneration?.let(::validId)!=false)&&
            ((r.snoozedUntilMillis==null)==(r.snoozeGeneration==null))&&
            ((r.snoozedUntilMillis==null)==(r.snoozeStatus==null))&&
            (r.snoozedUntilMillis?.let{it>0}!=false)&&(r.snoozeGeneration?.let(::validId)!=false)&&
            (r.snoozeStatus==null||r.snoozeStatus in setOf(PaperReminderStatus.PENDING,PaperReminderStatus.SCHEDULED,PaperReminderStatus.FAILED))&&
            ((r.unconfirmedGeneration==null)==(r.unconfirmedTriggerAtMillis==null))&&
            (r.unconfirmedGeneration?.let(::validId)!=false)&&(r.unconfirmedTriggerAtMillis?.let{it>0}!=false)&&
            (r.unconfirmedGeneration==null||r.repeatMode!=PaperReminderRepeat.ONCE)&&
            if(r.status==PaperReminderStatus.STAGED)r.draftId!=null&&r.noteId==null&&!r.acknowledged&&r.failure==null&&r.lastDeliveredAtMillis==null&&r.snoozeGeneration==null
            else r.noteId!=null&&(!r.acknowledged||r.lastDeliveredAtMillis!=null||r.status in listOf(PaperReminderStatus.DELIVERED,PaperReminderStatus.CANCELED))&&
                 (if(r.status in listOf(PaperReminderStatus.FAILED,PaperReminderStatus.EXPIRED))r.failure?.length?.let{it in 1..200}==true else r.failure==null)}
    }
    private fun nullable(o:JSONObject,key:String):String?{
        if(!o.has(key))throw IOException("Unreadable reminders; existing file preserved")
        if(o.isNull(key))return null
        return o.get(key) as? String?:throw IOException("Unreadable reminders; existing file preserved")
    }
    private fun read():List<PaperReminder>{
        if(Files.isSymbolicLink(file))throw IOException("Unreadable reminders; existing file preserved")
        val bytes=try{if(Files.size(file)>MAX_BYTES)throw IOException("Reminder file exceeds safe limit");Files.readAllBytes(file)}catch(_:NoSuchFileException){return emptyList()}
        try{
            val reader=JSONTokener(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString())
            val root=reader.nextValue() as? JSONObject?:throw IOException("Invalid reminder catalog")
            val version=root.get("version")
            require(version in setOf(1,2)&&reader.nextClean()=='\u0000')
            val data=root.get("reminders") as? JSONArray?:throw IOException("Invalid reminder catalog")
            require(data.length()<=MAX_RECORDS)
            val rows=List(data.length()){i->
                val row=data.get(i) as JSONObject
                val millis=when(val raw=row.get("dueAtMillis")){is Long->raw;is Int->raw.toLong();else->throw IOException("Invalid reminder time")}
                val extra=listOf("repeatMode","alertMinutes","zoneId","nextDueAtMillis","lastDeliveredAtMillis","lastDeliveredGeneration",
                    "snoozedUntilMillis","snoozeGeneration","snoozeStatus","unconfirmedGeneration","unconfirmedTriggerAtMillis")
                fun optionalString(k:String):String?=if(row.has(k))nullable(row,k)else null
                fun optionalLong(k:String):Long?=if(!row.has(k)||row.isNull(k))null else when(val raw=row.get(k)){
                    is Long->raw;is Int->raw.toLong();else->throw IOException("Invalid reminder time")
                }
                require(version==2||extra.none(row::has))
                val extended=extra.any(row::has)
                if(extended)require(extra.all(row::has))
                PaperReminder(row.get("id") as String,nullable(row,"draftId"),nullable(row,"noteId"),millis,
                    PaperReminderStatus.valueOf(row.get("status") as String),row.get("acknowledged") as Boolean,
                    nullable(row,"failure"),row.get("generation") as String,
                    if(extended)PaperReminderRepeat.valueOf(row.get("repeatMode") as String)else PaperReminderRepeat.ONCE,
                    if(extended)row.get("alertMinutes") as Int else 0,optionalString("zoneId"),optionalLong("nextDueAtMillis"),
                    optionalLong("lastDeliveredAtMillis"),optionalString("lastDeliveredGeneration"),
                    optionalLong("snoozedUntilMillis"),optionalString("snoozeGeneration"),
                    optionalString("snoozeStatus")?.let(PaperReminderStatus::valueOf),
                    optionalString("unconfirmedGeneration"),optionalLong("unconfirmedTriggerAtMillis"))
            }
            require(valid(rows));return rows
        }catch(e:Exception){throw IOException("Reminders could not be read; the existing file was not replaced",e)}
    }
    private fun write(rows:List<PaperReminder>){
        require(valid(rows)){"Invalid or over-limit reminder catalog"}
        val values=JSONArray()
        rows.forEach{r->
            val row=JSONObject().put("id",r.id).put("draftId",r.draftId?:JSONObject.NULL)
                .put("noteId",r.noteId?:JSONObject.NULL).put("dueAtMillis",r.dueAtMillis).put("status",r.status.name)
                .put("acknowledged",r.acknowledged).put("failure",r.failure?:JSONObject.NULL).put("generation",r.generation)
            if(r.extended)row.put("repeatMode",r.repeatMode.name).put("alertMinutes",r.alertMinutes).put("zoneId",r.zoneId?:JSONObject.NULL)
                .put("nextDueAtMillis",r.nextDueAtMillis?:JSONObject.NULL).put("lastDeliveredAtMillis",r.lastDeliveredAtMillis?:JSONObject.NULL)
                .put("lastDeliveredGeneration",r.lastDeliveredGeneration?:JSONObject.NULL).put("snoozedUntilMillis",r.snoozedUntilMillis?:JSONObject.NULL)
                .put("snoozeGeneration",r.snoozeGeneration?:JSONObject.NULL).put("snoozeStatus",r.snoozeStatus?.name?:JSONObject.NULL)
                .put("unconfirmedGeneration",r.unconfirmedGeneration?:JSONObject.NULL).put("unconfirmedTriggerAtMillis",r.unconfirmedTriggerAtMillis?:JSONObject.NULL)
            values.put(row)
        }
        val data=JSONObject().put("version",if(rows.any{it.extended})2 else 1).put("reminders",values).toString().toByteArray(StandardCharsets.UTF_8)
        require(data.size<=MAX_BYTES)
        Files.createDirectories(file.parent)
        val tmp=Files.createTempFile(file.parent,"reminders-",".tmp")
        try{
            FileChannel.open(tmp,StandardOpenOption.WRITE).use{channel->val buffer=ByteBuffer.wrap(data);while(buffer.hasRemaining())channel.write(buffer);channel.force(true)}
            Files.move(tmp,file,StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING)
        }finally{Files.deleteIfExists(tmp)}
    }
    private fun <T> mutate(block:(List<PaperReminder>)->Pair<List<PaperReminder>,T>):T=synchronized(lock){
        val before=read();val (after,value)=block(before);if(after!=before)write(after);value
    }
    fun list():List<PaperReminder> = synchronized(lock){read().sortedWith(compareBy<PaperReminder>{it.dueAtMillis}.thenBy{it.id})}
    fun staged(draftId:String):PaperReminder?=list().firstOrNull{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId}
    fun stage(draftId:String,dueAtMillis:Long,expected:PaperReminder?=null,checkExpected:Boolean=false,
        repeatMode:PaperReminderRepeat=PaperReminderRepeat.ONCE,alertMinutes:Int=0,zoneId:String=ZoneId.systemDefault().id):PaperReminder=mutate{rows->
        val plan=PaperReminderPlan.create(dueAtMillis,repeatMode,alertMinutes,zoneId)
        require(validId(draftId))
        val current=rows.firstOrNull{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId}
        if(checkExpected&&current!=expected)throw IllegalStateException("Reminder changed; refresh before setting its time")
        if(current!=null&&current.samePlan(plan))return@mutate rows to current
        val next=plan.next(now())
        require(dueAtMillis>now()&&next!=null&&next.dueAtMillis==dueAtMillis){"Choose a future event and alert time"}
        val row=PaperReminder(newId(),draftId,null,dueAtMillis,PaperReminderStatus.STAGED,generation=newId(),
            repeatMode=repeatMode,alertMinutes=alertMinutes,zoneId=plan.zoneId,nextDueAtMillis=next.dueAtMillis.takeIf{repeatMode!=PaperReminderRepeat.ONCE})
        (rows.filterNot{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId}+row) to row
    }
    fun cancelDraft(draftId:String,expected:PaperReminder?=null,checkExpected:Boolean=false)=mutate{rows->
        val current=rows.firstOrNull{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId}
        if(checkExpected&&current!=expected)throw IllegalStateException("Draft reminder changed before cancel")
        rows.filterNot{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId} to Unit
    }
    private fun canceled(r:PaperReminder)=r.copy(status=PaperReminderStatus.CANCELED,acknowledged=true,failure=null)
    private fun pending(r:PaperReminder,noteId:String):PaperReminder{
        val occurrence=r.plan.next(now())
        return if(occurrence!=null)r.copy(noteId=noteId,status=PaperReminderStatus.PENDING,acknowledged=false,failure=null,generation=newId(),
            nextDueAtMillis=occurrence.dueAtMillis.takeIf{r.repeatMode!=PaperReminderRepeat.ONCE})
        else r.copy(noteId=noteId,status=PaperReminderStatus.EXPIRED,acknowledged=false,failure="The chosen time passed before scheduling",generation=newId())
    }
    /** Only the service calls this after verifying the actual notebook commit. */
    fun promote(draftId:String,noteId:String):PaperReminderPromotion?=mutate{rows->
        require(validId(draftId)&&validId(noteId))
        val staged=rows.firstOrNull{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId}
        if(staged==null){
            val existing=rows.firstOrNull{it.draftId==draftId&&it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED}
            return@mutate rows to existing?.let{PaperReminderPromotion(it,emptyList())}
        }
        val replaced=rows.filter{it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED}
        val current=pending(staged,noteId)
        rows.map{if(it.id==staged.id)current else if(it in replaced)canceled(it)else it} to PaperReminderPromotion(current,replaced)
    }
    fun createSaved(noteId:String,dueAtMillis:Long,expected:PaperReminder?=null,checkExpected:Boolean=false,
        repeatMode:PaperReminderRepeat=PaperReminderRepeat.ONCE,alertMinutes:Int=0,zoneId:String=ZoneId.systemDefault().id):PaperReminderPromotion=mutate{rows->
        val plan=PaperReminderPlan.create(dueAtMillis,repeatMode,alertMinutes,zoneId)
        require(validId(noteId))
        val replaced=rows.filter{it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED}
        val current=replaced.singleOrNull()
        if(checkExpected&&current!=expected)throw IllegalStateException("Reminder changed; refresh before setting its time")
        if(current!=null&&current.samePlan(plan))return@mutate rows to PaperReminderPromotion(current,emptyList())
        val next=plan.next(now())
        require(dueAtMillis>now()&&next!=null&&next.dueAtMillis==dueAtMillis){"Choose a future event and alert time"}
        val r=PaperReminder(newId(),null,noteId,dueAtMillis,PaperReminderStatus.PENDING,generation=newId(),
            repeatMode=repeatMode,alertMinutes=alertMinutes,zoneId=plan.zoneId,nextDueAtMillis=next.dueAtMillis.takeIf{repeatMode!=PaperReminderRepeat.ONCE})
        (rows.map{if(it in replaced)canceled(it)else it}+r) to PaperReminderPromotion(r,replaced)
    }
    fun cancel(id:String,expected:PaperReminder?=null,checkExpected:Boolean=false):PaperReminder?=mutate{rows->
        val current=rows.firstOrNull{it.id==id&&it.status!=PaperReminderStatus.CANCELED}
        if(checkExpected&&current!=expected)throw IllegalStateException("Reminder changed before cancel")
        val row=current?:return@mutate rows to null
        if(row.status==PaperReminderStatus.STAGED)rows.filterNot{it.id==id} to row
        else rows.map{if(it.id==id)canceled(it)else it} to row
    }
    fun cancelNote(noteId:String):List<PaperReminder> = mutate{rows->
        val target=rows.filter{it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED}
        rows.map{if(it in target)canceled(it)else it} to target
    }
    fun retry(id:String,expectedGeneration:String?=null):PaperReminder=mutate{rows->
        val r=rows.firstOrNull{it.id==id&&it.status==PaperReminderStatus.FAILED&&(expectedGeneration==null||it.generation==expectedGeneration)}?:throw IllegalStateException("Reminder is not available for this retry")
        val occurrence=r.plan.next(now())?:throw IllegalArgumentException("Choose a new reminder time")
        val next=r.copy(status=PaperReminderStatus.PENDING,failure=null,generation=newId(),
            nextDueAtMillis=occurrence.dueAtMillis.takeIf{r.repeatMode!=PaperReminderRepeat.ONCE})
        rows.map{if(it.id==id)next else it} to next
    }
    /** Compare generation and state before accepting any OS result. */
    fun transition(id:String,generation:String,from:Set<PaperReminderStatus>,to:PaperReminderStatus,failure:String?=null):PaperReminder?=mutate{rows->
        val r=rows.firstOrNull{it.id==id&&it.generation==generation&&it.status in from}?:return@mutate rows to null
        require(to in when(r.status){
            PaperReminderStatus.PENDING->setOf(PaperReminderStatus.SCHEDULED,PaperReminderStatus.FAILED,PaperReminderStatus.EXPIRED)
            PaperReminderStatus.SCHEDULED->setOf(PaperReminderStatus.DELIVERED,PaperReminderStatus.FAILED,PaperReminderStatus.EXPIRED)
            else->emptySet()
        })
        require(if(to in listOf(PaperReminderStatus.FAILED,PaperReminderStatus.EXPIRED))failure != null && failure.length in 1..200 else failure==null)
        val next=r.copy(status=to,acknowledged=if(r.lastDeliveredAtMillis!=null)r.acknowledged else false,failure=failure)
        rows.map{if(it.id==id)next else it} to next
    }
    /** Advance without inventing delivery, e.g. after reboot missed periods. */
    fun advance(id:String,generation:String,after:Long=now(),keepGeneration:Boolean=false,retainUnconfirmed:Boolean=false):PaperReminder?=mutate{rows->
        val r=rows.firstOrNull{it.id==id&&it.generation==generation&&it.repeatMode!=PaperReminderRepeat.ONCE&&
            it.status in setOf(PaperReminderStatus.PENDING,PaperReminderStatus.SCHEDULED)}?:return@mutate rows to null
        val next=r.plan.next(after)?:return@mutate rows to null
        if(next.dueAtMillis==(r.nextDueAtMillis?:r.dueAtMillis))return@mutate rows to r
        val result=r.copy(nextDueAtMillis=next.dueAtMillis,generation=if(keepGeneration)generation else newId(),
            status=if(keepGeneration)r.status else PaperReminderStatus.PENDING,
            unconfirmedGeneration=if(retainUnconfirmed)r.generation else r.unconfirmedGeneration,
            unconfirmedTriggerAtMillis=if(retainUnconfirmed)r.triggerAtMillis else r.unconfirmedTriggerAtMillis)
        rows.map{if(it.id==id)result else it} to result
    }
    /** Real observed OS receipt only; never call merely because time passed. */
    fun delivered(id:String,generation:String,observedAt:Long,keepGeneration:Boolean=false):PaperReminder?=mutate{rows->
        val r=rows.firstOrNull{it.id==id&&it.status!=PaperReminderStatus.CANCELED&&it.status!=PaperReminderStatus.STAGED}?:return@mutate rows to null
        val snoozed=r.snoozeGeneration==generation&&r.snoozeStatus==PaperReminderStatus.SCHEDULED
        val regular=r.generation==generation&&r.status in setOf(PaperReminderStatus.PENDING,PaperReminderStatus.SCHEDULED)
        val late=r.unconfirmedGeneration==generation&&r.unconfirmedTriggerAtMillis?.let{observedAt>=it}==true
        if(!snoozed&&!regular&&!late)return@mutate rows to null
        if(observedAt<=0||(r.lastDeliveredAtMillis?:0)>=observedAt)return@mutate rows to r
        if(snoozed&&observedAt<(r.snoozedUntilMillis?:Long.MAX_VALUE))return@mutate rows to null
        if(regular&&observedAt<r.triggerAtMillis)return@mutate rows to null
        val result=if(late)r.copy(lastDeliveredAtMillis=observedAt,lastDeliveredGeneration=generation,acknowledged=false,
            unconfirmedGeneration=null,unconfirmedTriggerAtMillis=null)
        else if(snoozed)r.copy(lastDeliveredAtMillis=observedAt,lastDeliveredGeneration=generation,acknowledged=false,
            snoozedUntilMillis=null,snoozeGeneration=null,snoozeStatus=null)
        else if(r.repeatMode==PaperReminderRepeat.ONCE&&!r.extended)r.copy(status=PaperReminderStatus.DELIVERED,acknowledged=false)
        else if(r.repeatMode==PaperReminderRepeat.ONCE)r.copy(status=PaperReminderStatus.DELIVERED,lastDeliveredAtMillis=observedAt,lastDeliveredGeneration=generation,acknowledged=false)
        else{
            val next=r.plan.next(max(observedAt,now()))?:return@mutate rows to null
            r.copy(lastDeliveredAtMillis=observedAt,lastDeliveredGeneration=generation,nextDueAtMillis=next.dueAtMillis,
                acknowledged=false,generation=if(keepGeneration)generation else newId(),
                status=if(keepGeneration)PaperReminderStatus.SCHEDULED else PaperReminderStatus.PENDING,failure=null)
        }
        rows.map{if(it.id==id)result else it} to result
    }
    fun snooze(id:String,expectedGeneration:String,untilMillis:Long,expected:PaperReminder?=null,checkExpected:Boolean=false):PaperReminder=mutate{rows->
        val r=rows.firstOrNull{it.id==id&&it.status!=PaperReminderStatus.CANCELED&&
            (it.generation==expectedGeneration||it.lastDeliveredGeneration==expectedGeneration)&&
            (it.status==PaperReminderStatus.DELIVERED||it.lastDeliveredAtMillis!=null)}?:throw IllegalStateException("Reminder changed before snooze")
        if(checkExpected&&r!=expected)throw IllegalStateException("Reminder changed before snooze")
        require(untilMillis>now()){"Choose a future snooze time"}
        val result=r.copy(snoozedUntilMillis=untilMillis,snoozeGeneration=newId(),snoozeStatus=PaperReminderStatus.PENDING)
        rows.map{if(it.id==id)result else it} to result
    }
    fun settleSnooze(id:String,generation:String,accepted:Boolean):PaperReminder?=mutate{rows->
        val r=rows.firstOrNull{it.id==id&&it.snoozeGeneration==generation&&it.status!=PaperReminderStatus.CANCELED&&
            it.snoozeStatus in setOf(PaperReminderStatus.PENDING,PaperReminderStatus.SCHEDULED)}?:return@mutate rows to null
        val result=r.copy(snoozeStatus=if(accepted)PaperReminderStatus.SCHEDULED else PaperReminderStatus.FAILED)
        rows.map{if(it.id==id)result else it} to result
    }
    fun acknowledge(id:String,expectedGeneration:String?=null):Boolean=mutate{rows->
        val target=rows.firstOrNull{it.id==id&&it.status!=PaperReminderStatus.CANCELED&&
            (it.status==PaperReminderStatus.DELIVERED||it.lastDeliveredAtMillis!=null)&&
            (expectedGeneration==null||it.receiptGeneration()==expectedGeneration)}?:return@mutate rows to false
        rows.map{if(it.id==target.id)it.copy(acknowledged=true)else it} to true
    }
}
