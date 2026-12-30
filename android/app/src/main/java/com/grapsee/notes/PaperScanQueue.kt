package com.grapsee.notes

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID

/** Durable private working source list, separate from the committed notebook.
 * Only the current scanner ticket may resume this queue. */
internal data class PaperScanQueue(
    val draftId:String,val token:String,val pages:List<String> = emptyList(),val edits:List<String> = emptyList(),
    val current:Int=0,val review:Boolean=false,val replacing:Int?=null,
    val prepared:List<Pair<String,String>> = emptyList()
){
    fun valid():Boolean{
        fun uuid(value:String)=runCatching{UUID.fromString(value).toString()==value}.getOrDefault(false)
        fun validEdit(value:String):Boolean=runCatching{val f=value.split(',');require(f.size==6&&f[0].toInt() in setOf(0,90,180,270)&&f[1].toInt() in 0..3)
            val coords=f.drop(2).map{it.toFloat()};require(coords.all{it.isFinite()&&it in 0f..1f}&&coords[0]<coords[2]&&coords[1]<coords[3]);true}.getOrDefault(false)
        return uuid(draftId)&&uuid(token)&&pages.size<=30&&pages.all(::uuid)&&pages.distinct().size==pages.size&&
            edits.size==pages.size&&edits.all{it.length<120&&validEdit(it)}&&current in 0..maxOf(0,pages.lastIndex)&&
            (replacing==null||replacing in pages.indices)&&prepared.size<=30&&prepared.all{uuid(it.first)&&it.second.startsWith("content://")}&&prepared.map{it.first}.distinct().size==prepared.size
    }
    fun committedIn(draft:Draft):Boolean=prepared.isNotEmpty()&&draft.draftId==draftId&&prepared.all{(id,uri)->draft.attachments.any{it.id==id&&it.uri==uri}}
}
/** A private checkpoint is one immutable compare-and-swap value. A
 * delayed writer must never replace a newer captured page or another draft's
 * ticket. The file-store seam exercises the genuine atomic IO in host tests. */
internal class PaperScanQueueChanged:IOException("Scan recovery changed. The original pages are kept.")
internal class PaperScanQueueFileStore(private val directory:File,private val ownsPreparedUri:(String)->Boolean){
    companion object{private val lock=Any()}
    private fun file(token:String):File{
        require(UUID.fromString(token).toString()==token)
        require(!Files.isSymbolicLink(directory.toPath()))
        directory.mkdirs();require(directory.isDirectory)
        return File(directory,"$token.json")
    }
    private fun validate(queue:PaperScanQueue){require(queue.valid()&&queue.prepared.all{(_,uri)->ownsPreparedUri(uri)})}
    fun load(token:String):PaperScanQueue?=synchronized(lock){
        val bytes=readLocalRegularFile(file(token).toPath(),64*1024)?:return@synchronized null
        decodeQueue(token,bytes)
    }
    private fun decodeQueue(token:String,bytes:ByteArray):PaperScanQueue{
        val j=strictLocalJsonObject(bytes);require(j.get("version")==1)
        fun string(key:String)=j.get(key) as? String?:throw InvalidNotebook()
        fun list(key:String)=j.getJSONArray(key).let{a->List(a.length()){a.get(it) as? String?:throw InvalidNotebook()}}
        val prepared=if(j.has("prepared"))j.get("prepared") as? JSONArray?:throw InvalidNotebook()else JSONArray()
        return PaperScanQueue(string("draft"),string("token"),list("pages"),list("edits"),j.get("current") as? Int?:throw InvalidNotebook(),
            j.get("review") as? Boolean?:throw InvalidNotebook(),
            if(j.isNull("replacing"))null else j.get("replacing") as? Int?:throw InvalidNotebook(),
            List(prepared.length()){i->prepared.getJSONArray(i).let{a->
                require(a.length()==2);(a.get(0) as? String?:throw InvalidNotebook()) to (a.get(1) as? String?:throw InvalidNotebook())
            }}).also{require(it.token==token);validate(it)}
    }
    fun saveExpected(expected:PaperScanQueue?,queue:PaperScanQueue,clearPrepared:Boolean=false)=synchronized(lock){
        validate(queue);val target=file(queue.token)
        if(expected!=null&&(expected.token!=queue.token||expected.draftId!=queue.draftId))throw PaperScanQueueChanged()
        val actual=load(queue.token)
        if(actual!=expected)throw PaperScanQueueChanged()
        if(actual?.prepared?.isNotEmpty()==true&&queue.prepared.isEmpty()&&!clearPrepared)throw PaperScanQueueChanged()
        if(actual==queue)return@synchronized
        val json=JSONObject().put("version",1).put("draft",queue.draftId).put("token",queue.token).put("pages",JSONArray(queue.pages))
            .put("edits",JSONArray(queue.edits)).put("current",queue.current).put("review",queue.review).put("replacing",queue.replacing?:JSONObject.NULL)
            .put("prepared",JSONArray().apply{queue.prepared.forEach{(id,uri)->put(JSONArray().put(id).put(uri))}})
        val bytes=strictLocalJsonBytes(json)
        require(bytes.size<=64*1024&&decodeQueue(queue.token,bytes)==queue)
        val temp=File(target.parentFile,queue.token+"."+UUID.randomUUID()+".tmp")
        try{FileOutputStream(temp).use{it.write(bytes);it.fd.sync()};Files.move(temp.toPath(),target.toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING)}
        finally{temp.delete()}
    }
    /** Only the exact current checkpoint may be removed. Remove the marker
     * before its owned working files so an interrupted cleanup cannot leave
     * a supposedly recoverable checkpoint pointing at deleted originals. */
    fun removeExpected(queue:PaperScanQueue)=synchronized(lock){
        validate(queue);val marker=file(queue.token);val parent=requireNotNull(marker.parentFile)
        if(load(queue.token)!=queue)throw PaperScanQueueChanged()
        if(!marker.delete())throw IOException("Could not close scan recovery.")
        queue.pages.forEach{id->val f=File(parent,"$id.jpg");runCatching{if(!Files.isSymbolicLink(f.toPath())&&f.canonicalFile.parentFile==parent.canonicalFile)f.delete()}}
    }
}
internal object PaperScanQueueStore{
    private fun store(context:Context)=PaperScanQueueFileStore(File(context.filesDir,"editor-media/paper-scans")){uri->
        val parsed=android.net.Uri.parse(uri)
        parsed.authority==context.packageName+".editorfiles"&&parsed.pathSegments.firstOrNull()=="editor_media"&&parsed.lastPathSegment.orEmpty().matches(Regex("[0-9a-f-]{36}\\.pdf"))
    }
    fun load(context:Context,token:String)=store(context).load(token)
    fun saveExpected(context:Context,expected:PaperScanQueue?,queue:PaperScanQueue,clearPrepared:Boolean=false)=store(context).saveExpected(expected,queue,clearPrepared)
    fun remove(context:Context,queue:PaperScanQueue)=store(context).removeExpected(queue)
}
