package com.grapsee.notes

import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.util.Base64
import java.util.UUID
import java.util.zip.CRC32
import java.util.zip.Inflater
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import org.json.JSONArray
import org.json.JSONObject

/** Limits only newly introduced ordinary-note decorations, never existing writing or attachments. */
object NoteStickerLimits {
    const val count = 64
    const val totalBytes = 8 * 1024 * 1024
    const val imageBytes = 512 * 1024
    const val dimension = 512
    const val minimumWidth = 0.05
    const val maximumHeight = 16.0
}

internal fun paperAssetSha256(bytes:ByteArray):String =
    MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { (it.toInt() and 255).toString(16).padStart(2,'0') }

/** Catalog art is actual immutable, portable, local RGBA8 PNG data. It is not
 * an attachment URI, numeric cover preset, cloud asset or Drawing object. */
data class NoteStickerArt(val catalogId:String,val title:String,val sha256:String,
    val data:String,val pixelWidth:Int,val pixelHeight:Int) {
    val byteCount:Int get()=if(data.isEmpty())0 else data.length/4*3-
        (if(data.endsWith("=="))2 else if(data.endsWith("="))1 else 0)
    val isValid:Boolean by lazy(LazyThreadSafetyMode.SYNCHRONIZED) {
        if(!catalogId.matches(Regex("[a-z0-9][a-z0-9:_-]{0,127}")) ||
            title.isBlank() || title.length>120 || title.any{it.isISOControl()} || !wellFormedStickerText(title) ||
            !sha256.matches(Regex("[0-9a-f]{64}")) ||
            pixelWidth !in 1..NoteStickerLimits.dimension || pixelHeight !in 1..NoteStickerLimits.dimension ||
            data.length>((NoteStickerLimits.imageBytes+2)/3)*4 || byteCount !in 45..NoteStickerLimits.imageBytes) return@lazy false
        val png=runCatching{Base64.getDecoder().decode(data)}.getOrNull()?:return@lazy false
        Base64.getEncoder().encodeToString(png)==data && png.size==byteCount &&
            paperAssetSha256(png)==sha256 && validPaperAlphaPng(png,pixelWidth,pixelHeight)
    }
    fun bytes():ByteArray {
        require(isValid)
        return Base64.getDecoder().decode(data)
    }
    companion object {
        fun fromPng(catalogId:String,title:String,png:ByteArray,width:Int,height:Int):NoteStickerArt {
            require(png.size<=NoteStickerLimits.imageBytes)
            return NoteStickerArt(catalogId,title,paperAssetSha256(png),Base64.getEncoder().encodeToString(png),width,height).also{require(it.isValid)}
        }
    }
}

internal fun wellFormedStickerText(text:String):Boolean {
    var i=0
    while(i<text.length){
        val c=text[i++]
        if(c.isHighSurrogate()){
            if(i>=text.length||!text[i++].isLowSurrogate())return false
        }else if(c.isLowSurrogate())return false
    }
    return true
}

/** Decode the actual bounded zlib stream, chunk CRCs and RGBA8 scanline
 * filters. Only the normalized noninterlaced PNG subset we generate from
 * supplied artwork is accepted; extra data, empty art and malformed streams fail closed. */
