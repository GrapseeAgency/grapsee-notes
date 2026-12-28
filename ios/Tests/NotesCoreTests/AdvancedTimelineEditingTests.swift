import XCTest
@testable import NotesCore

final class AdvancedTimelineEditingTests:XCTestCase{
    private struct Fixture{var engine:DrawingEngine;let state:AdvancedAnimationState,sceneId:String,objectId:String,layerId:String,x:String,y:String,opacity:String}
    private func fixture()throws->Fixture{
        var e=DrawingEngine(document:DrawingDocument(width:1024,height:640));let region=GeometryRegion(contours:[try DrawingGeometry.shape(id:"rectangle",rect:GeometryRect(x:30,y:40,width:120,height:100))]);XCTAssertTrue(e.insertAdvancedVector(region,style:AdvancedVectorStyle(fillColor:"#8B4411")))
        let objectId=try XCTUnwrap(e.selection.first),layerId=e.document.activeLayerId;var s=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:e.document.activeFrameId,durationMs:1000)),id=s.activeSceneId
        func put(_ target:String,_ kind:String,_ channel:String,_ at:Int,_ value:Double,_ easing:String="linear")throws{s=try XCTUnwrap(s.upsertingKeyframe(sceneId:id,targetId:target,targetKind:kind,channel:channel,timeMs:at,value:value,easing:easing))}
        try put(objectId,"object","translation-x",0,0);try put(objectId,"object","translation-x",200,0.25,"ease-in");try put(objectId,"object","translation-x",800,0.75);try put(objectId,"object","translation-y",300,0.35,"hold");try put(objectId,"object","translation-y",900,0.7);try put(layerId,"layer","opacity",400,0.5)
        XCTAssertTrue(e.setAdvancedAnimationState(s));let tracks=try XCTUnwrap(s.activeScene).tracks
        return .init(engine:e,state:s,sceneId:id,objectId:objectId,layerId:layerId,x:tracks.first{$0.channel=="translation-x"}!.id,y:tracks.first{$0.channel=="translation-y"}!.id,opacity:tracks.first{$0.channel=="opacity"}!.id)
    }
    private func ref(_ id:String,_ time:Int)->AdvancedTimelineKeyRef{.init(trackId:id,timeMs:time)}
    func testDirectMultiTrackMoveChangesActualProjectedObjectOneUndo()throws{
        var f=try fixture();let result=try AdvancedTimelineEditing.move(f.state,sceneId:f.sceneId,selection:[ref(f.x,200),ref(f.y,300)],deltaMs:250)
        XCTAssertEqual(result.selection,[ref(f.x,450),ref(f.y,550)]);let tracks=try XCTUnwrap(result.state.activeScene).tracks
        XCTAssertEqual(tracks.first{$0.id==f.x}?.keyframes.map(\.timeMs),[0,450,800]);XCTAssertEqual(tracks.first{$0.id==f.y}?.keyframes.map(\.timeMs),[550,900])
        let evaluated=try XCTUnwrap(result.state.evaluate(sceneId:f.sceneId,timeMs:450)?.motions.first{$0.targetId==f.objectId});XCTAssertEqual(evaluated.translationX,0.25,accuracy:1e-12)
        let projected=try AdvancedAnimationMedia.prepare(document:f.engine.document,state:result.state).project(sceneId:f.sceneId,timeMs:450);XCTAssertEqual(try XCTUnwrap(projected.document.activeLayer.objects.first?.advancedAffine?.tx),0.25,accuracy:1e-8)
        let before=f.engine.document;XCTAssertTrue(f.engine.setAdvancedAnimationState(result.state));let after=f.engine.document;XCTAssertTrue(f.engine.undo());XCTAssertEqual(f.engine.document,before);XCTAssertTrue(f.engine.redo());XCTAssertEqual(f.engine.document,after)
        XCTAssertEqual(f.state.activeScene?.tracks.first{$0.id==f.x}?.keyframes.map(\.timeMs),[0,200,800])
    }
    func testCollisionsAndBoundsRejectWholeEditUnlessReplacementIsExplicit()throws{
        let f=try fixture(),selected:Set<AdvancedTimelineKeyRef>=[ref(f.x,200),ref(f.y,300)],before=f.engine.document
        XCTAssertThrowsError(try AdvancedTimelineEditing.move(f.state,sceneId:f.sceneId,selection:selected,deltaMs:600));XCTAssertThrowsError(try AdvancedTimelineEditing.move(f.state,sceneId:f.sceneId,selection:selected,deltaMs:-301));XCTAssertThrowsError(try AdvancedTimelineEditing.move(f.state,sceneId:f.sceneId,selection:selected,deltaMs:Int.max));XCTAssertEqual(before,f.engine.document)
        let replaced=try AdvancedTimelineEditing.move(f.state,sceneId:f.sceneId,selection:selected,deltaMs:600,replaceExisting:true);let tracks=try XCTUnwrap(replaced.state.activeScene).tracks
        XCTAssertEqual(tracks.first{$0.id==f.x}?.keyframes.map(\.timeMs),[0,800]);XCTAssertEqual(tracks.first{$0.id==f.x}?.keyframes.last?.value,0.25);XCTAssertEqual(tracks.first{$0.id==f.y}?.keyframes.map(\.timeMs),[900]);XCTAssertEqual(tracks.first{$0.id==f.y}?.keyframes.first?.easing,"hold")
        let shift=try AdvancedTimelineEditing.move(f.state,sceneId:f.sceneId,selection:[ref(f.x,0),ref(f.x,200)],deltaMs:200);XCTAssertEqual(shift.state.activeScene?.tracks.first{$0.id==f.x}?.keyframes.map(\.timeMs),[200,400,800])
    }
    func testClipboardPreservesIndependentChannelsOffsetsAndOnlyExplicitRetargeting()throws{
        let f=try fixture(),selected:Set<AdvancedTimelineKeyRef>=[ref(f.x,200),ref(f.y,300)],clip=try AdvancedTimelineEditing.copy(f.state,sceneId:f.sceneId,selection:selected)
        XCTAssertEqual(clip.entries.map(\.offsetMs),[0,100]);XCTAssertEqual(clip.entries.map(\.easing),["ease-in","hold"])
        let paste=try AdvancedTimelineEditing.paste(f.state,sceneId:f.sceneId,clipboard:clip,atMs:500);XCTAssertEqual(paste.selection,[ref(f.x,500),ref(f.y,600)])
        let target=try AdvancedTimelineEditing.paste(f.state,sceneId:f.sceneId,clipboard:clip,atMs:500,targetId:f.layerId,targetKind:"layer");let layerTracks=try XCTUnwrap(target.state.activeScene).tracks.filter{$0.targetId==f.layerId};XCTAssertEqual(layerTracks.count,3);XCTAssertEqual(layerTracks.first{$0.channel=="translation-x"}?.keyframes.first?.value,0.25)
        let multi=try AdvancedTimelineEditing.copy(f.state,sceneId:f.sceneId,selection:selected.union([ref(f.opacity,400)]));XCTAssertThrowsError(try AdvancedTimelineEditing.paste(f.state,sceneId:f.sceneId,clipboard:multi,atMs:500,targetId:f.layerId,targetKind:"layer"));XCTAssertThrowsError(try AdvancedTimelineEditing.paste(f.state,sceneId:f.sceneId,clipboard:clip,atMs:800));XCTAssertThrowsError(try AdvancedTimelineEditing.paste(f.state,sceneId:f.sceneId,clipboard:clip,atMs:950))
    }
    func testHitRangeRetimeAndDeleteUseActualKeysNotPlayhead()throws{
        let f=try fixture(),x=try XCTUnwrap(f.state.activeScene?.tracks.first{$0.id==f.x})
        XCTAssertEqual(AdvancedTimelineEditing.nearest(track:x,timeMs:211,toleranceMs:20),ref(f.x,200));XCTAssertNil(AdvancedTimelineEditing.nearest(track:x,timeMs:500,toleranceMs:20))
        let range=try AdvancedTimelineEditing.range(f.state,sceneId:f.sceneId,trackIds:[f.x,f.y],startMs:100,endMs:400);XCTAssertEqual(range,[ref(f.x,200),ref(f.y,300)])
        let scaled=try AdvancedTimelineEditing.scale(f.state,sceneId:f.sceneId,selection:range,anchorMs:100,factor:2);XCTAssertEqual(scaled.selection,[ref(f.x,300),ref(f.y,500)])
        let delete=try AdvancedTimelineEditing.remove(f.state,sceneId:f.sceneId,selection:[ref(f.opacity,400)]);XCTAssertFalse(try XCTUnwrap(delete.state.activeScene).tracks.contains{$0.id==f.opacity});XCTAssertEqual(delete.state.activeScene?.tracks.count,2)
        XCTAssertThrowsError(try AdvancedTimelineEditing.remove(f.state,sceneId:f.sceneId,selection:[ref(f.x,222)]))
        XCTAssertEqual(f.state,try JSONDecoder().decode(AdvancedAnimationState.self,from:JSONEncoder().encode(f.state)))
    }
}
