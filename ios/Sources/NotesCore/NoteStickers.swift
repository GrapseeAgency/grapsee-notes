import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Limits apply only to newly introduced ordinary-note stickers.
enum NoteStickerLimits {
    static let count=64
    static let totalBytes=8*1024*1024
    static let imageBytes=512*1024
    static let dimension=512
    static let minimumWidth=0.05
    static let maximumHeight=16.0
}

/// This digest identifies actual local bytes; no cryptographic signing or
/// authentication is asserted. The Linux host fallback is standard SHA-256.
func paperAssetSHA256(_ data:Data)->String {
    #if canImport(CryptoKit)
    return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
    #else
    let k:[UInt32]=[
      0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
      0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
      0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
      0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
      0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
      0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
      0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
      0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2]
    var h:[UInt32]=[0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19]
    var input=Array(data);let bits=UInt64(input.count)*8
    input.append(0x80);while input.count%64 != 56{input.append(0)}
    for shift in stride(from:56,through:0,by:-8){input.append(UInt8(truncatingIfNeeded:bits>>shift))}
    func rotate(_ a:UInt32,_ n:UInt32)->UInt32{(a>>n)|(a<<(32-n))}
    for offset in stride(from:0,to:input.count,by:64){
        var w=[UInt32](repeating:0,count:64)
        for i in 0..<16{let p=offset+i*4
            w[i]=UInt32(input[p])<<24|UInt32(input[p+1])<<16|UInt32(input[p+2])<<8|UInt32(input[p+3])}
        for i in 16..<64{
            let a=w[i-15],b=w[i-2]
            let s0=rotate(a,7)^rotate(a,18)^(a>>3),s1=rotate(b,17)^rotate(b,19)^(b>>10)
            w[i]=w[i-16]&+s0&+w[i-7]&+s1
        }
        var a=h[0],b=h[1],c=h[2],d=h[3],e=h[4],f=h[5],g=h[6],x=h[7]
        for i in 0..<64{
            let s1=rotate(e,6)^rotate(e,11)^rotate(e,25)
            let t1=x&+s1&+((e&f)^((~e)&g))&+k[i]&+w[i]
            let s0=rotate(a,2)^rotate(a,13)^rotate(a,22)
            let t2=s0&+((a&b)^(a&c)^(b&c))
            x=g;g=f;f=e;e=d&+t1;d=c;c=b;b=a;a=t1&+t2
        }
        for (i,v) in [a,b,c,d,e,f,g,x].enumerated(){h[i]=h[i]&+v}
    }
    return h.map{String(format:"%08x",$0)}.joined()
    #endif
}

private struct StickerFieldKey:CodingKey {
    let stringValue:String
    let intValue:Int?=nil
    init?(stringValue:String){self.stringValue=stringValue}
    init?(intValue:Int){return nil}
}
private func exactStickerFields(_ decoder:Decoder,_ names:Set<String>)throws {
    let actual=try decoder.container(keyedBy:StickerFieldKey.self).allKeys.map{$0.stringValue}
    guard Set(actual)==names else{throw NotesError.invalidDocument}
}

