package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.util.Base64

@RunWith(AndroidJUnit4::class)
class SeededSubjectNativeTest {
    private fun tap(x:Int,y:Int,w:Int,h:Int)=DrawingPoint(x.toDouble()/(w-1),y.toDouble()/(h-1))
    @Test fun nativeReferencePaperSelectsOnlyTappedIslandAndMaskUndoRestoresBoth(){
        val w=2560;val h=1600;val e=DrawingEngine(DrawingDocument(width=w,height=h,transparentPaper=true))
        fun box(x:Int,y:Int)=DrawingObject(kind="fill",toolId="fill.solid",shape="rectangle",points=listOf(DrawingPoint(x.toDouble()/w,y.toDouble()/h),DrawingPoint((x+8.0)/w,(y+8.0)/h)),color="#CC4422")
        assertTrue(e.insertObjects(listOf(box(2440,1480),box(2200,1350))))
        val before=e.document;assertTrue(e.setAdvancedSelection(mode="subject"))
        val region=DrawingRaster.advancedSelection(before,e.advancedSelectionSettings,listOf(tap(2444,1484,w,h)))
        assertEquals(w,region.width);assertEquals(h,region.height);assertEquals(64,region.pixels.count{it!=0})
        assertEquals(-1,region.pixels[1484*w+2444]);assertEquals(0,region.pixels[1354*w+2204])
        assertTrue(e.applyAdvancedSelection(region));assertEquals(before,e.document)
        val mask=DrawingRaster.advancedSelectionMaskPng(region,"replace");assertEquals(w to h,DrawingEditRaster.dimensions(mask));assertTrue(e.setLayerMaskFromAdvancedSelection(mask))
        val masked=DrawingRaster.render(e.document);try{assertEquals(Color.rgb(204,68,34),masked.getPixel(2444,1484));assertEquals(0,Color.alpha(masked.getPixel(2204,1354)))}finally{masked.recycle()}
        assertTrue(e.undo());assertEquals(before,e.document)
        val restored=DrawingRaster.render(e.document);try{assertEquals(Color.rgb(204,68,34),restored.getPixel(2204,1354))}finally{restored.recycle()}
    }
    @Test fun actualOpaqueImportedPixelsSeparateClickedSubjectFromTexturedBackdrop(){
        val w=80;val h=64
        fun foreground(x:Int,y:Int)=x in 12..31&&y in 14..35
        fun same(x:Int,y:Int)=x in 46..64&&y in 22..41
        val source=IntArray(w*h){i->
            val x=i%w;val y=i/w;val v=(if(foreground(x,y)||same(x,y))126 else if(x<40)45 else 202)+(x*17+y*11)%7-3
            Color.rgb(v,v-5,v+4)
        }
        val bitmap=Bitmap.createBitmap(source,w,h,Bitmap.Config.ARGB_8888)
        val encoded=try{ByteArrayOutputStream().use{out->check(bitmap.compress(Bitmap.CompressFormat.PNG,100,out));Base64.getEncoder().encodeToString(out.toByteArray())}}finally{bitmap.recycle()}
        val e=DrawingEngine(DrawingDocument(width=w,height=h,transparentPaper=true))
        assertTrue(e.insertObjects(listOf(DrawingObject(kind="image",toolId="import.image",points=listOf(DrawingPoint(0.0,0.0),DrawingPoint(1.0,1.0)),imageBase64=encoded))))
        val before=e.document
        val selection=DrawingRaster.advancedSelection(before,AdvancedSelectionSettings(mode="subject"),listOf(tap(24,24,w,h)))
        assertEquals(440,selection.pixels.count{it!=0});for(i in source.indices)assertEquals(foreground(i%w,i/w),selection.pixels[i]!=0)
        // The clicked perimeter is a background seed. It must not silently select elsewhere.
        assertTrue(runCatching{DrawingRaster.advancedSelection(before,AdvancedSelectionSettings(mode="subject"),listOf(tap(0,8,w,h)))}.isFailure)
        assertEquals(before,e.document)
    }
}
