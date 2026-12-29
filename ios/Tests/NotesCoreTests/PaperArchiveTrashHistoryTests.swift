import Foundation
import XCTest
@testable import NotesCore

final class PaperArchiveTrashHistoryTests:XCTestCase {
    private func version(_ url:URL)throws->Int{try XCTUnwrap((JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])?["version"] as? Int)}
    func testActualArchiveOnlyOnTransitionLegacyUnknownRemainsNil()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:file);try book.reload()
        let original=try book.save(id:nil,title:"Keep",body:"Text")
        XCTAssertEqual(try version(file.url),6);XCTAssertNil(original.archivedAt)
        try book.setNoteMetadata(id:original.id,archived:true)
        let archived=try XCTUnwrap(book.notes.first)
        XCTAssertNotNil(archived.archivedAt);XCTAssertEqual(try version(file.url),10);XCTAssertTrue(book.revisions.isEmpty)
        try book.setNoteMetadata(id:original.id,archived:true);XCTAssertEqual(book.notes,[archived])
        try book.restoreArchived(expected:[archived]);XCTAssertFalse(book.notes[0].archived);XCTAssertNil(book.notes[0].archivedAt)
        XCTAssertEqual(try version(file.url),6)
        var root=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:file.url)) as? [String:Any])
        var rows=try XCTUnwrap(root["notes"] as? [[String:Any]]);rows[0]["archived"]=true;root["notes"]=rows
        let raw=try JSONSerialization.data(withJSONObject:root);try raw.write(to:file.url,options:.atomic)
        var old=NotesBook(store:file);try old.reload()
        XCTAssertTrue(old.notes[0].archived);XCTAssertNil(old.notes[0].archivedAt);XCTAssertEqual(try Data(contentsOf:file.url),raw)
        try old.setNoteMetadata(id:original.id,archived:true);XCTAssertNil(old.notes[0].archivedAt)
    }
    func testTrashFullIdentityHistoryAndNoAutomaticPurge()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:file);try book.reload()
        let a=NoteAttachment(name:"Actual file",data:Data([1]),addedAt:Date(),sourceKind:.file)
        var d=EditorDraft(note:nil,folderId:nil,kind:.note);d.title="Keep";d.body="First";d.attachments=[a]
        let original=try book.saveEditorDraft(d)
        let replacement=NoteAttachment(name:"New file",data:Data([2]),addedAt:Date(),sourceKind:.file)
        var edit=EditorDraft(note:original,folderId:nil,kind:.note);edit.attachments=[replacement]
        let latest=try book.saveEditorDraft(edit)
        let revision=try XCTUnwrap(book.revisions.first);XCTAssertEqual(revision.note,original)
        try book.moveToTrash(id:latest.id,expectedNote:latest)
        XCTAssertTrue(book.notes.isEmpty);XCTAssertEqual(book.deletedNotes.first?.note,latest)
        XCTAssertEqual(book.revisions,[revision]);XCTAssertEqual(try version(file.url),10)
        var reopened=NotesBook(store:file);try reopened.reload()
        let deleted=try XCTUnwrap(reopened.deletedNotes.first)
        XCTAssertTrue(deleted.eligibleForPermanentDelete(now:deleted.deletedAt.addingTimeInterval(31*86400)))
        XCTAssertEqual(reopened.deletedNotes,[deleted]);XCTAssertEqual(reopened.revisions,[revision])
        try reopened.restoreDeleted(id:latest.id);XCTAssertEqual(reopened.notes,[latest]);XCTAssertTrue(reopened.deletedNotes.isEmpty)
        try reopened.moveToTrash(id:latest.id);let again=try XCTUnwrap(reopened.deletedNotes.first)
        try reopened.permanentlyDelete(id:latest.id,expected:again)
        XCTAssertTrue(reopened.notes.isEmpty && reopened.deletedNotes.isEmpty && reopened.revisions.isEmpty)
        XCTAssertEqual(try version(file.url),6)
    }
    func testMissingOriginalReferencesRequireExplicitRemapAndNoPartialRestore()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:file);try book.reload()
        let folder=try book.createFolder(name:"Removable folder"),tag=try book.createTag(name:"Old tag")
        let first=try book.save(id:nil,title:"First",body:"Keep",folderId:folder.id,assignFolder:true)
        try book.setNoteMetadata(id:first.id,tags:[tag.id]);let tagged=try XCTUnwrap(book.notes.first)
        let second=try book.save(id:nil,title:"Second",body:"Other")
        try book.moveToTrashBatch(expected:[tagged,second])
        try book.deleteEmptyFolder(id:folder.id);try book.deleteTag(id:tag.id)
        let raw=try Data(contentsOf:file.url),all=book.deletedNotes
        XCTAssertThrowsError(try book.restoreAllDeleted(expected:all))
        XCTAssertThrowsError(try book.restoreDeleted(id:first.id))
        XCTAssertEqual(try Data(contentsOf:file.url),raw)
        try book.restoreDeleted(id:first.id,remap:true,folderId:nil,tagIDs:[])
        var want=tagged;want.folderId=nil;want.tags=[]
        XCTAssertEqual(book.notes,[want]);XCTAssertEqual(book.deletedNotes.map(\.note),[second])
        XCTAssertThrowsError(try book.permanentlyDeleteAll(expected:all))
        try book.restoreDeletedBatch(expected:book.deletedNotes)
        XCTAssertEqual(book.notes.map(\.id),[first.id,second.id])
        XCTAssertTrue(book.deletedNotes.isEmpty)
    }
    func testActualRevisionRestoreKeepsCurrentMetadataAndPriorVersion()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:file);try book.reload()
        let tag=try book.createTag(name:"Context")
        var d=EditorDraft(note:nil,folderId:"work",kind:.note);d.title="First";d.body="Earlier writing";d.tags=[tag.id]
        XCTAssertTrue(d.selectPaperCover(12))
        let first=try book.saveEditorDraft(d)
        XCTAssertTrue(book.revisions.isEmpty);XCTAssertEqual(try version(file.url),10)
        var edit=EditorDraft(note:first,folderId:nil,kind:.note);edit.title="Second";edit.body="Current writing";XCTAssertTrue(edit.selectArtwork(1))
        let changed=try book.saveEditorDraft(edit)
        let revision=try XCTUnwrap(book.revisions.first);XCTAssertEqual(revision.note,first)
        try book.moveNote(id:changed.id,folderId:"personal",expected:changed)
        try book.setNoteMetadata(id:changed.id,pinned:true,favorite:true,archived:true)
        let current=try XCTUnwrap(book.notes.first)
        XCTAssertEqual(book.revisions,[revision])
        let bytes=try Data(contentsOf:file.url)
        XCTAssertThrowsError(try book.restoreRevision(noteId:current.id,revisionId:revision.id,expected:changed))
        XCTAssertEqual(try Data(contentsOf:file.url),bytes)
        try book.restoreRevision(noteId:current.id,revisionId:revision.id,expected:current)
        let restored=try XCTUnwrap(book.notes.first)
        XCTAssertEqual(restored.title,first.title);XCTAssertEqual(restored.body,first.body);XCTAssertEqual(restored.paperCoverIndex,12)
        XCTAssertEqual(restored.id,current.id);XCTAssertEqual(restored.folderId,current.folderId);XCTAssertEqual(restored.tags,current.tags)
        XCTAssertEqual(restored.archivedAt,current.archivedAt);XCTAssertTrue(restored.pinned && restored.favorite && restored.archived)
        XCTAssertEqual(book.revisions.first?.note,current);XCTAssertEqual(book.revisions.last,revision)
        var old=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:file.url)) as? [String:Any]);old["version"]=9
        let bad=try JSONSerialization.data(withJSONObject:old);try bad.write(to:file.url,options:.atomic)
        XCTAssertThrowsError(try file.snapshot());XCTAssertEqual(try Data(contentsOf:file.url),bad)
    }
    func testPermanentSubsetDoesNotRemoveUnselectedTrashOrHistory()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        let a=try book.save(id:nil,title:"A",body:"First"),b=try book.save(id:nil,title:"B",body:"Second")
        _=try book.save(id:a.id,title:"A changed",body:"First edit")
        _=try book.save(id:b.id,title:"B changed",body:"Second edit")
        let active=book.notes;try book.moveToTrashBatch(expected:active)
        let all=book.deletedNotes,selected=all[0],other=all[1]
        try book.permanentlyDeleteBatch(expected:[selected])
        XCTAssertEqual(book.deletedNotes,[other]);XCTAssertEqual(book.revisions.map(\.noteId),[other.id])
        let raw=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try book.permanentlyDeleteAll(expected:all));XCTAssertEqual(try Data(contentsOf:store.url),raw)
        try book.permanentlyDeleteAll(expected:[other])
        XCTAssertTrue(book.deletedNotes.isEmpty && book.revisions.isEmpty)
    }
    func testNewCoverAndArchivedOriginalProtectDraftAndMediaCheckpoint()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json"))
        var book=NotesBook(store:file);try book.reload()
        var d=EditorDraft(note:nil,folderId:nil,kind:.note);d.title="Cover";d.body="Writing"
        XCTAssertTrue(d.selectPaperCover(12));try drafts.save(d,expected:nil);XCTAssertEqual(try version(drafts.url),8)
        let note=try book.saveEditorDraft(d)
        try book.setNoteMetadata(id:note.id,archived:true)
        let original=try XCTUnwrap(book.notes.first)
        let edit=EditorDraft(note:original,folderId:nil,kind:.note)
        try drafts.save(edit,expected:d);XCTAssertEqual(try drafts.read(),edit)
        let checkpoint=EditorMediaCheckpoint(kind:.cover,draft:edit,previousSavedDraft:d)
        try media.save(checkpoint,expected:nil);XCTAssertEqual(try version(media.url),7)
        var old=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:drafts.url)) as? [String:Any]);old["version"]=7
        let raw=try JSONSerialization.data(withJSONObject:old);try raw.write(to:drafts.url,options:.atomic)
        XCTAssertThrowsError(try drafts.read());XCTAssertEqual(try Data(contentsOf:drafts.url),raw)
    }
}
