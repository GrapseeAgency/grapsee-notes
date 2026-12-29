import Foundation
import XCTest
@testable import NotesCore

final class PaperTemplateAndDueDateTests:XCTestCase{
    private func version(_ url:URL)throws->Int{
        try XCTUnwrap((JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])?["version"] as? Int)
    }
    func testSixActualEditablePaperTemplatesAndConfirmedApply()throws{
        XCTAssertEqual(paperAdditionalTemplates.map(\.id),["paper-weekly-planner","paper-meeting-notes","paper-daily-journal","paper-habit-tracker","paper-reading-log","paper-project-brief"])
        XCTAssertTrue(paperAdditionalTemplates.allSatisfy(\.isValid))
        XCTAssertTrue(paperAdditionalTemplates.allSatisfy{!$0.body.isEmpty})
        XCTAssertTrue(paperAdditionalTemplates.contains{!$0.runs.isEmpty})
        XCTAssertTrue(paperAdditionalTemplates.first{$0.id=="paper-habit-tracker"}?.checklist==true)
        var draft=EditorDraft(note:nil,folderId:"work",kind:.note)
        draft.title="Original writing";draft.body="Keep";draft.checklistDueAt=Date(timeIntervalSince1970:1_800_000_000)
        XCTAssertTrue(draft.selectPaperCover(9))
        let original=draft
        XCTAssertFalse(draft.applyTemplate(paperAdditionalTemplates[0]));XCTAssertEqual(draft,original)
        XCTAssertTrue(draft.applyTemplate(paperAdditionalTemplates[0],replaceConfirmed:true))
        XCTAssertEqual(draft.title,"My week");XCTAssertEqual(draft.body,paperAdditionalTemplates[0].body)
        XCTAssertEqual(draft.folderId,original.folderId);XCTAssertEqual(draft.paperCoverIndex,9)
        XCTAssertEqual(draft.checklistDueAt,original.checklistDueAt)
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let bookURL=dir.appendingPathComponent("book.json")
        var book=NotesBook(store:FileNotesStore(url:bookURL));try book.reload()
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(saved.richRuns,paperAdditionalTemplates[0].runs);XCTAssertEqual(saved.body,draft.body)
        XCTAssertEqual(try version(bookURL),9)
    }

    func testRealTemplateSidecarFavoritesCustomCASAndNoNotebookWrites()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:file);try book.reload()
        _=try book.save(id:nil,title:"Existing note",body:"Existing text")
        let notebook=try Data(contentsOf:file.url)
        let prior=NoteTemplate(id:"old-template",title:"Prior template",description:"Original body",noteTitle:"Original title",body:"Actual old body",checklist:false,runs:[])
        let builtIns=[prior]+paperAdditionalTemplates
        let store=PaperTemplateStore(url:dir.appendingPathComponent("paper-templates-v1.json"),builtIns:builtIns)
        XCTAssertEqual(try store.snapshot(),PaperTemplateSnapshot())
        XCTAssertFalse(FileManager.default.fileExists(atPath:store.url.path))
        var s=try store.setFavorite(expected:store.snapshot(),id:prior.id,favorite:true)
        let bytes=try Data(contentsOf:store.url)
        XCTAssertEqual(try store.setFavorite(expected:s,id:prior.id,favorite:true),s);XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        let runs=[RichRun(start:0,end:4,key:"bold",value:"true")]
        s=try store.saveCustom(expected:s,title:"My custom",description:"Private content",noteTitle:"My note",body:"Text",checklist:false,runs:runs)
        let t=try XCTUnwrap(s.customTemplates.first)
        XCTAssertTrue(t.id.hasPrefix("paper-custom-"));XCTAssertEqual(t.runs,runs)
        s=try store.setFavorite(expected:s,id:t.id,favorite:true)
        XCTAssertEqual(try PaperTemplateStore(url:store.url,builtIns:builtIns).snapshot(),s)
        let snapshotBytes=try Data(contentsOf:store.url),before=s
        XCTAssertThrowsError(try store.saveCustom(expected:s,title:" MY CUSTOM ",description:"Duplicate",noteTitle:"Title",body:"Body",checklist:false,runs:[]))
        XCTAssertThrowsError(try store.saveCustom(expected:s,id:prior.id,title:"Overwrite built-in",description:"Never",noteTitle:"No",body:"No",checklist:false,runs:[]))
        XCTAssertThrowsError(try store.setFavorite(expected:s,id:"missing",favorite:true))
        XCTAssertEqual(try Data(contentsOf:store.url),snapshotBytes)
        s=try store.saveCustom(expected:s,id:t.id,title:t.title,description:t.description,noteTitle:t.noteTitle,body:"New text",checklist:false,runs:[])
        XCTAssertEqual(s.customTemplates.first?.id,t.id)
        XCTAssertThrowsError(try store.setFavorite(expected:before,id:t.id,favorite:false))
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);XCTAssertTrue(draft.applyTemplate(s.customTemplates[0]))
        XCTAssertEqual(draft.body,"New text");XCTAssertEqual(try Data(contentsOf:file.url),notebook)
        let deleted=try store.deleteCustom(expected:s,id:t.id)
        XCTAssertEqual(deleted.favoriteIDs,[prior.id]);XCTAssertTrue(deleted.customTemplates.isEmpty)
        XCTAssertEqual(deleted.templates(builtIns:builtIns),builtIns);XCTAssertEqual(try Data(contentsOf:file.url),notebook)
    }

    func testTemplateSidecarFutureVersionDoesNotOverwrite()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let store=PaperTemplateStore(url:dir.appendingPathComponent("templates.json"),builtIns:paperAdditionalTemplates)
        let id=paperAdditionalTemplates[0].id
        let s=try store.setFavorite(expected:store.snapshot(),id:id,favorite:true)
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as? [String:Any]);json["version"]=2
        let raw=try JSONSerialization.data(withJSONObject:json);try raw.write(to:store.url,options:.atomic)
        XCTAssertThrowsError(try store.snapshot());XCTAssertThrowsError(try store.setFavorite(expected:s,id:id,favorite:false))
        XCTAssertEqual(try Data(contentsOf:store.url),raw)
    }

    func testChecklistDueDateCoverDraftMediaCommitConflictAndClear()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let draftStore=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let mediaStore=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json"))
        var book=NotesBook(store:file);try book.reload()
        let due=Date(timeIntervalSince1970:1_800_000_000)
        var draft=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        draft.title="Real tasks";draft.body="- [ ] Item";draft.checklistDueAt=due;XCTAssertTrue(draft.selectPaperCover(9))
        try draftStore.save(draft,expected:nil);XCTAssertEqual(try version(draftStore.url),7);XCTAssertEqual(try draftStore.read(),draft)
        let checkpoint=EditorMediaCheckpoint(kind:.cover,draft:draft,previousSavedDraft:nil)
        try mediaStore.save(checkpoint,expected:nil);XCTAssertEqual(try version(mediaStore.url),6);XCTAssertEqual(try mediaStore.read(),checkpoint)
        let note=try book.saveEditorDraft(draft);XCTAssertEqual(note.checklistDueAt,due);XCTAssertEqual(note.paperCoverIndex,9)
        XCTAssertEqual(try version(file.url),9);XCTAssertEqual(try book.saveEditorDraft(draft),note)
        var stale=draft;stale.checklistDueAt=due.addingTimeInterval(1)
        XCTAssertThrowsError(try book.saveEditorDraft(stale))
        let raw=try Data(contentsOf:file.url)
        var old=try XCTUnwrap(JSONSerialization.jsonObject(with:raw) as? [String:Any]);old["version"]=8
        try JSONSerialization.data(withJSONObject:old).write(to:file.url,options:.atomic);XCTAssertThrowsError(try file.snapshot())
        try raw.write(to:file.url,options:.atomic);XCTAssertEqual(try file.read(),[note])
        var edit=EditorDraft(note:note,folderId:nil,kind:.checklist)
        XCTAssertEqual(edit.checklistDueAt,due)
        var history=EditorHistory(edit)
        edit.checklistDueAt=nil;XCTAssertTrue(edit.selectArtwork(nil));history.replace(edit)
        history.undo();XCTAssertEqual(history.current.checklistDueAt,due)
        history.redo();XCTAssertNil(history.current.checklistDueAt)
        try draftStore.save(edit,expected:draft);XCTAssertEqual(try version(draftStore.url),7)
        let reset=try book.saveEditorDraft(edit)
        XCTAssertEqual(reset.id,note.id);XCTAssertEqual(reset.body,note.body);XCTAssertNil(reset.checklistDueAt)
        XCTAssertEqual(book.revisions.first?.note,note)
        XCTAssertEqual(try version(file.url),10)
    }
    func testActualAttachmentMetadataDraftMediaAndDurableUnknownLegacy()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json"))
        var book=NotesBook(store:file);try book.reload()
        let legacy=NoteAttachment(name:"Scanned document.pdf",data:Data([1]))
        let scan=NoteAttachment(name:"Field notes.pdf",data:Data([2]),addedAt:Date(timeIntervalSince1970:1_800_000_000),sourceKind:.scan)
        XCTAssertFalse(legacy.hasPaperMetadata);XCTAssertTrue(scan.hasPaperMetadata)
        var d=EditorDraft(note:nil,folderId:nil,kind:.note);d.title="Attachments";d.body="Keep body";d.attachments=[legacy,scan]
        try drafts.save(d,expected:nil);XCTAssertEqual(try version(drafts.url),7);XCTAssertEqual(try drafts.read(),d)
        let checkpoint=EditorMediaCheckpoint(kind:.image,draft:d,previousSavedDraft:nil)
        try media.save(checkpoint,expected:nil);XCTAssertEqual(try version(media.url),6);XCTAssertEqual(try media.read(),checkpoint)
        let note=try book.saveEditorDraft(d)
        XCTAssertEqual(try version(file.url),9);XCTAssertEqual(note.attachments,[legacy,scan])
        var reopened=NotesBook(store:file);try reopened.reload();XCTAssertEqual(reopened.notes,[note])
        try reopened.removeAttachment(id:note.id,attachmentID:scan.id)
        XCTAssertEqual(reopened.notes.first?.attachments,[legacy]);XCTAssertEqual(try version(file.url),10)
        XCTAssertEqual(reopened.revisions.first?.note,note)
        XCTAssertNil(reopened.notes.first?.attachments.first?.sourceKind);XCTAssertEqual(reopened.notes.first?.body,note.body)
    }

    func testAtomicBatchAttachmentUnlinkExpectedSnapshotAndUnrelatedFiles()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:dir)}
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:file);try book.reload()
        let first=NoteAttachment(name:"First",data:Data([1]))
        let keep=NoteAttachment(name:"Unrelated",data:Data([2]))
        let second=NoteAttachment(name:"Second",data:Data([3]),addedAt:Date(timeIntervalSince1970:1_800_000_000),sourceKind:.file)
        var a=EditorDraft(note:nil,folderId:nil,kind:.note);a.title="Note 1";a.body="First content";a.attachments=[first,keep]
        var c=EditorDraft(note:nil,folderId:nil,kind:.note);c.title="Note 2";c.body="Second content";c.attachments=[second]
        let n1=try book.saveEditorDraft(a),n2=try book.saveEditorDraft(c),expected=book.snapshotValue
        let raw=try Data(contentsOf:file.url)
        XCTAssertThrowsError(try book.removeAttachments(expected:expected,selected:[(n1.id,first.id),(n2.id,"missing")]))
        XCTAssertThrowsError(try book.removeAttachments(expected:expected,selected:[(n1.id,first.id),(n1.id,first.id)]))
        XCTAssertEqual(try Data(contentsOf:file.url),raw)
        try book.removeAttachments(expected:expected,selected:[(n1.id,first.id),(n2.id,second.id)])
        var want1=n1,want2=n2;want1.attachments=[keep];want2.attachments=[]
        XCTAssertEqual(book.notes,[want1,want2]);XCTAssertEqual(try file.read(),[want1,want2])
        XCTAssertThrowsError(try book.removeAttachments(expected:expected,selected:[(n1.id,keep.id)]))
    }

}
