import XCTest
import Foundation
@testable import NotesCore

final class PaperStructuredDocumentsTests:XCTestCase{
  private let now=Date(timeIntervalSince1970:1_799_040_100)
  private func setup(_ id:String)throws->(NoteTemplate,EditorDraft){
    let t=try XCTUnwrap((paperAdditionalTemplates+noteTemplates).first{$0.id==id})
    let frozen=try XCTUnwrap(PaperDocumentTemplates.prepare(t,at:now,zone:TimeZone(secondsFromGMT:0)!))
    var d=EditorDraft(note:nil,folderId:nil,kind:.note);XCTAssertTrue(d.applyTemplate(frozen))
    return(frozen,d)
  }
  func testAll25ProjectionRealDurableRestoreAndClassicOrdinary()throws{
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:root)}
    var book=NotesBook(store:.init(url:root.appendingPathComponent("notes")));try book.reload()
    XCTAssertEqual(PaperDocumentTemplates.catalog.count,25)
    for d in PaperDocumentTemplates.catalog.values{
      let (frozen,draft)=try setup(d.id),p=try XCTUnwrap(frozen.preparedPaper)
      XCTAssertEqual(p,draft.templatePresentation);XCTAssertEqual(draft.richRuns,d.initialRuns)
      XCTAssertTrue(draft.body.utf16.elementsEqual(d.initialBody.utf16))
      let ranges=try XCTUnwrap(p.fieldRanges(body:draft.body))
      XCTAssertEqual(ranges.count,p.groups.reduce(0){$0+$1.fields.count})
      let note=try book.saveEditorDraft(draft,now:now);XCTAssertEqual(note.templatePresentation,p)
    }
    let(_,classic)=try setup("meeting-notes");XCTAssertNil(classic.templatePresentation)
    XCTAssertEqual(try book.store.snapshot().notes.count,25)
    XCTAssertEqual(Set(try book.store.snapshot().notes.compactMap{$0.templatePresentation?.templateId}).count,25)
  }
  func testEditorFieldsUnicodeRunsHistoryAndDowngrade()throws{
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:root)}
    let(frozen,base)=try setup("paper-weekly-planner")
    var draft=base
    let p=try XCTUnwrap(draft.templatePresentation),id=try XCTUnwrap(p.groups.first?.fields.first?.id)
    let originalRange=try XCTUnwrap(p.fieldRanges(body:draft.body)?[id])
    let old=(draft.body as NSString).substring(with:originalRange)
    var h=EditorHistory(draft)
    XCTAssertFalse(draft.replacePaperField(id:id,expected:"stale",newValue:"incorrect"))
    XCTAssertTrue(draft.replacePaperField(id:id,expected:old,newValue:"সকাল 🐈\nMonday\n"));XCTAssertTrue(draft.validStructure)
    XCTAssertEqual(draft.templatePresentation?.groups.first?.fields.first?.lineCount,3)
    h.replace(draft);h.undo();XCTAssertEqual(h.current,base);h.redo();XCTAssertEqual(draft,h.current)
    var unrelated=draft;unrelated.replaceText("A completely different body");XCTAssertEqual(unrelated.templatePresentation?.layoutAttached,false);XCTAssertTrue(unrelated.validStructure)
    var retained=EditorDraft(note:nil,folderId:nil,kind:.note);retained.title="Personal";_ = retained.selectPaperCover(9)
    XCTAssertFalse(retained.applyTemplate(frozen));XCTAssertTrue(retained.applyTemplate(frozen,replaceConfirmed:true));XCTAssertEqual(retained.paperCoverIndex,9)
    let drafts=EditorDraftStore(url:root.appendingPathComponent("draft"));try drafts.save(draft,expected:nil);XCTAssertEqual(try drafts.read(),draft)
    let media=EditorMediaCheckpointStore(url:root.appendingPathComponent("media")), checkpoint=EditorMediaCheckpoint(kind:.cover,draft:draft,previousSavedDraft:draft)
    try media.save(checkpoint,expected:nil);XCTAssertEqual(try media.read(),checkpoint)
    let journals=ActiveEditorRecoveryStore(url:root.appendingPathComponent("journal"))
    let journal=ActiveEditorRecovery(sequence:1,draft:draft,explicitBase:base);try journals.save(journal,expected:nil);XCTAssertEqual(try journals.read(),journal)
    var book=NotesBook(store:.init(url:root.appendingPathComponent("book")));try book.reload()
    let note=try book.saveEditorDraft(draft,now:now);var edit=EditorDraft(note:note,folderId:nil,kind:.note)
    XCTAssertTrue(edit.replacePaperField(id:id,expected:"সকাল 🐈\nMonday\n",newValue:"Tuesday"))
    let final=try book.saveEditorDraft(edit);XCTAssertEqual(try book.store.snapshot().revisions.first?.note,note)
    XCTAssertEqual(final.templatePresentation,edit.templatePresentation)
    func downgrade(_ u:URL,_ from:Int,_ to:Int,_ read:()throws->Void)throws{
      let raw=try Data(contentsOf:u);var j=try XCTUnwrap(JSONSerialization.jsonObject(with:raw) as? [String:Any]);XCTAssertEqual(j["version"] as? Int,from);j["version"]=to
      try JSONSerialization.data(withJSONObject:j).write(to:u,options:.atomic);XCTAssertThrowsError(try read());try raw.write(to:u,options:.atomic)
    }
    try downgrade(book.store.url,12,11){_=try book.store.read()};try downgrade(drafts.url,10,9){_=try drafts.read()}
    try downgrade(media.url,10,9){_=try media.read()};try downgrade(journals.url,2,1){_=try journals.read()}
  }
  func testReadingRowsAreUserControlledAndUndoRestoresAllFields()throws{
    var(_,d)=try setup("paper-reading-log");let initial=d
    let old=try XCTUnwrap(d.templatePresentation)
    XCTAssertTrue(d.addPaperBook(expected:old));let added=try XCTUnwrap(d.templatePresentation?.groups.last)
    let ranges=try XCTUnwrap(d.templatePresentation?.fieldRanges(body:d.body))
    let field=try XCTUnwrap(added.fields.first);XCTAssertEqual(ranges[field.id]?.length,0)
    XCTAssertTrue(d.replacePaperField(id:field.id,expected:"",newValue:"My actual book"))
    let p=try XCTUnwrap(d.templatePresentation);var h=EditorHistory(d);let written=d
    XCTAssertTrue(d.removePaperBook(id:added.id,expected:p));h.replace(d);h.undo();XCTAssertEqual(h.current,written)
    XCTAssertEqual(d.body,initial.body);XCTAssertEqual(d.templatePresentation,old)
  }
  func testRatingAndMonthStartUnmarkedAndPersistActualChoice()throws{
    for id in ["paper-habit-tracker","paper-reading-log"]{
      var(_,d)=try setup(id);var p=try XCTUnwrap(d.templatePresentation)
      XCTAssertTrue(p.ratings.isEmpty);XCTAssertTrue(p.completedDates.isEmpty)
      if let m=p.selectedMonth{p.completedDates=[m+"-01"]}else{
        XCTAssertEqual(p.groups.count,3);p.ratings[p.groups[1].id]=4
      }
      d.templatePresentation=p;XCTAssertTrue(d.validStructure)
      let copy=try JSONDecoder().decode(EditorDraft.self,from:JSONEncoder().encode(d))
      XCTAssertEqual(copy.templatePresentation,p)
    }
  }
}
