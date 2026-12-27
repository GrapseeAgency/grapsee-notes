import XCTest
@testable import NotesCore
final class DrawingGeometryTests:XCTestCase{
    private func p(_ x:Double,_ y:Double)->GeometryPoint{.init(x:x,y:y)}
    private func box(_ x:Double,_ y:Double,_ w:Double,_ h:Double)->GeometryRect{.init(x:x,y:y,width:w,height:h)}
    private func shape(_ x:Double,_ y:Double,_ w:Double,_ h:Double)throws->GeometryPath{try DrawingGeometry.shape(id:"rectangle",rect:box(x,y,w,h))}
    private func r(_ path:GeometryPath)->GeometryRegion{.init(contours:[path])}
    private func area(_ parts:[GeometryRegion])throws->Double{try parts.reduce(0){try $0+DrawingGeometry.area(region:$1)}}
    func testShapeLibraryHasDistinctRealGeometryAndCubicHandles()throws{
        let ids=["rectangle","rounded-rectangle","circle","ellipse","triangle","diamond","pentagon","hexagon","octagon","polygon","star","burst","cloud","heart","crescent","line","arrow","double-arrow","curve","arc"]
        let s=try ids.map{try DrawingGeometry.shape(id:$0,rect:box(10,20,160,100),sides:$0=="polygon" ? 7:5)}
        XCTAssertTrue(s.allSatisfy{$0.isValid()});for i in s.indices{for j in i+1..<s.count{XCTAssertNotEqual(s[i],s[j])}}
        XCTAssertEqual(s[10].nodes.count,10);XCTAssertEqual(s[11].nodes.count,16);XCTAssertFalse(s[15].closed);XCTAssertNotNil(s[18].nodes[0].outgoing)
        let c=try DrawingGeometry.bounds(path:s[2]);XCTAssertEqual(c.width,100,accuracy:0.1);XCTAssertEqual(c.height,100,accuracy:0.1)
        let e=try DrawingGeometry.bounds(path:s[3]);XCTAssertEqual(e.width,160,accuracy:0.1);XCTAssertEqual(e.height,100,accuracy:0.1);XCTAssertEqual(try DrawingGeometry.area(region:r(s[3])),Double.pi*80*50,accuracy:8)
        XCTAssertTrue((15000.0...16000).contains(try DrawingGeometry.area(region:r(s[1]))));XCTAssertTrue((1000.0...16000).contains(try DrawingGeometry.area(region:r(s[14]))))
    }
    func testDeCasteljauSubdivisionPreservesCurveAndNodes()throws{
        let path=try DrawingGeometry.shape(id:"curve",rect:box(0,0,200,140)),inserted=try DrawingGeometry.insertNode(path:path,segment:0,t:0.33)
        let a=try DrawingGeometry.flatten(path:path,tolerance:0.02),b=try DrawingGeometry.flatten(path:inserted,tolerance:0.02)
        func err(_ a:[GeometryPoint],_ b:[GeometryPoint])->Double{a.map{v in (0..<(b.count-1)).map{DrawingGeometry.distanceToSegment(p:v,a:b[$0],b:b[$0+1])}.min()!}.max()!}
        XCTAssertLessThan(err(a,b),0.05);XCTAssertLessThan(err(b,a),0.05)
        let moved=try DrawingGeometry.moveNode(path:inserted,index:1,point:inserted.nodes[1].point+p(10,20));XCTAssertEqual(moved.nodes[1].outgoing,inserted.nodes[1].outgoing!+p(10,20))
        let sym=try DrawingGeometry.setHandle(path:moved,index:1,incoming:true,point:moved.nodes[1].point+p(8,2),mode:"symmetric");XCTAssertEqual(sym.nodes[1].outgoing,sym.nodes[1].point-p(8,2))
        let corner=try DrawingGeometry.convertNode(path:sym,index:1,mode:"corner");XCTAssertNil(corner.nodes[1].incoming);XCTAssertNil(corner.nodes[1].outgoing)
        XCTAssertEqual(try DrawingGeometry.removeNode(path:sym,index:1).nodes.count,2);let pieces=try DrawingGeometry.breakPath(path:moved,index:1);XCTAssertEqual(pieces.count,2);XCTAssertEqual(try DrawingGeometry.joinPaths(a:pieces[1],b:pieces[0]).nodes.count,3)
        XCTAssertEqual(try DrawingGeometry.reverse(path:path).nodes.last!.point,path.nodes[0].point)
        let opened=try DrawingGeometry.breakPath(path:shape(0,0,50,50),index:2)[0];XCTAssertFalse(opened.closed);XCTAssertEqual(opened.nodes.first!.point,opened.nodes.last!.point)
    }
    func testBooleanAreaOracleAndOccupancy()throws{
        var seed:UInt64=517
        func next(_ lo:Int,_ hi:Int)->Double{seed=seed &* 6364136223846793005 &+ 1;return Double(lo+Int((seed>>32)%UInt64(hi-lo)))}
        for _ in 0..<35{
            let ax=next(0,40),ay=next(0,40),bx=next(10,50),by=next(10,50),aw=next(12,50),ah=next(12,50),bw=next(12,50),bh=next(12,50)
            let a=r(try shape(ax,ay,aw,ah)),b=r(try shape(bx,by,bw,bh)),overlap=max(0,min(ax+aw,bx+bw)-max(ax,bx))*max(0,min(ay+ah,by+bh)-max(ay,by)),aa=aw*ah,ba=bw*bh
            let cases:[(String,Double)]=[("union",aa+ba-overlap),("subtract",aa-overlap),("intersect",overlap),("exclude",aa+ba-2*overlap),("divide",aa+ba-overlap)]
            for(op,v)in cases{let result=try DrawingGeometry.combine(a:a,b:b,operation:op);XCTAssertEqual(try area(result),v,accuracy:1e-5)
                for i in 0...8{for j in 0...8{let q=p(Double(i)*11+0.371,Double(j)*11+0.627)
                    let x=q.x>ax && q.x<ax+aw && q.y>ay && q.y<ay+ah,y=q.x>bx && q.x<bx+bw && q.y>by && q.y<by+bh
                    let wanted:Bool;switch op{case "subtract":wanted=x && !y;case "intersect":wanted=x && y;case "exclude":wanted=x != y;default:wanted=x || y}
                    XCTAssertEqual(try result.contains{try DrawingGeometry.contains(region:$0,p:q)},wanted,"\(op) at \(q)")}}}
        }
    }
    func testCompoundHoleDisjointTouchingAndNonconvex()throws{
        let a=r(try shape(0,0,100,100)),b=r(try shape(20,20,60,60)),hole=try DrawingGeometry.combine(a:a,b:b,operation:"subtract")[0]
        XCTAssertEqual(hole.contours.count,2);XCTAssertEqual(try DrawingGeometry.area(region:hole),6400,accuracy:1e-5);XCTAssertTrue(try DrawingGeometry.contains(region:hole,p:p(5,5)));XCTAssertFalse(try DrawingGeometry.contains(region:hole,p:p(50,50)))
        let dis=r(try shape(140,0,20,20));XCTAssertEqual(try area(DrawingGeometry.combine(a:a,b:dis,operation:"union")),10400,accuracy:1e-5);XCTAssertTrue(try DrawingGeometry.combine(a:a,b:dis,operation:"intersect").isEmpty)
        for e in [r(try shape(100,0,20,20)),r(try shape(100,100,20,20))]{XCTAssertEqual(try area(DrawingGeometry.combine(a:a,b:e,operation:"union")),10400,accuracy:1e-5)}
        XCTAssertTrue(try DrawingGeometry.combine(a:a,b:a,operation:"exclude").isEmpty)
        let concave=GeometryPath(nodes:[p(0,0),p(80,0),p(80,20),p(20,20),p(20,80),p(0,80)].map{.init(point:$0)})
        XCTAssertEqual(try area(DrawingGeometry.combine(a:r(concave),b:r(shape(10,10,40,40)),operation:"intersect")),700,accuracy:1e-5)
        let compound=try DrawingGeometry.combine(a:hole,b:dis,operation:"union")[0];XCTAssertFalse(try DrawingGeometry.contains(region:compound,p:p(50,50)));XCTAssertEqual(try DrawingGeometry.area(region:compound),6800,accuracy:1e-5)
    }
    func testOffsetsAlignmentDistributionAndSingularRejection()throws{
        let path=try shape(0,0,100,60),out=try DrawingGeometry.offset(path:path,distance:10),inset=try DrawingGeometry.offset(path:path,distance:-5)
        XCTAssertEqual(try DrawingGeometry.bounds(path:out),box(-10,-10,120,80));XCTAssertEqual(try DrawingGeometry.area(region:r(out)),9600,accuracy:1e-5);XCTAssertEqual(try DrawingGeometry.area(region:r(inset)),4500,accuracy:1e-5)
        XCTAssertThrowsError(try DrawingGeometry.offset(path:path,distance:-40));XCTAssertThrowsError(try DrawingGeometry.transform(path:path,scaleX:0))
        let b=try DrawingGeometry.bounds(path:DrawingGeometry.transform(path:path,translation:p(20,10),rotation:90))
        XCTAssertEqual(b.x,-40,accuracy:1e-5);XCTAssertEqual(b.y,10,accuracy:1e-5);XCTAssertEqual(b.width,60,accuracy:1e-5);XCTAssertEqual(b.height,100,accuracy:1e-5)
        let rects=[box(0,20,10,10),box(30,2,20,15),box(100,40,10,10)];XCTAssertEqual(try DrawingGeometry.align(rects:rects,mode:"top").map(\.y),[-18,0,-38])
        let shifts=try DrawingGeometry.distribute(rects:rects,axis:"horizontal");XCTAssertEqual(shifts[1].x,15,accuracy:1e-5);XCTAssertEqual(shifts[0].x,0,accuracy:1e-5);XCTAssertEqual(shifts[2].x,0,accuracy:1e-5)
    }
    func testGridPerspectiveAndPhysicalUnits()throws{
        let b=box(0,0,100,80),s=try DrawingTechnicalGuides.grid(rect:b,type:"square",spacingX:20,divisions:2);XCTAssertEqual(s.count,20);XCTAssertEqual(try DrawingTechnicalGuides.grid(rect:b,type:"rectangular",spacingX:25,spacingY:40).count,8)
        XCTAssertEqual(try DrawingTechnicalGuides.snap(point:p(23,11),guides:s,tolerance:5).y,10,accuracy:1e-5);XCTAssertEqual(try DrawingTechnicalGuides.snap(point:p(25,15),guides:s,tolerance:2),p(25,15))
        let iso=try DrawingTechnicalGuides.grid(rect:b,type:"isometric",spacingX:20),v=p(50,40),one=try DrawingTechnicalGuides.perspective(rect:b,kind:"one",vanishingPoints:[v])
        XCTAssertGreaterThan(iso.count,10);XCTAssertGreaterThan(one.filter{$0.nodes.contains{($0.point-v).length<1e-6}}.count,20)
        let two=try DrawingTechnicalGuides.perspective(rect:b,kind:"two",vanishingPoints:[p(-30,30),p(130,30)]),three=try DrawingTechnicalGuides.perspective(rect:b,kind:"three",vanishingPoints:[p(-30,30),p(130,30),p(50,-50)]),curved=try DrawingTechnicalGuides.perspective(rect:b,kind:"curved",vanishingPoints:[v])
        XCTAssertGreaterThan(two.count,20);XCTAssertGreaterThan(three.count,two.count);XCTAssertGreaterThan(curved.count,one.count)
        XCTAssertTrue((one+two+three+curved+iso).flatMap(\.nodes).allSatisfy{(-1e-6...100.000001).contains($0.point.x) && (-1e-6...80.000001).contains($0.point.y)})
        let m=try DrawingTechnicalGuides.measure(a:p(0,0),b:p(300,400),dpi:100,unit:"cm",scale:10)
        XCTAssertEqual(m.length,127,accuracy:1e-5);XCTAssertEqual(m.dx,76.2,accuracy:1e-5);XCTAssertEqual(m.dy,101.6,accuracy:1e-5);XCTAssertEqual(m.angle,53.13010235,accuracy:1e-5)
        XCTAssertEqual(try DrawingTechnicalGuides.convert(value:1,from:"in",to:"px",dpi:300),300,accuracy:1e-5);XCTAssertThrowsError(try DrawingTechnicalGuides.grid(rect:b,type:"square",spacingX:0.00001))
    }
    func testNormalizedCodableAndBounds()throws{
        let path=try DrawingGeometry.shape(id:"ellipse",rect:box(0.1,0.2,0.7,0.6)),original=r(path)
        XCTAssertTrue(original.isValid(normalized:true));XCTAssertEqual(try JSONDecoder().decode(GeometryRegion.self,from:JSONEncoder().encode(original)),original);XCTAssertFalse(r(try DrawingGeometry.moveNode(path:path,index:0,point:p(9,0.3))).isValid(normalized:true))
        XCTAssertThrowsError(try DrawingGeometry.combine(a:r(DrawingGeometry.shape(id:"line",rect:box(0,0,50,10))),b:original,operation:"union"))
    }
}
