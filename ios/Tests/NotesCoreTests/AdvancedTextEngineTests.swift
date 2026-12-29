import XCTest
@testable import NotesCore
final class AdvancedTextEngineTests:XCTestCase{
    func testRealTextStylePathLinkAndHistory()throws{var e=DrawingEngine(document:DrawingDocument(width:320,height:220));let style=AdvancedTextStyle(family:"fraunces",fontSize:36,weight:650,italic:true,underline:true,lineHeight:1.4,tracking:2,letterCase:"upper",fillColor:"#AABBCC",strokeColor:"#443322",strokeWidth:2,effect:"glow",effectAmount:0.4,warp:"arc",warpAmount:0.3);XCTAssertTrue(style.isValid);XCTAssertEqual(style.rendered("Hello"),"HELLO");var invalid=style;invalid.family="cormorant-garamond";invalid.weight=900;XCTAssertFalse(invalid.isValid);XCTAssertTrue(e.insertAdvancedText("Hello world",at:GeometryPoint(x:45,y:80),style:style));let textId=e.selection.first!;let path=GeometryRegion(contours:[try DrawingGeometry.shape(id:"curve",rect:GeometryRect(x:40,y:70,width:180,height:80))]);XCTAssertTrue(e.insertAdvancedVector(path,style:AdvancedVectorStyle()));let pathId=e.selection.first!;XCTAssertTrue(e.setAdvancedTextPath(textId,pathObjectId:pathId));let o=e.document.activeLayer.objects.first{$0.id==textId}!;XCTAssertNotNil(o.advancedTextPath);XCTAssertEqual(o.advancedTextPathObjectId,pathId);let before=e.document;let moved=GeometryRegion(contours:try path.contours.map{try DrawingGeometry.transform(path:$0,translation:GeometryPoint(x:10,y:20))});XCTAssertTrue(e.updateAdvancedVector(pathId,region:moved));XCTAssertNotEqual(o.advancedTextPath,e.document.activeLayer.objects.first{$0.id==textId}?.advancedTextPath);XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document);XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document)}
    func testActualImportedAssetMetadata()throws{var e=DrawingEngine();let png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";XCTAssertTrue(e.insertAdvancedImage(png,name:"Original.png",sourceKind:"png"));let o=e.document.activeLayer.objects[0];XCTAssertEqual(o.advancedAssetName,"Original.png");XCTAssertEqual(o.advancedAssetKind,"png");XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document);XCTAssertFalse(e.insertAdvancedImage(png,name:"Bogus.xyz",sourceKind:"bogus"))}
    func testGenuineCaveatStaticWeightsEditableDocumentRoundtrip()throws{
        let regular=AdvancedTextStyle(family:"caveat",weight:400)
        var bold=regular;bold.weight=700;bold.italic=true
        var invalid=regular;invalid.weight=500
        XCTAssertTrue(regular.isValid);XCTAssertTrue(bold.isValid);XCTAssertFalse(invalid.isValid)
        var engine=DrawingEngine(document:DrawingDocument(width:320,height:220));let before=engine.document
        XCTAssertTrue(engine.insertAdvancedText("Paper lettering",at:GeometryPoint(x:45,y:80),style:bold))
        let after=engine.document
        XCTAssertEqual(after.activeLayer.objects.first?.advancedText,bold)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(after)),after)
        XCTAssertTrue(engine.undo());XCTAssertEqual(engine.document,before);XCTAssertTrue(engine.redo());XCTAssertEqual(engine.document,after)
    }

}
