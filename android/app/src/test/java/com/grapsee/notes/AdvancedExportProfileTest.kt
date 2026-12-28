package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.util.zip.InflaterInputStream
import java.util.zip.CRC32

class AdvancedExportProfileTest{
    private val profile get()=File("src/main/assets/advanced_color_profiles/sRGB2014.icc").readBytes()
    @Test fun staticOriginalDimensionsAndPsdBudgetCheckedBeforeDestination(){
        val original=DrawingDocument(width=2560,height=1600)
        AdvancedImportExportMedia.preflight(original,AdvancedExportSpec("png",2560,1600))
        AdvancedImportExportMedia.preflight(original,AdvancedExportSpec("gdraw",2560,1600,transparent=original.transparentPaper==true))
        AdvancedImportExportMedia.preflight(original,AdvancedExportSpec("psd",2560,1600))
        val oversized=DrawingDocument(width=4096,height=2048);assertTrue(runCatching{AdvancedImportExportMedia.preflight(oversized,AdvancedExportSpec("psd",4096,2048))}.isFailure)
        assertTrue(runCatching{AdvancedImportExportMedia.preflight(original,AdvancedExportSpec("gdraw",1280,800))}.isFailure)
        assertTrue(runCatching{AdvancedImportExportMedia.preflight(original,AdvancedExportSpec("pdf",2560,1600,embedProfile=true))}.isFailure)
        val asymmetric=DrawingDocument(width=1024,height=640)
        AdvancedImportExportMedia.preflight(asymmetric,AdvancedExportSpec("psd",1024,640))
        AdvancedImportExportMedia.preflight(asymmetric,AdvancedExportSpec("png",1024,640,embedProfile=true))
    }
    private fun chunk(tag:String,data:ByteArray):ByteArray{
        val body=tag.toByteArray()+data
        return ByteBuffer.allocate(body.size+8).putInt(data.size).put(body).putInt(CRC32().apply{update(body)}.value.toInt()).array()
    }
    @Test fun pngProfileActualCompressedBytesAndDimensionsIntact(){
        val original=byteArrayOf(-119,80,78,71,13,10,26,10)+chunk("IHDR",ByteBuffer.allocate(13).putInt(2560).putInt(1600).put(byteArrayOf(8,6,0,0,0)).array())+
            chunk("sRGB",byteArrayOf(0))+chunk("IDAT",byteArrayOf(1,2,3,4))+chunk("IEND",byteArrayOf())
        val encoded=AdvancedPrintProfile.png(original,profile)
        assertEquals(2560,ByteBuffer.wrap(encoded,16,4).int);assertEquals(1600,ByteBuffer.wrap(encoded,20,4).int)
        var pos=8;val tags=mutableListOf<String>();var matching=0
        while(pos<encoded.size){val n=ByteBuffer.wrap(encoded,pos,4).int;val tag=encoded.copyOfRange(pos+4,pos+8).toString(Charsets.US_ASCII);tags+=tag
            if(tag=="iCCP"){val data=encoded.copyOfRange(pos+8,pos+8+n);val start=data.indexOf(0)+2;val payload=InflaterInputStream(data.copyOfRange(start,data.size).inputStream()).use{it.readBytes()};assertArrayEquals(profile,payload);matching++}
            if(tag=="IDAT")assertArrayEquals(byteArrayOf(1,2,3,4),encoded.copyOfRange(pos+8,pos+8+n))
            pos+=n+12
        }
        assertEquals(1,matching);assertFalse("sRGB" in tags);assertTrue(tags.indexOf("iCCP")<tags.indexOf("IDAT"))
    }
    @Test fun jpegApp2ChunksContainExactOriginalProfile(){
        val original=byteArrayOf(-1,-40,-1,-32,0,4,1,2,-1,-38,0,2,1,2,-1,-39)
        val encoded=AdvancedPrintProfile.jpeg(original,profile)
        assertEquals(0xff,encoded[8].toInt() and 255);assertEquals(0xe2,encoded[9].toInt() and 255)
        val n=((encoded[10].toInt() and 255) shl 8) or (encoded[11].toInt() and 255)
        assertEquals("ICC_PROFILE\u0000",encoded.copyOfRange(12,24).toString(Charsets.US_ASCII))
        assertEquals(1,encoded[24].toInt());assertEquals(1,encoded[25].toInt());assertArrayEquals(profile,encoded.copyOfRange(26,8+2+n))
        assertArrayEquals(original.copyOfRange(8,original.size),encoded.copyOfRange(8+2+n,encoded.size))
    }
}
