import XCTest
@testable import NotesCore
final class AdvancedMediaOperationTests:XCTestCase{
    private let png="iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAfElEQVR4nBXK2UJBUQBA0WPIVCGhUAohc2Ya9P9fda3zsPbTDiGEJIQUaTJkuSFHnlCQIiVuueOeMpU4VOWBGo/UadDkKQ7P0qJNhxde6fIWh3fp0WfAB0NGjOPwKROmzJizYMkqDl+yZsOWHXsOHONwkjPf/PDLHxf+kysuRUehWLgGmgAAAABJRU5ErkJggg=="
    private func image()->DrawingObject{.init(kind:"image",toolId:"import.image",points:[.init(x:0.1,y:0.2),.init(x:0.5,y:0.6)],imageBase64:png)}
    private func doc(_ o:DrawingObject,width:Int=800,height:Int=600,mask:[DrawingPoint]=[])->DrawingDocument{
        let l=DrawingLayer(objects:[o],mask:mask),f=DrawingFrame(layers:[l]);return .init(width:width,height:height,frames:[f],activeFrameId:f.id,activeLayerId:l.id)}
    func testAnimatedObjectIndependentMaskedLayerAffine()throws{
        let original=DrawingObject(kind:"stroke",toolId:"pencil.graphite",points:[.init(x:0.2,y:0.3),.init(x:0.6,y:0.5)],opacity:0.8)
        let mask=[DrawingPoint(x:0.1,y:0.1),.init(x:0.9,y:0.1),.init(x:0.9,y:0.9)],d=doc(original,width:1000,height:500,mask:mask)
        XCTAssertTrue(d.isValid)
        var s=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:d.activeFrameId,durationMs:1000));let id=s.activeSceneId
        s=try XCTUnwrap(s.upsertingKeyframe(sceneId:id,targetId:original.id,targetKind:"object",channel:"translation-x",timeMs:0,value:0,easing:"linear"))
        s=try XCTUnwrap(s.upsertingKeyframe(sceneId:id,targetId:original.id,targetKind:"object",channel:"translation-x",timeMs:1000,value:0.3,easing:"linear"))
        s=try XCTUnwrap(s.upsertingKeyframe(sceneId:id,targetId:original.id,targetKind:"object",channel:"opacity",timeMs:0,value:0.5,easing:"linear"))
        s=try XCTUnwrap(s.upsertingKeyframe(sceneId:id,targetId:d.activeLayerId,targetKind:"layer",channel:"translation-y",timeMs:0,value:0.2,easing:"linear"))
        s=try XCTUnwrap(s.upsertingKeyframe(sceneId:id,targetId:d.activeLayerId,targetKind:"layer",channel:"opacity",timeMs:0,value:0.4,easing:"linear"))
        s=try XCTUnwrap(s.settingOnion(previous:2,next:1,opacity:0.6))
        let expectedOnion=try XCTUnwrap(s.seeking(500)).onionSamples()
        let projection=try AdvancedAnimationMedia.prepare(document:d,state:s)
        XCTAssertEqual(expectedOnion,projection.onionSamples(sceneId:id,timeMs:500));XCTAssertEqual(expectedOnion.count,3)
        XCTAssertTrue(projection.onionSamples(sceneId:"missing",timeMs:500).isEmpty)
        XCTAssertEqual(try XCTUnwrap(s.seeking(1000)).onionSamples(),projection.onionSamples(sceneId:id,timeMs:1200))
        let prepared=try AdvancedAnimationMedia.prepare(document:d,state:s)
        let plan=try prepared.project(sceneId:id,timeMs:500),l=plan.document.activeLayer,o=try XCTUnwrap(l.objects.first)
        XCTAssertEqual(try AdvancedAnimationMedia.project(document:d,state:s,sceneId:id,timeMs:500).document,plan.document)
        XCTAssertEqual(try XCTUnwrap(prepared.project(sceneId:id,timeMs:1000).document.activeLayer.objects.first?.advancedAffine).tx,0.3,accuracy:1e-8)
        XCTAssertEqual(try XCTUnwrap(o.advancedAffine).tx,0.15,accuracy:1e-8);XCTAssertEqual(o.opacity,0.4,accuracy:1e-8);XCTAssertEqual(l.opacity,0.4,accuracy:1e-8)
        XCTAssertEqual(try XCTUnwrap(plan.layerAffines[l.id]).ty,0.2,accuracy:1e-8);XCTAssertEqual(l.mask,mask)
        XCTAssertNil(d.activeLayer.objects.first?.advancedAffine);XCTAssertEqual(d.activeLayer.objects.first?.opacity,0.8);XCTAssertEqual(d.activeLayer.opacity,1)
    }
    func testActualCropPlacementWithLegacyAndOuterTransforms()throws{
        var o=image();o.rotation=30;o.scaleX=1.2;o.scaleY=0.8;o.skewX=0.1;o.advancedAffine = .init(tx:0.05,ty:0.02)
        let d=doc(o),pixels=(0..<64).map{0xff000000|UInt32($0)};XCTAssertTrue(o.isValid)
        let r=try AdvancedImageOperations.prepare(document:d,objectId:o.id,pixels:pixels,width:8,height:8,operation:"crop",cropRect:.init(x:2,y:1,width:4,height:5))
        XCTAssertEqual(r.raster.width,4);XCTAssertEqual(r.raster.height,5);XCTAssertEqual(r.raster.pixels,(0..<20).map{pixels[(1+$0/4)*8+2+$0%4]});XCTAssertTrue(r.resetLegacyTransform)
        let old=try AdvancedImageOperations.sourceAffine(document:d,object:o),a=try XCTUnwrap(r.topLeft),b=try XCTUnwrap(r.bottomRight),affine=try XCTUnwrap(r.cropAffine)
        XCTAssertEqual(a.x,0.2,accuracy:1e-7);XCTAssertEqual(a.y,0.25,accuracy:1e-7);XCTAssertEqual(b.x,0.4,accuracy:1e-7);XCTAssertEqual(b.y,0.5,accuracy:1e-7);XCTAssertEqual(affine.map(a).x,old.map(a).x,accuracy:1e-8);XCTAssertEqual(affine.map(b).y,old.map(b).y,accuracy:1e-8)
        XCTAssertEqual(d.activeLayer.objects.first,o)
    }
    func testActualMaskMappingAndLocalDodgeBurn()throws{
        var o=image();o.points=[.init(x:0,y:0),.init(x:0.5,y:0.5)];o.advancedAffine = .init(tx:0.5,ty:0.25)
        let d=doc(o),selection=DrawingRasterSelection(width:32,height:32,pixels:(0..<1024).map{((16...23).contains($0%32)&&(8...23).contains($0/32)) ? 0xffffffff:0})
        let mask=try AdvancedImageOperations.sourceMask(document:d,object:o,width:8,height:8,selection:selection)
        XCTAssertTrue(mask.indices.filter{$0%8<4}.allSatisfy{mask[$0]==255});XCTAssertTrue(mask.indices.filter{$0%8>=4}.allSatisfy{mask[$0]==0})
        let p=Array(repeating:UInt32(0x80606060),count:64)
        let a=try AdvancedImageOperations.prepare(document:d,objectId:o.id,pixels:p,width:8,height:8,operation:"dodge",center:.init(x:3.5,y:3.5),radius:2,strength:0.6).raster.pixels
        let b=try AdvancedImageOperations.prepare(document:d,objectId:o.id,pixels:p,width:8,height:8,operation:"burn",center:.init(x:3.5,y:3.5),radius:2,strength:0.6).raster.pixels
        XCTAssertEqual(a[0],p[0]);XCTAssertEqual(b[0],p[0]);XCTAssertGreaterThan(a[27]&255,96);XCTAssertLessThan(b[27]&255,96);XCTAssertTrue(a.indices.allSatisfy{a[$0]>>24==128&&b[$0]>>24==128})
        XCTAssertThrowsError(try AdvancedImageOperations.prepare(document:d,objectId:o.id,pixels:p,width:8,height:8,operation:"remove"))
    }
}
