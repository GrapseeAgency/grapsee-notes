import Foundation
import XCTest
@testable import NotesCore

final class PaperDraftDeskStickerInteropTests:XCTestCase{
    private func fixture()throws->(URL,NotesBook,EditorDraftStore,EditorMediaCheckpointStore,NoteStickerArt){
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let base=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/PaperAssets",isDirectory:true)
        let catalog=try PaperAssetCatalogStore(root:dir.appendingPathComponent("packs"),bundledDirectory:base.appendingPathComponent("starter"),availableManifest:Data(contentsOf:base.appendingPathComponent("available-packs.json")),usableBytes:{_ in Int64.max})
        let selected=try XCTUnwrap(catalog.snapshot().search("Snowboarding kitten",role:"sticker").first(where:{$0.title=="Snowboarding kitten"}))
        let art=try catalog.loadSticker(selected)
        XCTAssertEqual(art.sha256,selected.sha256);XCTAssertTrue(art.isValid)
        var book=NotesBook(store:FileNotesStore(url:dir.appendingPathComponent("notes.json")));try book.reload()
        return(dir,book,EditorDraftStore(url:dir.appendingPathComponent("editor-draft.json")),EditorMediaCheckpointStore(url:dir.appendingPathComponent("editor-handoff.json")),art)
    }
    private func version(_ bytes:Data)throws->Int{try XCTUnwrap((JSONSerialization.jsonObject(with:bytes) as? [String:Any])?["version"] as? Int)}
    func testActualStickerOnlyDeskAndExactHigherVersionMediaOwner()throws{
        let (dir,book,drafts,media,art)=try fixture();defer{try? FileManager.default.removeItem(at:dir)}
        let notebook=book.store
        var saved=EditorDraft(note:nil,folderId:nil,kind:.note)
        XCTAssertTrue(saved.addSticker(art));XCTAssertTrue(saved.validContent)
        try drafts.save(saved,expected:nil)
        let before=try Data(contentsOf:drafts.url);XCTAssertEqual(try version(before),9)
        let display=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        XCTAssertEqual(display.saved,saved);XCTAssertEqual(display.primaryAction,.resumeSaved);XCTAssertFalse(display.mayStartNew)
        let metrics=try XCTUnwrap(display.savedMetrics)
        XCTAssertEqual(metrics.words,0);XCTAssertEqual(metrics.characters,0);XCTAssertEqual(metrics.preview,"")
        XCTAssertEqual(PaperDraftDeskSnapshot.detailCounts(saved,metrics:metrics),"0 words · 0 attachments · 1 sticker")
        var plain=EditorDraft(note:nil,folderId:nil,kind:.note);plain.body="Blue paper\nCafe\u{0301} garden"
        XCTAssertEqual(PaperDraftDeskSnapshot.detailCounts(plain,metrics:PaperDraftDeskSnapshot.metrics(plain)),"4 words · 0 attachments")
        guard case .saved(let reopened)=try verifyPaperDraftDeskAction(.resumeSaved,expected:display,notebook:notebook,drafts:drafts,media:media) else{return XCTFail("Missing actual sticker-only draft")}
        XCTAssertEqual(reopened.stickers,saved.stickers);XCTAssertEqual(try Data(contentsOf:drafts.url),before)
        let old=saved.stickers[0],moved=try XCTUnwrap(old.moved(centerX:0.75,centerY:1.1,width:0.35,rotationDegrees:31))
        var newer=saved;XCTAssertTrue(newer.replaceSticker(expected:old,next:moved));try drafts.save(newer,expected:saved)
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.resumeSaved,expected:display,notebook:notebook,drafts:drafts,media:media))
        let newBytes=try Data(contentsOf:drafts.url);XCTAssertEqual(try version(newBytes),9)
        var interrupted=EditorDraft(note:nil,folderId:nil,kind:.note);XCTAssertTrue(interrupted.addSticker(art))
        let checkpoint=EditorMediaCheckpoint(kind:.image,draft:interrupted,previousSavedDraft:newer)
        try media.save(checkpoint,expected:nil)
        let mediaBytes=try Data(contentsOf:media.url);XCTAssertEqual(try version(mediaBytes),8)
        let protected=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media)
        XCTAssertEqual(protected.primaryAction,.reviewMedia);XCTAssertFalse(protected.mayResumeSaved)
        guard case .media(let exact)=try verifyPaperDraftDeskAction(.reviewMedia,expected:protected,notebook:notebook,drafts:drafts,media:media) else{return XCTFail("Missing actual media owner")}
        XCTAssertEqual(exact,checkpoint);XCTAssertEqual(try Data(contentsOf:drafts.url),newBytes);XCTAssertEqual(try Data(contentsOf:media.url),mediaBytes)
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.resumeSaved,expected:protected,notebook:notebook,drafts:drafts,media:media))
        // Neither a downgraded explicit record nor a downgraded media record
        // may become a silently empty Draft Desk or authorize a new editor.
        var lower=try XCTUnwrap(JSONSerialization.jsonObject(with:newBytes) as? [String:Any]);lower["version"]=8
        let lowerDraft=try JSONSerialization.data(withJSONObject:lower);try lowerDraft.write(to:drafts.url,options:.atomic)
        XCTAssertThrowsError(try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media))
        XCTAssertEqual(try Data(contentsOf:drafts.url),lowerDraft);XCTAssertEqual(try Data(contentsOf:media.url),mediaBytes)
        try newBytes.write(to:drafts.url,options:.atomic)
        var lowerMedia=try XCTUnwrap(JSONSerialization.jsonObject(with:mediaBytes) as? [String:Any]);lowerMedia["version"]=7
        let corruptMedia=try JSONSerialization.data(withJSONObject:lowerMedia);try corruptMedia.write(to:media.url,options:.atomic)
        XCTAssertThrowsError(try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media))
        XCTAssertThrowsError(try verifyPaperDraftDeskAction(.reviewMedia,expected:protected,notebook:notebook,drafts:drafts,media:media))
        XCTAssertEqual(try Data(contentsOf:drafts.url),newBytes);XCTAssertEqual(try Data(contentsOf:media.url),corruptMedia)
    }
}
