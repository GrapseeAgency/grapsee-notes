import Foundation
import XCTest
@testable import NotesCore

final class MetadataTests: XCTestCase {
    func testV2UpgradeWithActualMetadataCollectionsAndAttachments() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("notes.json")
        let id = UUID()
        let legacy = """
        {"version":2,"folders":[{"id":"personal","name":"Personal","art":0}],"notes":[{"id":"\(id.uuidString)","title":"Draft","body":"Original","updatedAt":0,"folderId":"personal"}]}
        """
        try Data(legacy.utf8).write(to: url)
        var book = NotesBook(store: FileNotesStore(url: url))
        try book.reload()
        XCTAssertFalse(book.notes[0].pinned)
        XCTAssertEqual(book.folders[0].cover, -1)
        try book.createFolder(name: "Research", color: 3, icon: 4, description: "A place for ideas", cover: 2)
        let tag = try book.createTag(name: "Research")
        let collection = try book.createCollection(name: "Research Desk", tagIDs: [tag.id])
        try book.setNoteMetadata(id: id, pinned: true, favorite: true, tags: [tag.id])
        try book.addAttachment(id: id, name: "notes.txt", data: Data("Real attachment".utf8))
        try book.rememberSearch("research")
        try book.rememberSearch("draft")
        let updated = try book.save(id: id, title: "Draft revised", body: "Updated body")
        XCTAssertTrue(updated.pinned)
        XCTAssertEqual(updated.tags, [tag.id])
        XCTAssertEqual(updated.attachments.first?.data, Data("Real attachment".utf8))
        var reopened = NotesBook(store: FileNotesStore(url: url))
        try reopened.reload()
        XCTAssertEqual(reopened.notes, [updated])
        XCTAssertEqual(reopened.folders.last?.description, "A place for ideas")
        XCTAssertEqual(reopened.folders.last?.color, 3)
        XCTAssertEqual(reopened.folders.last?.icon, 4)
        XCTAssertEqual(reopened.folders.last?.cover, 2)
        XCTAssertEqual(reopened.collectionNotes(id: "favorites"), [updated])
        XCTAssertEqual(reopened.collectionNotes(id: collection.id), [updated])
        XCTAssertEqual(reopened.recentSearches, ["draft", "research"])
        try reopened.setNoteMetadata(id: id, archived: true)
        XCTAssertTrue(reopened.visible("").isEmpty)
        XCTAssertEqual(reopened.collectionNotes(id: "archived").map(\.id), [id])
        try reopened.setNoteMetadata(id: id, archived: false)
        XCTAssertEqual(reopened.visible("revised").map(\.id), [id])
        let attachment = try XCTUnwrap(reopened.notes.first?.attachments.first)
        try reopened.removeAttachment(id: id, attachmentID: attachment.id)
        XCTAssertTrue(reopened.notes[0].attachments.isEmpty)
    }

    func testInvalidReferencesAndStaleMetadataWritesFailWithoutReplacingData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("notes.json")
        var book = NotesBook(store: FileNotesStore(url: url))
        try book.reload()
        let note = try book.save(id: nil, title: "Test", body: "")
        var stale = book
        let tag = try book.createTag(name: "Work")
        let bytes = try Data(contentsOf: url)
        XCTAssertThrowsError(try book.setNoteMetadata(id: note.id, tags: ["missing"]))
        XCTAssertThrowsError(try stale.setNoteMetadata(id: note.id, favorite: true))
        XCTAssertThrowsError(try book.createCollection(name: "Broken", tagIDs: ["missing"]))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        try book.setNoteMetadata(id: note.id, tags: [tag.id])
        XCTAssertEqual(book.notes.first?.tags, [tag.id])
    }
}
