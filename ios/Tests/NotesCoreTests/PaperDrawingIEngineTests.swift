import Foundation
import XCTest
@testable import NotesCore

final class PaperDrawingIEngineTests:XCTestCase{
    func testTrueGlobalPressureDisableCapturedInNewMarksAndProtectedInput()throws{
        let original=DrawingDocument(width:256,height:256)
        let legacy=try DrawingDocumentCodec.encode(original)
        var e=DrawingEngine(document:original)
        XCTAssertTrue(e.selectAdvancedBrush("advanced.paper-studio-pen"))
        let low=DrawingPoint(x:0.2,y:0.2,pressure:0.1,tilt:0.3)
        let high=DrawingPoint(x:0.8,y:0.8,pressure:0.9,tilt:0.6)
        var input=AdvancedInputSettings(pressureSensitivity:0.75,pressureCurve:[0,0.1,0.4,0.8])
        XCTAssertNotEqual(input.calibrated(low,width:256,height:256,stylus:true).pressure,input.calibrated(high,width:256,height:256,stylus:true).pressure)
        input.pressureEnabled=false;input.pencilDoubleTap="eraser";input.drawingHand="left"
        XCTAssertEqual(input.calibrated(low,width:256,height:256,stylus:true).pressure,1)
        XCTAssertEqual(input.calibrated(high,width:256,height:256,stylus:true).pressure,1)
        XCTAssertTrue(e.setAdvancedInputSettings(input))
        XCTAssertTrue(e.begin(low));e.append(high);XCTAssertTrue(e.end())
        let stroke=try XCTUnwrap(e.document.activeLayer.objects.last)
        XCTAssertTrue(stroke.points.allSatisfy{$0.pressure==1})
        XCTAssertEqual(stroke.advancedBrush?.pressureEnabled,false)
        XCTAssertNil(e.advancedBrushState.selectedProfile.settings.pressureEnabled)
        var invalid=input;invalid.drawingHand="centre";XCTAssertFalse(e.setAdvancedInputSettings(invalid))
        invalid=input;invalid.pencilDoubleTap="unsupported";XCTAssertFalse(e.setAdvancedInputSettings(invalid))
        input.pressureEnabled=true;XCTAssertTrue(e.setAdvancedInputSettings(input))
        XCTAssertEqual(e.document.activeLayer.objects.first,stroke)
        XCTAssertTrue(e.begin(low));e.append(high);XCTAssertTrue(e.end())
        XCTAssertNotEqual(e.document.activeLayer.objects.last?.points.first?.pressure,1)
        let current=e.document,wire=try DrawingDocumentCodec.encode(current)
        XCTAssertTrue(current.paperFeatures?.contains("stylus-input")==true)
        XCTAssertEqual(try DrawingDocumentCodec.decode(wire),current)
        var bad=try XCTUnwrap(JSONSerialization.jsonObject(with:wire) as? [String:Any]);bad["schemaVersion"]=1
        XCTAssertThrowsError(try DrawingDocumentCodec.decode(JSONSerialization.data(withJSONObject:bad)))
        XCTAssertEqual(try DrawingDocumentCodec.decode(legacy),original)
    }
    func testExplicitPresetSourceColorCandidateSaveAndPortableProtection()throws{
        var e=DrawingEngine()
        let old=try XCTUnwrap(e.advancedBrushState.allProfiles.first{!AdvancedBrushCatalog.paperProfileIds.contains($0.id)})
        XCTAssertTrue(e.selectAdvancedBrush(old.id));XCTAssertTrue(e.saveAdvancedBrush("Legacy brush"))
        XCTAssertEqual(e.document.schemaVersion,1);XCTAssertFalse(e.advancedBrushState.selectedProfile.hasPaperPresetMetadata)
        let savedOld=e.advancedBrushState.selectedProfile
        let studio=try XCTUnwrap(e.advancedBrushState.allProfiles.first{$0.id=="advanced.paper-studio-pen"})
        XCTAssertTrue(e.setAdvancedForeground("#AABBCC"))
        var candidate=studio.settings;candidate.size=17
        XCTAssertTrue(e.applyPaperBrushPreset(id:savedOld.id,sourceBrushID:studio.id,settings:candidate,includeColor:false))
        XCTAssertEqual(e.advancedBrushState.draftSourceBrushId,studio.id)
        XCTAssertEqual(e.brush.toolId,studio.baseToolId);XCTAssertEqual(e.brush.size,17);XCTAssertEqual(e.brush.color,"#AABBCC")
        XCTAssertEqual(e.advancedBrushState.custom.first,savedOld)
        XCTAssertTrue(e.saveAdvancedBrush("Botanical ink",asNew:true,includeColor:true))
        let saved=e.advancedBrushState.selectedProfile
        XCTAssertEqual(saved.presetColor,"#AABBCC");XCTAssertEqual(saved.sourceBrushId,studio.id);XCTAssertEqual(saved.settings,candidate)
        XCTAssertEqual(e.advancedBrushState.custom.first{$0.id==savedOld.id},savedOld)
        XCTAssertTrue(e.setAdvancedForeground("#112233"))
        XCTAssertTrue(e.selectAdvancedBrush(saved.id,includeColor:false));XCTAssertEqual(e.brush.color,"#112233")
        XCTAssertTrue(e.selectAdvancedBrush(saved.id,includeColor:true));XCTAssertEqual(e.brush.color,"#AABBCC")
        XCTAssertTrue(e.document.paperFeatures?.contains("brush-preset-metadata")==true)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document)
        let pack=try AdvancedBrushCodec.encodePack(AdvancedBrushPack(profiles:[saved]))
        XCTAssertEqual(try AdvancedBrushCodec.decodePack(pack).profiles,[saved])
        var wire=try XCTUnwrap(JSONSerialization.jsonObject(with:pack) as? [String:Any]);XCTAssertEqual(wire["schemaVersion"] as? Int,2)
        wire["schemaVersion"]=1;XCTAssertThrowsError(try AdvancedBrushCodec.decodePack(JSONSerialization.data(withJSONObject:wire)))
        let lib=e.captureAdvancedStudioPresetLibrary(),bytes=try lib.encoded()
        XCTAssertEqual(try AdvancedStudioPresetLibrary.decode(bytes),lib)
        wire=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any]);XCTAssertEqual(wire["schemaVersion"] as? Int,2)
        wire["schemaVersion"]=1;XCTAssertThrowsError(try AdvancedStudioPresetLibrary.decode(JSONSerialization.data(withJSONObject:wire)))
        let before=e.document
        XCTAssertFalse(e.applyPaperBrushPreset(id:saved.id,sourceBrushID:"not-real",settings:candidate,includeColor:true));XCTAssertEqual(e.document,before)
    }
    private func framedArtwork()throws->DrawingDocument{
        var e=DrawingEngine(document:DrawingDocument(width:320,height:220))
        XCTAssertTrue(e.insertAdvancedText("Real artwork",at:GeometryPoint(x:45,y:80),style:AdvancedTextStyle()))
        let textID=try XCTUnwrap(e.selection.first)
        let curve=GeometryRegion(contours:[try DrawingGeometry.shape(id:"curve",rect:GeometryRect(x:40,y:70,width:180,height:80))])
        XCTAssertTrue(e.insertAdvancedVector(curve,style:AdvancedVectorStyle()))
        let pathID=try XCTUnwrap(e.selection.first);XCTAssertTrue(e.setAdvancedTextPath(textID,pathObjectId:pathID))
        let root=AdvancedLayerFolder(name:"Ink"),child=AdvancedLayerFolder(name:"Details",parentId:root.id)
        let a=GeometryDiagramNode(id:"root",title:"Root",rect:GeometryRect(x:0.1,y:0.1,width:0.2,height:0.2))
        let b=GeometryDiagramNode(id:"branch",title:"Branch",rect:GeometryRect(x:0.6,y:0.6,width:0.2,height:0.2))
        let graph=GeometryDiagramGraph(nodes:[a,b],edges:[GeometryDiagramEdge(id:"edge",fromId:a.id,toId:b.id)],rootId:a.id)
        let stroke=DrawingObject(points:[DrawingPoint(x:0.1,y:0.2),DrawingPoint(x:0.4,y:0.5)])
        var follow=stroke;follow.id=UUID().uuidString.lowercased();follow.sourceStrokeId=stroke.id
        var layer=e.document.activeLayer;layer.folderId=child.id;layer.group="Ink / Details";layer.objects.append(contentsOf:[stroke,follow]);layer.advancedDiagramGraph=graph
        var frame=e.document.activeFrame;frame.layers=[layer];frame.layerFolders=[root,child]
        let track=AdvancedAnimationTrack(targetId:textID,targetKind:"object",channel:"opacity",keyframes:[.init(timeMs:0,value:1),.init(timeMs:400,value:0.5)])
        let scene=AdvancedAnimationScene(name:"Original",durationMs:500,clips:[.init(frameId:frame.id,startMs:0,durationMs:500)],tracks:[track])
        var d=e.document;d.frames=[frame];d.advancedAnimationState=AdvancedAnimationState(scenes:[scene],activeSceneId:scene.id);return d
    }
    func testAtomicDuplicateRemapsAllReferencesPreservesTracksAndUndo()throws{
        let before=try framedArtwork();XCTAssertTrue(before.isValid)
        var e=DrawingEngine(document:before);XCTAssertTrue(e.appendAdvancedAnimationFrame(duplicate:true))
        let after=e.document,copy=after.activeFrame,original=before.activeFrame
        XCTAssertEqual(after.frames.first,original);XCTAssertNotEqual(copy.id,original.id)
        let folders=try XCTUnwrap(copy.layerFolders);XCTAssertNotEqual(folders.map{$0.id},original.layerFolders?.map{$0.id})
        XCTAssertEqual(folders.last?.parentId,folders.first?.id);XCTAssertEqual(copy.layers.first?.folderId,folders.last?.id)
        let objects=copy.layers[0].objects
        XCTAssertEqual(objects.first{$0.kind=="path"}?.id,objects.first{$0.kind=="text"}?.advancedTextPathObjectId)
        let strokes=objects.filter{$0.kind=="stroke"};XCTAssertEqual(strokes.last?.sourceStrokeId,strokes.first?.id)
        let graph=try XCTUnwrap(copy.layers[0].advancedDiagramGraph)
        XCTAssertEqual(graph.nodes.first?.id,graph.rootId);XCTAssertEqual(graph.nodes.last?.id,graph.edges.first?.toId)
        XCTAssertNotEqual(graph.nodes.first?.id,original.layers[0].advancedDiagramGraph?.nodes.first?.id)
        let state=try XCTUnwrap(after.advancedAnimationState),scene=try XCTUnwrap(state.activeScene)
        XCTAssertEqual(scene.tracks,before.advancedAnimationState?.activeScene?.tracks)
        XCTAssertEqual(scene.clips.last,AdvancedFrameClip(frameId:copy.id,startMs:500,durationMs:copy.durationMs));XCTAssertEqual(state.playheadMs,500)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(after)),after)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,before);XCTAssertFalse(e.canUndo)
        XCTAssertTrue(e.redo());XCTAssertEqual(e.document,after);XCTAssertFalse(e.canRedo)
    }
    func testInitialProjectionAtomicAndLimitsRefuseWithoutMutation()throws{
        let d=DrawingDocument(width:256,height:256)
        var e=DrawingEngine(document:d)
        var projection=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:d.activeFrameId,durationMs:125))
        projection.fps=12;projection.loopPlayback=true
        XCTAssertTrue(e.appendAdvancedAnimationFrame(duplicate:false,initialState:projection))
        let after=e.document;XCTAssertEqual(after.frames.count,2);XCTAssertEqual(after.advancedAnimationState?.activeScene?.clips.count,2)
        XCTAssertEqual(after.activeFrame.durationMs,83);XCTAssertTrue(after.activeLayer.objects.isEmpty)
        XCTAssertTrue(after.paperFeatures?.contains("animation-playback")==true)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,d);XCTAssertFalse(e.canUndo)
        XCTAssertTrue(e.redo());XCTAssertEqual(e.document,after)
        XCTAssertFalse(e.appendAdvancedAnimationFrame(duplicate:false,sourceFrameID:"missing"));XCTAssertEqual(e.document,after)
        var huge=projection;huge.scenes[0].durationMs=120000;huge.scenes[0].clips=[.init(frameId:d.activeFrameId,startMs:0,durationMs:120000)]
        var guarded=DrawingEngine(document:d)
        XCTAssertFalse(guarded.appendAdvancedAnimationFrame(duplicate:false,initialState:huge));XCTAssertEqual(guarded.document,d);XCTAssertFalse(guarded.canUndo)
    }
    func testIndependentOnionOpacityAndLoopRoundTrip()throws{
        let d=DrawingDocument(width:128,height:128)
        var state=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:d.activeFrameId,durationMs:500));state.playheadMs=200
        let tuned=try XCTUnwrap(state.settingOnionOpacities(previous:0.32,next:0.76)?.settingLoopPlayback(false))
        XCTAssertEqual(try XCTUnwrap(tuned.onionSamples().first{$0.previous}).opacity,0.16,accuracy:1e-12)
        XCTAssertEqual(try XCTUnwrap(tuned.onionSamples().first{!$0.previous}).opacity,0.38,accuracy:1e-12)
        XCTAssertEqual(try XCTUnwrap(state.onionSamples().first{$0.previous}).opacity,0.2,accuracy:1e-12);XCTAssertNil(state.loopPlayback)
        var e=DrawingEngine(document:d);XCTAssertTrue(e.setAdvancedAnimationState(tuned));XCTAssertEqual(e.document.paperFeatures,["animation-playback"])
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)).advancedAnimationState,tuned)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,d)
    }
    func testUnchangedLegacyScopedDuplicateIDsRemainCopyable(){
        var shared=DrawingObject(points:[DrawingPoint(x:0.1,y:0.1),DrawingPoint(x:0.5,y:0.5)])
        shared.sourceStrokeId=shared.id;var black=shared;black.color="#000000"
        let frame=DrawingFrame(layers:[DrawingLayer(objects:[shared]),DrawingLayer(objects:[black])])
        let original=DrawingDocument(width:256,height:256,frames:[frame])
        XCTAssertTrue(original.isValid);XCTAssertEqual(original.schemaVersion,1)
        var e=DrawingEngine(document:original);XCTAssertTrue(e.duplicateFrame())
        let after=e.document,marks=after.activeFrame.layers.compactMap{$0.objects.first}
        XCTAssertEqual(Set(marks.map{$0.id}).count,2);XCTAssertTrue(marks.allSatisfy{$0.id==$0.sourceStrokeId})
        XCTAssertEqual(marks.map{$0.color},[shared.color,"#000000"]);XCTAssertEqual(after.frames.first,frame);XCTAssertEqual(after.schemaVersion,1)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,original)
        XCTAssertFalse(e.appendAdvancedAnimationFrame(duplicate:true));XCTAssertEqual(e.document,original)
    }
}
