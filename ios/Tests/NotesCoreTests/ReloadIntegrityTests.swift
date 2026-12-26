import Foundation
import XCTest
@testable import NotesCore

final class ReloadIntegrityTests: XCTestCase {
    func testLegacyWhitespaceNamesDoNotPermitDuplicateTagOrCollection() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileNotesStore(url: dir.appendingPathComponent("book.json"))
        let json = """
        {"version":3,"notes":[],"folders":[{"id":"folder1","name":" Research ","art":0}],"tags":[{"id":"tag1","name":"  Café  "}],"collections":[{"id":"custom","name":" Desk ","tagIDs":["tag1"],"matchAll":true,"requireAttachment":true,"description":"Keep rules"}],"recentSearches":[" alpha "]}
        """
        let bytes = Data(json.utf8)
        try bytes.write(to: store.url)
        var book = NotesBook(store: store)
        try book.reload()
        XCTAssertThrowsError(try book.createFolder(name: "research"))
        XCTAssertThrowsError(try book.createTag(name: "CAFE\u{301}"))
        XCTAssertThrowsError(try book.createCollection(name: "desk"))
        XCTAssertTrue(book.isReadable)
        XCTAssertEqual(try Data(contentsOf: store.url), bytes)
        // Rename-only callers must not silently reset an existing rule or description.
        try book.updateCollection(id: "custom", name: "New desk", tagIDs: ["tag1"])
        try book.rememberSearch("alpha")
        var reopened = NotesBook(store: store)
        try reopened.reload()
        let collection = try XCTUnwrap(reopened.collections.first)
        XCTAssertTrue(collection.matchAll)
        XCTAssertTrue(collection.requireAttachment)
        XCTAssertEqual(collection.description, "Keep rules")
        XCTAssertEqual(collection.name, "New desk")
        XCTAssertEqual(reopened.recentSearches, ["alpha"])
    }

    func testReloadPrunesOnlyMissingRouteSuffixAndPreservesSelectedRoot() {
        var nav = NotesNavigationState(root: .folders, activeFolder: "missing")
        nav.push(.expanded(.search))
        nav.push(.folder("real"))
        let deletedNote = UUID()
        nav.push(.expanded(.detail(deletedNote)))
        nav.reconcile(notes: [], folders: [NoteFolder(id: "real", name: "Real", art: 1)], tags: [], collections: [])
        XCTAssertEqual(nav.root, .folders)
        XCTAssertNil(nav.activeFolder)
        XCTAssertEqual(nav.path, [.expanded(.search), .folder("real")])
        nav.back()
        XCTAssertEqual(nav.path, [.expanded(.search)])
        nav.select(.more)
        nav.push(.expanded(.collection("tag:gone")))
        nav.push(.expanded(.favorites))
        nav.reconcile(notes: [], folders: [], tags: [], collections: [])
        XCTAssertEqual(nav.root, .more)
        XCTAssertTrue(nav.path.isEmpty)
        nav.push(.expanded(.collection("archived")))
        nav.reconcile(notes: [], folders: [], tags: [], collections: [])
        XCTAssertEqual(nav.path, [.expanded(.collection("archived"))])
    }

    func testPinnedOriginAndTagColorPersistAcrossOrdinaryEditorSave() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileNotesStore(url: dir.appendingPathComponent("book.json"))
        var book = NotesBook(store: store)
        try book.reload()
        let tag = try book.createTag(name: "Blue", color: 2)
        let note = try book.save(id: nil, title: "Pinned", body: "Body", initialCollectionID: "pinned")
        try book.setNoteMetadata(id: note.id, tags: [tag.id])
        let previous = try XCTUnwrap(book.notes.first)
        _ = try book.save(id: note.id, title: "Renamed", body: "Body", expectedNote: previous)
        var reopened = NotesBook(store: store)
        try reopened.reload()
        let result = try XCTUnwrap(reopened.notes.first)
        XCTAssertTrue(result.pinned)
        XCTAssertFalse(result.favorite)
        XCTAssertEqual(result.tags, [tag.id])
        XCTAssertEqual(reopened.tags.first?.color, 2)
    }
}
