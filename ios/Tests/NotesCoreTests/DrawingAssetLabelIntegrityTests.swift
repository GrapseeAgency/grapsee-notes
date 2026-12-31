import XCTest
@testable import NotesCore

final class DrawingAssetLabelIntegrityTests:XCTestCase {
    // The same real one-pixel PNG already used by AdvancedTextEngineTests.
    private let png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="

    func testLongUnicodeActualImageImportPreservesCompleteLabelAndExactMedia()throws{
        var engine=DrawingEngine()
        let before=engine.document
        let prefix=String(repeating:"a",count:179)
        // Old Character-only truncation produced 181 UTF-16 units and the actual
        // DrawingObject validator rejected the otherwise valid imported image.
        XCTAssertTrue(engine.insertAdvancedImage(png,name:prefix+"🌊 tail",sourceKind:"png"))
        let saved=engine.document
        let object=try XCTUnwrap(saved.activeLayer.objects.last)
        XCTAssertEqual(object.advancedAssetName,prefix)
        XCTAssertEqual(object.advancedAssetName?.utf16.count,179)
        XCTAssertEqual(object.imageBase64,png)
        XCTAssertEqual(object.advancedAssetKind,"png")
        let encoded=try DrawingDocumentCodec.encode(saved)
        let reopened=try DrawingDocumentCodec.decode(encoded)
        XCTAssertEqual(reopened,saved)
        XCTAssertEqual(reopened.activeLayer.objects.last?.imageBase64,png)
        XCTAssertTrue(engine.undo())
        XCTAssertEqual(engine.document,before)
        XCTAssertTrue(engine.redo())
        XCTAssertEqual(engine.document,saved)
        let exact=String(repeating:"b",count:178)+"🌊"
        XCTAssertTrue(engine.insertAdvancedImage(png,name:exact+" another",sourceKind:"png"))
        XCTAssertEqual(engine.document.activeLayer.objects.last?.advancedAssetName,exact)
        XCTAssertEqual(engine.document.activeLayer.objects.last?.advancedAssetName?.utf16.count,180)
        let prior=engine.document
        let oversizedCluster="a"+String(repeating:"\u{0301}",count:180)
        XCTAssertEqual(oversizedCluster.count,1)
        XCTAssertFalse(engine.insertAdvancedImage(png,name:oversizedCluster,sourceKind:"png"))
        XCTAssertEqual(engine.document,prior)
    }

    func testNativeLabelFormsRetainCompleteClustersAndExactFormatSuffix()throws{
        let family="👩‍👩‍👧‍👦"
        let stem=String(repeating:family,count:120)
        let paths:[(Int,String,String)]=[
            (120,"","svg"),(120," (normalized PNG)","png"),
            (100," (normalized PNG)","png"),(100," · OBJ 2D preview","3d-render"),
            (90," · Page 8 (image)","pdf")]
        var engine=DrawingEngine()
        for (characterLimit,suffix,kind) in paths{
            let retained=min(characterLimit,(180-suffix.utf16.count)/family.utf16.count)
            let expected=String(repeating:family,count:retained)+suffix
            let label=boundedDrawingAssetLabel(stem,characterLimit:characterLimit,suffix:suffix)
            XCTAssertEqual(Data(label.utf8),Data(expected.utf8))
            XCTAssertLessThanOrEqual(label.utf16.count,180)
            XCTAssertTrue(label.hasSuffix(suffix))
            // Advanced import applies the label directly to real DrawingObject,
            // while the Studio raster path also passes through insertAdvancedImage.
            let object=DrawingObject(kind:"image",toolId:"import.image",points:[.init(x:0.1,y:0.1),.init(x:0.9,y:0.9)],imageBase64:png,advancedAssetName:label,advancedAssetKind:kind)
            XCTAssertTrue(object.isValid)
            XCTAssertTrue(engine.insertObjects([object]))
            XCTAssertEqual(engine.document.activeLayer.objects.last?.advancedAssetName,label)
        }
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document)),engine.document)
        let normal=String(repeating:"x",count:121)
        XCTAssertEqual(boundedDrawingAssetLabel(normal,characterLimit:120),String(normal.prefix(120)))
        let exact=String(repeating:"e",count:100)+" suffix"
        XCTAssertEqual(boundedDrawingAssetLabel(exact,characterLimit:100,suffix:" (normalized PNG)"),String(exact.prefix(100))+" (normalized PNG)")
        let decomposed="e\u{0301}"
        let fit=String(repeating:"a",count:178)+decomposed
        XCTAssertEqual(Data(boundedDrawingAssetLabel(fit+"q",characterLimit:180).utf8),Data(fit.utf8))
        XCTAssertEqual(boundedDrawingAssetLabel(String(repeating:"a",count:179)+decomposed,characterLimit:180),String(repeating:"a",count:179))
        let ordinary="Original 👩‍👩‍👧‍👦.png"
        XCTAssertEqual(Data(boundedDrawingAssetLabel(ordinary,characterLimit:120).utf8),Data(ordinary.utf8))
    }

    func testHistoricalCharacterBasedDrawingTitleAndValidAssetNameRemainExact()throws{
        let title=String(repeating:"🌊",count:150)
        XCTAssertEqual(title.count,150)
        XCTAssertGreaterThan(title.utf16.count,240)
        var engine=DrawingEngine(document:DrawingDocument(title:title))
        let oldValidAsset=String(repeating:"🌊",count:90)
        XCTAssertEqual(oldValidAsset.utf16.count,180)
        // Existing stored valid artifact is read without rewriting labels/title.
        let object=DrawingObject(kind:"image",toolId:"import.image",points:[.init(x:0.1,y:0.1),.init(x:0.9,y:0.9)],imageBase64:png,advancedAssetName:oldValidAsset,advancedAssetKind:"png")
        XCTAssertTrue(engine.insertObjects([object]))
        let reopened=try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document))
        XCTAssertEqual(Data(reopened.title.utf8),Data(title.utf8))
        XCTAssertEqual(reopened.activeLayer.objects.last?.advancedAssetName,oldValidAsset)
        XCTAssertEqual(reopened.activeLayer.objects.last?.imageBase64,png)
        XCTAssertEqual(reopened,engine.document)
    }
}
