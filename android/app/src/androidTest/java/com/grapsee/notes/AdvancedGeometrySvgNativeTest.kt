package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Independent native decode, actual raster compositing, and editable SVG round trip. */
@RunWith(AndroidJUnit4::class)
class AdvancedGeometrySvgNativeTest {
    private fun document(objects:List<DrawingObject>):DrawingDocument {
        val base=DrawingDocument(width=128,height=128,transparentPaper=true,paperTexture=false)
        return base.copy(frames=listOf(base.activeFrame.copy(layers=listOf(base.activeLayer.copy(objects=objects)))))
    }
    @Test fun actualCompoundHoleAndDashRemainEditableAndRenderAfterSvgRoundTrip() {
        val svg="""<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
            <path d="M 12 12 L 76 12 L 76 76 L 12 76 Z M 32 32 L 56 32 L 56 56 L 32 56 Z" fill="#315F42" fill-rule="evenodd" stroke="none"/>
            <path d="M 8 100 L 120 100" fill="none" stroke="#C85038" stroke-width="4" stroke-linecap="butt" stroke-dasharray="8 8"/>
        </svg>""".trimIndent().toByteArray(Charsets.UTF_8)
        val objects=DrawingEditableSvg.decode(svg,128,128)
        assertEquals(2,objects.size)
        val fill=objects.single{it.advancedVectorStyle?.fillColor!=null}
        val dash=objects.single{it.advancedVectorStyle?.strokeColor!=null}
        assertEquals(2,fill.vectorRegion!!.contours.size)
        assertTrue(fill.vectorRegion!!.contours.all{it.closed})
        assertEquals(listOf(8.0,8.0),dash.advancedVectorStyle!!.dash)
        assertEquals("butt",dash.advancedVectorStyle!!.lineCap)
        assertFalse(dash.vectorRegion!!.contours.single().closed)
        val doc=document(objects)
        assertTrue(doc.isValid())
        fun assertPixels(bitmap:Bitmap){
            assertEquals(128,bitmap.width);assertEquals(128,bitmap.height)
            for((x,y) in listOf(20 to 20,64 to 62,40 to 20,20 to 64))assertEquals("Ring at $x,$y",Color.parseColor("#315F42"),bitmap.getPixel(x,y))
            for((x,y) in listOf(40 to 40,50 to 48,90 to 25,2 to 2))assertEquals("Actual transparent hole/outside at $x,$y",0,Color.alpha(bitmap.getPixel(x,y)))
            for(x in listOf(12,28,44,60,76,92,108))assertEquals("Real dash at $x",Color.parseColor("#C85038"),bitmap.getPixel(x,100))
            for(x in listOf(20,36,52,68,84,100,116))assertEquals("Real dash gap at $x",0,Color.alpha(bitmap.getPixel(x,100)))
        }
        val initial=DrawingRaster.render(doc,maxDimension=128)
        try {
            assertPixels(initial)
            val encoded=DrawingEditableSvg.export(doc)
            val xml=encoded.toString(Charsets.UTF_8)
            assertTrue(xml.contains("fill-rule=\"evenodd\""));assertTrue(xml.contains("stroke-dasharray=\"8 8\""));assertFalse(xml.contains("<image"))
            val reopened=DrawingEditableSvg.decode(encoded,128,128)
            assertEquals(2,reopened.size);assertTrue(reopened.all{it.vectorRegion!=null})
            val saved=document(reopened)
            assertTrue(saved.isValid())
            val final=DrawingRaster.render(saved,maxDimension=128)
            try {
                assertPixels(final)
                val a=IntArray(128*128);val b=IntArray(a.size)
                initial.getPixels(a,0,128,0,0,128,128);final.getPixels(b,0,128,0,0,128,128)
                assertArrayEquals("Native editable roundtrip should preserve this integer-coordinate fixture exactly",a,b)
            }finally{final.recycle()}
        }finally{initial.recycle()}
    }
}
