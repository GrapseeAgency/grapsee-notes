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
}
