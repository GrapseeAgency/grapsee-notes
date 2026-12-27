package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.IOException

class DrawingLayeredPsdTest {
    private fun pixel(w:Int,h:Int,color:IntArray)=DrawingRgbaRaster(w,h,ByteArray(w*h*4){i->color[i%4].toByte()})
    private fun create():DrawingLayeredPsd{
        val mask=DrawingPsdMask(1,1,2,2,byteArrayOf(0,64,127,255.toByte()),0)
        return DrawingLayeredPsd(64,64,listOf(
            DrawingPsdLayer("Paper",raster=pixel(64,64,intArrayOf(11,22,33,255))),
            DrawingPsdLayer("নদী",3,4,pixel(5,6,intArrayOf(220,40,60,160)),opacity=173,blendMode="multiply",groups=listOf("Art","Ink"),mask=mask),
            DrawingPsdLayer("Hidden",7,8,pixel(2,3,intArrayOf(20,130,240,255)),visible=false,locked=true,blendMode="screen",groups=listOf("Art"))),
            pixel(64,64,intArrayOf(11,22,33,255)))
    }
    @Test fun independentLayersGroupsMasksOpacityAndUnicodeRoundTrip(){
        val doc=create();val encoded=DrawingLayeredPsdCodec.encode(doc);val result=DrawingLayeredPsdCodec.decode(encoded)
        assertEquals(listOf("Paper","নদী","Hidden"),result.layers.map{it.name})
        assertEquals(64,result.width);assertEquals(64,result.height)
        for(i in doc.layers.indices){
            val a=doc.layers[i];val b=result.layers[i]
            assertEquals(a.left,b.left);assertEquals(a.top,b.top);assertEquals(a.visible,b.visible);assertEquals(a.locked,b.locked)
            assertEquals(a.opacity,b.opacity);assertEquals(a.blendMode,b.blendMode);assertEquals(a.groups,b.groups)
            assertEquals(a.raster!!.width,b.raster!!.width);assertEquals(a.raster.height,b.raster.height)
            assertArrayEquals(a.raster.rgba,b.raster.rgba)
        }
        val expected=doc.layers[1].mask!!;val actual=result.layers[1].mask!!
        assertEquals(expected.left,actual.left);assertEquals(expected.top,actual.top);assertEquals(expected.outside,actual.outside)
        assertArrayEquals(expected.values,actual.values)
        assertArrayEquals(encoded,DrawingLayeredPsdCodec.encode(result.copy(composite=doc.composite)))
    }
    @Test fun flattenedRgbPsdRetainsActualPixelsAndAlpha(){
        val input=pixel(64,64,intArrayOf(80,90,100,128))
        val doc=DrawingLayeredPsdCodec.decode(DrawingPsdCodec.encode(input))
        assertEquals(1,doc.layers.size);assertArrayEquals(input.rgba,doc.layers.single().raster!!.rgba)
    }
    @Test fun malformedAndUnsupportedNeverReturnPartialProject(){
        val good=DrawingLayeredPsdCodec.encode(create())
        for(length in listOf(0,25,50,150,300))assertThrows(IOException::class.java){DrawingLayeredPsdCodec.decode(good.copyOf(length))}
        val broken=good.copyOf();broken[13]=127 // malicious height
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.decode(broken)}
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(create().copy(layers=listOf(DrawingPsdLayer("Bad",blendMode="unsupported"))))}
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(create().copy(width=3000,height=1800))}
        val oversized=good.copyOf();oversized[14]=0;oversized[15]=0;oversized[16]=11;oversized[17]=184.toByte() // width=3000
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.decode(oversized)}

        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(create().copy(layers=listOf(DrawingPsdLayer("Off canvas",63,0,pixel(2,2,intArrayOf(0,0,0,255))))))}
    }
    @Test fun realPackBitsLayerChannelsDecodeIndependentFixture(){
        // Minimal independent PSD v1 binary fixture: one 2x2 layer, four
        // separate RLE channel scanlines, actual raw merged RGB.
        fun build(block:DataOutputStream.()->Unit)=ByteArrayOutputStream().also{o->DataOutputStream(o).use{it.block()}}.toByteArray()
        fun recordPlane(value:Int)=build{writeShort(1);writeShort(2);writeShort(2);repeat(2){writeByte(255);writeByte(value)}}
        val channels=listOf(-1 to 128,0 to 210,1 to 40,2 to 90).map{it.first to recordPlane(it.second)}
        val extra=build{writeInt(0);writeInt(0);writeByte(3);writeBytes("RLE")}
        val info=build{
            writeShort(1);writeInt(0);writeInt(0);writeInt(2);writeInt(2);writeShort(channels.size)
            for((id,b) in channels){writeShort(id);writeInt(b.size)}
            writeBytes("8BIM");writeBytes("norm");writeByte(255);writeByte(0);writeByte(0);writeByte(0)
            writeInt(extra.size);write(extra);for((_,plane) in channels)write(plane)
        }
        val outer=build{writeInt(info.size+(info.size%2));write(info);if(info.size%2!=0)writeByte(0);writeInt(0)}
        val data=build{writeBytes("8BPS");writeShort(1);write(ByteArray(6));writeShort(3);writeInt(2);writeInt(2);writeShort(8);writeShort(3)
            writeInt(0);writeInt(0);writeInt(outer.size);write(outer);writeShort(0)
            repeat(4){writeByte(210)};repeat(4){writeByte(40)};repeat(4){writeByte(90)}}
        val decoded=DrawingLayeredPsdCodec.decode(data);assertEquals("RLE",decoded.layers.single().name)
        val expected=pixel(2,2,intArrayOf(210,40,90,128))
        assertArrayEquals(expected.rgba,decoded.layers.single().raster!!.rgba)
    }
    @Test fun actualClippingAndTransparencyOnlyLockRecords(){
        val base=pixel(64,64,intArrayOf(20,40,70,128));val top=pixel(16,16,intArrayOf(255,3,7,255))
        val stack=listOf(DrawingPsdLayer("Base",raster=base,groups=listOf("Art")),DrawingPsdLayer("Clipped",2,3,top,groups=listOf("Art"),clipping=true,alphaLock=true))
        val doc=DrawingLayeredPsd(64,64,stack,base);val bytes=DrawingLayeredPsdCodec.encode(doc);val decoded=DrawingLayeredPsdCodec.decode(bytes)
        assertFalse(decoded.layers[0].clipping);assertTrue(decoded.layers[1].clipping);assertTrue(decoded.layers[1].alphaLock);assertFalse(decoded.layers[1].locked);assertEquals(listOf("Art"),decoded.layers[1].groups)
        assertArrayEquals(top.rgba,decoded.layers[1].raster!!.rgba);assertArrayEquals(base.rgba,decoded.layers[0].raster!!.rgba)
        assertArrayEquals(bytes,DrawingLayeredPsdCodec.encode(decoded.copy(composite=base)))
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(doc.copy(layers=listOf(stack[1])))}
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(doc.copy(layers=listOf(stack[0],stack[1].copy(groups=listOf("Other")))))}
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(doc.copy(layers=listOf(stack[0],DrawingPsdLayer("Outside"),stack[1].copy(clipping=false))))}
    }
    @Test fun clippingOrphanAfterRealReorderOrDeletionCannotBindToSyntheticPaper(){
        val e=DrawingEngine(DrawingDocument(width=64,height=64,transparentPaper=false));val base=e.document.activeLayerId
        assertTrue(e.addLayer("Clipped"));val clip=e.document.activeLayerId;assertTrue(e.setLayerClipping(clip,true));val original=e.document
        assertEquals(listOf(base,clip),DrawingLayeredPsdCodec.validatedSourceLayers(original).map{it.id})
        assertTrue(e.reorderLayer(clip,0));val reordered=e.document;assertTrue(reordered.isValid());assertEquals(false,reordered.transparentPaper)
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.validatedSourceLayers(reordered)};assertEquals(reordered,e.document)
        assertTrue(e.undo());assertEquals(original,e.document);assertTrue(e.removeLayer(base));val removed=e.document
        assertTrue(removed.isValid());assertEquals(false,removed.transparentPaper);assertEquals(true,removed.activeLayer.clippingMask)
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.validatedSourceLayers(removed)};assertEquals(removed,e.document);assertTrue(e.undo());assertEquals(original,e.document)
    }
}
