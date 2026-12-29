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

    func testNewDrawingKeepsActualFolderAndExistingDrawingsIgnoreNewDestination()throws{
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        let store=FileNotesStore(url:directory.appendingPathComponent("notes.json"))
        var book=NotesBook(store:store);try book.reload()
        let folder=try book.createFolder(name:"Drawing shelf",parentId:"work")
        var engine=DrawingEngine(document:DrawingDocument(width:128,height:128))
        XCTAssertTrue(engine.begin(DrawingPoint(x:0.2,y:0.2)))
        engine.append(DrawingPoint(x:0.7,y:0.7));XCTAssertTrue(engine.end())
        let document=engine.document
        let draft=try makeDrawingNoteDraft(document:document,original:nil,newFolderID:folder.id)
        XCTAssertEqual(draft.folderId,folder.id)
        let saved=try book.saveDrawingEditorDraft(draft)
        XCTAssertEqual(saved.folderId,folder.id)
        XCTAssertEqual(saved.attachments.first?.sourceKind,.drawing)
        XCTAssertEqual(try decodeDrawingNoteAttachment(XCTUnwrap(saved.attachments.first)),document)
        var reopened=NotesBook(store:store);try reopened.reload()
        let actual=try XCTUnwrap(reopened.notes.first{$0.id==saved.id})
        XCTAssertEqual(actual.folderId,folder.id)
        XCTAssertEqual(try decodeDrawingNoteAttachment(XCTUnwrap(actual.attachments.first)),document)

        var renamed=document;renamed.title="Existing drawing edited"
        let existing=try reopened.saveDrawingEditorDraft(makeDrawingNoteDraft(document:renamed,original:actual,newFolderID:"personal"))
        XCTAssertEqual(existing.folderId,folder.id)
        XCTAssertEqual(existing.attachments.first?.addedAt,actual.attachments.first?.addedAt)
        XCTAssertEqual(existing.attachments.first?.sourceKind,actual.attachments.first?.sourceKind)

        let global=DrawingDocument()
        let unfiled=try reopened.saveDrawingEditorDraft(makeDrawingNoteDraft(document:global,original:nil))
        XCTAssertNil(unfiled.folderId)
        let stillUnfiled=try reopened.saveDrawingEditorDraft(makeDrawingNoteDraft(document:global,original:unfiled,newFolderID:folder.id))
        XCTAssertNil(stillUnfiled.folderId,"Editing an existing unfiled drawing must not inherit a different caller folder")
        XCTAssertEqual(reopened.notes.count,2)
    }

    func testMissingNewDrawingDestinationFailsClosedAndPreservesUnsavedSource()throws{
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        let store=FileNotesStore(url:directory.appendingPathComponent("notes.json"))
        var book=NotesBook(store:store);try book.reload()
        let chosen=try book.createFolder(name:"Removed before drawing save")
        var engine=DrawingEngine(document:DrawingDocument(width:128,height:128))
        XCTAssertTrue(engine.begin(DrawingPoint(x:0.15,y:0.3)))
        engine.append(DrawingPoint(x:0.8,y:0.6));XCTAssertTrue(engine.end())
        let unsaved=engine.document
        let draft=try makeDrawingNoteDraft(document:unsaved,original:nil,newFolderID:chosen.id)
        // A separate real writer removes the empty folder before Save. The
        // production editor write reloads this actual snapshot under its CAS.
        var other=NotesBook(store:store);try other.reload();try other.deleteEmptyFolder(id:chosen.id)
        let durable=try Data(contentsOf:store.url)
        try book.reload()
        XCTAssertThrowsError(try book.saveDrawingEditorDraft(draft)){error in
            guard let bridgeError=error as? DrawingNotesBridgeError else{XCTFail("Unexpected save error: \(error)");return}
            guard case .destinationFolderUnavailable=bridgeError else{XCTFail("Expected missing actual destination");return}
        }
        XCTAssertEqual(try Data(contentsOf:store.url),durable)
        XCTAssertTrue(book.notes.isEmpty)
        XCTAssertEqual(engine.document,unsaved)
        XCTAssertEqual(try decodeDrawingNoteAttachment(XCTUnwrap(draft.attachments.first)),unsaved)
        XCTAssertEqual(draft.folderId,chosen.id)
    }
}
