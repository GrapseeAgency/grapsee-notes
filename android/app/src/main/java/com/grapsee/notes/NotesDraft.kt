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
    val modified:Long=original?.updated?:created,val initialChecklist:Boolean=checklist) {
    private val initialBody get()=original?.body ?: if(initialChecklist) "- [ ] " else ""
    val changed get() = title!=original?.title.orEmpty() || body!=initialBody || folderId!=initialFolderId ||
        tags!=(original?.tags?:newTags)||favorite!=(original?.favorite?:newFavorite)||pinned!=(original?.pinned?:newPinned)||
        attachments!=(original?.attachments?:emptyList<NoteAttachment>())||artIndex!=original?.artIndex||checklist!=initialChecklist
    val valid get() = title.isNotBlank()||attachments.isNotEmpty()||body.lineSequence().any{
        if(checklistTask(it)!=null)checklistTask(it)!!.text.isNotBlank() else it.isNotBlank()
    }
}
data class DraftTask(val checked:Boolean,val text:String)
private val taskPattern=Regex("""^(\s*(?:[-*+] |\d+[.)] )\[)([ xX])(\]\s*)(.*)$""")
fun checklistTask(line:String):DraftTask?=taskPattern.matchEntire(line.trimEnd('\r'))?.let{DraftTask(it.groupValues[2]!=" ",it.groupValues[4])}
fun draftChecklistLines(body:String):List<Pair<Int,DraftTask>> = body.split('\n').mapIndexedNotNull {i,line->checklistTask(line)?.let{i to it}}
fun draftChecklistIntro(body:String):String=body.split('\n').filter{checklistTask(it)==null}.joinToString("\n").trimEnd('\n')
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
data class FormattedDraft(val body:String,val selectionStart:Int,val selectionEnd:Int)
internal fun formatDraftSelection(body:String,start:Int,end:Int,kind:String):FormattedDraft? {
    val a=minOf(start,end).coerceIn(0,body.length);val b=maxOf(start,end).coerceIn(a,body.length)
    val delimiters=when(kind.lowercase()){
        "bold","b"->"**" to "**";"italic","i"->"*" to "*";"underline","u"->"<u>" to "</u>"
        "strike","strikethrough"->"~~" to "~~";"code"->96.toChar().toString().let{it to it};else->null
    }
    if(delimiters!=null){
        val (left,right)=delimiters
        if(a>=left.length && b+right.length<=body.length && body.substring(a-left.length,a)==left && body.substring(b,b+right.length)==right){
            return FormattedDraft(body.substring(0,a-left.length)+body.substring(a,b)+body.substring(b+right.length),a-left.length,b-left.length)
        }
        val next=body.substring(0,a)+left+body.substring(a,b)+right+body.substring(b)
        return FormattedDraft(next,a+left.length,b+left.length)
    }
    val type=kind.lowercase()
    val prefix=when(type){
        "heading","h"->"## ";"bullet","list"->"- ";"numbered","number"->"1. ";"checklist","check"->"- [ ] ";"quote"->"> ";else->return null
    }
    val marker=when(type){
        "heading","h"->Regex("^#{1,6} +")
        "bullet","list"->Regex("^[-*+] +(?!\\[[ xX]\\])")
        "numbered","number"->Regex("^\\d+[.)] +")
        "checklist","check"->Regex("^[-*+] +\\[[ xX]\\] +")
        else->Regex("^> +")
    }
    val lineStart=body.lastIndexOf('\n',a-1)+1
    val lineEnd=body.indexOf('\n',b).let{if(it<0)body.length else it}
    val lines=body.substring(lineStart,lineEnd).split('\n')
    val remove=lines.all{marker.containsMatchIn(it)}
    val anyList=Regex("^(?:[-*+] +\\[[ xX]\\] +|[-*+] +|\\d+[.)] +)")
    val replacement=lines.mapIndexed{i,line->
        if(remove)line.replaceFirst(marker,"")
        else {
            val clean=if(type in listOf("bullet","list","numbered","number","checklist","check"))line.replaceFirst(anyList,"")else line.replaceFirst(marker,"")
            if(type=="numbered"||type=="number")(i+1).toString()+". "+clean else prefix+clean
        }
    }.joinToString("\n")
    val next=body.substring(0,lineStart)+replacement+body.substring(lineEnd)
    return FormattedDraft(next,lineStart,lineStart+replacement.length)
}

