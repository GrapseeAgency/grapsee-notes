import Foundation
import XCTest
@testable import NotesCore

/// The exact user-authorized two-art test resource is a real selected regular
/// file. The production local importer is used unchanged (including Apple
/// NSFileCoordinator when run on iOS). This is NOT Files picker selection.
final class PaperActualSelectedPackTests:XCTestCase {
    private let packID="qa-coastal-two-001"
    private let packSHA="ad27408070a03ebfe754109f64200c3236896c0d7d3339fee58d9ce6d86b3e90"
    private let manifestSHA="9601cfdd8127cfd30272c3bf434e819d2da34504f832b123ec1464e71301cb33"
    private let starterManifestSHA="09dc72b4759ecb35927261f0586a0df2b229152fc358b0161016e22308150c65"
    private let starID="sheet:44a2217105031f06680fe9cccf60995621ebcf43d7c4fc31c19bb769dde97835:r01c01"
    private let crabID="sheet:44a2217105031f06680fe9cccf60995621ebcf43d7c4fc31c19bb769dde97835:r01c02"
    private let starSHA="3cb35766076d41aed378f93499eab6f183a4d190db65821d4b8febb9b844ea4e"
    private let crabSHA="181d65d5ec80d6332a5dc4d23c95db6611202e5439aaabfc19cbeb0fe7d6002a"

