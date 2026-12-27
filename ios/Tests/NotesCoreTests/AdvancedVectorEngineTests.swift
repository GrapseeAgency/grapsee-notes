import XCTest
@testable import NotesCore
final class AdvancedVectorEngineTests:XCTestCase{
    private func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double)throws->GeometryRegion{GeometryRegion(contours:[try DrawingGeometry.shape(id:"rectangle",rect:GeometryRect(x:x,y:y,width:w,height:h))])}
    func testActualEditableCubicStyleAndPersistence()throws{var e=DrawingEngine(document:DrawingDocument(width:240,height:120));let region=GeometryRegion(contours:[try DrawingGeometry.shape(id:"ellipse",rect:GeometryRect(x:20,y:20,width:70,height:40))]);let style=AdvancedVectorStyle(fillColor:"#D4AA55",strokeColor:"#334422",strokeWidth:3,dash:[2,4],shapeLabel:"Ellipse",fillOpacity:0.4,strokeOpacity:0.8);XCTAssertTrue(e.insertAdvancedVector(region,style:style));let first=e.document.activeLayer.objects.first!;XCTAssertEqual(first.shape,"advanced-vector");XCTAssertEqual(first.advancedVectorStyle,style);XCTAssertEqual(e.selection,[first.id]);let read=try XCTUnwrap(e.advancedVectorRegion(first.id));XCTAssertEqual(read.contours.first?.nodes.count,region.contours.first?.nodes.count);XCTAssertEqual(try AdvancedVector.bounds(read).width,70,accuracy:1e-7);XCTAssertTrue(read.contours[0].nodes.contains{$0.incoming != nil});let before=e.document;XCTAssertTrue(e.transformAdvancedSelection(translation:GeometryPoint(x:30,y:8),scaleX:1.4,scaleY:0.5,pivot:GeometryPoint(x:20,y:20)));let moved=try XCTUnwrap(e.advancedObjectBounds(first.id));XCTAssertEqual(moved.x,50,accuracy:1e-7);XCTAssertEqual(moved.width,98,accuracy:1e-7);XCTAssertEqual(moved.height,20,accuracy:1e-7);XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document);XCTAssertTrue(e.undo());XCTAssertEqual(e.document,before);XCTAssertTrue(e.setAdvancedObjectVisibility(first.id,visible:false));XCTAssertEqual(e.document.activeLayer.objects[0].objectVisible,false);XCTAssertFalse(e.selectAdvancedObject(first.id));XCTAssertTrue(e.undo())}
    func testActualBooleanAndAlignAtomic()throws{var e=DrawingEngine(document:DrawingDocument(width:240,height:120));let style=AdvancedVectorStyle(fillColor:"#FF0000",strokeColor:nil);XCTAssertTrue(e.insertAdvancedVector(try rect(10,10,60,40),style:style));let a=e.selection.first!;XCTAssertTrue(e.insertAdvancedVector(try rect(40,10,60,40),style:style));let b=e.selection.first!,original=e.document;XCTAssertTrue(e.combineAdvancedVectors([a,b],operation:"union"));XCTAssertEqual(e.document.activeLayer.objects.count,1);let result=try XCTUnwrap(e.advancedVectorRegion(e.selection.first!));XCTAssertEqual(try AdvancedVector.bounds(result).width,90,accuracy:1e-6);XCTAssertTrue(e.undo());XCTAssertEqual(original,e.document);XCTAssertTrue(e.selectAdvancedObject(a));XCTAssertTrue(e.selectAdvancedObject(b,additive:true));XCTAssertTrue(e.alignAdvancedSelection("left"));XCTAssertEqual(e.advancedObjectBounds(a)!.x,e.advancedObjectBounds(b)!.x,accuracy:1e-6);XCTAssertTrue(e.undo());XCTAssertEqual(original,e.document)}
    func testExactNonuniformLegacyAffineSourceUnchanged()throws{var e=DrawingEngine(document:DrawingDocument(width:200,height:100));let shape=DrawingObject(kind:"shape",toolId:"shape.rectangle",points:[DrawingPoint(x:0.2,y:0.2),DrawingPoint(x:0.4,y:0.6)],shape:"rectangle");XCTAssertTrue(e.insertObjects([shape]));XCTAssertTrue(e.selectAdvancedObject(shape.id));let before=e.document;XCTAssertTrue(e.transformAdvancedSelection(translation:GeometryPoint(x:20,y:5),scaleX:2,scaleY:0.5,pivot:GeometryPoint(x:0,y:0)));let transformed=e.document.activeLayer.objects[0];XCTAssertEqual(shape.points,transformed.points);XCTAssertNotNil(transformed.advancedAffine);let bounds=try XCTUnwrap(e.advancedObjectBounds(shape.id));XCTAssertEqual(bounds.x,100,accuracy:1e-7);XCTAssertEqual(bounds.y,15,accuracy:1e-7);XCTAssertEqual(bounds.width,80,accuracy:1e-7);XCTAssertEqual(bounds.height,20,accuracy:1e-7);XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document);XCTAssertTrue(e.redo());XCTAssertEqual(transformed,e.document.activeLayer.objects[0])}
    func testJoinActualOpenPathsAtomic()throws{
        var e=DrawingEngine(document:DrawingDocument(width:256,height:256))
        func path(_ x:Double,_ y:Double)->GeometryRegion{GeometryRegion(contours:[GeometryPath(nodes:[GeometryNode(point:GeometryPoint(x:x,y:y)),GeometryNode(point:GeometryPoint(x:x+30,y:y+20))],closed:false)])}
        XCTAssertTrue(e.insertAdvancedVector(path(10,10),style:AdvancedVectorStyle(strokeColor:"#112233")));let a=try XCTUnwrap(e.selection.first)
        XCTAssertTrue(e.insertAdvancedVector(path(40,30),style:AdvancedVectorStyle(strokeColor:"#112233")));let b=try XCTUnwrap(e.selection.first)
        let before=e.document;XCTAssertTrue(e.joinAdvancedVectors([a,b]));XCTAssertEqual(e.document.activeLayer.objects.count,1);XCTAssertEqual(e.document.activeLayer.objects.first?.vectorRegion?.contours.count,1)
        XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document)
    }

    func testFreeformPenCornerCurvePlacementPersistenceAndOneUndo()throws{
        let p:(Double,Double)->GeometryPoint={GeometryPoint(x:$0,y:$1)}
        var draft=VectorPenDraft()
        let corner=try XCTUnwrap(VectorPenDraft.anchor(at:p(20,20),draggedTo:p(20.5,21),pixelsPerDocumentPixel:2))
        XCTAssertEqual(corner.mode,"corner");XCTAssertNil(corner.incoming)
        let curve=try XCTUnwrap(VectorPenDraft.anchor(at:p(80,50),draggedTo:p(90,40),pixelsPerDocumentPixel:2))
        XCTAssertEqual(curve.mode,"symmetric");XCTAssertEqual(curve.incoming,p(70,60));XCTAssertEqual(curve.outgoing,p(90,40))
        var engine=DrawingEngine(document:DrawingDocument(width:240,height:120)),original=engine.document
        XCTAssertTrue(draft.append(corner,width:240,height:120));XCTAssertNil(draft.path(closed:false))
        XCTAssertFalse(draft.append(corner,width:240,height:120))
        XCTAssertTrue(draft.append(curve,width:240,height:120));XCTAssertNotNil(draft.path(closed:false));XCTAssertNil(draft.path(closed:true))
        let last=GeometryNode(point:p(100,80));XCTAssertTrue(draft.append(last,width:240,height:120));draft.removeLast();XCTAssertEqual(draft.nodes.count,2)
        XCTAssertTrue(draft.append(last,width:240,height:120));XCTAssertEqual(engine.document,original)
        let region=GeometryRegion(contours:[try XCTUnwrap(draft.path(closed:true))])
        XCTAssertTrue(engine.insertAdvancedVector(region,style:AdvancedVectorStyle(strokeColor:"#4B7788",shapeLabel:"Pen Path")))
        let artwork=engine.document,mark=try XCTUnwrap(artwork.activeLayer.objects.first)
        let reopened=DrawingEngine(document:try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(artwork)))
        let restored=try XCTUnwrap(reopened.advancedVectorRegion(mark.id)?.contours.first)
        XCTAssertTrue(restored.closed);XCTAssertEqual(restored.nodes.count,3);XCTAssertEqual(restored.nodes[1].mode,"symmetric")
        XCTAssertEqual(try XCTUnwrap(restored.nodes[1].incoming).x,70,accuracy:1e-8);XCTAssertEqual(try XCTUnwrap(restored.nodes[1].outgoing).y,40,accuracy:1e-8)
        XCTAssertTrue(engine.undo());XCTAssertEqual(engine.document,original);XCTAssertTrue(engine.redo());XCTAssertEqual(engine.document,artwork)
    }
    func testPenBoundsAndViewportScaleAreEnforced(){
        var draft=VectorPenDraft()
        XCTAssertNil(VectorPenDraft.anchor(at:.init(x:.infinity,y:0),draggedTo:.init(x:1,y:1),pixelsPerDocumentPixel:1))
        XCTAssertNil(VectorPenDraft.anchor(at:.init(x:1,y:1),draggedTo:.init(x:1,y:1),pixelsPerDocumentPixel:0))
        XCTAssertFalse(draft.append(.init(point:.init(x:-0.1,y:1)),width:32,height:32))
        XCTAssertFalse(draft.append(.init(point:.init(x:1,y:1),incoming:.init(x:400,y:1)),width:32,height:32))
        for i in 0..<2048{XCTAssertTrue(draft.append(.init(point:.init(x:Double(i%32),y:Double(i/32))),width:32,height:64))}
        XCTAssertFalse(draft.append(.init(point:.init(x:1,y:1)),width:32,height:64))
        XCTAssertNotNil(draft.path(closed:false));XCTAssertNotNil(draft.path(closed:true))
    }
}
