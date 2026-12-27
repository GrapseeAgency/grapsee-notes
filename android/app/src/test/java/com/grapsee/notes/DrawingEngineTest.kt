package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject

class DrawingEngineTest {
    private fun dot(x:Double=.25,y:Double=.3,p:Double=1.0)=DrawingPoint(x,y,p)
    private fun stroke(engine:DrawingEngine,id:String="pencil.graphite"){
        assertTrue(engine.selectTool(id));assertTrue(engine.begin(dot()));engine.append(dot(.45,.55,.4));assertTrue(engine.end())
    }
    @Test fun blankAndPortableCodec(){
        val doc=DrawingDocument();assertTrue(doc.isValid());assertTrue(doc.activeLayer.objects.isEmpty())
        assertEquals(1,doc.frames.size);assertEquals(1,doc.activeFrame.layers.size)
        assertEquals(listOf("pencil.sketch","paint.oil","texture.grain","stamp.flower"),doc.favorites)
        assertTrue(doc.recent.isEmpty())
        val cleared=doc.copy(favorites=emptyList())
        assertTrue(DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(cleared)).favorites.isEmpty())
        val e=DrawingEngine(doc);e.toggleFavorite("pencil.sketch");assertFalse(e.document.favorites.contains("pencil.sketch"))
        val encoded=DrawingDocumentCodec.encode(doc)
        assertEquals(doc,DrawingDocumentCodec.decode(encoded));assertEquals(1,JSONObject(encoded).getInt("schemaVersion"))
        val broken=JSONObject(encoded).put("activeLayerId","not-a-layer").toString()
        assertTrue(runCatching{DrawingDocumentCodec.decode(broken)}.isFailure)
        assertTrue(runCatching{DrawingDocumentCodec.decode(" ".repeat(DrawingDocumentCodec.maximumBytes+1))}.isFailure)
    }
    @Test fun pressureUndoRedoCancelAndNoActionSideEffects(){
        val e=DrawingEngine();e.setBrush(size=22.0,color="#99A84A",smoothing=0.0)
        stroke(e);assertEquals(.4,e.document.activeLayer.objects.single().points.last().pressure,0.0)
        assertEquals(22.0,e.document.activeLayer.objects.single().size,0.0)
        assertTrue(e.begin(dot(.6,.6)));e.cancel();assertEquals(1,e.document.activeLayer.objects.size)
        e.recordToolUse("layer.delete");e.selectTool("layer.delete")
        assertEquals("pencil.graphite",e.toolId);assertEquals(1,e.document.activeFrame.layers.size)
        e.setBrush(color="#F0C43A");assertTrue(e.undo());assertTrue(e.document.activeLayer.objects.isEmpty())
        assertEquals("#F0C43A",e.brush.color);assertTrue(e.redo())
        assertEquals(1,e.document.activeLayer.objects.size)
    }
    @Test fun layerEraseLockVisibilityOrderGroupingAndMaskAreIndependent(){
        val e=DrawingEngine();stroke(e);val base=e.document.activeLayerId
        assertTrue(e.addLayer("Top"));val top=e.document.activeLayerId
        stroke(e,"erase.hard")
        assertEquals("erase",e.document.activeLayer.objects.single().kind)
        assertEquals("stroke",e.document.activeFrame.layers.first().objects.single().kind)
        assertTrue(e.setLayer(top,locked=true));assertFalse(e.begin(dot()));assertTrue(e.lastError?.contains("Unlock")==true);assertTrue(e.setLayer(top,locked=false,opacity=.6,blendMode="multiply"))
        assertTrue(e.reorderLayer(top,0));assertEquals(top,e.document.activeFrame.layers.first().id)
        assertTrue(e.setLayerGroup(base,"Ink"));assertTrue(e.setLayerGroup(top,"Ink"))
        assertTrue(e.setGroupVisibility("Ink",false));assertTrue(e.document.activeFrame.layers.none{it.visible})
        assertTrue(e.setGroupVisibility("Ink",true));assertTrue(e.selectLayer(base))
        e.selectTool("select.rect");e.begin(dot(.1,.1));e.append(dot(.7,.7));e.end()
        assertTrue(e.maskSelection());assertEquals(4,e.document.activeLayer.mask.size)
        assertTrue(e.clearLayerMask());assertTrue(e.document.activeLayer.mask.isEmpty())
        assertTrue(e.document.activeFrame.layers.size==2)
    }
    @Test fun shapesGradientFillAndVectorAnchorAndWarp(){
        val e=DrawingEngine();e.selectTool("shape.rectangle");e.begin(dot(.2,.2));e.append(dot(.6,.6));assertTrue(e.end())
        e.setBrush(color="#EF8833");assertTrue(e.fillAt(dot(.4,.4)))
        assertEquals(listOf("fill","shape"),e.document.activeLayer.objects.map{it.kind})
        assertEquals("rectangle",e.document.activeLayer.objects.first().shape)
        e.setBrush(color="#222222");e.fillAt(dot(.9,.9));e.setBrush(color="#334455");e.fillAt(dot(.9,.9))
        assertEquals(1,e.document.activeLayer.objects.count{it.kind=="fill"&&it.shape=="canvas"})
        assertEquals("#334455",e.document.activeLayer.objects.first().color)
        e.selectTool("color.gradient");e.setSecondaryColor("#55FF99");e.begin(dot(.1,.2));e.append(dot(.8,.5));assertTrue(e.end())
        assertEquals("#55FF99",e.document.activeLayer.objects.last().secondaryColor)
        e.selectTool("path.pen");e.begin(dot(.2,.3));e.append(dot(.3,.4));e.append(dot(.5,.7));assertTrue(e.end())
        val path=e.document.activeLayer.objects.last()
        assertTrue(e.moveAnchor(path.id,1,dot(.35,.45)));assertEquals(.35,e.document.activeLayer.objects.last().points[1].x,0.0)
        e.selectAll();assertTrue(e.warpSelection(.1,0.0))
        assertTrue(e.document.activeLayer.objects.any{it.skewX==.1})
        assertNotEquals(path.points,e.document.activeLayer.objects.last().points)
    }
    @Test fun framesActualContentDurationAndHistory(){
        val e=DrawingEngine();stroke(e);val initial=e.document.activeFrameId
        assertTrue(e.duplicateFrame());val copy=e.document.activeFrameId
        assertNotEquals(initial,copy);assertNotEquals(e.document.frames.first().layers.first().objects.single().id,e.document.activeLayer.objects.single().id)
        assertTrue(e.setFrameDuration(240));assertTrue(e.setOnionSkin(true))
        assertTrue(e.addFrame());assertTrue(e.document.activeLayer.objects.isEmpty())
        assertTrue(e.selectFrame(copy));assertEquals(240,e.document.activeFrame.durationMs)
        assertTrue(e.removeFrame(initial));assertEquals(2,e.document.frames.size)
        assertTrue(e.undo());assertEquals(3,e.document.frames.size)
    }
    @Test fun actualImageTextPresetAndPersistence(){
        val e=DrawingEngine()
        val redPixel="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
        assertFalse(e.insertImage("not an image"))
        assertTrue(e.insertImage(redPixel));assertEquals(redPixel,e.document.activeLayer.objects.single().imageBase64)
        assertTrue(e.insertText("Manga panel",fontStyle="curve"));assertEquals("curve",e.document.activeLayer.objects.last().fontStyle)
        e.selectTool("paint.watercolour");e.setBrush(size=36.0,opacity=.35,pressure=false);assertTrue(e.savePreset("Wash"))
        val p=e.document.presets.single();e.selectTool("ink.dip");assertTrue(e.applyPreset(p.id));assertEquals("paint.watercolour",e.toolId)
        e.toggleFavorite("paint.watercolour");assertEquals(listOf("pencil.sketch","paint.oil","texture.grain","stamp.flower","paint.watercolour"),e.document.favorites)
        val encoded=DrawingDocumentCodec.encode(e.document)
        assertEquals(e.document,DrawingDocumentCodec.decode(encoded))
        repeat(10){assertEquals(encoded,DrawingDocumentCodec.encode(e.document))}
    }
    @Test fun transformedEllipseUsesPaperAspectAndFillRetainsTransform(){
        val e=DrawingEngine();e.selectTool("shape.ellipse");e.begin(dot(.2,.3));e.append(dot(.6,.5));assertTrue(e.end())
        val ellipse=e.document.activeLayer.objects.single().id;e.selectAll()
        assertTrue(e.transformSelection(rotation=90.0));assertTrue(e.warpSelection(horizontal=.1))
        e.selectTool("select.rect");e.begin(dot(.4,.53));e.end();assertEquals(setOf(ellipse),e.selection)
        assertTrue(e.fillAt(dot(.4,.53)))
        val fill=e.document.activeLayer.objects.first();assertEquals("ellipse",fill.shape)
        assertEquals(90.0,fill.rotation,0.0);assertEquals(.1,fill.skewX,0.0)
    }
    @Test fun liveMoveIsTransientClampedAndCommitsExactlyOneUndo(){
        val e=DrawingEngine();e.selectTool("path.pen");e.begin(dot(.8,.4));e.append(dot(.9,.5));assertTrue(e.end())
        e.selectAll();e.selectTool("transform.move");val before=e.document
        assertTrue(e.begin(dot(.85,.45)));e.append(dot(1.0,.45))
        assertEquals(before,e.document);assertEquals(1.0,e.displayDocument.activeLayer.objects.last().points.maxOf{it.x},1e-9)
        e.cancel();assertEquals(before,e.displayDocument)
        e.begin(dot(.85,.45));e.append(dot(1.0,.45));val proposed=e.displayDocument;assertTrue(e.end())
        assertEquals(proposed,e.document);assertTrue(e.undo());assertEquals(before,e.document)
    }
    @Test fun lassoCrossingSegmentsAndActualShapeContours(){
        val e=DrawingEngine();e.selectTool("path.pen");e.begin(dot(.1,.5));e.append(dot(.9,.5));assertTrue(e.end())
        val id=e.document.activeLayer.objects.last().id
        e.selectTool("select.lasso");e.begin(dot(.45,.45));e.append(dot(.55,.45));e.append(dot(.55,.55));e.append(dot(.45,.55));assertTrue(e.end())
        assertEquals(setOf(id),e.selection)
        e.selectTool("select.rect");e.begin(dot(.1,.8));e.append(dot(.2,.9));e.end();assertTrue(e.selection.isEmpty())
    }
    @Test fun rulerSnapAndVersionedRealMarksAndFillRegion(){
        val e=DrawingEngine();e.setGuide(DrawingGuide("ruler",.08,true));e.selectTool("pencil.graphite")
        e.begin(dot(.7,.52));e.end();assertEquals(.5,e.document.activeLayer.objects.last().points.first().y,1e-9)
        assertEquals("brush-v2",e.document.activeLayer.objects.last().shape)
        e.setGuide(DrawingGuide());e.selectTool("blend.soften");e.begin(dot(.7,.5));e.end()
        assertEquals("pixel-blur",e.document.activeLayer.objects.last().shape)
        val png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
        val before=e.document;assertTrue(e.insertFillRegion(png,dot(.2,.2),dot(.5,.5)))
        assertEquals("region",e.document.activeLayer.objects.last().shape);assertEquals("fill.solid",e.document.activeLayer.objects.last().toolId)
        assertTrue(e.undo());assertEquals(before,e.document);assertFalse(e.insertFillRegion("invalid",dot(.2,.2),dot(.5,.5)))
        assertNotNull(e.lastError)
    }
    @Test fun categoriesAndEveryCatalogModeHasStableUniqueIdentity(){
        assertEquals(21,DrawingCatalog.categories.size)
        assertEquals(DrawingCatalog.tools.size,DrawingCatalog.tools.map{it.id}.toSet().size)
        assertTrue(DrawingCatalog.categories.all{c->DrawingCatalog.tools.any{it.categoryId==c.id}})
        assertTrue(DrawingCatalog.tools.filter{it.kind!="action"}.all{it.kind in setOf("stroke","erase","blend","pick","gradient","shape","path","select","transform","stamp","fill")})
    }
}
