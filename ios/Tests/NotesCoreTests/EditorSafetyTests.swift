import Foundation
import XCTest
@testable import NotesCore

final class EditorSafetyTests: XCTestCase {
    func testReloadDoesNotAuthorizeOverwritingStaleDraftOrDeletingNewerNote() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileNotesStore(url: directory.appendingPathComponent("book.json"))
        var editor = NotesBook(store: store)
        try editor.reload()
        let original = try editor.save(id: nil, title: "Original", body: "Draft")
        var other = NotesBook(store: store)
        try other.reload()
        let edited = try other.save(id: original.id, title: "Newer title", body: "Newer text")
        try editor.reload()
        let data = try Data(contentsOf: store.url)
        XCTAssertThrowsError(try editor.save(id: original.id, title: "Stale title", body: "Changed while editing", expectedNote: original))
        XCTAssertThrowsError(try editor.delete(id: original.id, expectedNote: original))
        XCTAssertEqual(try Data(contentsOf: store.url), data)
        let copy = try editor.save(id: nil, title: "Stale title", body: "Saved as separate text", expectedNote: nil)
        XCTAssertNotEqual(copy.id, original.id)
        XCTAssertEqual(editor.notes.first(where: {$0.id == edited.id}), edited)
    }

    func testConfirmedDeletionAcceptsConcurrentRecentViewButNotContentChange() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        let store=FileNotesStore(url:directory.appendingPathComponent("book.json"))
        var editor=NotesBook(store:store)
        try editor.reload()
        let original=try editor.save(id:nil,title:"Read and delete",body:"Actual note")
        let protected=try editor.save(id:nil,title:"Keep",body:"Unrelated")
        var other=NotesBook(store:store);try other.reload()
        try other.markViewed(id:original.id,now:Date(timeIntervalSince1970:2_000_000_000))
        try editor.reload()
        XCTAssertNotEqual(editor.notes.first(where:{$0.id==original.id}),original)
        try editor.deleteEditorNote(original)
        XCTAssertEqual(try store.read(),[protected])
        // Retry the same accepted deletion. No rewrite or duplicate action.
        let before=try Data(contentsOf:store.url)
        try editor.deleteEditorNote(original)
        XCTAssertEqual(try Data(contentsOf:store.url),before)
        try other.reload()
        _=try other.save(id:protected.id,title:"Newer",body:"Changed")
        try editor.reload()
        let latest=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try editor.deleteEditorNote(protected))
        XCTAssertEqual(try Data(contentsOf:store.url),latest)
    }

    func testConfirmedDeletionRejectsStaleWholeNotebookEvenWhenViewMatches() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        let store=FileNotesStore(url:directory.appendingPathComponent("book.json"))
        var first=NotesBook(store:store);try first.reload()
        let original=try first.save(id:nil,title:"First",body:"Original")
        var second=NotesBook(store:store);try second.reload()
        _=try second.save(id:nil,title:"Independent note",body:"Keep")
        let bytes=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try first.deleteEditorNote(original))
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
    }

    func testExistingSymbolicLinkIsNotNotebook() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("real.json")
        var book = NotesBook(store: FileNotesStore(url: target))
        try book.reload()
        _ = try book.save(id: nil, title: "Original", body: "")
        let link = directory.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertThrowsError(try FileNotesStore(url: link).snapshot())
        XCTAssertEqual(try FileNotesStore(url: target).read().count, 1)
    }
}