internal fun validPaperAlphaPng(bytes:ByteArray,width:Int,height:Int):Boolean {
    if(width !in 1..768 || height !in 1..768 || bytes.size !in 45..2*1024*1024 || bytes.size<45 || !bytes.copyOfRange(0,8).contentEquals(byteArrayOf(-119,80,78,71,13,10,26,10)))return false
    fun u8(i:Int)=bytes[i].toInt() and 255
    fun u32(i:Int)=(u8(i).toLong() shl 24) or (u8(i+1).toLong() shl 16) or (u8(i+2).toLong() shl 8) or u8(i+3).toLong()
    var offset=8;var first=true;var ended=false
    val compressed=ByteArrayOutputStream()
    while(offset<=bytes.size-12){
        val length=u32(offset)
        if(length>bytes.size-offset-12)return false
        val n=length.toInt();val type=u32(offset+4);val p=offset+8;val end=p+n
        if(CRC32().apply{update(bytes,offset+4,n+4)}.value!=u32(end))return false
        when(type){
            0x49484452L -> {
                if(!first || n!=13 || u32(p)!=width.toLong() || u32(p+4)!=height.toLong() ||
                    u8(p+8)!=8 || u8(p+9)!=6 || u8(p+10)!=0 || u8(p+11)!=0 || u8(p+12)!=0)return false
            }
            0x49444154L -> {if(first || n==0)return false;compressed.write(bytes,p,n)}
            0x49454e44L -> {if(first || n!=0 || compressed.size()==0 || end+4!=bytes.size)return false;ended=true}
            else -> return false
        }
        first=false;offset=end+4
        if(ended)break
    }
    if(!ended)return false
    val stride=width*4+1
    val decoded=ByteArray(stride*height+1)
    val inflater=Inflater()
    try{
        inflater.setInput(compressed.toByteArray())
        var size=0
        while(!inflater.finished() && size<decoded.size){
            val count=inflater.inflate(decoded,size,decoded.size-size)
            if(count==0 && !inflater.finished())return false
            size+=count
        }
        if(!inflater.finished() || inflater.remaining!=0 || size!=stride*height)return false
    }catch(_:java.util.zip.DataFormatException){return false}
    finally{inflater.end()}
    fun paeth(a:Int,b:Int,c:Int):Int {
        val p=a+b-c;val pa=abs(p-a);val pb=abs(p-b);val pc=abs(p-c)
        return if(pa<=pb&&pa<=pc)a else if(pb<=pc)b else c
    }
    var previous=IntArray(width);var nonzero=false
    for(y in 0 until height){
        val filter=decoded[y*stride].toInt() and 255
        if(filter !in 0..4)return false
        val row=IntArray(width)
        for(x in 0 until width){
            val left=if(x==0)0 else row[x-1];val above=previous[x];val diagonal=if(x==0)0 else previous[x-1]
            val predictor=when(filter){0->0;1->left;2->above;3->(left+above)/2;else->paeth(left,above,diagonal)}
            row[x]=((decoded[y*stride+4+x*4].toInt() and 255)+predictor) and 255
            nonzero=nonzero||row[x]>0
        }
        previous=row
    }
    return nonzero
}

/** Position relative to the actual writing body's width. A contained sticker
 * region follows the written text, before attachments; it grows with the
 * rotated content instead of intercepting text/caret. Rotation is clockwise. */
data class NoteStickerPlacement(val id:String,val art:NoteStickerArt,
    val centerX:Double,val centerY:Double,val width:Double,val rotationDegrees:Double) {
    val height:Double get()=width*art.pixelHeight/art.pixelWidth
    private val radians get()=rotationDegrees*Math.PI/180
    val halfExtentX:Double get()=(width*abs(cos(radians))+height*abs(sin(radians)))/2
    val halfExtentY:Double get()=(width*abs(sin(radians))+height*abs(cos(radians)))/2
    val bottom:Double get()=centerY+halfExtentY
    val isValid:Boolean get()=runCatching{UUID.fromString(id).toString()==id}.getOrDefault(false) &&
        art.isValid && listOf(centerX,centerY,width,rotationDegrees).all{it.isFinite()} &&
        width in NoteStickerLimits.minimumWidth..1.0 && rotationDegrees>=-180 && rotationDegrees<180 &&
        centerX-halfExtentX>=-1e-9 && centerX+halfExtentX<=1+1e-9 &&
        centerY-halfExtentY>=-1e-9 && bottom<=NoteStickerLimits.maximumHeight+1e-9

    /** Nothing is changed until the caller accepts a complete actual gesture.
     * Constrain transformed bounds, not merely the unrotated rectangle. */
    fun moved(centerX:Double,centerY:Double,width:Double,rotationDegrees:Double):NoteStickerPlacement? {
        if(!art.isValid || !listOf(centerX,centerY,width,rotationDegrees).all{it.isFinite()})return null
        val rotation=((rotationDegrees%360+540)%360)-180
        val r=rotation*Math.PI/180;val ratio=art.pixelHeight.toDouble()/art.pixelWidth
        val xSpan=abs(cos(r))+ratio*abs(sin(r));val ySpan=abs(sin(r))+ratio*abs(cos(r))
        val maxWidth=min(1.0,min(1.0/xSpan,NoteStickerLimits.maximumHeight/ySpan))
        if(maxWidth<NoteStickerLimits.minimumWidth)return null
        val boundedWidth=width.coerceIn(NoteStickerLimits.minimumWidth,maxWidth)
        val hx=min(0.5,boundedWidth*xSpan/2);val hy=min(NoteStickerLimits.maximumHeight/2,boundedWidth*ySpan/2)
        return copy(centerX=centerX.coerceIn(hx,1-hx),centerY=centerY.coerceIn(hy,NoteStickerLimits.maximumHeight-hy),
            width=boundedWidth,rotationDegrees=rotation).takeIf{it.isValid}
    }
}

