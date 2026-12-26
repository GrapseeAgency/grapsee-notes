import Foundation
import XCTest
@testable import NotesCore

final class StructuredSearchTests: XCTestCase {
    func testNormalizedLiteralSearchIncludesTagMembershipAndDescriptionsButExcludesArchive() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileNotesStore(url: dir.appendingPathComponent("book.json"))
        var book = NotesBook(store: store)
        try book.reload()
        let label = try book.createTag(name: "Café বাংলা")
        try book.createFolder(name: "Desk", description: "জ্ঞান Cafe\u{301} archive")
        let collection = try book.createCollection(name: "Research", tagIDs: [label.id], description: "Café sources জ্ঞান")
        let active = try book.save(id: nil, title: "A title", body: "plain content", initialCollectionID: "tag:" + label.id)
        let archived = try book.save(id: nil, title: "Café বাংলা", body: "জ্ঞান")
        try book.setNoteMetadata(id: archived.id, archived: true, tags: [label.id])
        let accented = book.searchNotebook(" CAFE\u{301} ")
        XCTAssertEqual(accented.notes.map(\.id), [active.id])
        XCTAssertEqual(accented.tags, [label])
        XCTAssertEqual(accented.folders.map(\.name), ["Desk"])
        XCTAssertEqual(accented.collections.map(\.id), [collection.id])
        XCTAssertEqual(book.searchNotebook("বাংলা").notes.map(\.id), [active.id])
        XCTAssertEqual(book.searchNotebook("জ্ঞান").folders.map(\.name), ["Desk"])
        XCTAssertEqual(book.searchNotebook("জ্ঞান").collections.map(\.id), [collection.id])
        XCTAssertTrue(book.searchNotebook("জ্ঞান").notes.isEmpty)
        XCTAssertTrue(book.searchNotebook("Caf.").notes.isEmpty)
        let blank = book.searchNotebook("  ")
        XCTAssertEqual(blank.notes.map(\.id), [active.id])
        XCTAssertEqual(blank.notes, book.visible(""))
        XCTAssertEqual(blank.folders.count, 7)
        XCTAssertEqual(blank.tags, [label])
        XCTAssertEqual(blank.collections.count, 5)
        XCTAssertEqual(book.collectionNotes(id: "archived").map(\.id), [archived.id])
        XCTAssertEqual(book.searchNotebook("starred").collections.map(\.id), ["favorites"])
    }
}
