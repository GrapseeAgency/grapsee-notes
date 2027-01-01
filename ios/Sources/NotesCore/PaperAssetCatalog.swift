import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

enum PaperAssetPackLimits {
    static let entries=512
    static let bytes=128*1024*1024
    static let manifestBytes=2*1024*1024
}
enum PaperAssetPackError:LocalizedError {
    case rejected(String)
    var errorDescription:String?{switch self{case .rejected(let value):return value}}
}
private func rejectAsset(_ message:String)->PaperAssetPackError{.rejected(message)}
private func assetPattern(_ value:String,_ pattern:String)->Bool {
    value.range(of:pattern,options:.regularExpression)==(value.startIndex..<value.endIndex)
}
private func validAssetText(_ s:String,_ maximum:Int)->Bool {
    !s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && s.utf16.count<=maximum &&
    !s.unicodeScalars.contains(where:{$0.value<32 || (127...159).contains($0.value)})
}
private func packID(_ s:String)->Bool{assetPattern(s,"^[a-z0-9][a-z0-9-]{0,63}$")}
private func digestID(_ s:String)->Bool{s.utf8.count==64 && assetPattern(s,"^[0-9a-f]{64}$")}
private struct AssetFieldKey:CodingKey {
    let stringValue:String
    let intValue:Int?=nil
    init?(stringValue:String){self.stringValue=stringValue}
    init?(intValue:Int){return nil}
}
private func exactAssetFields(_ decoder:Decoder,_ names:Set<String>)throws{
    let actual=try decoder.container(keyedBy:AssetFieldKey.self).allKeys.map{$0.stringValue}
    guard Set(actual)==names else{throw rejectAsset("Unknown asset pack fields.")}
}
struct PaperAssetEntry:Codable,Equatable,Identifiable,Sendable {
    let id:String
    let title:String
    let category:String
    let roles:Set<String>
    let sourceSHA256:String
    let sourceName:String
    let sha256:String
    let width:Int
    let height:Int
    let byteCount:Int
    var isValid:Bool {
        guard assetPattern(id,"^[a-z0-9][a-z0-9:_-]{0,127}$"),validAssetText(title,120),
              assetPattern(category,"^[a-z0-9][a-z0-9-]{0,63}$"),!roles.isEmpty,
              roles.isSubset(of:["sticker","folder","cover"]),digestID(sourceSHA256),
              validAssetText(sourceName,240),digestID(sha256) else{return false}
        if roles.contains("sticker"){
            return (1...NoteStickerLimits.dimension).contains(width) && (1...NoteStickerLimits.dimension).contains(height) &&
            (45...NoteStickerLimits.imageBytes).contains(byteCount)
        }
        return (1...768).contains(width) && (1...768).contains(height) && (45...2*1024*1024).contains(byteCount)
    }
    func matches(_ query:String)->Bool {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return q.isEmpty || [title,category,sourceName,id].contains{$0.range(of:q,options:[.caseInsensitive,.diacriticInsensitive]) != nil}
    }
    init(id:String,title:String,category:String,roles:Set<String>,sourceSHA256:String,sourceName:String,sha256:String,width:Int,height:Int,byteCount:Int){
        self.id=id;self.title=title;self.category=category;self.roles=roles;self.sourceSHA256=sourceSHA256;self.sourceName=sourceName
        self.sha256=sha256;self.width=width;self.height=height;self.byteCount=byteCount
    }
    private enum CodingKeys:String,CodingKey{case id,title,category,roles,sourceSHA256,sourceName,sha256,width,height,byteCount}
    init(from decoder:Decoder)throws{
        try exactAssetFields(decoder,["id","title","category","roles","sourceSHA256","sourceName","sha256","width","height","byteCount"])
        let c=try decoder.container(keyedBy:CodingKeys.self)
        let roles=try c.decode([String].self,forKey:.roles)
        guard Set(roles).count==roles.count else{throw rejectAsset("Duplicate asset role.")}
        self.init(id:try c.decode(String.self,forKey:.id),title:try c.decode(String.self,forKey:.title),category:try c.decode(String.self,forKey:.category),
            roles:Set(roles),sourceSHA256:try c.decode(String.self,forKey:.sourceSHA256),sourceName:try c.decode(String.self,forKey:.sourceName),
            sha256:try c.decode(String.self,forKey:.sha256),width:try c.decode(Int.self,forKey:.width),height:try c.decode(Int.self,forKey:.height),
            byteCount:try c.decode(Int.self,forKey:.byteCount))
        guard isValid else{throw rejectAsset("Invalid asset entry.")}
    }
    static func ==(a:PaperAssetEntry,b:PaperAssetEntry)->Bool{
        a.id==b.id && Array(a.title.utf16)==Array(b.title.utf16) && a.category==b.category && a.roles==b.roles &&
        a.sourceSHA256==b.sourceSHA256 && Array(a.sourceName.utf16)==Array(b.sourceName.utf16) &&
        a.sha256==b.sha256 && a.width==b.width && a.height==b.height && a.byteCount==b.byteCount
    }
}
struct PaperAssetPackStatus:Equatable,Identifiable,Sendable {
    let id:String
    let title:String
    let entryCount:Int
    let byteCount:Int64
    let manifestSha256:String?
    let bundled:Bool
    let installed:Bool
    var problem:String?=nil
}
struct PaperAssetCatalogSnapshot:Equatable,Sendable {
    let items:[PaperAssetEntry], packs:[PaperAssetPackStatus]
    private let searchIndex:PaperSearchIndex
    init(items:[PaperAssetEntry],packs:[PaperAssetPackStatus],hints:PaperSearchHints = .empty){
        self.items=items;self.packs=packs;self.searchIndex=PaperSearchIndex(items,hints)
    }
    static func ==(a:Self,b:Self)->Bool{a.items==b.items && a.packs==b.packs}
    /// A verified descriptor may reappear after explicitly removing a
    /// conflicting local pack with different manifest bytes. Confirm the
    /// actual removal and absence of that installed identity, not equality
    /// with an available-only descriptor. A concurrent reinstall is not absent.
    func confirmsRemoval(of expected:PaperAssetPackStatus,removed:Bool)->Bool{
        removed && expected.installed && !expected.bundled &&
        !packs.contains{$0.id==expected.id && $0.installed}
    }
    func search(_ query:String="",role:String?=nil,category:String?=nil)->[PaperAssetEntry]{
        if !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return searchIndex.find(query,role:role,category:category)}
        return items.filter{item in (role.map{item.roles.contains($0)} ?? true) && (category.map{item.category==$0} ?? true)}
    }
}
/// One immutable query belongs to one actual picker read and one search
/// generation. Even A → B → A is a new query, and raw UTF-16 is exact.
struct PaperAssetBrowseKey:Hashable,Sendable {
    let presentation:UUID,read:UUID,generation:UUID
    let role:String,query:String,category:String?
    static func ==(a:Self,b:Self)->Bool{
        a.presentation==b.presentation && a.read==b.read && a.generation==b.generation &&
        a.role==b.role && a.query.utf16.elementsEqual(b.query.utf16) && a.category==b.category
    }
    func hash(into h:inout Hasher){
        h.combine(presentation);h.combine(read);h.combine(generation);h.combine(role);h.combine(category)
        h.combine(query.utf16.count);for unit in query.utf16{h.combine(unit)}
    }
    func sameRead(as other:Self)->Bool{
        presentation==other.presentation && read==other.read && role==other.role
    }
    func mayPublish(current:Self,owner:UUID,currentOwner:UUID,active:Bool,blocked:Bool,cancelled:Bool)->Bool{
        self==current && owner==currentOwner && active && !blocked && !cancelled
    }
}
struct PaperAssetBrowseProjection:Sendable {
    let key:PaperAssetBrowseKey,categories:[String],rows:[PaperAssetEntry],total:Int
    /// Run only on the detached immutable-snapshot worker. Keep existing
    /// role/category/search and catalogue order without a MainActor scan.
    static func make(_ snapshot:PaperAssetCatalogSnapshot,key:PaperAssetBrowseKey)throws->Self{
        var categories=Set<String>(),rows=[PaperAssetEntry](),total=0
        for entry in snapshot.items{
            try Task.checkCancellation()
            guard entry.roles.contains(key.role) else{continue}
            total+=1;categories.insert(entry.category)

        }
        try Task.checkCancellation()
        rows=snapshot.search(key.query,role:key.role,category:key.category)
        try Task.checkCancellation()
        return .init(key:key,categories:categories.sorted(),rows:rows,total:total)
    }
}
/// Both picker types share at most two strict preview/decode workers. A
/// canceled queued request never runs; an active permit is retained until
/// its synchronous read/decode actually ends, even if its view disappeared.
actor PaperAssetPreviewLanes {
    static let shared=PaperAssetPreviewLanes()
    private struct Waiter {let id:UUID,continuation:CheckedContinuation<Void,Error>}
    private var active=0
    private var waiting=[Waiter]()
    var queuedCount:Int{waiting.count}
    func run<T:Sendable>(_ work:@escaping @Sendable ()throws->T)async throws->T{
        let id=UUID()
        try Task.checkCancellation()
        try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation{(continuation:CheckedContinuation<Void,Error>) in
                if Task.isCancelled{continuation.resume(throwing:CancellationError());return}
                if active<2{active+=1;continuation.resume()}
                else{waiting.append(.init(id:id,continuation:continuation))}
            }
        },onCancel:{Task{await self.cancelWaiter(id)}})
        defer{release()}
        try Task.checkCancellation()
        let worker=Task.detached(priority:.utility){()->T in
            try Task.checkCancellation();let result=try work();try Task.checkCancellation();return result
        }
        return try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
    }
    /// Use the SAME two permits for async native original/store reads and
    /// bounded thumbnail decode. No view can enqueue unbounded full images.
    func runAsync<T:Sendable>(_ work:@escaping @Sendable ()async throws->T)async throws->T{
        let id=UUID()
        try Task.checkCancellation()
        try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation{(continuation:CheckedContinuation<Void,Error>) in
                if Task.isCancelled{continuation.resume(throwing:CancellationError());return}
                if active<2{active+=1;continuation.resume()}
                else{waiting.append(.init(id:id,continuation:continuation))}
            }
        },onCancel:{Task{await self.cancelWaiter(id)}})
        defer{release()}
        try Task.checkCancellation();let result=try await work();try Task.checkCancellation();return result
    }
    private func cancelWaiter(_ id:UUID){
        guard let index=waiting.firstIndex(where:{$0.id==id}) else{return}
        waiting.remove(at:index).continuation.resume(throwing:CancellationError())
    }
    private func release(){
        active-=1
        if !waiting.isEmpty{active+=1;waiting.removeFirst().continuation.resume()}
    }
}
private struct AssetPackManifest {
    let id:String,title:String,entries:[PaperAssetEntry],digest:String
    var byteCount:Int64{entries.reduce(0,{$0+Int64($1.byteCount)})}
    func status(_ bundled:Bool)->PaperAssetPackStatus{PaperAssetPackStatus(id:id,title:title,entryCount:entries.count,byteCount:byteCount,manifestSha256:digest,bundled:bundled,installed:true)}
}
private struct RawAssetPack:Decodable {
    let format:String,version:Int,packId:String,title:String,entries:[PaperAssetEntry]
    private enum CodingKeys:String,CodingKey{case format,version,packId,title,entries}
    init(from decoder:Decoder)throws{
        try exactAssetFields(decoder,["format","version","packId","title","entries"])
        let c=try decoder.container(keyedBy:CodingKeys.self)
        format=try c.decode(String.self,forKey:.format);version=try c.decode(Int.self,forKey:.version)
        packId=try c.decode(String.self,forKey:.packId);title=try c.decode(String.self,forKey:.title)
        var values=try c.nestedUnkeyedContainer(forKey:.entries)
        if let count=values.count,!(1...PaperAssetPackLimits.entries).contains(count){throw rejectAsset("Asset pack item limit exceeded.")}
        var result=[PaperAssetEntry]()
        while !values.isAtEnd {
            guard result.count<PaperAssetPackLimits.entries else{throw rejectAsset("Asset pack item limit exceeded.")}
            result.append(try values.decode(PaperAssetEntry.self))
        }
        entries=result
    }
}
private func assetManifest(_ data:Data)throws->AssetPackManifest {
    guard (1...PaperAssetPackLimits.manifestBytes).contains(data.count) else{throw rejectAsset("Invalid asset pack manifest.")}
    try validateStrictPrivateJSON(data)
    let raw=try JSONDecoder().decode(RawAssetPack.self,from:data)
    guard raw.format=="grapsee-paper-asset-catalog",raw.version==1,packID(raw.packId),validAssetText(raw.title,120),
          (1...PaperAssetPackLimits.entries).contains(raw.entries.count),Set(raw.entries.map{$0.id}).count==raw.entries.count,
          raw.entries.reduce(0,{$0+Int64($1.byteCount)})<=Int64(PaperAssetPackLimits.bytes) else{
        throw rejectAsset("Asset pack has unsupported fields, duplicate IDs or exceeds its byte budget.")
    }
    return AssetPackManifest(id:raw.packId,title:raw.title,entries:raw.entries,digest:paperAssetSHA256(data))
}
private struct RawAvailablePack:Decodable {
    let packId:String,title:String,entryCount:Int,byteCount:Int64,manifestSha256:String
    private enum CodingKeys:String,CodingKey{case packId,title,entryCount,byteCount,manifestSha256}
    init(from decoder:Decoder)throws{
        try exactAssetFields(decoder,["packId","title","entryCount","byteCount","manifestSha256"])
        let c=try decoder.container(keyedBy:CodingKeys.self)
        packId=try c.decode(String.self,forKey:.packId);title=try c.decode(String.self,forKey:.title)
        entryCount=try c.decode(Int.self,forKey:.entryCount);byteCount=try c.decode(Int64.self,forKey:.byteCount)
        manifestSha256=try c.decode(String.self,forKey:.manifestSha256)
    }
}
private struct RawAvailableList:Decodable{
    let format:String,version:Int,packs:[RawAvailablePack]
    private enum CodingKeys:String,CodingKey{case format,version,packs}
    init(from decoder:Decoder)throws{
        try exactAssetFields(decoder,["format","version","packs"])
        let c=try decoder.container(keyedBy:CodingKeys.self)
        format=try c.decode(String.self,forKey:.format);version=try c.decode(Int.self,forKey:.version)
        packs=try c.decode([RawAvailablePack].self,forKey:.packs)
    }
}
private func availablePacks(_ data:Data?)throws->[PaperAssetPackStatus]{
    guard let data else{return []}
    guard (1...PaperAssetPackLimits.manifestBytes).contains(data.count) else{throw rejectAsset("Invalid available asset list.")}
    try validateStrictPrivateJSON(data)
    let raw=try JSONDecoder().decode(RawAvailableList.self,from:data)
    guard raw.format=="grapsee-paper-available-packs",raw.version==1,Set(raw.packs.map{$0.packId}).count==raw.packs.count else{
        throw rejectAsset("Invalid available asset list.")
    }
    return try raw.packs.map{r in
        guard packID(r.packId),r.packId != "starter",validAssetText(r.title,120),
              (1...PaperAssetPackLimits.entries).contains(r.entryCount),(1...Int64(PaperAssetPackLimits.bytes)).contains(r.byteCount),
              digestID(r.manifestSha256) else{throw rejectAsset("Invalid available pack.")}
        return PaperAssetPackStatus(id:r.packId,title:r.title,entryCount:r.entryCount,byteCount:r.byteCount,
            manifestSha256:r.manifestSha256,bundled:false,installed:false)
    }
}
private func exactAssetBytes(_ entry:PaperAssetEntry,_ data:Data)->Bool {
    data.count==entry.byteCount && paperAssetSHA256(data)==entry.sha256 &&
    validPaperAlphaPng(data,entry.width,entry.height)
}
private func pathInformation(_ url:URL)throws->stat? {
    guard url.isFileURL,!url.path.utf8.contains(0) else{throw rejectAsset("Asset storage is unreadable.")}
    var info=stat()
    let status=url.path.withCString{lstat($0,&info)}
    if status==0{return info}
    if errno==ENOENT{return nil}
    throw rejectAsset("Asset storage is unreadable.")
}
private func ownedDirectory(_ url:URL)throws->Bool{
    guard let s=try pathInformation(url) else{return false}
    return (s.st_mode & mode_t(S_IFMT))==mode_t(S_IFDIR)
}
private func readAssetBytes(_ source:FileHandle,_ size:Int)throws->Data{
    var data=Data(capacity:size)
    while data.count<size{
        guard let chunk=try source.read(upToCount:min(65536,size-data.count)),!chunk.isEmpty,
              chunk.count<=size-data.count else{throw rejectAsset("Incomplete asset pack payload.")}
        data.append(chunk)
    }
    return data
}
private func openAssetSource(_ url:URL)->Int32{url.path.withCString{open($0,O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)}}
private func writeNewAsset(_ url:URL,_ data:Data)throws{
    let descriptor=url.path.withCString{open($0,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,mode_t(S_IRUSR|S_IWUSR))}
    guard descriptor>=0 else{throw rejectAsset("Could not write local artwork.")}
    let handle=FileHandle(fileDescriptor:descriptor,closeOnDealloc:true)
    defer{try? handle.close()}
    try handle.write(contentsOf:data)
    try handle.synchronize()
    #if os(iOS)
    try FileManager.default.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:url.path)
    #endif
}

