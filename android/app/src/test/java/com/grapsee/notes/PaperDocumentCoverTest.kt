package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.security.MessageDigest
import java.io.DataInputStream

class PaperDocumentCoverTest {
    @Test fun selectedBannerIsMeasuredAtActualDocumentWidth(){
        assertEquals(109,paperDocumentBannerHeight(396))
        assertEquals(218,paperDocumentBannerHeight(791))
        assertEquals(143,paperDocumentBannerHeight(519))
        assertEquals(245,paperDocumentBannerHeight(888))
        for(width in listOf(280,320,396,519,791,888,1080)){
            val height=paperDocumentBannerHeight(width)
            assertTrue(kotlin.math.abs(height-width*45.0/163.0)<=0.5)
        }
    }
    @Test fun centeredActualSourceCropFillsSameBannerWithoutStretch(){
        for((w,h) in listOf(1190 to 1322,1254 to 1254,176 to 104,768 to 450,280 to 381)){
            val width=791;val height=paperDocumentBannerHeight(width)
            val crop=paperDocumentCoverCrop(w,h,width,height)
            assertTrue(crop.left<=0.0001f&&crop.top<=0.0001f)
            assertTrue(crop.right>=width-0.001f&&crop.bottom>=height-0.001f)
            assertEquals(width/2f,(crop.left+crop.right)/2f,0.001f)
            assertEquals(height/2f,(crop.top+crop.bottom)/2f,0.001f)
            assertEquals(w.toFloat()/h,(crop.right-crop.left)/(crop.bottom-crop.top),0.001f)
        }
    }
    @Test fun explicitCoverChoiceAndRemovalPreserveWritingAndOriginalIdentity(){
        val base=Draft(null,"Actual note title","Actual body")
        assertNull(base.paperDocumentCoverChoice())
        val boat=requireNotNull(base.withPaperCover(0))
        assertEquals(PaperDocumentCoverChoice.Paper(0),boat.paperDocumentCoverChoice())
        val kingfisher=requireNotNull(boat.withPaperCover(3))
        assertEquals(PaperDocumentCoverChoice.Paper(3),kingfisher.paperDocumentCoverChoice())
        val hidden=requireNotNull(kingfisher.withoutCover())
        assertNull(hidden.paperDocumentCoverChoice())
        assertEquals(true,hidden.hideCover)
        assertEquals(kingfisher.title,hidden.title);assertEquals(kingfisher.body,hidden.body)
        assertEquals(kingfisher.draftId,hidden.draftId);assertEquals(kingfisher.attachments,hidden.attachments)
        assertEquals(PaperDocumentCoverChoice.Paper(3),kingfisher.paperDocumentCoverChoice())
        val legacy=requireNotNull(base.withCover(19,null))
        assertEquals(PaperDocumentCoverChoice.Legacy(19),legacy.paperDocumentCoverChoice())
        val saved=Note("legacy","Kept","Writing",1L,artIndex=19)
        assertEquals(PaperDocumentCoverChoice.Legacy(19), saved.paperDocumentCoverChoice())
        assertNull(saved.copy(artIndex=null,hideCover=true).paperDocumentCoverChoice())
    }
    @Test fun originalDocumentArtworkBytesRetainExactApprovedSource(){
        val paths=listOf(
            Triple("paper_p4_document.png",1190 to 1322,"4522a32629318ea8ea895a7dfe6a017f0036885513a3317636580d2938b027ca"),
            Triple("paper_p5_document.png",1254 to 1254,"066c616e52e85a0b7d30bdd468fccb02f6150686a3d336d68c7a5562d722794c")
        )
        for((name,dims,expected) in paths){
            val file=File("src/main/res/drawable-nodpi",name)
            assertTrue(file.isFile)
            val actual=MessageDigest.getInstance("SHA-256").digest(file.readBytes()).joinToString(""){"%02x".format(it.toInt() and 255)}
            assertEquals(expected,actual)
            DataInputStream(file.inputStream()).use{input->
                assertEquals(0x89504e47.toInt(),input.readInt());assertEquals(0x0d0a1a0a,input.readInt())
                assertEquals(13,input.readInt());assertEquals(0x49484452,input.readInt())
                assertEquals(dims.first,input.readInt());assertEquals(dims.second,input.readInt())
            }
        }
    }
}
