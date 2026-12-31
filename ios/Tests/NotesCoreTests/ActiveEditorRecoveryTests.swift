import Foundation
import XCTest
@testable import NotesCore

final class ActiveEditorRecoveryTests:XCTestCase {
    private var dir:URL!
    override func setUpWithError()throws{
        dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    }
    override func tearDownWithError()throws{try FileManager.default.removeItem(at:dir)}
    private func store(max:Int=activeEditorRecoveryMaxBytes)->ActiveEditorRecoveryStore {
        ActiveEditorRecoveryStore(url:dir.appendingPathComponent("editor-active-recovery.json"),maximumBytes:max)
    }

    func testRealJournalWriteClaimReopenAndSavePreserveExplicitAndMediaFiles()throws{
        let bookURL=dir.appendingPathComponent("book.json"),draftURL=dir.appendingPathComponent("saved.json"),mediaURL=dir.appendingPathComponent("media.json")
        let bookStore=FileNotesStore(url:bookURL)
        var book=NotesBook(store:bookStore);try book.reload()
        let original=try book.save(id:nil,title:"Saved",body:"Original")
        var explicit=EditorDraft(note:nil,folderId:nil,kind:.note);explicit.title="Private explicit";explicit.body="Keep"
        let drafts=EditorDraftStore(url:draftURL);try drafts.save(explicit,expected:nil)
        let media=EditorMediaCheckpoint(kind:.file,draft:explicit,previousSavedDraft:explicit)
        let checkpoints=EditorMediaCheckpointStore(url:mediaURL);try checkpoints.save(media,expected:nil)
        let b=try Data(contentsOf:bookURL),d=try Data(contentsOf:draftURL),m=try Data(contentsOf:mediaURL)
        let s=store();XCTAssertNil(try s.read())
        var edit=EditorDraft(note:original,folderId:original.folderId,kind:original.kind)
        edit.body="Unsaved বাংলা 🪴"
        let first=ActiveEditorRecovery(sequence:1,draft:edit,explicitBase:explicit,mediaBaseID:media.id)
        try s.save(first,expected:nil)
        XCTAssertEqual(try store().read(),first);XCTAssertEqual(first.baseStatus(in:try bookStore.snapshot()),.editable)
        XCTAssertEqual(try Data(contentsOf:bookURL),b);XCTAssertEqual(try Data(contentsOf:draftURL),d);XCTAssertEqual(try Data(contentsOf:mediaURL),m)
        edit.body="Latest"
        let next=ActiveEditorRecovery(sessionID:first.sessionID,sequence:2,draft:edit,explicitBase:explicit,mediaBaseID:media.id)
        try s.save(next,expected:first)
        XCTAssertThrowsError(try s.save(first,expected:next))
        XCTAssertThrowsError(try s.save(first,expected:nil))
        let claimed=try store().claim(expected:next,newSessionID:UUID())
        XCTAssertEqual(claimed.sequence,next.sequence);XCTAssertEqual(claimed.draft,next.draft)
        XCTAssertThrowsError(try s.discard(expected:next))
        XCTAssertThrowsError(try s.save(next,expected:claimed))
        edit.body="Final before actual Save"
        let latest=ActiveEditorRecovery(sessionID:claimed.sessionID,sequence:3,draft:edit,explicitBase:explicit,mediaBaseID:media.id)
        try s.save(latest,expected:claimed)
        let saved=try book.saveEditorDraft(latest.draft)
        XCTAssertEqual(saved.body,edit.body)
        XCTAssertEqual(latest.baseStatus(in:try bookStore.snapshot()),.alreadyCommitted)
        XCTAssertEqual(try store().read(),latest)
        try s.discard(expected:latest);XCTAssertNil(try store().read())
        XCTAssertEqual(try Data(contentsOf:draftURL),d);XCTAssertEqual(try Data(contentsOf:mediaURL),m)
    }

