package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.util.Base64
import java.util.UUID
import java.security.MessageDigest
import java.util.zip.CRC32
import org.json.JSONArray
import org.json.JSONObject

/** String-backed immutable payloads mean data-class comparison is by content,
 * drafts and their undo snapshots share bytes, and deleting a pack never drops
 * an existing placement. Only a SHA reference is written at the note site. */
class PaperVisualBlob private constructor(val sha:String,val encoded:String){
    fun bytes():ByteArray=Base64.getDecoder().decode(encoded)
    override fun equals(other:Any?)=other is PaperVisualBlob&&sha==other.sha&&encoded==other.encoded
    override fun hashCode()=sha.hashCode()
    companion object{
        private fun digest(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it)}
        fun of(bytes:ByteArray):PaperVisualBlob {require(bytes.size in 1..10*1024*1024);return PaperVisualBlob(digest(bytes),Base64.getEncoder().encodeToString(bytes))}
        internal fun read(key:String,value:String):PaperVisualBlob{require(key.matches(Regex("[0-9a-f]{64}"))&&value.length in 4..13_981_016)
            val b=Base64.getDecoder().decode(value);val exact=of(b);require(exact.sha==key&&exact.encoded==value);return exact}
    }
}
data class PaperVisualRef(val source:PaperVisualBlob,val display:PaperVisualBlob,val sourceType:String,val sourceWidth:Int,val sourceHeight:Int,
    val displayWidth:Int,val displayHeight:Int,val frameCount:Int,val alt:String,val sourceAssetId:String?=null) {
    internal fun checked():PaperVisualRef{require(alt.length<=240&&alt.none{it.isISOControl()}&&(sourceAssetId==null||sourceAssetId.matches(Regex("[A-Za-z0-9_.:-]{1,180}"))))
        require(sourceType in setOf("png","jpeg","webp","gif","svg")&&sourceWidth in 1..8192&&sourceHeight in 1..8192&&sourceWidth.toLong()*sourceHeight<=16_777_216)
        require(displayWidth in 1..minOf(1600,sourceWidth)&&displayHeight in 1..minOf(1600,sourceHeight)&&frameCount in 1..120&&(sourceType=="gif"||frameCount==1))
        return this}
    internal fun encode()=JSONObject().put("sourceSha256",source.sha).put("displaySha256",display.sha).put("sourceType",sourceType)
        .put("sourceWidth",sourceWidth).put("sourceHeight",sourceHeight).put("displayWidth",displayWidth).put("displayHeight",displayHeight)
        .put("frameCount",frameCount).put("alt",alt).apply{sourceAssetId?.let{put("sourceAssetId",it)}}
}
data class PaperInlineVisual(val id:String,val anchorKind:String,val anchorId:String?,val visual:PaperVisualRef){
    internal fun checked(){fun uuid(s:String)=runCatching{UUID.fromString(s).toString()==s}.getOrDefault(false)
        require(uuid(id)&&when(anchorKind){"end"->anchorId==null;"group","field"->anchorId!=null&&uuid(anchorId);else->false});visual.checked()}
}
data class PaperDocumentVisuals(val inline:List<PaperInlineVisual> = emptyList(),val cover:PaperVisualRef?=null,val paper:PaperVisualRef?=null){
    val empty get()=inline.isEmpty()&&cover==null&&paper==null
    internal fun refs()=listOfNotNull(cover,paper)+inline.map{it.visual}
    internal fun checked(){require(inline.size<=64&&inline.distinctBy{it.id}.size==inline.size);inline.forEach{it.checked()};cover?.checked();paper?.checked()}
    internal fun writeTo(row:JSONObject){checked();cover?.let{row.put("coverVisual",it.encode())};paper?.let{row.put("paperVisual",it.encode())}
        if(inline.isNotEmpty())row.put("inlineVisuals",JSONArray().apply{inline.forEach{p->put(JSONObject().put("id",p.id).put("anchorKind",p.anchorKind)
            .apply{p.anchorId?.let{put("anchorId",it)}}.put("visual",p.visual.encode()))}})}
}
private val visualKeys=setOf("sourceSha256","displaySha256","sourceType","sourceWidth","sourceHeight","displayWidth","displayHeight","frameCount","alt")
private fun JSONObject.st(k:String)=get(k) as? String?:throw InvalidNotebook()
private fun JSONObject.num(k:String)=get(k) as? Int?:throw InvalidNotebook()
internal class PaperVisualTable(root:JSONObject,private val allowed:Boolean){
    private val blobs=HashMap<String,PaperVisualBlob>();private val used=HashSet<String>()
    private val displayChecked=HashMap<String,Pair<Int,Int>>()
    private val sourceChecked=HashMap<Pair<String,String>,Triple<Int,Int,Int>>()
    init {if(root.has("visualAssets")){
        require(allowed);val table=root.get("visualAssets") as? JSONObject?:throw InvalidNotebook();require(table.length()>0)
        var budget=0L;for(k in table.keys()){val s=table.st(k);budget+=s.length;require(budget<=64L*1024*1024);blobs[k]=PaperVisualBlob.read(k,s)}
    }}
    private fun ref(o:JSONObject):PaperVisualRef{
        val keys=o.keys().asSequence().toSet();require(keys==visualKeys||keys==visualKeys+"sourceAssetId")
        fun blob(k:String):PaperVisualBlob{val h=o.st(k);val v=blobs[h]?:throw InvalidNotebook();used+=h;return v}
        val r=PaperVisualRef(blob("sourceSha256"),blob("displaySha256"),o.st("sourceType"),o.num("sourceWidth"),o.num("sourceHeight"),o.num("displayWidth"),o.num("displayHeight"),o.num("frameCount"),o.st("alt"),if(o.has("sourceAssetId"))o.st("sourceAssetId")else null).checked()
        val dp=displayChecked.getOrPut(r.display.sha){val b=r.display.bytes();require(b.size<=4*1024*1024)
            val p=paperPngSize(b);require(p.first in 1..1600&&p.second in 1..1600);p}
        require(dp==r.displayWidth to r.displayHeight)
        val sc=sourceChecked.getOrPut(r.source.sha to r.sourceType){paperVisualSourceSize(r.source.bytes(),r.sourceType)}
        require(sc==Triple(r.sourceWidth,r.sourceHeight,r.frameCount));return r
    }
    fun read(row:JSONObject):PaperDocumentVisuals{
        if(listOf("inlineVisuals","coverVisual","paperVisual").none(row::has))return PaperDocumentVisuals()
        require(allowed)
        fun optional(k:String)=if(row.has(k))ref(row.get(k) as? JSONObject?:throw InvalidNotebook())else null
        val inline=if(!row.has("inlineVisuals"))emptyList()else {val a=row.get("inlineVisuals") as? JSONArray?:throw InvalidNotebook();require(a.length() in 1..64)
            List(a.length()){n->val o=a.get(n) as? JSONObject?:throw InvalidNotebook();val keys=o.keys().asSequence().toSet();val base=setOf("id","anchorKind","visual")
                require(keys==base||keys==base+"anchorId");PaperInlineVisual(o.st("id"),o.st("anchorKind"),if(o.has("anchorId"))o.st("anchorId")else null,ref(o.get("visual")as? JSONObject?:throw InvalidNotebook()))}}
        return PaperDocumentVisuals(inline,optional("coverVisual"),optional("paperVisual")).also{it.checked()}
    }
    fun finish(){require(used==blobs.keys)}
    companion object{
        fun encode(items:List<PaperDocumentVisuals>):JSONObject {val b=linkedMapOf<String,PaperVisualBlob>();var budget=0L
            for(d in items){d.checked();for(r in d.refs())for(v in listOf(r.source,r.display)){val old=b.put(v.sha,v);require(old==null||old==v);if(old==null){budget+=v.encoded.length;require(budget<=64L*1024*1024)}}}
            return JSONObject().apply{b.forEach{(key,value)->put(key,value.encoded)}}}
    }
}
