import XCTest
@testable import NotesCore
final class ReferenceSizeRasterEditTests:XCTestCase{
    let w=2560,h=1600
    private let full="iVBORw0KGgoAAAANSUhEUgAACgAAAAZAAQMAAACPYomDAAAABlBMVEUAAADqMxGfyal7AAAAAnRSTlMA/1uRIrUAAAIJSURBVHja7cEBCQAAAAKg+n+6HYGaAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAnQ7WqgACBcsCvwAAAABJRU5ErkJggg=="
    func testNativeSizedSelectionSubpixelDetailMaskAndLift()throws {
        XCTAssertTrue(DrawingEditRaster.fits(w,h));XCTAssertFalse(DrawingEditRaster.fits(4096,4096));XCTAssertFalse(DrawingEditRaster.fits(Int.max,Int.max))
        let index=1500*w+2450,pixel:UInt32=0x80bb4422
        var source=[UInt32](repeating:0,count:w*h);source[index]=pixel;source[index+1]=pixel;source[index-2]=pixel
        let seed=try XCTUnwrap(DrawingPixelTools.selectRegion(pixels:source,width:w,height:h,seedX:2450,seedY:1500,tolerance:0))
        XCTAssertEqual(seed.pixels.filter{local in local != 0}.count,2);XCTAssertEqual(seed.pixels[index],0xffffffff);XCTAssertEqual(seed.pixels[index-2],0)
        let rectangle=try XCTUnwrap(AdvancedSelection.shape(width:w,height:h,mode:"rectangle",points:[.init(x:2449/Double(w),y:1499/Double(h)),.init(x:2452/Double(w),y:1502/Double(h))]))
        XCTAssertEqual(rectangle.pixels.filter{local in local != 0}.count,9)
        let feather=try XCTUnwrap(AdvancedSelection.feather(rectangle,radius:1));XCTAssertEqual(feather.pixels[index]>>24,255);XCTAssertEqual(feather.pixels[index-w-1]>>24,113)
        var chosen=[UInt32](repeating:0,count:w*h);chosen[index]=0x40ffffff;chosen[index+1]=0x80ffffff
        let selection=DrawingRasterSelection(width:w,height:h,pixels:chosen);var prior=[UInt32](repeating:0,count:w*h);prior[index]=0x80ffffff
        let both=try XCTUnwrap(DrawingEditRaster.composeMask(selection:selection,mode:"intersect",prior:prior));XCTAssertEqual(both[index]>>24,32);XCTAssertEqual(both[index+1],0)
        let minus=try XCTUnwrap(DrawingEditRaster.composeMask(selection:selection,mode:"subtract",prior:prior));XCTAssertEqual(minus[index]>>24,96)
        let legacy=try XCTUnwrap(DrawingEditRaster.composeMask(selection:selection,mode:"intersect",prior:[0,0xffffffff],priorWidth:2,priorHeight:1));XCTAssertEqual(legacy[index]>>24,64)
        var visible=source;visible[index+1]=0
        let lift=try XCTUnwrap(DrawingPixelTools.liftRegion(source:source,width:w,height:h,selection:selection,visible:visible))
        XCTAssertEqual(lift.left,2450);XCTAssertEqual(lift.top,1500);XCTAssertEqual(lift.width,1);XCTAssertEqual(lift.height,1);XCTAssertEqual(lift.image[0],0x20bb4422);XCTAssertEqual(lift.cut[0],0x40ffffff);XCTAssertEqual(source[index],pixel)
        XCTAssertNil(AdvancedSelection.shape(width:4096,height:4096,mode:"rectangle",points:[.init(x:0,y:0),.init(x:1,y:1)]))
    }
    func testReferenceSizeMergeGroupOtherFramesAndAnimatedDependencies()throws{
        var e=DrawingEngine(document:.init(width:w,height:h,transparentPaper:true))
        XCTAssertTrue(e.addFrame("Other"));XCTAssertTrue(e.createLayerFolder("Group"));let group=try XCTUnwrap(e.document.activeLayer.folderId)
        XCTAssertTrue(e.setLayerFolder(group,opacity:0.55));let lower=e.document.activeLayerId
        XCTAssertTrue(e.addAdvancedLayer("Upper",folderId:group));let upper=e.document.activeLayerId
        XCTAssertTrue(e.addAdvancedLayer("Still clipped",folderId:group));let third=e.document.activeLayerId
        XCTAssertTrue(e.setLayerClipping(third,enabled:true));XCTAssertTrue(e.selectLayer(upper))
        let blocked=e.document;XCTAssertThrowsError(try AdvancedLayerTree.mergePlan(blocked,operation:"down"))
        XCTAssertFalse(e.mergeLayers(operation:"down",layerIds:[lower,upper],pngBase64:full));XCTAssertEqual(blocked,e.document)
        XCTAssertTrue(e.setLayerClipping(third,enabled:false));let before=e.document,plan=try AdvancedLayerTree.mergePlan(before,operation:"down")
        let size=try XCTUnwrap(DrawingEditRaster.dimensions(full));XCTAssertEqual(size.width,w);XCTAssertEqual(size.height,h);XCTAssertEqual(plan.layerIds,[lower,upper])
        XCTAssertEqual(AdvancedLayerTree.mergeDocument(before,plan:plan).transparentPaper,true)
        XCTAssertTrue(e.mergeLayers(operation:"down",layerIds:plan.layerIds,pngBase64:full));XCTAssertEqual(e.document.activeLayer.folderId,group)
        XCTAssertEqual(before.activeFrame.layers.last,e.document.activeFrame.layers.last);XCTAssertEqual(before.frames.first,e.document.frames.first)
        XCTAssertEqual(before.advancedAnimationState,e.document.advancedAnimationState);XCTAssertEqual(before.activeFrame.layerFolders,e.document.activeFrame.layerFolders)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document);XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document)
        let initial=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:e.document.activeFrameId)),animated=try XCTUnwrap(initial.upsertingKeyframe(sceneId:initial.activeSceneId,targetId:lower,targetKind:"layer",channel:"translation-x",timeMs:0,value:0.2,easing:"linear"))
        XCTAssertTrue(e.setAdvancedAnimationState(animated));let armed=e.document
        XCTAssertFalse(e.mergeLayers(operation:"down",layerIds:[lower,upper],pngBase64:full));XCTAssertEqual(armed,e.document)
    }
}
