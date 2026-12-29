import Foundation
import XCTest
@testable import NotesCore

final class RichTextTests: XCTestCase {
    func testCommonCommandRegistryContainsActualDistinctStyles() {
        XCTAssertEqual(richCommands.count,268)
        XCTAssertEqual(Set(richCommands.map(\.id)).count,268)
        XCTAssertEqual(richCommands.filter{$0.key=="color"}.count,104)
        XCTAssertEqual(richCommands.filter{$0.key=="highlight"}.count,104)
        for command in richCommands where !command.value.isEmpty {
            XCTAssertEqual(RichTextCore.canonicalValue(key:command.key,value:command.value),command.value)
        }
        XCTAssertEqual(richCommands.first(where:{$0.id=="color-e2e8f0"})?.label,"Slate 200")
        XCTAssertEqual(richCommands.first(where:{$0.id=="numbered"})?.value,"numbered")
        XCTAssertEqual(richCommands.first(where:{$0.id=="clear-formatting"})?.key,"clear")
    }

    func testSelectedFormattingLiteralBodyUndoAndCollapsedTyping() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("বাংলা **literal** 🌙")
        let raw=draft.body
        let selected=(raw as NSString).range(of:"বাংলা")
        draft.selection=selected
        var history=EditorHistory(draft)
        draft.format(.bold)
        draft.applyStyle(key:"color",value:"#F87171")
        XCTAssertEqual(draft.body,raw)
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"bold",value:"true",range:selected))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"color",value:"#F87171",range:selected))
        history.replace(draft);history.undo()
        XCTAssertTrue(history.current.richRuns.isEmpty)
        history.redo()
        XCTAssertEqual(history.current.richRuns,draft.richRuns)
        draft.selection=NSRange(location:draft.body.utf16.count,length:0)
        draft.format(.italic)
        draft.replaceText(raw+" suffix")
        let suffix=(draft.body as NSString).range(of:" suffix")
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"italic",value:"true",range:suffix))
        draft.selection=suffix;draft.applyStyle(key:"clear",value:"")
        XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:"italic",value:"true",range:suffix))
        XCTAssertTrue(RichTextCore.valid(body:draft.body,version:draft.richVersion,runs:draft.richRuns))
        XCTAssertTrue(draft.body.contains("**literal**"))
    }

    func testParagraphRangesAndNoFakeURL() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("Alpha\nBeta\nGamma")
        draft.selection=(draft.body as NSString).range(of:"Beta")
        draft.applyStyle(key:"heading",value:"3")
        draft.applyStyle(key:"align",value:"center")
        draft.applyStyle(key:"list",value:"numbered")
        let expected=(draft.body as NSString).range(of:"Beta\n")
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"heading",value:"3",range:expected))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"align",value:"center",range:expected))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"list",value:"numbered",range:expected))
        draft.format(.link)
        XCTAssertFalse(draft.richRuns.contains{$0.key=="link"})
        draft.applyStyle(key:"link",value:"https://example.com/path")
        XCTAssertTrue(draft.richRuns.contains{$0.key=="link" && $0.value=="https://example.com/path"})
        let before=draft.richRuns
        draft.applyStyle(key:"link",value:"javascript:alert(1)")
        XCTAssertEqual(draft.richRuns,before)
        XCTAssertEqual(draft.body,"Alpha\nBeta\nGamma")
    }

    func testLegacyNoOpLeavesOriginalBytesAndActualSaveRetainsSource() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let id=UUID()
        let raw="## Heading\n**Ambiguous** and `**literal code**`"
        let original=Note(id:id,title:"Old",body:raw,updatedAt:Date(timeIntervalSince1970:1))
        struct Legacy:Codable {let version:Int;let notes:[Note]}
        let bytes=try JSONEncoder().encode(Legacy(version:1,notes:[original]))
        try bytes.write(to:store.url)
        var book=NotesBook(store:store);try book.reload()
        var draft=try book.makeEditorDraft(note:original,folderId:nil,initialCollectionID:nil,kind:.note)
        XCTAssertEqual(draft.original?.body,raw)
        XCTAssertEqual(draft.body,"Heading\nAmbiguous and **literal code**")
        XCTAssertTrue(draft.richRuns.contains{$0.key=="bold"})
        XCTAssertTrue(draft.richRuns.contains{$0.key=="code"})
        _=try book.saveEditorDraft(draft)
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        draft.title="Edited"
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(saved.richVersion,1)
        XCTAssertEqual(saved.legacyTextSource,raw)
        XCTAssertEqual(saved.body,draft.body)
        var reopened=NotesBook(store:store);try reopened.reload()
        XCTAssertEqual(reopened.notes.first?.legacyTextSource,raw)
        XCTAssertEqual(try reopened.saveEditorDraft(draft).id,id)
        var next=try reopened.makeEditorDraft(note:saved,folderId:nil,initialCollectionID:nil,kind:.note)
        next.replaceText("New literal **text**")
        XCTAssertEqual(try reopened.saveEditorDraft(next).legacyTextSource,raw)
    }

    func testSlashConsumesExactTriggerAndStyleAsOneUndoStep() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("Keep /bold")
        let slash=(draft.body as NSString).range(of:"/bold")
        draft.selection=NSRange(location:NSMaxRange(slash),length:0)
        var history=EditorHistory(draft)
        XCTAssertFalse(draft.applyCommand(key:"fake",value:"true",slashRange:slash))
        XCTAssertEqual(draft.body,"Keep /bold")
        XCTAssertTrue(draft.applyCommand(key:"bold",value:"true",slashRange:slash))
        XCTAssertEqual(draft.body,"Keep ")
        XCTAssertEqual(draft.typingStyles["bold"],"true")
        history.replace(draft)
        history.undo();XCTAssertEqual(history.current.body,"Keep /bold")
        history.redo();XCTAssertEqual(history.current.body,"Keep ")
        var future=history.current;future.replaceText("Keep actual")
        XCTAssertTrue(RichTextCore.covers(future.richRuns,key:"bold",value:"true",range:NSRange(location:5,length:6)))
        var invalid=EditorDraft(note:nil,folderId:nil,kind:.note)
        invalid.replaceText("https://sample/blue")
        let nested=(invalid.body as NSString).range(of:"/blue")
        invalid.selection=NSRange(location:NSMaxRange(nested),length:0)
        XCTAssertFalse(invalid.applyCommand(key:"color",value:"#F87171",slashRange:nested))
        XCTAssertEqual(invalid.body,"https://sample/blue")
    }

    func testVersionedWritesRejectDestructiveDowngradeAndReadOldDrafts() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let oldBook=Data(#"{"version":3,"notes":[],"folders":[],"tags":[],"collections":[],"recentSearches":[]}"#.utf8)
        try oldBook.write(to:store.url)
        var book=NotesBook(store:store);try book.reload()
        XCTAssertEqual(try Data(contentsOf:store.url),oldBook)
        let draftStore=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.richVersion=nil;draft.body="**legacy**"
        struct LegacyDraft:Codable {let version:Int;let draft:EditorDraft}
        let oldDraft=try JSONEncoder().encode(LegacyDraft(version:1,draft:draft))
        try oldDraft.write(to:draftStore.url)
        let loaded=try XCTUnwrap(draftStore.read())
        XCTAssertEqual(try Data(contentsOf:draftStore.url),oldDraft)
        draft=loaded;draft.promoteLegacy()
        try draftStore.save(draft,expected:loaded)
        let checkpoint=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:draftStore.url)) as? [String:Any])
        XCTAssertEqual(checkpoint["version"] as? Int,4)
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(saved.body,"legacy")
        let written=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as? [String:Any])
        XCTAssertEqual(written["version"] as? Int,6)
        XCTAssertEqual(try store.snapshot().notes.first?.richRuns,draft.richRuns)
        let expectedBook=try store.snapshot()
        var upVersion=written;upVersion["version"]=notebookReadSchemaVersion
        let newer=try JSONSerialization.data(withJSONObject:upVersion)
        try newer.write(to:store.url,options:.atomic)
        XCTAssertEqual(try store.snapshot(),expectedBook)
        XCTAssertEqual(try Data(contentsOf:store.url),newer)
        for future in [notebookReadSchemaVersion+1,Int.max]{
            upVersion["version"]=future
            let bytes=try JSONSerialization.data(withJSONObject:upVersion)
            try bytes.write(to:store.url,options:.atomic)
            XCTAssertThrowsError(try store.snapshot())
            XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        }
        var upDraft=checkpoint;upDraft["version"]=draftReadSchemaVersion
        let current=try JSONSerialization.data(withJSONObject:upDraft)
        try current.write(to:draftStore.url,options:.atomic)
        XCTAssertEqual(try draftStore.read(),draft)
        XCTAssertEqual(try Data(contentsOf:draftStore.url),current)
        for future in [draftReadSchemaVersion+1,Int.max]{
            upDraft["version"]=future
            let bytes=try JSONSerialization.data(withJSONObject:upDraft)
            try bytes.write(to:draftStore.url,options:.atomic)
            XCTAssertThrowsError(try draftStore.read())
            XCTAssertEqual(try Data(contentsOf:draftStore.url),bytes)
        }
    }

    func testChecklistLiteralIntroAndReorderPreserveActualTextAndStyles() throws {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        draft.intro="- [ ] literal prose\n\\- [x] literal escape"
        XCTAssertEqual(draft.intro,"- [ ] literal prose\n\\- [x] literal escape")
        XCTAssertTrue(draft.tasks.isEmpty)
        draft.addTask("First");draft.addTask("Second")
        let first=draft.tasks[0].id,second=draft.tasks[1].id
        draft.selection=try XCTUnwrap(draft.taskTextRange(id:first))
        draft.format(.bold)
        draft.moveTask(first,second)
        XCTAssertEqual(draft.tasks.map(\.text),["Second","First"])
        let newFirst=try XCTUnwrap(draft.taskTextRange(id:draft.tasks[1].id))
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"bold",value:"true",range:newFirst))
        XCTAssertEqual(draft.intro,"- [ ] literal prose\n\\- [x] literal escape")
        XCTAssertEqual(RichTextCore.checklistProseText("\\- [ ] literal prose"),"- [ ] literal prose")
        XCTAssertEqual(RichTextCore.checklistProseOffset("\\- [ ] literal prose"),1)
        XCTAssertTrue(RichTextCore.valid(body:draft.body,version:draft.richVersion,runs:draft.richRuns))
    }
}
