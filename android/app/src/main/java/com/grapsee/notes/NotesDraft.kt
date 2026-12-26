package com.grapsee.notes

import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.NoSuchFileException
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.file.StandardOpenOption.WRITE
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

data class Draft(val original:Note?, val title:String, val body:String, val folderId:String?=original?.folderId,
    val newTags:List<String> = emptyList(), val newFavorite:Boolean=false, val newArchived:Boolean=false,
    val needsAttachment:Boolean=false, val newPinned:Boolean=false, val checklist:Boolean=original?.checklist?:false,
    val initialFolderId:String?=folderId, val tags:List<String> = original?.tags?:newTags,
    val favorite:Boolean=original?.favorite?:newFavorite, val pinned:Boolean=original?.pinned?:newPinned,
    val attachments:List<NoteAttachment> = original?.attachments?:emptyList(),val artIndex:Int?=original?.artIndex,
    val draftId:String=UUID.randomUUID().toString(), val created:Long=original?.created?:System.currentTimeMillis(),
    val modified:Long=original?.updated?:created,val initialChecklist:Boolean=checklist,
    val richVersion:Int?=if(original==null)1 else original.richVersion,val runs:List<RichRun> = original?.runs?:emptyList(),
    val initialRichBody:String?=null,val initialRuns:List<RichRun> = original?.runs?:emptyList()) {
    val rich get()=richVersion==1
    private val initialBody get()=initialRichBody ?: original?.body ?: if(initialChecklist) "- [ ] " else ""
    val changed get() = title!=original?.title.orEmpty() || body!=initialBody || folderId!=initialFolderId ||
        tags!=(original?.tags?:newTags)||favorite!=(original?.favorite?:newFavorite)||pinned!=(original?.pinned?:newPinned)||
        attachments!=(original?.attachments?:emptyList<NoteAttachment>())||artIndex!=original?.artIndex||checklist!=initialChecklist||runs!=initialRuns
    val valid get() = title.isNotBlank()||attachments.isNotEmpty()||body.lineSequence().any{
        if(checklist&&checklistTask(it)!=null)checklistTask(it)!!.text.isNotBlank() else it.isNotBlank()
    }
}
/** Legacy raw markup is projected only when an editor is truly opened.
 * The original remains the exact saved object for optimistic conflict checks. */
internal fun richEditorDraft(d:Draft):Draft {
    if(d.rich)return d
    val original=d.original
    val originalBody=original?.body?:if(d.initialChecklist)"- [ ] " else ""
    val originalChecklist=d.initialChecklist||originalBody.lineSequence().any{checklistTask(it)!=null}
    val checklist=d.checklist||d.body.lineSequence().any{checklistTask(it)!=null}
    val initial=if(original?.rich==true)RichText(original.body,original.runs)else importLegacyRich(originalBody,originalChecklist)
    val projected=importLegacyRich(d.body,checklist)
    return d.copy(body=projected.text,runs=projected.runs,richVersion=1,checklist=checklist,
        initialChecklist=originalChecklist,initialRichBody=initial.text,initialRuns=initial.runs)
}
data class DraftTask(val checked:Boolean,val text:String)
private val taskPattern=Regex("""^(\s*(?:[-*+] |\d+[.)] )\[)([ xX])(\]\s*)(.*)$""")
fun checklistTask(line:String):DraftTask?=taskPattern.matchEntire(line.trimEnd('\r'))?.let{DraftTask(it.groupValues[2]!=" ",it.groupValues[4])}
fun draftChecklistLines(body:String):List<Pair<Int,DraftTask>> = body.split('\n').mapIndexedNotNull {i,line->checklistTask(line)?.let{i to it}}
internal fun checklistLiteralNeedsEscape(line:String):Boolean=checklistTask(line.dropWhile{it=='\\'})!=null
internal fun encodeChecklistProse(line:String):String=if(checklistLiteralNeedsEscape(line))"\\"+line else line
/** Map a checklist prose line to visible text, not a structural task marker. */
fun checklistProseOffset(line:String):Int=if(line.startsWith("\\")&&checklistLiteralNeedsEscape(line))1 else 0
fun checklistProseText(line:String):String=line.drop(checklistProseOffset(line))
fun draftChecklistIntro(body:String):String=body.split('\n').filter{checklistTask(it)==null}.joinToString("\n"){checklistProseText(it)}.trimEnd('\n')
internal fun changeChecklistIntro(body:String,intro:String):String {
    val tasks=body.split('\n').filter{checklistTask(it)!=null}
    return listOf(intro.trimEnd('\n')).filter{it.isNotEmpty()}.plus(tasks).joinToString("\n")
}
internal fun changeChecklistLine(body:String,index:Int,action:(DraftTask)->DraftTask?):String {
    val rows=body.split('\n').toMutableList()
    if(index !in rows.indices)return body
    val task=checklistTask(rows[index])?:return body
    val next=action(task)
    if(next==null)rows.removeAt(index) else {
        val suffix=if(rows[index].endsWith('\r'))"\r" else ""
        rows[index]="- ["+(if(next.checked)"x" else " ")+"] "+next.text.replace("\n"," ").replace("\r"," ")+suffix
    }
    return rows.joinToString("\n")
}
internal fun moveChecklistLine(body:String,index:Int,direction:Int):String {
    val rows=body.split('\n').toMutableList()
    val indices=rows.indices.filter{checklistTask(rows[it])!=null}
    val p=indices.indexOf(index);if(p<0)return body
    val other=indices.getOrNull(p+if(direction<0)-1 else 1)?:return body
    val old=rows[index];rows[index]=rows[other];rows[other]=old
    return rows.joinToString("\n")
}
/** Explicit Save Draft checkpoint, private and atomic. Original Note retains
 * conflict comparison, and draftId makes final commit idempotent. */
