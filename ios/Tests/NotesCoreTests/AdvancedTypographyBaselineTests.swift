import Foundation
import XCTest
@testable import NotesCore

final class AdvancedTypographyBaselineTests:XCTestCase{
    func testVisiblePeakIsExactlyFontSizeTimesAmountAcrossArcAndWave()throws{
        let fs=48.0,left=17.0,y=125.0,width=260.0,n=AdvancedTypographyBaseline.segmentCount
        let arc=try XCTUnwrap(AdvancedTypographyBaseline.points(warp:"arc",amount:0.5,fontSize:fs,left:left,baseline:y,width:width))
        let wave=try XCTUnwrap(AdvancedTypographyBaseline.points(warp:"wave",amount:0.5,fontSize:fs,left:left,baseline:y,width:width))
        XCTAssertEqual(arc.count,193);XCTAssertEqual(arc.first,GeometryPoint(x:left,y:y));XCTAssertEqual(arc.last,GeometryPoint(x:left+width,y:y))
        XCTAssertEqual(arc[n/2].y,y-48,accuracy:1e-10);XCTAssertEqual(wave[n/4].y,y-48,accuracy:1e-10);XCTAssertEqual(wave[3*n/4].y,y+48,accuracy:1e-10)
        let reverse=try XCTUnwrap(AdvancedTypographyBaseline.points(warp:"wave",amount:-0.5,fontSize:fs,left:left,baseline:y,width:width))
        for i in wave.indices{XCTAssertEqual(wave[i].y+reverse[i].y,2*y,accuracy:1e-9);XCTAssertEqual(wave[i].x,reverse[i].x,accuracy:0)}
        let scaled=try XCTUnwrap(AdvancedTypographyBaseline.points(warp:"arc",amount:0.5,fontSize:fs*0.5,left:left*0.5,baseline:y*0.5,width:width*0.5))
        for i in arc.indices{XCTAssertEqual(arc[i].x*0.5,scaled[i].x,accuracy:1e-9);XCTAssertEqual(arc[i].y*0.5,scaled[i].y,accuracy:1e-9)}
        XCTAssertNil(AdvancedTypographyBaseline.points(warp:"none",amount:0.5,fontSize:fs,left:left,baseline:y,width:width));XCTAssertNil(AdvancedTypographyBaseline.points(warp:"arc",amount:0,fontSize:fs,left:left,baseline:y,width:width));XCTAssertNil(AdvancedTypographyBaseline.points(warp:"wave",amount:.nan,fontSize:fs,left:left,baseline:y,width:width));XCTAssertNil(AdvancedTypographyBaseline.points(warp:"wave",amount:0.5,fontSize:fs,left:left,baseline:y,width:0))
    }
    func testActualArcLengthAndPhysicalPlacementHaveIndependentAnalyticOracle()throws{
        let width=192.0,amp=48.0
        let points=try XCTUnwrap(AdvancedTypographyBaseline.points(warp:"arc",amount:0.5,fontSize:48,left:0,baseline:0,width:width))
        let d=try XCTUnwrap(AdvancedTypographyBaseline.distances(points)),b=4*amp
        let exact=(sqrt(width*width+b*b)+(width*width/b)*asinh(b/width))/2
        XCTAssertEqual(d.last!,exact,accuracy:0.005)
        let middle=try XCTUnwrap(AdvancedTypographyBaseline.placement(points:points,distances:d,distance:d.last!/2))
        XCTAssertEqual(middle.point.x,width/2,accuracy:1e-8);XCTAssertEqual(middle.point.y,-amp,accuracy:1e-8);XCTAssertLessThan(abs(middle.angleRadians),0.02)
        XCTAssertEqual(AdvancedTypographyBaseline.placement(points:points,distances:d,distance:-50)?.point,points.first);XCTAssertEqual(AdvancedTypographyBaseline.placement(points:points,distances:d,distance:1e7)?.point,points.last)
        XCTAssertNil(AdvancedTypographyBaseline.distances([.init(x:1,y:2),.init(x:1,y:2)]))
    }
    func testBengaliDrawingTitleAndShapedTextStayEditableAcrossProjectRoundTrip()throws{
        let title="বসন্তের দিন",original="ঝিল্লি | Quiet Days",revised="ঝিল্লি | Edited Quiet Days"
        var engine=DrawingEngine(document:DrawingDocument(title:title,width:1024,height:640));let style=AdvancedTextStyle(fontSize:48,tracking:1,letterCase:"original",warp:"wave",warpAmount:0.5)
        XCTAssertTrue(engine.insertAdvancedText(original,at:.init(x:120,y:240),style:style));let id=try XCTUnwrap(engine.selection.first),first=engine.document
        let decoded=try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(first));XCTAssertEqual(first,decoded);XCTAssertEqual(decoded.title,title);XCTAssertEqual(decoded.activeLayer.objects.first?.text,original)
        var changed=style;changed.warp="arc";changed.family="noto-serif-bengali";XCTAssertTrue(engine.updateAdvancedText(id,text:revised,at:.init(x:120,y:240),style:changed))
        let second=try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document));XCTAssertEqual(title,second.title);XCTAssertEqual(id,second.activeLayer.objects.first?.id);XCTAssertEqual(revised,second.activeLayer.objects.first?.text);XCTAssertEqual("arc",second.activeLayer.objects.first?.advancedText?.warp);XCTAssertEqual("noto-serif-bengali",second.activeLayer.objects.first?.advancedText?.family)
        XCTAssertTrue(engine.undo());XCTAssertEqual(first,engine.document);XCTAssertTrue(engine.redo());XCTAssertEqual(second,engine.document)
    }
}
