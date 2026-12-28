package com.grapsee.notes

import android.graphics.BitmapFactory
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.util.Base64

@RunWith(AndroidJUnit4::class)
class ReferenceRasterNativeTest{
    @Test fun realLargeSheetSelectionMaskPreparationAndUnbakedLift(){
        val w=2560;val h=1600;val e=DrawingEngine(DrawingDocument(width=w,height=h,transparentPaper=true))
        val ink=DrawingObject(kind="fill",toolId="fill.solid",shape="rectangle",points=listOf(DrawingPoint(2360.0/w,1400.0/h),DrawingPoint(2520.0/w,1540.0/h)),color="#AA4422")
        assertTrue(e.insertObjects(listOf(ink)));assertTrue(e.setAdvancedImageEffects(AdvancedEffectStack(effects=listOf(AdvancedImageEffect("warm",1.0),AdvancedImageEffect("manga-screentone",.15)))))
        val original=e.document
        val p=listOf(DrawingPoint(2430.0/w,1450.0/h),DrawingPoint(2438.0/w,1458.0/h))
        val selected=DrawingRaster.advancedSelection(original,AdvancedSelectionSettings(mode="rectangle"),p)
        assertEquals(w,selected.width);assertEquals(h,selected.height);assertEquals(64,selected.pixels.count{it!=0})
        assertTrue(e.setRasterSelection(selected));val lifted=DrawingRaster.prepareRasterLift(original,selected)
        assertEquals(8 to 8,DrawingEditRaster.dimensions(lifted.imageBase64))
        val raw=Base64.getDecoder().decode(lifted.imageBase64);val bmp=BitmapFactory.decodeByteArray(raw,0,raw.size)!!
        try{assertEquals(Color.rgb(170,68,34),bmp.getPixel(4,4))}finally{bmp.recycle()}
        val before=DrawingRaster.render(original)
        try{
            assertTrue(e.liftRasterSelection(lifted.cutBase64,lifted.imageBase64,lifted.topLeft,lifted.bottomRight))
            val after=DrawingRaster.render(e.document);try{assertTrue(before.sameAs(after))}finally{after.recycle()}
        }finally{before.recycle()}
        assertTrue(e.undo());assertEquals(original,e.document);assertTrue(e.setRasterSelection(selected))
        val mask=DrawingRaster.advancedSelectionMaskPng(selected,"replace");assertEquals(w to h,DrawingEditRaster.dimensions(mask))
        assertTrue(e.setLayerMaskFromAdvancedSelection(mask));val clipped=DrawingRaster.render(e.document)
        try{assertEquals(255,Color.alpha(clipped.getPixel(2434,1454)));assertEquals(0,Color.alpha(clipped.getPixel(2400,1430)))}finally{clipped.recycle()}
        assertTrue(e.undo());assertEquals(original,e.document)
    }
    @Test fun largeGroupMergeVisualEqualityOriginalPaperAndUndo(){
        val e=DrawingEngine(DrawingDocument(width=2560,height=1600,transparentPaper=true))
        assertTrue(e.createLayerFolder("Artwork"));val group=e.document.activeLayer.folderId!!
        fun box(color:String,a:Double,b:Double)=DrawingObject(kind="fill",toolId="fill.solid",shape="rectangle",points=listOf(DrawingPoint(a,.25),DrawingPoint(b,.75)),color=color)
        assertTrue(e.insertObjects(listOf(box("#C03722",.5,.8))));assertTrue(e.addAdvancedLayer("Blue",group));assertTrue(e.insertObjects(listOf(box("#2277DD",.7,.95))))
        assertTrue(e.setLayerFolder(group,opacity=.5));val before=e.document
        val merged=DrawingRaster.prepareLayerMerge(before,"down");assertEquals(2560 to 1600,DrawingEditRaster.dimensions(merged.pngBase64))
        assertTrue(e.mergeLayers(merged.operation,merged.layerIds,merged.pngBase64));assertEquals(group,e.document.activeLayer.folderId)
        val a=DrawingRaster.render(before);val b=DrawingRaster.render(e.document)
        try{assertTrue(a.sameAs(b))}finally{a.recycle();b.recycle()}
        assertTrue(e.undo());assertEquals(before,e.document)
    }
}
