package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperDrawingPlaybackFlowTest {
    @Test fun genuineStoredFrameTimelineAndExportRangesKeepExactIdsAndDurations() {
        val model=DrawingEngine(paperDrawingDocument(false))
        val first=model.document.activeFrameId
        assertTrue(model.setFrameDuration(125))
        assertTrue(model.addFrame("Second real frame"))
        val second=model.document.activeFrameId
        assertTrue(model.setFrameDuration(250))
        assertTrue(model.addFrame("Third real frame"))
        val third=model.document.activeFrameId
        assertTrue(model.setFrameDuration(500))
        assertTrue(model.selectFrame(second))
        val doc=model.document
        val state=paperTimelineFromFrames(doc)
        assertTrue(state.isValid())
        assertTrue(state.referencesExist(doc.frames.map{it.id}.toSet(),emptySet(),doc.frames.flatMap{it.layers}.map{it.id}.toSet()))
        assertEquals(listOf(first,second,third),state.activeScene.clips.map{it.frameId})
        assertEquals(listOf(0,125,375),state.activeScene.clips.map{it.startMs})
        assertEquals(listOf(125,250,500),state.activeScene.clips.map{it.durationMs})
        assertEquals(875,state.activeScene.durationMs)
        assertEquals(125,state.playheadMs)
        assertEquals(1,state.onionPrevious)
        assertEquals(0,state.onionNext)
        assertEquals(.32,state.onionOpacity,0.0)
        assertEquals(true,state.loopPlayback)
        assertEquals(androidx.compose.ui.unit.LayoutDirection.Ltr,paperHandedPlacement(androidx.compose.ui.unit.LayoutDirection.Ltr,"right"))
        assertEquals(androidx.compose.ui.unit.LayoutDirection.Rtl,paperHandedPlacement(androidx.compose.ui.unit.LayoutDirection.Ltr,"left"))
        assertEquals(androidx.compose.ui.unit.LayoutDirection.Ltr,paperHandedPlacement(androidx.compose.ui.unit.LayoutDirection.Rtl,"left"))
        val existing=requireNotNull(state.settingOnion(3,2,.4))
        assertTrue(model.setAdvancedAnimationState(existing))
        assertEquals(existing,model.document.advancedAnimationState)
        assertTrue(model.undo())
        assertNull(model.document.advancedAnimationState)
        val one=requireNotNull(paperAnimationRange(state,doc,"frame",24))
        assertEquals(second,one.activeScene.clips.single().frameId)
        assertEquals(250,one.activeScene.durationMs)
        assertEquals(24,one.fps)
        assertEquals(state.scenes,paperAnimationRange(state,doc,"all",12)?.scenes)
        assertNull(doc.advancedAnimationState)
        assertEquals(doc,model.document)
        assertEquals(1920 to 1280,paperExportResolution(doc.copy(width=2400,height=1600),1920,true))
        assertEquals(502 to 334,paperExportResolution(doc.copy(width=501,height=333),720,true))
        assertEquals(501 to 333,paperExportResolution(doc.copy(width=501,height=333),720,false))
    }
    @Test fun actualPressureCalibrationPreviewAndSavedPresetInkStayDocumentOwned() {
        val source=DrawingEngine(paperDrawingDocument(false))
        val before=source.document
        val settings=AdvancedInputSettings(pressureCurve=listOf(0.0,.58,.84,1.0),tiltEnabled=false)
        val sample=paperPressureSampleDocument(before,settings)
        assertTrue(sample.isValid())
        assertEquals(3,sample.activeLayer.objects.size)
        assertTrue(sample.activeLayer.objects.all{obj->obj.points.all{it.tilt==0.0}})
        assertTrue(sample.activeLayer.objects[2].points.maxOf{it.pressure}>sample.activeLayer.objects[0].points.maxOf{it.pressure})
        assertEquals(before,source.document)
        source.setBrush(color="#1A8976",size=5.0,opacity=.9)
        assertTrue(source.savePreset("My actual ink"))
        val saved=source.document.presets.single()
        source.setBrush(color="#6923DA")
        val priorInk=source.brush.color
        assertTrue(source.applyPreset(saved.id))
        source.setBrush(color=priorInk)
        assertEquals("#6923DA",source.brush.color)
        assertEquals(5.0,source.brush.size,0.0)
        assertEquals(.9,source.brush.opacity,0.0)
        assertEquals("#1A8976",source.document.presets.single().color)
        assertTrue(source.applyPreset(saved.id))
        assertEquals("#1A8976",source.brush.color)
        assertEquals(source.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(source.document)))
    }
}
