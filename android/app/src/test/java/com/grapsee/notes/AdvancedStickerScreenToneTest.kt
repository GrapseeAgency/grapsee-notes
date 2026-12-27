package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.abs

class AdvancedStickerScreenToneTest {
    @Test fun capturedMarksAreEditableAndPrivateAcrossDifferentCanvasAspects(){
        val ink=DrawingObject(points=listOf(DrawingPoint(.25,.25,.35,.2,0.0),DrawingPoint(.5,.75,.9,.4,12.0)),size=4.0)
        val vector=AdvancedVector.mark(GeometryRegion(listOf(DrawingGeometry.shape("rectangle",GeometryRect(.25,.25,.25,.5)))),AdvancedVectorStyle(fillColor="#228833",strokeWidth=2.0,dash=listOf(4.0,6.0)))
        val marker=DrawingObject(kind="text",toolId="text.insert",points=listOf(DrawingPoint(.1,.1)),text="PRIVATE UNSELECTED")
        val layer=DrawingLayer(objects=listOf(ink,vector,marker))
        val src=DrawingEngine(DrawingDocument(title="DO NOT EXPORT NOTE TITLE",width=400,height=200,frames=listOf(DrawingFrame(layers=listOf(layer)))))
        assertTrue(src.selectAdvancedObject(ink.id));assertTrue(src.selectAdvancedObject(vector.id,true))
        val before=src.document;val encoded=AdvancedSticker.capture(src,"Artist sticker").encode();assertEquals(before,src.document)
        assertFalse(String(encoded).contains("PRIVATE UNSELECTED"));assertFalse(String(encoded).contains("DO NOT EXPORT"))
        val sticker=AdvancedSticker.decode(encoded);assertEquals(listOf(ink,vector),sticker.marks)
        val preview=sticker.previewArtwork;assertEquals(256,preview.width);assertEquals(256,preview.height);assertEquals(2,preview.activeLayer.objects.size);assertEquals(true,preview.transparentPaper)
        val dest=DrawingEngine(DrawingDocument(width=200,height=400));val original=dest.document
        assertTrue(sticker.insert(dest));val marks=dest.document.activeLayer.objects
        assertEquals(2,marks.size);assertEquals(setOf(marks[0].id,marks[1].id),dest.selection)
        assertNotEquals(ink.id,marks[0].id);assertEquals(ink.id,marks[0].sourceStrokeId)
        val pts=marks[0].points;assertEquals(100.0,(pts[1].x-pts[0].x)*200,1e-7);assertEquals(100.0,(pts[1].y-pts[0].y)*400,1e-7)
        assertEquals(ink.points[0].pressure,pts[0].pressure,0.0);assertEquals(ink.points[1].elapsedMs,pts[1].elapsedMs)
        assertEquals(4.0,marks[0].size,1e-9);assertEquals(vector.advancedVectorStyle,marks[1].advancedVectorStyle)
        assertEquals(marks,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(dest.document)).activeLayer.objects)
        assertTrue(dest.undo());assertEquals(original,dest.document);assertTrue(dest.redo());assertEquals(marks,dest.document.activeLayer.objects)
        assertTrue(sticker.insert(dest));assertEquals(4,dest.document.activeLayer.objects.map{it.id}.distinct().size)
    }
    @Test fun captureRejectsContextAndInvalidInputWithoutChangingArtwork(){
        val ink=DrawingObject(points=listOf(DrawingPoint(.3,.4)));val layer=DrawingLayer(objects=listOf(ink));val e=DrawingEngine(DrawingDocument(frames=listOf(DrawingFrame(layers=listOf(layer)))))
        assertTrue(runCatching{AdvancedSticker.capture(e,"Empty")}.isFailure)
        assertTrue(e.selectAdvancedObject(ink.id));val raw=AdvancedSticker.capture(e,"Stamp");val bytes=raw.encode()
        val duplicate=String(bytes).replaceFirst("{","{\"format\":\"other\",");assertTrue(runCatching{AdvancedSticker.decode(duplicate.toByteArray())}.isFailure)
        assertTrue(runCatching{AdvancedSticker.decode(ByteArray(AdvancedSticker.maximumBytes+1))}.isFailure)
        val blocked=DrawingEngine(DrawingDocument(frames=listOf(DrawingFrame(layers=listOf(layer.copy(locked=true))))));val before=blocked.document
        assertFalse(raw.insert(blocked));assertEquals(before,blocked.document);assertFalse(blocked.canUndo)
        val m=DrawingEngine(DrawingDocument(frames=listOf(DrawingFrame(layers=listOf(layer.copy(opacity=.5))))));assertTrue(m.selectAdvancedObject(ink.id));assertTrue(runCatching{AdvancedSticker.capture(m,"No flatten")}.isFailure)
    }
    @Test fun trueScreenCoverageFrequencyAngleAlphaAndUnchangedOriginalInk(){
        val gray=0xff808080.toInt();val n=96
        fun image(t:AdvancedScreenTone):IntArray=IntArray(n*n){gray}.also{assertTrue(t.apply(it,n,n))}
        val black=0xff000000.toInt();val white=0xffffffff.toInt()
        val line=AdvancedScreenTone("lines",12.0,0.0,"#000000","#FFFFFF",false)
        val rows=image(line);assertEquals(black,rows[0]);assertEquals(white,rows[6*n]);assertEquals(rows[0],rows[12*n]);assertTrue((0 until n).all{rows[it]==rows[0]})
        val col=image(line.copy(angle=90.0));assertEquals(white,col[6]);assertEquals(black,col[6*n])
        val inks=listOf("dots","lines","cross").map{image(line.copy(pattern=it,angle=22.5))};assertEquals(3,inks.map{it.contentHashCode()}.distinct().size)
        for(ar in inks){val mean=ar.sumOf{(it and 255).toLong()}.toDouble()/ar.size;assertTrue("coverage $mean",abs(mean-128)<3)}
        val p=intArrayOf(0xff101010.toInt(),0x60808080,0x00123456,0xffffffff.toInt());assertTrue(line.copy(preserveInk=true).apply(p,4,1));assertEquals(0xff101010.toInt(),p[0]);assertEquals(0x60,p[1] ushr 24);assertEquals(0x00123456,p[2]);assertEquals(white,p[3])
        val sub=IntArray(8*8){gray};assertTrue(line.apply(sub,8,8,sourceWidth=4096));assertTrue(sub.all{it==gray})
    }
    @Test fun referenceSizedPaperEffectsPersistUndoAndRetainHonestLimits(){
        val e=DrawingEngine(DrawingDocument(width=2560,height=1600));val baseline=e.document
        val s=AdvancedEffectStack(effects=listOf(AdvancedImageEffect("manga-screentone",.8,AdvancedScreenTone("cross",11.0,33.0,"#152023","#FEF5DD",true))))
        assertTrue(e.setAdvancedImageEffects(s));assertEquals(s,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)).activeLayer.advancedImageEffects)
        assertFalse(e.setAdvancedImageEffects(AdvancedEffectStack(effects=listOf(AdvancedImageEffect("restore-learned")))))
        assertFalse(e.setCanvasSize(4096,4096));assertTrue(e.undo());assertEquals(baseline,e.document)
        assertTrue(e.setAdvancedMaterial(AdvancedMaterialOverlay()));assertTrue(e.undo())
        val pixels=IntArray(2560*1600);pixels[0]=0xff808080.toInt();pixels[1]=0x00446688
        assertTrue(AdvancedMaterialEffects.applyEffects(pixels,2560,1600,s));assertNotEquals(0xff808080.toInt(),pixels[0]);assertEquals(0x00446688,pixels[1])
        assertFalse(AdvancedEffectLimits.raster(2560,2000));assertFalse(AdvancedScreenTone(period=0.0).isValid())
        assertFalse(AdvancedImageEffect("grain",1.0,AdvancedScreenTone()).isValid())
    }
}