internal class DraftFileStore(private val path:Path){
    fun load():Draft?{
        if(Files.isSymbolicLink(path))throw InvalidNotebook()
        val bytes=try{Files.readAllBytes(path)}catch(_:NoSuchFileException){return null}
        val o=JSONObject(bytes.toString(Charsets.UTF_8))
        val version=o.get("version")
        require(version==1||version==2)
        fun requiresRichFields(value:JSONObject,editor:Boolean){
            val keys=if(editor)listOf("richVersion","runs","initialRichBody","initialRuns")else listOf("richVersion","runs")
            if(version==2)require(keys.all{value.has(it)})
            else require(keys.none{value.has(it)}&&!value.has("legacyTextSource"))
        }
        requiresRichFields(o,true)
        val savedId=o.getString("draftId")
        require(UUID.fromString(savedId).toString()==savedId)
        fun str(name:String):String?=if(o.isNull(name))null else o.getString(name)
        fun list(name:String)=o.getJSONArray(name).let{a->List(a.length()){a.getString(it)}}
        fun readAttachments(a:JSONArray)=List(a.length()){i->a.getJSONObject(i).let{NoteAttachment(it.getString("id"),it.getString("name"),it.getString("mime"),it.getLong("size"),it.getString("uri"))}}
        val original=if(o.isNull("original"))null else o.getJSONObject("original").let{v->
            requiresRichFields(v,false)
            val t=v.getJSONArray("tags")
            Note(v.getString("id"),v.getString("title"),v.getString("body"),v.getLong("updated"),if(v.isNull("folder"))null else v.getString("folder"),
                v.getBoolean("pinned"),v.getBoolean("favorite"),v.getBoolean("archived"),List(t.length()){t.getString(it)},readAttachments(v.getJSONArray("attachments")),
                if(v.isNull("viewed"))null else v.getLong("viewed"),if(v.isNull("art"))null else v.getInt("art"),v.getLong("created"),v.getBoolean("checklist"),
                if(v.isNull("commit"))null else v.getString("commit"),
                if(v.isNull("richVersion"))null else v.getInt("richVersion"),richRunsFromJson(v),
                if(v.isNull("legacyTextSource"))null else v.getString("legacyTextSource"))
        }
        val draft=Draft(original,o.getString("title"),o.getString("body"),str("folder"),list("newTags"),
            o.getBoolean("newFavorite"),o.getBoolean("newArchived"),o.getBoolean("needsAttachment"),o.getBoolean("newPinned"),
            o.getBoolean("checklist"),str("initialFolder"),list("tags"),o.getBoolean("favorite"),o.getBoolean("pinned"),
            readAttachments(o.getJSONArray("attachments")),if(o.isNull("art"))null else o.getInt("art"),savedId,o.getLong("created"),o.getLong("modified"),o.getBoolean("initialChecklist"),
            if(o.isNull("richVersion"))null else o.getInt("richVersion"),richRunsFromJson(o),str("initialRichBody"),
            if(o.has("initialRuns"))richRunsFromJson(o,"initialRuns")else original?.runs?:emptyList())
        require(draft.artIndex==null||draft.artIndex in 0..9)
        require((draft.richVersion==null&&draft.runs.isEmpty())||(draft.richVersion==1&&validRichRuns(draft.body,draft.runs)))
        require(validRichRuns(draft.initialRichBody?:draft.original?.body?:if(draft.initialChecklist)"- [ ] " else "",draft.initialRuns))
        if(original!=null) require((original.richVersion==null&&original.runs.isEmpty())||(original.richVersion==1&&validRichRuns(original.body,original.runs)))
        require(draft.attachments.all{it.uri.startsWith("content://")&&it.size>=0})
        return draft
    }
    fun write(d:Draft){
        require((d.richVersion==null&&d.runs.isEmpty())||(d.richVersion==1&&validRichRuns(d.body,d.runs)))
        require(validRichRuns(d.initialRichBody?:d.original?.body?:if(d.initialChecklist)"- [ ] " else "",d.initialRuns))
        fun attachments(items:List<NoteAttachment>)=JSONArray().apply{items.forEach{put(JSONObject().put("id",it.id).put("name",it.name).put("mime",it.mime).put("size",it.size).put("uri",it.uri))}}
        val original=d.original?.let {n->JSONObject().put("id",n.id).put("title",n.title).put("body",n.body).put("updated",n.updated)
            .put("folder",n.folderId?:JSONObject.NULL).put("pinned",n.pinned).put("favorite",n.favorite).put("archived",n.archived)
            .put("tags",JSONArray(n.tags)).put("attachments",attachments(n.attachments)).put("viewed",n.viewed?:JSONObject.NULL)
            .put("art",n.artIndex?:JSONObject.NULL).put("created",n.created).put("checklist",n.checklist).put("commit",n.committedDraftId?:JSONObject.NULL)
            .put("richVersion",n.richVersion?:JSONObject.NULL).put("runs",richRunsJson(n.runs))
            .apply{n.legacyTextSource?.let{put("legacyTextSource",it)}}}
        // Older editors must reject this checkpoint instead of dropping its styling.
        val o=JSONObject().put("version",2).put("draftId",d.draftId).put("original",original?:JSONObject.NULL)
            .put("title",d.title).put("body",d.body).put("folder",d.folderId?:JSONObject.NULL).put("initialFolder",d.initialFolderId?:JSONObject.NULL)
            .put("newTags",JSONArray(d.newTags)).put("newFavorite",d.newFavorite).put("newArchived",d.newArchived).put("newPinned",d.newPinned)
            .put("needsAttachment",d.needsAttachment).put("checklist",d.checklist).put("initialChecklist",d.initialChecklist).put("tags",JSONArray(d.tags))
            .put("favorite",d.favorite).put("pinned",d.pinned).put("attachments",attachments(d.attachments)).put("art",d.artIndex?:JSONObject.NULL)
            .put("created",d.created).put("modified",d.modified).put("richVersion",d.richVersion?:JSONObject.NULL)
            .put("runs",richRunsJson(d.runs)).put("initialRichBody",d.initialRichBody?:JSONObject.NULL).put("initialRuns",richRunsJson(d.initialRuns))
        val bytes=o.toString().toByteArray(Charsets.UTF_8)
        Files.createDirectories(path.parent)
        val tmp=Files.createTempFile(path.parent,".draft-",".tmp")
        try{
            FileChannel.open(tmp,WRITE).use{channel->val buffer=ByteBuffer.wrap(bytes);while(buffer.hasRemaining())channel.write(buffer);channel.force(true)}
            Files.move(tmp,path,REPLACE_EXISTING,ATOMIC_MOVE)
        }finally{Files.deleteIfExists(tmp)}
    }
    fun remove(id:String){val existing=load();if(existing?.draftId==id)Files.deleteIfExists(path)}
    fun discardUnreadable(){Files.deleteIfExists(path)}
}
