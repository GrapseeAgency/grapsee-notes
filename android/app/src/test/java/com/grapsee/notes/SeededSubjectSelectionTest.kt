package com.grapsee.notes

import org.junit.Test
import org.junit.Assert.*

class SeededSubjectSelectionTest{
    private fun tap(x:Int,y:Int,w:Int,h:Int)=DrawingPoint(x.toDouble()/(w-1),y.toDouble()/(h-1))
    private fun rgb(v:Int)=0xff000000.toInt() or (v shl 16) or (v shl 8) or v
    private val squareMask="iVBORw0KGgoAAAANSUhEUgAAAEAAAABAAQMAAACQp+OdAAAABlBMVEUAAAD///+l2Z/dAAAAAnRSTlMA/1uRIrUAAAAUSURBVHjaY2AYdOD//8HFGAV4AAD3tB/hlvR3HgAAAABJRU5ErkJggg=="
    @Test fun clickedForegroundOnlyDespiteSameToneIslandsAndTexturedMulticolourBackdrop(){
        val w=80;val h=64
        fun first(x:Int,y:Int)=x in 12..31&&y in 14..35
        fun other(x:Int,y:Int)=x in 46..64&&y in 22..41
        val source=IntArray(w*h){i->
            val x=i%w;val y=i/w
            val noise=(x*17+y*11)%7-3
            val v=(if(first(x,y)||other(x,y))126 else if(x<40)45 else 202)+noise
            0xff000000.toInt() or (v shl 16) or ((v-5) shl 8) or (v+4)
        }
        val untouched=source.copyOf()
        val a=AdvancedSelection.foreground(source,w,h,tap(24,24,w,h),24)
        val b=AdvancedSelection.foreground(source,w,h,tap(52,30,w,h),24)
        for(i in source.indices){assertEquals(if(first(i%w,i/w))-1 else 0,a.pixels[i]);assertEquals(if(other(i%w,i/w))-1 else 0,b.pixels[i])}
        assertEquals(440,a.pixels.count{it!=0});assertEquals(380,b.pixels.count{it!=0});assertArrayEquals(untouched,source)
    }
    @Test fun faintButCoherentBoundaryAndAmbiguousNoiseAreDifferent(){
        val w=80;val h=64
        fun inside(x:Int,y:Int)=x in 12..31&&y in 14..35
        fun distraction(x:Int,y:Int)=x in 46..64&&y in 22..41
        val source=IntArray(w*h){i->val x=i%w;val y=i/w;rgb(120+(if(inside(x,y)||distraction(x,y))5 else 0)+(x*13+y*7)%3-1)}
        val a=AdvancedSelection.foreground(source,w,h,tap(24,24,w,h),24)
        assertEquals(440,a.pixels.count{it!=0});for(i in source.indices)assertEquals(inside(i%w,i/w),a.pixels[i]!=0)
        val noise=IntArray(w*h){i->rgb(120+(i%w*13+i/w*7)%3-1)}
        assertTrue(runCatching{AdvancedSelection.foreground(noise,w,h,tap(24,24,w,h),64)}.exceptionOrNull()?.message?.contains("No reliable edge")==true)
        assertTrue(runCatching{AdvancedSelection.foreground(source,w,h,tap(0,8,w,h),24)}.isFailure)
        assertTrue(runCatching{AdvancedSelection.foreground(intArrayOf(0),4096,4096,tap(24,24,w,h),24)}.isFailure)
    }
    @Test fun actualOriginalSizeTransparentComponentPreservesAlphaWithoutWeakBridgeLeak(){
        val w=2560;val h=1600
        val i=1500*w+2450;val source=IntArray(w*h)
        source[i]=0x80bb3322.toInt();source[i+1]=0x20bb3322;source[i+2]=0x08bb3322;source[i+3]=0x08bb3322
        source[i+4]=0xffbb3322.toInt();source[i+5]=0xffbb3322.toInt()
        val a=AdvancedSelection.foreground(source,w,h,tap(2450,1500,w,h),24)
        assertEquals(w,a.width);assertEquals(h,a.height);assertEquals(3,a.pixels.count{it!=0})
        assertEquals(0x80ffffff.toInt(),a.pixels[i]);assertEquals(0x20ffffff,a.pixels[i+1]);assertEquals(0x08ffffff,a.pixels[i+2]);assertEquals(0,a.pixels[i+3]);assertEquals(0,a.pixels[i+4])
        val b=AdvancedSelection.foreground(source,w,h,tap(2454,1500,w,h),24);assertEquals(0,b.pixels[i]);assertEquals(0x08ffffff,b.pixels[i+3]);assertEquals(-1,b.pixels[i+4])
        assertNull(AdvancedSelection.pixels(source,w,h,AdvancedSelectionSettings(mode="subject"),listOf(tap(2000,1000,w,h))))
    }
    @Test fun failedForegroundLeavesDocumentAndRealSelectedMaskIsOneUndo(){
        val w=64;val h=64;val e=DrawingEngine(DrawingDocument(width=w,height=h));val before=e.document
        assertTrue(e.setAdvancedSelection(mode="subject"))
        val flat=IntArray(w*h){rgb(150)}
        assertNull(AdvancedSelection.pixels(flat,w,h,e.advancedSelectionSettings,listOf(tap(20,20,w,h))))
        assertEquals(before,e.document);assertNull(e.rasterSelection);assertFalse(e.canUndo)
        val source=IntArray(w*h){i->rgb(if(i%w in 16..31&&i/w in 16..31)90 else 150)}
        val picked=AdvancedSelection.foreground(source,w,h,tap(20,20,w,h),24);assertEquals(256,picked.pixels.count{it!=0})
        assertTrue(e.applyAdvancedSelection(picked));assertEquals(before,e.document);assertTrue(e.setLayerMaskFromAdvancedSelection(squareMask));assertEquals(squareMask,e.document.activeLayer.rasterMaskBase64)
        assertTrue(e.undo());assertEquals(before,e.document);assertTrue(e.redo());assertEquals(squareMask,e.document.activeLayer.rasterMaskBase64)
    }

    @Test fun placedOpaquePhotoUsesOwnBoundaryWithoutSelectingItsWholePlate(){
        val w=128;val h=96
        fun subject(x:Int,y:Int)=x in 41..60&&y in 25..42
        fun other(x:Int,y:Int)=x in 76..91&&y in 35..49
        val photo=IntArray(w*h){i->val x=i%w;val y=i/w
            if(x !in 26..103||y !in 14..81)0 else rgb(if(subject(x,y)||other(x,y))175 else 53)}
        val region=AdvancedSelection.foreground(photo,w,h,tap(48,30,w,h),24)
        assertArrayEquals(IntArray(w*h){i->if(subject(i%w,i/w))-1 else 0},region.pixels)
        // Tapping ambiguous background must not select the photograph rectangle.
        assertNull(AdvancedSelection.pixels(photo,w,h,AdvancedSelectionSettings(mode="subject"),listOf(tap(30,20,w,h))))
        val solid=photo.map{if(it!=0)rgb(70)else 0}.toIntArray()
        val shape=AdvancedSelection.foreground(solid,w,h,tap(48,30,w,h),24)
        assertArrayEquals(IntArray(w*h){i->if(solid[i]!=0)-1 else 0},shape.pixels)
    }
}
