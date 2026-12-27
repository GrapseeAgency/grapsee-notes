import XCTest
@testable import NotesCore
final class DrawingDiagramLayoutTests:XCTestCase{
    private let page=GeometryRect(x:0,y:0,width:1400,height:1000)
    private func n(_ id:String)->GeometryDiagramNode{.init(id:id,title:id,rect:.init(x:0,y:0,width:100,height:60))}
    private func e(_ id:String,_ a:String,_ b:String,_ style:String="curve",_ arrow:String="end")->GeometryDiagramEdge{.init(id:id,fromId:a,toId:b,style:style,arrow:arrow)}
    private var graph:GeometryDiagramGraph{.init(nodes:["root","a","b","a1","b1","b2"].map(n),edges:[e("ra","root","a"),e("rb","root","b"),e("aa","a","a1"),e("bb","b","b1"),e("bc","b","b2")],rootId:"root")}
    func testGraphLayoutUsesTopologyPreservesEveryNodeAndEdge()throws{
        let by=Dictionary(uniqueKeysWithValues:try DrawingDiagramLayout.layout(graph:graph,rect:page).nodes.map{($0.id,$0)})
        XCTAssertEqual(by["root"]!.rect.center,page.center);XCTAssertGreaterThan(by["a"]!.rect.center.x,page.center.x);XCTAssertGreaterThan(by["a1"]!.rect.center.x,by["a"]!.rect.center.x);XCTAssertLessThan(by["b"]!.rect.center.x,page.center.x);XCTAssertLessThan(by["b2"]!.rect.center.x,by["b"]!.rect.center.x)
        for kind in DrawingDiagramLayout.kinds.subtracting(["venn"]){var input=graph;input.kind=kind;let r=try DrawingDiagramLayout.layout(graph:input,rect:page)
            XCTAssertEqual(input.nodes.map(\.id),r.nodes.map(\.id));XCTAssertEqual(input.nodes.map(\.title),r.nodes.map(\.title));XCTAssertEqual(input.edges,r.edges);XCTAssertTrue(r.nodes.allSatisfy{$0.rect.width==100 && $0.rect.height==60});XCTAssertEqual(r.nodes,try DrawingDiagramLayout.layout(graph:input,rect:page).nodes)
            for i in r.nodes.indices{for j in i+1..<r.nodes.count{let a=r.nodes[i].rect,b=r.nodes[j].rect;XCTAssertFalse(a.x<b.x+b.width && a.x+a.width>b.x && a.y<b.y+b.height && a.y+a.height>b.y,kind)}}}
        var input=graph;input.kind="org-chart";let org=Dictionary(uniqueKeysWithValues:try DrawingDiagramLayout.layout(graph:input,rect:page).nodes.map{($0.id,$0)});XCTAssertLessThan(org["root"]!.rect.y,org["b"]!.rect.y);XCTAssertLessThan(org["b"]!.rect.y,org["b2"]!.rect.y)
        input.kind="venn";let venn=try DrawingDiagramLayout.layout(graph:input,rect:page);XCTAssertTrue(venn.nodes.contains{a in venn.nodes.contains{b in a.id != b.id && abs(a.rect.center.x-b.rect.center.x)<a.rect.width && abs(a.rect.center.y-b.rect.center.y)<a.rect.height}})
    }
    func testMovingNodeKeepsActualConnectorAndArrowEndpoints()throws{
        var root=n("root"),a=n("a"),input=graph;root.rect = .init(x:10,y:20,width:100,height:60);a.rect = .init(x:310,y:20,width:100,height:60);input.nodes=[root,a];input.edges=[e("edge","root","a","curve","both")]
        let c=try DrawingDiagramLayout.connector(graph:input,edge:input.edges[0]);XCTAssertEqual(c.nodes.first!.point,.init(x:110,y:50));XCTAssertEqual(c.nodes.last!.point,.init(x:310,y:50))
        let moved=try DrawingDiagramLayout.moveNode(graph:input,id:"a",rect:.init(x:310,y:140,width:100,height:60)),later=try DrawingDiagramLayout.connector(graph:moved,edge:moved.edges[0])
        XCTAssertNotEqual(c,later);XCTAssertEqual(input.edges,moved.edges);let tip=later.nodes.last!.point;XCTAssertEqual(hypot(tip.x-320.8,tip.y-150.8),10.8,accuracy:0.15);XCTAssertEqual((tip-GeometryPoint(x:360,y:170)).cross(.init(x:-300,y:-120)),0,accuracy:1e-6)
        let arrows=try DrawingDiagramLayout.arrowheads(graph:moved,edge:moved.edges[0]);XCTAssertEqual(arrows.count,2);XCTAssertEqual(arrows[0].nodes[1].point,later.nodes[0].point);XCTAssertEqual(arrows[1].nodes[1].point,later.nodes.last!.point);XCTAssertTrue(arrows.allSatisfy{$0.nodes.count==3 && !$0.closed})
        var elbow=moved;elbow.edges[0].style="elbow";XCTAssertGreaterThanOrEqual(try DrawingDiagramLayout.connector(graph:elbow,edge:elbow.edges[0]).nodes.count,3)
    }
    func testCodableCycleFallbackAndInvalidEdges()throws{
        var normalized=graph;normalized.nodes=graph.nodes.map{n in var v=n;v.rect = .init(x:0.1,y:0.1,width:0.2,height:0.1);return v};XCTAssertTrue(normalized.isValid(normalized:true));XCTAssertEqual(try JSONDecoder().decode(GeometryDiagramGraph.self,from:JSONEncoder().encode(normalized)),normalized)
        var cycle=graph;cycle.kind="flowchart";cycle.edges.append(e("cycle","a1","root"));let r=try DrawingDiagramLayout.layout(graph:cycle,rect:page);XCTAssertEqual(r.edges,cycle.edges);XCTAssertEqual(r.nodes.count,cycle.nodes.count)
        XCTAssertThrowsError(try DrawingDiagramLayout.connect(graph:graph,edge:e("bad","root","missing")));let deleted=try DrawingDiagramLayout.removeNode(graph:graph,id:"b");XCTAssertFalse(deleted.edges.contains{$0.fromId=="b" || $0.toId=="b"})
        XCTAssertThrowsError(try DrawingDiagramLayout.layout(graph:graph,rect:.init(x:0,y:0,width:80,height:60)))
    }
}
