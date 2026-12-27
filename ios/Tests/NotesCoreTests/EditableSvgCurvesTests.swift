import XCTest
@testable import NotesCore
final class EditableSvgCurvesTests:XCTestCase {
    private func p(_ x:Double,_ y:Double)->GeometryPoint{GeometryPoint(x:x,y:y)}
    func testExactCubicAndQuadraticHandles()throws{
        let n=try EditableSvgCurves.parse("M10 20 c10 -12 30 -8 40 0 s30 10 40 0").contours[0].nodes
        XCTAssertEqual(n.map{$0.point},[p(10,20),p(50,20),p(90,20)]);XCTAssertEqual(n[0].outgoing,p(20,8));XCTAssertEqual(n[1].incoming,p(40,12));XCTAssertEqual(n[1].outgoing,p(60,28));XCTAssertEqual(n[2].incoming,p(80,30))
        let q=try EditableSvgCurves.parse("M0 0 Q30 60 60 0 T120 0").contours[0].nodes
        XCTAssertEqual(q[0].outgoing,p(20,40));XCTAssertEqual(q[1].incoming,p(40,40));XCTAssertEqual(q[1].outgoing,p(80,-40));XCTAssertEqual(q[2].incoming,p(100,-40))
    }
    func testEllipseFitAgainstAnalyticQuarterCircle()throws{
        let n=try EditableSvgCurves.parse("M100 50a50 50 0 01-50 50").contours[0].nodes;XCTAssertEqual(n.count,5)
        let region=GeometryRegion(contours:[GeometryPath(nodes:n,closed:false)]);XCTAssertEqual(try EditableSvgCurves.parse(EditableSvgCurves.encode(region.contours)),region)
        for (a,b) in zip(n,n.dropFirst()){let c1=try XCTUnwrap(a.outgoing),c2=try XCTUnwrap(b.incoming)
            for j in 0...100{let t=Double(j)/100,s=1-t;let v=a.point*(s*s*s)+c1*(3*t*s*s)+c2*(3*t*t*s)+b.point*(t*t*t)
                XCTAssertEqual(hypot(v.x-50,v.y-50),50,accuracy:0.00002)}}
        XCTAssertEqual(n.first?.point,p(100,50));XCTAssertEqual(n.last?.point,p(50,100))
    }
    func testRoundedPrimitiveBoundsAndControlPersistence()throws{
        let e=try EditableSvgCurves.ellipse(x:60,y:40,rx:34,ry:17),nodes=e.contours[0].nodes
        XCTAssertEqual(nodes.count,16);XCTAssertTrue(nodes.allSatisfy{$0.incoming != nil && $0.outgoing != nil});XCTAssertEqual(try EditableSvgCurves.parse(EditableSvgCurves.encode(e.contours)),e)
        let r=try EditableSvgCurves.rectangle(x:10,y:20,width:60,height:45,rx:4,ry:8),b=try DrawingGeometry.bounds(path:r.contours[0])
        XCTAssertEqual(b.x,10,accuracy:1e-7);XCTAssertEqual(b.y,20,accuracy:1e-7);XCTAssertEqual(b.width,60,accuracy:1e-7);XCTAssertEqual(b.height,45,accuracy:1e-7)
        XCTAssertEqual(try EditableSvgCurves.parse(EditableSvgCurves.encode(r.contours)),r)
    }
    func testHolesWindingAndDocumentPersistence()throws{
        let r=try EditableSvgCurves.parse("M.1 .1h.8v.8h-.8z M.3 .3h.4v.4h-.4z")
        let style=AdvancedVectorStyle(fillColor:"#123456",strokeColor:nil,fillRule:"nonzero")
        var evenOdd=style;evenOdd.fillRule="evenodd"
        let center=DrawingPoint(x:0.5,y:0.5)
        XCTAssertTrue(AdvancedVector.hit(r,style:style,p:center,width:100,height:100));XCTAssertFalse(AdvancedVector.hit(r,style:evenOdd,p:center,width:100,height:100))
        let m=try AdvancedVector.mark(r,style:style);var e=DrawingEngine(document:DrawingDocument(width:100,height:100));XCTAssertTrue(e.insertObjects([m]))
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document)
        for bad in ["M0 0 A5 5 0 21 8 2","C0 0 1 1 2 2","M0 0Q0 1 NaN 7","M0 0"+String(repeating:" L1 1",count:2050)]{XCTAssertThrowsError(try EditableSvgCurves.parse(bad))}
    }
}