/// Immutable actual embedded portable artwork; not a photo URL, attachment,
/// numeric cover preset or Drawing object. Pack removal cannot break a saved note.
struct NoteStickerArt:Codable,Equatable,Sendable {
    let catalogId:String
    let title:String
    let sha256:String
    let data:Data
    let pixelWidth:Int
    let pixelHeight:Int
    private let integrityValid:Bool
    var byteCount:Int{data.count}
    var isValid:Bool{integrityValid}
    private enum CodingKeys:String,CodingKey {case catalogId,title,sha256,data,pixelWidth,pixelHeight}
    init(catalogId:String,title:String,sha256:String,data:Data,pixelWidth:Int,pixelHeight:Int){
        self.catalogId=catalogId;self.title=title;self.sha256=sha256
        self.data=data;self.pixelWidth=pixelWidth;self.pixelHeight=pixelHeight
        integrityValid=catalogId.range(of:"^[a-z0-9][a-z0-9:_-]{0,127}$",options:.regularExpression)==(catalogId.startIndex..<catalogId.endIndex) &&
          !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && title.utf16.count<=120 &&
          !title.unicodeScalars.contains(where:{$0.value<32 || (127...159).contains($0.value)}) &&
          sha256.utf8.count==64 && sha256.range(of:"^[0-9a-f]{64}$",options:.regularExpression)==(sha256.startIndex..<sha256.endIndex) &&
          (1...NoteStickerLimits.dimension).contains(pixelWidth) && (1...NoteStickerLimits.dimension).contains(pixelHeight) &&
          (45...NoteStickerLimits.imageBytes).contains(data.count) && paperAssetSHA256(data)==sha256 &&
          validPaperAlphaPng(data,pixelWidth,pixelHeight)
    }
    init(catalogId:String,title:String,png:Data,width:Int,height:Int){
        self.init(catalogId:catalogId,title:title,sha256:png.count<=NoteStickerLimits.imageBytes ? paperAssetSHA256(png):"",data:png,pixelWidth:width,pixelHeight:height)
    }
    init(from decoder:Decoder)throws{
        let assets=decoder.userInfo[.notebookStickerAssets] as? NotebookStickerAssets
        let fields:Set<String>=["catalogId","title","sha256","pixelWidth","pixelHeight"]
        try exactStickerFields(decoder,assets==nil ? fields.union(["data"]):fields)
        let c=try decoder.container(keyedBy:CodingKeys.self)
        let catalogId=try c.decode(String.self,forKey:.catalogId),title=try c.decode(String.self,forKey:.title)
        let sha=try c.decode(String.self,forKey:.sha256),width=try c.decode(Int.self,forKey:.pixelWidth),height=try c.decode(Int.self,forKey:.pixelHeight)
        if let assets {
            self=try assets.resolve(catalogId:catalogId,title:title,digest:sha,width:width,height:height)
        }else{
            let encoded=try c.decode(String.self,forKey:.data)
            guard encoded.utf8.count<=(NoteStickerLimits.imageBytes+2)/3*4,
                  let png=Data(base64Encoded:encoded),png.base64EncodedString()==encoded else{throw NotesError.invalidDocument}
            self.init(catalogId:catalogId,title:title,sha256:sha,data:png,pixelWidth:width,pixelHeight:height)
            guard isValid else{throw NotesError.invalidDocument}
        }
    }
    func encode(to encoder:Encoder)throws{
        guard isValid else{throw NotesError.invalidDocument}
        var c=encoder.container(keyedBy:CodingKeys.self)
        try c.encode(catalogId,forKey:.catalogId);try c.encode(title,forKey:.title);try c.encode(sha256,forKey:.sha256)
        try c.encode(pixelWidth,forKey:.pixelWidth);try c.encode(pixelHeight,forKey:.pixelHeight)
        // Only portable notebook v11 encodes a reference. Standalone drafts
        // and media checkpoints retain their complete immutable PNG data.
        if encoder.userInfo[.notebookStickerReferences] as? Bool != true {try c.encode(data,forKey:.data)}
    }
    static func ==(lhs:NoteStickerArt,rhs:NoteStickerArt)->Bool{
        lhs.catalogId==rhs.catalogId && Array(lhs.title.utf16)==Array(rhs.title.utf16) &&
        lhs.sha256==rhs.sha256 && lhs.data==rhs.data && lhs.pixelWidth==rhs.pixelWidth && lhs.pixelHeight==rhs.pixelHeight
    }
}

/// Existing cover validator proves chunk bounds/CRCs; the normalized sticker
/// subset further requires exact noninterlaced 8-bit RGBA and a complete,
/// bounded zlib payload with valid scanline filters and visible alpha.
func validPaperAlphaPng(_ data:Data,_ width:Int,_ height:Int)->Bool {
    guard (1...768).contains(width),(1...768).contains(height),
          (45...2*1024*1024).contains(data.count),NoteCoverImage(data:data,width:width,height:height).isValid else{return false}
    let bytes=Array(data)
    func u32(_ i:Int)->UInt32{UInt32(bytes[i])<<24|UInt32(bytes[i+1])<<16|UInt32(bytes[i+2])<<8|UInt32(bytes[i+3])}
    var offset=8,first=true,ended=false
    var compressed=[UInt8]()
    while offset<=bytes.count-12{
        let n=Int(u32(offset)),type=u32(offset+4),p=offset+8,end=p+n
        guard n<=bytes.count-offset-12 else{return false}
        switch type{
            case 0x49484452:
                guard first,n==13,bytes[p+8]==8,bytes[p+9]==6,bytes[p+10]==0,
                      bytes[p+11]==0,bytes[p+12]==0 else{return false}
            case 0x49444154:
                guard !first,n>0 else{return false}
                compressed.append(contentsOf:bytes[p..<end])
            case 0x49454e44:
                guard !first,n==0,!compressed.isEmpty,end+4==bytes.count else{return false}
                ended=true
            default:return false
        }
        first=false;offset=end+4
        if ended{break}
    }
    let stride=width*4+1
    guard ended,let decoded=try? DrawingPsdCodec.inflatePlane(compressed,width:stride,rows:height,predicted:false),
          decoded.count==stride*height else{return false}
    func paeth(_ a:Int,_ b:Int,_ c:Int)->Int {
        let p=a+b-c,pa=abs(p-a),pb=abs(p-b),pc=abs(p-c)
        return pa<=pb && pa<=pc ? a : (pb<=pc ? b:c)
    }
    var previous=[Int](repeating:0,count:width),nonzero=false
    for y in 0..<height{
        let filter=decoded[y*stride]
        guard filter<=4 else{return false}
        var row=[Int](repeating:0,count:width)
        for x in 0..<width{
            let left=x==0 ? 0:row[x-1],above=previous[x],diagonal=x==0 ? 0:previous[x-1]
            let predictor:Int
            switch filter{case 0:predictor=0;case 1:predictor=left;case 2:predictor=above;case 3:predictor=(left+above)/2;default:predictor=paeth(left,above,diagonal)}
            row[x]=(Int(decoded[y*stride+4+x*4])+predictor)&255
            nonzero = nonzero || row[x]>0
        }
        previous=row
    }
    return nonzero
}