fun validNoteStickers(stickers:List<NoteStickerPlacement>):Boolean =
    stickers.size<=NoteStickerLimits.count && stickers.map{it.id}.distinct().size==stickers.size &&
        stickers.all{it.isValid} && stickers.sumOf{it.art.byteCount.toLong()}<=NoteStickerLimits.totalBytes

enum class NoteStickerAddProblem { INVALID_ART, LIMIT, NO_ROOM }

/** Prefer a normal-sized append, then genuinely free AABB locations at
 * deterministic progressively smaller initial sizes. Existing stickers never
 * move. A user's later explicit move may intentionally overlap. */
private fun freeStickerPlacement(items:List<NoteStickerPlacement>,art:NoteStickerArt):NoteStickerPlacement? {
    val gap=0.02
    val id=UUID.randomUUID().toString()
    fun free(p:NoteStickerPlacement):Boolean=items.none{old->
        abs(p.centerX-old.centerX)<p.halfExtentX+old.halfExtentX+gap-1e-9 &&
        abs(p.centerY-old.centerY)<p.halfExtentY+old.halfExtentY+gap-1e-9
    }
    for(size in listOf(0.25,0.20,0.15,0.10,NoteStickerLimits.minimumWidth)){
        val seed=NoteStickerPlacement(id,art,0.5,0.5,size,0.0).moved(0.5,0.5,size,0.0)?:continue
        val hx=seed.halfExtentX;val hy=seed.halfExtentY
        val bottom=items.maxOfOrNull{it.bottom}?:0.0
        val preferredY=bottom+gap+hy
        if(preferredY+hy<=NoteStickerLimits.maximumHeight+1e-9){
            seed.copy(centerX=0.5,centerY=preferredY).takeIf{it.isValid&&free(it)}?.let{return it}
        }
        val xs=(listOf(hx,1-hx)+items.flatMap{listOf(it.centerX+it.halfExtentX+gap+hx,it.centerX-it.halfExtentX-gap-hx)})
            .filter{it>=hx-1e-9&&it<=1-hx+1e-9}.sorted().distinct()
        val ys=(listOf(hy,NoteStickerLimits.maximumHeight-hy)+items.flatMap{listOf(it.bottom+gap+hy,it.centerY-it.halfExtentY-gap-hy)})
            .filter{it>=hy-1e-9&&it<=NoteStickerLimits.maximumHeight-hy+1e-9}.sorted().distinct()
        for(y in ys)for(x in xs)seed.copy(centerX=x,centerY=y).takeIf{it.isValid&&free(it)}?.let{return it}
    }
    return null
}
fun Draft.stickerAddProblem(art:NoteStickerArt):NoteStickerAddProblem?=when{
    !art.isValid||!validNoteStickers(stickers)->NoteStickerAddProblem.INVALID_ART
    stickers.size>=NoteStickerLimits.count||stickers.sumOf{it.art.byteCount.toLong()}+art.byteCount>NoteStickerLimits.totalBytes->NoteStickerAddProblem.LIMIT
    freeStickerPlacement(stickers,art)==null->NoteStickerAddProblem.NO_ROOM
    else->null
}
fun Draft.addSticker(art:NoteStickerArt):Draft? {
    if(!art.isValid || !validNoteStickers(stickers) || stickers.size>=NoteStickerLimits.count ||
        stickers.sumOf{it.art.byteCount.toLong()}+art.byteCount>NoteStickerLimits.totalBytes)return null
    val next=freeStickerPlacement(stickers,art)?:return null
    val items=stickers+next
    return copy(stickers=items).takeIf{validNoteStickers(items)}
}
/** Exact captured placement CAS: stale drag/menu results cannot modify a new placement. */
fun Draft.replaceSticker(expected:NoteStickerPlacement,next:NoteStickerPlacement):Draft? {
    if(expected.id!=next.id || expected.art!=next.art || stickers.singleOrNull{it.id==expected.id}!=expected || !next.isValid)return null
    val items=stickers.map{if(it.id==expected.id)next else it}
    return copy(stickers=items).takeIf{validNoteStickers(items)}
}
fun Draft.removeSticker(expected:NoteStickerPlacement):Draft? {
    if(stickers.singleOrNull{it.id==expected.id}!=expected)return null
    val items=stickers.filterNot{it.id==expected.id}
    return copy(stickers=items).takeIf{validNoteStickers(items)}
}

