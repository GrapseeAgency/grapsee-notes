package com.grapsee.notes
import android.graphics.Bitmap
import androidx.test.ext.junit.runners.AndroidJUnit4
import java.io.ByteArrayOutputStream
import java.util.Base64
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AdvancedBrushSourceDecodeTest {
    @Test fun actualTransparentPngProducesDistinctInkAndAlphaCoverageAndDoesNotKeepOriginal(){
        val b=Bitmap.createBitmap(40,20,Bitmap.Config.ARGB_8888)
        for(y in 0 until 20)for(x in 0 until 40)b.setPixel(x,y,when{ x<10->0x00000000;x<20->0xffffffff.toInt();else->0xff000000.toInt()})
        val bytes=ByteArrayOutputStream().use{assertTrue(b.compress(Bitmap.CompressFormat.PNG,100,it));it.toByteArray()};b.recycle()
        val pair=prepareBrushSources(bytes);val ink=pair.first!!;val alpha=pair.second!!
        assertEquals(40,ink.width);assertEquals(20,ink.height)
        val dark=Base64.getDecoder().decode(ink.alpha);val opaque=Base64.getDecoder().decode(alpha.alpha)
        assertEquals(0,dark[2].toInt());assertEquals(0,opaque[2].toInt())
        assertEquals(0,dark[12].toInt());assertEquals(255,opaque[12].toInt() and 255)
        assertEquals(255,dark[22].toInt() and 255)
        assertThrows(IllegalArgumentException::class.java){prepareBrushSources(byteArrayOf(0,1,2))}
    }
}
