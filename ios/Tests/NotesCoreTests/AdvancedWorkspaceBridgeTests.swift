import XCTest
@testable import NotesCore
final class AdvancedWorkspaceBridgeTests:XCTestCase{
    func testActualForegroundPaletteAndPersistence()throws{
        var e=DrawingEngine();XCTAssertNil(e.document.advancedColourState);e.setBrush(color:"#112233");XCTAssertNil(e.document.advancedColourState)
        XCTAssertTrue(e.setAdvancedForeground("#b35d45",opacity:0.48));XCTAssertEqual(e.brush.color,"#B35D45");XCTAssertEqual(e.brush.opacity,0.48)
        XCTAssertTrue(e.setAdvancedBackgroundColor("#445566"));XCTAssertEqual(e.document.secondaryColor,"#445566")
        XCTAssertTrue(e.swapAdvancedColours());XCTAssertEqual(e.brush.color,"#445566");XCTAssertEqual(e.document.secondaryColor,"#B35D45")
        XCTAssertTrue(e.saveAdvancedPalette("Forest",colors:["#112233","#779966","#995533"]))
        let id=e.advancedColourState.savedPalettes[0].id
        XCTAssertTrue(e.applyAdvancedPalette(id));XCTAssertEqual(e.brush.color,"#112233");XCTAssertEqual(e.document.secondaryColor,"#779966")
        e.setBrush(color:"#AABBCC");XCTAssertEqual(e.advancedColourState.recentColors.first,"#AABBCC")
        XCTAssertTrue(e.applyAdvancedPalette(AdvancedColourMath.libraryPalettes[0].id))
        XCTAssertTrue(e.clearAdvancedRecentColours());XCTAssertTrue(e.advancedColourState.recentColors.isEmpty)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document)
        XCTAssertTrue(e.removeAdvancedPalette(id));XCTAssertTrue(e.advancedColourState.savedPalettes.isEmpty)
    }
    func testActualDimensionsDPIAndUndo()throws{
        var e=DrawingEngine();let old=e.document
        XCTAssertTrue(e.setAdvancedPaperSurface("parchment",useDefaultColor:true));XCTAssertEqual(e.document.background,"#E2C48D");XCTAssertEqual(e.document.advancedPaperSurface,"parchment")
        let material=e.document
        XCTAssertTrue(e.setAdvancedPaperPreset("a4",dpi:300));XCTAssertEqual(e.document.width,3508);XCTAssertEqual(e.document.height,2480);XCTAssertEqual(e.document.resolutionDpi,300)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,material)
        XCTAssertFalse(e.setAdvancedPaperPreset("a3",dpi:300));XCTAssertEqual(e.document,material)
        XCTAssertTrue(e.setAdvancedPaperSurface("smooth"));XCTAssertFalse(e.document.paperTexture)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,material)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,old)
        let legacy=String(decoding:try DrawingDocumentCodec.encode(old),as:UTF8.self)
        XCTAssertFalse(legacy.contains("advancedPaperSurface"));XCTAssertFalse(legacy.contains("advancedColourState"))
    }

    func testActualSavedPaletteChoicePersistsWithoutConsumingArtworkUndo()throws{
        var e=DrawingEngine(document:DrawingDocument(width:640,height:480))
        XCTAssertTrue(e.saveAdvancedPalette("First set",colors:["#112233","#779966","#995533"]))
        let first=try XCTUnwrap(e.advancedColourState.savedPalettes.first?.id)
        XCTAssertTrue(e.saveAdvancedPalette("Second set",colors:["#223344","#BB9944"]))
        let second=try XCTUnwrap(e.advancedColourState.savedPalettes.last?.id)
        XCTAssertNotEqual(first,second)
        XCTAssertEqual(e.advancedColourState.activePaletteId,second)
        let mark=DrawingObject(kind:"stroke",toolId:"pencil.graphite",points:[.init(x:0.15,y:0.2),.init(x:0.4,y:0.5)])
        XCTAssertTrue(e.insertObjects([mark]))
        XCTAssertTrue(e.canUndo)
        XCTAssertTrue(e.applyAdvancedPalette(first))
        XCTAssertEqual(e.advancedColourState.activePaletteId,first)
        XCTAssertEqual(e.brush.color,"#112233");XCTAssertEqual(e.document.secondaryColor,"#779966")
        XCTAssertEqual(e.document.activeLayer.objects,[mark])
        XCTAssertTrue(e.undo())
        XCTAssertTrue(e.document.activeLayer.objects.isEmpty)
        XCTAssertFalse(e.canUndo)
        XCTAssertEqual(e.advancedColourState.activePaletteId,first)
        XCTAssertEqual(e.brush.color,"#112233");XCTAssertEqual(e.document.secondaryColor,"#779966")
        XCTAssertTrue(e.redo());XCTAssertEqual(e.document.activeLayer.objects,[mark])
        XCTAssertFalse(e.canRedo)
        let reopened=DrawingEngine(document:try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)))
        XCTAssertEqual(reopened.document,e.document)
        XCTAssertEqual(reopened.advancedColourState.activePaletteId,first)
        XCTAssertEqual(reopened.brush.color,"#112233")
        XCTAssertEqual(reopened.document.secondaryColor,"#779966")
    }
}
