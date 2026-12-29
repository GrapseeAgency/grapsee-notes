package com.grapsee.notes

import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.nio.ByteBuffer
import java.util.Base64
import java.util.zip.CRC32
import java.util.zip.DeflaterOutputStream
import java.util.zip.InflaterInputStream
import org.junit.Assert.*
import org.junit.Test

class PaperDrawingArtFlowTest {
    /** Android Gradle's unit-test boot classpath has no java.desktop. Make
     * the very same real 4×2 RGBA test stamp using portable java.base I/O.
     * Seven pixels are transparent; pixel (1,0) is exactly #80EA7D88 ARGB. */
    private fun transparentStampPng():ByteArray {
        val scanlines=ByteArray(2*(1+4*4)).apply {
            // Each row starts with PNG filter 0, then RGBA pixels.
            this[5]=0xea.toByte();this[6]=0x7d;this[7]=0x88.toByte();this[8]=0x80.toByte()
        }
        val packed=ByteArrayOutputStream().also{raw->DeflaterOutputStream(raw).use{it.write(scanlines)}}.toByteArray()
        // Verify the compressed bytes actually unpack to the expected alpha
        // and RGBA order, with fully transparent pixels elsewhere.
        val decoded=InflaterInputStream(packed.inputStream()).use{it.readBytes()}
        assertArrayEquals(byteArrayOf(0,0,0,0,0,0xea.toByte(),0x7d,0x88.toByte(),0x80.toByte(),0,0,0,0,0,0,0,0,
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0),decoded)
        val output=ByteArrayOutputStream()
        DataOutputStream(output).use{png->
            png.write(byteArrayOf(-119,80,78,71,13,10,26,10))
            fun chunk(type:String,data:ByteArray){
                val tag=type.toByteArray(Charsets.US_ASCII)
                png.writeInt(data.size);png.write(tag);png.write(data)
                png.writeInt(CRC32().apply{update(tag);update(data)}.value.toInt())
            }
            chunk("IHDR",ByteBuffer.allocate(13).putInt(4).putInt(2).put(byteArrayOf(8,6,0,0,0)).array())
            chunk("IDAT",packed)
            chunk("IEND",byteArrayOf())
        }
        return output.toByteArray()
    }
    @Test fun actualStickerPlacementUsesPngAlphaRealSizeOpacityAndLatestStrokeAngle() {
        val engine=DrawingEngine(paperDrawingDocument(false))
        assertTrue(engine.begin(DrawingPoint(.2,.15)))
        engine.append(DrawingPoint(.2,.8))
        assertTrue(engine.end())
        val before=engine.document
        val png=transparentStampPng()
        // Validate the actual portable PNG with the production image parser
        // before asserting placement, encoded-byte identity and Undo below.
        assertTrue(AdvancedMaterialImage("Transparent test stamp",4,2,Base64.getEncoder().encodeToString(png)).isValid())
        val stamp=PaperCatStamp("fixture","Transparent test stamp",4,2)
        val placed=paperCatStampMark(before,stamp,png,148.0,.97,true)
        assertTrue(placed.isValid())
        assertEquals(.97,placed.opacity,1e-8)
        assertEquals(90.0,placed.rotation,1e-6)
        assertEquals(148.0,(placed.points[1].x-placed.points[0].x)*before.width,1e-6)
        assertEquals(74.0,(placed.points[1].y-placed.points[0].y)*before.height,1e-6)
        assertArrayEquals(png,java.util.Base64.getDecoder().decode(placed.imageBase64))
        assertTrue(engine.insertObjects(listOf(placed)))
        assertEquals(placed,engine.document.activeLayer.objects.last())
        assertEquals(engine.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document)))
        assertTrue(engine.undo())
        assertEquals(before,engine.document)
        assertEquals(listOf("k0","k1","k2","k3","k6","k7","k5","k8"),paperCatStamps.map{it.key})
    }
    @Test fun genuineEffectPreviewDoesNotModifySourceAndCommitIsReversible() {
        val engine=DrawingEngine(paperDrawingDocument(false))
        assertTrue(engine.begin(DrawingPoint(.1,.1)))
        engine.append(DrawingPoint(.6,.4));assertTrue(engine.end())
        val baseline=engine.document
        val draft=AdvancedEffectStack(adjustments=AdvancedImageAdjustments(exposure=.3,contrast=.14,saturation=.24,temperature=.06))
        val original=paperEffectDocument(baseline,null)
        val edited=paperEffectDocument(baseline,draft)
        assertNull(original.activeLayer.advancedImageEffects)
        assertEquals(draft,edited.activeLayer.advancedImageEffects)
        assertEquals(original.activeLayer.objects,edited.activeLayer.objects)
        assertEquals(baseline,engine.document)
        assertTrue(engine.setAdvancedImageEffects(draft))
        assertEquals(edited,engine.document)
        assertTrue(engine.undo())
        assertEquals(baseline,engine.document)
    }
}
