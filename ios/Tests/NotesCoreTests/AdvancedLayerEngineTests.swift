import XCTest
@testable import NotesCore
final class AdvancedLayerEngineTests:XCTestCase{
    private let png="iVBORw0KGgoAAAANSUhEUgAAAIAAAACAAQMAAAD58POIAAAABlBMVEUAAADqMxGfyal7AAAAAnRSTlMA/1uRIrUAAAAaSURBVHjaY2AYBaNgFIyCUTAKRsEooCtgBAAIgQACKtUgXgAAAABJRU5ErkJggg=="
    func testNestedActualFoldersPersistenceAndLocks()throws{
        var e=DrawingEngine();let layer=e.document.activeLayerId;XCTAssertTrue(e.createLayerFolder("Main Artwork"));let parent=e.document.activeLayer.folderId!;XCTAssertTrue(e.createLayerFolder("Foreground",parentId:parent));let child=e.document.activeLayer.folderId!
        XCTAssertTrue(e.setLayerFolder(parent,opacity:0.48,blendMode:"multiply"));XCTAssertEqual(e.document.activeLayer.group,"Main Artwork / Foreground");XCTAssertEqual(AdvancedLayerTree.nodes(e.document.activeFrame).first?.children.first?.children.first?.layerId,layer)
        XCTAssertTrue(e.setLayerFolder(parent,locked:true));XCTAssertFalse(e.begin(DrawingPoint(x:0.2,y:0.2)));XCTAssertTrue(e.lastError!.contains("Unlock"));XCTAssertFalse(e.removeLayerFolder(child));XCTAssertTrue(e.setLayerFolder(parent,visible:false,locked:false));XCTAssertFalse(e.begin(DrawingPoint(x:0.2,y:0.2)))
        XCTAssertTrue(e.setLayerFolder(parent,visible:true));XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document);XCTAssertTrue(e.removeLayerFolder(child));XCTAssertEqual(e.document.activeLayer.folderId,parent);XCTAssertEqual(e.document.activeLayerId,layer);XCTAssertTrue(e.undo());XCTAssertEqual(e.document.activeLayer.folderId,child)
        let cyclic=e.document.activeFrame.layerFolders!.map{item in var f=item;if f.id==parent{f.parentId=child};return f};XCTAssertFalse(AdvancedLayerTree.valid(folders:cyclic,layers:e.document.activeFrame.layers))
    }
    func testClipAndAlphaLockMarkSnapshot(){
        var e=DrawingEngine();let base=e.document.activeLayerId;XCTAssertFalse(e.setLayerClipping(base,enabled:true));XCTAssertTrue(e.addLayer("Pigment"));let top=e.document.activeLayerId;XCTAssertTrue(e.setLayerClipping(top,enabled:true));XCTAssertTrue(e.setLayerAlphaLock(top,enabled:true));XCTAssertTrue(e.selectTool("ink.fine"));XCTAssertTrue(e.begin(DrawingPoint(x:0.1,y:0.1)));e.append(DrawingPoint(x:0.8,y:0.8));XCTAssertTrue(e.end());XCTAssertEqual(e.document.activeLayer.objects.first?.alphaLocked,true);XCTAssertTrue(e.selectTool("erase.hard"));XCTAssertFalse(e.begin(DrawingPoint(x:0.3,y:0.3)));XCTAssertTrue(e.lastError!.contains("Alpha Lock"));XCTAssertTrue(e.setLayerAlphaLock(top,enabled:false));XCTAssertNil(e.document.activeLayer.alphaLock);XCTAssertEqual(e.document.activeLayer.objects.first?.alphaLocked,true);XCTAssertTrue(e.undo());XCTAssertEqual(e.document.activeLayer.alphaLock,true)
    }
    func testExactMergePlanUndoAndOtherFramePaper()throws{
        var e=DrawingEngine(document:DrawingDocument(width:128,height:128));let original=e.document;XCTAssertTrue(e.addFrame("Other"));XCTAssertTrue(e.addLayer("Upper"));let before=e.document;let plan=try AdvancedLayerTree.mergePlan(before,operation:"down");XCTAssertEqual(plan.layerIds.count,2);XCTAssertFalse(e.mergeLayers(operation:"down",layerIds:Array(plan.layerIds.reversed()),pngBase64:png));XCTAssertEqual(before,e.document);XCTAssertTrue(e.mergeLayers(operation:"down",layerIds:plan.layerIds,pngBase64:png));XCTAssertEqual(e.document.activeFrame.layers.count,1);XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document);XCTAssertTrue(e.setLayer(e.document.activeLayerId,blendMode:"multiply"));XCTAssertThrowsError(try AdvancedLayerTree.mergePlan(e.document,operation:"visible"));let f=try AdvancedLayerTree.mergePlan(e.document,operation:"flatten"),previous=e.document;XCTAssertTrue(e.mergeLayers(operation:"flatten",layerIds:f.layerIds,pngBase64:png));XCTAssertEqual(original.frames.first,e.document.frames.first);XCTAssertEqual(previous.transparentPaper,e.document.transparentPaper);XCTAssertTrue(e.undo());XCTAssertEqual(previous,e.document)
    }
    func testMergeRenderSubsetNeverRetainsStaleTimelineReferences()throws{
        var e=DrawingEngine(document:DrawingDocument(width:128,height:128));let retained=e.document.activeLayerId
        XCTAssertTrue(e.addLayer("Middle"));XCTAssertTrue(e.addLayer("Upper"))
        let initial=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:e.document.activeFrameId))
        let state=try XCTUnwrap(initial.upsertingKeyframe(sceneId:initial.activeSceneId,targetId:retained,targetKind:"layer",channel:"translation-x",timeMs:0,value:0.2,easing:"linear"))
        XCTAssertTrue(e.setAdvancedAnimationState(state));let before=e.document
        let plan=try AdvancedLayerTree.mergePlan(before,operation:"down");XCTAssertFalse(plan.layerIds.contains(retained))
        let subset=AdvancedLayerTree.mergeDocument(before,plan:plan);XCTAssertTrue(subset.isValid);XCTAssertNil(subset.advancedAnimationState)
        XCTAssertEqual(plan.layerIds,subset.activeFrame.layers.map{$0.id});XCTAssertEqual(before,e.document)
        XCTAssertTrue(e.mergeLayers(operation:"down",layerIds:plan.layerIds,pngBase64:png));XCTAssertEqual(state,e.document.advancedAnimationState)
        XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document)
    }

    private func propertyTarget(_ e:DrawingEngine,group:String?=nil)->DrawingLayerPropertyTarget{
        .init(documentID:e.document.id,frameID:e.document.activeFrameId,itemID:group ?? e.document.activeLayerId,isGroup:group != nil)
    }
    func testInspectorOpacityGestureRecordsOneUndoAndPreservesPriorHistory()throws{
        var e=DrawingEngine();let start=e.document
        XCTAssertTrue(e.addLayer("Ink"));let before=e.document,target=propertyTarget(e)
        let token=try XCTUnwrap(e.beginLayerOpacityGesture(target:target))
        for step in 1...70{XCTAssertTrue(e.updateLayerOpacityGesture(token,opacity:1-Double(step)/100))}
        XCTAssertTrue(e.finishLayerOpacityGesture(token))
        let after=e.document
        XCTAssertEqual(after.activeLayer.opacity,0.30,accuracy:0.000001)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(after)),after)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,before)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,start)
        XCTAssertTrue(e.redo());XCTAssertEqual(e.document,before)
        XCTAssertTrue(e.redo());XCTAssertEqual(e.document,after)
    }
    func testInspectorNetZeroGestureRestoresRedoAndRejectsInvalidSamples()throws{
        var e=DrawingEngine();XCTAssertTrue(e.addLayer("Earlier"))
        let earlier=e.document
        XCTAssertTrue(e.setLayerOpacity(target:propertyTarget(e),opacity:0.72));let after=e.document
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,earlier);XCTAssertTrue(e.canRedo)
        let token=try XCTUnwrap(e.beginLayerOpacityGesture(target:propertyTarget(e)))
        XCTAssertTrue(e.updateLayerOpacityGesture(token,opacity:0.25))
        XCTAssertFalse(e.updateLayerOpacityGesture(token,opacity:.nan))
        XCTAssertFalse(e.updateLayerOpacityGesture(token,opacity:1.1))
        XCTAssertEqual(e.document.activeLayer.opacity,0.25)
        XCTAssertTrue(e.updateLayerOpacityGesture(token,opacity:earlier.activeLayer.opacity))
        XCTAssertTrue(e.finishLayerOpacityGesture(token));XCTAssertEqual(e.document,earlier)
        XCTAssertTrue(e.redo());XCTAssertEqual(e.document,after)
    }
    func testInspectorRejectsStaleTargetsAndOldTokensWithoutRetargeting()throws{
        var e=DrawingEngine()
        let base=e.document.activeLayerId
        XCTAssertTrue(e.addLayer("Ink"))
        let target=propertyTarget(e),oldToken=try XCTUnwrap(e.beginLayerOpacityGesture(target:target))
        XCTAssertTrue(e.updateLayerOpacityGesture(oldToken,opacity:0.45))
        XCTAssertTrue(e.selectLayer(base))
        let selected=e.document,current=propertyTarget(e)
        XCTAssertFalse(e.setLayerOpacity(target:target,opacity:0.05))
        XCTAssertFalse(e.setLayerBlendMode(target:target,blendMode:"multiply"))
        XCTAssertFalse(e.updateLayerOpacityGesture(oldToken,opacity:0.05))
        XCTAssertEqual(e.document,selected)
        let token=try XCTUnwrap(e.beginLayerOpacityGesture(target:current))
        XCTAssertFalse(e.finishLayerOpacityGesture(oldToken))
        XCTAssertFalse(e.updateLayerOpacityGesture(oldToken,opacity:0.05))
        XCTAssertTrue(e.updateLayerOpacityGesture(token,opacity:0.63))
        XCTAssertTrue(e.finishLayerOpacityGesture(token))
        XCTAssertEqual(e.document.activeLayer.opacity,0.63)
        XCTAssertEqual(e.document.activeFrame.layers.first{$0.id==target.itemID}?.opacity,0.45)
        XCTAssertTrue(e.addFrame("Other frame"))
        XCTAssertFalse(e.setLayerBlendMode(target:current,blendMode:"multiply"))
        let otherFrame=e.document
        XCTAssertFalse(e.setLayerOpacity(target:current,opacity:0.14))
        XCTAssertEqual(e.document,otherFrame)
        let otherTarget=propertyTarget(e)
        XCTAssertTrue(e.replaceDocument(DrawingDocument()))
        XCTAssertFalse(e.setLayerOpacity(target:otherTarget,opacity:0.04))
    }
    func testInspectorGroupOpacityBlendAndLockRetainNativeMetadataSemantics()throws{
        var e=DrawingEngine()
        XCTAssertTrue(e.createLayerFolder("Pigment"))
        let groupID=try XCTUnwrap(e.document.activeLayer.folderId)
        let target=propertyTarget(e,group:groupID)
        XCTAssertTrue(e.setLayerFolder(groupID,locked:true))
        let before=e.document
        let token=try XCTUnwrap(e.beginLayerOpacityGesture(target:target))
        XCTAssertTrue(e.updateLayerOpacityGesture(token,opacity:0.8))
        XCTAssertTrue(e.updateLayerOpacityGesture(token,opacity:0.64))
        XCTAssertTrue(e.finishLayerOpacityGesture(token))
        XCTAssertEqual(e.document.activeFrame.layerFolders?.first?.opacity,0.64)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,before)
        XCTAssertTrue(e.redo())
        XCTAssertTrue(e.setLayerBlendMode(target:target,blendMode:"multiply"))
        let saved=try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document))
        XCTAssertEqual(saved.activeFrame.layerFolders?.first?.blendMode,"multiply")
        XCTAssertEqual(saved.activeFrame.layerFolders?.first?.opacity,0.64)
        XCTAssertEqual(saved.activeFrame.layerFolders?.first?.locked,true)
        XCTAssertFalse(e.begin(DrawingPoint(x:0.1,y:0.1)))
    }
}
