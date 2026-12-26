import Foundation
import XCTest
@testable import NotesCore

final class CustomCoverTests:XCTestCase {
    // Two tiny real PNG rasters, generated with valid IHDR/IDAT/IEND and CRCs.
    private let red=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4IKLxH4QBE0sEV4QcGWEAAAAASUVORK5CYII=")!
    private let green=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGPg2lLxH4QBEUMEa4rEBpEAAAAASUVORK5CYII=")!
    private var original:NoteCoverImage{NoteCoverImage(data:red,width:2,height:1)}
    private var replacement:NoteCoverImage{NoteCoverImage(data:green,width:2,height:1)}

    func testActualCoverIntegrityBoundsAndNoBlankNotePermission() throws {
        XCTAssertTrue(original.isValid);XCTAssertTrue(replacement.isValid)
        XCTAssertFalse(NoteCoverImage(data:red,width:1,height:2).isValid)
        XCTAssertFalse(NoteCoverImage(data:red,width:1025,height:1).isValid)
        XCTAssertFalse(NoteCoverImage(data:red,width:2,height:1,mimeType:"image/jpeg").isValid)
        XCTAssertFalse(NoteCoverImage(data:Data(red.dropLast()),width:2,height:1).isValid)
        var changed=red;changed[45] ^= 1
        XCTAssertFalse(NoteCoverImage(data:changed,width:2,height:1).isValid)
        XCTAssertFalse(NoteCoverImage(data:Data(repeating:0,count:NoteCoverImage.maximumBytes+1),width:2,height:1).isValid)
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        XCTAssertTrue(draft.setCustomCover(original))
        XCTAssertFalse(draft.validContent) // cover is decorative, not an attachment or note body
        XCTAssertTrue(draft.attachments.isEmpty)
        XCTAssertTrue(draft.validStructure)
        XCTAssertFalse(draft.setCustomCover(NoteCoverImage(data:changed,width:2,height:1)))
        XCTAssertEqual(draft.customCover,original)
    }

    func testCoverSelectionUndoRedoAndExplicitPresetReset() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.title="Note";XCTAssertTrue(draft.selectArtwork(19))
        let initial=draft
        var history=EditorHistory(draft)
        // Merely obtaining a candidate from an external picker does not mutate
        // the draft; only the explicit apply call creates an undo step.
        let candidate=original
        XCTAssertEqual(history.current,initial)
        XCTAssertTrue(draft.setCustomCover(candidate))
        XCTAssertNil(draft.artworkIndex);XCTAssertEqual(draft.customCover,candidate)
        history.replace(draft);history.undo();XCTAssertEqual(history.current,initial)
        history.redo();XCTAssertEqual(history.current.customCover,candidate)
        draft=history.current
        XCTAssertTrue(draft.selectArtwork(nil));XCTAssertNil(draft.customCover);XCTAssertNil(draft.artworkIndex)
        history.replace(draft);history.undo();XCTAssertEqual(history.current.customCover,candidate)
        XCTAssertFalse(draft.selectArtwork(20))
    }

    func testPrivateCoverDurableDraftHandoffSaveCopyConflictAndDeletion() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let handoffs=EditorMediaCheckpointStore(url:dir.appendingPathComponent("handoff.json"))
        var book=NotesBook(store:file);try book.reload()
        var draft=try book.makeEditorDraft(note:nil,folderId:nil,initialCollectionID:nil,kind:.note)
        draft.title="Private cover";draft.body="Actual body";draft.attachments=[NoteAttachment(name:"ordinary.txt",data:Data("attachment".utf8))]
        draft.themeIndex=14;XCTAssertTrue(draft.setCustomCover(original))
        try drafts.save(draft,expected:nil)
        XCTAssertEqual(try drafts.read(),draft)
        let checkpoint=EditorMediaCheckpoint(kind:.cover,draft:draft,previousSavedDraft:draft)
        try handoffs.save(checkpoint,expected:nil)
        XCTAssertEqual(try handoffs.read(),checkpoint)
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(saved.customCover,original);XCTAssertNil(saved.artworkIndex)
        XCTAssertEqual(saved.attachments.count,1);XCTAssertEqual(saved.themeIndex,14)
        let bytes=try Data(contentsOf:file.url)
        XCTAssertEqual(try book.saveEditorDraft(draft).id,saved.id)
        XCTAssertEqual(try Data(contentsOf:file.url),bytes)
        var reopened=NotesBook(store:file);try reopened.reload()
        let originalEdit=try reopened.makeEditorDraft(note:reopened.notes[0],folderId:nil,initialCollectionID:nil,kind:.note)
        var assigned=originalEdit
        XCTAssertTrue(assigned.setCustomCover(replacement))
        let updated=try reopened.saveEditorDraft(assigned)
        XCTAssertEqual(updated.customCover,replacement)
        var stale=originalEdit;stale.title="Stale text"
        XCTAssertThrowsError(try reopened.saveEditorDraft(stale))
        XCTAssertEqual(try file.read().first?.customCover,replacement)
        // The explicit recovery copy/new-note route uses a new identity while
        // copying only selected local metadata, not external file references.
        var copy=EditorDraft(note:nil,folderId:saved.folderId,kind:saved.kind)
        copy.title=saved.title;copy.body=saved.body;copy.customCover=saved.customCover
        let duplicate=try reopened.saveEditorDraft(copy)
        XCTAssertNotEqual(duplicate.id,saved.id);XCTAssertEqual(duplicate.customCover,original)
        try reopened.delete(id:duplicate.id,expectedNote:duplicate)
        XCTAssertFalse(try file.read().contains{$0.id==duplicate.id})
        XCTAssertEqual(try file.read().first?.customCover,replacement)
        try handoffs.discard(expected:checkpoint);try drafts.discard(expected:draft)
        XCTAssertNil(try handoffs.read());XCTAssertNil(try drafts.read())
    }

    func testEightRealRecentRecordsExcludeArchived() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        var book=NotesBook(store:FileNotesStore(url:dir.appendingPathComponent("book.json")));try book.reload()
        for index in 0..<12 {
            var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
            draft.title="Real note \(index)";draft.archived=index==11 || index==9
            if index==10{XCTAssertTrue(draft.setCustomCover(original))}
            _=try book.saveEditorDraft(draft,now:Date(timeIntervalSince1970:Double(index)))
        }
        let recent=book.recentHomeNotes()
        XCTAssertEqual(recent.count,8)
        XCTAssertEqual(recent.map(\.title),["Real note 10","Real note 8","Real note 7","Real note 6","Real note 5","Real note 4","Real note 3","Real note 2"])
        XCTAssertEqual(recent.first?.customCover,original)
    }
}
