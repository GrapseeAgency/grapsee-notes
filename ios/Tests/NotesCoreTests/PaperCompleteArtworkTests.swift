import Foundation
import XCTest
@testable import NotesCore

final class PaperCompleteArtworkTests:XCTestCase{
    private var assets:URL{URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/PaperAssets")}
    func testSourceOnlyMissingCompleteInputRejected()throws{
        let empty=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:empty,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:empty)}
        XCTAssertThrowsError(try PaperCompleteArtworkCatalog(root:empty))
        let store=try PaperAssetCatalogStore(root:empty.appendingPathComponent("local"),bundledDirectory:assets.appendingPathComponent("starter"))
        XCTAssertFalse(store.includesCompleteArtwork);XCTAssertEqual(try store.snapshot().items.count,82)
        XCTAssertFalse(FileManager.default.fileExists(atPath:empty.appendingPathComponent("local").path))
    }
    func testActualCompleteFirstLaunchDirectRoleProjectionAndSelection()async throws{
        guard let input=ProcessInfo.processInfo.environment["GRAPSEE_COMPLETE_ARTWORK_TEST_SOURCE"] else{throw XCTSkip("Complete signed-resource source input was not supplied to this host-only check.")}
        let source=URL(fileURLWithPath:input,isDirectory:true),complete=try PaperCompleteArtworkCatalog(root:source)
        XCTAssertEqual(complete.wires.count,132);XCTAssertEqual(complete.wires.reduce(Int64(0)){$0+$1.bytes},2987576036)
        let empty=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:empty,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:empty)}
        let hints=try PaperSearchHints.decode(Data(contentsOf:assets.appendingPathComponent("paper-asset-search-metadata-v1.json")))
        let catalog=try PaperAssetCatalogStore(root:empty.appendingPathComponent("compatibility"),bundledDirectory:assets.appendingPathComponent("starter"),availableManifest:Data(contentsOf:assets.appendingPathComponent("available-packs.json")),searchHints:hints,complete:complete)
        let hq=PaperHQCoverStore(directory:empty.appendingPathComponent("hq"),complete:complete),style=PaperStylePackStore(directory:empty.appendingPathComponent("style"),complete:complete)
        let snap=try catalog.snapshot(),originals=try await hq.rows(),styles=try await style.rows()
        XCTAssertTrue(catalog.includesCompleteArtwork)
        XCTAssertEqual(snap.packs.filter{$0.bundled && $0.installed}.count,56)
        XCTAssertTrue(snap.packs.allSatisfy{$0.bundled && $0.installed && $0.problem==nil})
        let hqp=try await hq.builtInPackIDs(),sp=try await style.builtInPackIDs();XCTAssertEqual(hqp.count,60);XCTAssertEqual(sp.count,17)
        XCTAssertEqual(originals.count,2044);XCTAssertEqual(styles.count,3615)
        var owner=[String:(sha:String,roles:Set<String>)]()
        func register(_ id:String,_ sourceSHA:String,_ roles:Set<String>)throws{
            let hint=try XCTUnwrap(hints.rows[id]);XCTAssertEqual(hint.sha,sourceSHA,id);XCTAssertTrue(roles.isSubset(of:hint.roles),id)
            if let old=owner[id]{XCTAssertEqual(old.sha,sourceSHA,id);owner[id]=(old.sha,old.roles.union(roles))}
            else{owner[id]=(sourceSHA,roles)}
        }
        for row in snap.items{try register(row.id,row.sourceSHA256,row.roles)}
        for row in originals{try register(row.id,row.sha,["cover"])}
        for row in styles{try register(row.id,row.sha,[row.role]);XCTAssertEqual(hints.rows[row.id]?.category,PaperAssetCatalogStore.styleCategory(row.category))}
        XCTAssertEqual(owner.count,20851);XCTAssertEqual(Set(owner.keys),Set(hints.rows.keys))
        for (id,value) in owner{XCTAssertEqual(value.roles,hints.rows[id]?.roles,id)}
        for (role,count) in [("sticker",12688),("folder",2947),("cover",2044),("widget",3565),("surface",50)]{
            XCTAssertEqual(owner.values.filter{$0.roles.contains(role)}.count,count,role)
        }
        XCTAssertEqual(snap.search(role:"sticker").count,12688);XCTAssertEqual(snap.search(role:"folder").count,2947)
        // Every signed wire is registered from its actual ordered leaf
        // headers; independently sample one real selection from each wire.
        let compat=Dictionary(uniqueKeysWithValues:snap.items.map{($0.id,$0)}),covers=Dictionary(uniqueKeysWithValues:originals.map{($0.id,$0)}),stationery=Dictionary(uniqueKeysWithValues:styles.map{($0.id,$0)})
        for wire in complete.wires{
            let magic=wire.kind == .compatibility ? PaperAssetCatalogStore.magic:Data((wire.kind == .originalCover ? "GRAPSEE-PAPER-HQ\n":"GRAPSEE-PAPER-STYLES\n").utf8)
            let (data,_)=try complete.header(wire,magic:magic,limit:2097152)
            let raw=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any]),rows=try XCTUnwrap(raw["entries"] as? [[String:Any]])
            for row in rows{
                let id=try XCTUnwrap(row["id"] as? String)
                switch wire.kind{
                case .compatibility:XCTAssertEqual(compat[id]?.sha256,row["sha256"] as? String,id)
                case .originalCover:XCTAssertEqual(covers[id]?.sha,row["sha"] as? String,id)
                case .stationery:XCTAssertEqual(stationery[id]?.sha,row["sha"] as? String,id)
                }
            }
            let first=try XCTUnwrap(rows.first?["id"] as? String)
            switch wire.kind{
            case .compatibility:
                let row=try XCTUnwrap(compat[first]),role=try XCTUnwrap(row.roles.sorted().first)
                XCTAssertEqual(paperAssetSHA256(try catalog.loadPreview(row,role:role)),row.sha256)
            case .originalCover:
                let row=try XCTUnwrap(covers[first]),bytes=try await hq.original(for:row)
                XCTAssertEqual(paperAssetSHA256(try XCTUnwrap(bytes)),row.sha)
            case .stationery:
                let row=try XCTUnwrap(stationery[first]),bytes=try await style.bytes(for:row)
                XCTAssertEqual(paperAssetSHA256(try XCTUnwrap(bytes)),row.sha)
            }
        }
        // True native store search and real source ownership, not metadata
        // entries alone. No application support pack was ever imported.
        let coverIndex=PaperAssetCatalogStore.coverOriginalSearch(originals,hints:hints)
        XCTAssertEqual(coverIndex.find("rooftop in Bangladesh",role:"cover",category:nil).first?.id,"paper18:gp18-c12")
        let styleIndex=PaperAssetCatalogStore.styleSearch(styles,hints:hints)
        let flower=try XCTUnwrap(styleIndex.find("orange marigolds blue pruning snips",role:"surface",category:"writing-paper").first)
        XCTAssertEqual(flower.id,"paper02:p01-01")
        XCTAssertTrue(styleIndex.find("orange marigolds blue pruning snips",role:"cover",category:nil).isEmpty)
        XCTAssertFalse(styleIndex.find("pink cosmos focus",role:"widget",category:"focus").isEmpty)
        XCTAssertTrue((try FileManager.default.contentsOfDirectory(atPath:empty.path)).isEmpty)
        print("Actual clean-store hosted native-reader projection: 20,851 IDs, 12,688 stickers, 2,947 folders, 2,044 original covers, 3,565 widgets, 50 papers, 132 validated actual selected source leaves; no local import.")
    }
}