    func testOriginalViewOnlyIsEditableButNewerContentAndDeletedAreConflict()throws{
        let bookStore=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:bookStore);try book.reload()
        let note=try book.save(id:nil,title:"Saved",body:"Original")
        var edit=EditorDraft(note:note,folderId:note.folderId,kind:note.kind);edit.body="Unsaved"
        let entry=ActiveEditorRecovery(sequence:1,draft:edit)
        let s=store();try s.save(entry,expected:nil)
        try book.markViewed(id:note.id,now:Date(timeIntervalSince1970:2_000_000_000))
        XCTAssertEqual(entry.baseStatus(in:try bookStore.snapshot()),.editable)
        _=try book.save(id:note.id,title:"Newer writer",body:"Changed")
        XCTAssertEqual(entry.baseStatus(in:try bookStore.snapshot()),.conflict)
        XCTAssertThrowsError(try book.saveEditorDraft(entry.draft))
        XCTAssertEqual(try store().read(),entry)
        try book.delete(id:note.id)
        XCTAssertEqual(entry.baseStatus(in:try bookStore.snapshot()),.conflict)
        XCTAssertEqual(try store().read(),entry)
    }

    func testOverLimitCorruptAndMismatchedOwnersPreserveExactLastCopy()throws{
        let s=store(max:8192)
        var edit=EditorDraft(note:nil,folderId:nil,kind:.note);edit.title="Private";edit.body="Keep"
        let initial=ActiveEditorRecovery(sequence:1,draft:edit)
        try s.save(initial,expected:nil)
        let raw=try Data(contentsOf:s.url)
        edit.body=String(repeating:"x",count:40_000)
        let oversized=ActiveEditorRecovery(sessionID:initial.sessionID,sequence:2,draft:edit)
        XCTAssertThrowsError(try s.save(oversized,expected:initial)){
            XCTAssertEqual($0 as? ActiveEditorRecoveryError,.limit)
        }
        XCTAssertEqual(try Data(contentsOf:s.url),raw)
        let other=ActiveEditorRecovery(sessionID:initial.sessionID,sequence:2,draft:EditorDraft(note:nil,folderId:nil,kind:.note))
        XCTAssertThrowsError(try s.save(other,expected:initial))
        let changedOwner=ActiveEditorRecovery(sequence:2,draft:initial.draft)
        XCTAssertThrowsError(try s.save(changedOwner,expected:initial))
        let corrupt=raw+Data([0])
        try corrupt.write(to:s.url)
        XCTAssertThrowsError(try s.read());XCTAssertThrowsError(try s.save(initial,expected:nil));XCTAssertThrowsError(try s.discard(expected:initial))
        XCTAssertEqual(try Data(contentsOf:s.url),corrupt)
        try raw.write(to:s.url);try s.discard(expected:initial)
        XCTAssertNil(try s.read())
    }
    func testExactObservedBytesAndIndependentOfferOwners()throws{
        let bookStore=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:bookStore);try book.reload()
        _=try book.save(id:nil,title:"Original",body:"Unrelated")
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("saved.json"))
        let media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json"))
        var explicit=EditorDraft(note:nil,folderId:nil,kind:.note);explicit.title="Separate";explicit.body="Keep saved"
        try drafts.save(explicit,expected:nil)
        let savedRaw=try Data(contentsOf:drafts.url)
        var edited=EditorDraft(note:nil,folderId:nil,kind:.note);edited.title="Cafe\u{0301}";edited.body="বাংলা"
        let s=store(),record=ActiveEditorRecovery(sequence:1,draft:edited)
        let observed=try s.checkpoint(record,expected:nil)
        let offer=try XCTUnwrap(inspectActiveEditorRecovery(notebook:bookStore,drafts:drafts,media:media,recovery:s))
        XCTAssertEqual(offer.observation,observed);XCTAssertNil(offer.previousExplicit);XCTAssertFalse(offer.hasSeparateMedia)
        // Same semantic JSON and same session/sequence, different stored
        // bytes. A retired rendered offer cannot claim or delete this record.
        let text=try XCTUnwrap(String(data:observed.bytes,encoding:.utf8))
        let rewritten=Data((" "+text).utf8)
        try rewritten.write(to:s.url,options:.atomic)
        XCTAssertEqual(try s.read(),record);XCTAssertNotEqual(try s.observation()!.bytes,observed.bytes)
        XCTAssertThrowsError(try s.discard(observed:observed))
        XCTAssertThrowsError(try claimActiveEditorRecovery(expected:offer,notebook:bookStore,drafts:drafts,media:media,recovery:s,newSessionID:UUID()))
        XCTAssertEqual(try Data(contentsOf:s.url),rewritten)
        let current=try XCTUnwrap(inspectActiveEditorRecovery(notebook:bookStore,drafts:drafts,media:media,recovery:s))
        let active=try claimActiveEditorRecovery(expected:current,notebook:bookStore,drafts:drafts,media:media,recovery:s,newSessionID:UUID())
        XCTAssertNotEqual(active.record.sessionID,record.sessionID);XCTAssertEqual(active.record.draft,edited)
        XCTAssertEqual(try Data(contentsOf:drafts.url),savedRaw)
        let interruption=EditorMediaCheckpoint(kind:.cover,draft:explicit,previousSavedDraft:explicit)
        try media.save(interruption,expected:nil)
        let mediaRaw=try Data(contentsOf:media.url)
        let both=try XCTUnwrap(inspectActiveEditorRecovery(notebook:bookStore,drafts:drafts,media:media,recovery:s))
        XCTAssertTrue(both.hasSeparateMedia);XCTAssertNil(both.previousMedia)
        guard case .media(let actual,let committed)=try inspectOpeningActiveRecovery(notebook:bookStore,drafts:drafts,media:media,recovery:s) else{return XCTFail("Actual existing media recovery should lead")}
        XCTAssertNil(committed);XCTAssertEqual(actual.checkpoint,interruption);XCTAssertEqual(actual.rawSHA256,paperAssetSHA256(mediaRaw));XCTAssertEqual(try s.observation(),active)
        let desk=try readPaperDraftDesk(notebook:bookStore,drafts:drafts,media:media,recovery:s)
        XCTAssertEqual(desk.primaryAction,.reviewMedia);XCTAssertFalse(desk.mayStartNew)
        guard case .recovery(let review)=try verifyPaperDraftDeskAction(.reviewRecovery,expected:desk,notebook:bookStore,drafts:drafts,media:media,recovery:s)
        else{return XCTFail("Actual separate active-copy review unavailable")}
        XCTAssertEqual(review,both)
        XCTAssertThrowsError(try claimActiveEditorRecovery(expected:both,notebook:bookStore,drafts:drafts,media:media,recovery:s,newSessionID:UUID()))
        try discardActiveEditorRecovery(expected:both,notebook:bookStore,drafts:drafts,media:media,recovery:s)
        XCTAssertNil(try s.read());XCTAssertEqual(try Data(contentsOf:drafts.url),savedRaw);XCTAssertEqual(try Data(contentsOf:media.url),mediaRaw)
    }

    @MainActor func testSerializedWriterLatestStickerOnlyAndOlderOwnerKept()async throws{
        let s=store(),initial=EditorDraft(note:nil,folderId:nil,kind:.note)
        let writer=ActiveEditorRecoverySession(store:s,initial:initial,explicitBase:nil,mediaBaseID:nil)
        var caret=initial;caret.selectionLocation=0;writer.observe(caret)
        XCTAssertEqual(writer.protection,.idle);XCTAssertNil(try s.read())
        var edited=initial
        // Exact genuine RGBA PNG already used in the model's native-format
        // codec regression; no sample widget or app artwork inserted.
        let raw=try XCTUnwrap(Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg=="))
        let art=NoteStickerArt(catalogId:"fixture:rgba",title:"Pixel test",png:raw,width:2,height:3)
        XCTAssertTrue(edited.addSticker(art));writer.observe(edited)
        var moved=edited;let old=try XCTUnwrap(moved.stickers.first)
        let changed=try XCTUnwrap(old.moved(centerX:0.6,centerY:0.45,width:0.33,rotationDegrees:15))
        XCTAssertTrue(moved.replaceSticker(expected:old,next:changed));writer.observe(moved)
        let flushed=await writer.pauseAndFlush(moved);XCTAssertTrue(flushed);XCTAssertEqual(writer.protection,.saved)
        let protected=try XCTUnwrap(s.observation())
        XCTAssertEqual(protected.record.draft.stickers,[changed]);XCTAssertEqual(protected.record.draft.stickers[0].art.data,raw)
        XCTAssertTrue(protected.record.draft.validContent);XCTAssertTrue(protected.record.draft.title.isEmpty)
        // An unrelated real live editor cannot replace an earlier copy.
        var other=EditorDraft(note:nil,folderId:nil,kind:.note)
        let unrelated=ActiveEditorRecoverySession(store:s,initial:other,explicitBase:nil,mediaBaseID:nil)
        other.body="Second independent editor"
        unrelated.observe(other)
        let blocked=await unrelated.pauseAndFlush(other)
        XCTAssertFalse(blocked);XCTAssertEqual(unrelated.protection,.earlierKept)
        XCTAssertEqual(try s.observation(),protected)
        try await unrelated.removeAfterSuccess();XCTAssertEqual(try s.observation(),protected)
        // A real attempted Save Copy with a different ID and invalid
        // current folder fails the notebook writer. Its earlier journal is
        // retained; the new unprotected draft must not advertise saved.
        var copy=EditorDraft(note:nil,folderId:"missing-folder",kind:.note);copy.body="New intended copy"
        var notebook=NotesBook(store:FileNotesStore(url:dir.appendingPathComponent("copy-book.json")));try notebook.reload()
        XCTAssertThrowsError(try notebook.saveEditorDraft(copy))
        writer.resume(copy)
        XCTAssertEqual(writer.protection,.earlierKept)
        let copyProtected=await writer.pauseAndFlush(copy)
        XCTAssertFalse(copyProtected);XCTAssertEqual(try s.observation(),protected)
        // Reopening/claiming in another actual session makes old cleanup fail.
        let claimed=try s.claim(expected:protected.record,newSessionID:UUID())
        do{try await writer.removeAfterSuccess();XCTFail("Old writer deleted newer owner")}catch{}
        XCTAssertEqual(try s.read(),claimed)
        // The old process may not label a stale copy as current protection.
        let noLongerOwned=await writer.pauseAndFlush(moved)
        XCTAssertFalse(noLongerOwned);XCTAssertEqual(writer.protection,.earlierKept)
    }

    func testStagedReminderRequiresActualNoOtherOwnerAndExactRow()throws{
        let notebook=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:notebook);try book.reload();_=try book.save(id:nil,title:"Original",body:"Unrelated")
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("saved.json")),media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json"))
        let reminders=PaperReminderStore(url:dir.appendingPathComponent("reminders.json")),s=store()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Protected"
        let first=try reminders.stage(draftID:draft.id,dueAt:Date().addingTimeInterval(7200))
        try drafts.save(draft,expected:nil)
        let journal=ActiveEditorRecovery(sequence:1,draft:draft,explicitBase:draft)
        try s.save(journal,expected:nil);try s.discard(expected:journal)
        XCTAssertFalse(try cancelStagedReminderAfterOwnedDiscard(first,draftID:draft.id,notebook:notebook,drafts:drafts,media:media,recovery:s,reminders:reminders))
        XCTAssertEqual(try reminders.staged(draftID:draft.id),first)
        try drafts.discard(expected:draft)
        let newer=try reminders.stage(draftID:draft.id,dueAt:Date().addingTimeInterval(10800))
        XCTAssertFalse(try cancelStagedReminderAfterOwnedDiscard(first,draftID:draft.id,notebook:notebook,drafts:drafts,media:media,recovery:s,reminders:reminders))
        XCTAssertEqual(try reminders.staged(draftID:draft.id),newer)
        XCTAssertTrue(try cancelStagedReminderAfterOwnedDiscard(newer,draftID:draft.id,notebook:notebook,drafts:drafts,media:media,recovery:s,reminders:reminders))
        XCTAssertNil(try reminders.staged(draftID:draft.id))
    }

    func testSameTokenMediaMutationAndLegacyFingerprintFailClosed()throws{
        let notebook=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:notebook);try book.reload()
        _=try book.save(id:nil,title:"Original",body:"Separate")
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("saved.json")),media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json")),recovery=store()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Protected media";draft.body="Previous actual body"
        let first=EditorMediaCheckpoint(kind:.cover,draft:draft,previousSavedDraft:nil)
        try media.save(first,expected:nil)
        let expected=try exactActiveMediaOwner(first,media:media)
        var latest=draft;latest.body="Newer ordinary editor body"
        let journal=ActiveEditorRecovery(sequence:1,draft:latest,mediaBaseID:first.id,mediaBaseSHA256:expected.rawSHA256)
        try recovery.save(journal,expected:nil)
        let offer=try XCTUnwrap(inspectActiveEditorRecovery(notebook:notebook,drafts:drafts,media:media,recovery:recovery))
        XCTAssertFalse(offer.hasSeparateMedia);XCTAssertEqual(offer.previousMediaSHA256,expected.rawSHA256)
        // Actual permitted same-token rewrite; no token-only route or old
        // callback may take ownership of this different current raw record.
        var changed=draft;changed.body="Independently replaced media body"
        let replacement=EditorMediaCheckpoint(id:first.id,kind:.cover,draft:changed,previousSavedDraft:nil)
        try media.save(replacement,expected:first)
        let bytes=try Data(contentsOf:media.url),current=try exactActiveMediaOwner(replacement,media:media)
        XCTAssertNotEqual(current.rawSHA256,expected.rawSHA256)
        XCTAssertThrowsError(try requireExactActiveMedia(expected,media:media))
        XCTAssertThrowsError(try discardExactActiveMedia(expected,media:media))
        XCTAssertEqual(try Data(contentsOf:media.url),bytes)
        let changedOffer=try XCTUnwrap(inspectActiveEditorRecovery(notebook:notebook,drafts:drafts,media:media,recovery:recovery))
        XCTAssertTrue(changedOffer.hasSeparateMedia);XCTAssertNil(changedOffer.previousMedia)
        XCTAssertThrowsError(try claimActiveEditorRecovery(expected:changedOffer,notebook:notebook,drafts:drafts,media:media,recovery:recovery,newSessionID:UUID()))
        XCTAssertEqual(try recovery.read(),journal)
        // Previous v1 files without a hash remain recoverable as ordinary
        // copies but never infer current media identity from the UUID alone.
        try recovery.discard(expected:journal)
        let legacy=ActiveEditorRecovery(sequence:1,draft:latest,mediaBaseID:replacement.id)
        try recovery.save(legacy,expected:nil)
        XCTAssertEqual(try recovery.read(),legacy)
        XCTAssertTrue(try XCTUnwrap(inspectActiveEditorRecovery(notebook:notebook,drafts:drafts,media:media,recovery:recovery)).hasSeparateMedia)
        XCTAssertEqual(try Data(contentsOf:media.url),bytes)
    }

    func testCommittedJournalMediaAndExplicitCopiesRemainUntilExactDiscard()throws{
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:file);try book.reload()
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("saved.json")),media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json")),s=store()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Actually committed";draft.body="Exact original"
        try drafts.save(draft,expected:nil)
        let explicit=try exactActiveSavedOwner(draft,drafts:drafts)
        let checkpoint=EditorMediaCheckpoint(kind:.file,draft:draft,previousSavedDraft:draft)
        try media.save(checkpoint,expected:nil)
        let owner=try exactActiveMediaOwner(checkpoint,media:media)
        let journal=ActiveEditorRecovery(sequence:1,draft:draft,explicitBase:draft,explicitBaseSHA256:explicit.rawSHA256,
                                         mediaBaseID:checkpoint.id,mediaBaseSHA256:owner.rawSHA256)
        try s.save(journal,expected:nil)
        let note=try book.saveEditorDraft(draft)
        let copies=[try Data(contentsOf:drafts.url),try Data(contentsOf:media.url),try Data(contentsOf:s.url)]
        guard case .media(let actual,let id)=try inspectOpeningActiveRecovery(notebook:file,drafts:drafts,media:media,recovery:s)
        else{return XCTFail("Actual retained committed media must lead")}
        XCTAssertEqual(actual,owner);XCTAssertEqual(id,note.id)
        guard case .committedMedia(let retained)=try lookupEditorRecovery(notebook:file,drafts:drafts,media:media)
        else{return XCTFail("Committed media lookup should not remove a file")}
        XCTAssertEqual(retained,checkpoint)
        let offer=try XCTUnwrap(inspectActiveEditorRecovery(notebook:file,drafts:drafts,media:media,recovery:s))
        XCTAssertEqual(offer.baseStatus,.alreadyCommitted)
        XCTAssertEqual(try verifyCommittedActiveRecovery(expected:offer,notebook:file,drafts:drafts,media:media,recovery:s),note.id)
        XCTAssertThrowsError(try claimActiveEditorRecovery(expected:offer,notebook:file,drafts:drafts,media:media,recovery:s,newSessionID:UUID()))
        XCTAssertEqual(copies,[try Data(contentsOf:drafts.url),try Data(contentsOf:media.url),try Data(contentsOf:s.url)])
        try discardExactActiveMedia(owner,media:media)
        guard case .committedSaved(let retainedDraft)=try lookupEditorRecovery(notebook:file,drafts:drafts,media:media)
        else{return XCTFail("Committed explicit copy must be retained")}
        XCTAssertEqual(retainedDraft,draft);XCTAssertEqual(try Data(contentsOf:drafts.url),copies[0])
        try discardExactActiveSaved(explicit,drafts:drafts)
        let last=try XCTUnwrap(inspectActiveEditorRecovery(notebook:file,drafts:drafts,media:media,recovery:s))
        XCTAssertEqual(try verifyCommittedActiveRecovery(expected:last,notebook:file,drafts:drafts,media:media,recovery:s),note.id)
        XCTAssertEqual(try Data(contentsOf:s.url),copies[2])
        try discardActiveEditorRecovery(expected:last,notebook:file,drafts:drafts,media:media,recovery:s)
        XCTAssertNil(try s.read());XCTAssertEqual(try file.read().first{$0.id==note.id},note)
    }

    func testExplicitDraftRawFingerprintAndSamePresentationOwnerCannotDeleteNewerBytes()throws{
        let file=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:file);try book.reload()
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("saved.json")),media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json")),s=store()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Exact saved draft";draft.body="Actual text"
        try drafts.save(draft,expected:nil)
        let owner=try exactActiveSavedOwner(draft,drafts:drafts)
        let record=ActiveEditorRecovery(sequence:1,draft:draft,explicitBase:draft,explicitBaseSHA256:owner.rawSHA256)
        try s.save(record,expected:nil)
        let first=try XCTUnwrap(inspectActiveEditorRecovery(notebook:file,drafts:drafts,media:media,recovery:s))
        XCTAssertEqual(first.previousExplicit,draft)
        let raw=try Data(contentsOf:drafts.url),revised=Data([32])+raw
        try revised.write(to:drafts.url,options:.atomic)
        XCTAssertEqual(try drafts.read(),draft)
        XCTAssertThrowsError(try discardExactActiveSaved(owner,drafts:drafts))
        XCTAssertEqual(try Data(contentsOf:drafts.url),revised)
        let latest=try XCTUnwrap(inspectActiveEditorRecovery(notebook:file,drafts:drafts,media:media,recovery:s))
        XCTAssertNil(latest.previousExplicit)
        XCTAssertThrowsError(try discardActiveEditorRecovery(expected:first,notebook:file,drafts:drafts,media:media,recovery:s))
        XCTAssertEqual(try s.read(),record)
    }

    func testMediaHistoricalSavedFingerprintOnlyVersionNineAndEqualDecodedNewerRaw()throws{
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("saved.json"))
        let media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json"))
        var saved=EditorDraft(note:nil,folderId:nil,kind:.note);saved.title="Actual previous explicit";saved.body="Keep"
        try drafts.save(saved,expected:nil)
        let raw=try Data(contentsOf:drafts.url),owner=try exactActiveSavedOwner(saved,drafts:drafts)
        let legacy=EditorMediaCheckpoint(kind:.file,draft:saved,previousSavedDraft:saved)
        try media.save(legacy,expected:nil)
        let oldRaw=try Data(contentsOf:media.url)
        let oldDoc=try XCTUnwrap(JSONSerialization.jsonObject(with:oldRaw) as? [String:Any])
        XCTAssertLessThanOrEqual(try XCTUnwrap(oldDoc["version"] as? Int),8)
        XCTAssertEqual(try media.read(),legacy);XCTAssertNil(try historicalSavedOwner(legacy,drafts:drafts))
        let actual=EditorMediaCheckpoint(kind:.file,draft:saved,previousSavedDraft:saved,previousSavedDraftSHA256:owner.rawSHA256)
        try media.save(actual,expected:legacy)
        let mediaRaw=try Data(contentsOf:media.url)
        var doc=try XCTUnwrap(JSONSerialization.jsonObject(with:mediaRaw) as? [String:Any])
        XCTAssertEqual(doc["version"] as? Int,9);XCTAssertEqual(try media.read(),actual)
        XCTAssertEqual(try historicalSavedOwner(actual,drafts:drafts),owner)
        // Equal decoded draft, different actual raw bytes and identity.
        let newer=Data([32])+raw;try newer.write(to:drafts.url,options:.atomic)
        XCTAssertEqual(try drafts.read(),saved)
        XCTAssertNil(try historicalSavedOwner(actual,drafts:drafts))
        XCTAssertThrowsError(try discardExactActiveSaved(owner,drafts:drafts))
        XCTAssertEqual(try Data(contentsOf:drafts.url),newer);XCTAssertEqual(try Data(contentsOf:media.url),mediaRaw)
        // Current decoder rejects a falsely downgraded owner-bearing
        // checkpoint; older v<=8 applications likewise refuse version9.
        doc["version"]=8
        let downgrade=try JSONSerialization.data(withJSONObject:doc);try downgrade.write(to:media.url,options:.atomic)
        XCTAssertThrowsError(try media.read());XCTAssertEqual(try Data(contentsOf:media.url),downgrade)
        doc["version"]=9
        var row=try XCTUnwrap(doc["checkpoint"] as? [String:Any]);row["previousSavedDraftSHA256"]=NSNull();doc["checkpoint"]=row
        let nullHash=try JSONSerialization.data(withJSONObject:doc);try nullHash.write(to:media.url,options:.atomic)
        XCTAssertThrowsError(try media.read());XCTAssertEqual(try Data(contentsOf:media.url),nullHash)
        try mediaRaw.write(to:media.url,options:.atomic);try raw.write(to:drafts.url,options:.atomic)
        XCTAssertEqual(try historicalSavedOwner(actual,drafts:drafts),owner)
        // Exact raw identity of an *unrelated* draft is still not ownership
        // of this media/active draft; never authorize its cleanup.
        var unrelated=EditorDraft(note:nil,folderId:nil,kind:.note);unrelated.body="Independent media"
        let wrongMedia=EditorMediaCheckpoint(kind:.file,draft:unrelated,previousSavedDraft:saved,previousSavedDraftSHA256:owner.rawSHA256)
        try media.save(wrongMedia,expected:actual)
        XCTAssertNil(try historicalSavedOwner(wrongMedia,drafts:drafts))
        let bookStore=FileNotesStore(url:dir.appendingPathComponent("book.json")),journal=store()
        var book=NotesBook(store:bookStore);try book.reload();_=try book.save(id:nil,title:"Original",body:"Keep")
        let wrongJournal=ActiveEditorRecovery(sequence:1,draft:unrelated,explicitBase:saved,explicitBaseSHA256:owner.rawSHA256)
        try journal.save(wrongJournal,expected:nil)
        let offer=try XCTUnwrap(inspectActiveEditorRecovery(notebook:bookStore,drafts:drafts,media:media,recovery:journal))
        XCTAssertNil(offer.previousExplicit);XCTAssertEqual(try Data(contentsOf:drafts.url),raw)
    }

    @MainActor func testResumedMediaOnlyUnchangedCancelMustProtectSoleActualCopy()async throws{
        let notebook=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:notebook);try book.reload()
        _=try book.save(id:nil,title:"Unrelated",body:"Original")
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("saved.json")),media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json")),recovery=store()
        var initial=EditorDraft(note:nil,folderId:nil,kind:.note);initial.title="Recovered media only";initial.body="Unsaved actual input"
        let checkpoint=EditorMediaCheckpoint(kind:.cover,draft:initial,previousSavedDraft:nil)
        try media.save(checkpoint,expected:nil)
        let owner=try exactActiveMediaOwner(checkpoint,media:media)
        let writer=ActiveEditorRecoverySession(store:recovery,initial:initial,explicitBase:nil,mediaBaseID:checkpoint.id,mediaBaseSHA256:owner.rawSHA256)
        XCTAssertNil(try recovery.read());XCTAssertNil(try drafts.read())
        let protected=await writer.pauseAndFlush(initial)
        XCTAssertTrue(protected);XCTAssertEqual(writer.protection,.saved)
        let durable=try XCTUnwrap(recovery.observation());XCTAssertEqual(durable.record.draft,initial)
        XCTAssertEqual(durable.record.mediaBaseSHA256,owner.rawSHA256)
        // The actual media cleanup is safe only now, after independent
        // durable recovery of the complete unchanged resumed draft.
        try discardExactActiveMedia(owner,media:media)
        XCTAssertNil(try media.read());XCTAssertEqual(try recovery.read()?.draft,initial)
        guard case .offer(let offer)=try inspectOpeningActiveRecovery(notebook:notebook,drafts:drafts,media:media,recovery:recovery)
        else{return XCTFail("Actual independent recovery missing after media cleanup")}
        XCTAssertEqual(offer.record.draft,initial);XCTAssertFalse(offer.hasSeparateMedia)
        // An occupied independent journal must never cause early deletion
        // of the sole other media copy on failure to protect it.
        var other=EditorDraft(note:nil,folderId:nil,kind:.note);other.title="Other";other.body="Sole media"
        let otherCheckpoint=EditorMediaCheckpoint(kind:.file,draft:other,previousSavedDraft:nil)
        try media.save(otherCheckpoint,expected:nil)
        let otherOwner=try exactActiveMediaOwner(otherCheckpoint,media:media),otherRaw=try Data(contentsOf:media.url)
        let blocked=ActiveEditorRecoverySession(store:recovery,initial:other,explicitBase:nil,mediaBaseID:otherCheckpoint.id,mediaBaseSHA256:otherOwner.rawSHA256)
        let saved=await blocked.pauseAndFlush(other)
        XCTAssertFalse(saved);XCTAssertEqual(blocked.protection,.earlierKept)
        XCTAssertEqual(try Data(contentsOf:media.url),otherRaw);XCTAssertEqual(try recovery.observation(),durable)
    }

}