extension CodingUserInfoKey {
    static let notebookStickerAssets=CodingUserInfoKey(rawValue:"grapsee.notebook.sticker-assets")!
    static let notebookStickerReferences=CodingUserInfoKey(rawValue:"grapsee.notebook.sticker-references")!
}
/// One immutable verified payload per digest, independent of placement IDs,
/// source labels and the number of trash/revision snapshots.
struct NotebookStickerPayload:Codable,Equatable,Sendable {
    let data:Data
    let pixelWidth:Int
    let pixelHeight:Int
    private enum CodingKeys:String,CodingKey{case data,pixelWidth,pixelHeight}
    init(data:Data,pixelWidth:Int,pixelHeight:Int){self.data=data;self.pixelWidth=pixelWidth;self.pixelHeight=pixelHeight}
    init(from decoder:Decoder)throws{
        try exactStickerFields(decoder,["data","pixelWidth","pixelHeight"])
        let c=try decoder.container(keyedBy:CodingKeys.self)
        let encoded=try c.decode(String.self,forKey:.data)
        guard encoded.utf8.count<=(NoteStickerLimits.imageBytes+2)/3*4,
              let bytes=Data(base64Encoded:encoded),bytes.base64EncodedString()==encoded else{throw NotesError.invalidDocument}
        self.init(data:bytes,pixelWidth:try c.decode(Int.self,forKey:.pixelWidth),pixelHeight:try c.decode(Int.self,forKey:.pixelHeight))
    }
    func valid(digest:String)->Bool {
        digest.utf8.count==64 && digest.range(of:"^[0-9a-f]{64}$",options:.regularExpression)==(digest.startIndex..<digest.endIndex) &&
        (1...NoteStickerLimits.dimension).contains(pixelWidth) && (1...NoteStickerLimits.dimension).contains(pixelHeight) &&
        (45...NoteStickerLimits.imageBytes).contains(data.count) && paperAssetSHA256(data)==digest && validPaperAlphaPng(data,pixelWidth,pixelHeight)
    }
}
final class NotebookStickerAssets {
    private let payloads:[String:NotebookStickerPayload]
    private var referenced=Set<String>()
    private struct Identity:Hashable{
        let catalogId:String,title:Data,digest:String,width:Int,height:Int
    }
    private var cache=[Identity:NoteStickerArt]()
    init(_ table:[String:NotebookStickerPayload]?)throws{
        if let table{
            guard !table.isEmpty,table.allSatisfy({$0.value.valid(digest:$0.key)}) else{throw NotesError.invalidDocument}
            payloads=table
        }else{payloads=[:]}
    }
    func resolve(catalogId:String,title:String,digest:String,width:Int,height:Int)throws->NoteStickerArt{
        guard let payload=payloads[digest],payload.pixelWidth==width,payload.pixelHeight==height else{throw NotesError.invalidDocument}
        let key=Identity(catalogId:catalogId,title:Data(title.utf8),digest:digest,width:width,height:height)
        if let existing=cache[key]{referenced.insert(digest);return existing}
        let art=NoteStickerArt(catalogId:catalogId,title:title,sha256:digest,data:payload.data,pixelWidth:width,pixelHeight:height)
        guard art.isValid else{throw NotesError.invalidDocument}
        cache[key]=art;referenced.insert(digest);return art
    }
    func requireAllReferenced()throws{
        guard referenced==Set(payloads.keys) else{throw NotesError.invalidDocument}
    }
    static func encode(_ notes:[Note])throws->[String:NotebookStickerPayload]{
        var result=[String:NotebookStickerPayload]()
        for note in notes{
            guard validNoteStickers(note.stickers) else{throw NotesError.invalidDocument}
            for p in note.stickers{
                let art=p.art,payload=NotebookStickerPayload(data:art.data,pixelWidth:art.pixelWidth,pixelHeight:art.pixelHeight)
                if let prior=result[art.sha256]{guard prior==payload else{throw NotesError.invalidDocument}}
                else{result[art.sha256]=payload}
            }
        }
        return result
    }
}

