package com.grapsee.notes

import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Movie
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Native codec/renderer assertions use only synthetic artwork. The test has
 * no personal files, remote requests, or fixture masquerading as user content. */
@RunWith(AndroidJUnit4::class)
class DrawingStudioMediaTest {
    @Test fun svgImportDrawsActualLocalGeometryAndRejectsExternalFeatures() {
        val xml="""<svg xmlns="http://www.w3.org/2000/svg" width="64" height="48" viewBox="0 0 64 48"><rect x="4" y="4" width="30" height="20" fill="#E7C781"/><path d="M5 30 L45 10 L60 38 Z" fill="#355A31"/></svg>"""
        val bitmap=StudioMedia.simpleSvg(xml.toByteArray())
        try{
            assertEquals(64,bitmap.width);assertEquals(48,bitmap.height)
            assertEquals(Color.parseColor("#E7C781"),bitmap.getPixel(8,8))
            assertEquals(Color.TRANSPARENT,bitmap.getPixel(0,0))
            assertEquals(Color.parseColor("#355A31"),bitmap.getPixel(40,29))
        }finally{bitmap.recycle()}
        for(invalid in listOf(
            """<!DOCTYPE svg SYSTEM "https://example.invalid/test"><svg width="10" height="10"/>""",
            """<svg width="16" height="16"><image href="https://example.invalid/external.png"/></svg>""",
            """<svg width="16" height="16"><script>alert(1)</script></svg>"""
        )) assertTrue(runCatching{StudioMedia.simpleSvg(invalid.toByteArray())}.isFailure)
    }
    @Test fun actualDrawingExportsPngEditableProjectAndFlattenedPsd() {
        val engine=DrawingEngine(DrawingDocument(width=120,height=160,background="#181B19",paperTexture=false))
        engine.setBrush(color="#F1D282",size=12.0)
        assertTrue(engine.begin(DrawingPoint(.15,.5)));engine.append(DrawingPoint(.85,.5));assertTrue(engine.end())
        val project=engine.document
        val png=StudioMedia.export(project,"png")
        val bitmap=BitmapFactory.decodeByteArray(png,0,png.size)
        try{
            assertEquals(120,bitmap.width);assertEquals(160,bitmap.height)
            assertNotEquals(Color.parseColor("#181B19"),bitmap.getPixel(60,80))
        }finally{bitmap.recycle()}
        val psd=DrawingPsdCodec.decode(StudioMedia.export(project,"psd"))
        assertEquals(120,psd.width);assertEquals(160,psd.height)
        assertEquals(project,DrawingDocumentCodec.decode(StudioMedia.export(project,"gdraw").toString(Charsets.UTF_8)))
        assertTrue(StudioMedia.export(project,"svg").toString(Charsets.UTF_8).contains("data:image/png;base64,"))
    }
    @Suppress("DEPRECATION")
    @Test fun animationExportContainsActualMultipleFramesAndDurations() {
        val engine=DrawingEngine(DrawingDocument(width=64,height=64,background="#181B19",paperTexture=false))
        engine.setBackground("#AA3322");engine.setFrameDuration(100)
        assertTrue(engine.addFrame());engine.setBrush(color="#FFFFFF",size=12.0);engine.begin(DrawingPoint(.1,.5));engine.append(DrawingPoint(.9,.5));engine.end()
        engine.setFrameDuration(180)
        val gif=StudioMedia.export(engine.document,"gif")
        assertEquals("GIF89a",gif.copyOfRange(0,6).toString(Charsets.US_ASCII))
        val movie=Movie.decodeByteArray(gif,0,gif.size)
        assertNotNull(movie);assertEquals(64,movie.width());assertEquals(64,movie.height())
        assertEquals(280,movie.duration())
        val raster=android.graphics.Bitmap.createBitmap(movie.width(),movie.height(),android.graphics.Bitmap.Config.ARGB_8888)
        try{
            val canvas=android.graphics.Canvas(raster)
            movie.setTime(50);movie.draw(canvas,0f,0f);val first=raster.getPixel(32,32)
            raster.eraseColor(Color.TRANSPARENT);movie.setTime(160);movie.draw(canvas,0f,0f)
            val second=raster.getPixel(32,32)
            assertTrue("Frame 1 has the red background",Color.red(first)>Color.green(first)*2)
            assertTrue("Frame 2 has the user's light brush stroke",Color.green(second)>Color.green(first)+60)
        }finally{raster.recycle()}
    }
}