/** Notebook v11 uses one content-addressed PNG table across live notes,
 * deleted notes and revisions. Draft/media checkpoints remain self-contained
 * inline at their existing v9, independently recoverable. */
internal data class StickerPayload(val data:String,val width:Int,val height:Int)

private fun exactStickerPayload(digest:String,payload:StickerPayload):Boolean {
    if(!digest.matches(Regex("[0-9a-f]{64}")) || payload.width !in 1..NoteStickerLimits.dimension ||
       payload.height !in 1..NoteStickerLimits.dimension || payload.data.isEmpty() ||
       payload.data.length>((NoteStickerLimits.imageBytes+2)/3)*4)return false
    val bytes=runCatching{Base64.getDecoder().decode(payload.data)}.getOrNull()?:return false
    return bytes.size in 45..NoteStickerLimits.imageBytes&&Base64.getEncoder().encodeToString(bytes)==payload.data&&
        paperAssetSha256(bytes)==digest&&validPaperAlphaPng(bytes,payload.width,payload.height)
}
internal class NotebookStickerAssets private constructor(private val payloads:Map<String,StickerPayload>){
    private val referenced=mutableSetOf<String>()
    private data class ArtIdentity(val catalogId:String,val title:String,val sha:String,val width:Int,val height:Int)
    private val artCache=mutableMapOf<ArtIdentity,NoteStickerArt>()

    fun resolve(catalogId:String,title:String,digest:String,width:Int,height:Int):NoteStickerArt {
        val payload=payloads[digest]?:throw InvalidNotebook()
        if(payload.width!=width||payload.height!=height)throw InvalidNotebook()
        val key=ArtIdentity(catalogId,title,digest,width,height)
        val art=artCache.getOrPut(key){
            NoteStickerArt(catalogId,title,digest,payload.data,width,height).also{if(!it.isValid)throw InvalidNotebook()}
        }
        referenced.add(digest)
        return art
    }
    fun requireAllReferenced(){if(referenced!=payloads.keys)throw InvalidNotebook()}

