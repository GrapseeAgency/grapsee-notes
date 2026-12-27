package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject

class DrawingLogicalFeaturesTest {
    private val png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
    @Test fun magicRegionRefineMaskUndoAndLayerIndependence(){
        val e=DrawingEngine(DrawingDocument(width=128,height=128))
        e.setBrush(color="#882233");e.fillAt(DrawingPoint(.5,.5));val first=e.document.activeLayer
        assertTrue(e.addLayer("Ink"));e.setBrush(color="#BBCCDD");e.fillAt(DrawingPoint(.5,.5))
        val before=e.document
        val white=-1;val black=0xFF000000.toInt()
        val pixels=IntArray(9*9){black}
        for(y in 3..5)for(x in 3..5)pixels[y*9+x]=white
        pixels[0]=white // disconnected same-color object must NOT be selected
        val selected=DrawingPixelTools.selectRegion(pixels,9,9,4,4,0)!!
        assertEquals(9,selected.pixels.count{it!=0});assertEquals(0,selected.pixels[0])
        assertTrue(e.setRasterSelection(selected));assertTrue(e.refineRasterSelection(1))
        assertEquals(25,e.rasterSelection!!.pixels.count{it!=0})
        assertTrue(e.refineRasterSelection(-1));assertArrayEquals(selected.pixels,e.rasterSelection!!.pixels)
        assertFalse(e.maskSelection("bad png"));assertEquals(before,e.document)
        assertTrue(e.maskSelection(png));assertEquals(png,e.document.activeLayer.rasterMaskBase64)
        assertEquals(first,e.document.activeFrame.layers.first());assertNull(e.rasterSelection)
        assertTrue(e.undo());assertEquals(before,e.document)
        assertTrue(e.setRasterSelection(selected));assertTrue(e.deleteRasterSelection(png))
        assertTrue(e.clearLayerMask());assertNull(e.document.activeLayer.rasterMaskBase64)
        val source=IntArray(81){i->if(i/9 in 3..5&&i%9 in 3..5)0x80AA0044.toInt() else 0}
        val hidden=source.copyOf().also{it[4*9+4]=0}
        val actual=DrawingPixelTools.liftRegion(source,9,9,selected,hidden)!!
        assertEquals(3,actual.left);assertEquals(3,actual.top);assertEquals(8,actual.cut.count{it==-1})
        assertEquals(0,actual.image[4]);assertEquals(128,actual.image.first() ushr 24)
        assertNull(DrawingPixelTools.liftRegion(IntArray(81),9,9,selected))
        val beforeLift=e.document;assertTrue(e.setRasterSelection(selected))
        assertTrue(e.liftRasterSelection(png,png,DrawingPoint(.3,.3),DrawingPoint(.6,.6)))
        assertEquals(listOf("region-cut","region-lift"),e.document.activeLayer.objects.takeLast(2).map{it.shape})
        val cut=e.document.activeLayer.objects[e.document.activeLayer.objects.size-2]
        val lifted=e.document.activeLayer.objects.last();assertEquals(setOf(lifted.id),e.selection)
        assertTrue(e.transformSelection(dx=.1));assertEquals(cut,e.document.activeLayer.objects[e.document.activeLayer.objects.size-2])
        assertTrue(e.undo());assertTrue(e.undo());assertEquals(beforeLift,e.document)

    }
    @Test fun swatchesWorkspaceTextDpiAndLegacyProjectRoundTrip(){
        val e=DrawingEngine();e.setBrush(color="#446688",size=35.0);e.setSecondaryColor("#DDCCAA")
        assertTrue(e.addSwatch("#aabbcc"));assertTrue(e.addSwatch("#AABBCC"));assertEquals(listOf("#AABBCC"),e.document.swatches)
        assertTrue(e.setResolution(600));assertFalse(e.setResolution(10));assertEquals(600,e.document.resolutionDpi)
        assertTrue(e.setTransparentPaper(true));assertTrue(e.setGestureSettings(false,true))
        e.setGuide(DrawingGuide("grid",.1,true));assertTrue(e.saveWorkspacePreset("Manga"))
        val preset=e.document.workspacePresets!!.single()
        e.selectTool("ink.fine");e.setBrush(size=5.0);e.setGuide(DrawingGuide());e.setGestureSettings(true,false)
        assertTrue(e.applyWorkspacePreset(preset.id));assertEquals(35.0,e.brush.size,0.0);assertEquals(false,e.document.fingerDrawing)
        assertTrue(e.insertText("First",fontStyle="mono",fontSize=48.0));val t=e.document.activeLayer.objects.last()
        assertTrue(e.updateText(t.id,"Updated","italic",32.0,DrawingPoint(.4,.6),"#224488"));assertEquals(32.0,e.document.activeLayer.objects.last().size,0.0);assertEquals("#224488",e.document.activeLayer.objects.last().color)
        assertTrue(e.insertDiagramNote("Storyboard note",fontSize=28.0,color="#AA3399"));assertEquals("diagram-note",e.document.activeLayer.objects.last().shape);assertEquals("#AA3399",e.document.activeLayer.objects.last().color);assertEquals("#446688",e.brush.color)
        assertTrue(e.setLayerEffect("autoTone",.5));assertEquals(.5,e.document.activeLayer.effectAmount!!,0.0)
        assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)))
        val old=JSONObject(DrawingDocumentCodec.encode(DrawingDocument()))
        listOf("resolutionDpi","swatches","workspacePresets","fingerDrawing","twoFingerUndo","transparentPaper").forEach{old.remove(it)}
        val layer=old.getJSONArray("frames").getJSONObject(0).getJSONArray("layers").getJSONObject(0)
        listOf("rasterMaskBase64","effect","effectAmount").forEach{layer.remove(it)}
        val restored=DrawingDocumentCodec.decode(old.toString());assertNull(restored.transparentPaper);assertNull(restored.activeLayer.effect)
        assertNull(restored.workspacePresets);assertNull(restored.resolutionDpi)
        val legacy=DrawingDocument(brush=DrawingBrushPreset(toolId="diagram.note"))
        val reopened=DrawingEngine(DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(legacy)))
        assertEquals("shape.rectangle",reopened.toolId)
        assertTrue(reopened.begin(DrawingPoint(.2,.2)));reopened.append(DrawingPoint(.7,.7));assertTrue(reopened.end())
        assertEquals("rectangle",reopened.document.activeLayer.objects.last().shape)
    }
    @Test fun actualToneAndMixAreDistinctAndAlphaSafe(){
        val dark=0x80004060.toInt();val light=0xFFAABBCD.toInt()
        val original=intArrayOf(0,dark,light)
        val full=original.copyOf();val half=original.copyOf();val auto=original.copyOf()
        assertTrue(DrawingPixelTools.applyTone(full,"grayscale"));assertTrue(DrawingPixelTools.applyTone(half,"grayscale",.5))
        assertFalse(full.contentEquals(half));assertFalse(original.contentEquals(half))
        assertTrue(DrawingPixelTools.applyTone(auto,"autoTone"));assertEquals(0,auto[0]);assertEquals(128,auto[1] ushr 24)
        assertFalse(DrawingPixelTools.applyTone(original.copyOf(),"autoTone",0.0))
        val base=IntArray(64*64){if(it%64<32)0xFFFF0000.toInt() else 0xFF0000FF.toInt()}
        val marks=listOf("blend.mix" to "pixel-mix","blend.blur" to "pixel-blur","blend.soften" to "pixel-blur")
        val results=marks.map{(id,shape)->base.copyOf().also{pixels->
            assertTrue(DrawingPixelTools.applyBlend(pixels,64,64,64,DrawingObject(kind="blend",toolId=id,shape=shape,
                points=listOf(DrawingPoint(.35,.5),DrawingPoint(.65,.5)),size=32.0)))
        }}
        assertFalse(results[0].contentEquals(results[1]));assertFalse(results[1].contentEquals(results[2]))
        assertTrue(results.all{it[0]==base[0]&&it.all{p->p ushr 24==255}})
    }
    @Test fun filledSvgContourAndNewMaterialsAreActualEditableObjects(){
        val e=DrawingEngine();val o=DrawingObject(kind="path",toolId="path.pen",shape="svg-fill",
            points=listOf(DrawingPoint(.2,.2),DrawingPoint(.8,.2),DrawingPoint(.5,.8)),color="#EEAA11")
        assertTrue(e.insertObjects(listOf(o)));e.selectTool("select.rect");e.begin(DrawingPoint(.5,.4));e.end()
        assertEquals(setOf(o.id),e.selection)
        assertTrue(e.moveAnchor(o.id,2,DrawingPoint(.6,.75)))
        for(id in listOf("material.sticker","stamp.pattern")){assertTrue(e.selectTool(id));assertTrue(e.begin(DrawingPoint(.45,.45)));assertTrue(e.end())}
        assertEquals(listOf("svg-fill","sticker","pattern"),e.document.activeLayer.objects.map{it.shape})
    }

    @Test fun nonlinearBendAndLearnedEffectBounds(){
        val e=DrawingEngine()
        e.selectTool("path.polyline");e.begin(DrawingPoint(.2,.4));e.append(DrawingPoint(.8,.4));assertTrue(e.end())
        e.selectAll();val original=e.document
        assertTrue(e.bendSelection(.15,"vertical"))
        val pts=e.document.activeLayer.objects.single().points
        assertTrue(pts.size>2);assertEquals(.4,pts.first().y,1e-9);assertEquals(.4,pts.last().y,1e-9)
        assertEquals(.55,pts.maxOf{it.y},1e-9)
        assertTrue(e.undo());assertEquals(original,e.document)
        assertTrue(e.setLayerEffect("learned-denoise",.65));assertEquals("learned-denoise",e.document.activeLayer.effect)
        val withEffect=e.document;assertFalse(e.setCanvasSize(2500,1000));assertEquals(withEffect,e.document)
        assertTrue(e.setLayerEffect("none"));assertTrue(e.setCanvasSize(2500,1000));assertFalse(e.setLayerEffect("learned-denoise"))
        assertTrue(e.lastError?.contains("2048")==true)
        e.selectTool("shape.rectangle");e.begin(DrawingPoint(.1,.1));e.append(DrawingPoint(.4,.4));e.end();e.selectAll()
        val shapes=e.document;assertFalse(e.bendSelection(.1,"vertical"));assertEquals(shapes,e.document)
    }
}
