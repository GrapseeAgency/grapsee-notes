package com.grapsee.notes

import android.graphics.BitmapFactory
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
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
    @Test fun referencePaperAndRealBrushPreview(){
        val context=InstrumentationRegistry.getInstrumentation().targetContext
        DrawingRaster.initialize(context)
        val id=R.drawable.drawing_canvas_paper
        assertNotEquals(0,id)
        val tile=BitmapFactory.decodeResource(context.resources,id,BitmapFactory.Options().apply{inScaled=false})
        val doc=DrawingDocument(width=256,height=256,paperTexture=true)
        val actual=DrawingRaster.render(doc)
        try {
            for((x,y) in listOf(7 to 8,67 to 21,150 to 199,254 to 254))assertEquals(tile.getPixel(x,y),actual.getPixel(x,y))
            val opaque=DrawingRaster.render(doc.copy(background="#A01020",paperTexture=false))
            try{assertEquals(Color.rgb(160,16,32),opaque.getPixel(42,77))}finally{opaque.recycle()}
        }finally{tile.recycle();actual.recycle()}
        val graphite=DrawingRaster.brushPreview(DrawingBrushPreset(toolId="pencil.graphite"))!!
        val mechanical=DrawingRaster.brushPreview(DrawingBrushPreset(toolId="pencil.mechanical"))!!
        try{
            val p=IntArray(graphite.width*graphite.height);val q=IntArray(p.size)
            graphite.getPixels(p,0,graphite.width,0,0,graphite.width,graphite.height)
            mechanical.getPixels(q,0,mechanical.width,0,0,mechanical.width,mechanical.height)
            assertTrue(p.any{Color.alpha(it)>0});assertTrue(!p.contentEquals(q))
        }finally{graphite.recycle();mechanical.recycle()}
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
    @Test fun bucketFillsActualFreehandEnclosureAndUndoRestoresPaper(){
        val e=engine();e.selectTool("pencil.mechanical");e.setBrush(color="#F2D1A1",size=12.0,smoothing=0.0)
        e.begin(DrawingPoint(.2,.2));e.append(DrawingPoint(.8,.2));e.append(DrawingPoint(.8,.8));e.append(DrawingPoint(.2,.8));e.append(DrawingPoint(.2,.2));assertTrue(e.end())
        e.setBrush(color="#44C955");e.selectTool("fill.solid")
        val fill=DrawingRaster.connectedFill(e.document,DrawingPoint(.5,.5))
        assertTrue(e.insertFillRegion(fill.pngBase64,fill.topLeft,fill.bottomRight))
        val filled=DrawingRaster.render(e.document)
        try{assertEquals(Color.rgb(68,201,85),filled.getPixel(64,64));assertEquals(Color.rgb(16,24,32),filled.getPixel(5,5))}finally{filled.recycle()}
        assertTrue(e.undo());val undone=DrawingRaster.render(e.document)
        try{assertEquals(Color.rgb(16,24,32),undone.getPixel(64,64))}finally{undone.recycle()}
    }
    @Test fun realPixelBlendDoesNotPaintSelectedBrushColor(){
        val e=engine();line(e,"#FF0000","pencil.mechanical",28.0)
        val beforeBitmap=DrawingRaster.render(e.document);val before=IntArray(128*128)
        beforeBitmap.getPixels(before,0,128,0,0,128,128);beforeBitmap.recycle()
        e.selectTool("blend.soften");e.setBrush(color="#00FF00",size=38.0,opacity=1.0);e.begin(DrawingPoint(.5,.45));assertTrue(e.end())
        val result=DrawingRaster.render(e.document);val after=IntArray(before.size)
        try{
            result.getPixels(after,0,128,0,0,128,128)
            assertTrue(!after.contentEquals(before));assertTrue(after.none{Color.green(it)>180&&Color.red(it)<40})
        }finally{result.recycle()}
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
