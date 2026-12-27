import XCTest
@testable import NotesCore
final class AdvancedAnimationTimelineTests:XCTestCase {
    private func timeline()->AdvancedAnimationState{.init(scenes:[.init(id:"scene-a",name:"দৃশ্য",durationMs:1000,clips:[.init(frameId:"frame-a",startMs:0,durationMs:500),.init(frameId:"frame-b",startMs:500,durationMs:500)])],activeSceneId:"scene-a")}
    private func p(_ x:Double,_ y:Double=0)->AdvancedMotionPoint{.init(x:x,y:y)}
    func testEasingAndHold()throws{
        XCTAssertEqual(try XCTUnwrap(AdvancedAnimationEasing.value("ease-in",fraction:0.5)),0.3153568,accuracy:1e-6)
        XCTAssertEqual(try XCTUnwrap(AdvancedAnimationEasing.value("ease-out",fraction:0.5)),0.6846432,accuracy:1e-6)
        XCTAssertEqual(try XCTUnwrap(AdvancedAnimationEasing.value("ease-in-out",fraction:0.5)),0.5,accuracy:1e-8)
        XCTAssertEqual(AdvancedAnimationEasing.value("hold",fraction:0.999),0);XCTAssertEqual(AdvancedAnimationEasing.value("hold",fraction:1),1);XCTAssertNil(AdvancedAnimationEasing.value("bad",fraction:0.2))}
    func testTracksAndFullTurns()throws{
        let original=timeline();var s=original
        for(c,v) in [("translation-x",0.5),("scale-x",2.0),("rotation",360.0),("opacity",0.5)]{
            let ch=try XCTUnwrap(AdvancedAnimationChannel(rawValue:c))
            s=try XCTUnwrap(s.upsertingKeyframe(sceneId:"scene-a",targetId:"art-1",targetKind:"object",channel:c,timeMs:0,value:ch.neutral,easing:"linear"))
            s=try XCTUnwrap(s.upsertingKeyframe(sceneId:"scene-a",targetId:"art-1",targetKind:"object",channel:c,timeMs:1000,value:v,easing:"linear"))}
        s=try XCTUnwrap(s.upsertingKeyframe(sceneId:"scene-a",targetId:"layer-1",targetKind:"layer",channel:"opacity",timeMs:250,value:0.3,easing:"hold"))
        let a=try XCTUnwrap(s.evaluate(sceneId:"scene-a",timeMs:500)),m=try XCTUnwrap(a.motions.first{$0.targetKind=="object"})
        XCTAssertEqual(a.frameId,"frame-b");XCTAssertEqual(m.translationX,0.25,accuracy:1e-8);XCTAssertEqual(m.scaleX,1.5,accuracy:1e-8);XCTAssertEqual(m.rotation,180,accuracy:1e-8);XCTAssertEqual(m.opacity,0.75,accuracy:1e-8)
        XCTAssertEqual(a.motions.first{$0.targetKind=="layer"}?.opacity,0.3);XCTAssertTrue(original.activeScene?.tracks.isEmpty==true)
        XCTAssertTrue(s.referencesExist(frameIds:["frame-a","frame-b"],objectIds:["art-1"],layerIds:["layer-1"]));XCTAssertFalse(s.referencesExist(frameIds:["frame-a"],objectIds:["art-1"],layerIds:["layer-1"]))
        let r=try XCTUnwrap(s.activeScene?.tracks.first{$0.channel=="rotation"}),u=try XCTUnwrap(s.upsertingKeyframe(sceneId:"scene-a",targetId:"art-1",targetKind:"object",channel:"rotation",timeMs:1000,value:720,easing:"linear"))
        XCTAssertEqual(u.activeScene?.tracks.first{$0.channel=="rotation"}?.id,r.id);XCTAssertEqual(u.evaluate(sceneId:"scene-a",timeMs:500)?.motions.first{$0.targetKind=="object"}?.rotation,360)
        XCTAssertEqual(u.removingKeyframe(sceneId:"scene-a",trackId:r.id,timeMs:1000)?.activeScene?.tracks.first{$0.id==r.id}?.keyframes.count,1)
    }
    func testActualCubicArcMotion()throws{
        let a=AdvancedMotionSegment(start:p(0),control1:p(0.02),control2:p(0.08),end:p(0.1)),b=AdvancedMotionSegment(start:p(0.1),control1:p(0.2),control2:p(0.5),end:p(0.6))
        let path=AdvancedMotionPath(id:"motion",targetId:"art-1",targetKind:"object",startMs:0,endMs:1000,segments:[a,b])
        XCTAssertTrue(path.isValid(durationMs:1000));XCTAssertEqual(path.pointAt(500).x,0.3,accuracy:0.001)
        let curve=AdvancedMotionSegment(start:p(0),control1:p(0,0.6),control2:p(0.6,0.6),end:p(0.6));var c=path;c.segments=[curve]
        XCTAssertEqual(c.pointAt(500).x,0.3,accuracy:1e-6);XCTAssertEqual(c.pointAt(500).y,0.45,accuracy:1e-6)
        let w=try XCTUnwrap(timeline().settingMotionPath(sceneId:"scene-a",path:path)),s=try XCTUnwrap(w.upsertingKeyframe(sceneId:"scene-a",targetId:"art-1",targetKind:"object",channel:"translation-x",timeMs:0,value:0.2,easing:"linear"))
        XCTAssertEqual(try XCTUnwrap(s.evaluate(sceneId:"scene-a",timeMs:500)?.motions.first).translationX,0.5,accuracy:0.001)
        c.segments=[a,curve];XCTAssertNil(timeline().settingMotionPath(sceneId:"scene-a",path:c));XCTAssertTrue(s.removingMotionPath(sceneId:"scene-a",pathId:"motion")?.activeScene?.motionPaths.isEmpty==true)
    }
    func testSceneEditsOnion()throws{
        let a=timeline(),s=try XCTUnwrap(a.addingScene(frameId:"frame-c",name:"Scene 2",durationMs:200)),r=try XCTUnwrap(s.reorderingScene(s.activeSceneId,index:0)),m=try XCTUnwrap(r.namingScene(s.activeSceneId,name:"Renamed"))
        XCTAssertEqual(m.scenes.first?.name,"Renamed");XCTAssertEqual(m.removingScene(s.activeSceneId),a);XCTAssertNil(a.removingScene("scene-a"));XCTAssertNil(a.duration("scene-a",durationMs:499))
        let f=try XCTUnwrap(a.settingFps(25)),q=try XCTUnwrap(f.seeking(500)),o=try XCTUnwrap(q.settingOnion(previous:2,next:2,opacity:0.6)).onionSamples()
        XCTAssertEqual(o.map{$0.sample.timeMs},[420,460,580,540]);XCTAssertEqual(o.map{$0.sample.frameId},["frame-a","frame-a","frame-b","frame-b"]);XCTAssertEqual(o[0].opacity,0.2,accuracy:1e-8);XCTAssertEqual(o[1].opacity,0.3,accuracy:1e-8)
    }
    func testExportKeepsEveryShortSceneClipAndDuration()throws{
        let a=AdvancedAnimationScene(id:"short",name:"Short",durationMs:40,clips:[.init(frameId:"a",startMs:0,durationMs:20),.init(frameId:"b",startMs:20,durationMs:20)]),b=AdvancedAnimationScene(id:"next",name:"Next",durationMs:105,clips:[.init(frameId:"c",startMs:0,durationMs:105)])
        let s=AdvancedAnimationState(scenes:[a,b],activeSceneId:"short",fps:12),p=try XCTUnwrap(s.exportSamples())
        XCTAssertEqual(p.map{$0.frameId},["a","b","c","c"]);XCTAssertEqual(p.map{$0.globalTimeMs},[0,20,40,123]);XCTAssertEqual(p.map{$0.durationMs},[20,20,83,22]);XCTAssertEqual(p.reduce(0){$0+$1.durationMs},145)
        XCTAssertNil(s.exportSamples(maxFrames:3));XCTAssertNil(s.settingFps(13));let started=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:"long",name:"Long",durationMs:120000)),l=try XCTUnwrap(started.settingFps(60));XCTAssertEqual(l.exportSamples()?.count,7200);XCTAssertNil(l.addingScene(frameId:"extra",name:"Extra",durationMs:1000)?.exportSamples())}
    func testStrictRoundTripValidation()throws{
        let s=try XCTUnwrap(timeline().upsertingKeyframe(sceneId:"scene-a",targetId:"art-1",targetKind:"object",channel:"rotation",timeMs:0,value:0,easing:"hold"))
        let data=try JSONEncoder().encode(s);XCTAssertEqual(try JSONDecoder().decode(AdvancedAnimationState.self,from:data),s)
        var j=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any]);j["fps"]=24.5;XCTAssertThrowsError(try JSONDecoder().decode(AdvancedAnimationState.self,from:JSONSerialization.data(withJSONObject:j)))
        XCTAssertNil(s.upsertingKeyframe(sceneId:"scene-a",targetId:"art-1",targetKind:"object",channel:"scale-x",timeMs:0,value:0,easing:"linear"));XCTAssertNil(s.upsertingKeyframe(sceneId:"scene-a",targetId:"art-1",targetKind:"object",channel:"opacity",timeMs:0,value:2,easing:"linear"));XCTAssertNil(s.seeking(-1));XCTAssertNil(s.settingOnion(previous:9,next:0,opacity:0.4));var invalid=s;invalid.scenes+=s.scenes;XCTAssertFalse(invalid.isValid)
    }
}