/// Coordinates relative to actual note writing width, centered on the art.
/// The region follows written text before attachments. Positive rotation is clockwise.
struct NoteStickerPlacement:Codable,Equatable,Identifiable,Sendable {
    let id:String
    let art:NoteStickerArt
    let centerX:Double
    let centerY:Double
    let width:Double
    let rotationDegrees:Double
    var height:Double{width*Double(art.pixelHeight)/Double(art.pixelWidth)}
    private var radians:Double{rotationDegrees*Double.pi/180}
    var halfExtentX:Double{(width*abs(cos(radians))+height*abs(sin(radians)))/2}
    var halfExtentY:Double{(width*abs(sin(radians))+height*abs(cos(radians)))/2}
    var bottom:Double{centerY+halfExtentY}
    var isValid:Bool {
        UUID(uuidString:id)?.uuidString.lowercased()==id && art.isValid &&
          [centerX,centerY,width,rotationDegrees].allSatisfy{$0.isFinite} &&
          (NoteStickerLimits.minimumWidth...1).contains(width) && rotationDegrees>=(-180) && rotationDegrees<180 &&
          centerX-halfExtentX>=(-1e-9) && centerX+halfExtentX<=1+1e-9 &&
          centerY-halfExtentY>=(-1e-9) && bottom<=NoteStickerLimits.maximumHeight+1e-9
    }
    init(id:String,art:NoteStickerArt,centerX:Double,centerY:Double,width:Double,rotationDegrees:Double){
        self.id=id;self.art=art;self.centerX=centerX;self.centerY=centerY;self.width=width;self.rotationDegrees=rotationDegrees
    }
    private enum CodingKeys:String,CodingKey{case id,art,centerX,centerY,width,rotationDegrees}
    init(from decoder:Decoder)throws{
        try exactStickerFields(decoder,["id","art","centerX","centerY","width","rotationDegrees"])
        let c=try decoder.container(keyedBy:CodingKeys.self)
        self.init(id:try c.decode(String.self,forKey:.id),art:try c.decode(NoteStickerArt.self,forKey:.art),
          centerX:try c.decode(Double.self,forKey:.centerX),centerY:try c.decode(Double.self,forKey:.centerY),
          width:try c.decode(Double.self,forKey:.width),rotationDegrees:try c.decode(Double.self,forKey:.rotationDegrees))
        guard isValid else{throw NotesError.invalidDocument}
    }
    /// Constrain complete rotated bounds without changing old content.
    func moved(centerX:Double,centerY:Double,width:Double,rotationDegrees:Double)->NoteStickerPlacement?{
        guard art.isValid,[centerX,centerY,width,rotationDegrees].allSatisfy({$0.isFinite}) else{return nil}
        let rotation=(rotationDegrees.truncatingRemainder(dividingBy:360)+540).truncatingRemainder(dividingBy:360)-180
        let r=rotation*Double.pi/180,ratio=Double(art.pixelHeight)/Double(art.pixelWidth)
        let xSpan=abs(cos(r))+ratio*abs(sin(r)),ySpan=abs(sin(r))+ratio*abs(cos(r))
        let maxWidth=min(1,1/xSpan,NoteStickerLimits.maximumHeight/ySpan)
        guard maxWidth>=NoteStickerLimits.minimumWidth else{return nil}
        let w=min(maxWidth,max(NoteStickerLimits.minimumWidth,width))
        let hx=min(0.5,w*xSpan/2),hy=min(NoteStickerLimits.maximumHeight/2,w*ySpan/2)
        let next=NoteStickerPlacement(id:id,art:art,centerX:min(1-hx,max(hx,centerX)),
            centerY:min(NoteStickerLimits.maximumHeight-hy,max(hy,centerY)),width:w,rotationDegrees:rotation)
        return next.isValid ? next:nil
    }
}
func validNoteStickers(_ stickers:[NoteStickerPlacement])->Bool {
    stickers.count<=NoteStickerLimits.count && Set(stickers.map{$0.id}).count==stickers.count &&
    stickers.allSatisfy{$0.isValid} && stickers.reduce(0,{$0+$1.art.byteCount})<=NoteStickerLimits.totalBytes
}

/// Preserve absence exactly in legacy files. A present null/empty or
/// malformed decoration list is corrupt, not an instruction to drop art.
@propertyWrapper
struct SparseNoteStickerPlacements:Codable,Equatable,Sendable {
    var wrappedValue:[NoteStickerPlacement]
    init(wrappedValue:[NoteStickerPlacement]){self.wrappedValue=wrappedValue}
    init(from decoder:Decoder)throws{
        let items=try decoder.singleValueContainer().decode([NoteStickerPlacement].self)
        guard !items.isEmpty,validNoteStickers(items) else{throw NotesError.invalidDocument}
        wrappedValue=items
    }
    func encode(to encoder:Encoder)throws{
        guard !wrappedValue.isEmpty,validNoteStickers(wrappedValue) else{throw NotesError.invalidDocument}
        var c=encoder.singleValueContainer();try c.encode(wrappedValue)
    }
}
extension KeyedDecodingContainer {
    func decode(_ type:SparseNoteStickerPlacements.Type,forKey key:Key)throws->SparseNoteStickerPlacements{
        if !contains(key){return SparseNoteStickerPlacements(wrappedValue:[])}
        guard let value=try decodeIfPresent(type,forKey:key) else{throw NotesError.invalidDocument}
        return value
    }
}
extension KeyedEncodingContainer {
    mutating func encode(_ value:SparseNoteStickerPlacements,forKey key:Key)throws{
        if !value.wrappedValue.isEmpty{try encodeIfPresent(value,forKey:key)}
    }
}

