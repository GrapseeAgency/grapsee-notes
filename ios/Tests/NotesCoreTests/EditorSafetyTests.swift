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
