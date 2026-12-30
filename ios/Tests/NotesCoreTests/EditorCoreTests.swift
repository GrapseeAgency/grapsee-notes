import Foundation
import XCTest
@testable import NotesCore

final class EditorCoreTests: XCTestCase {
    func testDurableDraftAndIdempotentStableNoteSave() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let bookStore=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        var book=NotesBook(store:bookStore)
        try book.reload()
        let tag=try book.createTag(name:"Research")
        let collection=try book.createCollection(name:"Reading",tagIDs:[tag.id])
        var draft=try book.makeEditorDraft(note:nil,folderId:"personal",initialCollectionID:collection.id,kind:.checklist)
        let id=draft.id
        draft.title="My checklist";draft.addTask("One task")
        draft.artworkIndex=9;draft.pinned=true;draft.favorite=true
        draft.attachments=[NoteAttachment(name:"proof.txt",data:Data("actual".utf8))]
        try drafts.save(draft,expected:nil)
        XCTAssertTrue(book.notes.isEmpty)
        let resumed=try XCTUnwrap(drafts.read())
        XCTAssertEqual(resumed,draft)
        let first=try book.saveEditorDraft(resumed)
        XCTAssertEqual(first.id,id)
        XCTAssertEqual(first.kind,.checklist)
        XCTAssertEqual(first.artworkIndex,9)
        XCTAssertEqual(first.tags,[tag.id])
        XCTAssertEqual(first.attachments.first?.data,Data("actual".utf8))
        var reopened=NotesBook(store:bookStore)
        try reopened.reload()
        // Crash between the atomic note save and draft cleanup: replay has
        // the same stable identity and does not create another note.
        let retry=try reopened.saveEditorDraft(resumed)
        XCTAssertEqual(retry,first)
        XCTAssertEqual(reopened.notes.count,1)
        try drafts.discard(expected:resumed)
        XCTAssertNil(try drafts.read())
    }

    func testDraftCASAndStaleNoteNeverReplaceNewerEdit() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        var book=NotesBook(store:store)
        try book.reload()
        let original=try book.save(id:nil,title:"Original",body:"Text")
        var draft=try book.makeEditorDraft(note:original,folderId:nil,initialCollectionID:nil,kind:.note)
        draft.body="Local draft"
        try drafts.save(draft,expected:nil)
        XCTAssertThrowsError(try drafts.save(draft,expected:nil))
        var external=NotesBook(store:store)
        try external.reload()
        let changed=try external.save(id:original.id,title:"Changed elsewhere",body:"Remote text")
        try book.reload()
        let bytes=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try book.saveEditorDraft(draft))
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        XCTAssertEqual(book.notes,[changed])
        XCTAssertEqual(try drafts.read(),draft)
    }

    func testFormattingUndoRedoAndProsePreservingChecklistReorder() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        draft.body="বাংলা\n- [ ] First\nKeep prose\n* [X] Second\nTail"
        let first=draft.tasks[0].id, second=draft.tasks[1].id
        var history=EditorHistory(draft)
        draft.moveTask(first,second)
        XCTAssertEqual(draft.body,"বাংলা\n* [X] Second\nKeep prose\n- [ ] First\nTail")
        history.replace(draft)
        draft.toggleTask(first)
        XCTAssertEqual(draft.tasks.first?.checked,false)
        draft.editTask(first,text:"Edited")
        XCTAssertEqual(draft.tasks.first?.text,"Edited")
        let taskRange=draft.taskTextRange(id:first)!
        draft.selection=taskRange
        draft.format(.bold)
        XCTAssertTrue(draft.body.contains("* [ ] Edited"))
        XCTAssertTrue(draft.richRuns.contains { $0.key=="bold" && $0.start==taskRange.location && $0.end==NSMaxRange(taskRange) })
        draft.format(.bold)
        XCTAssertTrue(draft.body.contains("* [ ] Edited"))
        XCTAssertFalse(draft.richRuns.contains { $0.key=="bold" })
        history.replace(draft)
        history.undo()
        XCTAssertEqual(history.current.tasks.first?.text,"Second")
        history.redo()
        XCTAssertEqual(history.current.tasks.first?.text,"Edited")
        XCTAssertNil(draft.canonicalRangeForIntroSelection(NSRange(location:0,length:draft.intro.utf16.count)))
        draft.deleteTask(first)
        XCTAssertTrue(draft.body.contains("Keep prose"))
        draft.addTask("Third")
        XCTAssertEqual(draft.tasks.last?.text,"Third")
    }

    func testLegacyArtworkAndExplicitReset() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let id=UUID()
        let json="""
        {"version":1,"notes":[{"id":"\(id.uuidString)","title":"Old","body":"Body","updatedAt":0}]}
        """
        try Data(json.utf8).write(to:store.url)
        var book=NotesBook(store:store)
        try book.reload()
        let old=try XCTUnwrap(book.notes.first), fallback=old.resolvedArtworkIndex
        XCTAssertEqual(old.kind,.note);XCTAssertNil(old.artworkIndex);XCTAssertTrue((0...7).contains(fallback))
        for selection in [8,9,10,19] {
            _=try book.save(id:id,title:"Different name",body:"Text",artworkIndex:selection,assignArtwork:true)
            XCTAssertEqual(try store.snapshot().notes.first?.resolvedArtworkIndex,selection)
        }
        let bytes=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try book.save(id:id,title:"Invalid",body:"Text",artworkIndex:20,assignArtwork:true))
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        let reset=try book.save(id:id,title:"Clouds",body:"mountain",artworkIndex:nil,assignArtwork:true)
        XCTAssertEqual(reset.resolvedArtworkIndex,fallback)
    }

    func testPaperTaskActionRejectsRetargetedLineAndOtherDraft()throws{
        var original=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        original.body="Intro\n- [ ] Alpha\n- [ ] Beta\n- [x] Gamma"
        let source=EditorTaskActionSource(original)
        let selected=try XCTUnwrap(original.tasks.first(where:{$0.text=="Beta"}))
        var changed=original
        changed.editProseBlock(0,text:"New prose\nIntro")
        XCTAssertEqual(changed.tasks.first(where:{$0.id==selected.id})?.text,"Alpha")
        let retained=changed
        XCTAssertFalse(source.apply(.toggle(selected.id),to:&changed))
        XCTAssertFalse(source.apply(.delete([selected.id]),to:&changed))
        XCTAssertFalse(source.apply(.move(from:selected.id,to:selected.id+1),to:&changed))
        XCTAssertEqual(changed,retained)
        var other=original;other.id=UUID()
        let otherBefore=other
        XCTAssertFalse(source.apply(.delete([selected.id]),to:&other))
        XCTAssertEqual(other,otherBefore)
        // Swift String canonical equivalence must not accept a changed
        // underlying UTF-16 source while a native marked-text action is pending.
        original.body="Café\n- [ ] Alpha"
        let exact=EditorTaskActionSource(original)
        var normalized=original;normalized.body="Cafe\u{301}\n- [ ] Alpha"
        XCTAssertEqual(original.body,normalized.body)
        XCTAssertFalse(exact.apply(.toggle(1),to:&normalized))
        XCTAssertEqual(normalized.tasks[0].checked,false)
    }

    func testPaperTaskActionActualMoveToggleClearAndUndoPreserveMixedProse()throws{
        var original=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        original.body="Intro\n- [ ] Alpha\nKeep prose\n- [ ] Beta\n- [x] Gamma\nTail"
        original.selection=try XCTUnwrap(original.taskTextRange(id:3));original.format(.bold)
        XCTAssertTrue(original.richRuns.contains{$0.key=="bold"})
        var history=EditorHistory(original),edited=original
        XCTAssertTrue(EditorTaskActionSource(edited).apply(.move(from:3,to:1),to:&edited))
        XCTAssertEqual(edited.body,"Intro\n- [ ] Beta\nKeep prose\n- [ ] Alpha\n- [x] Gamma\nTail")
        let movedRange=try XCTUnwrap(edited.taskTextRange(id:1))
        XCTAssertTrue(edited.richRuns.contains{$0.key=="bold" && $0.start==movedRange.location && $0.end==NSMaxRange(movedRange)})
        history.replace(edited)
        history.undo();XCTAssertTrue(history.current.sameContent(original));XCTAssertFalse(history.canUndo)
        history.redo();XCTAssertEqual(history.current,edited);XCTAssertFalse(history.canRedo)
        let moveSnapshot=EditorTaskActionSource(edited)
        XCTAssertTrue(moveSnapshot.apply(.toggle(3),to:&edited))
        let toggled=edited
        history.replace(edited)
        XCTAssertFalse(moveSnapshot.apply(.delete([1]),to:&edited));XCTAssertEqual(edited,toggled)
        let clearSnapshot=EditorTaskActionSource(edited)
        XCTAssertFalse(clearSnapshot.apply(.delete([3,99]),to:&edited));XCTAssertEqual(edited,toggled)
        XCTAssertTrue(clearSnapshot.apply(.delete([3,4]),to:&edited))
        XCTAssertEqual(edited.body,"Intro\n- [ ] Beta\nKeep prose\nTail")
        XCTAssertEqual(edited.tasks.map(\.text),["Beta"])
        XCTAssertTrue(edited.richRuns.contains{$0.key=="bold"})
        history.replace(edited)
        history.undo();XCTAssertEqual(history.current,toggled)
        history.redo();XCTAssertEqual(history.current,edited)
    }

    func testPaperTaskConfirmationCancelledRequestCannotFinishLaterRequest()throws{
        var draft=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        draft.body="Keep prose\n- [ ] Alpha\n- [ ] Beta"
        let source=EditorTaskActionSource(draft)
        let first=EditorTaskActionRequest(source:source,action:.delete([1]))
        let second=EditorTaskActionRequest(source:source,action:.delete([2]))
        var gate=EditorTaskConfirmationGate()
        XCTAssertTrue(gate.present(first));XCTAssertTrue(gate.begin(first))
        XCTAssertTrue(gate.cancel(first));XCTAssertTrue(gate.present(second))
        XCTAssertFalse(gate.cancel(first));XCTAssertFalse(gate.begin(first));XCTAssertNil(gate.take(first))
        XCTAssertEqual(gate.current?.token,second.token)
        XCTAssertTrue(gate.begin(second))
        XCTAssertFalse(gate.begin(second));XCTAssertNil(gate.take(first))
        let accepted=try XCTUnwrap(gate.take(second))
        XCTAssertEqual(accepted.token,second.token);XCTAssertNil(gate.current)
        XCTAssertTrue(accepted.source.apply(accepted.action,to:&draft))
        XCTAssertEqual(draft.body,"Keep prose\n- [ ] Alpha")
        XCTAssertNil(gate.take(second))
    }
}
