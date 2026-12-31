import Foundation
import XCTest
@testable import NotesCore

final class PaperNoteStickerInsertTests:XCTestCase {
    private func actualArt()throws->NoteStickerArt{
        let base=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/PaperAssets",isDirectory:true)
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:root)}
        let store=try PaperAssetCatalogStore(root:root,bundledDirectory:base.appendingPathComponent("starter"),availableManifest:Data(contentsOf:base.appendingPathComponent("available-packs.json")),usableBytes:{_ in Int64.max})
        let entry=try XCTUnwrap(store.snapshot().search("Snowboarding kitten",role:"sticker").first(where:{$0.title=="Snowboarding kitten"}))
        let art=try store.loadSticker(entry)
        XCTAssertEqual(art.sha256,entry.sha256);XCTAssertEqual(art.data,try store.load(entry));XCTAssertTrue(art.isValid)
        return art
    }
    func testActualSlashStickerOneHistoryAndExactUndoRedo()throws{
        let art=try actualArt()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.title="Actual artwork";draft.body="Cafe\u{0301} 🪴 /stick"
        let range=(draft.body as NSString).range(of:"/stick")
        draft.selection=NSRange(location:0,length:5);draft.applyStyle(key:"bold",value:"true")
        draft.selection=NSRange(location:NSMaxRange(range),length:0)
        let saved=draft
        let slash=PaperNoteStickerSlash(body:saved.body,range:range,literal:"/stick",selection:saved.selection,typing:saved.typingStyles)
        let request=PaperNoteStickerInsertSource(expected:saved,slash:slash)
        // A real focus/caret transition without a durable mutation remains
        // eligible; preparation consumes exactly the frozen slash and style.
        var current=saved;current.selection=NSRange(location:0,length:0);current.typingStyles=["italic":"true"]
        XCTAssertTrue(request.matches(current))
        guard case .ready(let next,let placement)=request.prepare(art,current:current) else{return XCTFail("Actual insert rejected")}
        XCTAssertEqual(Array(next.body.utf16),Array("Cafe\u{0301} 🪴 ".utf16))
        XCTAssertEqual(next.title,saved.title);XCTAssertEqual(next.richRuns,saved.richRuns)
        XCTAssertEqual(next.stickers,[placement]);XCTAssertEqual(placement.art,art)
        XCTAssertEqual(next.selection,NSRange(location:range.location,length:0))
        XCTAssertEqual(current.stickers,[]);XCTAssertEqual(Array(current.body.utf16),Array(saved.body.utf16))
        var history=EditorHistory(current);history.replace(next)
        XCTAssertTrue(history.canUndo);history.undo();XCTAssertEqual(history.current,current);XCTAssertFalse(history.canUndo)
        XCTAssertTrue(history.canRedo);history.redo();XCTAssertEqual(history.current,next);XCTAssertFalse(history.canRedo)
    }
    func testActualSameIDDraftAndLiteralChangesCannotAcquireEarlierSelection()throws{
        let art=try actualArt()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.title="Original";draft.body="Cafe\u{0301} /stick";draft.selection=NSRange(location:draft.body.utf16.count,length:0)
        let range=(draft.body as NSString).range(of:"/stick")
        let slash=PaperNoteStickerSlash(body:draft.body,range:range,literal:"/stick",selection:draft.selection,typing:[:])
        let request=PaperNoteStickerInsertSource(expected:draft,slash:slash)
        var title=draft;title.title="Changed"
        var metadata=draft;metadata.pinned=true
        var unicode=draft;unicode.body="Café /stick"
        var stickers=draft;XCTAssertTrue(stickers.addSticker(art))
        var time=draft;time.updatedAt=time.updatedAt.addingTimeInterval(1)
        var other=EditorDraft(note:nil,folderId:nil,kind:.note);other.title=draft.title;other.body=draft.body
        for changed in [title,metadata,unicode,stickers,time,other]{
            let before=changed
            guard case .staleDraft=request.prepare(art,current:changed) else{return XCTFail("Earlier request accepted a changed draft")}
            XCTAssertEqual(changed,before)
        }
        let wrong=PaperNoteStickerSlash(body:draft.body,range:range,literal:"/wrong",selection:draft.selection,typing:[:])
        guard case .invalidSlash=PaperNoteStickerInsertSource(expected:draft,slash:wrong).prepare(art,current:draft) else{return XCTFail("Wrong literal accepted")}
        XCTAssertTrue(draft.stickers.isEmpty);XCTAssertEqual(Array(draft.body.utf16),Array("Cafe\u{0301} /stick".utf16))
        let direct=PaperNoteStickerInsertSource(expected:draft,slash:nil)
        guard case .ready(let next,let placement)=direct.prepare(art,current:draft) else{return XCTFail("Direct actual insertion rejected")}
        XCTAssertEqual(Array(next.body.utf16),Array(draft.body.utf16));XCTAssertEqual(next.stickers,[placement])
        XCTAssertTrue(draft.stickers.isEmpty)
    }
}
