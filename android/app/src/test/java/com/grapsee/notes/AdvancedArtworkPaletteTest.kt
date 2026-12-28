package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedArtworkPaletteTest{
    @Test fun actualSolidCoverageAndTransparencyPreserved(){
        val values=IntArray(64){i->when{ i<32->0xffcc3322.toInt();i<52->0xff2244cc.toInt();i<60->0x8011aa44.toInt();else->0x00ff00ff}}
        assertEquals(listOf("#CC3322","#2244CC","#11AA44"),AdvancedArtworkPalette.extract(values,8,8,5))
        assertEquals(listOf("#2244CC"),AdvancedArtworkPalette.extract(IntArray(10){0xff2244cc.toInt()},10,1,12))
        assertTrue(AdvancedArtworkPalette.extract(IntArray(64){0x00ff00ff},8,8).isEmpty())
    }
    @Test fun deterministicBoundedClusteringReturnsOnlyActualSourceColours(){
        val pixels=IntArray(256*256){i->val x=i%256;val y=i/256;(0xff shl 24) or (x shl 16) or (y shl 8) or ((x*3+y*5)%256)}
        val picked=AdvancedArtworkPalette.extract(pixels,256,256,8)
        assertEquals(8,picked.size);assertEquals(picked,AdvancedArtworkPalette.extract(pixels,256,256,8))
        val source=pixels.map{"#%06X".format(java.util.Locale.ROOT,it and 0xffffff)}.toSet();assertTrue(picked.all{it in source})
        assertThrows(IllegalArgumentException::class.java){AdvancedArtworkPalette.extract(IntArray(1),513,1)}
    }
}
