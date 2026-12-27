import Foundation
import XCTest
@testable import NotesCore

final class DrawingViewportRulerTests:XCTestCase {
    func testTranslatedZoomedHorizontalPhysicalUnitsAndQuarterTurn()throws {
        var projection=DrawingRulerProjection(center:.init(x:100,y:80),pointsPerPixel:2,angle:0,pageWidth:300,pageHeight:200)
        let edge=try XCTUnwrap(projection.edge(horizontal:true,span:260,dpi:100,unit:"in",scale:2))
        XCTAssertEqual(edge.axis,"X")
        for tick in edge.ticks{XCTAssertEqual(tick.value,(150+(tick.position-100)/2)*2/100,accuracy:1e-9)}
        XCTAssertTrue(edge.ticks.contains(where:\.major))
        projection.angle = .pi/2
        let top=try XCTUnwrap(projection.edge(horizontal:true,span:260,dpi:100,unit:"px",scale:1))
        XCTAssertEqual(top.axis,"Y");XCTAssertFalse(top.ticks.isEmpty)
        for tick in top.ticks{XCTAssertEqual(tick.value,100-(tick.position-100)/2,accuracy:1e-9)}
        let side=try XCTUnwrap(projection.edge(horizontal:false,span:200,dpi:100,unit:"px",scale:1))
        XCTAssertEqual(side.axis,"X")
        for tick in side.ticks{XCTAssertEqual(tick.value,150+(tick.position-80)/2,accuracy:1e-9)}
    }
    func testObliqueCalibratedTicksAndInvalidProjection(){
        var p=DrawingRulerProjection(center:.init(x:218,y:-70),pointsPerPixel:0.87,angle:-0.64,pageWidth:1536,pageHeight:864)
        for horizontal in [true,false] {
            let edge=p.edge(horizontal:horizontal,span:837,dpi:300,unit:"mm",scale:1)!
            XCTAssertFalse(edge.ticks.isEmpty)
            for t in edge.ticks {
                let x=horizontal ? t.position:0,y=horizontal ? 0:t.position
                let px=Double(p.pageWidth)/2+((x-p.center.x)*cos(p.angle)+(y-p.center.y)*sin(p.angle))/p.pointsPerPixel
                let py=Double(p.pageHeight)/2+(-(x-p.center.x)*sin(p.angle)+(y-p.center.y)*cos(p.angle))/p.pointsPerPixel
                XCTAssertEqual(t.value,(edge.axis=="X" ? px:py)*25.4/300,accuracy:1e-8)
                XCTAssertTrue((-1e-7...837.000001).contains(t.position))
            }
        }
        p.pointsPerPixel=0
        XCTAssertNil(p.edge(horizontal:true,span:10,dpi:300,unit:"px",scale:1))
    }
}