    companion object {
        fun read(root:JSONObject,allow:Boolean):NotebookStickerAssets {
            if(!root.has("stickerAssets"))return NotebookStickerAssets(emptyMap())
            if(!allow)throw InvalidNotebook()
            val table=root.get("stickerAssets") as? JSONObject?:throw InvalidNotebook()
            if(table.length()==0)throw InvalidNotebook()
            val payloads=linkedMapOf<String,StickerPayload>()
            for(digest in table.keys().asSequence()){
                val row=table.get(digest) as? JSONObject?:throw InvalidNotebook()
                if(row.keys().asSequence().toSet()!=setOf("data","pixelWidth","pixelHeight"))throw InvalidNotebook()
                val payload=StickerPayload(row.get("data") as? String?:throw InvalidNotebook(),
                    row.get("pixelWidth") as? Int?:throw InvalidNotebook(),row.get("pixelHeight") as? Int?:throw InvalidNotebook())
                if(!exactStickerPayload(digest,payload))throw InvalidNotebook()
                payloads[digest]=payload
            }
            return NotebookStickerAssets(payloads)
        }
        fun encode(notes:List<Note>):JSONObject {
            val table=JSONObject()
            val seen=linkedMapOf<String,StickerPayload>()
            for(note in notes){
                require(validNoteStickers(note.stickers))
                for(p in note.stickers){
                    val art=p.art
                    val payload=StickerPayload(art.data,art.pixelWidth,art.pixelHeight)
                    val prior=seen.putIfAbsent(art.sha256,payload)
                    require(prior==null||prior==payload){"Conflicting immutable sticker payload"}
                    if(prior==null)table.put(art.sha256,JSONObject().put("data",payload.data)
                        .put("pixelWidth",payload.width).put("pixelHeight",payload.height))
                }
            }
            return table
        }
    }
}
internal fun noteStickersJson(stickers:List<NoteStickerPlacement>,referencesOnly:Boolean=false):JSONArray {
    require(validNoteStickers(stickers))
    return JSONArray().apply{stickers.forEach{p->put(JSONObject().put("id",p.id)
        .put("art",JSONObject().put("catalogId",p.art.catalogId).put("title",p.art.title).put("sha256",p.art.sha256)
            .put("pixelWidth",p.art.pixelWidth).put("pixelHeight",p.art.pixelHeight)
            .apply{if(!referencesOnly)put("data",p.art.data)})
        .put("centerX",p.centerX).put("centerY",p.centerY).put("width",p.width).put("rotationDegrees",p.rotationDegrees))}}
}
internal fun readNoteStickers(parent:JSONObject,allow:Boolean,assets:NotebookStickerAssets?=null):List<NoteStickerPlacement> {
    if(!parent.has("stickerPlacements"))return emptyList()
    if(!allow)throw InvalidNotebook()
    val items=parent.get("stickerPlacements") as? JSONArray?:throw InvalidNotebook()
    if(items.length() !in 1..NoteStickerLimits.count)throw InvalidNotebook()
    fun text(o:JSONObject,key:String)=o.get(key) as? String?:throw InvalidNotebook()
    fun integer(o:JSONObject,key:String)=o.get(key) as? Int?:throw InvalidNotebook()
    fun number(o:JSONObject,key:String)=(o.get(key) as? Number)?.toDouble()?:throw InvalidNotebook()
    val result=List(items.length()){i->
        val p=items.get(i) as? JSONObject?:throw InvalidNotebook()
        if(p.keys().asSequence().toSet()!=setOf("id","art","centerX","centerY","width","rotationDegrees"))throw InvalidNotebook()
        val a=p.get("art") as? JSONObject?:throw InvalidNotebook()
        val artFields=setOf("catalogId","title","sha256","pixelWidth","pixelHeight")
        if(a.keys().asSequence().toSet()!=(if(assets==null)artFields+"data" else artFields))throw InvalidNotebook()
        val catalogId=text(a,"catalogId");val title=text(a,"title");val digest=text(a,"sha256")
        val width=integer(a,"pixelWidth");val height=integer(a,"pixelHeight")
        val art=assets?.resolve(catalogId,title,digest,width,height)?:NoteStickerArt(catalogId,title,digest,text(a,"data"),width,height)
        NoteStickerPlacement(text(p,"id"),art,number(p,"centerX"),number(p,"centerY"),number(p,"width"),number(p,"rotationDegrees"))
    }
    if(!validNoteStickers(result))throw InvalidNotebook()
    return result
}


/** A real sticker-only history entry changes no writer or other draft state.
 * Inserting through an actual slash command may also change the body; such
 * combined history must retain the existing text focus-restoration path. */
internal fun isStickerOnlyHistoryTransition(before:Draft,after:Draft):Boolean=
    before.stickers!=after.stickers&&before.copy(stickers=after.stickers,modified=after.modified)==after
