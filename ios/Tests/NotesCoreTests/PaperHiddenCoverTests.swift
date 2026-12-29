import Foundation
import XCTest
@testable import NotesCore
final class PaperHiddenCoverTests:XCTestCase{
    func testExplicitRemoveTrueHiddenAndAutomaticReset()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"));var book=NotesBook(store:store);try book.reload()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Cover";draft.body="Actual prose";XCTAssertTrue(draft.selectArtwork(3))
        let first=try book.saveEditorDraft(draft)
        func version()throws->Int{try XCTUnwrap((JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as? [String:Any])?["version"] as? Int)}
        XCTAssertEqual(try version(),6);XCTAssertNil(first.hideCover);XCTAssertEqual(first.artworkIndex,3)
        let bytes=try Data(contentsOf:store.url)
        let original=EditorDraft(note:first,folderId:nil,kind:.note);var removed=original
        XCTAssertTrue(removed.removeCover());XCTAssertEqual(removed.hideCover,true);XCTAssertNil(removed.artworkIndex);XCTAssertNil(removed.customCover);XCTAssertNil(removed.paperCoverIndex)
        XCTAssertFalse(removed.sameContent(original));XCTAssertEqual(original.artworkIndex,3);XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"));try drafts.save(removed,expected:nil)
        XCTAssertEqual(try drafts.read(),removed)
        let hidden=try book.saveEditorDraft(removed)
        XCTAssertEqual(hidden.id,first.id);XCTAssertEqual(hidden.body,first.body);XCTAssertEqual(hidden.hideCover,true);XCTAssertNil(hidden.artworkIndex);XCTAssertEqual(try version(),10);XCTAssertEqual(book.revisions.first?.note,first)
        XCTAssertEqual(try book.saveEditorDraft(removed),hidden)
        let hiddenBytes=try Data(contentsOf:store.url);var raw=try XCTUnwrap(JSONSerialization.jsonObject(with:hiddenBytes) as? [String:Any])
        for old in [8,9]{raw["version"]=old;let invalid=try JSONSerialization.data(withJSONObject:raw);try invalid.write(to:store.url,options:.atomic)
            XCTAssertThrowsError(try store.read());XCTAssertEqual(try Data(contentsOf:store.url),invalid)};try hiddenBytes.write(to:store.url,options:.atomic)
        var automatic=EditorDraft(note:hidden,folderId:nil,kind:.note);XCTAssertTrue(automatic.selectArtwork(nil))
        XCTAssertNil(automatic.hideCover);let reset=try book.saveEditorDraft(automatic);XCTAssertNil(reset.hideCover);XCTAssertNil(reset.artworkIndex);XCTAssertEqual(try version(),10);XCTAssertTrue(book.revisions.contains{$0.note.hideCover==true})
    }
    func testRevisionRestoresActuallyRemovedArtworkAndRetainsHiddenRevision()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"));var book=NotesBook(store:store);try book.reload()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Note";draft.body="Text";XCTAssertTrue(draft.selectArtwork(5))
        let original=try book.saveEditorDraft(draft)
        var edit=EditorDraft(note:original,folderId:nil,kind:.note);XCTAssertTrue(edit.removeCover())
        let hidden=try book.saveEditorDraft(edit)
        let prior=try XCTUnwrap(book.revisions.first)
        XCTAssertEqual(prior.note,original);XCTAssertEqual(hidden.hideCover,true)
        try book.restoreRevision(noteId:original.id,revisionId:prior.id,expected:hidden)
        let restored=try XCTUnwrap(book.notes.first);XCTAssertEqual(restored.artworkIndex,5);XCTAssertNil(restored.hideCover)
        XCTAssertEqual(book.revisions.first?.note,hidden)
    }
    func testConflictingFlagsAndEmptyNewDraftRejected()throws{
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);XCTAssertTrue(draft.removeCover());XCTAssertFalse(draft.validContent)
        draft.title="Real note";draft.artworkIndex=2;XCTAssertFalse(draft.validStructure)
        draft.hideCover=false;XCTAssertFalse(draft.validStructure)
    }
}
