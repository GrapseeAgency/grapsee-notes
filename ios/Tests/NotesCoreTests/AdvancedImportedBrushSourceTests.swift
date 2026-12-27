import XCTest
@testable import NotesCore
final class AdvancedImportedBrushSourceTests:XCTestCase{
    func testAreaLuminanceAlphaAndStrictSize()throws {
        let src:[UInt32]=[0xff000000,0xffffffff,0x80ff0000,0x00ff0000]
        XCTAssertEqual(Array(try AdvancedBrushSource.fromPixels(src,width:2,height:2).coverageBytes),[255,0,101,0])
        XCTAssertEqual(Array(try AdvancedBrushSource.fromPixels(src,width:2,height:2,useAlpha:true).coverageBytes),[255,255,128,0])
        var line=[UInt32](repeating:0xffffffff,count:193);line[1]=0xff000000;let q=try AdvancedBrushSource.fromPixels(line,width:193,height:1)
        XCTAssertEqual(q.width,96);XCTAssertEqual(q.height,1);XCTAssertEqual(q.coverageBytes.first,127);XCTAssertTrue(q.coverageBytes.dropFirst().allSatisfy{$0==0})
        XCTAssertThrowsError(try AdvancedBrushSource.fromPixels([0xffffffff],width:1,height:1))
        for raw in [#"{"width":96,"height":96,"alpha":"AA=="}"#,#"{"width":1,"height":1,"alpha":"//=="}"#]{XCTAssertThrowsError(try JSONDecoder().decode(AdvancedBrushSource.self,from:Data(raw.utf8)))}
    }
    func testAsymmetricShapeWrapTextureAndImmutableStroke()throws {
        let pixels=(0..<256).map{i->UInt32 in i%16<8 && (2...13).contains(i/16) ? 0xff000000:0xffffffff}
        let tip=try AdvancedBrushSource.fromPixels(pixels,width:16,height:16)
        var s=AdvancedBrushSettings(hardness:0.5,shape:"round-hard",tipSource:tip)
        func mask(_ v:AdvancedBrushSettings)->[UInt8]{AdvancedBrushRaster.tipMask(settings:v,side:16)}
        let a=mask(s);XCTAssertEqual(a[8*16+2],255);XCTAssertEqual(a[8*16+13],0)
        s.flipX=true;let b=mask(s);XCTAssertEqual(b[8*16+2],0);XCTAssertEqual(b[8*16+13],255);s.flipX=false
        let tex=try AdvancedBrushSource.fromPixels([0xff000000,0xffffffff],width:2,height:1)
        var tiled=s;tiled.textureEnabled=true;tiled.textureSource=tex;tiled.textureScale=0.25;let t=mask(tiled)
        XCTAssertNotEqual(t[8*16],t[8*16+2]);XCTAssertEqual(t[8*16],t[8*16+4]);XCTAssertGreaterThan(t[8*16+4],t[8*16+6])
        var e=DrawingEngine();XCTAssertTrue(e.selectAdvancedBrush("advanced.studio-pencil"));XCTAssertTrue(e.updateAdvancedBrushSettings(s))
        XCTAssertTrue(e.begin(.init(x:0.2,y:0.2)));e.append(.init(x:0.7,y:0.6));XCTAssertTrue(e.end());let m=try XCTUnwrap(e.document.activeLayer.objects.first)
        var edit=s;edit.tipSource=nil;edit.textureSource=tex;edit.textureEnabled=true;XCTAssertTrue(e.updateAdvancedBrushSettings(edit));XCTAssertEqual(m.advancedBrush,s)
        XCTAssertTrue(e.saveAdvancedBrush("Artist grain"));let pack=try e.exportAdvancedBrushes([e.advancedBrushState.selectedId])
        XCTAssertEqual(try AdvancedBrushCodec.decodePack(pack).profiles.first?.settings,edit)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)).activeLayer.objects.first?.advancedBrush,s)
    }
}
