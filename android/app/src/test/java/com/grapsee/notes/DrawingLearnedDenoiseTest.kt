package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test

class DrawingLearnedDenoiseTest {
    private fun fixture():Pair<IntArray,IntArray>{
        var state=12345L
        val clean=IntArray(4096);val noisy=IntArray(4096)
        for(y in 0 until 64)for(x in 0 until 64){
            val i=y*64+x
            val c=if(y in 20..22 && x in 8..56)235 else (if(x<32)50 else 185)+y/8
            state=(state*1664525L+1013904223L) and 0xffffffffL
            val n=(c+((state ushr 16)%33L).toInt()-16).coerceIn(0,255)
            clean[i]=c;noisy[i]=0xff000000.toInt() or (n shl 16) or (n shl 8) or n
        }
        return clean to noisy
    }
    @Test fun learnedOutputExactFixedPointParityAndUsefulDenoising(){
        val (clean,pixels)=fixture();val mseBefore=pixels.indices.sumOf{val d=(pixels[it] and 255)-clean[it];d*d}
        assertTrue(DrawingLearnedDenoise.apply(pixels,64,64,1.0))
        val mseAfter=pixels.indices.sumOf{val d=(pixels[it] and 255)-clean[it];d*d}
        var checksum=2166136261L
        for(p in pixels){checksum=((checksum xor (p.toLong() and 0xffffffffL))*16777619L) and 0xffffffffL}
        assertEquals(363772,mseBefore);assertEquals(79692,mseAfter);assertEquals(0x2dc07515L,checksum)
        assertTrue(mseAfter<mseBefore/2)
    }
    @Test fun alphaBoundariesNoResizeAndZeroStrengthNoOp(){
        val (_,original)=fixture();val copy=original.copyOf()
        assertFalse(DrawingLearnedDenoise.apply(copy,64,64,0.0));assertArrayEquals(original,copy)
        assertFalse(DrawingLearnedDenoise.apply(copy,3000,1800,1.0));assertArrayEquals(original,copy)
        assertFalse(DrawingLearnedDenoise.apply(copy,64,64,Double.NaN))
        copy[0]=0x00112233;copy[1]=0x40555555;copy[64]=0xff112233.toInt()
        val alpha=copy.map{it ushr 24};val boundary=copy[64]
        assertTrue(DrawingLearnedDenoise.apply(copy,64,64,.7))
        assertEquals(alpha,copy.map{it ushr 24});assertEquals(0x00112233,copy[0]);assertEquals(boundary,copy[64])
    }
}
