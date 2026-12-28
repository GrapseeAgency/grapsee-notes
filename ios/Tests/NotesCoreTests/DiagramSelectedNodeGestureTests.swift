import XCTest
@testable import NotesCore

final class DiagramSelectedNodeGestureTests:XCTestCase {
    func testExactVisibleOverlappingShapeDragIgnoresBoundingBoxTopAndUndoesOnce() throws {
        var doc=DrawingDocument();doc.width=400;doc.height=400
        var engine=DrawingEngine(document:doc)
        let rect=GeometryRect(x:80,y:80,width:160,height:160)
        let graph=GeometryDiagramGraph(nodes:[
            .init(id:"square",title:"Background square",rect:rect,shape:"rectangle"),
            .init(id:"diamond",title:"Top diamond",rect:rect,shape:"diamond")],edges:[])
        XCTAssertTrue(engine.setAdvancedDiagramGraph(graph))
        let model=engine.document,cache=DiagramRouteCache()
        let hit=cache.prepareHitMap(graph:graph,width:400,height:400,base:.init())
        let physical=GeometryPoint(x:90,y:90)
        let visible=try XCTUnwrap(hit.nodeAt(physical));XCTAssertEqual(visible,"square")
        let start=DrawingPoint(x:physical.x/400,y:physical.y/400)
        XCTAssertNil(engine.beginAdvancedDiagramGesture(start,visibleNodeID:"missing"),"An invalid explicit target must not fall back")
        XCTAssertEqual(engine.beginAdvancedDiagramGesture(start,visibleNodeID:visible),visible)
        engine.appendAdvancedDiagramGesture(.init(x:start.x+0.1,y:start.y+0.1))
        XCTAssertEqual(engine.document,model,"Live preview is not committed before release")
        XCTAssertTrue(engine.endAdvancedDiagramGesture())
        let edited=try XCTUnwrap(engine.advancedDiagramGraph)
        XCTAssertEqual(edited.nodes[0].rect.x,120,accuracy:0.0001);XCTAssertEqual(edited.nodes[1].rect,rect)
        XCTAssertTrue(engine.undo());XCTAssertEqual(engine.document,model)
    }
}
