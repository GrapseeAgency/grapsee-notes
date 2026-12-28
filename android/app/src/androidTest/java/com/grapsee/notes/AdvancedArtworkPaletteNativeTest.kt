package com.grapsee.notes

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AdvancedArtworkPaletteNativeTest{
    @Test fun actualArtworkPixelsBecomeSavedPaletteWithoutChangingEditableObjects(){
        val engine=DrawingEngine(DrawingDocument(width=2560,height=1600,transparentPaper=true,paperTexture=false))
        fun rectangle(color:String,x1:Double,x2:Double)=DrawingObject(kind="fill",toolId="fill.solid",shape="rectangle",points=listOf(DrawingPoint(x1,.2),DrawingPoint(x2,.8)),color=color)
        val marks=listOf(rectangle("#CC3322",.1,.5),rectangle("#2244CC",.55,.8),rectangle("#11AA44",.85,.95))
        assertTrue(engine.insertObjects(marks));val before=engine.document.frames
        val render=DrawingRaster.render(engine.document,maxDimension=512)
        val colors=try{
            val pixels=IntArray(render.width*render.height);render.getPixels(pixels,0,render.width,0,0,render.width,render.height)
            AdvancedArtworkPalette.extract(pixels,render.width,render.height,3)
        }finally{render.recycle()}
        assertEquals(listOf("#CC3322","#2244CC","#11AA44"),colors)
        assertTrue(engine.saveAdvancedPalette("Actual painted palette",colors));val id=engine.advancedColourState.savedPalettes.single().id
        assertEquals(colors,engine.advancedColourState.savedPalettes.single().colors)
        assertTrue(engine.applyAdvancedPalette(id));assertEquals(before,engine.document.frames)
        assertEquals(engine.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document)))
    }
}
