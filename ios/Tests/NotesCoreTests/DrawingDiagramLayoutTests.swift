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

final class SmartElbowRouteTests:XCTestCase {
    private func node(_ id:String,_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ shape:String="rectangle")->GeometryDiagramNode{
        .init(id:id,title:id,rect:.init(x:x,y:y,width:w,height:h),shape:shape)
    }
    private let e=GeometryDiagramEdge(id:"e",fromId:"ink",toId:"colour",style:"elbow",arrow:"both")
    private func safe(_ p:GeometryPath,_ g:GeometryDiagramGraph){
        XCTAssertFalse(p.closed);XCTAssertGreaterThanOrEqual(p.nodes.count,2)
        for(s,t) in zip(p.nodes.map(\.point),p.nodes.dropFirst().map(\.point)){
            XCTAssertNotEqual(s,t);XCTAssertTrue(s.x==t.x || s.y==t.y)
            for n in g.nodes{let r=n.rect;for j in 1...99{let u=Double(j)/100,x=s.x*(1-u)+t.x*u,y=s.y*(1-u)+t.y*u
                XCTAssertFalse(x>r.x+1e-6 && x<r.x+r.width-1e-6 && y>r.y+1e-6 && y<r.y+r.height-1e-6,"Crossed \(n.id) at \(x),\(y)")}}
        }
    }
    func testObstacleChangesPortsAndRestoresStraightAfterMove()throws{
        var g=GeometryDiagramGraph(nodes:[node("ink",10,100,40,40,"ellipse"),node("colour",320,100,40,40,"diamond"),node("panel",120,65,80,105)],edges:[e])
        let route=try DrawingDiagramLayout.connector(graph:g,edge:e);safe(route,g);XCTAssertGreaterThanOrEqual(route.nodes.count,4)
        g.nodes.reverse();XCTAssertEqual(route,try DrawingDiagramLayout.connector(graph:g,edge:e))
        let arrows=try DrawingDiagramLayout.arrowheads(graph:g,edge:e);XCTAssertEqual(route.nodes.first!.point,arrows.first!.nodes[1].point);XCTAssertEqual(route.nodes.last!.point,arrows.last!.nodes[1].point)
        let moved=try DrawingDiagramLayout.moveNode(graph:g,id:"panel",rect:.init(x:120,y:0,width:80,height:40)),direct=try DrawingDiagramLayout.connector(graph:moved,edge:e);safe(direct,moved);XCTAssertEqual(direct.nodes.map(\.point),[.init(x:50,y:120),.init(x:320,y:120)])
    }
    func testMultipleObstaclesAndDifferentAxisEndpointStayClear()throws{
        let g=GeometryDiagramGraph(nodes:[node("ink",10,100,40,40,"ellipse"),node("colour",320,235,40,40,"diamond"),node("panel",120,65,80,105),node("p2",195,128,48,85),node("p3",260,155,30,70)],edges:[e])
        let p=try DrawingDiagramLayout.connector(graph:g,edge:e);safe(p,g);XCTAssertEqual(p,try DrawingDiagramLayout.connector(graph:g,edge:e))
    }
}

final class DiagramRouteCacheTests:XCTestCase {
    func testUnchangedFrameReusesPlanButMoveResizeRemovalAndEdgeStyleInvalidate()throws{
        func n(_ id:String,_ x:Double,_ y:Double)->GeometryDiagramNode{.init(id:id,title:id,rect:.init(x:x,y:y,width:35,height:35))}
        let c=DiagramRouteCache(),e=GeometryDiagramEdge(id:"e",fromId:"a",toId:"b",style:"elbow",arrow:"end")
        let g=GeometryDiagramGraph(nodes:[n("a",8,60),n("b",205,60),n("wall",95,60)],edges:[e])
        func plan(_ graph:GeometryDiagramGraph,_ w:Int=300,_ h:Int=180,_ r:Double=5)->DiagramRouteCache.Plan{c.resolve(graph:graph,width:w,height:h,radius:r)}
        let p=plan(g);XCTAssertGreaterThanOrEqual(try XCTUnwrap(p.paths[0]).nodes.count,4)
        var label=g;label.nodes[0].title="Edited label";XCTAssertTrue(p===plan(label))
        let moved=try DrawingDiagramLayout.moveNode(graph:g,id:"wall",rect:.init(x:95,y:10,width:35,height:35)),after=plan(moved)
        XCTAssertFalse(after===p);XCTAssertEqual(try XCTUnwrap(after.paths[0]).nodes.count,2)
        let size=plan(moved,600,360);XCTAssertFalse(size===after);XCTAssertFalse(size===plan(moved,600,360,8))
        var style=g;style.edges[0].style="curve";XCTAssertEqual(try XCTUnwrap(plan(style).paths[0]).nodes.count,2)
        XCTAssertTrue(plan(try DrawingDiagramLayout.removeNode(graph:g,id:"b")).paths.isEmpty)
        let tiny=DiagramRouteCache(capacity:1,anchorBudget:1)
        XCTAssertFalse(tiny.resolve(graph:g,width:300,height:180,radius:5)===tiny.resolve(graph:g,width:300,height:180,radius:5))
    }
}
