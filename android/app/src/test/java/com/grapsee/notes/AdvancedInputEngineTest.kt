package com.grapsee.notes
import org.junit.Test
import org.junit.Assert.*

class AdvancedInputEngineTest{
    @Test fun actualCalibratedPenAndPortableProfile(){
        val e=DrawingEngine(DrawingDocument(width=256,height=200))
        val options=AdvancedInputSettings(pressureSensitivity=1.5,minimumPressure=.15,tiltSensitivity=1.2,tiltRange=.6,offsetX=8.0,offsetY=-5.0,threeFingerSwipe="switch-tool")
        val p=DrawingPoint(.4,.5,.4,.3)
        val pen=options.calibrated(p,256,200,true)
        assertEquals(.43125,pen.x,1e-10);assertEquals(.475,pen.y,1e-10);assertTrue(pen.pressure>p.pressure);assertEquals(.6,pen.tilt,1e-10)
        assertEquals(p,options.calibrated(p,256,200,false))
        assertEquals(0.0,options.copy(tiltEnabled=false).calibrated(p,256,200,true).tilt,0.0)
        assertFalse(e.setAdvancedInputSettings(options.copy(pressureCurve=listOf(0.0,.8,.1,1.0))))
        assertTrue(e.setAdvancedInputSettings(options));assertTrue(e.selectTool("ink.fine"));assertTrue(e.selectTool("erase.hard"));assertTrue(e.switchAdvancedTool());assertEquals("ink.fine",e.toolId)
        assertEquals(options,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)).advancedInputSettings)
        assertTrue(e.setGestureSettings(fingerDrawing=false,twoFingerUndo=false));assertFalse(e.advancedInputSettings.fingerDrawing);assertEquals("none",e.advancedInputSettings.twoFingerTap);assertTrue(e.setAdvancedInputSettings(options))
        assertTrue(e.begin(pen));e.append(pen.copy(x=.6));assertTrue(e.end());assertTrue(e.undo());assertEquals(options,e.document.advancedInputSettings)
    }
    @Test fun graphDragIsLiveAndCommitsOneUndo(){
        val e=DrawingEngine(DrawingDocument(width=300,height=240));val graph=GeometryDiagramGraph(listOf(GeometryDiagramNode("a","Start",GeometryRect(20.0,20.0,50.0,30.0)),GeometryDiagramNode("b","Finish",GeometryRect(180.0,150.0,60.0,40.0))),listOf(GeometryDiagramEdge("link","a","b")),rootId="a")
        assertTrue(e.setAdvancedDiagramGraph(graph));val before=e.document
        assertEquals("a",e.beginAdvancedDiagramGesture(DrawingPoint(.15,.12)));assertFalse(e.endAdvancedDiagramGesture());assertEquals(before,e.document)
        assertEquals("a",e.beginAdvancedDiagramGesture(DrawingPoint(.15,.12)));e.appendAdvancedDiagramGesture(DrawingPoint(.25,.22))
        assertEquals(before,e.document);assertNotEquals(before,e.displayDocument)
        assertTrue(e.endAdvancedDiagramGesture());val moved=e.advancedDiagramGraph!!
        assertEquals(50.0,moved.nodes.first().rect.x,1e-8);assertNotEquals(DrawingDiagramLayout.connector(graph,graph.edges.first()),DrawingDiagramLayout.connector(moved,moved.edges.first()))
        assertTrue(e.undo());assertEquals(before,e.document)
        assertEquals("a",e.beginAdvancedDiagramGesture(DrawingPoint(.15,.12)));e.appendAdvancedDiagramGesture(DrawingPoint(.4,.4));e.cancelAdvancedDiagramGesture();assertEquals(before,e.displayDocument)
    }
    @Test fun brushStabilizationChangesActualDabsAndPreservesEndpoint(){
        val points=listOf(DrawingPoint(.1,.5),DrawingPoint(.2,.65),DrawingPoint(.3,.35),DrawingPoint(.4,.65),DrawingPoint(.5,.35),DrawingPoint(.6,.5))
        val settings=AdvancedBrushSettings(spacing=.1,scatter=0.0,jitter=0.0)
        val normal=AdvancedBrushRaster.dabs(points,400.0,400.0,12.0,settings,"fixed")
        val stable=AdvancedBrushRaster.dabs(points,400.0,400.0,12.0,settings.copy(stabilization=1.0),"fixed")
        assertTrue(normal.isNotEmpty()&&stable.isNotEmpty());assertNotEquals(normal,stable)
        assertTrue(stable.size<normal.size);assertEquals(normal.last().x,stable.last().x,.01);assertEquals(normal.last().y,stable.last().y,.01)
        assertEquals(settings.copy(stabilization=.8),AdvancedBrushCodec.settings(AdvancedBrushCodec.settings(settings.copy(stabilization=.8))))
    }
    @Test fun duplicateActualPresetAndJoinOpenPaths(){
        val e=DrawingEngine(DrawingDocument(width=256,height=256))
        fun path(x:Double,y:Double)=GeometryRegion(listOf(GeometryPath(listOf(GeometryNode(GeometryPoint(x,y)),GeometryNode(GeometryPoint(x+30,y+20))),false)))
        assertTrue(e.insertAdvancedVector(path(10.0,10.0),AdvancedVectorStyle(strokeColor="#112233")));val a=e.selection.first()
        assertTrue(e.insertAdvancedVector(path(40.0,30.0),AdvancedVectorStyle(strokeColor="#112233")));val b=e.selection.first()
        val before=e.document;assertTrue(e.joinAdvancedVectors(listOf(a,b)));assertEquals(1,e.document.activeLayer.objects.size);assertEquals(1,e.document.activeLayer.objects.single().vectorRegion!!.contours.size)
        assertTrue(e.undo());assertEquals(before,e.document)
        assertTrue(e.saveAdvancedVectorPreset("Shape",a));val first=e.advancedToolPresetState.vectorPresets.single();assertTrue(e.duplicateAdvancedToolPreset(first.id,"Duplicate"))
        val duplicate=e.advancedToolPresetState.vectorPresets.last();assertNotEquals(first.id,duplicate.id);assertEquals(first.region,duplicate.region);assertEquals(first.style,duplicate.style)
    }
}
