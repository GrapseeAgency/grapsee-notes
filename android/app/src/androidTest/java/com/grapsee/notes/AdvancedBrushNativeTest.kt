package com.grapsee.notes

import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AdvancedBrushNativeTest{
    @Test fun actualAdvancedPreviewAndGlobalOpacity(){
        val engine=DrawingEngine(DrawingDocument(width=192,height=128,transparentPaper=true))
        assertTrue(engine.selectAdvancedBrush("advanced.soft-round"))
        val base=engine.advancedBrushState.selectedProfile.settings.copy(size=44.0,opacity=.25,flow=.98,spacing=.06,grainStrength=0.0,textureEnabled=false,pressureSize=0.0)
        assertTrue(engine.updateAdvancedBrushSettings(base));engine.setBrush(color="#D8BE84")
        assertTrue(engine.begin(DrawingPoint(.13,.4,1.0,0.0,0.0)));engine.append(DrawingPoint(.85,.4,1.0,0.0,460.0));assertTrue(engine.end())
        val image=DrawingRaster.render(engine.document)
        try{
            val pixels=IntArray(image.width*image.height);image.getPixels(pixels,0,image.width,0,0,image.width,image.height)
            val highest=pixels.maxOf{Color.alpha(it)}
            assertTrue("Actual overlapping dabs stay at one stroke opacity",highest in 51..65)
            assertEquals(0,Color.alpha(image.getPixel(2,2)))
        }finally{image.recycle()}
        val a=engine.advancedBrushState.selectedProfile
        val b=a.copy(settings=a.settings.copy(shape="diamond",hardness=.96,roundness=.46,textureEnabled=true,textureKind="canvas",grainStrength=.7))
        val first=DrawingRaster.advancedBrushPreview(a,240,128,"pressure")!!
        val second=DrawingRaster.advancedBrushPreview(b,240,128,"pressure")!!
        try{
            val f=IntArray(first.width*first.height);val s=IntArray(f.size)
            first.getPixels(f,0,first.width,0,0,first.width,first.height);second.getPixels(s,0,second.width,0,0,second.width,second.height)
            assertTrue(f.any{Color.alpha(it)>0});assertTrue(s.any{Color.alpha(it)>0})
            assertTrue(f.indices.count{f[it]!=s[it]}>200)
        }finally{first.recycle();second.recycle()}
    }
}
