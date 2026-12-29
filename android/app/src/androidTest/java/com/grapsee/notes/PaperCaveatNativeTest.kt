package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.security.MessageDigest
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PaperCaveatNativeTest {
    @Test fun actualBundledCaveatFacesRenderDifferentBoldAndSlantedEditableGlyphs(){
        val context=InstrumentationRegistry.getInstrumentation().targetContext
        AdvancedTextRaster.initialize(context)
        val paths=listOf("Caveat-Regular.ttf","Caveat-Bold.ttf")
        val hashes=paths.map{name->context.assets.open("advanced_fonts/caveat/$name").use{it.readBytes()}.let{b->
            MessageDigest.getInstance("SHA-256").digest(b).joinToString(""){(it.toInt() and 255).toString(16).padStart(2,'0')}
        }}
        assertEquals(listOf("271ee7c4a60b1be2ba13a66990e7475c76c982ac6e906c9db25139976282f6b8","b42cc772f3528d9150c29d6051e2ed3fd472ad4e584c73fe1500ee628d6b1ac0"),hashes)
        assertNotNull(AdvancedTextRaster.typeface("caveat",400,false))
        assertNotNull(AdvancedTextRaster.typeface("caveat",700,false))
        assertNull(AdvancedTextRaster.typeface("caveat",500,false))
        fun render(style:AdvancedTextStyle):IntArray{
            val engine=DrawingEngine(DrawingDocument(width=320,height=220))
            assertTrue(engine.insertAdvancedText("Paper lettering",GeometryPoint(30.0,100.0),style))
            val saved=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document))
            val objectValue=saved.activeLayer.objects.single()
            assertEquals(style,objectValue.advancedText)
            val bitmap=Bitmap.createBitmap(320,220,Bitmap.Config.ARGB_8888)
            try{
                AdvancedTextRaster.draw(Canvas(bitmap),objectValue,320,220,320)
                val pixels=IntArray(320*220);bitmap.getPixels(pixels,0,320,0,0,320,220)
                assertTrue(pixels.any{it ushr 24>0});return pixels
            }finally{bitmap.recycle()}
        }
        val regular=AdvancedTextStyle(family="caveat",fontSize=40.0,weight=400,fillColor="#26342D")
        val normal=render(regular);val bold=render(regular.copy(weight=700));val slanted=render(regular.copy(italic=true))
        val fallback=render(regular.copy(family="system-serif"))
        assertFalse(normal.contentEquals(bold));assertFalse(normal.contentEquals(slanted));assertFalse(normal.contentEquals(fallback))
    }
}
