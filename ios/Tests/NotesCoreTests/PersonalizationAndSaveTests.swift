import Foundation
import XCTest
@testable import NotesCore

final class PersonalizationAndSaveTests:XCTestCase {
    func testActualCatalogAndTemplatesSingleUndoWithExplicitReplacement() throws {
        XCTAssertEqual(noteThemes.count,20);XCTAssertEqual(noteCovers.count,20);XCTAssertEqual(noteTemplates.count,20)
        XCTAssertEqual(noteThemes.map(\.index),Array(0..<20));XCTAssertEqual(noteCovers.map(\.index),Array(0..<20))
        for theme in noteThemes {
            for palette in [theme.light,theme.dark] {
                for color in [palette.background,palette.ink,palette.muted,palette.accent,palette.edge,palette.secondary] {
                    XCTAssertTrue(validNoteColor(color),color)
                }
            }
        }
        for template in noteTemplates {
            var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
            draft.artworkIndex=19;XCTAssertTrue(draft.applyTheme(18))
            XCTAssertTrue(draft.setPaperColor("#abcdef"));XCTAssertTrue(draft.setPenColor("#123456"))
            var history=EditorHistory(draft)
            XCTAssertTrue(draft.applyTemplate(template))
            XCTAssertEqual(draft.title,template.noteTitle);XCTAssertEqual(draft.body,template.body)
            XCTAssertEqual(draft.kind,template.kind);XCTAssertEqual(draft.richRuns,template.richRuns)
            XCTAssertEqual(draft.themeIndex,18);XCTAssertEqual(draft.paperColor,"#ABCDEF")
            XCTAssertEqual(draft.penColor,"#123456");XCTAssertEqual(draft.artworkIndex,19)
            XCTAssertTrue(draft.validStructure);XCTAssertTrue(draft.validContent)
            if template.checklist {XCTAssertFalse(draft.tasks.isEmpty)}
            history.replace(draft);history.undo()
            XCTAssertTrue(history.current.body.isEmpty);XCTAssertTrue(history.current.title.isEmpty)
            history.redo();XCTAssertEqual(history.current.body,template.body)
            draft.replaceText(draft.body+" Actual edited content")
            let prior=draft
            XCTAssertFalse(draft.applyTemplate(template));XCTAssertEqual(draft,prior)
            XCTAssertTrue(draft.applyTemplate(template,replaceConfirmed:true))
            XCTAssertEqual(draft.body,template.body)
        }
    }

