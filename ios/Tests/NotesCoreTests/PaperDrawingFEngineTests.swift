import Foundation
import XCTest
@testable import NotesCore

final class PaperDrawingFEngineTests:XCTestCase{
    private func dabs(_ settings:AdvancedBrushSettings,pressure:Double=0.5)->[AdvancedBrushDab]{
        AdvancedBrushRaster.dabs(points:[.init(x:0.1,y:0.5,pressure:pressure),.init(x:0.5,y:0.5,pressure:pressure),.init(x:0.9,y:0.5,pressure:pressure)],
            paperWidth:256,paperHeight:256,size:24,settings:settings,strokeId:"paper-real-taper")
    }
    func testActualIndependentTaperPressureAndUntouchedTap(){
        let base=AdvancedBrushSettings(size:24,spacing:0.12,pressureSize:0,pressureOpacity:0,tiltSize:0)
        let normal=dabs(base)
        var zero=base;zero.taper=0;XCTAssertEqual(normal,dabs(zero))
        var taper=base;taper.taper=0.8
        let actual=dabs(taper)
        XCTAssertEqual(actual.count,normal.count)
        XCTAssertLessThan(actual.first!.diameter,normal.first!.diameter*0.3)
        XCTAssertLessThan(actual.last!.diameter,normal.last!.diameter*0.31)
        XCTAssertEqual(actual[actual.count/2].diameter,normal[normal.count/2].diameter,accuracy:1e-9)
        XCTAssertEqual(actual.map(\.alpha),normal.map(\.alpha))
        var response=base;response.pressureSize=1;response.pressureOpacity=1;response.pressureCurve=[0,0.2,0.4,0.8]
        XCTAssertNotEqual(dabs(response,pressure:0.1),dabs(response,pressure:0.9))
        response.pressureEnabled=false
        XCTAssertEqual(dabs(response,pressure:0.1),dabs(response,pressure:0.9))
        let tap=[DrawingPoint(x:0.5,y:0.5,pressure:0.5)]
        var full=base;full.taper=1
        XCTAssertEqual(AdvancedBrushRaster.dabs(points:tap,paperWidth:256,paperHeight:256,size:24,settings:base,strokeId:"tap"),
                       AdvancedBrushRaster.dabs(points:tap,paperWidth:256,paperHeight:256,size:24,settings:full,strokeId:"tap"))
    }
    func testExactCoverageWithoutFeather()throws{
        let points=[DrawingPoint(x:0.1875,y:0.1875),DrawingPoint(x:0.8125,y:0.8125)]
        let hard=try XCTUnwrap(AdvancedSelection.shape(width:8,height:8,mode:"rectangle",points:points))
        let soft=try XCTUnwrap(AdvancedSelection.shape(width:8,height:8,mode:"rectangle",points:points,antiAlias:true))
        XCTAssertTrue(hard.isBinary);XCTAssertFalse(soft.isBinary)
        XCTAssertEqual(soft.pixels[9]>>24,64);XCTAssertEqual(soft.pixels[11]>>24,128)
        XCTAssertEqual(soft.pixels[27]>>24,255);XCTAssertEqual(soft.pixels[0]>>24,0)
        let ellipse=try XCTUnwrap(AdvancedSelection.shape(width:8,height:8,mode:"ellipse",points:points,antiAlias:true))
        let polygon=try XCTUnwrap(AdvancedSelection.shape(width:8,height:8,mode:"polygon",points:[.init(x:0.15,y:0.15),.init(x:0.9,y:0.2),.init(x:0.2,y:0.85)],antiAlias:true))
        XCTAssertFalse(ellipse.isBinary);XCTAssertFalse(polygon.isBinary)
        XCTAssertEqual(try AdvancedSelection.prepare(prior:nil,candidate:soft,settings:.init(antiAlias:true))?.pixels,soft.pixels)
        XCTAssertNotEqual(AdvancedSelection.feather(soft,radius:2)?.pixels,soft.pixels)
        let image=(0..<64).map{$0%8<4 ? UInt32(0xff000000):UInt32(0xffffffff)}
        let mask=try XCTUnwrap(AdvancedSelection.pixels(source:image,width:8,height:8,settings:.init(mode:"magic",tolerance:0,antiAlias:true),points:[.init(x:0.25,y:0.5)]))
        XCTAssertFalse(mask.isBinary);XCTAssertEqual(mask.pixels[33]>>24,255);XCTAssertEqual(mask.pixels[39]>>24,0)
    }
    func testActualNewProfileStrokeProtectedRoundTripAndUndo()throws{
        var engine=DrawingEngine(document:DrawingDocument(width:128,height:128))
        let legacy=try DrawingDocumentCodec.encode(engine.document)
        XCTAssertEqual(try DrawingDocumentCodec.decode(legacy),engine.document)
        XCTAssertTrue(engine.setAdvancedSelection(antiAlias:true));XCTAssertEqual(engine.document.paperFeatures,["selection-antialias"])
        XCTAssertEqual(engine.document.schemaVersion,2)
        XCTAssertTrue(engine.setAdvancedSelection(antiAlias:false));XCTAssertEqual(try DrawingDocumentCodec.encode(engine.document),legacy)
        XCTAssertTrue(engine.selectAdvancedBrush("advanced.paper-studio-pen"))
        let studio=engine.advancedBrushState.selectedProfile.settings
        XCTAssertEqual(studio.size,6);XCTAssertEqual(studio.spacing,0.12);XCTAssertEqual(studio.smoothing,0.65);XCTAssertEqual(studio.taper,0.47)
        XCTAssertTrue(engine.begin(.init(x:0.1,y:0.1,pressure:0.4)))
        engine.append(.init(x:0.8,y:0.8,pressure:0.8));XCTAssertTrue(engine.end())
        let actual=engine.document,encoded=try DrawingDocumentCodec.encode(actual)
        XCTAssertEqual(actual.schemaVersion,2);XCTAssertEqual(actual.activeLayer.objects.last?.advancedBrush?.taper,0.47)
        XCTAssertEqual(try DrawingDocumentCodec.decode(encoded),actual)
        var raw=try XCTUnwrap(JSONSerialization.jsonObject(with:encoded) as? [String:Any])
        for version in [1,3]{
            raw["schemaVersion"]=version
            XCTAssertThrowsError(try DrawingDocumentCodec.decode(JSONSerialization.data(withJSONObject:raw)))
        }
        raw["schemaVersion"]=2;raw["paperFeatures"]=["unknown-future"]
        XCTAssertThrowsError(try DrawingDocumentCodec.decode(JSONSerialization.data(withJSONObject:raw)))
        XCTAssertTrue(engine.undo());XCTAssertTrue(engine.redo());XCTAssertEqual(engine.document,actual)
        XCTAssertEqual(AdvancedBrushCatalog.paperProfileIds.count,5)
    }
    func testActualNotebookPaletteAndPortableProtectedLibrary()throws{
        var engine=DrawingEngine()
        let palette=try XCTUnwrap(AdvancedColourMath.libraryPalettes.first{$0.id=="builtin-paper-notebook"})
        XCTAssertEqual(palette.colors.count,18);XCTAssertTrue(palette.isValid)
        XCTAssertTrue(engine.saveAdvancedPalette(name:"Measured",colors:palette.colors))
        XCTAssertTrue(engine.document.paperFeatures?.contains("palette-18")==true)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document)),engine.document)
        XCTAssertFalse(engine.saveAdvancedPalette(name:"Too many",colors:palette.colors+["#000001"]))
        XCTAssertTrue(engine.selectAdvancedBrush("advanced.paper-studio-pen"))
        XCTAssertTrue(engine.saveAdvancedBrush("My studio",asNew:true))
        let library=engine.captureAdvancedStudioPresetLibrary(),bytes=try library.encoded()
        XCTAssertEqual(try AdvancedStudioPresetLibrary.decode(bytes),library)
        var raw=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        XCTAssertEqual(raw["schemaVersion"] as? Int,2);raw["schemaVersion"]=1
        XCTAssertThrowsError(try AdvancedStudioPresetLibrary.decode(JSONSerialization.data(withJSONObject:raw)))
        let pack=AdvancedBrushPack(profiles:[engine.advancedBrushState.selectedProfile])
        let payload=try AdvancedBrushCodec.encodePack(pack)
        XCTAssertEqual(try AdvancedBrushCodec.decodePack(payload),pack.normalizedSchema())
        raw=try XCTUnwrap(JSONSerialization.jsonObject(with:payload) as? [String:Any]);raw["schemaVersion"]=1
        XCTAssertThrowsError(try AdvancedBrushCodec.decodePack(JSONSerialization.data(withJSONObject:raw)))
    }
}
