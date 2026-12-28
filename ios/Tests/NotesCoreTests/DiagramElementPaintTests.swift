import XCTest
@testable import NotesCore

final class DiagramElementPaintTests:XCTestCase {
    let graph=GeometryDiagramGraph(nodes:[
        .init(id:"a",title:"Origin",rect:.init(x:12,y:17,width:80,height:80)),
        .init(id:"b",title:"Decision",rect:.init(x:164,y:169,width:80,height:80)),
        .init(id:"c",title:"No",rect:.init(x:312,y:18,width:80,height:80))],
        edges:[.init(id:"ab",fromId:"a",toId:"b",style:"straight"),.init(id:"bc",fromId:"b",toId:"c",style:"dashed")])
    let base=AdvancedDiagramStyle(fillColor:"#888888",strokeColor:"#123456",bold:true,connectorWidth:2)
    let warm=AdvancedDiagramNodePaint(fillColor:"#EE3311",fontSize:26,cornerRadius:0,bold:false,shadow:false)
    let cool=AdvancedDiagramNodePaint(fillColor:"#0022EE",textColor:"#DDEEFF",cornerRadius:36,italic:true)
    let first=AdvancedDiagramEdgePaint(color:"#FF0000",width:9)
    let second=AdvancedDiagramEdgePaint(color:"#0000FF",width:2,opacity:0)