    func testThemeCoverAndPenPaperPersistenceUndoAndExactCAS() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let draftStore=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let handoffStore=EditorMediaCheckpointStore(url:dir.appendingPathComponent("handoff.json"))
        var book=NotesBook(store:store);try book.reload()
        var draft=try book.makeEditorDraft(note:nil,folderId:nil,initialCollectionID:nil,kind:.note)
        draft.title="Personal note";draft.artworkIndex=19
        XCTAssertTrue(draft.applyTheme(19))
        XCTAssertTrue(draft.setPaperColor("#ffeedd"));XCTAssertTrue(draft.setPenColor("#224466"))
        let prior=draft
        var history=EditorHistory(draft)
        XCTAssertTrue(draft.applyTheme(2));XCTAssertNil(draft.paperColor);XCTAssertNil(draft.penColor)
        history.replace(draft);history.undo();XCTAssertEqual(history.current,prior)
        XCTAssertFalse(draft.applyTheme(20));XCTAssertFalse(draft.setPaperColor("#NOPE"));XCTAssertFalse(draft.setPenColor("red"))
        draft=prior
        try draftStore.save(draft,expected:nil)
        XCTAssertEqual(try draftStore.read(),draft)
        let checkpoint=EditorMediaCheckpoint(kind:.file,draft:draft,previousSavedDraft:draft)
        try handoffStore.save(checkpoint,expected:nil)
        XCTAssertEqual(try handoffStore.read(),checkpoint)
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(saved.themeIndex,19);XCTAssertEqual(saved.artworkIndex,19)
        XCTAssertEqual(saved.paperColor,"#FFEEDD");XCTAssertEqual(saved.penColor,"#224466")
        let bytes=try Data(contentsOf:store.url)
        XCTAssertEqual(try book.saveEditorDraft(draft).id,saved.id)
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        var reloaded=NotesBook(store:store);try reloaded.reload()
        var edit=try reloaded.makeEditorDraft(note:reloaded.notes[0],folderId:nil,initialCollectionID:nil,kind:.note)
        XCTAssertEqual(edit.themeIndex,19);XCTAssertEqual(edit.paperColor,"#FFEEDD")
        XCTAssertTrue(edit.applyTheme(nil));XCTAssertNil(edit.paperColor);XCTAssertNil(edit.penColor)
        let reset=try reloaded.saveEditorDraft(edit)
        XCTAssertNil(reset.themeIndex);XCTAssertNil(reset.paperColor);XCTAssertNil(reset.penColor)
        XCTAssertThrowsError(try reloaded.saveEditorDraft(draft)) // stale original cannot recreate duplicate
    }

    func testOpeningLeadOnlyFirstUnicodeWordAndNoRawMarkupOrLeak() throws {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("বাংলা text")
        draft.selection=NSRange(location:8,length:0)
        XCTAssertTrue(draft.applyCommand(key:"lead-word",value:"true"))
        let word=try XCTUnwrap(draft.leadWordRange())
        XCTAssertEqual((draft.body as NSString).substring(with:word),"বাংলা")
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"lead-word",value:"true",range:word))
        XCTAssertEqual(draft.body,"বাংলা text")
        draft.selection=NSRange(location:word.length,length:0)
        draft.replaceText("বাংলা নতুন text",replacing:NSRange(location:word.length,length:0))
        XCTAssertEqual(draft.richRuns.filter{$0.key=="lead-word"}.map(\.range),[word])
        draft.selection=NSRange(location:word.location,length:word.length)
        XCTAssertTrue(draft.applyCommand(key:"lead-word",value:"true"))
        XCTAssertFalse(draft.richRuns.contains{$0.key=="lead-word"})
        var blank=EditorDraft(note:nil,folderId:nil,kind:.note)
        blank.replaceText("/lead")
        blank.selection=NSRange(location:5,length:0)
        XCTAssertFalse(blank.applyCommand(key:"lead-word",value:"true",slashRange:NSRange(location:0,length:5)))
        XCTAssertEqual(blank.body,"/lead")
        var task=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        task.addTask("First task");task.selection=NSRange(location:task.body.utf16.count,length:0)
        XCTAssertTrue(task.applyCommand(key:"lead-word",value:"true"))
        let actual=try XCTUnwrap(task.leadWordRange())
        XCTAssertEqual((task.body as NSString).substring(with:actual),"First")
    }

    func testIndependentConcurrentStoreCASAndBackgroundDurableSave() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var base=NotesBook(store:store);try base.reload()
        let initial=base
        var first=EditorDraft(note:nil,folderId:nil,kind:.note);first.title="First"
        first.attachments=[NoteAttachment(name:"sample.bin",data:Data(repeating:0x41,count:4*1024*1024))]
        var second=EditorDraft(note:nil,folderId:nil,kind:.note);second.title="Second"
        let candidates=[first,second]
        let started=DispatchTime.now().uptimeNanoseconds
        let successes=await withTaskGroup(of:Bool.self,returning:Int.self) { group in
            for draft in candidates {
                group.addTask {
                    await Task.detached(priority:.userInitiated) {
                        var current=initial
                        do {_=try current.saveEditorDraft(draft);return true}
                        catch{return false}
                    }.value
                }
            }
            var count=0
            for await result in group {if result{count+=1}}
            return count
        }
        XCTAssertEqual(successes,1)
        var current=NotesBook(store:store);try current.reload()
        let deferred=try XCTUnwrap(candidates.first{draft in !current.notes.contains(where:{$0.id==draft.id})})
        let retry=try current.saveEditorDraft(deferred)
        XCTAssertEqual(retry.id,deferred.id);XCTAssertEqual(current.notes.count,2)
        let persisted=try Data(contentsOf:store.url)
        _=try current.saveEditorDraft(deferred)
        XCTAssertEqual(try Data(contentsOf:store.url),persisted)
        print("SAVE_CORE_OFFLINE host concurrent CAS+retry 4MiB attachment elapsedMS=\(Double(DispatchTime.now().uptimeNanoseconds-started)/1_000_000)")
        let draftStore=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let draftSuccess=await withTaskGroup(of:Bool.self,returning:Int.self) {group in
            for draft in candidates {group.addTask {do{try draftStore.save(draft,expected:nil);return true}catch{return false}}}
            var count=0;for await result in group {if result{count+=1}};return count
        }
        XCTAssertEqual(draftSuccess,1)
        XCTAssertTrue(candidates.contains(try XCTUnwrap(draftStore.read())))
    }
}
