import XCTest
@testable import NotesCore
final class AdvancedTimingCurveTests:XCTestCase{
    private let rootCurve=AdvancedTimingCurve(x1:0,y1:1.0/3,x2:0,y2:2.0/3)
    private let cubeCurve=AdvancedTimingCurve(x1:1.0/3,y1:0,x2:2.0/3,y2:0)
    func testIndependentlyAnalyticMonotonicTimeSolvingAndBounds()throws{
        XCTAssertTrue(rootCurve.isValid);XCTAssertEqual(try XCTUnwrap(rootCurve.value(fraction:0.125)),0.5,accuracy:1e-10)
        XCTAssertEqual(try XCTUnwrap(cubeCurve.value(fraction:0.5)),0.125,accuracy:1e-10);XCTAssertEqual(rootCurve.value(fraction:0),0);XCTAssertEqual(rootCurve.value(fraction:1),1)
        var previous=0.0
        for i in 0...1000{let t=Double(i)/1000,actual=try XCTUnwrap(rootCurve.value(fraction:t));XCTAssertGreaterThanOrEqual(actual,previous);XCTAssertEqual(actual,cbrt(t),accuracy:1e-9);previous=actual}
        XCTAssertFalse(AdvancedTimingCurve(x1:0.8,y1:0.2,x2:0.2,y2:0.8).isValid);XCTAssertFalse(AdvancedTimingCurve(x1:0.2,y1:0.8,x2:0.8,y2:0.2).isValid);XCTAssertFalse(AdvancedTimingCurve(x1:0.2,y1:.nan,x2:0.8,y2:1).isValid)
        XCTAssertNil(AdvancedAnimationEasing.value("custom",fraction:0.5));XCTAssertNil(AdvancedAnimationEasing.value("linear",fraction:0.5,curve:rootCurve));XCTAssertEqual(AdvancedAnimationEasing.value("linear",fraction:0.5),0.5)
    }
    func testRealProjectedTimingPersistsInKeysClipboardRetimeAndArtworkUndo()throws{
        var engine=DrawingEngine(document:DrawingDocument(width:1024,height:640))
        let rectangle=try DrawingGeometry.shape(id:"rectangle",rect:GeometryRect(x:50,y:60,width:120,height:80))
        XCTAssertTrue(engine.insertAdvancedVector(GeometryRegion(contours:[rectangle]),style:AdvancedVectorStyle(fillColor:"#AA4422",strokeColor:nil)))
        let layer=engine.document.activeLayerId
        var state=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:engine.document.activeFrameId,durationMs:3000));let scene=state.activeSceneId
        state=try XCTUnwrap(state.upsertingKeyframe(sceneId:scene,targetId:layer,targetKind:"layer",channel:"translation-y",timeMs:0,value:0,easing:"linear"))
        state=try XCTUnwrap(state.upsertingKeyframe(sceneId:scene,targetId:layer,targetKind:"layer",channel:"translation-y",timeMs:1000,value:0.2,easing:"linear"))
        let track=try XCTUnwrap(state.activeScene?.tracks.first),picked:Set<AdvancedTimelineKeyRef>=[.init(trackId:track.id,timeMs:0)]
        XCTAssertTrue(engine.setAdvancedAnimationState(state));let before=engine.document
        let edit=try AdvancedTimelineEditing.setInterpolation(state,sceneId:scene,selection:picked,easing:"custom",curve:rootCurve)
        XCTAssertTrue(engine.setAdvancedAnimationState(edit.state));let after=engine.document
        let plan=try AdvancedAnimationMedia.prepare(document:after,state:edit.state).project(sceneId:scene,timeMs:125)
        XCTAssertEqual(try XCTUnwrap(plan.layerAffines[layer]?.ty),0.1,accuracy:1e-10);XCTAssertEqual(before.activeLayer.objects,plan.document.activeLayer.objects)
        XCTAssertTrue(engine.undo());XCTAssertEqual(before,engine.document);XCTAssertTrue(engine.redo());XCTAssertEqual(after,engine.document)
        XCTAssertEqual(after,try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(after)))
        let clip=try AdvancedTimelineEditing.copy(edit.state,sceneId:scene,selection:picked.union([.init(trackId:track.id,timeMs:1000)]))
        XCTAssertEqual(clip.entries.first?.timingCurve,rootCurve);XCTAssertNil(clip.entries.last?.timingCurve)
        let pasted=try AdvancedTimelineEditing.paste(edit.state,sceneId:scene,clipboard:clip,atMs:1500);XCTAssertEqual(pasted.state.activeScene?.tracks.first?.keyframes.first{$0.timeMs==1500}?.timingCurve,rootCurve)
        let moved=try AdvancedTimelineEditing.move(pasted.state,sceneId:scene,selection:[.init(trackId:track.id,timeMs:1500)],deltaMs:200);XCTAssertEqual(moved.state.activeScene?.tracks.first?.keyframes.first{$0.timeMs==1700}?.timingCurve,rootCurve)
        let scaled=try AdvancedTimelineEditing.scale(moved.state,sceneId:scene,selection:[.init(trackId:track.id,timeMs:1700)],anchorMs:0,factor:0.5);XCTAssertEqual(scaled.state.activeScene?.tracks.first?.keyframes.first{$0.timeMs==850}?.timingCurve,rootCurve)
        XCTAssertThrowsError(try AdvancedTimelineEditing.setInterpolation(state,sceneId:scene,selection:picked,easing:"custom"))
        let reset=try AdvancedTimelineEditing.setInterpolation(edit.state,sceneId:scene,selection:picked,easing:"ease-in")
        XCTAssertNil(reset.state.activeScene?.tracks.first?.keyframes.first?.timingCurve);XCTAssertEqual(reset.state.activeScene?.tracks.first?.keyframes.first?.easing,"ease-in")
    }
    func testCustomMotionPathAndInvalidWireAreRealAndStrict()throws{
        let engine=DrawingEngine(),state=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:engine.document.activeFrameId,durationMs:2000))
        let segment=AdvancedMotionSegment(start:.init(x:0,y:0),control1:.init(x:0.1,y:0),control2:.init(x:0.2,y:0),end:.init(x:0.3,y:0))
        var path=AdvancedMotionPath(targetId:engine.document.activeLayerId,targetKind:"layer",startMs:0,endMs:1000,easing:"custom",segments:[segment],timingCurve:rootCurve)
        XCTAssertTrue(path.isValid(durationMs:2000));XCTAssertEqual(path.pointAt(125).x,0.15,accuracy:1e-9)
        let revised=try XCTUnwrap(state.settingMotionPath(sceneId:state.activeSceneId,path:path));path.timingCurve=nil;XCTAssertNil(state.settingMotionPath(sceneId:state.activeSceneId,path:path))
        XCTAssertEqual(revised,try JSONDecoder().decode(AdvancedAnimationState.self,from:JSONEncoder().encode(revised)))
        var root=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(revised)) as? [String:Any]),scenes=try XCTUnwrap(root["scenes"] as? [[String:Any]])
        var paths=try XCTUnwrap(scenes[0]["motionPaths"] as? [[String:Any]]),curve=try XCTUnwrap(paths[0]["timingCurve"] as? [String:Any]);curve["x1"]="0";paths[0]["timingCurve"]=curve;scenes[0]["motionPaths"]=paths;root["scenes"]=scenes
        XCTAssertThrowsError(try JSONDecoder().decode(AdvancedAnimationState.self,from:JSONSerialization.data(withJSONObject:root)))
        XCTAssertFalse(String(decoding:try JSONEncoder().encode(state),as:UTF8.self).contains("timingCurve"))
    }
}
