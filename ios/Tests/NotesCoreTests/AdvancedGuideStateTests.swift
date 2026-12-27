import XCTest
@testable import NotesCore
final class AdvancedGuideStateTests:XCTestCase{
    private func p(_ x:Double,_ y:Double)->GeometryPoint{.init(x:x,y:y)}
    func testPortableGuidesActualPathsAndNormalizedVanishingPoint()throws{
        let s=AdvancedGuideState(mode:"perspective",perspectiveKind:"two",vanishingPoints:[p(-0.25,0.4),p(1.25,0.4)],symmetry:"vertical",measurementUnit:"mm",measurementScale:2)
        XCTAssertTrue(s.isValid());XCTAssertEqual(try JSONDecoder().decode(AdvancedGuideState.self,from:JSONEncoder().encode(s)),s);var flags=s;flags.snapObjects=true;flags.dynamicPerspective=true;XCTAssertEqual(try JSONDecoder().decode(AdvancedGuideState.self,from:JSONEncoder().encode(flags)),flags);XCTAssertNil(try JSONDecoder().decode(AdvancedGuideState.self,from:JSONEncoder().encode(s)).snapObjects);let a=try s.paths(width:800,height:600),b=try s.paths(width:1600,height:1200)
        XCTAssertGreaterThan(a.count,20);XCTAssertEqual(a.count,b.count);for i in a.indices{for j in a[i].nodes.indices{XCTAssertEqual(a[i].nodes[j].point.x*2,b[i].nodes[j].point.x,accuracy:1e-6);XCTAssertEqual(a[i].nodes[j].point.y*2,b[i].nodes[j].point.y,accuracy:1e-6)}}
        XCTAssertTrue(a.contains{$0.nodes.allSatisfy{abs($0.point.x-400)<1e-6}});var malformed=s;malformed.vanishingPoints=[p(0.5,0.5)];XCTAssertFalse(malformed.isValid())
        var dense=s;dense.mode="square";dense.spacingX=1;dense.spacingY=1;dense.divisions=32;XCTAssertThrowsError(try dense.paths(width:4096,height:4096))
    }
    func testRealGridAndSmartIntersectionAndDisabledSnap()throws{
        let g=AdvancedGuideState(mode:"rectangular",spacingX:20,spacingY:30,gridSnap:true)
        XCTAssertEqual(try g.snap(point:p(43,56),width:100,height:120,tolerance:6),p(40,60));var disabled=g;disabled.gridSnap=false;XCTAssertEqual(try disabled.snap(point:p(43,56),width:100,height:120,tolerance:6),p(43,56))
        let s=AdvancedGuideState(mode:"none",smartSnap:true,symmetry:"both");XCTAssertEqual(try s.snap(point:p(53,56),width:100,height:120,tolerance:6),p(50,60))
        var sym=s;sym.smartSnap=false;sym.guideSnap=true;XCTAssertEqual(try sym.snap(point:p(53,56),width:100,height:120,tolerance:6),p(50,56));XCTAssertEqual(try s.mirrors(point:p(20,30),width:100,height:120),[p(20,30),p(20,90),p(80,30),p(80,90)]);XCTAssertEqual(try s.mirrors(point:p(50,60),width:100,height:120),[p(50,60)])
    }
    func testActualPhysicalRulerTicksMeasurementsAndReflection()throws{
        let t=try DrawingTechnicalGuides.rulerTicks(length:600,dpi:300,unit:"in",majorStep:1,minorDivisions:5);XCTAssertEqual(t.count,11);XCTAssertEqual(t[1].position,60,accuracy:1e-9);XCTAssertFalse(t[1].major);XCTAssertEqual(t[5].position,300,accuracy:1e-9);XCTAssertEqual(t[5].value,1,accuracy:1e-9);XCTAssertTrue(t[5].major)
        XCTAssertEqual(try AdvancedGuideState(measurementUnit:"mm",measurementScale:2).measurement(a:p(0,0),b:p(300,0),dpi:300).length,50.8,accuracy:1e-8)
        let r=try DrawingTechnicalGuides.reflect(point:p(4,1),origin:p(0,0),angle:45);XCTAssertEqual(r.x,1,accuracy:1e-8);XCTAssertEqual(r.y,4,accuracy:1e-8)
    }
}
