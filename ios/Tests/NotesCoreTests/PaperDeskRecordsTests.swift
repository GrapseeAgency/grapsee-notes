import Foundation
import XCTest
@testable import NotesCore
final class PaperDeskRecordsTests:XCTestCase{
    func testSharedDeskTagsFromActualPersistedOwner()throws{
        let url=URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("ArtworkFixture/desk-tags-v1.json")
        let raw=try Data(contentsOf:url),j=try XCTUnwrap(JSONSerialization.jsonObject(with:raw) as? [String:Any])
        XCTAssertEqual(paperAssetSHA256(raw),"f900512481f7eda9f6ad7b20737118b6c203e0b536101283ff03cb1afe585a0b")
        for row in j["cases"] as! [[String:Any]]{
            let title=row["title"] as! String,body=row["body"] as! String,tags=row["tags"] as! [String]
            XCTAssertEqual(paperDeskTags(title+"\n"+body),tags)
            let n=Note(id:UUID(),title:title,body:body,updatedAt:Date(),kind:.note,richVersion:1)
            XCTAssertEqual(DeskNoteFact(n).tags,tags)
            let task=Note(id:UUID(),title:title,body:"- [ ] "+body,updatedAt:Date(),kind:.checklist,richVersion:1)
            XCTAssertEqual(DeskNoteFact(task).tags,tags)
        }
        XCTAssertEqual(paperDeskTags("#"+String(repeating:"a",count:139)+" #"+String(repeating:"b",count:140)),["#"+String(repeating:"a",count:139)])
        XCTAssertEqual(paperDeskTags("👋#A #\u{10400} #\u{10428}"),["#a","#\u{10428}"])
    }
    func testActual40FacesOwnedPortableAndDurableWrites()async throws{
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:folder)}
        let notebook=FileNotesStore(url:folder.appendingPathComponent("notes.json"))
        let engine=try PaperDeskRecords(notebook:notebook.url)
        let context=DeskRecordContext.make(now:Date(timeIntervalSince1970:1798761600),zone:TimeZone(secondsFromGMT:0)!)
        print("stage: open");let geometries=await engine.geometry;XCTAssertEqual(geometries.count,40);XCTAssertTrue(geometries.values.allSatisfy{!$0.slots.isEmpty})
        for id in geometries.keys{let f=try await engine.face(id,context);XCTAssertEqual(f.revision,0);XCTAssertFalse(f.face.heading.isEmpty)}
        print("stage: all blank faces");let commands=[DeskCommand(name:"book.put",args:["id":.text("book-1"),"title":.text("River"),"page":.int(25),"total":.int(100)]),DeskCommand(name:"book.choose",args:["id":.text("book-1")]),DeskCommand(name:"daily.mood",args:["day":.text(context.day),"value":.text("Quiet")]),DeskCommand(name:"settings.writing",args:["enabled":.int(1),"goal":.int(80)])]
        print("stage: mutations");let rev=try await engine.mutate(commands,expected:0);XCTAssertEqual(rev,1)
        do{_=try await engine.mutate(commands,expected:0);XCTFail("Stale accepted")}catch{}
        var book=NotesBook(store:notebook);try book.reload();var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Real #Title";draft.body="A real #গল্প body#fragment";let saved=try book.saveEditorDraft(draft,now:Date(timeIntervalSince1970:1798761600))
        print("stage: actual commit");try await engine.reconcile(notebook)
        let fact=DeskNoteFact(saved),current=try await engine.revision()
        let details=try await engine.read("notebook-facts",context:context,extra:["id":.text(fact.id)]);XCTAssertEqual(details.first?["rev"],.text(fact.rev))
        print("stage: export");let bytes=try await engine.exportPortable(expected:current)
        let json=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any]);XCTAssertEqual((json["data"] as? [String:Any])?.count,13)
        let tables=try XCTUnwrap(json["data"] as? [String:Any]);let tags=try XCTUnwrap(tables["note_tags"] as? [[String]])
        XCTAssertEqual(Set(tags.compactMap{$0.last}),Set(["#title","#গল্প"]))
        do{try await engine.restorePortable(bytes,expected:current,notebookOwners:[:]);XCTFail("Foreign owner restored")}catch{}
        let afterReject=try await engine.exportPortable(expected:current);XCTAssertEqual(afterReject,bytes)
        let reopened=try PaperDeskRecords(notebook:notebook.url);let reopenBytes=try await reopened.exportPortable(expected:current);XCTAssertEqual(reopenBytes,bytes)
        print("stage: restore");try await reopened.restorePortable(bytes,expected:current,notebookOwners:[fact.id:fact.rev])
        let later=try await reopened.exportPortable(expected:current+1);XCTAssertEqual(later,bytes)
    }
    func testActualStructuredTaskOwnerCheckboxAndHistory()async throws{
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:folder)}
        let store=FileNotesStore(url:folder.appendingPathComponent("notes.json"))
        let engine=try PaperDeskRecords(notebook:store.url)
        let template=try XCTUnwrap((paperAdditionalTemplates+noteTemplates).first{$0.id=="habit-checklist"})
        let frozen=try XCTUnwrap(PaperDocumentTemplates.prepare(template))
        var d=EditorDraft(note:nil,folderId:nil,kind:.checklist);XCTAssertTrue(d.applyTemplate(frozen))
        XCTAssertEqual(d.kind,.checklist)
        var book=NotesBook(store:store);try book.reload()
        let saved=try book.saveEditorDraft(d);try await engine.reconcile(store)
        let f=DeskNoteFact(saved),context=DeskRecordContext.make(),tasks=try await engine.read("manage-tasks",context:context,extra:["offset":.int(0)])
        let first=try XCTUnwrap(tasks.first),id=try XCTUnwrap(first["id"]?.string)
        XCTAssertTrue(id.hasPrefix(f.id+":"));XCTAssertEqual(first["stage"],.text("unknown"))
        let before=try await engine.revision()
        try await engine.toggleStructuredTask(store,taskID:id,noteID:f.id,noteRevision:f.rev,expected:before)
        let checked=try await engine.read("selected-task",context:context,extra:["id":.text(id)]).first
        XCTAssertEqual(checked?["stage"],.text("done"));XCTAssertNotNil(checked?["doneAt"]?.integer)
        let now=try XCTUnwrap(try store.snapshot().notes.first),next=DeskNoteFact(now),revision=try await engine.revision()
        XCTAssertNotEqual(next.rev,f.rev);XCTAssertTrue(next.tasks.contains{$0.id==id && $0.checked})
        do{try await engine.toggleStructuredTask(store,taskID:id,noteID:f.id,noteRevision:f.rev,expected:revision);XCTFail("Stale owner toggled")}catch{}
        try await engine.toggleStructuredTask(store,taskID:id,noteID:f.id,noteRevision:next.rev,expected:revision)
        let reopened=try await engine.read("selected-task",context:context,extra:["id":.text(id)]).first
        XCTAssertEqual(reopened?["stage"],.text("unknown"));XCTAssertEqual(reopened?["doneAt"],DeskValue.null)
    }

    func testOrdinaryDuplicateRowsStableAcrossEditingStoresAndLedger()async throws{
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:folder)}
        let store=FileNotesStore(url:folder.appendingPathComponent("notes.json"))
        let engine=try PaperDeskRecords(notebook:store.url)
        var book=NotesBook(store:store);try book.reload()
        var d=EditorDraft(note:nil,folderId:nil,kind:.checklist);d.addTask("Duplicate");d.addTask("Duplicate")
        let rows=try XCTUnwrap(d.checklistRows),ids=rows.rows.map(\.id)
        XCTAssertEqual(Set(ids).count,2);XCTAssertTrue(rows.rows.allSatisfy{$0.createdAt != nil})
        let raw=d.body;var history=EditorHistory(d)
        d.moveTask(0,1);XCTAssertEqual(d.body,raw);XCTAssertEqual(d.checklistRows?.rows.map(\.id),Array(ids.reversed()))
        history.replace(d);history.undo();XCTAssertEqual(history.current.checklistRows,rows);history.redo();XCTAssertEqual(history.current,d)
        let oldRows=d.checklistRows;d.editTask(0,text:"Edited");XCTAssertEqual(d.checklistRows?.rows.map(\.id),oldRows?.rows.map(\.id))
        var drStore=EditorDraftStore(url:folder.appendingPathComponent("draft.json"));try drStore.save(d,expected:nil);XCTAssertEqual(try drStore.read(),d)
        let media=EditorMediaCheckpointStore(url:folder.appendingPathComponent("media.json"));let cp=EditorMediaCheckpoint(kind:.image,draft:d,previousSavedDraft:d);try media.save(cp,expected:nil);XCTAssertEqual(try media.read(),cp)
        let recovery=ActiveEditorRecoveryStore(url:folder.appendingPathComponent("recovery.json"));let record=ActiveEditorRecovery(sequence:1,draft:d,explicitBase:d);try recovery.save(record,expected:nil);XCTAssertEqual(try recovery.read(),record)
        let saved=try book.saveEditorDraft(d);try await engine.reconcile(store)
        XCTAssertEqual(saved.checklistRows,d.checklistRows);let owner=DeskNoteFact(saved)
        let data=try Data(contentsOf:store.url),j=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any]);XCTAssertEqual(j["version"] as? Int,13)
        var downgrade=j;downgrade["version"]=12;try JSONSerialization.data(withJSONObject:downgrade).write(to:store.url);XCTAssertThrowsError(try store.read());try data.write(to:store.url)
        let context=DeskRecordContext.make(),actual=try await engine.read("manage-tasks",context:context,extra:["offset":.int(0)])
        XCTAssertEqual(actual.count,2);let id=try XCTUnwrap(actual.first?["id"]?.string);XCTAssertTrue(id.contains(":row:"))
        let before=try await engine.revision();try await engine.toggleStructuredTask(store,taskID:id,noteID:owner.id,noteRevision:owner.rev,expected:before)
        let current=try XCTUnwrap(try store.snapshot().notes.first)
        XCTAssertTrue(current.checklistRows?.rows.contains{$0.completedAt != nil}==true)
        XCTAssertEqual(Set(current.checklistRows!.rows.map(\.id)),Set(ids))
        let next=DeskNoteFact(current),revision=try await engine.revision();let bytes=try await engine.exportPortable(expected:revision)
        try await engine.restoreForNotebook(bytes,expected:revision,store:store)
        XCTAssertEqual(try store.read().first?.checklistRows,current.checklistRows)
        XCTAssertNotEqual(next.rev,owner.rev)
    }

    func testSharedOrdinaryCanonicalFixtureAndInvalidRows()throws{
        let url=URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("ArtworkFixture/ordinary-checklist-fixtures-v1.json")
        let raw=try Data(contentsOf:url),j=try XCTUnwrap(JSONSerialization.jsonObject(with:raw) as? [String:Any])
        XCTAssertEqual(paperAssetSHA256(raw),"1e0b89f6ceff8f68abcc250e219a473b99109ee87fda166f24fa192176248e5f")
        for scenario in j["scenarios"] as! [[String:Any]]{
            let id=try XCTUnwrap(UUID(uuidString:scenario["note"] as! String))
            let body=scenario["body"] as! String,title=scenario["title"] as! String,ms=(scenario["at"] as! NSNumber).int64Value
            var note=Note(id:id,title:title,body:body,updatedAt:Date(timeIntervalSince1970:Double(ms)/1000),archived:(scenario["active"] as! NSNumber).intValue==0,kind:.checklist,richVersion:1)
            if let rows=scenario["rows"] as? [[String:Any]]{
                let data=try JSONSerialization.data(withJSONObject:["version":1,"rows":rows])
                let value=try JSONDecoder().decode(PaperChecklistRows.self,from:data)
                XCTAssertTrue(value.valid(body:body,kind:.checklist,template:nil),scenario["name"] as! String)
                XCTAssertEqual(value.canonicalSHA,scenario["identitySHA"] as? String);note.checklistRows=value
                let newOwner=UUID(uuidString:"00000000-0000-0000-0000-000000000522")!
                let copied=value.copied(owner:newOwner);XCTAssertEqual(copied,value.copied(owner:newOwner))
                XCTAssertTrue(copied.rows.allSatisfy{$0.createdAt==nil && $0.completedAt==nil})
            }
            XCTAssertEqual(DeskNoteFact(note).rev,scenario["revision"] as? String,scenario["name"] as! String)
        }
        for bad in j["invalid"] as! [[String:Any]]{
            let bytes=try JSONSerialization.data(withJSONObject:["version":1,"rows":bad["rows"]!])
            if let value=try? JSONDecoder().decode(PaperChecklistRows.self,from:bytes){XCTAssertFalse(value.valid(body:bad["body"] as! String,kind:.checklist,template:nil))}
        }
    }

}
