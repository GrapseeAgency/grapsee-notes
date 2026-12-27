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

    @Test fun magicMaskInverseAndRawLayerActualAlpha(){
        val e=engine();e.setBrush(color="#FF0000");assertTrue(e.fillAt(DrawingPoint(.5,.5)))
        assertTrue(e.addLayer("Green ink"));val upper=e.document.activeLayerId
        line(e,"#00FF00",size=42.0)
        val selected=DrawingRaster.magicSelection(e.document,DrawingPoint(.5,.5))
        assertTrue(selected.pixels.count{it!=0} in 100..5000)
        assertTrue(e.setRasterSelection(selected))
        val mask=DrawingRaster.selectionMaskPng(selected,invert=true)
        assertTrue(e.deleteRasterSelection(mask))
        val rendered=DrawingRaster.render(e.document)
        try{assertEquals(Color.RED,rendered.getPixel(64,64))}finally{rendered.recycle()}
        val raw=DrawingRaster.renderLayerForPsd(e.document,upper)
        try{assertEquals(Color.GREEN,raw.getPixel(64,64));assertEquals(0,Color.alpha(raw.getPixel(2,2)))}finally{raw.recycle()}
        assertTrue(e.clearLayerMask())
        val restored=DrawingRaster.render(e.document)
        try{assertEquals(Color.GREEN,restored.getPixel(64,64))}finally{restored.recycle()}
        val region=DrawingRaster.magicSelection(e.document,DrawingPoint(.5,.5))
        assertTrue(e.setRasterSelection(region));val lift=DrawingRaster.prepareRasterLift(e.document,region)
        assertTrue(e.liftRasterSelection(lift.cutBase64,lift.imageBase64,lift.topLeft,lift.bottomRight))
        val liftedInPlace=DrawingRaster.render(e.document)
        try{assertEquals(Color.GREEN,liftedInPlace.getPixel(64,64))}finally{liftedInPlace.recycle()}
        assertTrue(e.transformSelection(dy=.25))
        val moved=DrawingRaster.render(e.document)
        try{assertEquals(Color.RED,moved.getPixel(64,64));assertEquals(Color.GREEN,moved.getPixel(64,96))}finally{moved.recycle()}
        assertTrue(e.undo());assertTrue(e.undo())
        val undone=DrawingRaster.render(e.document)
        try{assertEquals(Color.GREEN,undone.getPixel(64,64));assertEquals(Color.RED,undone.getPixel(64,96))}finally{undone.recycle()}
    }
    @Test fun layerToneAdjustableAndTransparentPngPhysicalDensity(){
        val e=engine();assertTrue(e.setTransparentPaper(true));line(e,"#FF0000",size=52.0);assertTrue(e.setResolution(600))
        assertTrue(e.setLayerEffect("grayscale",.5));val half=DrawingRaster.render(e.document)
        try{
            val middle=half.getPixel(64,64);assertTrue(Color.red(middle)>Color.green(middle));assertTrue(Color.green(middle)>0)
            assertEquals(0,Color.alpha(half.getPixel(1,1)))
        }finally{half.recycle()}
        assertTrue(e.setLayerEffect("grayscale",1.0));val full=DrawingRaster.render(e.document)
        try{val p=full.getPixel(64,64);assertEquals(Color.red(p),Color.green(p));assertEquals(Color.green(p),Color.blue(p))}finally{full.recycle()}
        val bytes=DrawingRaster.png(e.document);val buffer=java.nio.ByteBuffer.wrap(bytes);var pos=8;var density=0
        while(pos+12<=bytes.size){val n=buffer.getInt(pos);val name=String(bytes,pos+4,4,Charsets.US_ASCII)
            if(name=="pHYs"){density=buffer.getInt(pos+8);assertEquals(density,buffer.getInt(pos+12));assertEquals(1,bytes[pos+16].toInt());break}
            pos+=12+n
        }
        assertEquals(23622,density)
        val decoded=BitmapFactory.decodeByteArray(bytes,0,bytes.size)
        try{assertEquals(0,Color.alpha(decoded.getPixel(1,1)));assertTrue(Color.alpha(decoded.getPixel(64,64))>0)}finally{decoded.recycle()}
        // Actual learned effect goes through the same native document
        // compositor as the live canvas/export, not an isolated mock.
        val photo=DrawingEngine(DrawingDocument(width=64,height=64,transparentPaper=true))
        val clean=IntArray(4096);val noisy=IntArray(4096);var state=12345L
        for(y in 0 until 64)for(x in 0 until 64){
            val i=y*64+x;val c=if(y in 20..22 && x in 8..56)235 else (if(x<32)50 else 185)+y/8
            state=(state*1664525L+1013904223L) and 0xffffffffL
            val n=(c+((state ushr 16)%33L).toInt()-16).coerceIn(0,255);clean[i]=c;noisy[i]=Color.rgb(n,n,n)
        }
        val raster=android.graphics.Bitmap.createBitmap(noisy,64,64,android.graphics.Bitmap.Config.ARGB_8888)
        val encoded=try{java.io.ByteArrayOutputStream().use{out->assertTrue(raster.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out));java.util.Base64.getEncoder().encodeToString(out.toByteArray())}}finally{raster.recycle()}
        assertTrue(photo.insertImage(encoded,DrawingPoint(0.0,0.0),DrawingPoint(1.0,1.0)))
        fun error():Int{
            val rendered=DrawingRaster.render(photo.document);try{val pixels=IntArray(4096);rendered.getPixels(pixels,0,64,0,0,64,64)
                return pixels.indices.sumOf{val d=(pixels[it] and 255)-clean[it];d*d}
            }finally{rendered.recycle()}
        }
        val beforeNoise=error();assertTrue(photo.setLayerEffect("learned-denoise",1.0));val afterNoise=error()
        assertTrue("Actual native image denoising improves the held-out fixture",afterNoise<beforeNoise/2)

    }
    @Test fun editableSvgFilledPathAndStickerRenderRealDistinctPixels(){
        val e=engine();assertTrue(e.setTransparentPaper(true))
        val shape=DrawingObject(kind="path",toolId="path.pen",shape="svg-fill",color="#FF2211",
            points=listOf(DrawingPoint(.1,.1),DrawingPoint(.7,.1),DrawingPoint(.4,.6)))
        assertTrue(e.insertObjects(listOf(shape)))
        val initial=DrawingRaster.render(e.document)
        try{assertEquals(Color.rgb(255,34,17),initial.getPixel(51,36));assertEquals(0,Color.alpha(initial.getPixel(116,116)))}finally{initial.recycle()}
        e.setBrush(color="#55CC88",size=32.0);e.selectTool("material.sticker");e.begin(DrawingPoint(.8,.8));assertTrue(e.end())
        val actual=DrawingRaster.render(e.document)
        try{assertTrue(Color.alpha(actual.getPixel(102,102))>0);assertEquals(Color.rgb(255,34,17),actual.getPixel(51,36))}finally{actual.recycle()}
    }
}
