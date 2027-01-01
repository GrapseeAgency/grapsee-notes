import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct PaperStyleRow:Decodable,Hashable,Sendable{
    public let id:String,title:String,category:String,role:String,sha:String,bytes:Int,pixels:[Int],type:String
    public let purpose:String?,variant:Int?,frame:[Int]?,ink:String?,terms:[String]?
}
private struct PaperStyleIndex:Decodable{let id:String,version:Int,format:String,entries:[PaperStyleRow]}
public enum PaperStyleFailure:Error{case invalidArtwork,unsupportedPack,incomplete,privateStorage}
/// Optional in-app stationery. Native file-picker/authorization lives with the caller.
public actor PaperStylePackStore{
    private let directory:URL
    private let complete:Result<PaperCompleteArtworkCatalog?,Error>
    private struct BuiltInLocation{let row:PaperStyleRow,wire:PaperCompleteArtworkCatalog.Wire,offset:UInt64}
    private struct BuiltInIndex{let locations:[String:BuiltInLocation],rows:[PaperStyleRow],packs:Set<String>}
    private var builtInIndex:BuiltInIndex?
    public init(directory:URL){self.directory=directory;self.complete=Result{try PaperCompleteArtworkCatalog.app()}}
    init(directory:URL,complete:PaperCompleteArtworkCatalog?){self.directory=directory;self.complete = .success(complete)}
    private func builtIn()throws->BuiltInIndex{
        if let cached=builtInIndex{return cached}
        var locations=[String:BuiltInLocation](),rows=[PaperStyleRow](),packs=Set<String>()
        if let catalog=try complete.get(){
            for wire in catalog.files(.stationery){
                let (data,start)=try catalog.header(wire,magic:Self.magic,limit:1048576)
                let ix=try Self.manifest(data)
                guard ix.id==wire.id,ix.entries.count==wire.entries,packs.insert(ix.id).inserted else{throw PaperStyleFailure.invalidArtwork}
                var offset=start
                for row in ix.entries{
                    guard locations[row.id]==nil else{throw PaperStyleFailure.invalidArtwork}
                    locations[row.id]=BuiltInLocation(row:row,wire:wire,offset:offset);rows.append(row);offset+=UInt64(row.bytes)
                }
                guard offset==UInt64(wire.bytes) else{throw PaperStyleFailure.invalidArtwork}
            }
        }
        let result=BuiltInIndex(locations:locations,rows:rows,packs:packs);builtInIndex=result;return result
    }
    public func builtInPackIDs()throws->Set<String>{try builtIn().packs}
    public func includesCompleteArtwork()throws->Bool{try complete.get() != nil}
    private static let magic=Data("GRAPSEE-PAPER-STYLES\n".utf8)
    private static let pins:[String:String]=["paper-style-desk-records":"ef01cc2e2d311e4cba8531da2b0e479f56e41fdd751bf4b7b9b75d3005b123d2","paper-style-companion-authored":"c5657b8974ce0167017fd88f88ac0d52064b05c6ea0854ad4ad8d8484ae60d0c","paper-style-calendar":"1a421bde960182f798c48d50d509b7831e0a3240f5a44af5434a998238cc27cf","paper-style-checklist":"487d4ba560f77e94d765628cea2d2ef2d2d4ee32ee4f02e680da6dbf2c95faba","paper-style-countdown":"293ea2163d1f6f8185286a857d5894bb962511141a6bc095962eb58a6d2b4521","paper-style-daily-thought":"e779f235bf4cee202f816cac36f60625da0fc29bed9defb1b962ab4e77b218cd","paper-style-focus":"15ec540d7704a2bae07443dfa973588bded5602f20e4e2e32867d5c32c6ea82d","paper-style-folder":"fb2bf48ee3547c698f24cbd0f4f6bf7eb928ec8404c48b11e96014a5d66d4f12","paper-style-habit":"eb491403eeb5828e12a236693e17e10175deacefdc12e8b2026f8b58b88612f4","paper-style-mood-journal":"b01abaa443241bf06d93920acf8e78bcab53dec9b216e5475b7845c7bfee7507","paper-style-pinned-note":"52c1494a898f0e85275b323dd50baaf948d6760e9e10526ab1893267bd62fa78","paper-style-quick-note":"6347c79b026dc18a5a1fd7f2e2c07aada51a5a10bebd077f618332eaf7aa010f","paper-style-quick-tools":"5f24bf241e1ad6c54f6af843dc255dae0bceeccd69980489962df57ba306d504","paper-style-reading":"1a30fe3e6c35cdc5762085a14efae1afc1ce909225e067c242f01a0e17925bc2","paper-style-reminder":"ea0b4116345bcf590c88bc955fc3a4ba303934cd0082d53619e9772a1ff7abf0","paper-style-today":"9c6257f4695f3cdbe39791f26eab101c5f9c823d19cf34fa78592904867da234","paper-style-writing-papers":"3584fbb0e33c264d91d832156e036b195daea3157e1108f09d8b284b909f5814"]
    private static func exact(_ h:FileHandle,_ n:Int)throws->Data{
        guard n>0,n<=4194304 else{throw PaperStyleFailure.invalidArtwork}
        var b=Data();b.reserveCapacity(n);while b.count<n{guard let part=try h.read(upToCount:n-b.count),!part.isEmpty else{throw PaperStyleFailure.incomplete};b.append(part)};return b
    }
    private static func header(_ h:FileHandle)throws->(PaperStyleIndex,UInt64){
        guard try exact(h,magic.count)==magic else{throw PaperStyleFailure.unsupportedPack}
        let n=try exact(h,4).reduce(0){($0<<8)|Int($1)};guard (1...1048576).contains(n) else{throw PaperStyleFailure.invalidArtwork}
        let data=try exact(h,n),validated=try manifest(data)
        return (validated,UInt64(magic.count+4+n))
    }
    private static func manifest(_ data:Data)throws->PaperStyleIndex{
        let sha=paperAssetSHA256(data);guard let trusted=pins.first(where:{$0.value==sha})?.key else{throw PaperStyleFailure.unsupportedPack}
        let v=try JSONDecoder().decode(PaperStyleIndex.self,from:data);guard v.id==trusted,v.format=="grapsee-paper-style-pack",v.version==1,(1...512).contains(v.entries.count),v.entries.allSatisfy({(1...4194304).contains($0.bytes)}),v.entries.reduce(0,{$0+$1.bytes})<=67108864 else{throw PaperStyleFailure.invalidArtwork}
        return v
    }
    private func dir()throws->URL{
        let fm=FileManager.default;try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let v=try directory.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey]);guard v.isDirectory==true,v.isSymbolicLink != true else{throw PaperStyleFailure.privateStorage};return directory
    }
    private func file(_ id:String)throws->URL{guard Self.pins[id] != nil else{throw PaperStyleFailure.unsupportedPack};return try dir().appendingPathComponent(id+".gpaperstyles")}
    private func checked(_ url:URL)throws->(PaperStyleIndex,UInt64){
        let v=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey]);guard v.isRegularFile==true,v.isSymbolicLink != true,let sz=v.fileSize else{throw PaperStyleFailure.invalidArtwork}
        let f=try FileHandle(forReadingFrom:url);defer{try? f.close()};let (ix,at)=try Self.header(f)
        guard try file(ix.id).standardizedFileURL==url.standardizedFileURL,UInt64(sz)==at+UInt64(ix.entries.reduce(0,{$0+$1.bytes})) else{throw PaperStyleFailure.invalidArtwork};return(ix,at)
    }
    /// Validates each pinned source as it is streamed; partial/rejected imports never replace an installation.
    public func install(from input:URL)throws->String{
        let tmp=try dir().appendingPathComponent(".paperstyle-"+UUID().uuidString+".partial")
        guard FileManager.default.createFile(atPath:tmp.path,contents:nil) else{throw PaperStyleFailure.privateStorage}
        defer{try? FileManager.default.removeItem(at:tmp)}
        let src=try FileHandle(forReadingFrom:input);defer{try? src.close()}
        let dest=try FileHandle(forWritingTo:tmp);defer{try? dest.close()}
        var total=0;while let b=try src.read(upToCount:65536),!b.isEmpty{total+=b.count;guard total<=68157468 else{throw PaperStyleFailure.invalidArtwork};try dest.write(contentsOf:b)}
        try dest.synchronize();try dest.close()
        let staged=try FileHandle(forReadingFrom:tmp);defer{try? staged.close()};let (ix,_)=try Self.header(staged)
        guard !(try builtInPackIDs()).contains(ix.id) else{throw PaperStyleFailure.unsupportedPack}
        for r in ix.entries{guard paperAssetSHA256(try Self.exact(staged,r.bytes))==r.sha else{throw PaperStyleFailure.invalidArtwork}}
        guard (try staged.read(upToCount:1))?.isEmpty != false else{throw PaperStyleFailure.invalidArtwork}
        let target=try file(ix.id)
        let ok=tmp.withUnsafeFileSystemRepresentation{a in target.withUnsafeFileSystemRepresentation{b in if let a,let b{return rename(a,b)==0};return false}}
        guard ok else{throw PaperStyleFailure.privateStorage};return ix.id
    }
    public func rows(role:String?=nil)throws->[PaperStyleRow]{
        let built=try builtIn();var out=built.rows.filter{role==nil || $0.role==role};var seen=Set(out.map(\.id))
        for id in Self.pins.keys.sorted() where !built.packs.contains(id){let url=try file(id);if FileManager.default.fileExists(atPath:url.path){let (ix,_)=try checked(url);for row in ix.entries where (role==nil || row.role==role) && seen.insert(row.id).inserted{out.append(row)}}};return out
    }
    public func bytes(for expected:PaperStyleRow)throws->Data?{
        let built=try builtIn()
        if let entry=built.locations[expected.id]{
            guard expected==entry.row,let catalog=try complete.get() else{return nil}
            return try catalog.leaf(entry.wire,offset:entry.offset,count:entry.row.bytes,sha:entry.row.sha)
        }
        for id in Self.pins.keys.sorted() where !built.packs.contains(id){let url=try file(id);guard FileManager.default.fileExists(atPath:url.path) else{continue};let (ix,start)=try checked(url);var at=start
            for row in ix.entries{if row.id==expected.id{guard row==expected else{return nil};let f=try FileHandle(forReadingFrom:url);defer{try? f.close()};try f.seek(toOffset:at);let b=try Self.exact(f,row.bytes);guard paperAssetSHA256(b)==row.sha else{throw PaperStyleFailure.invalidArtwork};return b};at+=UInt64(row.bytes)}
        };return nil
    }
    public func packInventory()throws->[String:Bool]{
        let builtin=try builtInPackIDs();var result=[String:Bool]()
        for id in Self.pins.keys.sorted(){
            if builtin.contains(id){result[id]=true;continue}
            let url=try file(id);if FileManager.default.fileExists(atPath:url.path){_=try checked(url);result[id]=true}else{result[id]=false}
        }
        return result
    }
    public func remove(pack:String)throws{guard !(try builtInPackIDs()).contains(pack) else{throw PaperStyleFailure.unsupportedPack};let url=try file(pack);if FileManager.default.fileExists(atPath:url.path){try FileManager.default.removeItem(at:url)}}
}
