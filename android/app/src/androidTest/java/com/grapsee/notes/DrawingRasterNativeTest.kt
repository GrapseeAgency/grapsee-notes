package com.grapsee.notes

import android.graphics.BitmapFactory
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DrawingRasterNativeTest {
    private fun engine()=DrawingEngine(DrawingDocument(width=128,height=128,background="#101820",paperTexture=false))
    private fun line(e:DrawingEngine,color:String,tool:String="pencil.mechanical",size:Double=28.0){
        e.selectTool(tool);e.setBrush(color=color,size=size,smoothing=0.0)
        assertTrue(e.begin(DrawingPoint(.2,.5)));e.append(DrawingPoint(.8,.5));assertTrue(e.end())
    }
    @Test fun blankCanvasAndPngExportHaveNoFakeArt(){
        val e=engine();val b=DrawingRaster.render(e.document)
        try{
            assertEquals(128,b.width);assertEquals(128,b.height)
            val pixels=IntArray(128*128);b.getPixels(pixels,0,128,0,0,128,128)
            assertTrue(pixels.all{it==Color.rgb(16,24,32)})
            val png=DrawingRaster.png(e.document)
            val decoded=BitmapFactory.decodeByteArray(png,0,png.size)
            try{assertEquals(Color.rgb(16,24,32),decoded.getPixel(50,50))}finally{decoded.recycle()}
        }finally{b.recycle()}
    }
    @Test fun upperLayerHardEraserRevealsLowerLayer(){
        val e=engine();line(e,"#FF0000");assertTrue(e.addLayer("Ink"));line(e,"#00FF00")
        val before=DrawingRaster.render(e.document)
        try{assertEquals(Color.GREEN,before.getPixel(64,64))}finally{before.recycle()}
        line(e,"#FFFFFF","erase.hard",42.0)
        val after=DrawingRaster.render(e.document)
        try{assertEquals(Color.RED,after.getPixel(64,64))}finally{after.recycle()}
    }
    @Test fun layerMaskClipsOnlyItsLayerAndUndoRestoresActualPixels(){
        val e=engine();e.setBrush(color="#FF0000");assertTrue(e.fillAt(DrawingPoint(.5,.5)))
        assertTrue(e.addLayer("Green"));e.setBrush(color="#00FF00");assertTrue(e.fillAt(DrawingPoint(.5,.5)))
        e.selectTool("select.rect");e.begin(DrawingPoint(.2,.2));e.append(DrawingPoint(.8,.8));e.end()
        assertTrue(e.maskSelection())
        val masked=DrawingRaster.render(e.document)
        try{assertEquals(Color.RED,masked.getPixel(4,4));assertEquals(Color.GREEN,masked.getPixel(64,64))}finally{masked.recycle()}
        assertTrue(e.undo())
        val restored=DrawingRaster.render(e.document)
        try{assertEquals(Color.GREEN,restored.getPixel(4,4))}finally{restored.recycle()}
    }
    @Test fun actualImportedImageAndGradientRenderPixels(){
        val e=engine()
        val png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
        assertTrue(e.insertImage(png,DrawingPoint(.2,.2),DrawingPoint(.8,.8)))
        val imported=DrawingRaster.render(e.document)
        try{assertEquals(Color.RED,imported.getPixel(64,64));assertEquals(Color.rgb(16,24,32),imported.getPixel(5,5))}finally{imported.recycle()}
        assertTrue(e.addLayer());e.selectTool("color.gradient");e.setBrush(color="#FF0000");e.setSecondaryColor("#0000FF")
        e.begin(DrawingPoint(0.0,.5));e.append(DrawingPoint(1.0,.5));assertTrue(e.end())
        val gradient=DrawingRaster.render(e.document)
        try{
            val left=gradient.getPixel(5,64);val right=gradient.getPixel(122,64)
            assertTrue(Color.red(left)>200&&Color.blue(left)<50);assertTrue(Color.blue(right)>200&&Color.red(right)<50)
            assertTrue(DrawingRaster.svg(e.document).contains("data:image/png;base64,"))
        }finally{gradient.recycle()}
    }
}
