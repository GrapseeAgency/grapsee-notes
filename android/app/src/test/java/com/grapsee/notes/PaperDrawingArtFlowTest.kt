package com.grapsee.notes

import java.awt.image.BufferedImage
import java.io.ByteArrayOutputStream
import javax.imageio.ImageIO
import org.junit.Assert.*
import org.junit.Test

class PaperDrawingArtFlowTest {
    @Test fun actualStickerPlacementUsesPngAlphaRealSizeOpacityAndLatestStrokeAngle() {
        val engine=DrawingEngine(paperDrawingDocument(false))
        assertTrue(engine.begin(DrawingPoint(.2,.15)))
        engine.append(DrawingPoint(.2,.8))
        assertTrue(engine.end())
        val before=engine.document
        val png=ByteArrayOutputStream().also{out->
            val image=BufferedImage(4,2,BufferedImage.TYPE_INT_ARGB)
            image.setRGB(1,0,0x80EA7D88.toInt())
            assertTrue(ImageIO.write(image,"png",out))
        }.toByteArray()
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
