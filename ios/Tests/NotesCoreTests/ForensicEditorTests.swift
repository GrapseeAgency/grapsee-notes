import Foundation
import XCTest
@testable import NotesCore

final class ForensicEditorTests: XCTestCase {
    func testRepeatedCharacterInsertionUsesActualCaretNotEndOfText() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("aaaa")
        draft.selection=NSRange(location:1,length:0)
        draft.format(.bold)
        draft.replaceText("aaaaa")
        XCTAssertEqual(draft.selection,NSRange(location:2,length:0))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"bold",value:"true",range:NSRange(location:1,length:1)))
        XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:"bold",value:"true",range:NSRange(location:4,length:1)))
    }

    func testRepeatedCharacterSelectedReplacementPreservesActualSiblingStyle() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("aaaa")
        draft.selection=NSRange(location:3,length:1)
        draft.applyStyle(key:"color",value:"#F87171")
        draft.selection=NSRange(location:1,length:1)
        draft.replaceText("aaa")
        XCTAssertEqual(draft.selection,NSRange(location:1,length:0))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"color",value:"#F87171",range:NSRange(location:2,length:1)))
    }

    func testParagraphStyleSurvivesInsertionAtStartOfStyledSecondLine() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("Alpha\nBeta")
        draft.selection=(draft.body as NSString).range(of:"Beta")
        draft.applyStyle(key:"heading",value:"3")
        draft.selection=NSRange(location:6,length:0)
        draft.replaceText("Alpha\nXBeta")
        let range=(draft.body as NSString).range(of:"XBeta")
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"heading",value:"3",range:range))
    }

    func testSlashCoreRejectsInvalidStaleQuerySyntaxWithoutConsumingLiteral() {
        for literal in ["/ bold","/bad!","/bad\tquery","/"+String(repeating:"a",count:45)] {
            var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
            draft.replaceText("Keep "+literal)
            let range=(draft.body as NSString).range(of:literal)
            draft.selection=NSRange(location:NSMaxRange(range),length:0)
            let before=draft
            XCTAssertFalse(draft.applyCommand(key:"bold",value:"true",slashRange:range),literal)
            XCTAssertEqual(draft,before,literal)
        }
    }

    func testDraftCASDetectsByteDistinctCanonicalUnicodeText() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        var original=EditorDraft(note:nil,folderId:nil,kind:.note)
        original.replaceText("Café")
        try store.save(original,expected:nil)
        var stale=original;stale.body="Cafe\u{301}"
        var next=original;next.body="Later"
        XCTAssertThrowsError(try store.save(next,expected:stale))
        XCTAssertEqual(Array(try XCTUnwrap(store.read()).body.utf16),Array(original.body.utf16))
    }

    func testExactUIKitReplacementOverridesAmbiguousPriorCaret() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("aaaa")
        draft.selection=NSRange(location:0,length:0)
        draft.format(.italic)
        // Native text delegate supplied the actual insertion range, even if
        // a preceding selection notification was stale.
        draft.replaceText("aaaaa",replacing:NSRange(location:2,length:0))
        XCTAssertEqual(draft.selection,NSRange(location:3,length:0))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"italic",value:"true",range:NSRange(location:2,length:1)))
        XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:"italic",value:"true",range:NSRange(location:0,length:1)))
    }

    func testIntroCaretInverseAndLiteralTaskWhitespace() throws {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        draft.intro="First"
        draft.addTask("  task with literal spaces  ")
        draft.intro="First\nLast"
        let task=try XCTUnwrap(draft.tasks.first)
        XCTAssertEqual(task.text,"  task with literal spaces  ")
        let parsed=try XCTUnwrap(RichTextCore.parseTaskLine("- [ ]  leading  "))
        XCTAssertEqual(parsed.text," leading  ")
        XCTAssertEqual(parsed.prefixLength,6)
        XCTAssertEqual(RichTextCore.parseTaskLine("- [x]no separator")?.text,"no separator")
        let caret=NSRange(location:5,length:0)
        let canonical=try XCTUnwrap(draft.canonicalRangeForIntroSelection(caret))
        XCTAssertEqual(draft.introSelection(forCanonical:canonical),caret)
        let whole=NSRange(location:0,length:draft.intro.utf16.count)
        if draft.body.components(separatedBy:"\n").count>2,
           draft.body.components(separatedBy:"\n")[1].hasPrefix("- [") {
            XCTAssertNil(draft.canonicalRangeForIntroSelection(whole))
        }
        // Move from a known mixed-prose document: the synthetic newline
        // caret is still a valid end-of-first-prose-line position.
        draft.body="First\n- [ ] task\nLast"
        draft.richRuns=[]
        XCTAssertEqual(draft.canonicalRangeForIntroSelection(caret),NSRange(location:5,length:0))
        XCTAssertEqual(draft.introSelection(forCanonical:NSRange(location:5,length:0)),caret)
        XCTAssertNil(draft.canonicalRangeForIntroSelection(whole))
        let last=NSRange(location:6,length:4)
        let lastCanonical=try XCTUnwrap(draft.canonicalRangeForIntroSelection(last))
        XCTAssertEqual(draft.introSelection(forCanonical:lastCanonical),last)
    }

    func testTaskReorderMovesSelectedTaskTextRatherThanUnrelatedProse() throws {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        draft.body="Intro\n- [ ] Short\nKeep prose\n- [ ] Longer task"
        let first=draft.tasks[0].id,second=draft.tasks[1].id
        let before=try XCTUnwrap(draft.taskTextRange(id:first))
        draft.selection=before
        draft.moveTask(first,second)
        let moved=try XCTUnwrap(draft.taskTextRange(id:draft.tasks[1].id))
        XCTAssertEqual(draft.selection,moved)
        XCTAssertEqual((draft.body as NSString).substring(with:draft.selection),"Short")
        XCTAssertTrue(draft.body.contains("Keep prose"))
    }

    func testParagraphIndentCodeBlockAndRealLink() throws {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("One\nTwo")
        draft.selection=NSRange(location:5,length:1)
        let entire=NSRange(location:4,length:3)
        XCTAssertTrue(draft.applyCommand(key:"indent",value:"4"))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"indent",value:"4",range:entire))
        XCTAssertTrue(draft.applyCommand(key:"code-block",value:"true"))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"code-block",value:"true",range:entire))
        XCTAssertTrue(draft.applyCommand(key:"indent",value:""))
        XCTAssertFalse(draft.richRuns.contains{$0.key=="indent"})
        XCTAssertTrue(draft.applyCommand(key:"code-block",value:"true"))
        XCTAssertFalse(draft.richRuns.contains{$0.key=="code-block"})
        XCTAssertEqual(draft.body,"One\nTwo")
        draft.selection=NSRange(location:7,length:0)
        let url="https://example.com/path"
        XCTAssertTrue(draft.applyCommand(key:"link",value:url))
        let linked=NSRange(location:7,length:url.utf16.count)
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"link",value:url,range:linked))
        draft.replaceText(draft.body+" suffix")
        XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:"link",value:url,
            range:NSRange(location:NSMaxRange(linked),length:7)))
        draft.selection=NSRange(location:9,length:0)
        XCTAssertTrue(draft.applyCommand(key:"link",value:""))
        XCTAssertFalse(draft.richRuns.contains{$0.key=="link"})
        for invalid in ["https://name:password@example.com","https://example.com/a b","https://","https://example.com:65536","javascript:alert(1)"] {
            XCTAssertFalse(draft.applyCommand(key:"link",value:invalid),invalid)
        }
    }

    func testMediaCheckpointExactLifecycleDoesNotOverwriteExplicitDraft() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let savedStore=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let handoffStore=EditorMediaCheckpointStore(url:dir.appendingPathComponent("handoff.json"))
        var saved=EditorDraft(note:nil,folderId:nil,kind:.note)
        saved.replaceText("Saved draft")
        try savedStore.save(saved,expected:nil)
        var edited=saved
        edited.replaceText("Unsaved picker text")
        edited.selection=NSRange(location:0,length:7)
        edited.format(.bold)
        let first=EditorMediaCheckpoint(kind:.image,draft:edited,previousSavedDraft:saved)
        try handoffStore.save(first,expected:nil)
        XCTAssertEqual(try handoffStore.read(),first)
        XCTAssertEqual(try savedStore.read(),saved)
        XCTAssertThrowsError(try handoffStore.save(first,expected:nil))
        edited.replaceText("Later unsaved text")
        let later=EditorMediaCheckpoint(kind:.scan,draft:edited,previousSavedDraft:saved)
        try handoffStore.save(later,expected:first)
        XCTAssertThrowsError(try handoffStore.discard(expected:first))
        XCTAssertEqual(try handoffStore.read(),later)
        try handoffStore.discard(expected:later)
        XCTAssertNil(try handoffStore.read())
        XCTAssertEqual(try savedStore.read(),saved)
        let corrupt=Data("{not json}".utf8)
        try corrupt.write(to:handoffStore.url)
        XCTAssertThrowsError(try handoffStore.save(first,expected:nil))
        XCTAssertEqual(try Data(contentsOf:handoffStore.url),corrupt)
    }

    func testHiddenLinkTargetSearchAndPlainShareAppendix() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("notes.json"))
        var book=NotesBook(store:store);try book.reload()
        var draft=try book.makeEditorDraft(note:nil,folderId:nil,initialCollectionID:nil,kind:.note)
        draft.replaceText("First Second Third https://visible.example")
        for (label,url) in [("First","https://hidden.example/target"),
                            ("Second","https://other.example"),
                            ("Third","https://hidden.example/target"),
                            ("https://visible.example","https://visible.example")] {
            draft.selection=(draft.body as NSString).range(of:label)
            XCTAssertTrue(draft.applyCommand(key:"link",value:url))
        }
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(book.searchNotebook("hidden.example/target").notes.map(\.id),[saved.id])
        XCTAssertEqual(plainShareNoteBody(saved),draft.body+"\n\nLinks:\nhttps://hidden.example/target\nhttps://other.example")
        var reloaded=NotesBook(store:store);try reloaded.reload()
        XCTAssertEqual(reloaded.searchNotebook("other.example").notes.map(\.id),[saved.id])
        let checklist=Note(id:UUID(),title:"Tasks",body:"\\- [ ] Literal\n- [x] Done",updatedAt:Date(),
                           kind:.checklist,richVersion:1)
        XCTAssertEqual(plainShareNoteBody(checklist),"- [ ] Literal\n- [x] Done")
        XCTAssertFalse(searchableNoteText(checklist).hasPrefix("\\"))
        let legacy=Note(id:UUID(),title:"Old",body:"**literal**",updatedAt:Date())
        XCTAssertEqual(plainShareNoteBody(legacy),"**literal**")
    }

    func testHistoryDoesNotReinterpretExactNativeReplacementWhenRunsStayIdentical() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("aaaa")
        draft.selection=NSRange(location:1,length:1)
        draft.format(.italic)
        // Native delegate's range is newer than the model's selection.
        draft.selection=NSRange(location:0,length:0)
        var history=EditorHistory(draft)
        draft.replaceText("aaaaa",replacing:NSRange(location:3,length:0))
        XCTAssertEqual(draft.richRuns,history.current.richRuns)
        history.replace(draft)
        XCTAssertEqual(history.current.richRuns,draft.richRuns)
        XCTAssertEqual(history.current.selection,NSRange(location:4,length:0))
        history.undo()
        XCTAssertEqual(history.current.body,"aaaa")
        history.redo()
        XCTAssertEqual(history.current.richRuns,draft.richRuns)
    }

    func testCalloutAndStructuredParagraphContinueThenExitEmptyWithoutTextLoss() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("First")
        draft.selection=NSRange(location:5,length:0)
        XCTAssertTrue(draft.applyCommand(key:"callout",value:"true"))
        XCTAssertTrue(draft.applyCommand(key:"list",value:"bullet"))
        XCTAssertFalse(draft.handleBlockInput(range:draft.selection,replacement:"\n"))
        draft.replaceText("First\n",replacing:NSRange(location:5,length:0))
        draft.replaceText("First\nNext",replacing:NSRange(location:6,length:0))
        let next=NSRange(location:6,length:4)
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"callout",value:"true",range:next))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"list",value:"bullet",range:next))
        draft.replaceText("First\nNext\n",replacing:NSRange(location:10,length:0))
        var history=EditorHistory(draft)
        XCTAssertTrue(draft.handleBlockInput(range:draft.selection,replacement:"\n"))
        XCTAssertEqual(draft.body,"First\nNext\n")
        history.replace(draft);history.undo()
        var undone=history.current;XCTAssertTrue(undone.handleBlockInput(range:undone.selection,replacement:"\n"))
        history.redo()
        draft.replaceText("First\nNext\nPlain",replacing:NSRange(location:11,length:0))
        let plain=NSRange(location:11,length:5)
        XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:"callout",value:"true",range:plain))
        XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:"list",value:"bullet",range:plain))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"callout",value:"true",range:next))
        XCTAssertFalse(draft.handleBlockInput(range:NSRange(location:0,length:1),replacement:""))
    }
}
