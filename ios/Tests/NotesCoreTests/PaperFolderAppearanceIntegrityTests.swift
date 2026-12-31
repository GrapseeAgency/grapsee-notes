import Foundation
import XCTest
@testable import NotesCore
final class PaperFolderAppearanceIntegrityTests:XCTestCase {
    func testAppearanceOnlyPreservesExactHistoricalRecordAndExplicitAbsence()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        _=try book.save(id:nil,title:"Keep",body:"বাংলা",folderId:"personal",assignFolder:true)
        var raw=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as? [String:Any])
        var folders=try XCTUnwrap(raw["folders"] as? [[String:Any]])
        folders[0]["name"]=" Personal ";folders[0]["description"]="Cafe\u{301} ";folders[0]["pinned"]=false
        raw["folders"]=folders;try JSONSerialization.data(withJSONObject:raw).write(to:store.url)
        try book.reload()
        let previous=book.notes,original=book.folders[0]
        try book.updateFolderAppearance(expected:original,color:2,icon:3,cover:-1,paperIllustration:-1,customCover:nil)
        let actual=book.folders[0]
        XCTAssertEqual(actual,original.withAppearance(color:2,icon:3,cover:-1,paperIllustration:-1,customCover:nil))
        XCTAssertEqual(book.notes,previous);XCTAssertEqual(try store.snapshot().folders[0],actual)
        let persisted=try XCTUnwrap((JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as? [String:Any])?["folders"] as? [[String:Any]])[0]
        XCTAssertEqual(persisted["name"] as? String," Personal ")
        XCTAssertEqual(Array((persisted["description"] as! String).utf16),Array("Cafe\u{301} ".utf16))
        XCTAssertEqual(persisted["pinned"] as? Bool,false)
        XCTAssertEqual(persisted["paperIllustration"] as? Int,-1)
        let bytes=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try book.updateFolderAppearance(expected:original,color:0,icon:0,cover:-1,paperIllustration:nil,customCover:nil))
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        try book.updateFolderAppearance(expected:actual,color:0,icon:0,cover:-1,paperIllustration:nil,customCover:nil)
        XCTAssertNil(book.folders[0].paperIllustration);XCTAssertEqual(book.folders[0].name," Personal ");XCTAssertEqual(book.notes,previous)
    }

    func testTypedCompleteFolderArtworkPortableAndVersionProtected()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        _=try book.save(id:nil,title:"Keep",body:"Text",folderId:"personal",assignFolder:true)
        let previous=book.notes
        let png=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg==")!
        let cover=NoteCoverImage(data:png,width:2,height:3),digest=paperAssetSHA256(png)
        try book.updateFolderAppearance(expected:book.folders[0],color:0,icon:0,cover:-1,paperIllustration:nil,customCover:cover,
            catalogArtworkID:"fixture:folder",catalogArtworkSHA256:digest)
        let typed=book.folders[0];XCTAssertTrue(typed.hasCatalogArtwork)
        XCTAssertEqual(typed.catalogArtworkID,"fixture:folder");XCTAssertEqual(typed.customCover?.data,png)
        XCTAssertEqual(try store.snapshot().folders[0],typed)
        let exported=dir.appendingPathComponent("portable.json")
        try Data(contentsOf:store.url).write(to:exported)
        XCTAssertEqual(try FileNotesStore(url:exported).snapshot().folders[0],typed)
        try book.updateFolderAppearance(expected:typed,color:2,icon:0,cover:-1,paperIllustration:nil,customCover:cover)
        let changed=book.folders[0];XCTAssertEqual(changed.catalogArtworkID,typed.catalogArtworkID)
        let bytes=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try book.updateFolderAppearance(expected:changed,color:0,icon:0,cover:-1,paperIllustration:nil,customCover:cover,
            catalogArtworkID:"fixture:folder",catalogArtworkSHA256:String(repeating:"0",count:64)))
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        var raw=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        XCTAssertEqual(raw["version"] as? Int,11);raw["version"]=10
        let downgraded=try JSONSerialization.data(withJSONObject:raw);try downgraded.write(to:store.url)
        XCTAssertThrowsError(try store.snapshot());XCTAssertEqual(try Data(contentsOf:store.url),downgraded)
        try bytes.write(to:store.url)
        try book.updateFolderAppearance(expected:changed,color:2,icon:0,cover:-1,paperIllustration:nil,customCover:cover,catalogArtworkID:nil,catalogArtworkSHA256:nil)
        XCTAssertFalse(book.folders[0].hasCatalogArtwork);XCTAssertEqual(book.folders[0].customCover?.data,png)
        XCTAssertEqual(book.notes,previous)
        let photo=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as? [String:Any]);XCTAssertEqual(photo["version"] as? Int,7)
    }
}
