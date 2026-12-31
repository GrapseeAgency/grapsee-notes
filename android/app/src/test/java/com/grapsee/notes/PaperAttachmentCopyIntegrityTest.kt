package com.grapsee.notes

import java.io.*
import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperAttachmentCopyIntegrityTest {
    @get:Rule val temp=TemporaryFolder()
    private val data=byteArrayOf(1,2,3,4,5)
    private fun stage()=temp.newFile().apply{writeBytes(data)}
    private val digest get()=paperAttachmentDigest(data.inputStream(),data.size.toLong())

    @Test fun actualTruncatingFileWriteWithReadbackKeepsExactSourceAndRemovesOldTail(){
        val staged=stage();val destination=temp.newFile().apply{writeBytes(ByteArray(50){7})};val modes=mutableListOf<String>()
        val result=writePaperAttachmentCopyExact(staged,data.size.toLong(),digest,{mode->
            modes.add(mode);FileOutputStream(destination,false)
        },{destination.inputStream()})
        assertEquals(PaperAttachmentCopyResult.VERIFIED,result);assertEquals(listOf("wt"),modes)
        assertArrayEquals(data,destination.readBytes());assertArrayEquals(data,staged.readBytes())
    }

    @Test fun unsupportedTruncateNeverRetriesOrTouchesOriginalOrSelectedBytes(){
        val staged=stage();val destination=temp.newFile().apply{writeBytes(byteArrayOf(9,8,7))};val before=destination.readBytes();val modes=mutableListOf<String>()
        assertThrows(IOException::class.java){writePaperAttachmentCopyExact(staged,data.size.toLong(),digest,{mode->
            modes.add(mode);throw IOException("Provider does not support truncation")
        },{error("Readback must not run after failed write")})}
        assertEquals(listOf("wt"),modes);assertArrayEquals(before,destination.readBytes());assertArrayEquals(data,staged.readBytes())
    }

    @Test fun droppedWritesTrailingBytesAndSameSizeChangedDestinationFailAndAreNotDeleted(){
        for(mode in listOf("short","tail","changed")){
            val staged=stage();val destination=temp.newFile().apply{writeBytes(ByteArray(50){7})};var opens=0
            assertThrows(PaperAttachmentCopyMismatch::class.java){writePaperAttachmentCopyExact(staged,data.size.toLong(),digest,{request->
                assertEquals("wt",request);opens++
                val file=RandomAccessFile(destination,"rw")
                if(mode!="tail")file.setLength(0)
                object:OutputStream(){
                    override fun write(value:Int){if(mode!="short")file.write(if(mode=="changed")value xor 1 else value)}
                    override fun write(bytes:ByteArray,offset:Int,length:Int){for(i in offset until offset+length)write(bytes[i].toInt() and 255)}
                    override fun close(){file.close()}
                }
            },{destination.inputStream()})}
            assertEquals(1,opens);assertTrue(destination.isFile);assertArrayEquals(data,staged.readBytes())
            when(mode){"short"->assertEquals(0L,destination.length());"tail"->assertEquals(50L,destination.length());"changed"->assertFalse(data.contentEquals(destination.readBytes()))}
        }
    }

    @Test fun writeSuccessWithoutReadGrantIsNotLabeledVerified(){
        val staged=stage();val destination=temp.newFile();var writes=0
        val result=writePaperAttachmentCopyExact(staged,0,digest,{mode->assertEquals("wt",mode);writes++;FileOutputStream(destination,false)},
            {throw SecurityException("Provider write grant only")})
        assertEquals(PaperAttachmentCopyResult.SAVED_UNVERIFIED,result);assertEquals(1,writes)
        assertArrayEquals(data,destination.readBytes());assertArrayEquals(data,staged.readBytes())
    }

    @Test fun actualEmptyFileReadbackAndZeroProgressAreDistinct(){
        val empty=temp.newFile();val digest=paperAttachmentDigest(empty.inputStream(),0)
        val copy=temp.newFile();assertEquals(PaperAttachmentCopyResult.VERIFIED,writePaperAttachmentCopyExact(empty,0,digest,{FileOutputStream(copy,false)},{copy.inputStream()}))
        assertEquals(0L,copy.length())
        val stuck=object:InputStream(){override fun read()=0;override fun read(b:ByteArray,off:Int,len:Int)=0}
        assertThrows(PaperAttachmentCopyMismatch::class.java){paperAttachmentDigest(stuck,0)}
    }

    @Test fun changedStagingBytesAreRejectedBeforeOpeningDestination(){
        val staged=stage();val destination=temp.newFile().apply{writeBytes(byteArrayOf(9))};val exact=destination.readBytes()
        staged.writeBytes(byteArrayOf(5,4,3,2,1));var opened=false
        assertThrows(PaperAttachmentCopyMismatch::class.java){writePaperAttachmentCopyExact(staged,data.size.toLong(),digest,{opened=true;FileOutputStream(destination,false)},{destination.inputStream()})}
        assertFalse(opened);assertArrayEquals(exact,destination.readBytes())
    }
}
