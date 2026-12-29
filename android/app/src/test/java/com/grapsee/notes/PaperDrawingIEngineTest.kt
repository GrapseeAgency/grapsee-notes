package com.grapsee.notes

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class PaperDrawingIEngineTest {
    @Test fun trueGlobalPressureDisableCapturedInNewMarksAndProtectedInput() {
        val legacy=DrawingDocument(width=256,height=256)
        val old=DrawingDocumentCodec.encode(legacy)
        assertEquals(1,JSONObject(old).getInt("schemaVersion"))
        val engine=DrawingEngine(legacy)
        assertTrue(engine.selectAdvancedBrush("advanced.paper-studio-pen"))
        val low=DrawingPoint(.2,.2,.1,.3)
        val high=DrawingPoint(.8,.8,.9,.6)
        val original=AdvancedInputSettings(pressureSensitivity=.75,pressureCurve=listOf(.0,.1,.4,.8))
        assertNotEquals(original.calibrated(low,256,256,true).pressure,original.calibrated(high,256,256,true).pressure)
        val chosen=original.copy(pressureEnabled=false,pencilDoubleTap="eraser",drawingHand="left")
        assertEquals(1.0,chosen.calibrated(low,256,256,true).pressure,0.0)
        assertEquals(1.0,chosen.calibrated(high,256,256,true).pressure,0.0)
        assertTrue(engine.setAdvancedInputSettings(chosen))
        assertTrue(engine.begin(low));engine.append(high);assertTrue(engine.end())
        val stroke=engine.document.activeLayer.objects.single()
        assertTrue(stroke.points.all{it.pressure==1.0})
        assertEquals(false,stroke.advancedBrush!!.pressureEnabled)
        assertNull(engine.advancedBrushState.selectedProfile.settings.pressureEnabled)
        assertFalse(engine.setAdvancedInputSettings(chosen.copy(drawingHand="centre")))
        assertFalse(engine.setAdvancedInputSettings(chosen.copy(pencilDoubleTap="unsupported")))
        assertTrue(engine.setAdvancedInputSettings(chosen.copy(pressureEnabled=true)))
        // Historic stroke does not adopt the changed setting.
        assertEquals(stroke,engine.document.activeLayer.objects.single())
        assertTrue(engine.begin(low));engine.append(high);assertTrue(engine.end())
        assertNotEquals(engine.document.activeLayer.objects.last().points.first().pressure,1.0)
        val current=engine.document
        assertTrue("stylus-input" in current.paperFeatures!!)
        val encoded=DrawingDocumentCodec.encode(current)
        assertEquals(current,DrawingDocumentCodec.decode(encoded))
        assertThrows(Exception::class.java){DrawingDocumentCodec.decode(JSONObject(encoded).put("schemaVersion",1).toString())}
        assertEquals(legacy,DrawingDocumentCodec.decode(old))
    }
    @Test fun explicitPresetSourceColorCandidateSaveAndPortableProtection() {
        val e=DrawingEngine()
        val oldProfile=e.advancedBrushState.allProfiles.first{it.id !in AdvancedBrushCatalog.paperProfileIds}
        assertTrue(e.selectAdvancedBrush(oldProfile.id))
        assertTrue(e.saveAdvancedBrush("Legacy brush"))
        assertEquals(1,e.document.schemaVersion);assertFalse(e.advancedBrushState.selectedProfile.hasPaperPresetMetadata)
        val oldSaved=e.advancedBrushState.selectedProfile
        val studio=e.advancedBrushState.allProfiles.single{it.id=="advanced.paper-studio-pen"}
        assertTrue(e.setAdvancedForeground("#AABBCC"))
        val candidate=studio.settings.copy(size=17.0)
        assertTrue(e.applyPaperBrushPreset(oldSaved.id,studio.id,candidate,includeColor=false))
        assertEquals(studio.id,e.advancedBrushState.draftSourceBrushId)
        assertEquals(studio.baseToolId,e.brush.toolId);assertEquals(17.0,e.brush.size,0.0)
        assertEquals("#AABBCC",e.brush.color)
        assertEquals(oldSaved,e.advancedBrushState.custom.single())
        assertTrue(e.saveAdvancedBrush("Botanical ink",asNew=true,includeColor=true))
        val saved=e.advancedBrushState.selectedProfile
        assertEquals("#AABBCC",saved.presetColor);assertEquals(studio.id,saved.sourceBrushId);assertEquals(candidate,saved.settings)
        assertEquals(oldSaved,e.advancedBrushState.custom.first{it.id==oldSaved.id})
        assertTrue(e.setAdvancedForeground("#112233"))
        assertTrue(e.selectAdvancedBrush(saved.id,includeColor=false));assertEquals("#112233",e.brush.color)
        assertTrue(e.selectAdvancedBrush(saved.id,includeColor=true));assertEquals("#AABBCC",e.brush.color)
        assertTrue(e.document.paperFeatures!!.contains("brush-preset-metadata"))
        val restored=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document));assertEquals(e.document,restored)
        val pack=AdvancedBrushCodec.encodePack(AdvancedBrushPack(profiles=listOf(saved)))
        assertEquals(2,JSONObject(pack).getInt("schemaVersion"))
        assertEquals(saved,AdvancedBrushCodec.decodePack(pack).profiles.single())
        assertThrows(Exception::class.java){AdvancedBrushCodec.decodePack(JSONObject(pack).put("schemaVersion",1).toString())}
        val lib=e.captureAdvancedStudioPresetLibrary();val bytes=lib.encoded()
        assertEquals(2,JSONObject(String(bytes)).getInt("schemaVersion"));assertEquals(lib,AdvancedStudioPresetLibrary.decode(bytes))
        assertThrows(Exception::class.java){AdvancedStudioPresetLibrary.decode(JSONObject(String(bytes)).put("schemaVersion",1).toString().toByteArray())}
        val before=e.document
        assertFalse(e.applyPaperBrushPreset(saved.id,"not-real",candidate,true));assertEquals(before,e.document)
    }
    private fun framedArtwork():DrawingDocument {
        val e=DrawingEngine(DrawingDocument(width=320,height=220))
        assertTrue(e.insertAdvancedText("Real artwork",GeometryPoint(45.0,80.0),AdvancedTextStyle()))
        val textId=e.selection.single()
        val curve=GeometryRegion(listOf(DrawingGeometry.shape("curve",GeometryRect(40.0,70.0,180.0,80.0))))
        assertTrue(e.insertAdvancedVector(curve,AdvancedVectorStyle()))
        val pathId=e.selection.single();assertTrue(e.setAdvancedTextPath(textId,pathId))
        val root=AdvancedLayerFolder(name="Ink")
        val child=AdvancedLayerFolder(name="Details",parentId=root.id)
        val a=GeometryDiagramNode("root","Root",GeometryRect(.1,.1,.2,.2))
        val b=GeometryDiagramNode("branch","Branch",GeometryRect(.6,.6,.2,.2))
        val graph=GeometryDiagramGraph(listOf(a,b),listOf(GeometryDiagramEdge("edge",a.id,b.id)),rootId=a.id)
        val source=DrawingObject(points=listOf(DrawingPoint(.1,.2),DrawingPoint(.4,.5)))
        val follow=source.copy(id=java.util.UUID.randomUUID().toString(),sourceStrokeId=source.id)
        val layer=e.document.activeLayer.copy(folderId=child.id,group="Ink / Details",objects=e.document.activeLayer.objects+source+follow,advancedDiagramGraph=graph)
        val frame=e.document.activeFrame.copy(layers=listOf(layer),layerFolders=listOf(root,child))
        val scene=AdvancedAnimationScene(name="Original",durationMs=500,clips=listOf(AdvancedFrameClip(frame.id,0,500)),
            tracks=listOf(AdvancedAnimationTrack(targetId=textId,targetKind="object",channel="opacity",keyframes=listOf(AdvancedAnimationKeyframe(0,1.0),AdvancedAnimationKeyframe(400,.5)))))
        return e.document.copy(frames=listOf(frame),advancedAnimationState=AdvancedAnimationState(listOf(scene),scene.id))
    }
    @Test fun atomicDuplicateRemapsAllReferencesPreservesTracksAndUndo() {
        val before=framedArtwork();assertTrue(before.isValid())
        val e=DrawingEngine(before)
        assertTrue(e.appendAdvancedAnimationFrame(duplicate=true))
        val after=e.document
        val duplicate=after.activeFrame;val original=before.activeFrame
        assertNotEquals(original.id,duplicate.id);assertEquals(original,e.document.frames.first())
        assertNotEquals(original.activeFolderIds(),duplicate.activeFolderIds())
        val folders=duplicate.layerFolders!!
        assertEquals(folders.first().id,folders.last().parentId)
        assertEquals(folders.last().id,duplicate.layers.single().folderId)
        val copied=duplicate.layers.single().objects
        assertEquals(copied.first{it.kind=="path"}.id,copied.first{it.kind=="text"}.advancedTextPathObjectId)
        val strokes=copied.filter{it.kind=="stroke"}
        assertEquals(strokes.first().id,strokes.last().sourceStrokeId)
        val graph=duplicate.layers.single().advancedDiagramGraph!!
        assertEquals(graph.nodes.first().id,graph.rootId);assertEquals(graph.nodes.last().id,graph.edges.single().toId)
        assertNotEquals(original.layers.single().advancedDiagramGraph!!.nodes.first().id,graph.nodes.first().id)
        val timeline=after.advancedAnimationState!!;val scene=timeline.activeScene
        assertEquals(before.advancedAnimationState!!.activeScene.tracks,scene.tracks)
        assertEquals(AdvancedFrameClip(duplicate.id,500,duplicate.durationMs),scene.clips.last())
        assertEquals(500,timeline.playheadMs)
        assertEquals(after,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(after)))
        assertTrue(e.undo());assertEquals(before,e.document);assertFalse(e.canUndo)
        assertTrue(e.redo());assertEquals(after,e.document);assertFalse(e.canRedo)
    }
    private fun DrawingFrame.activeFolderIds()=layerFolders.orEmpty().map{it.id}
    @Test fun initialProjectionAtomicAndLimitsRefuseWithoutMutation() {
        val d=DrawingDocument(width=256,height=256)
        val e=DrawingEngine(d)
        val projection=AdvancedAnimationState.fromFrame(d.activeFrameId,durationMs=125)!!.copy(fps=12,loopPlayback=true)
        assertTrue(e.appendAdvancedAnimationFrame(false,initialState=projection))
        val next=e.document;assertEquals(2,next.frames.size);assertEquals(2,next.advancedAnimationState!!.activeScene.clips.size)
        assertEquals(83,next.activeFrame.durationMs);assertTrue(next.activeLayer.objects.isEmpty())
        assertTrue(next.paperFeatures!!.contains("animation-playback"))
        assertTrue(e.undo());assertEquals(d,e.document);assertFalse(e.canUndo)
        assertTrue(e.redo());assertEquals(next,e.document)
        assertFalse(e.appendAdvancedAnimationFrame(false,sourceFrameId="missing"));assertEquals(next,e.document)
        val huge=projection.copy(scenes=listOf(projection.activeScene.copy(durationMs=120000,clips=listOf(AdvancedFrameClip(d.activeFrameId,0,120000)))))
        val guarded=DrawingEngine(d)
        assertFalse(guarded.appendAdvancedAnimationFrame(false,initialState=huge));assertEquals(d,guarded.document);assertFalse(guarded.canUndo)
    }
    @Test fun independentOnionOpacityAndLoopRoundTrip() {
        val d=DrawingDocument(width=128,height=128)
        val state=AdvancedAnimationState.fromFrame(d.activeFrameId,durationMs=500)!!.copy(playheadMs=200,onionPrevious=1,onionNext=1)
        val tuned=state.settingOnionOpacities(.32,.76)!!.settingLoopPlayback(false)!!
        assertEquals(.16,tuned.onionSamples().single{it.previous}.opacity,1e-12)
        assertEquals(.38,tuned.onionSamples().single{!it.previous}.opacity,1e-12)
        assertEquals(.2,state.onionSamples().single{it.previous}.opacity,1e-12)
        assertNull(state.loopPlayback)
        val e=DrawingEngine(d);assertTrue(e.setAdvancedAnimationState(tuned))
        assertEquals(listOf("animation-playback"),e.document.paperFeatures)
        val persisted=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document));assertEquals(tuned,persisted.advancedAnimationState)
        assertTrue(e.undo());assertEquals(d,e.document)
    }
    @Test fun unchangedLegacyScopedDuplicateIdsRemainCopyable(){
        val shared=DrawingObject(points=listOf(DrawingPoint(.1,.1),DrawingPoint(.5,.5)))
        val layerA=DrawingLayer(objects=listOf(shared.copy(sourceStrokeId=shared.id)))
        val layerB=DrawingLayer(objects=listOf(shared.copy(sourceStrokeId=shared.id,color="#000000")))
        val frame=DrawingFrame(layers=listOf(layerA,layerB))
        val old=DrawingDocument(width=256,height=256,frames=listOf(frame))
        assertTrue(old.isValid());assertEquals(1,old.schemaVersion)
        val engine=DrawingEngine(old);assertTrue(engine.duplicateFrame())
        val after=engine.document;val marks=after.activeFrame.layers.map{it.objects.single()}
        assertEquals(2,marks.map{it.id}.distinct().size);assertTrue(marks.all{it.id==it.sourceStrokeId})
        assertEquals(listOf(shared.color,"#000000"),marks.map{it.color})
        assertEquals(frame,after.frames.first());assertEquals(1,after.schemaVersion)
        assertTrue(engine.undo());assertEquals(old,engine.document)
        // An advanced timeline cannot safely target these ambiguous legacy IDs.
        assertFalse(engine.appendAdvancedAnimationFrame(true));assertEquals(old,engine.document)
    }
}
