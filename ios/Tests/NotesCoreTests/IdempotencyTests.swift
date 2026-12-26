import Foundation
import XCTest
@testable import NotesCore

final class IdempotencyTests: XCTestCase {
    func testNoOpMetadataDoesNotRewriteButStillRejectsStaleDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileNotesStore(url: dir.appendingPathComponent("notes.json"))
        var book = NotesBook(store: store)
        try book.reload()
        let note = try book.save(id: nil, title: "Pinned", body: "", initialCollectionID: "pinned")
        let stamp = Date(timeIntervalSince1970: 1_500_000_000)
        try FileManager.default.setAttributes([.modificationDate: stamp], ofItemAtPath: store.url.path)
        let before = try Data(contentsOf: store.url)
        try book.setNoteMetadata(id: note.id, pinned: true)
        XCTAssertEqual(try Data(contentsOf: store.url), before)
        let mtime = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: store.url.path)[.modificationDate] as? Date)
        XCTAssertEqual(mtime.timeIntervalSince1970, stamp.timeIntervalSince1970, accuracy: 1)
        var other = NotesBook(store: store)
        try other.reload()
        _ = try other.save(id: note.id, title: "Newer", body: "")
        let freshBytes = try Data(contentsOf: store.url)
        XCTAssertThrowsError(try book.setNoteMetadata(id: note.id, pinned: true))
        XCTAssertEqual(try Data(contentsOf: store.url), freshBytes)
    }

    func testAttachmentRequiredCreationRecordsViewInInitialCommit() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileNotesStore(url: dir.appendingPathComponent("book.json"))
        var book = NotesBook(store: store)
        try book.reload()
        let tag = try book.createTag(name: "Reading")
        let collection = try book.createCollection(name: "Files", tagIDs: [tag.id], requireAttachment: true)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let note = try book.save(id: nil, title: "A file to add", body: "", now: now, initialCollectionID: collection.id)
        XCTAssertEqual(note.viewedAt, now)
        XCTAssertEqual(note.tags, [tag.id])
        XCTAssertTrue(book.collectionNotes(id: collection.id).isEmpty)
        var reopened = NotesBook(store: store)
        try reopened.reload()
        XCTAssertEqual(reopened.notes, [note])
        try reopened.addAttachment(id: note.id, name: "actual.txt", data: Data("actual".utf8))
        XCTAssertEqual(reopened.collectionNotes(id: collection.id).map(\.id), [note.id])
    }
}
