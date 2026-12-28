package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.test.ext.junit.runners.AndroidJUnit4
import java.util.Base64
import java.util.zip.GZIPInputStream
import kotlin.math.abs
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DrawingSourceOverMultiplyNativeTest {
    // Exactly tools/psd-reference/foreign-isolated-groups.psd, gzip compressed
    // for Android test-only inclusion (no dependency in the installed app).
    private val externalFixture="H4sIAAAAAAACA+1Vz2sTQRR+SVNNpVbxBwhiSEGCBLVVQVsoVXqx0QgVS25KQxOb0HR3STbFgIKIRy/6f/gH9CJ4U6jn/gGCePUieHF983ZaN7O77U4p3SZ538ebpJn5Xr75diadmlt4AglwMYR1jypN7wWeTc0VHqXG6f1jrIRYfBosaEEFroENJrKBf2XhBlyHmzCN42TENaLXmatYl+Ek/IfrYdhxcEVSfIBjgsakGJ2/YhS+DLO55qBZRA3rnK+HiysAotfeNbxQtqpNANG70TbqtA2AYViAMm6nCk3wIyW0QD6BfAL5BNXhS103YzMTxXKn2syuNM22Neu6ai3b4jvF0/K4zGKNwQxMQBGddshpFlZwNKGNzmdx/pjUXcS65KYLJXJUItclcl0S6UJJ8W7LdLt7aO5npGCsZttGRUn4AtYIFMCAVfTcxtdKjyd9QtZZrPMy6Rw5ypHrHLnOUdK5kKS7e+gmPV9fqTWw7ICk56GOfmt4Id1XWzfp1nLTeEfm4IWus1SxblQBvAmPigu+3dfjdpTSL6JLA6r0eadecZ9I4o6cPy4TOiVTzpCbDDnOkOMMpZxRUrZkyt09NPeSFufZXBfH2Zuy6JveOc8mrAee5l0TXms3sh9dp291XQ2hKyXdnZ5KukPSJSjp3nb11nPx92vo4Zu4P9f2AWSe2O4ZMfOpns045343/UOflPcwT47y5DpPrvN0D/OK9yV5X7p76Ka/aFq+lBfRobWfk/slvjMwjX6S8fKzEy+PQAJb8fIIJLAZL49AAhvxkn8Hdn6vNZL46USlVtcfUanV9WlUanV9GJVaXX9F5W5P7bejMnDVuMrAVe9VBq76rjJw1TeVYbv443jpm73lpW/2rpe+2fte+mY/eQl7IfDJdnsP3oFc+cDPkJVv/AxZWfZTw2cXthix42sYWH9Y+lcSrO9NPZ//AdYzGP2OmgTrWR+HnsFg9B82GbGjEwbWH5a+LsH63tTz+R9gPYPR7/ggwXrWx6FnMBj9hw1G7KiGgfWHpV+SYH1v6vn8D7Ceweh32BKsZ30cegaD0X/4B2g9xR6yQgAA"
    @Test fun importedMaskedIsolatedGroupKeepsPaperThroughEditableSaveAndPsdPreview(){
        val bytes=GZIPInputStream(Base64.getDecoder().decode(externalFixture).inputStream()).use{it.readBytes()}
        val original=DrawingPsdCodec.decode(bytes);val originalTree=DrawingLayeredPsdCodec.decode(bytes).tree
        val incoming=DrawingLayeredPsdMedia.decode(bytes,"Imported");val doc=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(incoming))
        assertEquals(incoming,doc);assertEquals(true,doc.activeFrame.layerFolders!!.first().collapsed)
        val b=DrawingRaster.render(doc);val output=DrawingLayeredPsdMedia.encode(doc)
        val preview=DrawingPsdCodec.decode(output);assertEquals(originalTree,DrawingLayeredPsdCodec.decode(output).tree)
        val inputLayers=DrawingLayeredPsdCodec.decode(bytes).layers;val outputLayers=DrawingLayeredPsdCodec.decode(output).layers
        for((a,c) in inputLayers.zip(outputLayers)){
            val x=a.mask;val y=c.mask;if(x==null){assertNull(y);continue};requireNotNull(y)
            assertEquals(listOf(x.left,x.top,x.width,x.height,x.outside),listOf(y.left,y.top,y.width,y.height,y.outside))
            assertArrayEquals("actual independent user mask: "+a.name,x.values,y.values)
        }
        // Make a real off-rectangle mask edit through the layer engine, save it,
        // and inspect the PSD after a reopen: old source metadata must not clip it.
        val top=doc.activeFrame.layers.single{it.name=="Top"}
        val sourceMask=Base64.getDecoder().decode(top.rasterMaskBase64!!)
        val decoded=android.graphics.BitmapFactory.decodeByteArray(sourceMask,0,sourceMask.size)
        val change=decoded.copy(Bitmap.Config.ARGB_8888,true);decoded.recycle()
        val selection=IntArray(doc.width*doc.height)
        val editedImage=try{
            change.setPixel(2,3,android.graphics.Color.argb(119,255,255,255))
            change.getPixels(selection,0,doc.width,0,0,doc.width,doc.height)
            java.io.ByteArrayOutputStream().use{buf->assertTrue(change.compress(Bitmap.CompressFormat.PNG,100,buf));Base64.getEncoder().encodeToString(buf.toByteArray())}
        }finally{change.recycle()}
        val edit=DrawingEngine(doc);if(edit.document.activeLayerId!=top.id)assertTrue(edit.selectLayer(top.id))
        assertTrue(edit.setRasterSelection(DrawingRasterSelection(doc.width,doc.height,selection)))
        assertTrue(edit.setLayerMaskFromAdvancedSelection(editedImage))
        val after=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(edit.document))
        val editedMask=DrawingLayeredPsdCodec.decode(DrawingLayeredPsdMedia.encode(after)).layers.single{it.name=="Top"}.mask!!
        fun at(m:DrawingPsdMask,x:Int,y:Int):Int{val i=x-m.left;val j=y-m.top;return if(i in 0 until m.width && j in 0 until m.height)m.values[j*m.width+i].toInt() and 255 else m.outside}
        val initial=inputLayers.single{it.name=="Top"}.mask!!
        for(y in 0 until doc.height)for(x in 0 until doc.width){assertEquals(if(x==2&&y==3)119 else at(initial,x,y),at(editedMask,x,y))}
        assertTrue(edit.undo());assertEquals(doc,edit.document)
        fun byte(r:DrawingRgbaRaster,i:Int)=r.rgba[i].toInt() and 255
        try{
            for(y in 0 until original.height)for(x in 0 until original.width){
                val p=b.getPixel(x,y);val i=4*(y*original.width+x)
                assertEquals("native alpha at $x,$y",byte(original,i+3),p ushr 24)
                assertEquals("PSD preview alpha at $x,$y",byte(original,i+3),byte(preview,i+3))
                for(k in 0..2){
                    val ch=(p ushr (16-8*k)) and 255
                    assertTrue("native RGB at $x,$y/$k expected ${byte(original,i+k)} got $ch",abs(byte(original,i+k)-ch)<=2)
                    assertEquals("preview/live at $x,$y/$k",ch,byte(preview,i+k))
                }
            }
        }finally{b.recycle()}
    }
    @Test fun modernAndCompatibilityMultiplyKeepIndependentSourceAndBackdropAlpha(){
        val d=Bitmap.createBitmap(4,1,Bitmap.Config.ARGB_8888);val s=Bitmap.createBitmap(4,1,Bitmap.Config.ARGB_8888)
        d.setPixels(intArrayOf(0xffd7ccb9.toInt(),0,0x725097bf,0xffd97e30.toInt()),0,4,0,0,4,1)
        s.setPixels(intArrayOf(0,0xd98a41af.toInt(),0xcf80e15b.toInt(),0xff8050c9.toInt()),0,4,0,0,4,1)
        val before=IntArray(4){d.getPixel(it,0)};val source=IntArray(4){s.getPixel(it,0)}
        val compat=d.copy(Bitmap.Config.ARGB_8888,true)
        try{
            DrawingLayerBlend.draw(d,Canvas(d),s,173,"multiply");DrawingLayerBlend.multiplyCompatibility(compat,s,173)
            assertEquals(before[0],d.getPixel(0,0));assertEquals(before[0],compat.getPixel(0,0))
            for(x in 0..3){
                val sa=((source[x] ushr 24)*173+127)/255;val da=before[x] ushr 24
                val a=(sa*255+da*(255-sa)+127)/255;val p=d.getPixel(x,0);val c=compat.getPixel(x,0)
                assertTrue("native alpha at $x",abs(a-(p ushr 24))<=1);assertEquals("compat alpha at $x",a,c ushr 24)
                for(k in listOf(0,8,16)){val actual=(p ushr k) and 255;val expected=(c ushr k) and 255;assertTrue("native/compat RGB at $x/$k: $actual, $expected",abs(actual-expected)<=3)}
            }
        }finally{d.recycle();s.recycle();compat.recycle()}
    }
}
