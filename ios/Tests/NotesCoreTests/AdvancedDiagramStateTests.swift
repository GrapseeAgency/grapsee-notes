import XCTest
@testable import NotesCore
final class AdvancedDiagramStateTests:XCTestCase{
    func testStylesAndNormalizedGraphKeepRealCoordinatesAndUserContent()throws{
        let style=AdvancedDiagramStyle(cornerRadius:0,fontFamily:"fraunces",bold:true,italic:true,underline:true,textAlign:"right",connectorWidth:4.5,shadow:true)
        XCTAssertTrue(style.isValid);XCTAssertEqual(try JSONDecoder().decode(AdvancedDiagramStyle.self,from:JSONEncoder().encode(style)),style)
        let g=GeometryDiagramGraph(nodes:[.init(id:"a",title:"actual label",rect:.init(x:100,y:120,width:200,height:60)),.init(id:"b",title:"second",rect:.init(x:500,y:300,width:160,height:80),shape:"circle")],edges:[.init(id:"e",fromId:"a",toId:"b")])
        let n=try AdvancedDiagramState.normalized(graph:g,width:1000,height:800);XCTAssertTrue(n.isValid(normalized:true));XCTAssertEqual(try AdvancedDiagramState.physical(graph:n,width:1000,height:800),g)
        let resized=try AdvancedDiagramState.physical(graph:n,width:2000,height:1600);XCTAssertEqual(resized.nodes[0].rect,.init(x:200,y:240,width:400,height:120));XCTAssertEqual(resized.edges,g.edges)
        XCTAssertEqual(try DrawingGeometry.area(region:.init(contours:[DrawingDiagramLayout.nodePath(node:g.nodes[0],cornerRadius:0)])),12000,accuracy:1e-5)
        XCTAssertLessThan(try DrawingGeometry.area(region:.init(contours:[DrawingDiagramLayout.nodePath(node:g.nodes[0],cornerRadius:12)])),12000)
        let end=try DrawingDiagramLayout.connector(graph:g,edge:g.edges[0],cornerRadius:12).nodes.last!.point;XCTAssertEqual((end-g.nodes[1].rect.center).length,40,accuracy:0.15)
    }
}