/// Local pack store separate from user notes. Every selected asset is read
/// and validated against its exact manifest bytes. Selected covers and
/// stickers embed verified PNGs, not pack paths.
final class PaperAssetCatalogStore:@unchecked Sendable {
    private struct Location {let entry:PaperAssetEntry;let directory:URL?;var wire:PaperCompleteArtworkCatalog.Wire?=nil;var offset:UInt64=0}
    private struct BuiltInPack{let manifest:AssetPackManifest;let wire:PaperCompleteArtworkCatalog.Wire;let start:UInt64}
    private struct Index {let snapshot:PaperAssetCatalogSnapshot;let locations:[String:[Location]]}
    private static let lock=NSRecursiveLock()
    private let root:URL, bundledDirectory:URL
    private let starter:AssetPackManifest
    private let complete:PaperCompleteArtworkCatalog?
    private let builtInPacks:[BuiltInPack]
    var includesCompleteArtwork:Bool{complete != nil}
    private let searchHints:PaperSearchHints
    private let availableManifest:Data?
    private let usableBytes:(URL)throws->Int64
    private var index:Index?
    static let magic=Data("GRAPSEE-PAPER-PACK\n".utf8)

    init(root:URL,bundledDirectory:URL,availableManifest:Data?=nil,searchHints:PaperSearchHints = .empty,complete:PaperCompleteArtworkCatalog?=nil,usableBytes:@escaping(URL)throws->Int64={url in
        let attrs=try FileManager.default.attributesOfFileSystem(forPath:url.path)
        guard let free=attrs[.systemFreeSize] as? NSNumber else{throw rejectAsset("Could not check local storage.")}
        return free.int64Value
    })throws{
        self.searchHints=searchHints;self.root=root;self.bundledDirectory=bundledDirectory;self.availableManifest=availableManifest;self.usableBytes=usableBytes;self.complete=complete
        guard let data=try readPrivateRegularFile(bundledDirectory.appendingPathComponent("manifest.json"),maximumBytes:PaperAssetPackLimits.manifestBytes) else{throw rejectAsset("Bundled asset catalog is missing.")}
        starter=try assetManifest(data)
        guard starter.id=="starter" else{throw rejectAsset("Invalid bundled catalog identity.")}
        var packs=[BuiltInPack]()
        if let complete{
            for wire in complete.files(.compatibility){
                let (raw,start)=try complete.header(wire,magic:Self.magic,limit:PaperAssetPackLimits.manifestBytes)
                let m=try assetManifest(raw)
                guard m.id==wire.id,m.digest==wire.manifestSHA256,m.entries.count==wire.entries,
                      start+UInt64(m.byteCount)==UInt64(wire.bytes) else{throw rejectAsset("Invalid bundled artwork wire.")}
                packs.append(BuiltInPack(manifest:m,wire:wire,start:start))
            }
            guard packs.count==55 else{throw rejectAsset("Complete built-in artwork is unavailable.")}
        }
        builtInPacks=packs
    }
    private static let bundledSearchHints:PaperSearchHints = {
        guard let base=Bundle.main.resourceURL,let raw=try? readPrivateRegularFile(base.appendingPathComponent("PaperAssets/paper-asset-search-metadata-v1.json"),maximumBytes:8*1024*1024) else{return .empty}
        return (try? PaperSearchHints.decode(raw)) ?? .empty
    }()
    /// Projection for ranking only, not a normalized installable asset entry. Original bytes are loaded solely from the separately pinned HQ store.
    static func originalCategory(_ r:PaperHQCoverRow,hints:PaperSearchHints?=nil)->String{
        guard let h=(hints ?? bundledSearchHints).rows[r.id],h.sha==r.sha,h.roles.contains("cover") else{return "covers"}
        // The 2,000 CV source records carry their real collection as the
        // penultimate term, followed by the literal product label Covers.
        // Other original types carry a description at that position, not
        // a collection; retain their verified role category when available.
        if r.id.range(of:"^covers:cv-[0-9]{4}$",options:.regularExpression) != nil,
           h.category=="notebook-covers",h.terms.count>=3,h.terms.last=="Covers",
           !h.terms[h.terms.count-2].isEmpty{return h.terms[h.terms.count-2]}
        return h.category
    }
    static func coverOriginalSearch(_ rows:[PaperHQCoverRow],hints provided:PaperSearchHints?=nil)->PaperSearchIndex{
        let hints=provided ?? bundledSearchHints
        return PaperSearchIndex(rows.map{r in
            let h=hints.rows[r.id],owned=h?.sha==r.sha && h?.roles.contains("cover")==true
            return PaperAssetEntry(id:r.id,title:r.title,category:owned ? h!.category:"covers",roles:owned ? h!.roles:["cover"],
                sourceSHA256:r.sha,sourceName:r.title,sha256:r.sha,width:r.width,height:r.height,byteCount:r.byteCount)
        },hints)
    }
    static func styleCategory(_ value:String)->String{
        value.lowercased(with:Locale(identifier:"en_US_POSIX")).replacingOccurrences(of:"[^a-z0-9]+",with:"-",options:.regularExpression).trimmingCharacters(in:CharacterSet(charactersIn:"-"))
    }
    /// Search projection only: immutable style rows still use their actual
    /// native wire and matched digest for access. No synthetic image entry.
    static func styleSearch(_ rows:[PaperStyleRow],hints provided:PaperSearchHints?=nil)->PaperSearchIndex{
        let hints=provided ?? bundledSearchHints
        return PaperSearchIndex(rows.map{r in
            PaperAssetEntry(id:r.id,title:r.title,category:styleCategory(r.category),roles:[r.role],
                sourceSHA256:r.sha,sourceName:r.title,sha256:r.sha,width:r.pixels.first ?? 0,height:r.pixels.last ?? 0,byteCount:r.bytes)
        },hints)
    }
    static func open()throws->PaperAssetCatalogStore{
        guard let bundle=Bundle.main.resourceURL else{throw rejectAsset("Bundled asset catalog is missing.")}
        let assets=bundle.appendingPathComponent("PaperAssets",isDirectory:true)
        let base=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        let available=try readPrivateRegularFile(assets.appendingPathComponent("available-packs.json"),maximumBytes:PaperAssetPackLimits.manifestBytes)
        return try PaperAssetCatalogStore(root:base.appendingPathComponent("paper-asset-packs",isDirectory:true),
          bundledDirectory:assets.appendingPathComponent("starter",isDirectory:true),availableManifest:available,searchHints:bundledSearchHints,complete:try PaperCompleteArtworkCatalog.app())
    }
    private func locked<T>(_ action:()throws->T)rethrows->T{
        Self.lock.lock();defer{Self.lock.unlock()};return try action()
    }
    private func ensureRoot()throws{
        if try pathInformation(root) != nil{
            guard try ownedDirectory(root) else{throw rejectAsset("Asset storage is unreadable.")}
        }else{
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            guard try ownedDirectory(root) else{throw rejectAsset("Asset storage is unreadable.")}
        }
    }
    private func scan()throws->Index{
        let available=try availablePacks(availableManifest)
        let knownById=Dictionary(uniqueKeysWithValues:available.map{($0.id,$0)})
        var locations=[String:[Location]](),order=[String](),statuses=[starter.status(true)]
        func append(_ m:AssetPackManifest,_ directory:URL?,wire:PaperCompleteArtworkCatalog.Wire?=nil,start:UInt64=0)throws{
            for e in m.entries{
                if let prior=locations[e.id]?.first,prior.entry != e {throw rejectAsset("Conflicting asset identity.")}
            }
            var offset=start
            for e in m.entries{
                if locations[e.id]==nil{order.append(e.id)}
                locations[e.id,default:[]].append(Location(entry:e,directory:directory,wire:wire,offset:offset))
                if wire != nil{offset+=UInt64(e.byteCount)}
            }
        }
        try append(starter,nil)
        for pack in builtInPacks {
            try append(pack.manifest,nil,wire:pack.wire,start:pack.start)
            statuses.append(pack.manifest.status(true))
        }
        let builtInIDs=Set(builtInPacks.map{$0.manifest.id})
        if try pathInformation(root) != nil{
            guard try ownedDirectory(root) else{throw rejectAsset("Asset storage is unreadable.")}
            let dirs=try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil).filter{$0.lastPathComponent.hasPrefix("pack-")}.sorted{$0.lastPathComponent<$1.lastPathComponent}
            for dir in dirs{
                let id=String(dir.lastPathComponent.dropFirst(5))
                guard packID(id),id != "starter" else{throw rejectAsset("Invalid installed pack path.")}
                // The signed built-in copy is authoritative; retain older local bytes, never remove them implicitly.
                if builtInIDs.contains(id){continue}
                var digest:String?
                do{
                    let art=dir.appendingPathComponent("art",isDirectory:true)
                    guard try ownedDirectory(dir),try ownedDirectory(art),
                          let raw=try readPrivateRegularFile(dir.appendingPathComponent("manifest.json"),maximumBytes:PaperAssetPackLimits.manifestBytes) else{throw rejectAsset("Installed pack is unreadable.")}
                    digest=paperAssetSHA256(raw);let m=try assetManifest(raw)
                    guard m.id==id else{throw rejectAsset("Installed pack identity changed.")}
                    for e in m.entries{
                        guard let s=try pathInformation(art.appendingPathComponent(e.sha256+".png")),
                          (s.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG),Int64(s.st_size)==Int64(e.byteCount) else{throw rejectAsset("Installed art is incomplete.")}
                    }
                    var installed=m.status(false)
                    if let known=knownById[id],known.manifestSha256 != m.digest{
                        // An earlier unlisted local pack may now collide with
                        // a verified available ID. Retain its exact local bytes
                        // for explicit review/removal, not current selections.
                        installed.problem="Installed local pack differs from the verified collection. Remove it to install the verified pack."
                        statuses.append(installed)
                    }else{
                        try append(m,dir);statuses.append(installed)
                    }
                }catch{
                    statuses.append(PaperAssetPackStatus(id:id,title:id,entryCount:0,byteCount:0,manifestSha256:digest,bundled:false,installed:true,problem:"Installed pack needs repair."))
                }
            }
        }
        for known in available where !statuses.contains(where:{$0.id==known.id}) && !(complete?.supersededIDs.contains(known.id) ?? false){statuses.append(known)}
        return Index(snapshot:PaperAssetCatalogSnapshot(items:order.compactMap{locations[$0]?.first?.entry},packs:statuses,hints:searchHints),locations:locations)
    }
    func snapshot()throws->PaperAssetCatalogSnapshot{
        try locked{let latest=try scan();index=latest;return latest.snapshot}
    }
    func load(_ entry:PaperAssetEntry)throws->Data{
        try locked{
            let current:Index
            if let index{current=index}else{current=try scan();index=current}
            for loc in current.locations[entry.id] ?? [] where loc.entry==entry{
                if let wire=loc.wire,let complete{
                    // Never substitute a low-quality or different source. The exact
                    // signed leaf must still pass original content and PNG checks.
                    if let data=try? complete.leaf(wire,offset:loc.offset,count:entry.byteCount,sha:entry.sha256),exactAssetBytes(entry,data){return data}
                    continue
                }
                let dir=loc.directory ?? bundledDirectory
                let art=dir.appendingPathComponent("art",isDirectory:true)
                guard (try? ownedDirectory(dir))==true,(try? ownedDirectory(art))==true else{continue}
                if let data=try? readPrivateRegularFile(art.appendingPathComponent(entry.sha256+".png"),maximumBytes:entry.byteCount),
                   exactAssetBytes(entry,data){return data}
            }
            throw rejectAsset("Selected artwork is unavailable or changed.")
        }
    }
    /// Preview is never authorization to Apply. Validate cached exact
    /// entry identity, role, digest, size and PNG through the existing load.
    func loadPreview(_ entry:PaperAssetEntry,role:String)throws->Data{
        guard ["sticker","folder","cover"].contains(role),entry.roles.contains(role) else{
            throw rejectAsset("Artwork is unavailable for this picker.")
        }
        return try load(entry)
    }
    /// Deliberate Apply re-reads the actual current manifests while holding
    /// the same lock as install/remove. Cached preview bytes cannot authorize
    /// an entry whose role, label or source identity has changed.
    func loadSticker(_ entry:PaperAssetEntry)throws->NoteStickerArt{
        try locked{
            guard entry.roles.contains("sticker") else{throw rejectAsset("This artwork is not a note sticker.")}
            index=try scan()
            let art=NoteStickerArt(catalogId:entry.id,title:entry.title,png:try load(entry),width:entry.width,height:entry.height)
            guard art.isValid else{throw rejectAsset("Invalid sticker artwork.")}
            return art
        }
    }
    func loadCover(_ entry:PaperAssetEntry)throws->NoteCoverImage{
        try locked{
            guard entry.roles.contains("folder") || entry.roles.contains("cover") else{throw rejectAsset("This artwork is not a cover.")}
            index=try scan()
            let cover=NoteCoverImage(data:try load(entry),width:entry.width,height:entry.height)
            guard cover.isValid else{throw rejectAsset("Invalid cover artwork.")}
            return cover
        }
    }
    /// Read only the user-selected file; on Apple coordinate the actual
    /// security-scoped provider URL. No source is modified or deleted.
    func install(from url:URL)throws->PaperAssetPackStatus{
        #if os(iOS)
        let scoped=url.startAccessingSecurityScopedResource()
        defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        var failure:NSError?,result:Result<PaperAssetPackStatus,Error>?
        NSFileCoordinator().coordinate(readingItemAt:url,options:.withoutChanges,error:&failure){chosen in
            result=Result{try self.installRegularFile(chosen)}
        }
        if let failure{throw failure}
        guard let result else{throw rejectAsset("Could not access the selected asset pack.")}
        return try result.get()
        #else
        return try installRegularFile(url)
        #endif
    }
    private func installRegularFile(_ url:URL)throws->PaperAssetPackStatus{
        try locked{
            guard url.isFileURL,!url.path.utf8.contains(0) else{throw rejectAsset("Select a local asset pack.")}
            let fd=openAssetSource(url)
            guard fd>=0 else{throw rejectAsset("Could not open the selected asset pack.")}
            let source=FileHandle(fileDescriptor:fd,closeOnDealloc:true);defer{try? source.close()}
            var info=stat()
            guard fstat(fd,&info)==0,(info.st_mode&mode_t(S_IFMT))==mode_t(S_IFREG),
                  info.st_size>0,info.st_size<=Int64(PaperAssetPackLimits.bytes+PaperAssetPackLimits.manifestBytes+Self.magic.count+4) else{
                throw rejectAsset("Selected pack is not a regular bounded file.")
            }
            guard try readAssetBytes(source,Self.magic.count)==Self.magic else{throw rejectAsset("Not a Grapsee Paper asset pack.")}
            let length=try readAssetBytes(source,4).reduce(0,{$0*256+Int($1)})
            guard (1...PaperAssetPackLimits.manifestBytes).contains(length) else{throw rejectAsset("Asset pack manifest exceeds its budget.")}
            let raw=try readAssetBytes(source,length),m=try assetManifest(raw)
            guard m.id != "starter" else{throw rejectAsset("The bundled collection cannot be replaced.")}
            let before=try scan()
            guard !before.snapshot.packs.contains(where:{$0.installed && $0.problem != nil}) else{throw rejectAsset("An installed pack needs repair before another can be installed.")}
            if let old=before.snapshot.packs.first(where:{$0.id==m.id}){
                guard !old.installed else{throw rejectAsset("This asset pack is already installed.")}
                guard old.manifestSha256==m.digest else{throw rejectAsset("This pack does not match the known manifest.")}
            }
            for e in m.entries{if let old=before.locations[e.id]?.first,old.entry != e{throw rejectAsset("Conflicting asset identity.")}}
            try ensureRoot()
            try cleanupInterruptedWrites()
            guard try usableBytes(root)>=m.byteCount+Int64(raw.count)+65536 else{throw rejectAsset("Not enough local storage for this asset pack.")}
            let stage=root.appendingPathComponent(".stage-"+UUID().uuidString,isDirectory:true)
            let destination=root.appendingPathComponent("pack-"+m.id,isDirectory:true)
            try FileManager.default.createDirectory(at:stage,withIntermediateDirectories:false)
            do{
            let art=stage.appendingPathComponent("art",isDirectory:true)
            try FileManager.default.createDirectory(at:art,withIntermediateDirectories:false)
            for e in m.entries{
                let data=try readAssetBytes(source,e.byteCount)
                guard exactAssetBytes(e,data) else{throw rejectAsset("Artwork bytes do not match the manifest.")}
                let file=art.appendingPathComponent(e.sha256+".png")
                if try pathInformation(file) != nil{
                    guard let previous=try readPrivateRegularFile(file,maximumBytes:e.byteCount),previous==data else{throw rejectAsset("Conflicting asset content digest.")}
                }else{try writeNewAsset(file,data)}
            }
            if let trailing=try source.read(upToCount:1),!trailing.isEmpty{throw rejectAsset("Unexpected trailing asset pack bytes.")}
            try writeNewAsset(stage.appendingPathComponent("manifest.json"),raw)
            guard try pathInformation(destination)==nil else{throw rejectAsset("Asset pack appeared during installation.")}
            // Same-parent move is a private directory rename, never a copy into
            // a published package. Both paths remain on the same local volume.
            try FileManager.default.moveItem(at:stage,to:destination)
            index=nil
            return m.status(false)
            }catch{
                // Stage is ours; no selected source file or notebook is touched.
                if (try? pathInformation(stage)) != nil{
                    do{try deleteOwnedPackDirectory(stage)}
                    catch{throw rejectAsset("Pack was not installed; temporary local cleanup did not finish.")}
                }
                throw error
            }
        }
    }
    @discardableResult func remove(expected:PaperAssetPackStatus)throws->Bool{
        try locked{
            guard !expected.bundled,expected.installed,packID(expected.id),expected.id != "starter",
                  try scan().snapshot.packs.first(where:{$0.id==expected.id})==expected else{return false}
            let old=root.appendingPathComponent("pack-"+expected.id,isDirectory:true)
            guard try ownedDirectory(old) else{throw rejectAsset("Cannot safely remove this pack.")}
            try cleanupInterruptedWrites()
            let removed=root.appendingPathComponent(".removed-"+UUID().uuidString,isDirectory:true)
            try FileManager.default.moveItem(at:old,to:removed)
            index=nil
            // If cleanup fails, report actual failure rather than claiming
            // that disk space has been freed. Saved note bytes are untouched.
            do{try deleteOwnedPackDirectory(removed)}catch{throw rejectAsset("Pack removed from the catalog, but local file cleanup did not finish.")}
            return true
        }
    }
    /// Only exact private store-created staging/tombstone UUID directories,
    /// during explicit install/remove under the shared lock. Snapshot and
    /// ordinary note open remain read-only.
    private func cleanupInterruptedWrites()throws{
        do{
            for dir in try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil){
                let name=dir.lastPathComponent
                let suffix:String
                if name.hasPrefix(".stage-"){suffix=String(name.dropFirst(7))}
                else if name.hasPrefix(".removed-"){suffix=String(name.dropFirst(9))}
                else{continue}
                guard UUID(uuidString:suffix)?.uuidString==suffix,try ownedDirectory(dir) else{continue}
                try deleteOwnedPackDirectory(dir)
            }
        }catch{throw rejectAsset("Could not clean up an earlier interrupted asset pack.")}
    }
    /// lstat each exact private leaf; unlink non-directories (including
    /// symlinks themselves) without opening/following their destinations.
    private func deleteOwnedPackDirectory(_ directory:URL)throws{
        guard try ownedDirectory(directory) else{throw rejectAsset("Temporary asset directory is unreadable.")}
        func removeTree(_ url:URL)throws{
            guard let info=try pathInformation(url) else{return}
            if (info.st_mode & mode_t(S_IFMT))==mode_t(S_IFDIR){
                for child in try FileManager.default.contentsOfDirectory(at:url,includingPropertiesForKeys:nil){try removeTree(child)}
                guard url.path.withCString({rmdir($0)})==0 else{throw rejectAsset("Could not clean up local artwork files.")}
            }else{
                guard url.path.withCString({unlink($0)})==0 else{throw rejectAsset("Could not clean up local artwork files.")}
            }
        }
        try removeTree(directory)
    }
}