enum NoteStickerAddProblem:Equatable {case invalidArt,limit,noRoom}

/// Prefer normal-sized appending, then genuine free rotated-AABB locations
/// at deterministic smaller initial sizes. Never shift an existing placement.
private func freeStickerPlacement(_ items:[NoteStickerPlacement],_ art:NoteStickerArt)->NoteStickerPlacement?{
    let gap=0.02,id=UUID().uuidString.lowercased()
    func free(_ p:NoteStickerPlacement)->Bool{
        !items.contains{old in
            abs(p.centerX-old.centerX)<p.halfExtentX+old.halfExtentX+gap-1e-9 &&
            abs(p.centerY-old.centerY)<p.halfExtentY+old.halfExtentY+gap-1e-9
        }
    }
    for size in [0.25,0.20,0.15,0.10,NoteStickerLimits.minimumWidth]{
        guard let seed=NoteStickerPlacement(id:id,art:art,centerX:0.5,centerY:0.5,width:size,rotationDegrees:0)
            .moved(centerX:0.5,centerY:0.5,width:size,rotationDegrees:0) else{continue}
        let hx=seed.halfExtentX,hy=seed.halfExtentY,bottom=items.map{$0.bottom}.max() ?? 0
        func candidate(_ x:Double,_ y:Double)->NoteStickerPlacement?{
            let p=NoteStickerPlacement(id:id,art:art,centerX:x,centerY:y,width:seed.width,rotationDegrees:0)
            return p.isValid && free(p) ? p:nil
        }
        let preferredY=bottom+gap+hy
        if preferredY+hy<=NoteStickerLimits.maximumHeight+1e-9,let p=candidate(0.5,preferredY){return p}
        var xs=[hx,1-hx],ys=[hy,NoteStickerLimits.maximumHeight-hy]
        for p in items{
            xs += [p.centerX+p.halfExtentX+gap+hx,p.centerX-p.halfExtentX-gap-hx]
            ys += [p.bottom+gap+hy,p.centerY-p.halfExtentY-gap-hy]
        }
        xs=Set(xs.filter{$0>=hx-1e-9 && $0<=1-hx+1e-9}).sorted()
        ys=Set(ys.filter{$0>=hy-1e-9 && $0<=NoteStickerLimits.maximumHeight-hy+1e-9}).sorted()
        for y in ys{for x in xs{if let p=candidate(x,y){return p}}}
    }
    return nil
}

extension EditorDraft {
    func stickerAddProblem(_ art:NoteStickerArt)->NoteStickerAddProblem?{
        guard art.isValid,validNoteStickers(stickers) else{return .invalidArt}
        guard stickers.count<NoteStickerLimits.count,
              stickers.reduce(art.byteCount,{$0+$1.art.byteCount})<=NoteStickerLimits.totalBytes else{return .limit}
        return freeStickerPlacement(stickers,art)==nil ? .noRoom:nil
    }
    @discardableResult mutating func addSticker(_ art:NoteStickerArt)->Bool{
        guard art.isValid,validNoteStickers(stickers),stickers.count<NoteStickerLimits.count,
              stickers.reduce(art.byteCount,{$0+$1.art.byteCount})<=NoteStickerLimits.totalBytes,
              let next=freeStickerPlacement(stickers,art),validNoteStickers(stickers+[next]) else{return false}
        stickers.append(next);return true
    }
    @discardableResult mutating func replaceSticker(expected:NoteStickerPlacement,next:NoteStickerPlacement)->Bool{
        guard expected.id==next.id,expected.art==next.art,next.isValid,
              let pos=stickers.firstIndex(where:{$0.id==expected.id}),stickers[pos]==expected else{return false}
        var items=stickers;items[pos]=next
        guard validNoteStickers(items) else{return false};stickers=items;return true
    }
    @discardableResult mutating func removeSticker(expected:NoteStickerPlacement)->Bool{
        guard let pos=stickers.firstIndex(where:{$0.id==expected.id}),stickers[pos]==expected else{return false}
        var items=stickers;items.remove(at:pos)
        guard validNoteStickers(items) else{return false};stickers=items;return true
    }
}

