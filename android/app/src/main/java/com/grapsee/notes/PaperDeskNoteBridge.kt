package com.grapsee.notes

import android.content.Context
import org.json.JSONObject
import org.json.JSONArray
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.text.Normalizer
import java.time.Instant
import java.time.ZoneId
import java.util.Locale
import java.util.UUID

private fun sha(s:String)=paperAssetSha256(s.toByteArray(Charsets.UTF_8))
internal fun paperDeskNoteRevision(n:Note)=sha(listOf("desk-note-v1",n.id.lowercase(Locale.ROOT),n.updated.toString(),sha(n.title),sha(n.body),
    if(n.checklist)"checklist"else "note",if(n.archived)"0" else "1").joinToString("\n")+(n.checklistRows?.let{"\nordinary-rows-v1\n"+it.canonicalSHA()}?:""))
private val hashtags=Regex("(?<![\\p{L}\\p{M}\\p{N}_-])#([\\p{L}\\p{M}\\p{N}_-]+)")
internal fun paperDeskTags(text:String):List<String> = hashtags.findAll(text).map{Normalizer.normalize(Normalizer.normalize(it.value,Normalizer.Form.NFC).lowercase(Locale.ROOT),Normalizer.Form.NFC)}.distinct().filter{it.codePointCount(0,it.length)<=140}.sorted().toList()
private fun cmd(name:String,vararg p:Pair<String,Any?>)=PaperDeskWrite(name,mapOf(*p))
internal data class DeskTaskBinding(val id:String,val line:Int,val label:String,val checked:Boolean,val source:PaperChecklistRow?=null)
private fun narrowTaskId(note:String,field:String)=note.lowercase(Locale.ROOT)+":"+field.lowercase(Locale.ROOT)
internal fun paperStructuredDeskTasks(note:Note):List<DeskTaskBinding>{
    val p=note.templatePresentation?:return emptyList();val ranges=p.fieldRanges(note.body)?:return emptyList()
    val positions=mutableListOf(0);note.body.forEachIndexed{i,c->if(c=='\n')positions.add(i+1)}
    return p.groups.flatMap{it.fields}.mapNotNull{f->if(f.kind!="task")return@mapNotNull null
        val (a,b)=ranges[f.id]?:return@mapNotNull null;val text=note.body.substring(a,b).substringBefore('\n')
        val t=checklistTask(text)?.takeIf{it.text.isNotBlank()&&it.text.codePointCount(0,it.text.length)<=1500}?:return@mapNotNull null;DeskTaskBinding(narrowTaskId(note.id,f.id),positions.binarySearch(a),t.text,t.checked)}
}
internal fun paperDeskVisibleBody(n:Note):String{
    if(n.checklist)return n.body.split('\n').joinToString("\n"){line->checklistTask(line)?.text?:if(n.rich)checklistProseText(line)else line}
    val fields=paperStructuredDeskTasks(n).associateBy{it.line}
    if(fields.isEmpty())return n.body
    return n.body.split('\n').mapIndexed{i,line->fields[i]?.label?:line}.joinToString("\n")
}
internal fun paperOrdinaryDeskTasks(n:Note):List<DeskTaskBinding>{
    val ids=n.checklistRows?:return emptyList();require(ids.valid(n.body,n.checklist,n.templatePresentation?.layoutAttached==true))
    return requireNotNull(paperCanonicalTasks(n.body)).mapIndexedNotNull{i,(line,t)->val meta=ids.rows[i]
        if(t.text.isBlank()||t.text.codePointCount(0,t.text.length)>1500)null else DeskTaskBinding(n.id+":row:"+meta.id,line,t.text,t.checked,meta)}
}
/** The notebook stays authoritative. The optional desk never treats reading an old
 * record, a thumbnail, restore, or app startup as a writing session. Private
 * intent written before the actual notebook's atomic move is matched after it
 * against a real live/history witness. No notebook or SQL from an art file. */
