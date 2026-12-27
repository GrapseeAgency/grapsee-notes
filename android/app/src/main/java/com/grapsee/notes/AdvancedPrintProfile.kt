package com.grapsee.notes
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.zip.CRC32
import java.util.zip.DeflaterOutputStream

/** Genuine ICC colour metadata, no gamut conversion claim. The native renderer
 * produces sRGB pixels and only this exact sRGB profile is embeddable. */
internal object AdvancedPrintProfile{
    private val pngMagic=byteArrayOf(-119,80,78,71,13,10,26,10)
    private val jpegIcc="ICC_PROFILE\u0000".toByteArray(Charsets.US_ASCII)
    fun validate(profile:ByteArray){
        require(profile.size in 128..1024*1024&&ByteBuffer.wrap(profile).int==profile.size)
        require(profile.copyOfRange(16,20).toString(Charsets.US_ASCII)=="RGB "&&profile.copyOfRange(36,40).toString(Charsets.US_ASCII)=="acsp")
    }
    private fun chunk(tag:String,data:ByteArray):ByteArray{
        val body=tag.toByteArray(Charsets.US_ASCII)+data
        return ByteBuffer.allocate(body.size+8).putInt(data.size).put(body).putInt(CRC32().apply{update(body)}.value.toInt()).array()
    }
    fun png(bytes:ByteArray,profile:ByteArray):ByteArray{
        validate(profile);require(bytes.size>=33&&bytes.copyOfRange(0,8).contentEquals(pngMagic))
        val compressed=ByteArrayOutputStream().use{out->DeflaterOutputStream(out).use{it.write(profile)};out.toByteArray()}
        val iccp=chunk("iCCP","sRGB2014\u0000".toByteArray(Charsets.US_ASCII)+byteArrayOf(0)+compressed)
        val out=ByteArrayOutputStream(bytes.size+iccp.size);out.write(pngMagic);var pos=8;var inserted=false;var ended=false
        while(pos+12<=bytes.size){val len=ByteBuffer.wrap(bytes,pos,4).int;require(len>=0&&pos.toLong()+len+12<=bytes.size)
            val type=bytes.copyOfRange(pos+4,pos+8).toString(Charsets.US_ASCII)
            if(type=="IDAT"&&!inserted){out.write(iccp);inserted=true}
            if(type!="iCCP"&&type!="sRGB")out.write(bytes,pos,len+12)
            pos+=len+12;if(type=="IEND"){ended=true;break}
        }
        require(inserted&&ended&&pos==bytes.size);return out.toByteArray()
    }
    fun jpeg(bytes:ByteArray,profile:ByteArray):ByteArray{
        validate(profile);require(bytes.size>4&&bytes[0]==0xff.toByte()&&bytes[1]==0xd8.toByte())
        val block=65519;val count=(profile.size+block-1)/block;require(count<=255)
        val out=ByteArrayOutputStream(bytes.size+profile.size+count*18);out.write(bytes,0,2)
        fun insert(){
            for(i in 0 until count){val n=minOf(block,profile.size-i*block);val len=n+16
                out.write(0xff);out.write(0xe2);out.write(len shr 8);out.write(len and 255);out.write(jpegIcc);out.write(i+1);out.write(count);out.write(profile,i*block,n)}
        }
        var pos=2;var inserted=false;var ended=false
        while(pos+4<=bytes.size){require(bytes[pos]==0xff.toByte());val marker=bytes[pos+1].toInt() and 255
            if(marker==0xda){if(!inserted){insert();inserted=true};out.write(bytes,pos,bytes.size-pos);ended=true;break}
            val len=((bytes[pos+2].toInt() and 255) shl 8) or (bytes[pos+3].toInt() and 255);require(len>=2&&pos+2+len<=bytes.size)
            // JFIF/Exif APP0/APP1 remain first; old ICC APP2 segments removed.
            if(!inserted&&marker!=0xe0&&marker!=0xe1){insert();inserted=true}
            val oldIcc=marker==0xe2&&len>=14&&bytes.copyOfRange(pos+4,pos+4+jpegIcc.size).contentEquals(jpegIcc)
            if(!oldIcc)out.write(bytes,pos,len+2);pos+=len+2
        }
        require(ended&&inserted);return out.toByteArray()
    }
}
