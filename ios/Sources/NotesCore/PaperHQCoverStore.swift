import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct PaperHQCoverRow:Decodable,Hashable,Sendable{
    public let id:String,title:String,sha:String,type:String,width:Int,height:Int
    public let byteCount:Int
    enum CodingKeys:String,CodingKey{case id,title,sha,type,width,height;case byteCount="bytes"}
}
private struct PaperHQCoverIndex:Decodable{let id:String,version:Int,format:String,entries:[PaperHQCoverRow]}
public enum PaperHQCoverFailure:Error{case invalidArtwork,unsupportedPack,incomplete,privateStorage}
/// Optional original cover art. Native file-picker/authorization lives with the caller.
public actor PaperHQCoverStore{
    private let directory:URL
    private let complete:Result<PaperCompleteArtworkCatalog?,Error>
    private struct BuiltInLocation{let row:PaperHQCoverRow,wire:PaperCompleteArtworkCatalog.Wire,offset:UInt64}
    private struct BuiltInIndex{let locations:[String:BuiltInLocation],rows:[PaperHQCoverRow],packs:Set<String>}
    private var builtInIndex:BuiltInIndex?
    public init(directory:URL){self.directory=directory;self.complete=Result{try PaperCompleteArtworkCatalog.app()}}
    init(directory:URL,complete:PaperCompleteArtworkCatalog?){self.directory=directory;self.complete = .success(complete)}
    private func builtIn()throws->BuiltInIndex{
        if let cached=builtInIndex{return cached}
        var locations=[String:BuiltInLocation](),rows=[PaperHQCoverRow](),packs=Set<String>()
        if let catalog=try complete.get(){
            for wire in catalog.files(.originalCover){
                let (data,start)=try catalog.header(wire,magic:Self.magic,limit:1048576)
                let ix=try Self.manifest(data)
                guard ix.id==wire.id,ix.entries.count==wire.entries,packs.insert(ix.id).inserted else{throw PaperHQCoverFailure.invalidArtwork}
                var offset=start
                for row in ix.entries{
                    guard locations[row.id]==nil else{throw PaperHQCoverFailure.invalidArtwork}
                    locations[row.id]=BuiltInLocation(row:row,wire:wire,offset:offset);rows.append(row);offset+=UInt64(row.byteCount)
                }
                guard offset==UInt64(wire.bytes) else{throw PaperHQCoverFailure.invalidArtwork}
            }
        }
        let result=BuiltInIndex(locations:locations,rows:rows,packs:packs);builtInIndex=result;return result
    }
    public func builtInPackIDs()throws->Set<String>{try builtIn().packs}
    public func includesCompleteArtwork()throws->Bool{try complete.get() != nil}
    private static let magic=Data("GRAPSEE-PAPER-HQ\n".utf8)
    private static let pins:[String:String]=["paper-cover-original-001":"1ac6e128f7f43b8733d911a59a85e2fbc87562b6603afb6a3958e9ef2268b14e","paper-cover-original-002":"f1b40ce1562cdaf6dd59cb56aedc2d61832bbae230aadfa35ad1ec5efd136149","paper-cover-original-003":"4b75e260b057fa26c3b00f891525479299b8cba7da1d5af438f41de186248656","paper-cover-original-004":"7c9f813f049f5cf6356d7bafac8d7abcc172b25600b6e9c5755fbde7aebba4ef","paper-cover-original-005":"8beac7f2156765b1aa7564293bc94a22ccb8c5a08f7d59234ad954196faca343","paper-cover-original-006":"a94fda16a327ca8b0ff853455dbc025319257ab53cd221be46092e4fcf43e262","paper-cover-original-007":"b8fec2c346e54b46604157883279acde3e76078f567ad8c34afacf3920ff69b5","paper-cover-original-008":"970e700a54ab25301d9b4d4754fe96509fac10462b15ff2feda1b479feaa15df","paper-cover-original-009":"08ce7a5c96427d2fa92e6fde3d0afb2daf666aa3e6a8253893acf0abc0e924cd","paper-cover-original-010":"39e38b0c07fe083840ecd638f05a9bf645d18c88aeb37d10e904267c59538db4","paper-cover-original-011":"b24ed848deb133e4dc8e18d8c2d21ce307ce2556dd9019c0c1b42f37020d8b6b","paper-cover-original-012":"bac14ef456b967f341ca46d279e3463911962c3862115f69f545a3a7518918eb","paper-cover-original-013":"c4a4111ce9c2bea5142482285b97efd78efc54b25ebc2feeed0378f5e3721641","paper-cover-original-014":"910a617dee2533ad8d93192ad37ad292a644fd033a11e9ec87fc93217208a27e","paper-cover-original-015":"6dda452a3a0d5e052f11483314c324e2bd33d00ac1499023e7b418b4bfb63f3e","paper-cover-original-016":"adf7717b973a698da1c3f8123c728c0ad230ddca85d9cc6349553b85755dba0d","paper-cover-original-017":"f3bc386a17f139f1bc2379c58a1dbf41f262f78743e9662273d26e3e40079538","paper-cover-original-018":"79e8cfb69a890761315abaf5da4a93bd7c36a6fbc6d064d81f38fb60a166c769","paper-cover-original-019":"a269df352bc8e77b02fdbd810110d3668e8876aefb1ecd39f3aaba90116eb288","paper-cover-original-020":"89ec2707acf553bcaf346281b5fea2488ba9f567767194de46cecd0334d661d4","paper-cover-original-021":"159ce3d6e3c7a984de36518032409ef43e02e2b0d801083d704d5aaf4c14b343","paper-cover-original-022":"bd3f74969f34e3a7211aaecf152349f57cef14b40d57901aaf350ece170549f0","paper-cover-original-023":"04ebed62ec8eb2ef17dcad57b214fce405ad2c02f92c84fbe9699786f235d427","paper-cover-original-024":"2d6f55a6e2d9847c118be182335b5e507097fbd7663c1c40f47e38d561a1b564","paper-cover-original-025":"7b03378719fc5ccdd0d37a553658bc057244c4f625293408ac07418039a3e591","paper-cover-original-026":"5516ee2685e046135f187bdb0f061a2d697f7e77ab69145e936fedc4e9529b04","paper-cover-original-027":"4372228113af4650fd295cace6031e603119da62695508cb485001f1ebbd8738","paper-cover-original-028":"7f944485907f9ce797b74cfbc9081c2cfeef4ffce30c20eee17c22d8a7a392a0","paper-cover-original-029":"fb2ee05817a07a78df2e4954e5f88f7164448c4c5fb925c9ebe828dffb709a66","paper-cover-original-030":"1cbc4e3406f8d7d43b34541806d2c73274063e5043f1edec634cb0633bf59457","paper-cover-original-031":"9341705cb5773b2337dc4b2245766217e5ed5e1d5b044b19a88625f47d400976","paper-cover-original-032":"3350d2546acd86e4002a57b5414d0717a3d2da80f21fe982386144a32f63e06d","paper-cover-original-033":"2e21a965559f8a1d2906a69003e63ae3e14cbbe56747ab1584d563d8b1062e5c","paper-cover-original-034":"d15f5c5d9bf97423b68dcced9a79af326628981fff23501192dc89a1de557d09","paper-cover-original-035":"7700814962a7e01f390547ebe6f45e36e4ff3e28de1a9d382b1d2cefe5ba06c7","paper-cover-original-036":"3c35aa11c97c4263aae12d28d110f91feb5648a04c07594c6c78a7de6e08da4b","paper-cover-original-037":"8c6b8198a809ec02da4aedcab2d8eeca76d47f673abae5587327cc266e2c0cb5","paper-cover-original-038":"674ae5fffdd1178cb906a7ad5141805fc6d7c4c436fb56175e0759aaed4f851c","paper-cover-original-039":"fc7658666450acbf1fd4a980b910c0bf3c09f27337b12693b37793743d9121eb","paper-cover-original-040":"d4b2f4fb5fb886416778228a44b758b34a56e099b6fd31e3b35f4d4c604850d8","paper-cover-original-041":"f0919c783347a06e377e97ab8ce1728c62c4e2902da9839de29ea7947208cf8e","paper-cover-original-042":"4da4c09236cb0dab4d4eb882d9608a8af27b1efb289c2a7b3d4f54b5877148c3","paper-cover-original-043":"42d8624523a2b3280807ac5d4966c1f181423a9b33bfd42a02f3d36399073349","paper-cover-original-044":"c0643a50f6e560b47df03af299cf4766666c4cb8cca5ca810c44f9ee3894a2ee","paper-cover-original-045":"a5bd4bb0b376d9c55a07d799cf274dc25bb009cca4fd325b7e6161c8c43d8534","paper-cover-original-046":"4aa39cf25ccba5065767dd8e7bf408f3c2faa9dae778470b8d20c0a241120769","paper-cover-original-047":"d980268b367628b57a24b63b175faac170c60af2b9a9770b602aba02a99a7486","paper-cover-original-048":"fa50504352d6485a5a06832e61a7783aff75c7db4bc528e6a10d05c01915b9fa","paper-cover-original-049":"a95a1a3972cf20c9e283ff517e6a3de1698ab999f595b67b52e3e340bd4a3b59","paper-cover-original-050":"bb17687e73ceb23ae90e88e8a22011172d84e316b1a88320ad8b467b6ee3d865","paper-cover-original-051":"76cfdcd27b19586497ee3774ebad51f7d4e7466a13fafc28f3a5480528bc6661","paper-cover-original-052":"b4e905b292628e827c0c83440f9055f2a4c75e988f689823ca2b565749a7d4a2","paper-cover-original-053":"bb20640421d8135fc1f282d5c85aeee91c9bb7d8a79444196e4474bc6d034916","paper-cover-original-054":"e8f36b3394482a6653cb545bcfcf16c1ea279d1fe05d8e37dc5616abcfe08911","paper-cover-original-055":"60d04a6d874d473afd58694ba3373839a5a01b13bd8128cf38435d4a01d6fe3f","paper-cover-original-056":"f5559b0a3975adc492f74a524be66eac4c25eca1a17f30f2883f02c50ea7ba02","paper-cover-original-057":"b25a40086418c31f369ef711553a1cae3caf38e053376521bd84b55b72c01814","paper-cover-original-058":"e65956cca542684652dd406ad03fbc06292df55e1d9c3522681e5776cb0991a5","paper-cover-original-059":"acd9a5134ecb6f88575fb2debe1851d4990f7d077dd82bd86def6961b1b1aa00","paper-cover-original-060":"6ea110c34486e897807ec46316573923aaed83be98514d1398320019feaed5fd"]
    private static func exact(_ h:FileHandle,_ n:Int)throws->Data{
        guard n>0,n<=10485760 else{throw PaperHQCoverFailure.invalidArtwork}
        var b=Data();b.reserveCapacity(n);while b.count<n{guard let part=try h.read(upToCount:n-b.count),!part.isEmpty else{throw PaperHQCoverFailure.incomplete};b.append(part)};return b
    }
    private static func header(_ h:FileHandle)throws->(PaperHQCoverIndex,UInt64){
        guard try exact(h,magic.count)==magic else{throw PaperHQCoverFailure.unsupportedPack}
        let n=try exact(h,4).reduce(0){($0<<8)|Int($1)};guard (1...1048576).contains(n) else{throw PaperHQCoverFailure.invalidArtwork}
        let data=try exact(h,n),validated=try manifest(data)
        return (validated,UInt64(magic.count+4+n))
    }
    private static func manifest(_ data:Data)throws->PaperHQCoverIndex{
        let sha=paperAssetSHA256(data);guard let trusted=pins.first(where:{$0.value==sha})?.key else{throw PaperHQCoverFailure.unsupportedPack}
        let v=try JSONDecoder().decode(PaperHQCoverIndex.self,from:data);guard v.id==trusted,v.format=="grapsee-paper-cover-source-pack",v.version==1,(1...512).contains(v.entries.count),v.entries.allSatisfy({(1...10485760).contains($0.byteCount)}),v.entries.reduce(0,{$0+$1.byteCount})<=67108864 else{throw PaperHQCoverFailure.invalidArtwork}
        return v
    }
    private func dir()throws->URL{
        let fm=FileManager.default;try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let v=try directory.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey]);guard v.isDirectory==true,v.isSymbolicLink != true else{throw PaperHQCoverFailure.privateStorage};return directory
    }
    private func file(_ id:String)throws->URL{guard Self.pins[id] != nil else{throw PaperHQCoverFailure.unsupportedPack};return try dir().appendingPathComponent(id+".gpaperhq")}
    private func checked(_ url:URL)throws->(PaperHQCoverIndex,UInt64){
        let v=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey]);guard v.isRegularFile==true,v.isSymbolicLink != true,let sz=v.fileSize else{throw PaperHQCoverFailure.invalidArtwork}
        let f=try FileHandle(forReadingFrom:url);defer{try? f.close()};let (ix,at)=try Self.header(f)
        guard try file(ix.id).standardizedFileURL==url.standardizedFileURL,UInt64(sz)==at+UInt64(ix.entries.reduce(0,{$0+$1.byteCount})) else{throw PaperHQCoverFailure.invalidArtwork};return(ix,at)
    }
    /// Validates each pinned source as it is streamed; partial/rejected imports never replace an installation.
    public func install(from input:URL)throws->String{
        let tmp=try dir().appendingPathComponent(".paperhq-"+UUID().uuidString+".partial")
        guard FileManager.default.createFile(atPath:tmp.path,contents:nil) else{throw PaperHQCoverFailure.privateStorage}
        defer{try? FileManager.default.removeItem(at:tmp)}
        let src=try FileHandle(forReadingFrom:input);defer{try? src.close()}
        let dest=try FileHandle(forWritingTo:tmp);defer{try? dest.close()}
        var total=0;while let b=try src.read(upToCount:65536),!b.isEmpty{total+=b.count;guard total<=68157468 else{throw PaperHQCoverFailure.invalidArtwork};try dest.write(contentsOf:b)}
        try dest.synchronize();try dest.close()
        let staged=try FileHandle(forReadingFrom:tmp);defer{try? staged.close()};let (ix,_)=try Self.header(staged)
        guard !(try builtInPackIDs()).contains(ix.id) else{throw PaperHQCoverFailure.unsupportedPack}
        for r in ix.entries{guard paperAssetSHA256(try Self.exact(staged,r.byteCount))==r.sha else{throw PaperHQCoverFailure.invalidArtwork}}
        guard (try staged.read(upToCount:1))?.isEmpty != false else{throw PaperHQCoverFailure.invalidArtwork}
        let target=try file(ix.id)
        let ok=tmp.withUnsafeFileSystemRepresentation{a in target.withUnsafeFileSystemRepresentation{b in if let a,let b{return rename(a,b)==0};return false}}
        guard ok else{throw PaperHQCoverFailure.privateStorage};return ix.id
    }
    public func rows()throws->[PaperHQCoverRow]{
        let built=try builtIn();var out=built.rows;var seen=Set(out.map(\.id))
        for id in Self.pins.keys.sorted() where !built.packs.contains(id){let url=try file(id);if FileManager.default.fileExists(atPath:url.path){let (ix,_)=try checked(url);for row in ix.entries where seen.insert(row.id).inserted{out.append(row)}}};return out
    }
    public func original(for expected:PaperHQCoverRow)throws->Data?{
        let built=try builtIn()
        if let entry=built.locations[expected.id]{
            guard expected==entry.row,let catalog=try complete.get() else{return nil}
            return try catalog.leaf(entry.wire,offset:entry.offset,count:entry.row.byteCount,sha:entry.row.sha)
        }
        for id in Self.pins.keys.sorted() where !built.packs.contains(id){let url=try file(id);guard FileManager.default.fileExists(atPath:url.path) else{continue};let (ix,start)=try checked(url);var at=start
            for row in ix.entries{if row.id==expected.id{guard row==expected else{return nil};let f=try FileHandle(forReadingFrom:url);defer{try? f.close()};try f.seek(toOffset:at);let b=try Self.exact(f,row.byteCount);guard paperAssetSHA256(b)==row.sha else{throw PaperHQCoverFailure.invalidArtwork};return b};at+=UInt64(row.byteCount)}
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
    public func remove(pack:String)throws{guard !(try builtInPackIDs()).contains(pack) else{throw PaperHQCoverFailure.unsupportedPack};let url=try file(pack);if FileManager.default.fileExists(atPath:url.path){try FileManager.default.removeItem(at:url)}}
}
