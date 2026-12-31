import Foundation
import XCTest
@testable import NotesCore
final class PaperAssetCatalogTests:XCTestCase {
    private let art=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg==")!
    private var base:URL {URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/PaperAssets",isDirectory:true)}
    private func temporary()->URL{FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)}
    private func store(_ root:URL,free:Int64=Int64.max)throws->PaperAssetCatalogStore{
        try PaperAssetCatalogStore(root:root,bundledDirectory:base.appendingPathComponent("starter"),availableManifest:Data(contentsOf:base.appendingPathComponent("available-packs.json")),usableBytes:{_ in free})
    }
    private func row(id:String="fixture:art",title:String="Synthetic fixture")->[String:Any]{
        ["id":id,"title":title,"category":"fixture","roles":["sticker"],"sourceSHA256":paperAssetSHA256(art),
          "sourceName":"Synthetic host test","sha256":paperAssetSHA256(art),"width":2,"height":3,"byteCount":art.count]
    }
    private func pack(url:URL,id:String="fixture-pack",rows:[[String:Any]]?=nil,payload:[Data]?=nil,extra:Data=Data())throws{
        let m:[String:Any]=["format":"grapsee-paper-asset-catalog","version":1,"packId":id,"title":"Fixture pack","entries":rows ?? [row()]]
        let raw=try JSONSerialization.data(withJSONObject:m)
        var out=PaperAssetCatalogStore.magic,n=UInt32(raw.count).bigEndian
        withUnsafeBytes(of:&n){out.append(contentsOf:$0)};out.append(raw)
        (payload ?? [art]).forEach{out.append($0)};out.append(extra);try out.write(to:url)
    }
    private func noPartial(_ root:URL)throws{
        if FileManager.default.fileExists(atPath:root.path){
            XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath:root.path).contains{$0.hasPrefix(".stage-")})
        }
    }
    func testActualBundledCatalogDecodesAllArt()throws{
        let root=temporary();defer{try? FileManager.default.removeItem(at:root)}
        let store=try store(root),s=try store.snapshot()
        XCTAssertEqual(s.items.count,82);XCTAssertEqual(Set(s.items.map{$0.id}).count,82)
        XCTAssertEqual(s.search(category:"winter-kittens").count,25)
        XCTAssertEqual(s.search(category:"marine").count,25)
        XCTAssertEqual(s.search(role:"folder").count,12);XCTAssertEqual(s.search(role:"cover").count,8);XCTAssertEqual(s.search(role:"sticker").count,74)
        XCTAssertTrue(s.search("snowboarding",role:"sticker").contains{$0.title=="Snowboarding kitten"})
        XCTAssertEqual(s.items.reduce(0,{$0+$1.byteCount}),10_158_410)
        for e in s.items{
            let b=try store.load(e);XCTAssertEqual(paperAssetSHA256(b),e.sha256)
            if e.roles.contains("sticker"){XCTAssertEqual(try store.loadSticker(e).sha256,e.sha256)}
            if e.roles.contains("cover") || e.roles.contains("folder"){XCTAssertEqual(try store.loadCover(e).data,b)}
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath:root.path))
    }
    func testActualInstallReopenSelectionAndRemovePreservesEmbeddedArtwork()throws{
        let dir=temporary();try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let root=dir.appendingPathComponent("packs"),url=dir.appendingPathComponent("fixture.gpaperpack")
        let initial=try store(root),before=try initial.snapshot();try pack(url:url)
        let actual=try initial.install(from:url)
        XCTAssertTrue(actual.installed);XCTAssertFalse(actual.bundled);XCTAssertEqual(actual.entryCount,1)
        let reopened=try store(root),after=try reopened.snapshot()
        XCTAssertEqual(after.items.count,before.items.count+1)
        let e=try XCTUnwrap(after.items.first(where:{$0.id=="fixture:art"})),embedded=try reopened.loadSticker(e)
        XCTAssertEqual(embedded.data,art)
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);XCTAssertTrue(draft.addSticker(embedded))
        XCTAssertThrowsError(try reopened.install(from:url))
        let stale=PaperAssetPackStatus(id:actual.id,title:"Stale",entryCount:actual.entryCount,byteCount:actual.byteCount,
            manifestSha256:actual.manifestSha256,bundled:false,installed:true)
        XCTAssertFalse(try reopened.remove(expected:stale));XCTAssertTrue(try reopened.remove(expected:actual))
        let fresh=try store(root);XCTAssertEqual(try fresh.snapshot().items,before.items)
        XCTAssertThrowsError(try fresh.load(e));XCTAssertEqual(draft.stickers.first?.art.data,art)
        XCTAssertFalse(try fresh.remove(expected:actual));try noPartial(root)
    }
    func testActualMalformedDuplicateTruncatedAndLowStorageNeverPublish()throws{
        let dir=temporary();try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let root=dir.appendingPathComponent("packs"),url=dir.appendingPathComponent("fixture.gpaperpack")
        let store=try store(root),before=try store.snapshot()
        func reject(_ make:()throws->Void)throws{
            try make();XCTAssertThrowsError(try store.install(from:url))
            XCTAssertEqual(try store.snapshot(),before);try noPartial(root)
        }
        var corrupt=art;corrupt[30]^=1
        try reject{try pack(url:url,payload:[corrupt])}
        try reject{try pack(url:url,payload:[Data(art.dropLast())])}
        try reject{try pack(url:url,extra:Data([0]))}
        try reject{try pack(url:url,rows:[row(),row()],payload:[art,art])}
        try reject{try pack(url:url,rows:[row(id:"../outside")])}
        try reject{var r=row();r["width"]=513;try pack(url:url,rows:[r])}
        try reject{var r=row();r["byteCount"]=PaperAssetPackLimits.bytes;try pack(url:url,rows:[r])}
        try reject{var r=row();r["path"]="../../outside";try pack(url:url,rows:[r])}
        try reject{try pack(url:url,id:"starter")}
        try reject{try pack(url:url,rows:[row(id:before.items[0].id)])}
        let low=try self.store(root,free:0);try pack(url:url)
        XCTAssertThrowsError(try low.install(from:url));XCTAssertEqual(try low.snapshot(),before);try noPartial(root)
        XCTAssertFalse(FileManager.default.fileExists(atPath:dir.appendingPathComponent("outside").path))
    }

    func testTwoInstancesReinstallActualSamePngDifferentRoleCannotAuthorizeOldSelection()throws{
        let dir=temporary();try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let root=dir.appendingPathComponent("packs"),url=dir.appendingPathComponent("fixture.gpaperpack")
        let first=try store(root)
        var original=row();original["roles"]=["sticker","folder"];try pack(url:url,rows:[original])
        let installed=try first.install(from:url)
        let stale=try XCTUnwrap(first.snapshot().items.first(where:{$0.id=="fixture:art"}))
        XCTAssertEqual(try first.loadSticker(stale).data,art)
        let other=try store(root);XCTAssertTrue(try other.remove(expected:installed))
        var changed=row(title:"Changed title");changed["roles"]=["cover"];try pack(url:url,rows:[changed])
        _=try other.install(from:url)
        XCTAssertEqual(try first.load(stale),art)
        XCTAssertThrowsError(try first.loadSticker(stale));XCTAssertThrowsError(try first.loadCover(stale))
        let current=try XCTUnwrap(first.snapshot().items.first(where:{$0.id=="fixture:art"}))
        XCTAssertEqual(current.roles,["cover"]);XCTAssertEqual(current.title,"Changed title")
        XCTAssertEqual(try first.loadCover(current).data,art)
    }

    func testActualInterruptedPrivatePackStagesOnlyCleanOnExplicitInstall()throws{
        let dir=temporary();try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let root=dir.appendingPathComponent("packs"),url=dir.appendingPathComponent("fixture.gpaperpack")
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let stage=root.appendingPathComponent(".stage-"+UUID().uuidString),removed=root.appendingPathComponent(".removed-"+UUID().uuidString)
        let unrelated=root.appendingPathComponent(".stage-not-a-uuid")
        for d in [stage,removed,unrelated]{
            try FileManager.default.createDirectory(at:d,withIntermediateDirectories:false);try Data([7,8,9]).write(to:d.appendingPathComponent("bytes"))
        }
        let note=dir.appendingPathComponent("user-note.json");try Data([1,2,3,4]).write(to:note)
        try FileManager.default.createSymbolicLink(at:stage.appendingPathComponent("nested-link"),withDestinationURL:note)
        let external=root.appendingPathComponent(".stage-"+UUID().uuidString)
        try FileManager.default.createSymbolicLink(at:external,withDestinationURL:dir)
        let catalog=try store(root);_=try catalog.snapshot()
        for d in [stage,removed,unrelated,external]{XCTAssertTrue(FileManager.default.fileExists(atPath:d.path))}
        try pack(url:url);let installed=try catalog.install(from:url)
        XCTAssertFalse(FileManager.default.fileExists(atPath:stage.path));XCTAssertFalse(FileManager.default.fileExists(atPath:removed.path))
        XCTAssertEqual(try Data(contentsOf:unrelated.appendingPathComponent("bytes")),Data([7,8,9]))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath:external.path),dir.path)
        XCTAssertEqual(try Data(contentsOf:note),Data([1,2,3,4]))
        XCTAssertTrue(try catalog.remove(expected:installed));XCTAssertEqual(try Data(contentsOf:note),Data([1,2,3,4]))
    }
    func testLaterKnownDescriptorConflictPreservesLocalBytesAndEmbeddedArtworkUntilExplicitRemove()throws{
        let dir=temporary();try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let root=dir.appendingPathComponent("packs"),localURL=dir.appendingPathComponent("local.gpaperpack"),officialURL=dir.appendingPathComponent("verified.gpaperpack")
        var localRow=row(id:"fixture:local",title:"Local alternate");localRow["roles"]=["sticker","folder"]
        try pack(url:localURL,rows:[localRow]);let old=try store(root),local=try old.install(from:localURL)
        let stale=try XCTUnwrap(old.snapshot().items.first(where:{$0.id=="fixture:local"}))
        let selected=try old.loadSticker(stale),selectedCover=try old.loadCover(stale)
        let bookURL=dir.appendingPathComponent("notebook.json")
        var book=NotesBook(store:FileNotesStore(url:bookURL));try book.reload()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Preserved";draft.body="Exact writing";draft.customCover=selectedCover
        XCTAssertTrue(draft.addSticker(selected));let saved=try book.saveEditorDraft(draft)
        let noteBytes=try Data(contentsOf:bookURL),oldDir=root.appendingPathComponent("pack-fixture-pack")
        let manifestURL=oldDir.appendingPathComponent("manifest.json"),imageURL=oldDir.appendingPathComponent("art").appendingPathComponent(stale.sha256+".png")
        let manifestBytes=try Data(contentsOf:manifestURL),imageBytes=try Data(contentsOf:imageURL)
        try pack(url:officialURL,rows:[row(id:"fixture:official",title:"Verified fixture")])
        let wire=try Data(contentsOf:officialURL),offset=PaperAssetCatalogStore.magic.count
        let length=wire[offset..<(offset+4)].reduce(0){$0*256+Int($1)},digest=paperAssetSHA256(wire[(offset+4)..<(offset+4+length)])
        XCTAssertNotEqual(local.manifestSha256,digest)
        let available=try JSONSerialization.data(withJSONObject:["format":"grapsee-paper-available-packs","version":1,
            "packs":[["packId":local.id,"title":"Fixture pack","entryCount":1,"byteCount":art.count,"manifestSha256":digest]]])
        let upgraded=try PaperAssetCatalogStore(root:root,bundledDirectory:base.appendingPathComponent("starter"),availableManifest:available)
        let snapshot=try upgraded.snapshot(),conflict=try XCTUnwrap(snapshot.packs.first(where:{$0.id==local.id}))
        XCTAssertTrue(conflict.installed);XCTAssertNotNil(conflict.problem);XCTAssertEqual(conflict.manifestSha256,local.manifestSha256)
        XCTAssertEqual(snapshot.items.count,82);XCTAssertFalse(snapshot.items.contains(stale))
        XCTAssertThrowsError(try upgraded.loadSticker(stale));XCTAssertThrowsError(try upgraded.loadCover(stale))
        XCTAssertThrowsError(try upgraded.install(from:officialURL))
        XCTAssertEqual(try Data(contentsOf:manifestURL),manifestBytes);XCTAssertEqual(try Data(contentsOf:imageURL),imageBytes)
        XCTAssertEqual(try Data(contentsOf:bookURL),noteBytes);XCTAssertEqual(try FileNotesStore(url:bookURL).snapshot().notes,[saved])
        XCTAssertFalse(try upgraded.remove(expected:local));XCTAssertTrue(try upgraded.remove(expected:conflict))
        XCTAssertFalse(FileManager.default.fileExists(atPath:oldDir.path))
        let verified=try upgraded.install(from:officialURL);XCTAssertTrue(verified.installed);XCTAssertNil(verified.problem);XCTAssertEqual(verified.manifestSha256,digest)
        XCTAssertEqual(try upgraded.loadSticker(XCTUnwrap(upgraded.snapshot().items.first(where:{$0.id=="fixture:official"}))).data,art)
        XCTAssertThrowsError(try upgraded.loadSticker(stale))
        let reopened=try FileNotesStore(url:bookURL).snapshot();XCTAssertEqual(reopened.notes,[saved])
        XCTAssertEqual(reopened.notes[0].stickers[0].art.data,selected.data);XCTAssertEqual(reopened.notes[0].customCover?.data,selectedCover.data)
        XCTAssertEqual(try Data(contentsOf:bookURL),noteBytes);try noPartial(root)
    }

}
