import Foundation
import XCTest
@testable import NotesCore

final class PaperCollectionTagMoveTests:XCTestCase {
    private func version(_ url:URL)throws->Int{
        try XCTUnwrap((JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])?["version"] as? Int)
    }
    func testPinnedTagAndActualAssignmentPreservation()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        let a=try book.save(id:nil,title:"First",body:"Exact rich text",folderId:"work",assignFolder:true)
        let b=try book.save(id:nil,title:"Second",body:"Keep archive")
        let original=try book.createTag(name:"Original",color:2)
        try book.setNoteMetadata(id:a.id,favorite:true,tags:[original.id])
        // Real pre-D archival metadata has no date. Exercise the legacy
        // v6->v8->v6 tag guard without fabricating a new archive timestamp.
        var legacy=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as? [String:Any])
        var records=try XCTUnwrap(legacy["notes"] as? [[String:Any]])
        let index=try XCTUnwrap(records.firstIndex{($0["id"] as? String).flatMap(UUID.init(uuidString:))==b.id})
        records[index]["archived"]=true;legacy["notes"]=records
        let legacyBytes=try JSONSerialization.data(withJSONObject:legacy)
        try legacyBytes.write(to:store.url,options:.atomic);try book.reload()
        XCTAssertEqual(book.notes.last?.archived,true);XCTAssertNil(book.notes.last?.archivedAt)
        XCTAssertEqual(try Data(contentsOf:store.url),legacyBytes)
        XCTAssertEqual(try version(store.url),6)
        let before=book.notes
        let tag=try book.createTag(name:"New pinned",color:3,pinned:true,noteIDs:[a.id,b.id])
        XCTAssertTrue(tag.pinned);XCTAssertEqual(try version(store.url),8)
        var expected=before;expected[0].tags.append(tag.id);expected[1].tags.append(tag.id)
        XCTAssertEqual(book.notes,expected)
        let bytes=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try book.editTag(id:tag.id,name:tag.name,noteIDs:[UUID()]))
        XCTAssertThrowsError(try book.editTag(id:tag.id,name:tag.name,noteIDs:[a.id,a.id]))
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        var stale=book
        try book.editTag(id:tag.id,name:"Renamed",color:4,pinned:false,noteIDs:[b.id])
        XCTAssertEqual(book.notes.first,before.first)
        XCTAssertEqual(book.notes.last?.tags,[tag.id]);XCTAssertEqual(try version(store.url),6)
        XCTAssertThrowsError(try stale.editTag(id:tag.id,name:"Stale"))
    }
    func testTypedBooleanAndActualChecklistLocationRules(){
        let now=Date(timeIntervalSince1970:1_800_000_000)
        let a=Note(id:UUID(),title:"Open",body:"- [ ] Item",updatedAt:now,folderId:"work",tags:["t"],kind:.checklist)
        let c=Note(id:UUID(),title:"Completed",body:"- [x] Item",updatedAt:now.addingTimeInterval(-86400),folderId:"work",kind:.checklist)
        let old=Note(id:UUID(),title:"Old",body:"Text",updatedAt:now.addingTimeInterval(-10*86400))
        let archived=Note(id:UUID(),title:"Archived",body:"Text",updatedAt:now,archived:true,tags:["t"],attachments:[NoteAttachment(name:"a",data:Data([1]))])
        let literal=Note(id:UUID(),title:"Literal",body:"- [ ] Not a task",updatedAt:now,richVersion:1)
        let empty=Note(id:UUID(),title:"Empty task",body:"- [ ] ",updatedAt:now,kind:.checklist)
        let notes=[a,c,old,archived,literal,empty]
        XCTAssertEqual(paperCollectionPreview(notes,rules:[.checklist(.open),.location(.folder("work"))],matchAll:true,now:now).map(\.id),[a.id])
        XCTAssertEqual(paperCollectionPreview(notes,rules:[.checklist(.complete)],matchAll:true,now:now).map(\.id),[c.id])
        XCTAssertEqual(paperCollectionPreview(notes,rules:[.tag("t"),.attachment(true)],matchAll:false,now:now).map(\.id),[a.id])
        XCTAssertEqual(paperCollectionPreview(notes,rules:[.location(.archived),.tag("t"),.attachment(true)],matchAll:true,now:now).map(\.id),[archived.id])
        XCTAssertEqual(Set(paperCollectionPreview(notes,rules:[.editedWithinDays(2)],matchAll:true,now:now).map(\.id)),Set([a.id,c.id,literal.id,empty.id]))
        XCTAssertTrue(paperCollectionPreview(notes,rules:[.editedWithinDays(0)],matchAll:false,now:now).isEmpty)
        XCTAssertEqual(Set(paperCollectionPreview(notes,rules:[],matchAll:false,now:now).map(\.id)),Set([a.id,c.id,old.id,literal.id,empty.id]))
    }
    func testTypedCollectionRoundTripAndRealMovePreserveExactNote()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        let tag=try book.createTag(name:"Work tag")
        var draft=EditorDraft(note:nil,folderId:"work",kind:.note);draft.title="Move";draft.body="Actual body";draft.tags=[tag.id]
        XCTAssertTrue(draft.selectPaperCover(3))
        let note=try book.saveEditorDraft(draft)
        XCTAssertEqual(try version(store.url),8)
        let rules:[PaperCollectionRule]=[.tag(tag.id),.location(.folder("work"))]
        let c=try book.createCollection(name:"Actual",matchAll:true,paperRules:rules)
        XCTAssertEqual(c.initialTagIDs,[tag.id]);XCTAssertEqual(book.collectionNotes(id:c.id).map(\.id),[note.id])
        let bytes=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try book.updateCollection(id:c.id,name:c.name,tagIDs:[],paperRules:[.location(.folder("missing"))]))
        XCTAssertThrowsError(try book.moveNote(id:note.id,folderId:"missing",expected:note))
        var stale=note;stale.body="Stale";XCTAssertThrowsError(try book.moveNote(id:note.id,folderId:"personal",expected:stale))
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        try book.moveNote(id:note.id,folderId:"personal",expected:note)
        var expected=note;expected.folderId="personal"
        XCTAssertEqual(book.notes,[expected]);XCTAssertTrue(book.collectionNotes(id:c.id).isEmpty)
        try book.updateCollection(id:c.id,name:"Changed name",tagIDs:[])
        XCTAssertEqual(book.collections.first?.paperRules,rules)
        var reopened=NotesBook(store:store);try reopened.reload();XCTAssertEqual(reopened.notes,[expected])
        let raw=try Data(contentsOf:store.url)
        var old=try XCTUnwrap(JSONSerialization.jsonObject(with:raw) as? [String:Any]);old["version"]=7
        try JSONSerialization.data(withJSONObject:old).write(to:store.url,options:.atomic)
        XCTAssertThrowsError(try store.snapshot())
        try raw.write(to:store.url,options:.atomic)
        try reopened.deleteTag(id:tag.id)
        XCTAssertEqual(reopened.collections.first?.paperRules,[.location(.folder("work"))])
        XCTAssertTrue(reopened.notes.first?.tags.isEmpty==true)
        XCTAssertThrowsError(try reopened.deleteEmptyFolder(id:"work"))
    }
    func testNewExplicitCoverCheckpointVersionProtection()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json"))
        var book=NotesBook(store:store);try book.reload()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Real artwork"
        XCTAssertTrue(draft.selectPaperCover(4));try drafts.save(draft,expected:nil)
        XCTAssertEqual(try version(drafts.url),6);XCTAssertEqual(try drafts.read(),draft)
        let checkpoint=EditorMediaCheckpoint(kind:.cover,draft:draft,previousSavedDraft:nil)
        try media.save(checkpoint,expected:nil);XCTAssertEqual(try version(media.url),5)
        XCTAssertEqual(try media.read(),checkpoint)
        var old=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:drafts.url)) as? [String:Any]);old["version"]=5
        try JSONSerialization.data(withJSONObject:old).write(to:drafts.url,options:.atomic)
        XCTAssertThrowsError(try drafts.read())
        XCTAssertEqual(try book.saveEditorDraft(draft).paperCoverIndex,4)
        XCTAssertEqual(try version(store.url),8)
    }
}
