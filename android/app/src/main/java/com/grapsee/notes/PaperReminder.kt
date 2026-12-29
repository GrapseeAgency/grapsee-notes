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
    val generation:String=UUID.randomUUID().toString()
)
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
            r.noteId?.let(::validId)!=false&&r.dueAtMillis>0&&
            if(r.status==PaperReminderStatus.STAGED)r.draftId!=null&&r.noteId==null&&!r.acknowledged&&r.failure==null
            else r.noteId!=null&&(!r.acknowledged||r.status in listOf(PaperReminderStatus.DELIVERED,PaperReminderStatus.CANCELED))&&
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
            require(root.get("version")==1&&reader.nextClean()=='\u0000')
            val data=root.get("reminders") as? JSONArray?:throw IOException("Invalid reminder catalog")
            require(data.length()<=MAX_RECORDS)
            val rows=List(data.length()){i->
                val row=data.get(i) as JSONObject
                val millis=when(val raw=row.get("dueAtMillis")){is Long->raw;is Int->raw.toLong();else->throw IOException("Invalid reminder time")}
                PaperReminder(row.get("id") as String,nullable(row,"draftId"),nullable(row,"noteId"),millis,
                    PaperReminderStatus.valueOf(row.get("status") as String),row.get("acknowledged") as Boolean,
                    nullable(row,"failure"),row.get("generation") as String)
            }
            require(valid(rows));return rows
        }catch(e:Exception){throw IOException("Reminders could not be read; the existing file was not replaced",e)}
    }
    private fun write(rows:List<PaperReminder>){
        require(valid(rows)){"Invalid or over-limit reminder catalog"}
        val values=JSONArray()
        rows.forEach{r->values.put(JSONObject().put("id",r.id).put("draftId",r.draftId?:JSONObject.NULL)
            .put("noteId",r.noteId?:JSONObject.NULL).put("dueAtMillis",r.dueAtMillis).put("status",r.status.name)
            .put("acknowledged",r.acknowledged).put("failure",r.failure?:JSONObject.NULL).put("generation",r.generation))}
        val data=JSONObject().put("version",1).put("reminders",values).toString().toByteArray(StandardCharsets.UTF_8)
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
    fun stage(draftId:String,dueAtMillis:Long,expected:PaperReminder?=null,checkExpected:Boolean=false):PaperReminder=mutate{rows->
        require(validId(draftId)&&dueAtMillis>now()){"Choose a future reminder time"}
        val current=rows.firstOrNull{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId}
        if(checkExpected&&current!=expected)throw IllegalStateException("Reminder changed; refresh before setting its time")
        if(current!=null&&current.dueAtMillis==dueAtMillis)return@mutate rows to current
        val row=PaperReminder(newId(),draftId,null,dueAtMillis,PaperReminderStatus.STAGED,generation=newId())
        (rows.filterNot{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId}+row) to row
    }
    fun cancelDraft(draftId:String)=mutate{rows->rows.filterNot{it.status==PaperReminderStatus.STAGED&&it.draftId==draftId} to Unit}
    private fun canceled(r:PaperReminder)=r.copy(status=PaperReminderStatus.CANCELED,acknowledged=true,failure=null)
    private fun pending(r:PaperReminder,noteId:String):PaperReminder=if(r.dueAtMillis>now())r.copy(noteId=noteId,status=PaperReminderStatus.PENDING,acknowledged=false,failure=null,generation=newId())
        else r.copy(noteId=noteId,status=PaperReminderStatus.EXPIRED,acknowledged=false,failure="The chosen time passed before scheduling",generation=newId())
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
    fun createSaved(noteId:String,dueAtMillis:Long,expected:PaperReminder?=null,checkExpected:Boolean=false):PaperReminderPromotion=mutate{rows->
        require(validId(noteId)&&dueAtMillis>now()){"Choose a future reminder time"}
        val replaced=rows.filter{it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED}
        val current=replaced.singleOrNull()
        if(checkExpected&&current!=expected)throw IllegalStateException("Reminder changed; refresh before setting its time")
        if(current!=null&&current.dueAtMillis==dueAtMillis)return@mutate rows to PaperReminderPromotion(current,emptyList())
        val r=PaperReminder(newId(),null,noteId,dueAtMillis,PaperReminderStatus.PENDING,generation=newId())
        (rows.map{if(it in replaced)canceled(it)else it}+r) to PaperReminderPromotion(r,replaced)
    }
    fun cancel(id:String):PaperReminder?=mutate{rows->
        val row=rows.firstOrNull{it.id==id&&it.status!=PaperReminderStatus.CANCELED}?:return@mutate rows to null
        if(row.status==PaperReminderStatus.STAGED)rows.filterNot{it.id==id} to row
        else rows.map{if(it.id==id)canceled(it)else it} to row
    }
    fun cancelNote(noteId:String):List<PaperReminder> = mutate{rows->
        val target=rows.filter{it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED}
        rows.map{if(it in target)canceled(it)else it} to target
    }
    fun retry(id:String,expectedGeneration:String?=null):PaperReminder=mutate{rows->
        val r=rows.firstOrNull{it.id==id&&it.status==PaperReminderStatus.FAILED&&(expectedGeneration==null||it.generation==expectedGeneration)}?:throw IllegalStateException("Reminder is not available for this retry")
        require(r.dueAtMillis>now()){"Choose a new reminder time"}
        val next=r.copy(status=PaperReminderStatus.PENDING,acknowledged=false,failure=null,generation=newId())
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
        val next=r.copy(status=to,acknowledged=false,failure=failure)
        rows.map{if(it.id==id)next else it} to next
    }
    fun acknowledge(id:String):Boolean=mutate{rows->
        val target=rows.firstOrNull{it.id==id&&it.status==PaperReminderStatus.DELIVERED}?:return@mutate rows to false
        rows.map{if(it.id==target.id)it.copy(acknowledged=true)else it} to true
    }
}
