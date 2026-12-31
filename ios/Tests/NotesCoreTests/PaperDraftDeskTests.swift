import Foundation
import XCTest
@testable import NotesCore

final class PaperDraftDeskTests:XCTestCase{
    private func fixture()throws->(URL,FileNotesStore,EditorDraftStore,EditorMediaCheckpointStore){
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        return(directory,FileNotesStore(url:directory.appendingPathComponent("notes.json")),
               EditorDraftStore(url:directory.appendingPathComponent("editor-draft.json")),
               EditorMediaCheckpointStore(url:directory.appendingPathComponent("editor-handoff.json")))
    }
    func testActualLoadIncarnationRejectsObsoleteOrCanceledStartAndPublication(){
        let root=UUID(),old=PaperDraftDeskLoadKey(root:root,refresh:UUID())
        let fresh=PaperDraftDeskLoadKey(root:root,refresh:UUID())
        let replacedRoot=PaperDraftDeskLoadKey(root:UUID(),refresh:fresh.refresh)
        let token=UUID(),replacement=UUID()
        XCTAssertFalse(old.mayBegin(current:fresh,opening:false,cancelled:false))
        XCTAssertFalse(fresh.mayBegin(current:fresh,opening:false,cancelled:true))
        XCTAssertFalse(fresh.mayBegin(current:replacedRoot,opening:false,cancelled:false))
        XCTAssertFalse(fresh.mayBegin(current:fresh,opening:true,cancelled:false))
        XCTAssertTrue(fresh.mayBegin(current:fresh,opening:false,cancelled:false))
        XCTAssertFalse(old.mayPublish(current:fresh,token:token,owner:token,active:true,cancelled:false))
        XCTAssertFalse(fresh.mayPublish(current:fresh,token:token,owner:replacement,active:true,cancelled:false))
        XCTAssertFalse(fresh.mayPublish(current:fresh,token:token,owner:token,active:false,cancelled:false))
        XCTAssertFalse(fresh.mayPublish(current:fresh,token:token,owner:token,active:true,cancelled:true))
        XCTAssertFalse(fresh.mayPublish(current:replacedRoot,token:token,owner:token,active:true,cancelled:false))
        XCTAssertTrue(fresh.mayPublish(current:fresh,token:token,owner:token,active:true,cancelled:false))
        XCTAssertFalse(fresh.isReady(completed:old,loading:false))
        XCTAssertFalse(replacedRoot.isReady(completed:fresh,loading:false))
        XCTAssertFalse(fresh.isReady(completed:nil,loading:false))
        XCTAssertFalse(fresh.isReady(completed:fresh,loading:true))
        XCTAssertTrue(fresh.isReady(completed:fresh,loading:false))
    }
    func testDeskReadAndNewWithoutAStoredCopyIsNonMutating()throws{
        let (directory,notebook,drafts,media)=try fixture()
        defer{try? FileManager.default.removeItem(at:directory)}
        let empty=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        XCTAssertTrue(empty.mayStartNew);XCTAssertEqual(empty.primaryAction,.new)
        XCTAssertNil(empty.saved);XCTAssertNil(empty.media)
        guard case .new=try verifyPaperDraftDeskAction(.new,expected:empty,notebook:notebook,drafts:drafts,media:media) else{return XCTFail("Real new decision")}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath:directory.path),[])
        var explicit=EditorDraft(note:nil,folderId:nil,kind:.note)
        explicit.title="New local draft";explicit.body="Actual writing"
        try drafts.save(explicit,expected:nil)
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.new,expected:empty,notebook:notebook,drafts:drafts,media:media))
        XCTAssertEqual(try drafts.read(),explicit)
    }
    func testExactSavedCandidateAndSameIDChangedBytesRejectStaleResume()throws{
        let (directory,notebook,drafts,media)=try fixture()
        defer{try? FileManager.default.removeItem(at:directory)}
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.title="Saved";draft.body="One two বাংলা"
        try drafts.save(draft,expected:nil)
        let before=try Data(contentsOf:drafts.url)
        let displayed=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        XCTAssertTrue(displayed.mayResumeSaved);XCTAssertFalse(displayed.mayStartNew);XCTAssertEqual(displayed.primaryAction,.resumeSaved)
        XCTAssertEqual(PaperDraftDeskSnapshot.wordCount(draft),3)
        guard case .saved(let actual)=try verifyPaperDraftDeskAction(.resumeSaved,expected:displayed,notebook:notebook,drafts:drafts,media:media)
        else{return XCTFail("Real saved draft must resume")}
        XCTAssertEqual(actual,draft);XCTAssertEqual(try Data(contentsOf:drafts.url),before)
        // Even a validated differently formatted file represents changed
        // exact displayed bytes; don't substitute it silently.
        let object=try JSONSerialization.jsonObject(with:before)
        let differentlyEncoded=try JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys])
        XCTAssertNotEqual(before,differentlyEncoded)
        try differentlyEncoded.write(to:drafts.url,options:.atomic)
        XCTAssertEqual(try drafts.read(),draft)
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.resumeSaved,expected:displayed,notebook:notebook,drafts:drafts,media:media))
        XCTAssertEqual(try Data(contentsOf:drafts.url),differentlyEncoded)
        let current=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        var newer=draft;newer.body="Different same-ID body"
        try drafts.save(newer,expected:draft)
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.resumeSaved,expected:current,notebook:notebook,drafts:drafts,media:media))
        XCTAssertEqual(try drafts.read(),newer)
    }
    func testInterruptedMediaTakesPrecedenceAndBothIndependentRecordsRemainExact()throws{
        let (directory,notebook,drafts,media)=try fixture()
        defer{try? FileManager.default.removeItem(at:directory)}
        var saved=EditorDraft(note:nil,folderId:nil,kind:.note)
        saved.title="Independent saved";saved.body="Keep this exact text"
        try drafts.save(saved,expected:nil)
        var recovering=EditorDraft(note:nil,folderId:nil,kind:.note)
        recovering.title="Interrupted";recovering.body="Another actual owner"
        let checkpoint=EditorMediaCheckpoint(kind:.image,draft:recovering,previousSavedDraft:saved)
        try media.save(checkpoint,expected:nil)
        let draftBytes=try Data(contentsOf:drafts.url),mediaBytes=try Data(contentsOf:media.url)
        let two=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        XCTAssertEqual(two.saved,saved);XCTAssertEqual(two.media,checkpoint)
        XCTAssertTrue(two.hasProtectedMedia);XCTAssertFalse(two.mayResumeSaved);XCTAssertFalse(two.mayStartNew);XCTAssertEqual(two.primaryAction,.reviewMedia)
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.resumeSaved,expected:two,notebook:notebook,drafts:drafts,media:media))
        guard case .media(let actual)=try verifyPaperDraftDeskAction(.reviewMedia,expected:two,notebook:notebook,drafts:drafts,media:media)
        else{return XCTFail("Real interrupted owner")}
        XCTAssertEqual(actual,checkpoint)
        XCTAssertEqual(try Data(contentsOf:drafts.url),draftBytes)
        XCTAssertEqual(try Data(contentsOf:media.url),mediaBytes)
        try media.discard(expected:checkpoint)
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.reviewMedia,expected:two,notebook:notebook,drafts:drafts,media:media))
        let clear=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        XCTAssertTrue(clear.mayResumeSaved);XCTAssertEqual(try Data(contentsOf:drafts.url),draftBytes)
    }
    func testCommittedDuplicatesAreTruthfulWithoutDeletingEitherFileAndCorruptionFailsClosed()throws{
        let (directory,notebook,drafts,media)=try fixture()
        defer{try? FileManager.default.removeItem(at:directory)}
        var book=NotesBook(store:notebook);try book.reload()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.title="Committed";draft.body="Actual durable body"
        let note=try book.saveEditorDraft(draft)
        XCTAssertTrue(draft.matchesCommitted(note))
        try drafts.save(draft,expected:nil)
        let checkpoint=EditorMediaCheckpoint(kind:.scan,draft:draft,previousSavedDraft:draft)
        try media.save(checkpoint,expected:nil)
        let draftBytes=try Data(contentsOf:drafts.url),mediaBytes=try Data(contentsOf:media.url)
        let duplicate=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        XCTAssertTrue(duplicate.savedMatchesCommitted);XCTAssertTrue(duplicate.mediaMatchesCommitted)
        XCTAssertFalse(duplicate.hasProtectedMedia);XCTAssertFalse(duplicate.mayResumeSaved);XCTAssertFalse(duplicate.mayStartNew);XCTAssertEqual(duplicate.primaryAction,.openCommittedSaved)
        guard case .committed(let id)=try verifyPaperDraftDeskAction(.openCommittedSaved,expected:duplicate,notebook:notebook,drafts:drafts,media:media)
        else{return XCTFail("Real committed note route")}
        XCTAssertEqual(id,note.id)
        XCTAssertEqual(try Data(contentsOf:drafts.url),draftBytes)
        XCTAssertEqual(try Data(contentsOf:media.url),mediaBytes)
        let corrupt=Data("{\"version\":".utf8)
        try corrupt.write(to:media.url,options:.atomic)
        XCTAssertThrowsError(try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media))
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.openCommittedSaved,expected:duplicate,notebook:notebook,drafts:drafts,media:media))
        XCTAssertEqual(try Data(contentsOf:drafts.url),draftBytes);XCTAssertEqual(try Data(contentsOf:media.url),corrupt)
    }
    func testWidgetWordLikeCountForActualMultilingualVisibleWriting(){
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        for (body,count) in [("A é 👩‍👩‍👧‍👦",2),("বাংলা বসন্ত",2),("🪴 !!!",0),("Blue paper\nCafé garden",4)]{
            draft.body=body
            XCTAssertEqual(PaperDraftDeskSnapshot.wordCount(draft),count,body)
        }
        #if !canImport(Darwin)
        // Linux's declared host fallback; native CJK dictionary behavior may
        // differ across platforms and is not a fabricated Apple test.
        for (body,count) in [("東京",1),("猫。犬",2)]{
            draft.body=body;XCTAssertEqual(PaperDraftDeskSnapshot.wordCount(draft),count)
        }
        #endif
    }
    func testLargeActualDraftSnapshotComputesBoundedPreviewWithoutChangingBytes()throws{
        let (directory,notebook,drafts,media)=try fixture()
        defer{try? FileManager.default.removeItem(at:directory)}
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.title="Long actual draft"
        draft.body=String(repeating:"Blue garden ",count:20_000)
        try drafts.save(draft,expected:nil)
        let bytes=try Data(contentsOf:drafts.url)
        let snapshot=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        XCTAssertEqual(snapshot.savedMetrics?.words,40_000)
        XCTAssertEqual(snapshot.savedMetrics?.characters,draft.body.count)
        XCTAssertEqual(snapshot.savedMetrics?.preview,String(draft.body.prefix(160)))
        XCTAssertEqual(snapshot.saved?.body,draft.body)
        XCTAssertEqual(try Data(contentsOf:drafts.url),bytes)
    }
    func testActualChecklistWordCountExcludesStoragePrefixesAndIncludesProse()throws{
        var draft=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        draft.body="- [ ] One two\n- [x] বাংলা note\nOrdinary line"
        XCTAssertEqual(PaperDraftDeskSnapshot.wordCount(draft),6)
        XCTAssertEqual(PaperDraftDeskSnapshot.visibleBody(draft),"One two\nবাংলা note\nOrdinary line")
    }
}
