import Foundation
import XCTest
@testable import NotesCore

final class NotesTests: XCTestCase {
    private var folder: URL!
    private var file: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appendingPathComponent("notes-v1.json")
    }

    override func tearDownWithError() throws {
        if let folder { try FileManager.default.removeItem(at: folder) }
    }

    private func loaded() throws -> NotesBook {
        var book = NotesBook(store: FileNotesStore(url: file))
        try book.reload()
        return book
    }

    func testFoldersPersistAndCountsFollowAssignment() throws {
        var book = try loaded()
        XCTAssertEqual(book.folders, NoteFolder.starters)
        try book.createFolder(name: "Research")
        let folder = try XCTUnwrap(book.folders.last)
        let note = try book.save(id: nil, title: "Field notes", body: "Synthetic", folderId: folder.id, assignFolder: true)
        XCTAssertEqual(try loaded().notes.filter { $0.folderId == folder.id }, [note])
        _ = try book.save(id: note.id, title: note.title, body: note.body, folderId: "work", assignFolder: true)
        XCTAssertEqual(try loaded().notes.first?.folderId, "work")
        XCTAssertThrowsError(try book.createFolder(name: " research "))
        XCTAssertEqual(try loaded().folders, book.folders)
    }

    func testLegacyNotesArePreservedWhenCreatingFolder() throws {
        let note = Note(id: UUID(), title: "Legacy", body: "Keep", updatedAt: Date(timeIntervalSince1970: 10))
        struct Legacy: Codable { let version: Int; let notes: [Note] }
        try JSONEncoder().encode(Legacy(version: 1, notes: [note])).write(to:file)
        var book = try loaded()
        try book.createFolder(name: "Research")
        XCTAssertEqual(try loaded().notes, [note])
        XCTAssertEqual(try loaded().folders.last?.name, "Research")
    }

    func testFirstOpenDoesNotCreateAFileAndRejectsBlankNote() throws {
        var book = try loaded()
        XCTAssertTrue(book.isReadable)
        XCTAssertTrue(book.visible("").isEmpty)
        XCTAssertThrowsError(try book.save(id: nil, title: " ", body: "\n")) {
            XCTAssertEqual($0 as? NotesError, .emptyNote)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testCreateEditDeleteThroughBookAndReopen() throws {
        var book = try loaded()
        let first = try book.save(id: nil, title: "Market", body: "", now: Date(timeIntervalSince1970: 1))
        let second = try book.save(id: nil, title: "", body: "মেঘ ☁️", now: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(second.displayTitle, "Untitled note")
        XCTAssertEqual(book.visible("").map(\.id), [second.id, first.id])

        var reopened = try loaded()
        let edited = try reopened.save(id: first.id, title: "Market", body: "Milk",
                                       now: Date(timeIntervalSince1970: 3))
        XCTAssertEqual(first.id, edited.id)
        XCTAssertEqual(try loaded().visible(""), [edited, second])
        try reopened.delete(id: first.id)
        XCTAssertEqual(try loaded().visible(""), [second])
        try reopened.delete(id: second.id)
        XCTAssertTrue(try loaded().visible("").isEmpty)
    }

    func testUnicodeSearchReadsTitleAndBodyAfterReopen() throws {
        var book = try loaded()
        let note = try book.save(id: nil, title: "Cafe\u{301}", body: "বসন্তের মেঘ ☁️")
        let reopened = try loaded()
        XCTAssertEqual(reopened.visible("  CAFÉ  "), [note])
        XCTAssertEqual(reopened.visible("বসন্ত"), [note])
        XCTAssertEqual(reopened.visible("☁️"), [note])
        XCTAssertTrue(reopened.visible("বসনত").isEmpty)
    }

    func testUnicodeMatchingKeepsAccentsAndDistinctScriptsAndEmoji() throws {
        var book = try loaded()
        let accented = try book.save(id: nil, title: "Élan", body: "শান্তির মেঘ 🌧️")
        let plain = try book.save(id: nil, title: "Elan", body: "নীল আকাশ ☀️")
        let reopened = try loaded()
        XCTAssertEqual(reopened.visible("élan"), [accented])
        XCTAssertEqual(reopened.visible("ELAN"), [plain])
        XCTAssertEqual(reopened.visible("শান্ত"), [accented])
        XCTAssertEqual(reopened.visible("🌧️"), [accented])
        XCTAssertTrue(reopened.visible("শানত").isEmpty)
        XCTAssertTrue(reopened.visible("🚀").isEmpty)
    }

    func testDuplicateTitleSearchEditsOnlyMatchingIdentityAndKeepsFilter() throws {
        var book = try loaded()
        let first = try book.save(id: nil, title: "Shared title", body: "বসন্তের মেঘ ☁️")
        let other = try book.save(id: nil, title: "Shared title", body: "Keep this version")
        let query = "বসন্ত"
        XCTAssertEqual(book.visible(query).map(\.id), [first.id])
        // Returning without saving must not rewrite the book.
        XCTAssertEqual(try loaded().visible(query).map(\.id), [first.id])
        _ = try book.save(id: first.id, title: first.title, body: "Edited body")
        XCTAssertTrue(book.visible(query).isEmpty)
        let reopened = try loaded()
        XCTAssertEqual(reopened.notes.first(where: { $0.id == other.id }), other)
        XCTAssertEqual(reopened.notes.first(where: { $0.id == first.id })?.body, "Edited body")
    }

    func testCorruptOrUnsupportedFilesNeverGetReplaced() throws {
        for invalid in [
            "not JSON", #"{"version":2,"notes":[]}"#,
            #"{"version":"1","notes":[]}"#, #"{"notes":[]}"#,
        ] {
            let bytes = Data(invalid.utf8)
            try bytes.write(to: file)
            var book = NotesBook(store: FileNotesStore(url: file))
            XCTAssertThrowsError(try book.reload())
            XCTAssertFalse(book.isReadable)
            XCTAssertThrowsError(try book.save(id: nil, title: "Do not write", body: ""))
            XCTAssertThrowsError(try book.delete(id: UUID()))
            XCTAssertEqual(try Data(contentsOf: file), bytes)
        }
    }

    func testExistingBrokenLinkIsNotTreatedAsAFirstLaunch() throws {
        let missing = folder.appendingPathComponent("absent")
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: missing)
        var book = NotesBook(store: FileNotesStore(url: file))
        XCTAssertThrowsError(try book.reload())
        XCTAssertFalse(book.isReadable)
        XCTAssertThrowsError(try book.save(id: nil, title: "Do not replace", body: ""))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: file.path), missing.path)
    }

    func testCorruptionAfterReadRejectsEditAndKeepsDiskBytes() throws {
        var book = try loaded()
        let note = try book.save(id: nil, title: "Before", body: "")
        let corrupt = Data("corrupt".utf8)
        try corrupt.write(to: file)
        XCTAssertThrowsError(try book.save(id: note.id, title: "After", body: ""))
        XCTAssertFalse(book.isReadable)
        XCTAssertEqual(book.notes, [note])
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
    }

    func testStaleSnapshotDoesNotReplaceAnotherCommit() throws {
        var first = try loaded()
        var stale = try loaded()
        let saved = try first.save(id: nil, title: "New disk value", body: "")
        XCTAssertThrowsError(try stale.save(id: nil, title: "Stale write", body: "")) {
            XCTAssertEqual($0 as? NotesError, .changedOnDisk)
        }
        XCTAssertEqual(try loaded().visible(""), [saved])
    }
}