    private func capture(_ name:String,_ data:Data,_ type:String="public.data"){
        #if os(iOS)
        let a=XCTAttachment(data:data,uniformTypeIdentifier:type)
        a.name="diagnostic-paper-selected-pack-"+name;a.lifetime = .keepAlways;add(a)
        #endif
    }
    private func regular(_ url:URL)throws{
        let values=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        XCTAssertEqual(values.isRegularFile,true);XCTAssertEqual(values.isSymbolicLink,false)
    }
    func testActualAuthorizedSelectedRegularFileInstallRemovePortableArtwork()throws{
        let fm=FileManager.default
        let fixture=try XCTUnwrap(Bundle.module.url(forResource:"ArtworkFixture",withExtension:nil))
        let original=fixture.appendingPathComponent("qa-coastal-two-001.gpaperpack")
        let starter=fixture.appendingPathComponent("starter",isDirectory:true)
        try regular(original);try regular(starter.appendingPathComponent("manifest.json"))
        let source=try Data(contentsOf:original)
        XCTAssertEqual(source.count,63_463);XCTAssertEqual(paperAssetSHA256(source),packSHA)
        XCTAssertEqual(paperAssetSHA256(try Data(contentsOf:starter.appendingPathComponent("manifest.json"))),starterManifestSHA)
        // Only exact starter metadata is needed for this installed nonstarter
        // selection. This case does not claim starter image decoding.
        let dir=fm.temporaryDirectory.appendingPathComponent("paper-selected-pack-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer{if fm.fileExists(atPath:dir.path){try? fm.removeItem(at:dir)}}
        let selected=dir.appendingPathComponent("actual-selected.gpaperpack")
        try fm.copyItem(at:original,to:selected);try regular(selected)
        XCTAssertEqual(try Data(contentsOf:selected),source)
        let catalogRoot=dir.appendingPathComponent("packs",isDirectory:true)
        let catalog=try PaperAssetCatalogStore(root:catalogRoot,bundledDirectory:starter)
        let before=try catalog.snapshot()
        XCTAssertEqual(before.items.count,82);XCTAssertFalse(before.items.contains{$0.id==starID || $0.id==crabID})
        let noteStore=FileNotesStore(url:dir.appendingPathComponent("notebook.json"))
        var book=NotesBook(store:noteStore);try book.reload()
        let unrelated=try book.save(id:nil,title:"Keep this exact writing",body:"Cafe\u{301} বাংলা",folderId:"personal",assignFolder:true)
        let unaffected=try noteStore.snapshot(),rawBefore=try Data(contentsOf:noteStore.url)
        let corrupt=dir.appendingPathComponent("actual-corrupt.gpaperpack")
        var bad=source;bad[bad.count-1]^=1;try bad.write(to:corrupt);try regular(corrupt)
        XCTAssertThrowsError(try catalog.install(from:corrupt))
        XCTAssertEqual(try catalog.snapshot(),before);XCTAssertEqual(try Data(contentsOf:noteStore.url),rawBefore)
        XCTAssertEqual(try Data(contentsOf:corrupt),bad)
        if fm.fileExists(atPath:catalogRoot.path){
            XCTAssertFalse(try fm.contentsOfDirectory(atPath:catalogRoot.path).contains{$0.hasPrefix("pack-") || $0.hasPrefix(".stage-")})
        }
        let installed=try catalog.install(from:selected)
        XCTAssertEqual(installed.id,packID);XCTAssertTrue(installed.installed);XCTAssertFalse(installed.bundled)
        XCTAssertEqual(installed.entryCount,2);XCTAssertEqual(installed.manifestSha256,manifestSHA)
        XCTAssertEqual(try Data(contentsOf:selected),source)
        XCTAssertEqual(try Data(contentsOf:noteStore.url),rawBefore)
        let reopened=try PaperAssetCatalogStore(root:catalogRoot,bundledDirectory:starter),actual=try reopened.snapshot()
        XCTAssertEqual(actual.items.count,84);XCTAssertEqual(actual.packs.first{$0.id==packID},installed)
        let star=try XCTUnwrap(actual.items.first{$0.id==starID}),crab=try XCTUnwrap(actual.items.first{$0.id==crabID})
        XCTAssertEqual(star.title,"Starfish tide pool");XCTAssertEqual(star.roles,Set(["folder","sticker"]))
        XCTAssertEqual(crab.title,"Crab tide pool");XCTAssertEqual(crab.roles,Set(["folder","sticker"]))
        XCTAssertEqual(star.sha256,starSHA);XCTAssertEqual(crab.sha256,crabSHA)
        let sticker=try reopened.loadSticker(star),folderArtwork=try reopened.loadCover(crab)
        XCTAssertEqual(paperAssetSHA256(sticker.data),starSHA);XCTAssertEqual(sticker.pixelWidth,119);XCTAssertEqual(sticker.pixelHeight,121)
        XCTAssertEqual(paperAssetSHA256(folderArtwork.data),crabSHA);XCTAssertEqual(folderArtwork.width,116);XCTAssertEqual(folderArtwork.height,120)
        XCTAssertEqual(try reopened.load(star),sticker.data);XCTAssertEqual(try reopened.load(crab),folderArtwork.data)
        XCTAssertThrowsError(try reopened.install(from:selected))
        XCTAssertEqual(try Data(contentsOf:noteStore.url),rawBefore)

        var draft=EditorDraft(note:nil,folderId:"personal",kind:.note)
        draft.title="Portable selected art";draft.body="Only the selected artwork is embedded."
        XCTAssertTrue(draft.addSticker(sticker))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("explicit-draft.json"))
        try drafts.save(draft,expected:nil);XCTAssertEqual(try drafts.read(),draft)
        let saved=try book.saveEditorDraft(draft)
        XCTAssertEqual(saved.stickers,draft.stickers)
        let originalFolder=try XCTUnwrap(book.folders.first{$0.id=="personal"})
        try book.updateFolderAppearance(expected:originalFolder,color:2,icon:13,cover:-1,paperIllustration:nil,customCover:folderArtwork,
            catalogArtworkID:crab.id,catalogArtworkSHA256:crabSHA)
        let expectedFolder=originalFolder.withAppearance(color:2,icon:13,cover:-1,paperIllustration:nil,customCover:folderArtwork,
            catalogArtworkID:crab.id,catalogArtworkSHA256:crabSHA)
        let persisted=try noteStore.snapshot()
        XCTAssertEqual(persisted.notes.first{$0.id==unrelated.id},unrelated)
        XCTAssertEqual(persisted.notes.first{$0.id==saved.id},saved)
        XCTAssertEqual(persisted.folders.first{$0.id=="personal"},expectedFolder)
        XCTAssertEqual(persisted.folders.filter{$0.id != "personal"},unaffected.folders.filter{$0.id != "personal"})
        XCTAssertEqual(persisted.tags,unaffected.tags);XCTAssertEqual(persisted.collections,unaffected.collections)
        XCTAssertEqual(persisted.deletedNotes,unaffected.deletedNotes)
        let raw=try Data(contentsOf:noteStore.url),draftRaw=try Data(contentsOf:drafts.url)
        let rawObject=try XCTUnwrap(JSONSerialization.jsonObject(with:raw) as? [String:Any])
        XCTAssertEqual(rawObject["version"] as? Int,11)
        let assets=try XCTUnwrap(rawObject["stickerAssets"] as? [String:Any])
        XCTAssertEqual(Set(assets.keys),Set([starSHA]))

        let stale=PaperAssetPackStatus(id:installed.id,title:"Wrong current identity",entryCount:installed.entryCount,
            byteCount:installed.byteCount,manifestSha256:installed.manifestSha256,bundled:false,installed:true)
        XCTAssertFalse(try reopened.remove(expected:stale))
        XCTAssertEqual(try reopened.snapshot(),actual)
        XCTAssertTrue(try reopened.remove(expected:installed))
        let fresh=try PaperAssetCatalogStore(root:catalogRoot,bundledDirectory:starter)
        XCTAssertEqual(try fresh.snapshot(),before)
        XCTAssertThrowsError(try fresh.loadSticker(star));XCTAssertThrowsError(try fresh.loadCover(crab))
        XCTAssertFalse(try fresh.remove(expected:installed))
        XCTAssertFalse(fm.fileExists(atPath:catalogRoot.appendingPathComponent("pack-"+packID).path))
        let afterRemoval=try Data(contentsOf:noteStore.url)
        XCTAssertEqual(afterRemoval,raw);XCTAssertEqual(try Data(contentsOf:drafts.url),draftRaw)
        XCTAssertEqual(try Data(contentsOf:selected),source);XCTAssertEqual(try Data(contentsOf:original),source)
        XCTAssertEqual(try noteStore.snapshot(),persisted);XCTAssertEqual(try drafts.read(),draft)
        let portable=dir.appendingPathComponent("portable-notebook.json")
        try fm.copyItem(at:noteStore.url,to:portable)
        let portableRaw=try Data(contentsOf:portable)
        XCTAssertEqual(portableRaw,raw);XCTAssertEqual(try FileNotesStore(url:portable).snapshot(),persisted)
        XCTAssertEqual(try FileNotesStore(url:portable).snapshot().notes.first{$0.id==saved.id}?.stickers.first?.art.data,sticker.data)
        XCTAssertEqual(try FileNotesStore(url:portable).snapshot().folders.first{$0.id=="personal"}?.customCover?.data,folderArtwork.data)
        capture("source",source);capture("corrupt-source",bad);capture("notebook-before",rawBefore,"public.json")
        capture("notebook-installed",raw,"public.json");capture("notebook-after-removal",afterRemoval,"public.json")
        capture("portable",portableRaw,"public.json");capture("explicit-draft",draftRaw,"public.json")
        capture("actual-star",sticker.data,"public.png");capture("actual-crab",folderArtwork.data,"public.png")
        try fm.removeItem(at:dir);XCTAssertFalse(fm.fileExists(atPath:dir.path))
        #if targetEnvironment(simulator)
        let platform="iPhoneSimulator"
        #else
        let platform="host-not-iPhoneSimulator"
        #endif
        print("PAPER_ACTUAL_SELECTED_PACK platform=\(platform) source=\(paperAssetSHA256(source)) manifest=\(manifestSHA) installed=2 star=\(paperAssetSHA256(sticker.data)) crab=\(paperAssetSHA256(folderArtwork.data)) notebook=\(paperAssetSHA256(raw)) portable=\(paperAssetSHA256(portableRaw)) afterRemoval=\(paperAssetSHA256(afterRemoval)) exactCleanup=true filesPickerSelection=false")
    }
}
