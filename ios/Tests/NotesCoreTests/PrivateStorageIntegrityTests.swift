import Foundation
import XCTest
@testable import NotesCore

final class PrivateStorageIntegrityTests: XCTestCase {
    private var directory: URL!
    override func setUpWithError() throws {
        directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws {try FileManager.default.removeItem(at:directory)}

    private func duplicateVersion(_ url:URL,escaped:Bool=false)throws->Data {
        let old=try Data(contentsOf:url)
        let value=try XCTUnwrap(JSONSerialization.jsonObject(with:old) as? [String:Any])
        let version=try XCTUnwrap(value["version"] as? Int)
        XCTAssertEqual(old.first,123)
        // Both spellings refer to exactly the same JSON key, including the
        // same version. A duplicate must be refused independent of precedence.
        let prefix=escaped ? "{\"vers\\u0069on\":\(version)," : "{\"version\":\(version),"
        let bytes=Data(prefix.utf8)+old.dropFirst()
        try bytes.write(to:url)
        return bytes
    }

    func testNotebookDuplicateKeysNeverAuthorizeReplacingActualSavedBytes()throws {
        let url=directory.appendingPathComponent("book.json")
        let store=FileNotesStore(url:url)
        var book=NotesBook(store:store);try book.reload()
        let note=try book.save(id:nil,title:"Keep",body:"বাংলা 🪴")
        let raw=try duplicateVersion(url,escaped:true)
        XCTAssertThrowsError(try store.snapshot())
        XCTAssertThrowsError(try book.save(id:note.id,title:"Changed",body:"Destroyed duplicate"))
        XCTAssertEqual(try Data(contentsOf:url),raw)
    }

    func testExplicitDraftAndMediaDuplicateKeysAreNotRecoverableRecords()throws {
        let du=directory.appendingPathComponent("draft.json")
        let mu=directory.appendingPathComponent("media.json")
        let drafts=EditorDraftStore(url:du),media=EditorMediaCheckpointStore(url:mu)
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.title="Keep";draft.body="Original"
        try drafts.save(draft,expected:nil)
        let actual=EditorMediaCheckpoint(kind:.file,draft:draft,previousSavedDraft:draft)
        try media.save(actual,expected:nil)
        let db=try duplicateVersion(du),mb=try duplicateVersion(mu,escaped:true)
        XCTAssertThrowsError(try drafts.read())
        XCTAssertThrowsError(try media.read())
        var changed=draft;changed.body="Different"
        XCTAssertThrowsError(try drafts.save(changed,expected:draft))
        XCTAssertThrowsError(try media.discard(expected:actual))
        XCTAssertEqual(try Data(contentsOf:du),db)
        XCTAssertEqual(try Data(contentsOf:mu),mb)
    }

    func testTemplateAndReminderDuplicateKeysNeverAuthorizeMutation()throws {
        let tu=directory.appendingPathComponent("templates.json")
        let ru=directory.appendingPathComponent("reminders.json")
        let templates=PaperTemplateStore(url:tu)
        let template=try XCTUnwrap(templates.builtIns.first)
        let before=try templates.setFavorite(expected:templates.snapshot(),id:template.id,favorite:true)
        let now=Date(timeIntervalSince1970:1_800_000_000)
        let reminders=PaperReminderStore(url:ru,now:{now})
        let owner=UUID()
        _=try reminders.stage(draftID:owner,dueAt:now.addingTimeInterval(60))
        let tb=try duplicateVersion(tu),rb=try duplicateVersion(ru,escaped:true)
        XCTAssertThrowsError(try templates.snapshot())
        XCTAssertThrowsError(try templates.setFavorite(expected:before,id:template.id,favorite:false))
        XCTAssertThrowsError(try reminders.list())
        XCTAssertThrowsError(try reminders.cancelDraft(draftID:owner))
        XCTAssertEqual(try Data(contentsOf:tu),tb)
        XCTAssertEqual(try Data(contentsOf:ru),rb)
    }

    func testHistoricValidUnicodeAndEscapedNullStillRoundtripExactly()throws {
        let url=directory.appendingPathComponent("legacy.json")
        struct Legacy:Codable {let version:Int;let notes:[Note]}
        let title="Cafe\u{301} 🐿"
        let body="Quote: \" slash / backslash \\ new line\n বাংলা \u{0000}"
        let note=Note(id:UUID(),title:title,body:body,updatedAt:Date(timeIntervalSince1970:12))
        try JSONEncoder().encode(Legacy(version:1,notes:[note])).write(to:url)
        let store=FileNotesStore(url:url)
        var book=NotesBook(store:store);try book.reload()
        XCTAssertEqual(book.notes,[note])
        try book.createFolder(name:"Research")
        let restored=try store.read()
        XCTAssertEqual(restored,[note])
        XCTAssertEqual(Array(restored[0].title.utf16),Array(title.utf16))
        XCTAssertEqual(Array(restored[0].body.utf16),Array(body.utf16))
    }

    func testMalformedJSONAndNonRegularEntriesLeaveExactBytesUntouched()throws{
        let url=directory.appendingPathComponent("book.json"),store=FileNotesStore(url:url)
        let valid=Data(#"{"version":1,"notes":[]}"#.utf8)
        let invalid:[Data]=[
            valid+Data([0])+Data(#"{"hidden":"Text"}"#.utf8),
            Data(#"{"version":1,"notes":[],"extra":{"key":1,"k\u0065y":2}}"#.utf8),
            Data(#"{"version":1,"notes":[],"extra":[1,]}"#.utf8),
            Data(#"{"version":1,"notes":[],"extra":"\uD800"}"#.utf8),
            Data(#"{"version":1,"notes":[],"extra":"#.utf8)+Data([0xc3,0x28,34,125]),
            Data((#"{"version":1,"notes":[],"extra":"#+String(repeating:"[",count:80)+"0"+String(repeating:"]",count:80)+"}").utf8)
        ]
        for raw in invalid{
            try raw.write(to:url)
            XCTAssertThrowsError(try store.snapshot())
            var book=NotesBook(store:store)
            XCTAssertThrowsError(try book.reload())
            XCTAssertThrowsError(try book.save(id:nil,title:"No overwrite",body:"No"))
            XCTAssertEqual(try Data(contentsOf:url),raw)
        }
        try FileManager.default.removeItem(at:url)
        XCTAssertTrue(try store.snapshot().notes.isEmpty)
        let absent=directory.appendingPathComponent("absent")
        try FileManager.default.createSymbolicLink(at:url,withDestinationURL:absent)
        XCTAssertThrowsError(try store.snapshot())
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath:url.path),absent.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath:absent.path))
        try FileManager.default.removeItem(at:url)
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:false)
        XCTAssertThrowsError(try store.snapshot())
        XCTAssertTrue(try url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory==true)
    }

    func testLargeLegitimateNotebookPreservesExactUnicodeWithoutAnArbitraryNewLimit()throws{
        let url=directory.appendingPathComponent("large.json"),store=FileNotesStore(url:url)
        var book=NotesBook(store:store);try book.reload()
        let body=String(repeating:"Synthetic বাংলা 🪴\n",count:35_000)
        let clock=ProcessInfo.processInfo.systemUptime
        let note=try book.save(id:nil,title:"Large real local document",body:body)
        let writeTime=ProcessInfo.processInfo.systemUptime-clock
        let raw=try Data(contentsOf:url)
        XCTAssertGreaterThan(raw.count,500_000)
        let startRead=ProcessInfo.processInfo.systemUptime
        let next=try store.snapshot()
        let readTime=ProcessInfo.processInfo.systemUptime-startRead
        XCTAssertEqual(next.notes,[note]);XCTAssertEqual(Array(next.notes[0].body.utf16),Array(body.utf16))
        XCTAssertEqual(try Data(contentsOf:url),raw)
        print("PRIVATE_STORAGE_LARGE_TEST bytes=\(raw.count) writeSeconds=\(writeTime) readSeconds=\(readTime)")
    }
}
