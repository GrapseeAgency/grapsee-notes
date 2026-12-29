import Foundation
import XCTest
@testable import NotesCore

final class DrawingNotesBridgeTests: XCTestCase {
    func testActualEditableSourceSavedReopenedAndIdempotent() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=FileNotesStore(url:folder.appendingPathComponent("notes.json"))
        var book=NotesBook(store:store);try book.reload()
        let blank=DrawingDocument()
        let draft=try makeDrawingNoteDraft(document:blank,original:nil)
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(saved.id,UUID(uuidString:blank.id))
        XCTAssertEqual(saved.attachments.count,1)
        XCTAssertEqual(saved.attachments[0].sourceKind,.drawing)
        XCTAssertNotNil(saved.attachments[0].addedAt)
        XCTAssertEqual(try decodeDrawingNoteAttachment(saved.attachments[0]),blank)
        let bytes=try Data(contentsOf:store.url)
        XCTAssertEqual(try book.saveEditorDraft(draft),saved)
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        var reopened=NotesBook(store:store);try reopened.reload()
        XCTAssertEqual(try decodeDrawingNoteAttachment(reopened.notes[0].attachments[0]),blank)
    }

    func testActualDrawingUpdatePreservesOtherNoteContentsAndRejectsChangedOriginal() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=FileNotesStore(url:folder.appendingPathComponent("notes.json"))
        var book=NotesBook(store:store);try book.reload()
        let blank=DrawingDocument()
        let first=try book.saveEditorDraft(makeDrawingNoteDraft(document:blank,original:nil))
        try book.addAttachment(id:first.id,name:"Reference.txt",data:Data("Keep".utf8))
        try book.setNoteMetadata(id:first.id,pinned:true,favorite:true)
        _=try book.save(id:first.id,title:"Existing note title",body:"Actual private writing",folderId:"personal",assignFolder:true)
        let original=try XCTUnwrap(book.notes.first(where:{$0.id==first.id}))
        var renamed=blank;renamed.title="Updated drawing"
        let draft=try makeDrawingNoteDraft(document:renamed,original:original)
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(saved.id,original.id)
        XCTAssertEqual(saved.title,"Existing note title")
        XCTAssertEqual(saved.attachments[0].name,"Updated drawing.gdraw")
        XCTAssertEqual(saved.body,original.body)
        XCTAssertEqual(saved.folderId,original.folderId)
        XCTAssertTrue(saved.pinned && saved.favorite)
        XCTAssertEqual(saved.attachments.count,2)
        XCTAssertEqual(saved.attachments[1],original.attachments[1])
        XCTAssertEqual(saved.attachments[0].addedAt,original.attachments[0].addedAt)
        XCTAssertEqual(saved.attachments[0].sourceKind,original.attachments[0].sourceKind)
        XCTAssertEqual(try decodeDrawingNoteAttachment(saved.attachments[0]),renamed)
        var unrelated=original;unrelated.attachments.removeFirst()
        XCTAssertThrowsError(try makeDrawingNoteDraft(document:renamed,original:unrelated))
        var wrong=saved.attachments[0];wrong.id=UUID().uuidString
        XCTAssertThrowsError(try decodeDrawingNoteAttachment(wrong))
        XCTAssertNil(try decodeDrawingNoteAttachment(saved.attachments[1]))
        try book.setNoteMetadata(id:saved.id,favorite:false)
        let durable=try Data(contentsOf:store.url)
        var newer=renamed;newer.title="Stale drawing update"
        XCTAssertThrowsError(try book.saveEditorDraft(makeDrawingNoteDraft(document:newer,original:saved)))
        XCTAssertEqual(try Data(contentsOf:store.url),durable)
    }
    func testStandaloneDrawingRenameMirrorsOnlyAnUntouchedNoteTitle() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        var book=NotesBook(store:FileNotesStore(url:folder.appendingPathComponent("notes.json")))
        try book.reload()
        let doc=DrawingDocument()
        let original=try book.saveEditorDraft(makeDrawingNoteDraft(document:doc,original:nil))
        var renamed=doc;renamed.title="Illustration Study"
        let saved=try book.saveEditorDraft(makeDrawingNoteDraft(document:renamed,original:original))
        XCTAssertEqual(saved.id,original.id)
        XCTAssertEqual(saved.title,"Illustration Study")
        XCTAssertEqual(saved.attachments[0].name,"Illustration Study.gdraw")
        XCTAssertEqual(try decodeDrawingNoteAttachment(saved.attachments[0]),renamed)
    }
}
