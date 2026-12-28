import XCTest
@testable import NotesCore
final class AdvancedPresetMetadataTests:XCTestCase{
    func testUserTagsFavoritesSearchDuplicateDeleteRoundtrip()throws{
        var e=DrawingEngine();XCTAssertTrue(e.saveAdvancedToolSet("Sketch kit",toolIds:["ink.fine","pencil.graphite"]));let id=e.advancedToolPresetState.toolSets[0].id
        XCTAssertFalse(e.setAdvancedToolPresetTags("unknown",tags:["Ink"]));XCTAssertFalse(e.toggleAdvancedToolPresetFavorite("unknown"))
        XCTAssertTrue(e.setAdvancedToolPresetTags(id,tags:[" Ink ","বাংলা"]));XCTAssertEqual(["Ink","বাংলা"],e.advancedToolPresetTags(id));XCTAssertEqual(Set([id]),e.advancedToolPresetIdsMatchingTag("iNK"));XCTAssertTrue(e.advancedToolPresetIdsMatchingTag("").contains(id))
        let before=e.document;XCTAssertFalse(e.setAdvancedToolPresetTags(id,tags:["INK","ink"]));XCTAssertFalse(e.setAdvancedToolPresetTags(id,tags:[String(repeating:"x",count:49)]));XCTAssertEqual(before,e.document)
        XCTAssertTrue(e.toggleAdvancedToolPresetFavorite(id));XCTAssertTrue(e.isAdvancedToolPresetFavorite(id));XCTAssertEqual(e.document,try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)))
        var imported=DrawingEngine();XCTAssertTrue(imported.importAdvancedToolPresets(try e.exportAdvancedToolPresets()));XCTAssertEqual(e.advancedToolPresetState,imported.advancedToolPresetState)
        XCTAssertTrue(imported.duplicateAdvancedToolPreset(id,name:"Sketch spare"));let copy=imported.advancedToolPresetState.toolSets.last!.id;XCTAssertEqual(imported.advancedToolPresetTags(id),imported.advancedToolPresetTags(copy));XCTAssertFalse(imported.isAdvancedToolPresetFavorite(copy));XCTAssertTrue(imported.deleteAdvancedToolPreset(id));XCTAssertTrue(imported.advancedToolPresetTags(id).isEmpty);XCTAssertFalse(imported.isAdvancedToolPresetFavorite(id));XCTAssertEqual(Set([copy]),imported.advancedToolPresetIdsMatchingTag("ink"))
        let brush="advanced.studio-pencil";XCTAssertTrue(imported.setAdvancedToolPresetTags(brush,tags:["Graphite"]));let was=imported.isAdvancedToolPresetFavorite(brush);XCTAssertTrue(imported.toggleAdvancedToolPresetFavorite(brush));XCTAssertEqual(!was,imported.isAdvancedToolPresetFavorite(brush))
    }
    func testStrictPortableMetadataAndSafeUnion()throws{
        var e=DrawingEngine();XCTAssertTrue(e.saveAdvancedToolSet("Tools",toolIds:["ink.fine"]));let id=e.advancedToolPresetState.toolSets[0].id
        XCTAssertTrue(e.setAdvancedToolPresetTags(id,tags:["Ink"]));let exported=try e.exportAdvancedToolPresets();var other=DrawingEngine();XCTAssertTrue(other.importAdvancedToolPresets(exported));XCTAssertTrue(other.setAdvancedToolPresetTags(id,tags:["Other"]));XCTAssertTrue(other.importAdvancedToolPresets(exported));XCTAssertEqual(["Other","Ink"],other.advancedToolPresetTags(id))
        func malformed(_ field:String,_ value:Any)throws->Data{var root=try XCTUnwrap(JSONSerialization.jsonObject(with:exported) as? [String:Any]);var s=try XCTUnwrap(root["state"] as? [String:Any]);s[field]=value;root["state"]=s;return try JSONSerialization.data(withJSONObject:root)}
        XCTAssertThrowsError(try AdvancedToolPresetCodec.importPack(malformed("tags",[id:[7]])))
        XCTAssertThrowsError(try AdvancedToolPresetCodec.importPack(malformed("tags",[id:["Ink","INK"]])))
        XCTAssertThrowsError(try AdvancedToolPresetCodec.importPack(malformed("favorites",["missing"])))
        let before=other.document;XCTAssertFalse(other.importAdvancedToolPresets(try malformed("tags",["missing":["Ink"]])));XCTAssertEqual(before,other.document)
    }
    func testDeviceLibraryCrossDrawingReopenMergeAndStaleWriterGuard()async throws{
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:directory)}
        let shelf=AdvancedPresetLibraryFiles(directory:directory),other=AdvancedPresetLibraryFiles(directory:directory)
        XCTAssertEqual(AdvancedStudioPresetLibrary.maxBytes,AdvancedPresetLibraryFiles.maximumBytes)
        let initially=try await shelf.read();XCTAssertNil(initially)
        var a=DrawingEngine(),b=DrawingEngine()
        XCTAssertTrue(a.addLayer("Do not transfer this real artwork"))
        XCTAssertTrue(a.saveAdvancedToolSet("Ink duo",toolIds:["ink.fine","pencil.graphite"]))
        let id=try XCTUnwrap(a.advancedToolPresetState.toolSets.first?.id)
        XCTAssertTrue(a.setAdvancedToolPresetTags(id,tags:["Local","বাংলা"]));XCTAssertTrue(a.toggleAdvancedToolPresetFavorite(id))
        let raw=try a.captureAdvancedStudioPresetLibrary().encoded()
        XCTAssertFalse(String(decoding:raw,as:UTF8.self).contains("Do not transfer"))
        let first=try await shelf.replace(with:raw,expecting:nil);XCTAssertEqual(raw,first)
        let reread=try await other.read();XCTAssertEqual(reread,first)
        let restored=try AdvancedStudioPresetLibrary.decode(try XCTUnwrap(reread))
        let artworkBefore=b.document.frames
        XCTAssertTrue(b.installAdvancedStudioPresetLibrary(restored));XCTAssertEqual(b.advancedToolPresetState.toolSets.map(\.id),[id])
        XCTAssertEqual(b.advancedToolPresetTags(id),["Local","বাংলা"]);XCTAssertTrue(b.isAdvancedToolPresetFavorite(id))
        XCTAssertEqual(b.document.frames,artworkBefore);XCTAssertFalse(b.canUndo)
        XCTAssertTrue(b.saveAdvancedToolSet("Second",toolIds:["erase.hard"]))
        let joined=try restored.merging(b.captureAdvancedStudioPresetLibrary()).encoded()
        _=try await other.replace(with:joined,expecting:raw)
        do{_ = try await shelf.replace(with:raw,expecting:raw);XCTFail("Stale replacement overwrote a newer library")}catch AdvancedPresetLibraryFiles.Failure.changed{}
        do{try await shelf.clear(expecting:raw);XCTFail("Stale delete removed a newer library")}catch AdvancedPresetLibraryFiles.Failure.changed{}
        let afterCollision=try await shelf.read();XCTAssertEqual(afterCollision,joined)
        try await shelf.clear(expecting:joined);let cleared=try await other.read();XCTAssertNil(cleared)
        XCTAssertEqual(b.advancedToolPresetState.toolSets.count,2,"Clearing a shared library must not remove a drawing's presets")
    }
    func testDeviceLibraryBoundDoesNotTruncateOrOverwrite()async throws{
        let d=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:d)}
        let s=AdvancedPresetLibraryFiles(directory:d,byteLimit:4),original=Data([1,2,3,4])
        _=try await s.replace(with:original,expecting:nil)
        do{_ = try await s.replace(with:Data([1,2,3,4,5]),expecting:original);XCTFail("Unbounded library was written")}catch AdvancedPresetLibraryFiles.Failure.tooLarge{}
        let remaining=try await s.read();XCTAssertEqual(remaining,original)
        let url=d.appendingPathComponent("five");try Data([0,1,2,3,4]).write(to:url)
        XCTAssertThrowsError(try AdvancedPresetLibraryFiles.boundedRead(url,limit:4))
    }
}
