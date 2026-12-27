import XCTest
@testable import NotesCore

final class AdvancedPhysicsMotionTests:XCTestCase{
    private func track(_ settings:AdvancedPhysicsMotionSettings,start:Int=0,end:Int=3000)throws->AdvancedAnimationTrack{
        .init(targetId:"shape",targetKind:"object",channel:"translation-y",keyframes:try AdvancedPhysicsMotion.keyframes(startMs:start,endMs:end,settings:settings))
    }
    func testActualAnalyticGravityBounceAndRestitution()throws{
        let t=try track(.init(destination:0.5,gravity:1,restitution:0.5),start:100,end:3100)
        XCTAssertTrue(t.isValid(durationMs:3100));XCTAssertEqual(t.keyframes.first?.timeMs,100);XCTAssertEqual(t.keyframes.last?.timeMs,3100)
        let oracles:[(Int,Double)]=[(100,0),(600,0.125),(1100,0.5),(1600,0.375),(2100,0.5),(2350,0.46875),(2600,0.5)]
        for (ms,value) in oracles{XCTAssertEqual(t.valueAt(ms),value,accuracy:1e-8,"Analytic collision/apex \(ms)")}
        XCTAssertTrue(t.keyframes.allSatisfy{$0.value<=0.5 && $0.easing=="linear"})
        let rest=try track(.init(startValue:0.6,destination:0.6,initialVelocity:-1,gravity:2,restitution:0))
        XCTAssertEqual(rest.valueAt(500),0.35,accuracy:1e-8);XCTAssertEqual(rest.valueAt(1000),0.6,accuracy:1e-8);XCTAssertEqual(rest.valueAt(2500),0.6,accuracy:1e-8)
        let impact=try track(.init(startValue:0.6,destination:0.6,initialVelocity:1,gravity:2,restitution:0.5))
        XCTAssertEqual(impact.valueAt(250),0.5375,accuracy:1e-8);XCTAssertEqual(impact.valueAt(500),0.6,accuracy:1e-8)
    }
    func testUndampedCriticalAndOverdampedSpringClosedFormOracles()throws{
        let u=try track(.init(kind:"damped-spring",startValue:0.4,destination:0,frequencyHz:1,dampingRatio:0),end:1000)
        let oracles:[(Int,Double)]=[(0,0.4),(250,0),(500,-0.4),(750,0),(1000,0.4)]
        for(ms,v)in oracles{XCTAssertEqual(u.valueAt(ms),v,accuracy:1e-8)}
        let critical=try track(.init(kind:"damped-spring",startValue:0.5,destination:0,frequencyHz:1/(2*Double.pi),dampingRatio:1),end:2000)
        XCTAssertEqual(critical.valueAt(1000),exp(-1.0),accuracy:1e-8);XCTAssertEqual(critical.valueAt(2000),1.5*exp(-2.0),accuracy:1e-8)
        let over=try track(.init(kind:"damped-spring",startValue:0.5,destination:0,frequencyHz:1/(2*Double.pi),dampingRatio:2),end:2000)
        let expected=0.5*exp(-2.0)*(cosh(sqrt(3.0))+2/sqrt(3.0)*sinh(sqrt(3.0)))
        XCTAssertEqual(over.valueAt(1000),expected,accuracy:1e-8);XCTAssertTrue(zip(over.keyframes,over.keyframes.dropFirst()).allSatisfy{$0.0.value >= $0.1.value})
    }
    func testAdaptiveInterpolationMatchesIndependentAnalyticValuesAtEveryMillisecond()throws{
        let ballistic=try track(.init(destination:2,gravity:2,sampleHz:12),end:600)
        XCTAssertGreaterThan(ballistic.keyframes.count,9)
        for ms in 0...600{let t=Double(ms)/1000;XCTAssertEqual(ballistic.valueAt(ms),t*t,accuracy:0.00105)}
        let spring=try track(.init(kind:"damped-spring",startValue:0.3,destination:0,frequencyHz:4,dampingRatio:0,sampleHz:12),end:1000)
        XCTAssertGreaterThan(spring.keyframes.count,13);XCTAssertLessThanOrEqual(spring.keyframes.count,512)
        for ms in 0...1000{let expected=0.3*cos(8*Double.pi*Double(ms)/1000);XCTAssertEqual(spring.valueAt(ms),expected,accuracy:0.0011,"Spring \(ms)")}
    }
    func testBoundedAndConflictSafeTimelineBakePreservesOtherData()throws{
        let base=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:"paper",durationMs:5000)),id=base.activeSceneId
        var old=try XCTUnwrap(base.upsertingKeyframe(sceneId:id,targetId:"shape",targetKind:"object",channel:"translation-y",timeMs:0,value:0.1,easing:"hold"))
        old=try XCTUnwrap(old.upsertingKeyframe(sceneId:id,targetId:"shape",targetKind:"object",channel:"translation-y",timeMs:2000,value:0.2,easing:"ease-out"))
        old=try XCTUnwrap(old.upsertingKeyframe(sceneId:id,targetId:"shape",targetKind:"object",channel:"translation-y",timeMs:5000,value:0.3,easing:"linear"))
        old=try XCTUnwrap(old.upsertingKeyframe(sceneId:id,targetId:"shape",targetKind:"object",channel:"opacity",timeMs:0,value:0.8,easing:"hold"))
        let first=try XCTUnwrap(old.activeScene?.tracks.first{$0.channel=="translation-y"}),settings=AdvancedPhysicsMotionSettings(destination:0.8)
        XCTAssertThrowsError(try AdvancedPhysicsMotion.bake(state:old,sceneId:id,targetId:"shape",targetKind:"object",channel:"translation-y",startMs:1000,endMs:3000,settings:settings))
        let baked=try AdvancedPhysicsMotion.bake(state:old,sceneId:id,targetId:"shape",targetKind:"object",channel:"translation-y",startMs:1000,endMs:3000,settings:settings,replaceExisting:true)
        let after=try XCTUnwrap(baked.activeScene?.tracks.first{$0.channel=="translation-y"});XCTAssertEqual(first.id,after.id)
        XCTAssertEqual(first.keyframes.first,after.keyframes.first);XCTAssertEqual(first.keyframes.last,after.keyframes.last);XCTAssertEqual(old.activeScene?.tracks.last,baked.activeScene?.tracks.last)
        XCTAssertTrue(baked.isValid);XCTAssertEqual(try JSONDecoder().decode(AdvancedAnimationState.self,from:JSONEncoder().encode(baked)),baked)
        XCTAssertEqual(try XCTUnwrap(baked.evaluate(sceneId:id,timeMs:1500)?.motions.first).opacity,0.8,accuracy:1e-9);XCTAssertEqual(try XCTUnwrap(old.evaluate(sceneId:id,timeMs:1500)?.motions.first).translationY,0.1,accuracy:1e-9)
        XCTAssertThrowsError(try AdvancedPhysicsMotion.bake(state:old,sceneId:id,targetId:"shape",targetKind:"object",channel:"rotation",startMs:1000,endMs:3000,settings:settings))
        XCTAssertThrowsError(try AdvancedPhysicsMotion.bake(state:old,sceneId:id,targetId:"shape",targetKind:"object",channel:"translation-x",startMs:1000,endMs:6000,settings:settings))
        XCTAssertThrowsError(try AdvancedPhysicsMotion.keyframes(startMs:0,endMs:120000,settings:settings))
        XCTAssertThrowsError(try AdvancedPhysicsMotion.keyframes(startMs:0,endMs:3000,settings:.init(startValue:-2.9,destination:0.8,initialVelocity:-2,gravity:1)))
        XCTAssertThrowsError(try AdvancedPhysicsMotion.keyframes(startMs:0,endMs:1000,settings:.init(kind:"damped-spring",startValue:2.95,destination:2.95,initialVelocity:6,frequencyHz:0.1)))
        XCTAssertThrowsError(try AdvancedPhysicsMotion.keyframes(startMs:0,endMs:1000,settings:.init(gravity:.nan)))
    }
    func testActualDrawingEngineProjectionAndOneUndoForBothObjectAndLayer()throws{
        var e=DrawingEngine(document:DrawingDocument(width:256,height:128));let art=DrawingObject(kind:"shape",toolId:"shape.rectangle",points:[DrawingPoint(x:0.2,y:0.2),DrawingPoint(x:0.4,y:0.4)],shape:"rectangle")
        XCTAssertTrue(e.insertObjects([art]));let initial=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:e.document.activeFrameId,durationMs:2000))
        XCTAssertTrue(e.setAdvancedAnimationState(initial));let before=e.document,settings=AdvancedPhysicsMotionSettings(destination:0.5,gravity:1,restitution:0.5)
        let state=try AdvancedPhysicsMotion.bake(state:initial,sceneId:initial.activeSceneId,targetId:art.id,targetKind:"object",channel:"translation-y",startMs:0,endMs:2000,settings:settings)
        XCTAssertTrue(e.setAdvancedAnimationState(state));XCTAssertEqual(art,e.document.activeLayer.objects.first)
        let projected=try AdvancedAnimationMedia.project(document:e.document,state:state,sceneId:state.activeSceneId,timeMs:500),affine=try XCTUnwrap(projected.document.activeLayer.objects.first?.advancedAffine)
        XCTAssertEqual(affine.ty,0.125,accuracy:1e-9);XCTAssertEqual(affine.tx,0,accuracy:1e-9)
        XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document);XCTAssertTrue(e.redo());XCTAssertEqual(state,e.advancedAnimationState)
        let saved=e.document,layered=try AdvancedPhysicsMotion.bake(state:state,sceneId:state.activeSceneId,targetId:e.document.activeLayerId,targetKind:"layer",channel:"translation-x",startMs:0,endMs:2000,settings:settings)
        XCTAssertTrue(e.setAdvancedAnimationState(layered));let plan=try AdvancedAnimationMedia.project(document:e.document,state:layered,sceneId:layered.activeSceneId,timeMs:500)
        XCTAssertEqual(try XCTUnwrap(plan.layerAffines[e.document.activeLayerId]).tx,0.125,accuracy:1e-9);XCTAssertEqual(art,e.document.activeLayer.objects.first)
        XCTAssertTrue(e.undo());XCTAssertEqual(saved,e.document)
        let invalid=try AdvancedPhysicsMotion.bake(state:state,sceneId:state.activeSceneId,targetId:"missing-target",targetKind:"object",channel:"translation-y",startMs:0,endMs:1000,settings:settings)
        XCTAssertFalse(e.setAdvancedAnimationState(invalid));XCTAssertEqual(saved,e.document)
    }
}