/// Actual editor chooser snapshot, independent of the UI presentation. The
/// owner UUID and active sheet are checked by the native view; a same-ID
/// durable draft change cannot acquire its earlier insertion permission.
struct PaperNoteStickerSlash:Sendable {
    let body:String
    let range:NSRange
    let literal:String
    let selection:NSRange
    let typing:[String:String]
    func apply(to draft:inout EditorDraft)->Bool{
        let source=draft.body as NSString
        guard draft.body.utf16.elementsEqual(body.utf16),range.location>=0,range.length>0,
              range.location<=source.length,range.length<=source.length-range.location,
              selection.length==0,selection.location==NSMaxRange(range),Range(range,in:draft.body) != nil,
              source.substring(with:range).utf16.elementsEqual(literal.utf16) else{return false}
        draft.selection=selection;draft.typingStyles=typing
        return draft.applyCommand(key:"handoff",value:"",slashRange:range)
    }
}
enum PaperNoteStickerInsertPrepared {
    case ready(EditorDraft,NoteStickerPlacement)
    case staleDraft
    case invalidSlash
    case rejected(NoteStickerAddProblem)
}
struct PaperNoteStickerInsertSource:Sendable {
    let expected:EditorDraft
    let slash:PaperNoteStickerSlash?
    func matches(_ current:EditorDraft)->Bool{
        current.id==expected.id && current.original==expected.original && current.origin==expected.origin &&
        current.updatedAt==expected.updatedAt && current.sameContent(expected)
    }
    func prepare(_ art:NoteStickerArt,current:EditorDraft)->PaperNoteStickerInsertPrepared{
        guard matches(current) else{return .staleDraft}
        var candidate=current
        if let slash,!slash.apply(to:&candidate){return .invalidSlash}
        guard candidate.addSticker(art),let placed=candidate.stickers.last else{
            return .rejected(candidate.stickerAddProblem(art) ?? .invalidArt)
        }
        return .ready(candidate,placed)
    }
}

