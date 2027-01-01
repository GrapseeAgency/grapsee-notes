import XCTest
import Foundation
@testable import NotesCore

final class PaperPortableVisualTests:XCTestCase{
    private func art(_ label:String="Winter")throws->PaperVisual{
        let bytes=try XCTUnwrap(Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg=="))
        let sha=paperAssetSHA256(bytes)
        return try PaperVisual(.init(sourceSha256:sha,displaySha256:sha,sourceType:.png,sourceWidth:2,sourceHeight:3,displayWidth:2,displayHeight:3,frameCount:1,sourceAssetId:"winter:test",alt:label),source:bytes,display:bytes)
    }
    func testReachableOnceAllRolesHistoryDraftMediaJournalAndDowngrade()throws{
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        let a=try art();XCTAssertTrue(draft.insertVisual(a));XCTAssertTrue(draft.validContent)
        draft.coverVisual=a;draft.paperVisual=a;XCTAssertTrue(draft.validStructure)
        var book=NotesBook(store:FileNotesStore(url:root.appendingPathComponent("book")));try book.reload()
        let original=try book.saveEditorDraft(draft);var edit=EditorDraft(note:original,folderId:nil,kind:.note)
        edit.title="Read later";XCTAssertTrue(edit.insertVisual(try art("Ocean")));let items=try XCTUnwrap(edit.inlineVisuals)
        XCTAssertTrue(edit.moveVisual(items[1].id,by:-1));XCTAssertEqual(edit.inlineVisuals?.first?.visual.record.alt,"Ocean")
        var history=EditorHistory(edit);var removed=edit;XCTAssertTrue(removed.removeVisual(items[1].id));history.replace(removed);history.undo();XCTAssertEqual(history.current,edit)
        let d=EditorDraftStore(url:root.appendingPathComponent("draft"));try d.save(edit,expected:nil);XCTAssertEqual(try d.read(),edit)
        let m=EditorMediaCheckpointStore(url:root.appendingPathComponent("media")),mc=EditorMediaCheckpoint(kind:.image,draft:edit,previousSavedDraft:draft)
        try m.save(mc,expected:nil);XCTAssertEqual(try m.read(),mc)
        let j=ActiveEditorRecoveryStore(url:root.appendingPathComponent("journal")),rc=ActiveEditorRecovery(sequence:1,draft:edit,explicitBase:draft)
        try j.save(rc,expected:nil);XCTAssertEqual(try j.read(),rc)
        let updated=try book.saveEditorDraft(edit);let snap=try book.store.snapshot()
        XCTAssertEqual(snap.notes.first,updated);XCTAssertEqual(snap.revisions.first?.note,original)
        for (u,version,read) in [(book.store.url,12,{_=try book.store.snapshot()}),(d.url,10,{_=try d.read()}),(m.url,10,{_=try m.read()}),(j.url,2,{_=try j.read()})] as [(URL,Int,()throws->Void)]{
            let raw=try Data(contentsOf:u)
            let obj=try XCTUnwrap(JSONSerialization.jsonObject(with:raw) as? [String:Any])
            let table=try XCTUnwrap(obj["visualAssets"] as? [String:String])
            XCTAssertEqual(obj["version"] as? Int,version);XCTAssertEqual(table,[a.record.sourceSha256:a.source.base64EncodedString()])
            func reject(_ f:(inout [String:Any])->Void)throws{
                var bad=obj;f(&bad);try JSONSerialization.data(withJSONObject:bad).write(to:u);XCTAssertThrowsError(try read());try raw.write(to:u)
            }
            try reject{$0["version"]=version-1};try reject{$0["visualAssets"]=[String:String]()};try reject{$0["visualAssets"]=NSNull()}
            try reject{var t=table;t[String(repeating:"0",count:64)]="AA==";$0["visualAssets"]=t}
        }
        XCTAssertEqual(try book.store.snapshot(),snap)
    }
    func testOwnedRelabelReplaceAndMoveRejectStaleEdits()throws{
        let template=try XCTUnwrap(PaperDocumentTemplates.prepare(try XCTUnwrap(paperAdditionalTemplates.first{$0.id=="paper-meeting-notes"})))
        var d=EditorDraft(note:nil,folderId:nil,kind:.note);XCTAssertTrue(d.applyTemplate(template))
        let group=try XCTUnwrap(d.templatePresentation?.groups.first),a=try art()
        XCTAssertTrue(d.insertVisual(a));let first=try XCTUnwrap(d.inlineVisuals?.first)
        XCTAssertNil(a.relabel(String(repeating:"x",count:241)));XCTAssertNil(a.relabel("bad\nlabel"))
        let retitled=try XCTUnwrap(a.relabel("Winter: selected kitten"));XCTAssertEqual(retitled.source,a.source)
        XCTAssertTrue(d.changeVisual(first,to:retitled,anchorKind:"group",anchorID:group.id))
        XCTAssertFalse(d.changeVisual(first,to:a,anchorKind:"end",anchorID:nil));let current=try XCTUnwrap(d.inlineVisuals?.first)
        XCTAssertEqual(current.id,first.id);XCTAssertEqual(current.visual.record.alt,"Winter: selected kitten")
        XCTAssertFalse(d.changeVisual(current,to:a,anchorKind:"group",anchorID:UUID().uuidString.lowercased()))
        XCTAssertTrue(d.changeVisual(current,to:a,anchorKind:"end",anchorID:nil));XCTAssertEqual(d.inlineVisuals,[first])
    }
    func testActualCrossPlatformSnowboardingKittenWire()throws{
        let u=URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("ArtworkFixture/portable-visual-v1.json")
        let fixture=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:u)) as? [String:Any])
        let source=try XCTUnwrap(fixture["visualAssets"] as? [String:String]),delta=try XCTUnwrap(fixture["noteDeltaForTest"] as? [String:Any])
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        var b=NotesBook(store:FileNotesStore(url:root));try b.reload()
        var first=EditorDraft(note:nil,folderId:nil,kind:.note);first.title="Winter"
        _=try b.saveEditorDraft(first)
        var object=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:root)) as? [String:Any]),notes=try XCTUnwrap(object["notes"] as? [[String:Any]])
        for (k,v) in delta{notes[0][k]=v};object["notes"]=notes;object["visualAssets"]=source;object["version"]=12
        try JSONSerialization.data(withJSONObject:object).write(to:root)
        let saved=try XCTUnwrap(try b.store.snapshot().notes.first)
        XCTAssertEqual(saved.inlineVisuals?.first?.visual.source.count,59470);XCTAssertEqual(saved.coverVisual?.record.sourceWidth,220);XCTAssertEqual(saved.paperVisual?.record.sourceHeight,216)
        XCTAssertEqual(saved.inlineVisuals?.first?.visual.source,saved.coverVisual?.source)
    }
    func testAnchorsStayWithFieldAndUnusedAnchorsFallBackToEnd()throws{
        let t=try XCTUnwrap(paperAdditionalTemplates.first{$0.id=="paper-meeting-notes"})
        let frozen=try XCTUnwrap(PaperDocumentTemplates.prepare(t)),a=try art()
        var d=EditorDraft(note:nil,folderId:nil,kind:.note);XCTAssertTrue(d.applyTemplate(frozen))
        let model=try XCTUnwrap(d.templatePresentation),field=try XCTUnwrap(model.groups.first?.fields.first?.id)
        XCTAssertFalse(d.insertVisual(a,at:"field",id:"missing"))
        XCTAssertTrue(d.insertVisual(a,at:"field",id:field));XCTAssertTrue(d.insertVisual(a))
        XCTAssertEqual(paperVisuals(at:"field",id:field,items:d.inlineVisuals,model:model).count,1)
        XCTAssertEqual(paperVisuals(at:"end",id:nil,items:d.inlineVisuals,model:model).count,1)
        XCTAssertEqual(paperVisuals(at:"end",id:nil,items:d.inlineVisuals,model:model.detached()).count,2)
    }
}