/** Explicit Save Draft checkpoint, private and atomic. Original Note retains
 * conflict comparison, and draftId makes final commit idempotent. */
internal class DraftFileStore(private val path:Path){
    fun load():Draft?{
        if(Files.isSymbolicLink(path))throw InvalidNotebook()
        val bytes=try{Files.readAllBytes(path)}catch(_:NoSuchFileException){return null}
        val o=JSONObject(bytes.toString(Charsets.UTF_8))
        require(o.getInt("version")==1)
        val savedId=o.getString("draftId")
        require(UUID.fromString(savedId).toString()==savedId)
        fun str(name:String):String?=if(o.isNull(name))null else o.getString(name)
        fun list(name:String)=o.getJSONArray(name).let{a->List(a.length()){a.getString(it)}}
        fun readAttachments(a:JSONArray)=List(a.length()){i->a.getJSONObject(i).let{NoteAttachment(it.getString("id"),it.getString("name"),it.getString("mime"),it.getLong("size"),it.getString("uri"))}}
        val original=if(o.isNull("original"))null else o.getJSONObject("original").let{v->
            val t=v.getJSONArray("tags")
            Note(v.getString("id"),v.getString("title"),v.getString("body"),v.getLong("updated"),if(v.isNull("folder"))null else v.getString("folder"),
                v.getBoolean("pinned"),v.getBoolean("favorite"),v.getBoolean("archived"),List(t.length()){t.getString(it)},readAttachments(v.getJSONArray("attachments")),
                if(v.isNull("viewed"))null else v.getLong("viewed"),if(v.isNull("art"))null else v.getInt("art"),v.getLong("created"),v.getBoolean("checklist"),
                if(v.isNull("commit"))null else v.getString("commit"))
        }
        val draft=Draft(original,o.getString("title"),o.getString("body"),str("folder"),list("newTags"),
            o.getBoolean("newFavorite"),o.getBoolean("newArchived"),o.getBoolean("needsAttachment"),o.getBoolean("newPinned"),
            o.getBoolean("checklist"),str("initialFolder"),list("tags"),o.getBoolean("favorite"),o.getBoolean("pinned"),
            readAttachments(o.getJSONArray("attachments")),if(o.isNull("art"))null else o.getInt("art"),savedId,o.getLong("created"),o.getLong("modified"),o.getBoolean("initialChecklist"))
        require(draft.artIndex==null||draft.artIndex in 0..9)
        require(draft.attachments.all{it.uri.startsWith("content://")&&it.size>=0})
        return draft
    }
    fun write(d:Draft){
        fun attachments(items:List<NoteAttachment>)=JSONArray().apply{items.forEach{put(JSONObject().put("id",it.id).put("name",it.name).put("mime",it.mime).put("size",it.size).put("uri",it.uri))}}
        val original=d.original?.let {n->JSONObject().put("id",n.id).put("title",n.title).put("body",n.body).put("updated",n.updated)
            .put("folder",n.folderId?:JSONObject.NULL).put("pinned",n.pinned).put("favorite",n.favorite).put("archived",n.archived)
            .put("tags",JSONArray(n.tags)).put("attachments",attachments(n.attachments)).put("viewed",n.viewed?:JSONObject.NULL)
            .put("art",n.artIndex?:JSONObject.NULL).put("created",n.created).put("checklist",n.checklist).put("commit",n.committedDraftId?:JSONObject.NULL)}
        val o=JSONObject().put("version",1).put("draftId",d.draftId).put("original",original?:JSONObject.NULL)
            .put("title",d.title).put("body",d.body).put("folder",d.folderId?:JSONObject.NULL).put("initialFolder",d.initialFolderId?:JSONObject.NULL)
            .put("newTags",JSONArray(d.newTags)).put("newFavorite",d.newFavorite).put("newArchived",d.newArchived).put("newPinned",d.newPinned)
            .put("needsAttachment",d.needsAttachment).put("checklist",d.checklist).put("initialChecklist",d.initialChecklist).put("tags",JSONArray(d.tags))
            .put("favorite",d.favorite).put("pinned",d.pinned).put("attachments",attachments(d.attachments)).put("art",d.artIndex?:JSONObject.NULL)
            .put("created",d.created).put("modified",d.modified)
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
