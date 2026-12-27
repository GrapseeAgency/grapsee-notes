package com.grapsee.notes
import java.util.Base64
import org.junit.Assert.*
import org.junit.Test

class AdvancedImportedBrushSourceTest {
    @Test fun measuredInkFromMarkedPaperAndNonintegerPixelBins(){
        val src=intArrayOf(0xff000000.toInt(),0xffffffff.toInt(),0x80ff0000.toInt(),0x00ff0000)
        fun values(s:AdvancedBrushSource)=Base64.getDecoder().decode(s.alpha).map{it.toInt() and 255}
        assertEquals(listOf(255,0,101,0), values(AdvancedBrushSource.fromPixels(src,2,2)))
        assertEquals(listOf(255,255,128,0),values(AdvancedBrushSource.fromPixels(src,2,2,true)))
        val line=IntArray(193){-1};line[1]=0xff000000.toInt();val source=AdvancedBrushSource.fromPixels(line,193,1)
        assertEquals(96,source.width);assertEquals(1,source.height);assertEquals(127,values(source)[0]);assertTrue(values(source).drop(1).all{it==0})
        assertTrue(runCatching{AdvancedBrushSource.fromPixels(intArrayOf(-1),1,1)}.isFailure)
        assertFalse(AdvancedBrushSource(96,96,"AA==").isValid());assertFalse(AdvancedBrushSource(1,1,"//==").isValid())
    }
    @Test fun asymmetricShapeWrapTextureAndStrokeSnapshotSurviveEditing(){
        val src=IntArray(16*16){i->if(i%16<8 && i/16 in 2..13)0xff000000.toInt() else -1}
        val source=AdvancedBrushSource.fromPixels(src,16,16)
        val s=AdvancedBrushSettings(shape="round-hard",hardness=.5,tipSource=source)
        fun mask(v:AdvancedBrushSettings)=AdvancedBrushRaster.tipMask(v,side=16)
        val a=mask(s);assertEquals(255,a[8*16+2]);assertEquals(0,a[8*16+13])
        val b=mask(s.copy(flipX=true));assertEquals(0,b[8*16+2]);assertEquals(255,b[8*16+13])
        val tex=AdvancedBrushSource.fromPixels(intArrayOf(0xff000000.toInt(),-1),2,1)
        val tile=mask(s.copy(textureEnabled=true,textureScale=.25,textureSource=tex))
        assertNotEquals(tile[8*16+0],tile[8*16+2]);assertEquals(tile[8*16+0],tile[8*16+4]);assertTrue(tile[8*16+4]>tile[8*16+6])
        val e=DrawingEngine();assertTrue(e.selectAdvancedBrush("advanced.studio-pencil"));assertTrue(e.updateAdvancedBrushSettings(s))
        assertTrue(e.begin(DrawingPoint(.2,.2)));e.append(DrawingPoint(.7,.6));assertTrue(e.end());val mark=e.document.activeLayer.objects.single()
        val edit=s.copy(tipSource=null,textureSource=tex,textureEnabled=true);assertTrue(e.updateAdvancedBrushSettings(edit));assertEquals(s,mark.advancedBrush)
        assertTrue(e.saveAdvancedBrush("Artist grain"));val pack=e.exportAdvancedBrushes(listOf(e.advancedBrushState.selectedId))
        assertEquals(edit,AdvancedBrushCodec.decodePack(pack).profiles.single().settings);assertEquals(s,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)).activeLayer.objects.single().advancedBrush)
    }
}
