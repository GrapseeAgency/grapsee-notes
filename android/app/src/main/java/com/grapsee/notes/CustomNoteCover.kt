package com.grapsee.notes

import java.util.Base64
import java.util.zip.CRC32
import org.json.JSONObject

/** Private, immutable, normalized raster bytes. Covers are not attachments,
 * document-provider URI grants, photo identifiers, paths, or remote resources. */
data class CustomNoteCover(
    val data:String,
    val width:Int,
    val height:Int,
    val mime:String="image/png"
) {
    companion object {
        const val maximumBytes=2*1024*1024
        const val maximumDimension=768
        private const val maximumBase64=((maximumBytes+2)/3)*4
        private val signature=byteArrayOf(0x89.toByte(),80,78,71,13,10,26,10)
        fun fromPng(bytes:ByteArray,width:Int,height:Int):CustomNoteCover {
            require(bytes.size<=maximumBytes)
            return CustomNoteCover(Base64.getEncoder().encodeToString(bytes),width,height).also{require(it.isValid)}
        }
    }
    /** Validation is done once per immutable object (canonical bytes and
     * dimensions cannot mutate). Copying a draft/snapshot shares this object. */
    val isValid:Boolean by lazy(LazyThreadSafetyMode.SYNCHRONIZED) {
        if(mime!="image/png"||width !in 1..maximumDimension||height !in 1..maximumDimension||
            data.isEmpty()||data.length>maximumBase64)return@lazy false
        val bytes=try{Base64.getDecoder().decode(data)}catch(_:IllegalArgumentException){return@lazy false}
        if(bytes.size !in 45..maximumBytes||Base64.getEncoder().encodeToString(bytes)!=data)return@lazy false
        validPng(bytes)
    }
    /** Returns a fresh array; callers cannot mutate the stored canonical data. */
    fun bytes():ByteArray {
        require(isValid){"Invalid local cover"}
        return Base64.getDecoder().decode(data)
    }
    private fun validPng(bytes:ByteArray):Boolean {
        if(!signature.indices.all{bytes[it]==signature[it]})return false
        fun u8(index:Int)=bytes[index].toInt() and 255
        fun u32(index:Int):Long = (u8(index).toLong() shl 24) or
            (u8(index+1).toLong() shl 16) or (u8(index+2).toLong() shl 8) or u8(index+3).toLong()
        var offset=8
        var first=true
        var seenData=false
        while(offset<=bytes.size-12) {
            val sizeLong=u32(offset)
            if(sizeLong>bytes.size-offset-12)return false
            val size=sizeLong.toInt()
            val type=u32(offset+4)
            val payload=offset+8
            val end=payload+size
            val crc=CRC32().apply{update(bytes,offset+4,size+4)}.value
            if(crc!=u32(end))return false
            if(first){
                if(type!=0x49484452L||size!=13||u32(payload)!=width.toLong()||u32(payload+4)!=height.toLong()||
                    u8(payload+10)!=0||u8(payload+11)!=0||u8(payload+12)>1)return false
                val depth=u8(payload+8)
                when(u8(payload+9)) {
                    0->if(depth !in listOf(1,2,4,8,16))return false
                    2,4,6->if(depth !in listOf(8,16))return false
                    3->if(depth !in listOf(1,2,4,8))return false
                    else->return false
                }
                first=false
            } else if(type==0x49484452L)return false
            if(type==0x49444154L&&size>0)seenData=true
            if(type==0x49454e44L)return seenData&&size==0&&end+4==bytes.size
            offset=end+4
        }
        return false
    }
}
internal fun customCoverJson(cover:CustomNoteCover?):Any =
    cover?.let{JSONObject().put("data",it.data).put("width",it.width).put("height",it.height).put("mime",it.mime)}?:JSONObject.NULL

internal fun readCustomCover(row:JSONObject):CustomNoteCover? {
    if(row.isNull("customCover"))return null
    val value=row.get("customCover") as? JSONObject ?: throw InvalidNotebook()
    if(value.keys().asSequence().toSet()!=setOf("data","width","height","mime"))throw InvalidNotebook()
    val cover=CustomNoteCover(value.get("data") as? String?:throw InvalidNotebook(),
        value.get("width") as? Int?:throw InvalidNotebook(),
        value.get("height") as? Int?:throw InvalidNotebook(),
        value.get("mime") as? String?:throw InvalidNotebook())
    if(!cover.isValid)throw InvalidNotebook()
    return cover
}

/** Sole explicit selection mutation: preset/Automatic and custom are mutually
 * exclusive. No candidate is committed until the user presses Apply. */
fun Draft.withCover(index:Int?,custom:CustomNoteCover?):Draft? {
    if(!validNoteAppearance(index,themeIndex,paperColor,penColor,custom))return null
    return copy(artIndex=index,customCover=custom,paperCoverIndex=null,hideCover=null,documentVisuals=documentVisuals.copy(cover=null))
}

/** Explicit Paper choice; other explicit covers are cleared only on Apply. */
fun Draft.withPaperCover(index:Int?):Draft? {
    if(!validNoteAppearance(null,themeIndex,paperColor,penColor,null,index))return null
    return copy(artIndex=null,customCover=null,paperCoverIndex=index,hideCover=null,documentVisuals=documentVisuals.copy(cover=null))
}

/** Remove means genuinely no artwork, not the automatic decorative cover. */
fun Draft.withoutCover():Draft?=copy(artIndex=null,customCover=null,paperCoverIndex=null,hideCover=true,documentVisuals=documentVisuals.copy(cover=null))
fun Draft.withHiddenCover(hidden:Boolean=true):Draft?=if(hidden)withoutCover()else withCover(null,null)