internal class PaperDeskNoteBridge(context:Context,private val customStore:PaperDeskDatabase?=null,private val localDirectory:File?=null){
    private val app=context.applicationContext
    private val dir=localDirectory?:File(app.filesDir,"paper-desk-hooks-v1")
    private val store get()=customStore?:PaperDeskDatabase.get(app)
    fun enabled()=File(dir,"enabled").isFile
    fun enable(){synchronized(lock){if(!enabled()){require(dir.isDirectory||dir.mkdirs());atomic("enabled",byteArrayOf(1))}}}
    private fun atomic(name:String,bytes:ByteArray){
        require(name.matches(Regex("[a-z0-9.-]{1,120}")));require(dir.isDirectory||dir.mkdirs())
        val tmp=File.createTempFile(".desk-",".partial",dir)
        try{FileOutputStream(tmp).use{it.write(bytes);it.fd.sync()};Files.move(tmp.toPath(),File(dir,name).toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING)}
        finally{tmp.delete()}
    }
    private fun intent(n:Note)="intent-"+sha(n.id+"\n"+paperDeskNoteRevision(n))+".json"
    fun tasks(n:Note)=paperStructuredDeskTasks(n)+paperOrdinaryDeskTasks(n)
    fun before(old:Note?,next:Note,writing:Boolean,explicitTask:Map<String,Any?>?=null){
        if(!enabled())return;synchronized(lock){
            val nr=paperDeskNoteRevision(next);val or=old?.let(::paperDeskNoteRevision)
            if(or==nr&&explicitTask==null)return
            val j=JSONObject().put("note",next.id).put("new",nr).put("old",or?:JSONObject.NULL)
                .put("at",System.currentTimeMillis()).put("zone",ZoneId.systemDefault().id)
                .put("writing",writing&&store.readCurrent("cfg").rows.single()["trackWriting"]=="1")
                .put("created",writing&&old==null)
            if(explicitTask!=null)j.put("task",JSONObject().apply{explicitTask.forEach{(k,v)->put(k,v?:JSONObject.NULL)}})
            atomic(intent(next),strictLocalJsonBytes(j))
        }
    }
    private fun observe(n:Note,old:String?,knownCreation:Pair<String,Int>?,before:List<PaperDeskWrite> = emptyList(),after:List<PaperDeskWrite> = emptyList()){
        val body=paperDeskVisibleBody(n);val rev=paperDeskNoteRevision(n);val wc=actualDeskWordCount(body);val chars=richGraphemeDeskSummary(body,0).first
        val steps=before+cmd("note.observe","id" to n.id,"old" to old,"rev" to rev,"active" to if(n.archived)0 else 1,"words" to wc,"chars" to chars,
            "createdDay" to knownCreation?.first,"createdHour" to knownCreation?.second)+listOf(cmd("tag.guard","id" to n.id,"rev" to rev),cmd("tag.clear","id" to n.id,"rev" to rev))+after
        val db=store.writableDatabase;db.beginTransactionNonExclusive()
        try{store.transact(store.currentRevision(),steps)
            val tags=paperDeskTags(n.title+"\n"+body)
            for(part in tags.chunked(200))store.transact(store.currentRevision(),listOf(cmd("tag.guard","id" to n.id,"rev" to rev))+part.map{cmd("tag.add","id" to n.id,"rev" to rev,"tag" to it)})
            db.setTransactionSuccessful()
        }finally{db.endTransaction()}
    }
    private fun projectTasks(n:Note,old:Note?,now:Instant,action:JSONObject?){
        if(n.archived)return;val noteRev=paperDeskNoteRevision(n);val facts=store.tasksForNote(n.id).associateBy{it["id"]};val current=tasks(n)
        val steps=mutableListOf<PaperDeskWrite>();val ids=current.map{it.id}.toSet()
        facts.keys.filterNot{it in ids}.forEach{id->steps+=cmd("task.remove","note" to n.id,"id" to id,"rev" to noteRev)}
        for(t in current){
            val f=facts[t.id];val chosen=action?.takeIf{it.getString("id")==t.id};val oldChecked=f?.get("stage")=="done";val change=chosen!=null
            val stage=if(t.checked)"done"else chosen?.getString("stage")?.takeUnless{it=="done"}?:f?.get("stage")?.takeUnless{it=="done"}?:"unknown"
            val at=if(t.source!=null)t.source.completedAt else if(t.checked&&oldChecked)f?.get("doneAt")?.toLongOrNull() else if(t.checked&&change)now.toEpochMilli()else null
            val day=if(t.source!=null)t.source.completedDay else if(t.checked&&oldChecked)f?.get("doneDay") else if(at!=null)now.atZone(ZoneId.of(action?.optString("zone",ZoneId.systemDefault().id)?:ZoneId.systemDefault().id)).toLocalDate().toString()else null
            val due=if(chosen==null||chosen.optBoolean("keepDue",false))f?.get("due") else if(chosen.isNull("due"))null else chosen.getString("due")
            val created=if(t.source!=null)t.source.createdDay else f?.get("created")
            if(f!=null&&f["label"]==t.label&&f["stage"]==stage&&f["due"]==due&&f["doneDay"]==day&&f["doneAt"]?.toLongOrNull()==at&&f["created"]==created)continue
            // Source restore/undo is authoritative even when an earlier
            // creation date is now unknown. Replace under this transaction;
            // the ordinary UPSERT intentionally cannot mutate creation history.
            if(f!=null&&f["created"]!=created)steps+=cmd("task.remove","note" to n.id,"id" to t.id,"rev" to noteRev)
            steps+=cmd("task.put","id" to t.id,"note" to n.id,"rev" to noteRev,"label" to t.label,"stage" to stage,"due" to due,"created" to created,"doneAt" to at,"doneDay" to day)
        }
        if(steps.isNotEmpty()){val db=store.writableDatabase;db.beginTransactionNonExclusive()
            try{steps.chunked(200).forEach{store.transact(store.currentRevision(),it)};db.setTransactionSuccessful()}
            finally{db.endTransaction()}}
    }
    fun reconcile(book:NotebookSnapshot){if(!enabled())return;synchronized(lock){
        val live=paperDeskOwners(book);val history=(book.revisions.map{it.note}+book.deletedNotes.map{it.note}+book.notes).groupBy{it.id}
        val intents=dir.listFiles().orEmpty().filter{it.name.startsWith("intent-")&&it.name.endsWith(".json")}
            .map{f->f to strictLocalJsonObject(f.readBytes())}.sortedBy{it.second.getLong("at")}
        // Follow destination→source only from the current durable notebook owner;
        // wall-clock times can repeat or go backwards and are not commit ordering.
        val candidates=intents.groupBy{it.second.getString("note")}.flatMap{(id,rows)->
            val byNew=rows.associateBy{it.second.getString("new")};var cursor=live[id]?.let(::paperDeskNoteRevision)
            val order=mutableListOf<Pair<File,JSONObject>>();val seen=mutableSetOf<String>()
            while(cursor!=null&&seen.add(cursor)){
                val entry=byNew[cursor]?:break
                if(history[id].orEmpty().none{paperDeskNoteRevision(it)==cursor})break
                order+=entry;cursor=entry.second.opt("old") as? String
            }
            order.asReversed()
        }
        for((file,j)in candidates){val id=j.getString("note");val rev=j.getString("new");val oldRev=j.opt("old") as? String
            val actual=history[id].orEmpty().lastOrNull{paperDeskNoteRevision(it)==rev}?:continue
            val old=history[id].orEmpty().lastOrNull{paperDeskNoteRevision(it)==oldRev}
            val db=store.writableDatabase;var replayed=false;db.beginTransactionNonExclusive()
            try{
                val fact=store.readCurrent("notebook-facts",owner=id).rows.firstOrNull()
                if(fact==null&&old!=null)observe(old,null,null)
                val prior=store.readCurrent("notebook-facts",owner=id).rows.firstOrNull()?.get("rev")
                if(prior==rev||prior==oldRev){
                    val stamp=Instant.ofEpochMilli(j.getLong("at"));val local=stamp.atZone(ZoneId.of(j.getString("zone")));val day=local.toLocalDate().toString()
                    val tracked=j.getBoolean("writing")&&store.readCurrent("cfg").rows.single()["trackWriting"]=="1"&&!actual.archived
                    if(prior!=rev){
                        val before=if(tracked&&old!=null&&!old.archived&&paperDeskVisibleBody(old)!=paperDeskVisibleBody(actual))
                            listOf(cmd("edit.record","id" to id,"old" to oldRev,"rev" to rev,"day" to day,"newWords" to actualDeskWordCount(paperDeskVisibleBody(actual))))else emptyList()
                        val after=if(tracked&&old==null&&j.getBoolean("created"))listOf(cmd("edit.created","id" to id,"rev" to rev,"day" to day))else emptyList()
                        val created=if(j.getBoolean("created"))Instant.ofEpochMilli(actual.created).atZone(local.zone).let{it.toLocalDate().toString() to it.hour}else null
                        observe(actual,prior,created,before,after)
                    }
                    projectTasks(actual,old,stamp,j.optJSONObject("task"));replayed=true
                }
                db.setTransactionSuccessful()
            }finally{db.endTransaction()}
            if(replayed)require(file.delete())
        }
        val known=store.knownNotes()
        for(n in live.values){val rev=paperDeskNoteRevision(n);if(known[n.id]!=rev)observe(n,known[n.id],null);projectTasks(n,null,Instant.now(),null)}
        for((id,rev)in known)if(id !in live){store.transact(store.currentRevision(),listOf(cmd("note.remove","id" to id,"rev" to rev)))}
        // Remaining intents could not prove a current chain (e.g. an abandoned
        // prewrite or a notebook restored to a different revision). The latest
        // source has been projected without inventing historical metrics.
        val settled=store.knownNotes()
        for((file,j)in intents)if(file.isFile){val id=j.getString("note");val current=live[id]?.let(::paperDeskNoteRevision)
            if(settled[id]==current)require(file.delete())}
    }}
    fun setTaskMeta(note:Note,expectedDesk:Long,id:String,stage:String,due:String?){
        synchronized(lock){require(store.currentRevision()==expectedDesk);val t=tasks(note).single{it.id==id}
            require(t.checked==(stage=="done"));val action=JSONObject().put("id",id).put("stage",stage).put("due",due?:JSONObject.NULL).put("zone",ZoneId.systemDefault().id)
            projectTasks(note,null,Instant.now(),action)}
    }
    companion object{private val lock=Any()}
}
