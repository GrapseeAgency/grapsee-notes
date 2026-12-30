import XCTest
@testable import NotesCore

final class PaperDiagramBranchPlacementTests:XCTestCase{
    private func node(_ id:String,_ x:Double,_ y:Double,_ w:Double,_ h:Double)->GeometryDiagramNode{
        .init(id:id,title:id,rect:.init(x:x,y:y,width:w,height:h))
    }
    private func proofGraph(kind:String="concept-map")->GeometryDiagramGraph{
        let nodes=[node("root",354,222,296,100),node("folders",56,76,228,84),
            node("checklists",56,384,228,84),node("templates",716,76,228,84),node("sketches",716,384,228,84)]
        let edges=nodes.dropFirst().map{GeometryDiagramEdge(id:"edge-"+$0.id,fromId:"root",toId:$0.id)}
        return .init(nodes:nodes,edges:edges,kind:kind,rootId:"root")
    }
    private func makeEngine(_ graph:GeometryDiagramGraph,w:Int=1004,h:Int=564)throws->DrawingEngine{
        let stored=try AdvancedDiagramState.normalized(graph:graph,width:w,height:h)
        var document=DrawingDocument(width:w,height:h)
        var frame=document.activeFrame,layer=document.activeLayer
        layer.advancedDiagramGraph=stored;layer.advancedDiagramStyle=AdvancedDiagramStyle(strokeWidth:2.8,fontSize:23,cornerRadius:26,fontFamily:"sans")
        frame.layers=[layer];document.frames=[frame]
        XCTAssertTrue(document.isValid)
        return DrawingEngine(document:document)
    }
    func testActualManualDiagramAppendsOneBranchWithoutMovingExistingStoredNodesAndUndoesExactly()throws{
        let source=proofGraph(),paper=GeometryRect(x:50.2,y:28.2,width:903.6,height:507.6)
        let new=node("branch",0,0,210.84,50.76),edge=GeometryDiagramEdge(id:"edge-new",fromId:"root",toId:new.id)
        var forced=source;forced.nodes.append(new);forced.edges.append(edge)
        XCTAssertThrowsError(try DrawingDiagramLayout.layout(graph:forced,rect:paper))
        var engine=try makeEngine(source)
        let before=engine.document,prior=try XCTUnwrap(before.activeLayer.advancedDiagramGraph)
        XCTAssertFalse(engine.canUndo)
        XCTAssertTrue(engine.appendPaperDiagramNode(new,edge:edge,kind:source.kind,style:AdvancedDiagramStyle()))
        let after=engine.document,updated=try XCTUnwrap(after.activeLayer.advancedDiagramGraph)
        XCTAssertEqual(prior.nodes,Array(updated.nodes.dropLast()));XCTAssertEqual(prior.edges,Array(updated.edges.dropLast()))
        XCTAssertEqual(updated.edges.last,edge);XCTAssertEqual(updated.nodes.last?.id,new.id)
        XCTAssertEqual(prior.rootId,updated.rootId);XCTAssertEqual(prior.kind,updated.kind)
        XCTAssertEqual(before.activeLayer.advancedDiagramStyle,after.activeLayer.advancedDiagramStyle)
        let actual=try XCTUnwrap(engine.advancedDiagramGraph?.nodes.last?.rect)
        XCTAssertGreaterThanOrEqual(actual.x,paper.x-1e-6);XCTAssertGreaterThanOrEqual(actual.y,paper.y-1e-6)
        XCTAssertLessThanOrEqual(actual.x+actual.width,paper.x+paper.width+1e-6)
        XCTAssertLessThanOrEqual(actual.y+actual.height,paper.y+paper.height+1e-6)
        for node in source.nodes{
            let r=node.rect
            XCTAssertTrue(actual.x+actual.width+16<=r.x+1e-6 || actual.x>=r.x+r.width+16-1e-6 || actual.y+actual.height+16<=r.y+1e-6 || actual.y>=r.y+r.height+16-1e-6)
        }
        XCTAssertTrue(engine.undo());XCTAssertEqual(engine.document,before);XCTAssertFalse(engine.canUndo);XCTAssertTrue(engine.canRedo)
        XCTAssertTrue(engine.redo());XCTAssertEqual(engine.document,after)
    }
    func testNoFreeRoomStaleConnectorAndInvalidSizeAreAtomic()throws{
        let graph=GeometryDiagramGraph(nodes:[node("root",5,5,90,90)],edges:[],kind:"mind-map",rootId:"root")
        var engine=try makeEngine(graph,w:100,h:100)
        let before=engine.document,new=node("branch",0,0,24,20),style=AdvancedDiagramStyle()
        XCTAssertFalse(engine.appendPaperDiagramNode(new,edge:.init(id:"wrong",fromId:"missing",toId:new.id),kind:graph.kind,style:style))
        XCTAssertEqual(engine.document,before);XCTAssertFalse(engine.canUndo)
        XCTAssertFalse(engine.appendPaperDiagramNode(new,edge:.init(id:"new",fromId:"root",toId:new.id),kind:graph.kind,style:style))
        XCTAssertTrue(engine.lastError?.contains("No free room")==true)
        XCTAssertEqual(engine.document,before);XCTAssertFalse(engine.canUndo)
        XCTAssertFalse(engine.appendPaperDiagramNode(node("bad",0,0,0,20),edge:nil,kind:graph.kind,style:style))
        XCTAssertEqual(engine.document,before);XCTAssertFalse(engine.canUndo)
    }
    func testDeterministicNearestPlacementAndValidFirstNode()throws{
        let graph=proofGraph(),size=GeometryRect(x:0,y:0,width:210.84,height:50.76)
        let paper=GeometryRect(x:50.2,y:28.2,width:903.6,height:507.6),anchor=graph.nodes[0].rect.center
        let a=try XCTUnwrap(DrawingDiagramLayout.paperFreeBranchRect(old:graph.nodes,size:size,paper:paper,anchor:anchor,gap:16))
        let b=try XCTUnwrap(DrawingDiagramLayout.paperFreeBranchRect(old:Array(graph.nodes.reversed()),size:size,paper:paper,anchor:anchor,gap:16))
        XCTAssertEqual(a,b)
        var engine=DrawingEngine(document:DrawingDocument(width:600,height:400));let before=engine.document
        XCTAssertTrue(engine.appendPaperDiagramNode(node("first",0,0,126,36),edge:nil,kind:"mind-map",style:AdvancedDiagramStyle()))
        let actual=try XCTUnwrap(engine.advancedDiagramGraph)
        XCTAssertEqual(actual.rootId,"first");XCTAssertTrue(actual.edges.isEmpty)
        XCTAssertEqual(actual.nodes[0].rect.center.x,300,accuracy:1e-8);XCTAssertEqual(actual.nodes[0].rect.center.y,200,accuracy:1e-8)
        XCTAssertTrue(engine.undo());XCTAssertEqual(engine.document,before)
    }
    func testNativeMindMapWithoutSmartConnectPreservesActualStoredGraph()throws{
        let graph=proofGraph(kind:"mind-map")
        var engine=try makeEngine(graph);let prior=try XCTUnwrap(engine.document.activeLayer.advancedDiagramGraph)
        XCTAssertTrue(engine.appendPaperDiagramNode(node("separate",0,0,200.8,48.504),edge:nil,kind:graph.kind,style:AdvancedDiagramStyle(),gap:24))
        let updated=try XCTUnwrap(engine.document.activeLayer.advancedDiagramGraph)
        XCTAssertEqual(Array(updated.nodes.dropLast()),prior.nodes);XCTAssertEqual(updated.edges,prior.edges)
        XCTAssertEqual(updated.kind,prior.kind);XCTAssertEqual(updated.rootId,prior.rootId)
        XCTAssertEqual(updated.nodes.last?.id,"separate")
    }
}
