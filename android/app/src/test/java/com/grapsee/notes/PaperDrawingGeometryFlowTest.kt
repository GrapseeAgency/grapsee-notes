package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperDrawingGeometryFlowTest {
    @Test fun realPolygonNodesAndCenteredTransformPreviewPreserveSourceHistoryUntilApply() {
        val engine=DrawingEngine(paperDrawingDocument(false))
        val shape=DrawingGeometry.shape("polygon",GeometryRect(200.0,300.0,240.0,220.0),6)
        assertTrue(engine.insertAdvancedVector(GeometryRegion(listOf(shape)),AdvancedVectorStyle(fillColor="#6923DA",strokeColor="#181434",strokeWidth=2.0)))
        val source=engine.document
        val selected=engine.selection
        val bound=requireNotNull(engine.advancedSelectionBounds)
        val preview=DrawingEngine(source)
        selected.forEach{assertTrue(preview.selectAdvancedObject(it,true))}
        val translation=GeometryPoint(source.width/2.0-bound.center.x,source.height/2.0-bound.center.y)
        assertTrue(preview.transformAdvancedSelection(translation,1.25,1.25,0.0,pivot=bound.center))
        val next=requireNotNull(preview.advancedSelectionBounds)
        assertEquals(source.width/2.0,next.center.x,1e-5)
        assertEquals(source.height/2.0,next.center.y,1e-5)
        assertEquals(bound.width*1.25,next.width,1e-5)
        assertEquals(source,engine.document)
        assertTrue(engine.transformAdvancedSelection(translation,1.25,1.25,0.0,pivot=bound.center))
        assertEquals(preview.document,engine.document)
        assertTrue(engine.undo())
        assertEquals(source,engine.document)
    }

    @Test fun genuinePerspectiveAndCanvasSizePersistWithoutChangingThemeOwnedInk() {
        val engine=DrawingEngine(paperDrawingDocument(true))
        val ink=engine.brush.color
        val guides=AdvancedGuideState(mode="perspective",perspectiveKind="two",
            vanishingPoints=listOf(GeometryPoint(-.4,.5),GeometryPoint(1.4,.5)),
            opacity=.4,guideSnap=true,horizon=true)
        assertTrue(engine.setAdvancedGuideState(guides))
        assertTrue(guides.paths(engine.document.width,engine.document.height).isNotEmpty())
        assertTrue(engine.setAdvancedPaperDimensions(2400,1600,300))
        assertEquals(2400,engine.document.width)
        assertEquals(1600,engine.document.height)
        assertEquals(300,engine.document.resolutionDpi)
        assertEquals(guides,engine.advancedGuideState)
        assertEquals(ink,engine.brush.color)
        assertEquals(engine.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document)))
    }
}
