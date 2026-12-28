package com.grapsee.notes
import kotlin.math.abs
import kotlin.math.roundToInt
import org.junit.Assert.*
import org.junit.Test

class DrawingSourceOverMultiplyTest {
    /** Independent real-valued source-over separable blend reference with
     * quantized global opacity, not a comparison against the same code. */
    @Test fun legacyApiKeepsDestinationCoverageAndMatchesSeparableAlphaEquation(){
        val rgb=listOf(0,1,37,99,154,254,255);val alphas=listOf(0,1,18,100,173,254,255)
        for(a in alphas)for(b in alphas)for(o in listOf(0,29,128,240,255))for(i in rgb.indices){
            val dst=(a shl 24) or (rgb[i] shl 16) or (67 shl 8) or 181
            val src=(b shl 24) or (rgb[rgb.lastIndex-i] shl 16) or (225 shl 8) or 91
            val g=DrawingLayerBlend.multiplyPixel(dst,src,o)
            val sa=(b*o/255.0).roundToInt()/255.0;val da=a/255.0;val expectedA=sa+da-sa*da
            assertEquals((expectedA*255).roundToInt(),g ushr 24)
            if(sa==0.0){assertEquals(dst,g);continue}
            for(k in listOf(0,8,16)){
                val cs=((src ushr k) and 255)/255.0;val cd=((dst ushr k) and 255)/255.0
                val ideal=(cs*sa*(1-da)+cd*da*(1-sa)+cs*cd*sa*da)/expectedA
                assertTrue(abs(((g ushr k) and 255)-(ideal*255).roundToInt())<=1)
            }
        }
    }
}