    func testSelectionDoesNotFreezeOtherFieldsReopenUndoAndRejectInvalid()throws{
        var doc=DrawingDocument();doc.width=641;doc.height=399;var e=DrawingEngine(document:doc)
        XCTAssertTrue(e.setAdvancedDiagramGraph(graph,style:base))
        let original=try XCTUnwrap(e.document.activeLayer.advancedDiagramGraph)
        XCTAssertTrue(e.setDiagramNodePaint("a",paint:warm));XCTAssertTrue(e.setDiagramNodePaint("b",paint:cool))
        XCTAssertTrue(e.setDiagramEdgePaint("ab",paint:first));XCTAssertTrue(e.setDiagramEdgePaint("bc",paint:second))
        XCTAssertFalse(e.setDiagramEdgePaint("bc",paint:second));XCTAssertFalse(e.setDiagramEdgePaint("unknown",paint:nil))
        var changed=base;changed.fontFamily="mono";changed.shadow=true;changed.fontSize=33;changed.strokeColor="#010203"
        XCTAssertTrue(e.setAdvancedDiagramStyle(changed));let saved=try DrawingDocumentCodec.encode(e.document)
        let reopened=try DrawingDocumentCodec.decode(saved);XCTAssertEqual(e.document,reopened);let g=try XCTUnwrap(reopened.activeLayer.advancedDiagramGraph)
        XCTAssertEqual(original.nodes.map(\.rect),g.nodes.map(\.rect));XCTAssertEqual(g.nodes.map(\.paint),[warm,cool,nil]);XCTAssertEqual(g.edges.map(\.paint),[first,second])
        let a=try XCTUnwrap(g.nodes[0].paint).resolve(changed),b=try XCTUnwrap(g.nodes[1].paint).resolve(changed)
        XCTAssertEqual(a.fillColor,"#EE3311");XCTAssertEqual(b.fillColor,"#0022EE");XCTAssertFalse(a.bold);XCTAssertFalse(a.shadow);XCTAssertTrue(b.bold);XCTAssertTrue(b.shadow)
        XCTAssertEqual(b.fontSize,33);XCTAssertEqual(b.fontFamily,"mono");XCTAssertEqual(first.resolve(changed).connectorWidth,9);XCTAssertEqual(second.resolve(changed).opacity,0)
        XCTAssertTrue(e.setDiagramEdgePaint("bc",paint:.init()));XCTAssertNil(e.document.activeLayer.advancedDiagramGraph?.edges[1].paint)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,reopened);XCTAssertTrue(e.redo())
        let old=e.document;XCTAssertFalse(e.setDiagramNodePaint("a",paint:.init(strokeWidth:.nan)));XCTAssertFalse(e.setDiagramNodePaint("b",paint:.init(fillColor:"garbage")));XCTAssertEqual(old,e.document)
        XCTAssertTrue(e.setLayer(e.document.activeLayerId,locked:true));let locked=e.document;XCTAssertFalse(e.setDiagramNodePaint("a",paint:nil));XCTAssertEqual(locked,e.document)
        XCTAssertEqual(try DrawingDiagramLayout.layout(graph:XCTUnwrap(e.advancedDiagramGraph),rect:.init(x:0,y:0,width:641,height:399)).nodes.map(\.paint),[warm,cool,nil])
        let wire=try JSONEncoder().encode(original);XCTAssertFalse(String(decoding:wire,as:UTF8.self).contains("\"paint\""))
        XCTAssertThrowsError(try JSONDecoder().decode(AdvancedDiagramNodePaint.self,from:Data(#"{"bold":"false"}"#.utf8)))
    }
    func testOnlyRenderedCornerGeometryInvalidatesCachedPorts()throws{
        let cache=DiagramRouteCache();var g=graph
        for i in g.nodes.indices{g.nodes[i].paint=warm}
        let firstPlan=cache.resolve(graph:g,width:641,height:399,radius:0)
        XCTAssertEqual(try XCTUnwrap(firstPlan.paths[0]?.nodes.first?.point.x),92,accuracy:1e-6)
        var recolored=g;for i in recolored.nodes.indices{recolored.nodes[i].title="renamed";recolored.nodes[i].paint?.fillColor="#AAFF00"}
        for i in recolored.edges.indices{recolored.edges[i].paint=first;recolored.edges[i].arrow="both"}
        XCTAssertTrue(firstPlan === cache.resolve(graph:recolored,width:641,height:399,radius:0))
        g.nodes[0].paint?.cornerRadius=40
        let next=cache.resolve(graph:g,width:641,height:399,radius:0);XCTAssertFalse(firstPlan === next);let p=try XCTUnwrap(next.paths[0]?.nodes.first?.point)
        XCTAssertEqual(p.x,52+40/sqrt(2),accuracy:0.12);XCTAssertEqual(p.y,57+40/sqrt(2),accuracy:0.12)
        let half=try XCTUnwrap(cache.resolve(graph:g,width:641,height:399,radius:0,radiusScale:0.5).paths[0]?.nodes.first?.point)
        XCTAssertTrue(p.x+3<half.x && half.x<92)
    }

    func testPhysicalPickerHonorsPaintedDashArrowWingAndNodeSilhouette()throws{
        let a=GeometryDiagramNode(id:"a",title:"",rect:.init(x:10,y:30,width:20,height:20),shape:"ellipse")
        var b=GeometryDiagramNode(id:"b",title:"",rect:.init(x:140,y:30,width:20,height:20),shape:"rectangle")
        let clear=GeometryDiagramNode(id:"clear",title:"",rect:a.rect,shape:"rectangle",paint:.init(opacity:0))
        var dash=GeometryDiagramEdge(id:"dash",fromId:"a",toId:"b",style:"dashed",arrow:"end",paint:.init(width:1))
        var hidden=dash;hidden.id="hidden";hidden.paint = .init(opacity:0)
        var g=GeometryDiagramGraph(nodes:[a,b,clear],edges:[dash,hidden])
        let c=DiagramRouteCache(),m=c.prepareHitMap(graph:g,width:192,height:100,base:.init(strokeWidth:0.5))
        func p(_ x:Double,_ y:Double)->GeometryPoint{.init(x:x,y:y)}
        XCTAssertEqual(m.path(for:"dash"),try DrawingDiagramLayout.connector(graph:g,edge:dash,cornerRadius:base.cornerRadius));XCTAssertNil(m.path(for:"hidden"))
        XCTAssertNil(m.nodeAt(p(11,31)));XCTAssertEqual(m.nodeAt(p(20,40)),"a")
        XCTAssertEqual(m.connectorAt(p(34,40),hitSlop:0.1),"dash");XCTAssertNil(m.connectorAt(p(38,40),hitSlop:0.1))
        XCTAssertEqual(m.connectorAt(p(130,44.5),hitSlop:0.1),"dash");XCTAssertNil(m.connectorAt(p(78,55),hitSlop:1))
        XCTAssertEqual(m.connectorAt(p(38,40),hitSlop:1.6),"dash")
        var top=dash;top.id="top";g.edges=[dash,top]
        XCTAssertEqual(c.prepareHitMap(graph:g,width:192,height:100,base:base).connectorAt(p(34,40),hitSlop:0.1),"top")
        b.rect.y=90;dash.style="curve";dash.arrow="none";g.nodes=[a,b];g.edges=[dash]
        let nodes=try DrawingDiagramLayout.connector(graph:g,edge:dash).nodes
        let left=nodes[0].point*0.421875+(try XCTUnwrap(nodes[0].outgoing))*0.421875
        let right=(try XCTUnwrap(nodes[1].incoming))*0.140625+nodes[1].point*0.015625
        XCTAssertEqual(c.prepareHitMap(graph:g,width:192,height:140,base:base).connectorAt(left+right,hitSlop:0.25),"dash")
    }
}
