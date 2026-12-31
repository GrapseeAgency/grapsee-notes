import Foundation
import XCTest
@testable import NotesCore

final class NoteStickersTests:XCTestCase {
    let valid="iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg=="
    let invisible="iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAC0lEQVR4nGNgwAkAABsAAco8Sg0AAAAASUVORK5CYII="
    let badStream="iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAA0lEQVRiYWSEoK5LAAAAAElFTkSuQmCC"
    private func art()->NoteStickerArt {NoteStickerArt(catalogId:"fixture:rgba",title:"Pixel test",png:Data(base64Encoded:valid)!,width:2,height:3)}
    private func version(_ url:URL)throws->Int{
        try XCTUnwrap((JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])?["version"] as? Int)
    }
    private func temp()->URL{FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)}
    func testActualRgbaShaTransformAndOneGestureHistory()throws {
        let art=art()
        XCTAssertTrue(art.isValid)
        XCTAssertEqual(art.sha256,"57547d979d6de16d801c1dfc720f4a2edce432b675f0be208e28ce09c478e0aa")
        XCTAssertEqual(paperAssetSHA256(Data()),"e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(paperAssetSHA256(Data("abc".utf8)),"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        for bad in [invisible,badStream]{
            let bytes=Data(base64Encoded:bad)!
            XCTAssertFalse(NoteStickerArt(catalogId:"fixture:invalid",title:"Test",png:bytes,width:2,height:3).isValid)
        }
        XCTAssertFalse(NoteStickerArt(catalogId:"fixture:rgba",title:"Pixel test",sha256:String(repeating:"0",count:64),data:art.data,pixelWidth:2,pixelHeight:3).isValid)
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        let start=draft
        var history=EditorHistory(draft)
        XCTAssertTrue(draft.addSticker(art));XCTAssertTrue(draft.validContent);XCTAssertFalse(draft.hasWrittenContent)
        history.replace(draft)
        let initial=draft.stickers[0]
        let moved=try XCTUnwrap(initial.moved(centerX:-99,centerY:99,width:0.95,rotationDegrees:73))
        XCTAssertTrue(moved.isValid);XCTAssertGreaterThanOrEqual(moved.centerX-moved.halfExtentX,-1e-9)
        XCTAssertLessThanOrEqual(moved.bottom,NoteStickerLimits.maximumHeight+1e-9)
        XCTAssertNil(initial.moved(centerX:0.5,centerY:0.5,width:.nan,rotationDegrees:0))
        XCTAssertTrue(draft.replaceSticker(expected:initial,next:moved));history.replace(draft)
        XCTAssertFalse(draft.removeSticker(expected:initial))
        history.undo();XCTAssertEqual(history.current.stickers,[initial])
        history.redo();XCTAssertEqual(history.current.stickers,[moved])
        XCTAssertTrue(draft.removeSticker(expected:moved))
        XCTAssertEqual(draft,start)
        XCTAssertFalse(validNoteStickers([initial,initial]))
        XCTAssertFalse(validNoteStickers((0..<65).map{_ in NoteStickerPlacement(id:UUID().uuidString.lowercased(),art:art,centerX:initial.centerX,centerY:initial.centerY,width:initial.width,rotationDegrees:0)}))
        var append=start;XCTAssertTrue(append.addSticker(art));let one=append.stickers[0]
        XCTAssertTrue(append.addSticker(art));XCTAssertGreaterThan(append.stickers[1].centerY-append.stickers[1].halfExtentY,one.bottom)
        var full=start
        full.stickers=(0..<11).map{i in NoteStickerPlacement(id:UUID().uuidString.lowercased(),art:art,centerX:0.5,centerY:min(0.75+Double(i)*1.5,15.25),width:1,rotationDegrees:0)}
        let unchanged=full;XCTAssertTrue(validNoteStickers(full.stickers))
        XCTAssertEqual(full.stickerAddProblem(art),.noRoom);XCTAssertFalse(full.addSticker(art));XCTAssertEqual(full,unchanged)

    }
    func testActualDraftMediaNotebookRevisionTrashAndCopy()throws{
        let dir=temp();defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("notes.json"))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let media=EditorMediaCheckpointStore(url:dir.appendingPathComponent("media.json"))
        var book=NotesBook(store:store);try book.reload()
        let old=try book.save(id:nil,title:"Existing",body:"বাংলা 🪴")
        XCTAssertEqual(try version(store.url),6);XCTAssertFalse(String(decoding:try Data(contentsOf:store.url),as:UTF8.self).contains("stickerPlacements"))
        var draft=EditorDraft(note:old,folderId:nil,kind:.note)
        XCTAssertTrue(draft.addSticker(art()))
        try drafts.save(draft,expected:nil)
        XCTAssertEqual(try version(drafts.url),9);XCTAssertEqual(try drafts.read(),draft)
        let checkpoint=EditorMediaCheckpoint(kind:.file,draft:draft,previousSavedDraft:nil)
        try media.save(checkpoint,expected:nil)
        XCTAssertEqual(try version(media.url),8);XCTAssertEqual(try media.read(),checkpoint)
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(try version(store.url),11);XCTAssertEqual(saved.stickers,draft.stickers)
        XCTAssertEqual(saved.body,old.body);XCTAssertTrue(draft.matchesCommitted(saved))
        var copy=EditorDraft(note:nil,folderId:nil,kind:.note)
        copy.title=draft.title;copy.body=draft.body;copy.stickers=draft.stickers
        let copied=try book.saveEditorDraft(copy)
        XCTAssertNotEqual(copied.id,saved.id);XCTAssertEqual(copied.stickers,saved.stickers)
        var edit=EditorDraft(note:saved,folderId:nil,kind:.note)
        let p=edit.stickers[0],r=try XCTUnwrap(p.moved(centerX:0.7,centerY:0.8,width:0.3,rotationDegrees:35))
        XCTAssertTrue(edit.replaceSticker(expected:p,next:r))
        let changed=try book.saveEditorDraft(edit)
        XCTAssertEqual(changed.stickers,[r])
        let revision=try XCTUnwrap(book.revisions.first(where:{$0.noteId==saved.id && $0.note.stickers==saved.stickers}))
        try book.restoreRevision(noteId:saved.id,revisionId:revision.id)
        XCTAssertEqual(book.notes.first(where:{$0.id==saved.id})?.stickers,saved.stickers)
        try book.setNoteMetadata(id:saved.id,archived:true)
        XCTAssertEqual(book.notes.first(where:{$0.id==saved.id})?.stickers,saved.stickers)
        try book.restoreArchived(expected:[try XCTUnwrap(book.notes.first(where:{$0.id==saved.id}))])
        try book.moveToTrash(id:saved.id)
        XCTAssertEqual(book.deletedNotes.first?.note.stickers,saved.stickers)
        try book.restoreDeleted(id:saved.id)
        XCTAssertEqual(try store.snapshot().notes.first(where:{$0.id==saved.id})?.stickers,saved.stickers)
    }
    func testCorruptAndDowngradedStickerCannotReplace()throws{
        let dir=temp();defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("notes.json"))
        var book=NotesBook(store:store);try book.reload()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        XCTAssertTrue(draft.addSticker(art()));_=try book.saveEditorDraft(draft)
        let good=try Data(contentsOf:store.url)
        func bad(_ edit:(inout [String:Any],inout [[String:Any]])->Void)throws{
            var root=try XCTUnwrap(JSONSerialization.jsonObject(with:good) as? [String:Any])
            var rows=try XCTUnwrap(root["notes"] as? [[String:Any]])
            var items=try XCTUnwrap(rows[0]["stickerPlacements"] as? [[String:Any]])
            edit(&root,&items);rows[0]["stickerPlacements"]=items;root["notes"]=rows
            let bytes=try JSONSerialization.data(withJSONObject:root)
            try bytes.write(to:store.url)
            XCTAssertThrowsError(try store.snapshot())
            var changed=draft;changed.title="No overwrite"
            XCTAssertThrowsError(try book.saveEditorDraft(changed))
            XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        }
        try bad{root,_ in root["version"]=10}
        try bad{root,_ in root.removeValue(forKey:"stickerAssets")}
        try bad{root,_ in var table=root["stickerAssets"] as! [String:[String:Any]];let digest=draft.stickers[0].art.sha256;table[digest]?["pixelWidth"]=4;root["stickerAssets"]=table}
        try bad{root,_ in var table=root["stickerAssets"] as! [String:[String:Any]];let extra=largePNG();table[paperAssetSHA256(extra)]=["data":extra.base64EncodedString(),"pixelWidth":256,"pixelHeight":256];root["stickerAssets"]=table}
        try bad{_,items in items=[]}
        var nullRoot=try XCTUnwrap(JSONSerialization.jsonObject(with:good) as? [String:Any])
        var nullRows=try XCTUnwrap(nullRoot["notes"] as? [[String:Any]]);nullRows[0]["stickerPlacements"]=NSNull();nullRoot["notes"]=nullRows
        let nullBytes=try JSONSerialization.data(withJSONObject:nullRoot);try nullBytes.write(to:store.url)
        XCTAssertThrowsError(try store.snapshot());XCTAssertEqual(try Data(contentsOf:store.url),nullBytes)
        try bad{_,items in items.append(items[0])}
        try bad{_,items in items[0]["centerX"]=1.5}
        try bad{_,items in var a=items[0]["art"] as! [String:Any];a["sha256"]=String(repeating:"0",count:64);items[0]["art"]=a}
        try good.write(to:store.url);XCTAssertEqual(try store.read().first?.stickers,draft.stickers)
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        try drafts.save(draft,expected:nil)
        var raw=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:drafts.url)) as? [String:Any]);raw["version"]=8
        let broken=try JSONSerialization.data(withJSONObject:raw);try broken.write(to:drafts.url)
        XCTAssertThrowsError(try drafts.read());XCTAssertThrowsError(try drafts.save(draft,expected:draft))
        XCTAssertEqual(try Data(contentsOf:drafts.url),broken)
    }

    /// Actual deterministic RGBA8 PNG with a complete uncompressed zlib
    /// member to model large repeated sticker history without a mock codec.
    private func largePNG()->Data {
        let width=256,height=256
        var raw=Data()
        for y in 0..<height{
            raw.append(0)
            for x in 0..<width{
                raw.append(UInt8(truncatingIfNeeded:x*13+y*7));raw.append(UInt8(truncatingIfNeeded:x*5+y*11))
                raw.append(UInt8(x^y));raw.append((x+y)%4==0 ? 0:255)
            }
        }
        func be(_ n:UInt32)->Data{Data([UInt8(truncatingIfNeeded:n>>24),UInt8(truncatingIfNeeded:n>>16),UInt8(truncatingIfNeeded:n>>8),UInt8(truncatingIfNeeded:n)])}
        var z=Data([0x78,1]),offset=0
        while offset<raw.count{
            let n=min(65535,raw.count-offset),inv=n^65535
            z.append(offset+n==raw.count ? 1:0);z.append(UInt8(truncatingIfNeeded:n));z.append(UInt8(truncatingIfNeeded:n>>8))
            z.append(UInt8(truncatingIfNeeded:inv));z.append(UInt8(truncatingIfNeeded:inv>>8))
            z.append(raw[offset..<(offset+n)]);offset+=n
        }
        var a:UInt32=1,b:UInt32=0
        for byte in raw{a=(a+UInt32(byte))%65521;b=(b+a)%65521}
        z.append(be((b<<16)|a))
        var png=Data([137,80,78,71,13,10,26,10])
        func chunk(_ type:String,_ payload:Data){
            let tag=Data(type.utf8);png.append(be(UInt32(payload.count)));png.append(tag);png.append(payload)
            var crc=UInt32.max
            for byte in tag+payload{crc ^= UInt32(byte);for _ in 0..<8{crc=(crc&1)==1 ? (crc>>1)^0xedb88320:crc>>1}}
            png.append(be(crc^UInt32.max))
        }
        var header=be(UInt32(width))+be(UInt32(height));header.append(contentsOf:[8,6,0,0,0])
        chunk("IHDR",header);chunk("IDAT",z);chunk("IEND",Data())
        return png
    }
    func testRealRepeatedHistoryDeduplicatesPortablePayloadWithoutLosingAnyRevision()throws{
        let dir=temp();defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("history.json"))
        let bytes=largePNG(),a=NoteStickerArt(catalogId:"fixture:large",title:"Synthetic high entropy",png:bytes,width:256,height:256)
        XCTAssertTrue(a.isValid);XCTAssertGreaterThan(bytes.count,250000)
        let placements=(0..<24).map{_ in NoteStickerPlacement(id:UUID().uuidString.lowercased(),art:a,centerX:0.5,centerY:0.5,width:0.3,rotationDegrees:0)}
        let started=Date()
        var book=NotesBook(store:store);try book.reload()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Initial";draft.stickers=placements
        var saved=try book.saveEditorDraft(draft)
        for n in 0..<8{
            var edit=EditorDraft(note:saved,folderId:nil,kind:.note);edit.title="Revision \(n+1)"
            saved=try book.saveEditorDraft(edit)
        }
        XCTAssertEqual(book.revisions.count,8)
        let exact=try Data(contentsOf:store.url)
        let root=try XCTUnwrap(JSONSerialization.jsonObject(with:exact) as? [String:Any])
        let table=try XCTUnwrap(root["stickerAssets"] as? [String:[String:Any]])
        XCTAssertEqual(table.count,1)
        XCTAssertEqual(Data(base64Encoded:table[a.sha256]?["data"] as? String ?? ""),bytes)
        let notes=try XCTUnwrap(root["notes"] as? [[String:Any]])
        let raw=try XCTUnwrap(notes[0]["stickerPlacements"] as? [[String:Any]])
        XCTAssertNil((raw[0]["art"] as? [String:Any])?["data"])
        let expectedInline=(book.revisions.count+1)*placements.count*bytes.base64EncodedString().utf8.count
        XCTAssertGreaterThan(expectedInline,64*1024*1024);XCTAssertLessThan(exact.count,1_000_000)
        let reopen=try store.snapshot()
        XCTAssertEqual(reopen.notes,[saved]);XCTAssertEqual(reopen.revisions,book.revisions)
        XCTAssertTrue(reopen.revisions.allSatisfy{$0.note.stickers==placements})
        let copy=dir.appendingPathComponent("portable.json");try exact.write(to:copy)
        XCTAssertEqual(try FileNotesStore(url:copy).snapshot(),reopen)
        try book.moveToTrash(id:saved.id)
        XCTAssertEqual(try store.snapshot().deletedNotes[0].note.stickers,placements)
        let trashRoot=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as? [String:Any])
        XCTAssertEqual((trashRoot["stickerAssets"] as? [String:Any])?.count,1)
        try book.restoreDeleted(id:saved.id);XCTAssertEqual(book.notes[0].stickers,placements);XCTAssertEqual(book.revisions.count,8)
        print("PAPER_STICKER_DEDUP_HOST bytes=\(exact.count) uniquePNG=\(bytes.count) inlineBase64Expected=\(expectedInline) revisions=8 placements=24 durationMS=\(Date().timeIntervalSince(started)*1000)")
    }
}