// MARK: Original, portable user-owned document visuals.
// A reference can exist in memory only with both verified byte payloads.
// The encoding only writes references against a real root table.
#if canImport(ImageIO)
import ImageIO
#endif
enum PaperVisualKind:String,Codable,Sendable {case png,jpeg,webp,gif,svg}
private func paperVisualUUID(_ s:String)->Bool {UUID(uuidString:s)?.uuidString.lowercased()==s}
private func paperVisualLabel(_ s:String,_ maximum:Int)->Bool {
    s.utf16.count<=maximum && !s.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)})
}
private func paperVisualDigest(_ s:String)->Bool{
    s.utf8.count==64 && s.utf8.allSatisfy{(48...57).contains($0) || (97...102).contains($0)}
}
private func paperVisualKeys(_ d:Decoder,required:Set<String>,optional:Set<String>=[])throws{
    let keys=Set(try d.container(keyedBy:StickerFieldKey.self).allKeys.map(\.stringValue))
    guard required.isSubset(of:keys),keys.isSubset(of:required.union(optional)) else{throw NotesError.invalidDocument}
}
struct PaperVisualDescriptor:Codable,Equatable,Hashable,Sendable{
    var sourceSha256,displaySha256:String
    var sourceType:PaperVisualKind
    var sourceWidth,sourceHeight,displayWidth,displayHeight,frameCount:Int
    var sourceAssetId:String?
    var alt:String
    var bounded:Bool{
        guard paperVisualDigest(sourceSha256),paperVisualDigest(displaySha256),(1...8192).contains(sourceWidth),(1...8192).contains(sourceHeight),
              sourceWidth*sourceHeight<=16_777_216,(1...1600).contains(displayWidth),(1...1600).contains(displayHeight),
              displayWidth<=sourceWidth,displayHeight<=sourceHeight,(1...120).contains(frameCount),paperVisualLabel(alt,240),
              sourceAssetId.map({!$0.isEmpty && paperVisualLabel($0,160)}) ?? true else{return false}
        if sourceType == .gif{return max(sourceWidth,sourceHeight)<=1024 && sourceWidth*sourceHeight*frameCount<=8_388_608}
        return frameCount==1
    }
}
// All untrusted dimensions and frame count checked before any frame decode.
// Non-Apple host intentionally accepts only the actually validated static PNG
// subset, rather than treating prefixes as image/GIF/SVG validity.
private func paperVisualDecoded(_ bytes:Data,_ kind:PaperVisualKind,_ w:Int,_ h:Int,_ frames:Int)->Bool{
    if kind == .svg{
        #if canImport(UIKit) && !SWIFT_PACKAGE
        return (try? DrawingSVGImport.visualViewport(bytes)).map{$0.0==w && $0.1==h && frames==1} ?? false
        #else
        return false
        #endif
    }
    #if canImport(ImageIO)
    guard let source=CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
          let type=CGImageSourceGetType(source) as String?,CGImageSourceGetStatus(source) == .statusComplete,
          CGImageSourceGetCount(source)==frames else{return false}
    let types:[PaperVisualKind:String]=[.png:"public.png",.jpeg:"public.jpeg",.webp:"org.webmproject.webp",.gif:"com.compuserve.gif"]
    guard types[kind]==type else{return false}
    for i in 0..<frames{
        guard CGImageSourceGetStatusAtIndex(source,i) == .statusComplete,
              let props=CGImageSourceCopyPropertiesAtIndex(source,i,nil) as? [CFString:Any],
              (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue==w,
              (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue==h else{return false}
        if kind == .gif,frames>1{
            guard let g=props[kCGImagePropertyGIFDictionary] as? [CFString:Any],
                  let n=(g[kCGImagePropertyGIFUnclampedDelayTime] ?? g[kCGImagePropertyGIFDelayTime]) as? NSNumber,
                  n.doubleValue.isFinite,(0.02...10.0).contains(n.doubleValue) else{return false}
        }
        let good=autoreleasepool{
            CGImageSourceCreateImageAtIndex(source,i,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary) != nil
        }
        if !good{return false}
    }
    return true
    #else
    guard kind == .png,frames==1,w<=768,h<=768 else{return false}
    return validPaperAlphaPng(bytes,w,h)
    #endif
}
struct PaperVisual:Codable,Equatable,Sendable{
    let record:PaperVisualDescriptor
    let source,display:Data
    private init(preserving other:Self,label:String){var r=other.record;r.alt=label;self.record=r;self.source=other.source;self.display=other.display}
    func relabel(_ label:String)->Self?{guard paperVisualLabel(label,240) else{return nil};return Self(preserving:self,label:label)}
    init(_ r:PaperVisualDescriptor,source:Data,display:Data)throws{
        guard r.bounded,(1...10*1024*1024).contains(source.count),(1...4*1024*1024).contains(display.count),
              paperAssetSHA256(source)==r.sourceSha256,paperAssetSHA256(display)==r.displaySha256,
              paperVisualDecoded(display,.png,r.displayWidth,r.displayHeight,1),
              (r.sourceType == .png && r.sourceSha256==r.displaySha256 && r.sourceWidth==r.displayWidth && r.sourceHeight==r.displayHeight) ||
                paperVisualDecoded(source,r.sourceType,r.sourceWidth,r.sourceHeight,r.frameCount)
        else{throw NotesError.invalidMetadata}
        self.record=r;self.source=source;self.display=display
    }
    init(from decoder:Decoder)throws{
        try paperVisualKeys(decoder,required:["sourceSha256","displaySha256","sourceType","sourceWidth","sourceHeight","displayWidth","displayHeight","frameCount","alt"],optional:["sourceAssetId"])
        let fields=try decoder.container(keyedBy:StickerFieldKey.self)
        if let id=StickerFieldKey(stringValue:"sourceAssetId"),fields.contains(id),try fields.decodeNil(forKey:id){throw NotesError.invalidDocument}
        let r=try PaperVisualDescriptor(from:decoder)
        guard let table=decoder.userInfo[.paperVisualTable] as? PaperVisualTable else{throw NotesError.invalidDocument}
        self=try table.resolve(r)
    }
    func encode(to encoder:Encoder)throws{
        guard let table=encoder.userInfo[.paperVisualTable] as? PaperVisualTable else{throw NotesError.invalidDocument}
        try table.collect(self);try record.encode(to:encoder)
    }
}
struct PaperInlineVisual:Codable,Equatable,Sendable{
    let id,anchorKind:String
    let anchorId:String?
    var visual:PaperVisual
    var valid:Bool{paperVisualUUID(id) && ((anchorKind=="end" && anchorId==nil) || (["group","field"].contains(anchorKind) && anchorId.map(paperVisualUUID)==true))}
    init(id:String=UUID().uuidString.lowercased(),anchorKind:String="end",anchorId:String?=nil,visual:PaperVisual){
        self.id=id;self.anchorKind=anchorKind;self.anchorId=anchorId;self.visual=visual
    }
    private enum CodingKeys:String,CodingKey{case id,anchorKind,anchorId,visual}
    init(from decoder:Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self)
        id=try c.decode(String.self,forKey:.id);anchorKind=try c.decode(String.self,forKey:.anchorKind)
        anchorId=c.contains(.anchorId) ? try c.decode(String.self,forKey:.anchorId):nil
        try paperVisualKeys(decoder,required:["id","anchorKind","visual"],optional:anchorKind=="end" ? []:["anchorId"])
        visual=try c.decode(PaperVisual.self,forKey:.visual);guard valid else{throw NotesError.invalidDocument}
    }
}
extension CodingUserInfoKey{
    fileprivate static let paperVisualTable=CodingUserInfoKey(rawValue:"grapsee.paper.visual-table")!
}
private final class PaperVisualTable{
    var blobs:[String:Data]=[:],used=Set<String>(),cache:[PaperVisualDescriptor:PaperVisual]=[:]
    private var byteCount=0
    func collect(_ v:PaperVisual)throws{
        for (key,bytes) in [(v.record.sourceSha256,v.source),(v.record.displaySha256,v.display)]{
            if let old=blobs[key]{guard old==bytes else{throw NotesError.invalidMetadata}}
            else{byteCount+=bytes.count;guard byteCount<=48*1024*1024 else{throw NotesError.invalidMetadata};blobs[key]=bytes}
        }
    }
    func resolve(_ r:PaperVisualDescriptor)throws->PaperVisual{
        if let v=cache[r]{return v}
        guard r.bounded,let s=blobs[r.sourceSha256],let p=blobs[r.displaySha256] else{throw NotesError.invalidDocument}
        let v=try PaperVisual(r,source:s,display:p)
        used.formUnion([r.sourceSha256,r.displaySha256]);cache[r]=v;return v
    }
}
enum PaperVisualEnvelope{
    // Two explicit Codable passes: collect reachable bytes while encoding the
    // ordinary document; add root table as a sibling without duplicating any
    // payload in current/baseline/deleted/history records. Decode mirrors it.
    static func encode<T:Encodable>(_ value:T,encoder:JSONEncoder=JSONEncoder())throws->Data{
        let table=PaperVisualTable();encoder.userInfo[.paperVisualTable]=table
        let ordinary=try encoder.encode(value);guard !table.blobs.isEmpty else{return ordinary}
        let encoded=try JSONEncoder().encode(table.blobs)
        guard ordinary.count+encoded.count+20<=64*1024*1024,ordinary.first==123,ordinary.last==125 else{throw NotesError.invalidMetadata}
        var out=Data(ordinary.dropLast());out.append(contentsOf:",\"visualAssets\":".utf8);out.append(encoded);out.append(125);return out
    }
    static func decode<T:Decodable>(_ type:T.Type,from data:Data,decoder:JSONDecoder=JSONDecoder(),minimumVersion:Int)throws->T{
        // Callers validateStrictPrivateJSON first (including duplicate raw keys).
        let table=PaperVisualTable()
        structHeader: do{
            let h=try JSONDecoder().decode(PaperVisualHeader.self,from:data)
            guard let entries=h.visualAssets else{break structHeader}
            guard data.count<=64*1024*1024,h.version>=minimumVersion,!entries.isEmpty else{throw NotesError.invalidDocument}
            for (key,s) in entries{
                guard paperVisualDigest(key),!s.isEmpty,s.utf8.count<=((10*1024*1024+2)/3*4),
                      let bytes=Data(base64Encoded:s),!bytes.isEmpty,bytes.count<=10*1024*1024,bytes.base64EncodedString()==s
                else{throw NotesError.invalidDocument}
                table.blobs[key]=bytes
            }
        }
        decoder.userInfo[.paperVisualTable]=table
        let result=try decoder.decode(type,from:data)
        guard table.used==Set(table.blobs.keys) else{throw NotesError.invalidDocument}
        return result
    }
    private struct PaperVisualHeader:Decodable{
        let version:Int,visualAssets:[String:String]?
        enum CodingKeys:String,CodingKey{case version,visualAssets}
        init(from decoder:Decoder)throws{
            let c=try decoder.container(keyedBy:CodingKeys.self);version=try c.decode(Int.self,forKey:.version)
            visualAssets=c.contains(.visualAssets) ? try c.decode([String:String].self,forKey:.visualAssets):nil
        }
    }
}
@propertyWrapper struct SparseVisual<Value:Codable & Equatable & Sendable>:Codable,Equatable,Sendable{
    var wrappedValue:Value?
    init(wrappedValue:Value?){self.wrappedValue=wrappedValue}
    init(from decoder:Decoder)throws{wrappedValue=try Value(from:decoder)}
    func encode(to encoder:Encoder)throws{guard let v=wrappedValue else{throw NotesError.invalidDocument};try v.encode(to:encoder)}
}
extension KeyedDecodingContainer{
    func decode<V>(_ type:SparseVisual<V>.Type,forKey key:Key)throws->SparseVisual<V>{contains(key) ? try SparseVisual(from:superDecoder(forKey:key)):.init(wrappedValue:nil)}
}
extension KeyedEncodingContainer{
    mutating func encode<V>(_ value:SparseVisual<V>,forKey key:Key)throws{if let v=value.wrappedValue{try encode(v,forKey:key)}}
}
func paperValidPlacements(_ items:[PaperInlineVisual]?)->Bool{
    guard let items else{return true}
    return !items.isEmpty && items.count<=64 && Set(items.map(\.id)).count==items.count && items.allSatisfy(\.valid)
}
