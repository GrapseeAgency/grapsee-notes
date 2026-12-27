package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class DrawingPixelToolsTest {
    private val white=0xFFF1F0E8.toInt()
    private val black=0xFF101010.toInt()
    private val green=0xFF558F39.toInt()
    private val red=0xFFFF0000.toInt()
    @Test fun bucketStopsAtClosedInkAndPreservesHoles(){
        val data=IntArray(12*12){white}
        for(i in 2..9){data[2*12+i]=black;data[9*12+i]=black;data[i*12+2]=black;data[i*12+9]=black}
        data[5*12+5]=black
        val result=DrawingPixelTools.floodRegion(data,12,12,4,4,green)!!
        assertEquals(3,result.left);assertEquals(3,result.top);assertEquals(6,result.width);assertEquals(6,result.height)
        assertEquals(35,result.pixels.count{it==green});assertEquals(0,result.pixels[2*6+2])
        val outside=DrawingPixelTools.floodRegion(data,12,12,0,0,green)!!
        assertEquals(0,outside.left);assertEquals(0,outside.top);assertEquals(12,outside.width);assertEquals(12,outside.height)
        assertEquals(0,outside.pixels[4*12+4])
    }
    @Test fun bucketUsesFourConnectivityAndBounds(){
        val p=intArrayOf(white,black,black,white)
        val r=DrawingPixelTools.floodRegion(p,2,2,0,0,green,0)!!
        assertEquals(1,r.width);assertEquals(1,r.height)
        assertNull(DrawingPixelTools.floodRegion(p,2,2,2,0,green))
        assertNull(DrawingPixelTools.floodRegion(p,4096,2,0,0,green))
    }
    private fun pixelMark(tool:String,shape:String,points:List<DrawingPoint>)=
        DrawingObject(kind="blend",toolId=tool,points=points,color="#00FF00",size=24.0,shape=shape)
    @Test fun realBlurChangesExistingAlphaWithoutPaintingSelectedColor(){
        val a=IntArray(64*64);a[32*64+32]=red
        val mark=pixelMark("blend.soften","pixel-blur",listOf(DrawingPoint(32.0/63,32.0/63)))
        val previous=a.copyOf()
        assertTrue(DrawingPixelTools.applyBlend(a,64,64,64,mark))
        assertNotEquals(previous[32*64+32],a[32*64+32]);assertTrue(a.count{it!=0}>1)
        assertTrue(a.all{((it ushr 8) and 255)==0})
        val replay=previous.copyOf();DrawingPixelTools.applyBlend(replay,64,64,64,mark);assertArrayEquals(a,replay)
        val blank=IntArray(64*64);assertFalse(DrawingPixelTools.applyBlend(blank,64,64,64,mark));assertTrue(blank.all{it==0})
    }
    @Test fun smudgeMovesExistingRedIntoNeighborAndLeavesFarPixelsAlone(){
        val a=IntArray(64*64)
        for(y in 26..38)for(x in 14..16)a[y*64+x]=red
        val before=a.copyOf()
        val mark=pixelMark("blend.smudge","pixel-smudge",listOf(DrawingPoint(15.0/63,32.0/63),DrawingPoint(35.0/63,32.0/63)))
        assertTrue(DrawingPixelTools.applyBlend(a,64,64,64,mark))
        assertTrue(a.indices.any{i->i%64>16&&before[i]==0&&a[i]!=0})
        assertTrue(a.all{((it ushr 8) and 255)==0});assertEquals(0,a[63*64+63])
        val legacy=before.copyOf();assertFalse(DrawingPixelTools.applyBlend(legacy,64,64,64,mark.copy(shape="")));assertArrayEquals(before,legacy)
    }
    @Test fun genuineBrushPacksAndDistinctProfiles(){
        assertEquals(listOf("pencil.graphite","pencil.mechanical","ink.fine","ink.brush","erase.hard","erase.soft","paint.watercolour","paint.oil"),
            DrawingCatalog.brushTools("Essential").map{it.id})
        for(family in DrawingCatalog.families){val tools=DrawingCatalog.brushTools(family);assertTrue(tools.isNotEmpty());assertTrue(tools.none{it.kind=="action"})}
        assertEquals(1.0,DrawingBrushProfiles.profile("pencil.mechanical").alpha,0.0)
        val strokes=DrawingCatalog.tools.filter{it.kind=="stroke"}
        assertEquals(strokes.size,strokes.map{DrawingBrushProfiles.profile(it.id)}.toSet().size)
    }
}
