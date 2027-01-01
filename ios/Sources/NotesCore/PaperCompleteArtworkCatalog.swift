import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Immutable, bundled artwork archive index. The application build verifies
/// every original wire's complete SHA-256 before signing. At runtime only
/// the bounded header and selected leaf are read; no multi-GB extraction,
/// user import, network download, or files copied into private note storage.
final class PaperCompleteArtworkCatalog:@unchecked Sendable {
    static let planSHA="942813f45e77a7038e222426464179927782588cee59ab22367af9bafdfc30e5"
    static let manifestName="integrated-default-artwork-manifest-v1.json"
    enum Kind:String,Codable,Hashable,Sendable{case compatibility;case originalCover="original cover";case stationery}
    struct Wire:Hashable,Sendable {
        let group:String,filename:String,kind:Kind,bytes:Int64,wireSHA256:String,manifestSHA256:String,entries:Int
        var id:String{String(filename.prefix(upTo:filename.lastIndex(of:".")!))}
    }
    private struct RawWire:Decodable {let filename:String,kind:Kind,bytes:Int64,wireSHA256:String,manifestSHA256:String,entries:Int}
    private struct RawGroup:Decodable {let id:String,bytes:Int64,files:[RawWire]}
    private struct Superseded:Decodable {let filename:String,sourceHashesMatch:Bool}
    private struct Plan:Decodable {
        let format:String,version:Int,assetWireCount:Int,uniqueAssetIDs:Int,sourcePrimaryUnique:Int,extraSourceSheetUnique:Int
        let totalArtWireBytes:Int64,assetGroups:[RawGroup],supersededCompatibilityCoverOnlyPacks:[Superseded]
    }
    let root:URL,wires:[Wire],supersededIDs:Set<String>
    private let known:Set<Wire>
    private enum Failure:LocalizedError {
        case invalid
        var errorDescription:String?{"Complete bundled artwork is missing or does not match its signed manifest."}
    }
    private static func regular(_ url:URL,directory:Bool=false)throws->Int64?{
        guard url.isFileURL,!url.path.utf8.contains(0) else{throw Failure.invalid}
        var s=stat();let v=url.path.withCString{lstat($0,&s)}
        if v != 0{if errno==ENOENT{return nil};throw Failure.invalid}
        let required=directory ? mode_t(S_IFDIR):mode_t(S_IFREG)
        guard s.st_mode&mode_t(S_IFMT)==required else{throw Failure.invalid}
        return Int64(s.st_size)
    }
    private static func digest(_ x:String)->Bool{x.utf8.count==64 && x.allSatisfy{"0123456789abcdef".contains($0)}}
    private static func validName(_ name:String)->Bool{
        name.range(of:"^[a-z0-9][a-z0-9_.-]{0,127}$",options:.regularExpression)==name.startIndex..<name.endIndex && !name.contains("..")
    }
    init(root:URL)throws{
        self.root=root
        guard try Self.regular(root,directory:true) != nil,
              let size=try Self.regular(root.appendingPathComponent(Self.manifestName)),(1...65536).contains(size),
              let data=try readPrivateRegularFile(root.appendingPathComponent(Self.manifestName),maximumBytes:Int(size)),
              paperAssetSHA256(data)==Self.planSHA else{throw Failure.invalid}
        try validateStrictPrivateJSON(data)
        let m=try JSONDecoder().decode(Plan.self,from:data)
        guard m.format=="grapsee-integrated-default-artwork-plan",m.version==1,m.assetWireCount==132,
              m.uniqueAssetIDs==20851,m.sourcePrimaryUnique==20258,m.extraSourceSheetUnique==593,
              m.totalArtWireBytes==2987576036,m.assetGroups.count==4,
              m.supersededCompatibilityCoverOnlyPacks.count==15 else{throw Failure.invalid}
        var entries=[Wire](),groupIDs=Set<String>(),filenames=Set<String>()
        var total:Int64=0
        for group in m.assetGroups{
            guard Self.validName(group.id),groupIDs.insert(group.id).inserted,
                  try Self.regular(root.appendingPathComponent(group.id),directory:true) != nil else{throw Failure.invalid}
            var groupBytes:Int64=0
            for r in group.files{
                guard Self.validName(r.filename),filenames.insert(r.filename).inserted,Self.digest(r.wireSHA256),Self.digest(r.manifestSHA256),
                      (1...512).contains(r.entries),(1...136314900).contains(r.bytes) else{throw Failure.invalid}
                let type=r.kind == .compatibility ? ".gpaperpack":r.kind == .originalCover ? ".gpaperhq":".gpaperstyles"
                guard r.filename.hasSuffix(type),try Self.regular(root.appendingPathComponent(group.id).appendingPathComponent(r.filename))==r.bytes else{throw Failure.invalid}
                entries.append(Wire(group:group.id,filename:r.filename,kind:r.kind,bytes:r.bytes,wireSHA256:r.wireSHA256,manifestSHA256:r.manifestSHA256,entries:r.entries))
                groupBytes+=r.bytes
            }
            guard groupBytes==group.bytes else{throw Failure.invalid};total+=groupBytes
        }
        guard total==m.totalArtWireBytes,entries.count==132,entries.filter({$0.kind == .compatibility}).count==55,
              entries.filter({$0.kind == .originalCover}).count==60,entries.filter({$0.kind == .stationery}).count==17 else{throw Failure.invalid}
        let replaced=m.supersededCompatibilityCoverOnlyPacks
        guard replaced.allSatisfy({Self.validName($0.filename) && $0.filename.hasSuffix(".gpaperpack") && $0.sourceHashesMatch && !filenames.contains($0.filename)}) else{throw Failure.invalid}
        let superseded=Set(replaced.map{String($0.filename.dropLast(".gpaperpack".count))})
        guard superseded.count==15 else{throw Failure.invalid}
        self.wires=entries;self.known=Set(entries);self.supersededIDs=superseded
    }
    /// Source-only development builds remain explicitly incomplete. Release
    /// packaging cannot omit this folder: the native pre-signing phase fails.
    private static let appResult:Result<PaperCompleteArtworkCatalog?,Error> = Result{
        guard let url=Bundle.main.resourceURL?.appendingPathComponent("PaperAssets/CompleteCatalog",isDirectory:true) else{return nil}
        guard try regular(url,directory:true) != nil else{return nil}
        return try .init(root:url)
    }
    static func app()throws->PaperCompleteArtworkCatalog?{try appResult.get()}
    func files(_ kind:Kind)->[Wire]{wires.filter{$0.kind==kind}}
    private func source(_ wire:Wire)throws->FileHandle{
        guard known.contains(wire),try Self.regular(root,directory:true) != nil else{throw Failure.invalid}
        let dir=root.appendingPathComponent(wire.group,isDirectory:true)
        guard try Self.regular(dir,directory:true) != nil else{throw Failure.invalid}
        let url=dir.appendingPathComponent(wire.filename)
        let fd=url.path.withCString{open($0,O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)}
        guard fd>=0 else{throw Failure.invalid}
        var s=stat()
        guard fstat(fd,&s)==0,s.st_mode&mode_t(S_IFMT)==mode_t(S_IFREG),Int64(s.st_size)==wire.bytes else{close(fd);throw Failure.invalid}
        return FileHandle(fileDescriptor:fd,closeOnDealloc:true)
    }
    private static func exact(_ h:FileHandle,count:Int)throws->Data{
        guard count>0,count<=10*1024*1024 else{throw Failure.invalid}
        var bytes=Data();bytes.reserveCapacity(count)
        while bytes.count<count{guard let chunk=try h.read(upToCount:min(65536,count-bytes.count)),!chunk.isEmpty else{throw Failure.invalid};bytes.append(chunk)}
        return bytes
    }
    func header(_ wire:Wire,magic:Data,limit:Int)throws->(Data,UInt64){
        let h=try source(wire);defer{try? h.close()}
        guard try Self.exact(h,count:magic.count)==magic else{throw Failure.invalid}
        let n=try Self.exact(h,count:4).reduce(0){($0<<8)|Int($1)}
        guard n>0,n<=limit else{throw Failure.invalid}
        let data=try Self.exact(h,count:n)
        guard paperAssetSHA256(data)==wire.manifestSHA256 else{throw Failure.invalid}
        return(data,UInt64(magic.count+4+n))
    }
    func leaf(_ wire:Wire,offset:UInt64,count:Int,sha:String)throws->Data{
        guard count>0,count<=10*1024*1024,Self.digest(sha),offset<=UInt64(wire.bytes),UInt64(count)<=UInt64(wire.bytes)-offset else{throw Failure.invalid}
        let file=try source(wire);defer{try? file.close()};try file.seek(toOffset:offset)
        let bytes=try Self.exact(file,count:count)
        guard paperAssetSHA256(bytes)==sha else{throw Failure.invalid}
        return bytes
    }
}
