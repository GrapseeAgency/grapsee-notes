import Foundation

/// Original rectangle and exterior only. Live rendered alpha remains authoritative.
public struct DrawingPsdMaskExtent:Codable,Equatable,Sendable{
    public let canvasWidth:Int,canvasHeight:Int,left:Int,top:Int,width:Int,height:Int,outside:Int
    public init(canvasWidth:Int,canvasHeight:Int,left:Int,top:Int,width:Int,height:Int,outside:Int){
        self.canvasWidth=canvasWidth;self.canvasHeight=canvasHeight;self.left=left;self.top=top;self.width=width;self.height=height;self.outside=outside
    }
    public var valid:Bool{DrawingLayeredPsdCodec.validCanvas(canvasWidth,canvasHeight) && width>0 && width<=canvasWidth && height>0 && height<=canvasHeight && left>=0 && left<=canvasWidth-width && top>=0 && top<=canvasHeight-height && (outside==0 || outside==255)}
}
/// Bounded PSD v1 RGB8 independent pixel layers, real user masks, layer
/// opacity/blend and nested section-divider group paths. The format boundary
/// deliberately rejects proprietary appearance-changing records it cannot keep.
struct DrawingPsdMask: Sendable {
    let left: Int, top: Int, width: Int, height: Int
    let values: Data
    var outside: Int = 255
}
struct DrawingPsdLayer: Sendable {
    var name: String
    var left: Int = 0, top: Int = 0
    var raster: DrawingRgbaRaster? = nil
    var visible = true, locked = false
    var opacity = 255
    var blendMode = "normal"
    var groups: [String] = []
    var mask: DrawingPsdMask? = nil
    var clipping=false,alphaLock=false
}
struct DrawingPsdGroup:Equatable,Sendable{let id:Int;let name:String;var visible=true,locked=false;var opacity=255;var blendMode="normal";var expanded=true}
struct DrawingPsdNode:Equatable,Sendable{var layer:Int?;var folder:DrawingPsdGroup?;var children:[DrawingPsdNode]=[]}
struct DrawingLayeredPsd: Sendable {
    let width: Int, height: Int
    var layers: [DrawingPsdLayer]
    var composite: DrawingRgbaRaster? = nil
    var tree:[DrawingPsdNode]?=nil
}
enum DrawingLayeredPsdError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {if case let .invalid(message)=self{return message};return nil}
}
enum DrawingLayeredPsdCodec {
    static let maxBytes=32*1024*1024, maxSide=4096, maxPixels=6*1024*1024
    static func validCanvas(_ w:Int,_ h:Int)->Bool{(1...maxSide).contains(w) && (1...maxSide).contains(h) && w*h<=maxPixels}
    static func positionedMask(_ w:Int,_ h:Int,_ alpha:[UInt8],_ origin:DrawingPsdMaskExtent?)throws->DrawingPsdMask{
        try check(validCanvas(w,h) && alpha.count==w*h)
        func extract(_ l:Int,_ t:Int,_ r:Int,_ b:Int,_ fill:Int)->DrawingPsdMask{
            guard r>=l,b>=t else{return .init(left:0,top:0,width:1,height:1,values:Data([UInt8(fill)]),outside:fill)}
            let cw=r-l+1,ch=b-t+1;var data=Data();data.reserveCapacity(cw*ch)
            for y in t...b{let j=y*w+l;data.append(contentsOf:alpha[j..<(j+cw)])}
            return .init(left:l,top:t,width:cw,height:ch,values:data,outside:fill)
        }
        if let o=origin,o.valid,o.canvasWidth==w,o.canvasHeight==h{
            let r=o.left+o.width,b=o.top+o.height;var agrees=true
            checkRows:for y in 0..<h{for x in 0..<w where x<o.left || x>=r || y<o.top || y>=b{
                if Int(alpha[y*w+x]) != o.outside{agrees=false;break checkRows}
            }}
            if agrees{return extract(o.left,o.top,r-1,b-1,o.outside)}
        }
        var xs=[w,w],ys=[h,h],rs=[-1,-1],bs=[-1,-1]
        for y in 0..<h{for x in 0..<w{let v=Int(alpha[y*w+x])
            for i in 0...1 where v != 255*i{xs[i]=min(xs[i],x);ys[i]=min(ys[i],y);rs[i]=max(rs[i],x);bs[i]=y}
        }}
        func cost(_ i:Int)->Int{rs[i]<0 ? 1:(rs[i]-xs[i]+1)*(bs[i]-ys[i]+1)}
        let k=cost(0)<cost(1) ? 0:1;return extract(xs[k],ys[k],rs[k],bs[k],255*k)
    }
    private static let blendKeys=["normal":"norm","multiply":"mul ","screen":"scrn","overlay":"over","darken":"dark","lighten":"lite"]
    private static let byKey=Dictionary(uniqueKeysWithValues:blendKeys.map{($0.value,$0.key)})
    private static func check(_ ok:Bool,_ msg:String="Malformed PSD layer data.")throws{if !ok{throw DrawingLayeredPsdError.invalid(msg)}}
    private struct Reader {
        let bytes:[UInt8]
        var pos:Int
        let end:Int
        init(_ bytes:[UInt8],pos:Int=0,end:Int?=nil){self.bytes=bytes;self.pos=pos;self.end=end ?? bytes.count}
        var remaining:Int{end-pos}
        mutating func byte()throws->Int{try check(remaining>0);defer{pos+=1};return Int(bytes[pos])}
        mutating func u16()throws->Int{try (byte()<<8)|byte()}
        mutating func i16()throws->Int{Int(Int16(bitPattern:UInt16(try u16())))}
        mutating func i32()throws->Int{Int(Int32(bitPattern:UInt32(try (byte()<<24)|(byte()<<16)|(byte()<<8)|byte())))}
        mutating func size()throws->Int{let n=try i32();try check(n>=0,"PSD section length exceeds supported limits.");return n}
        mutating func read(_ n:Int)throws->[UInt8]{try check(n>=0&&n<=remaining);defer{pos+=n};return Array(bytes[pos..<(pos+n)])}
        mutating func skip(_ n:Int)throws{try check(n>=0&&n<=remaining);pos+=n}
        mutating func section(_ n:Int)throws->Reader{try check(n>=0&&n<=remaining);defer{pos+=n};return Reader(bytes,pos:pos,end:pos+n)}
        mutating func text(_ n:Int)throws->String{String(data:Data(try read(n)),encoding:.isoLatin1) ?? ""}
        mutating func bounds()throws->Bounds {let t=try i32(),l=try i32(),b=try i32(),r=try i32();return Bounds(left:l,top:t,right:r,bottom:b)}
    }
    private struct Bounds {
        let left:Int,top:Int,right:Int,bottom:Int
        var width:Int{right-left};var height:Int{bottom-top};var pixels:Int{width*height}
        func valid(_ w:Int,_ h:Int)->Bool{left>=0&&right>=left&&right<=w&&top>=0&&bottom>=top&&bottom<=h}
    }
    private struct MaskMeta {let bounds:Bounds;let outside:Int}
    private struct Channel {let id:Int;let length:Int}
    private struct Record {
        let bounds:Bounds,channels:[Channel],name:String,blend:String,opacity:Int,visible:Bool,locked:Bool,divider:Int,groupBlend:String
        let mask:MaskMeta?,transparencyProtected:Bool,clipping:Bool,layerId:Int?
    }
    private static func decodePlane(_ input:Reader,_ w:Int,_ h:Int)throws->[UInt8]{
        var r=input
        try check(w>=0&&w<=maxSide&&h>=0&&h<=maxSide)
        let n=w*h,c=try r.u16()
        if c==0{try check(r.remaining==n);return try r.read(n)}
        if c==2 || c==3{return try DrawingPsdCodec.inflatePlane(r.read(r.remaining),width:w,rows:h,predicted:c==3)}
        try check(c==1,"Unsupported PSD layer channel compression.")
        var counts=[Int]();for _ in 0..<h{counts.append(try r.u16())}
        var out=[UInt8](repeating:0,count:n)
        for y in 0..<h{
            var row=try r.section(counts[y]);var x=0
            while row.remaining>0{
                let code=Int(Int8(bitPattern:UInt8(try row.byte())))
                if code>=0{let k=code+1;try check(x+k<=w&&k<=row.remaining)
                    let v=try row.read(k);out.replaceSubrange((y*w+x)..<(y*w+x+k),with:v);x+=k
                }else if code>=(-127){let k=1-code;try check(x+k<=w);let v=UInt8(try row.byte())
                    for i in 0..<k{out[y*w+x+i]=v};x+=k
                }
            }
            try check(x==w,"PSD PackBits layer scanline is incomplete.")
        }
        try check(r.remaining==0);return out
    }
    private static func readMask(_ r:inout Reader,layer:Bounds,w:Int,h:Int)throws->MaskMeta?{
        let length=try r.size();var section=try r.section(length)
        if section.remaining==0{return nil}
        try check(section.remaining==20,"Unsupported PSD vector/real/parameterized layer mask.")
        let b=try section.bounds(),outside=try section.byte(),flags=try section.byte();try section.skip(2)
        try check(outside==0||outside==255,"Unsupported PSD mask default.")
        try check(flags & 0xfe == 0,"Disabled, inverted or parameterized PSD masks need Photoshop; no mask was discarded.")
        let absolute=flags & 1 != 0 ? Bounds(left:b.left+layer.left,top:b.top+layer.top,right:b.right+layer.left,bottom:b.bottom+layer.top):b
        try check(absolute.valid(w,h)&&absolute.width>0&&absolute.height>0,"PSD layer mask extends beyond the supported canvas.")
        return MaskMeta(bounds:absolute,outside:outside)
    }
    private static func readRecord(_ r:inout Reader,w:Int,h:Int)throws->Record {
        let b=try r.bounds();try check(b.valid(w,h),"An off-canvas PSD layer is not supported without losing pixels.")
        let count=try r.u16();try check((0...5).contains(count),"Unsupported PSD layer channels.")
        var channels=[Channel]();for _ in 0..<count{channels.append(Channel(id:try r.i16(),length:try r.size()))}
        try check(Set(channels.map{$0.id}).count==count&&channels.allSatisfy{[-2,-1,0,1,2].contains($0.id)&&$0.length>=2})
        try check(try r.text(4)=="8BIM")
        let rawBlend=try r.text(4),opacity=try r.byte(),clipping=try r.byte()
        try check((0...1).contains(clipping),"Unknown PSD clipping flag.")
        let flags=try r.byte();try r.skip(1)
        let extraLength=try r.size();var extra=try r.section(extraLength)
        let mask=try readMask(&extra,layer:b,w:w,h:h)
        let rangeSize=try extra.size(),ranges=try extra.read(rangeSize)
        try check(ranges.count%4==0&&ranges.indices.allSatisfy{i in Int(ranges[i])==(i%4<2 ? 0:255)},"Custom PSD Blend If ranges cannot be preserved.")
        let n=try extra.byte();var name=try extra.text(n);try extra.skip((4-(n+1)%4)%4)
        var divider=0,groupBlend=rawBlend,lock=false,alphaLock=false,lyid:Int?
        while extra.remaining>=12{
            try check(try extra.text(4)=="8BIM","Invalid PSD additional layer information.")
            let key=try extra.text(4),len=try extra.size();var part=try extra.section(len)
            if len%2 != 0{try extra.skip(1)}
            switch key{
            case "luni":
                let chars=try part.size();try check(chars<=120&&chars*2<=part.remaining,"PSD layer name is too long.")
                let nameBytes=try part.read(chars*2)
                let decoded=String(data:Data(nameBytes),encoding:.utf16BigEndian)
                try check(decoded != nil,"Malformed Unicode PSD layer name.");name=decoded?.trimmingCharacters(in:CharacterSet(charactersIn:"\0")) ?? ""
            case "lsct","lsdk":
                divider=try part.i32();try check((0...3).contains(divider))
                if part.remaining>=8{try check(try part.text(4)=="8BIM");groupBlend=try part.text(4)}
                if part.remaining>=4{try check(try part.i32()==0,"PSD scene groups are unsupported.")}
            case "lspf":
                let protection=UInt32(truncatingIfNeeded:try part.i32());let complete=protection==7 || (protection & 0xfffffff8)==0x80000000;try check(protection<=1 || complete,"Other partial PSD layer locking cannot be preserved.");lock=complete;alphaLock=protection==1
            case "iOpa":try check(try part.byte()==255,"PSD fill opacity differing from layer opacity is unsupported.")
            case "lyid":try check(part.remaining==4 && lyid==nil,"Invalid PSD layer ID.");lyid=Int(UInt32(truncatingIfNeeded:try part.i32()))
            case "lclr","lnsr","fxrp","shmd","lyvr","clbl","infx","knko","lmgm","vmgm","tsly","lspc":break
            default:throw DrawingLayeredPsdError.invalid("PSD layer feature '\(key)' is unsupported; the original file remains unchanged.")
            }
        }
        try check(try extra.read(extra.remaining).allSatisfy{$0==0})
        try check(name.utf16.count<=120,"PSD layer name is too long.")
        guard let blend=byKey[rawBlend] ?? (divider != 0 && rawBlend=="pass" ? "normal":nil)else{throw DrawingLayeredPsdError.invalid("Unsupported PSD blend mode '\(rawBlend)'.")}
        return Record(bounds:b,channels:channels,name:name.isEmpty ? "Layer":name,blend:blend,opacity:opacity,visible:flags&2==0,locked:lock,divider:divider,groupBlend:groupBlend,mask:mask,transparencyProtected:alphaLock || flags&1 != 0,clipping:clipping==1,layerId:lyid)
    }
    static func decode(_ data:Data)throws->DrawingLayeredPsd{
        try check((26...maxBytes).contains(data.count),"PSD file exceeds the bounded 32 MB limit.")
        var r=Reader(Array(data));try check(try r.text(4)=="8BPS","Not a Photoshop PSD file.")
        try check(try r.u16()==1,"Only PSD version 1 is supported.")
        try check(try r.read(6).allSatisfy{$0==0})
        let channels=try r.u16(),h=try r.size(),w=try r.size(),depth=try r.u16(),mode=try r.u16()
        try check((3...4).contains(channels)&&depth==8&&mode==3,"Layered PSD requires 8-bit RGB/RGBA.")
        try check(validCanvas(w,h),"PSD canvas exceeds 4096 pixels per side or six megapixels.")
        let c=try r.size();try r.skip(c);let i=try r.size();try r.skip(i)
        let outerLen=try r.size();var outer=try r.section(outerLen)
        if outer.remaining==0{return try flattened(data,w,h)}
        let length=try outer.size();var layers=try outer.section(length)
        if layers.remaining==0{return try flattened(data,w,h)}
        // A provided raw composite must agree with the canvas dimensions,
        // even if all independently positioned layers happen to fit.
        if r.remaining>0{let compression=try r.u16();if compression==0 && r.remaining>0{try check(r.remaining==w*h*channels,"PSD raw composite dimensions are inconsistent.")}}
        let count=abs(try layers.i16());try check((1...72).contains(count),"PSD layer/group count exceeds supported limits.")
        var records=[Record]();for _ in 0..<count{records.append(try readRecord(&layers,w:w,h:h))}
        var pixelBudget=0;var decoded=[(DrawingRgbaRaster?,DrawingPsdMask?)]()
        for rec in records{
            pixelBudget+=rec.bounds.pixels+(rec.mask?.bounds.pixels ?? 0)
            try check(pixelBudget<=maxPixels,"PSD layers exceed the bounded pixel budget.")
            var planes=[Int:[UInt8]]()
            for ch in rec.channels{
                let box:Bounds
                if ch.id == -2 {guard let mask=rec.mask else{throw DrawingLayeredPsdError.invalid("PSD mask channel has no mask bounds.")};box=mask.bounds}
                else{box=rec.bounds}
                planes[ch.id]=try decodePlane(layers.section(ch.length),box.width,box.height)
            }
            var raster:DrawingRgbaRaster?=nil
            if rec.divider==0&&rec.bounds.pixels>0{
                guard let red=planes[0],let green=planes[1],let blue=planes[2] else{throw DrawingLayeredPsdError.invalid("PSD layer has missing RGB channels.")}
                let n=rec.bounds.pixels,alpha=planes[-1];var rgba=[UInt8](repeating:0,count:n*4)
                for j in 0..<n{rgba[j*4]=red[j];rgba[j*4+1]=green[j];rgba[j*4+2]=blue[j];rgba[j*4+3]=alpha?[j] ?? 255}
                raster=DrawingRgbaRaster(width:rec.bounds.width,height:rec.bounds.height,rgba:Data(rgba))
            }
            var mask:DrawingPsdMask?=nil
            if let m=rec.mask{guard let pixels=planes[-2] else{throw DrawingLayeredPsdError.invalid("PSD user mask data is missing.")}
                mask=DrawingPsdMask(left:m.bounds.left,top:m.bounds.top,width:m.bounds.width,height:m.bounds.height,values:Data(pixels),outside:m.outside)}
            decoded.append((raster,mask))
        }
        // Two- and four-byte aligned layer-info sections occur in real writers.
        try check(layers.remaining==0 || (layers.remaining<=1 && length%2==0) || (layers.remaining<=3 && length%4==0));try check(try layers.read(layers.remaining).allSatisfy{$0==0},"Nonzero PSD layer-section padding.")
        if outer.remaining>=4{try check(try outer.size()==0,"PSD global layer masks are not supported.")}
        try check(try outer.read(outer.remaining).allSatisfy{$0==0},"Unsupported PSD global layer information.")
        let countPixels=records.filter{$0.divider==0}.count;try check((1...24).contains(countPixels))
        let reserved=Set(records.compactMap{$0.layerId}.filter{$0 != 0});var next=1
        func synthetic()->Int{while reserved.contains(next){next+=1};defer{next+=1};return next}
        var stack=[(DrawingPsdGroup,[DrawingPsdNode])](),root=[DrawingPsdNode](),output=[DrawingPsdLayer]()
        func put(_ n:DrawingPsdNode){if stack.isEmpty{root.append(n)}else{stack[stack.count-1].1.append(n)}}
        for i in records.indices.reversed(){
            let rec=records[i],(raster,mask)=decoded[i]
            switch rec.divider{
            case 1,2:
                try check(stack.count<12 && !rec.clipping && (!rec.transparencyProtected || rec.locked) && mask==nil && rec.mask==nil && rec.bounds.pixels==0,"PSD group masks, clipping, partial locks and painted folders cannot be represented.")
                guard let blend=rec.groupBlend=="pass" ? "pass":byKey[rec.groupBlend] else{throw DrawingLayeredPsdError.invalid("Unsupported PSD group blend.")}
                let id=(rec.layerId ?? 0)==0 ? synthetic():rec.layerId!
                stack.append((DrawingPsdGroup(id:id,name:rec.name,visible:rec.visible,locked:rec.locked,opacity:rec.opacity,blendMode:blend,expanded:rec.divider==1),[]))
            case 3:
                guard let (g,items)=stack.popLast(),mask==nil,rec.mask==nil,rec.bounds.pixels==0 else{throw DrawingLayeredPsdError.invalid("Unmatched or masked PSD section divider.")}
                put(.init(folder:g,children:Array(items.reversed())))
            default:
                put(.init(layer:countPixels-1-output.count))
                output.append(DrawingPsdLayer(name:rec.name,left:rec.bounds.left,top:rec.bounds.top,raster:raster,visible:rec.visible,locked:rec.locked,opacity:rec.opacity,blendMode:rec.blend,groups:stack.map{$0.0.name},mask:mask,clipping:rec.clipping,alphaLock:rec.transparencyProtected && !rec.locked))
            }
        }
        try check(stack.isEmpty,"Unbalanced PSD groups.");let bottom=Array(output.reversed()),tree=Array(root.reversed());try validateTree(tree,bottom)
        return DrawingLayeredPsd(width:w,height:h,layers:bottom,tree:tree)
    }
    private static func validateTree(_ nodes:[DrawingPsdNode],_ layers:[DrawingPsdLayer])throws{
        var index=0,ids=Set<Int>()
        func visit(_ items:[DrawingPsdNode],_ depth:Int)throws{try check(depth<=12);var base=false
            for n in items{if let g=n.folder{
                try check(n.layer==nil && ids.insert(g.id).inserted && (1...Int(UInt32.max)).contains(g.id) && (1...120).contains(g.name.utf16.count) && !g.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && (0...255).contains(g.opacity) && (g.blendMode=="pass" || blendKeys[g.blendMode] != nil),"Invalid/duplicate PSD group identity or paint.")
                try visit(n.children,depth+1);base=true
            }else{try check(n.children.isEmpty && n.layer==index && index<layers.count,"PSD tree must use every pixel layer once, in stacking order.")
                let l=layers[index];index+=1;try check(!l.locked || !l.alphaLock);try check(!l.clipping || base,"PSD clipping crosses a folder boundary or lacks its own sibling base.");if !l.clipping{base=true}}}}
        try visit(nodes,0);try check(index==layers.count)
    }
    /// Validate the real editable source stack before optional synthetic PSD paper can mask an orphan clip.
    static func validatedSourceLayers(_ document:DrawingDocument)throws->[DrawingLayer]{
        let frame=document.activeFrame,folders=frame.layerFolders ?? []
        func flatten(_ nodes:[AdvancedLayerNode])->[DrawingLayer]{nodes.flatMap{node in if let id=node.layerId{return frame.layers.filter{$0.id==id}};return flatten(node.children)}}
        let ordered=flatten(AdvancedLayerTree.nodes(frame));try check(ordered.count==frame.layers.count,"The drawing's layer hierarchy is invalid.")
        if !folders.isEmpty{_=try sourceTree(document,ordered,paper:0);return ordered}
        let metadata=ordered.map{l in DrawingPsdLayer(name:l.name,locked:l.locked,groups:l.folderId != nil ? AdvancedLayerTree.ancestors(l.folderId,folders:folders).reversed().map{$0.name}:(l.group.isEmpty ? []:l.group.components(separatedBy:" / ")),clipping:l.clippingMask==true,alphaLock:l.alphaLock==true)}
        try validateClips(metadata);return ordered
    }
    private static let idPrefix="00000000-0000-4000-8000-0000"
    private static func nativeID(_ i:Int)->String{idPrefix+String(format:"%08llx",Int64(i))}
    static func sourceTree(_ document:DrawingDocument,_ ordered:[DrawingLayer],paper:Int)throws->[DrawingPsdNode]?{
        let frame=document.activeFrame,folders=frame.layerFolders ?? [];if folders.isEmpty{return nil};try check(paper==0 || paper==1)
        var ids=[String:Int](),taken=Set<Int>();let sorted=folders.sorted{$0.id<$1.id}
        for f in sorted where f.id.hasPrefix(idPrefix){if let v=Int(f.id.suffix(8),radix:16),v != 0,taken.insert(v).inserted{ids[f.id]=v}}
        for f in sorted where ids[f.id]==nil{var v:UInt32=2166136261;for b in f.id.utf8{v=(v ^ UInt32(b)) &* 16777619};while v==0 || !taken.insert(Int(v)).inserted{v &+= 1};ids[f.id]=Int(v)}
        let by=Dictionary(uniqueKeysWithValues:folders.map{($0.id,$0)}),pos=Dictionary(uniqueKeysWithValues:ordered.enumerated().map{($0.element.id,$0.offset+paper)})
        func visit(_ nodes:[AdvancedLayerNode])throws->[DrawingPsdNode]{try nodes.map{n in
            if let id=n.layerId,let i=pos[id]{let l=ordered[i-paper];try check(l.folderId != nil || l.group.isEmpty,"Mixed legacy path-only groups and native folders need conversion before PSD export.");return .init(layer:i)}
            guard let id=n.folderId,let f=by[id],let lid=ids[id] else{throw DrawingLayeredPsdError.invalid("Invalid native folder ID.")}
            return .init(folder:DrawingPsdGroup(id:lid,name:f.name,visible:f.visible,locked:f.locked,opacity:Int((f.opacity*255).rounded()),blendMode:f.blendMode,expanded:f.collapsed != true),children:try visit(n.children))}}
        let tree=(paper==1 ? [DrawingPsdNode(layer:0)]:[])+(try visit(AdvancedLayerTree.nodes(frame)))
        let meta=(paper==1 ? [DrawingPsdLayer(name:"Canvas paper")]:[])+ordered.map{DrawingPsdLayer(name:$0.name,locked:$0.locked,clipping:$0.clippingMask==true,alphaLock:$0.alphaLock==true)}
        try validateTree(tree,meta);return tree
    }
    static func importFolders(_ doc:DrawingLayeredPsd)throws->(folders:[AdvancedLayerFolder],parents:[String?]){
        var folders=[AdvancedLayerFolder](),parents=[String?](repeating:nil,count:doc.layers.count),leaves=0,all=[DrawingPsdGroup](),legacy=false,ambiguous=false,paths=Set<[String]>()
        func normalChildren(_ items:[DrawingPsdNode])->Bool{items.allSatisfy{n in guard let f=n.folder else{return doc.layers[n.layer!].blendMode=="normal"};return f.blendMode=="normal" || (f.blendMode=="pass" && normalChildren(n.children))}}
        func visit(_ items:[DrawingPsdNode],_ parent:String?,_ names:[String])throws{for n in items{guard let f=n.folder else{parents[n.layer!]=parent;leaves+=1;continue}
            all.append(f);let path=names+[f.name],id=nativeID(f.id);if !paths.insert(path).inserted || n.children.isEmpty{ambiguous=true}
            try check(path.count<=8 && !f.name.contains("/") && folders.count<24,"PSD group hierarchy exceeds editable folder limits.")
            if f.blendMode=="pass" && (!normalChildren(n.children) || f.opacity != 255){legacy=true}
            folders.append(.init(id:id,name:f.name,parentId:parent,visible:f.visible,locked:f.locked,opacity:Double(f.opacity)/255,blendMode:f.blendMode=="pass" ? "normal":f.blendMode,order:leaves,collapsed:f.expanded ? nil:true))
            try visit(n.children,id,path)}}
        try visit(doc.tree ?? [],nil,[])
        if legacy{try check(!ambiguous && all.allSatisfy{$0.expanded && $0.blendMode=="pass" && $0.visible && !$0.locked && $0.opacity==255},"Backdrop-dependent pass-through groups with isolated peers, metadata or duplicate names cannot be preserved. Use GDRAW or flatten in the source editor.")
            return ([],[String?](repeating:nil,count:doc.layers.count))}
        return (folders,parents)
    }
    private static func validateClips(_ layers:[DrawingPsdLayer])throws{
        var seen=Set<[String]>(),open=[String]()
        for l in layers{var common=0;while common<min(open.count,l.groups.count) && open[common]==l.groups[common]{common+=1};if common<l.groups.count{for n in (common+1)...l.groups.count{try check(seen.insert(Array(l.groups.prefix(n))).inserted,"Non-contiguous duplicate PSD group paths cannot be preserved.")}};open=l.groups}
        for (i,l) in layers.enumerated(){try check(!l.locked || !l.alphaLock,"PSD full-lock already includes transparency protection.");guard l.clipping else{continue};var base=i-1
            while base>=0 && layers[base].clipping && layers[base].groups==l.groups{base-=1}
            try check(base>=0 && !layers[base].clipping && layers[base].groups==l.groups,"PSD clipping crosses a group boundary or has no base layer.")}
    }
    private static func flattened(_ bytes:Data,_ w:Int,_ h:Int)throws->DrawingLayeredPsd{
        let raster=try DrawingPsdCodec.decode(bytes)
        try check(raster.width==w&&raster.height==h)
        return DrawingLayeredPsd(width:w,height:h,layers:[DrawingPsdLayer(name:"Background",raster:raster)],composite:raster)
    }
    private struct EncRecord {let layer:DrawingPsdLayer;var divider=0;var folder:DrawingPsdGroup?=nil}
    private static func records(_ layers:[DrawingPsdLayer],_ tree:[DrawingPsdNode]?)throws->[EncRecord]{
        if let tree{try validateTree(tree,layers);var rows=[EncRecord]();func visit(_ items:[DrawingPsdNode]){for n in items{if let g=n.folder{
            rows.append(.init(layer:.init(name:"</Layer group>"),divider:3));visit(n.children)
            rows.append(.init(layer:.init(name:g.name,visible:g.visible,locked:g.locked,opacity:g.opacity,blendMode:g.blendMode=="pass" ? "normal":g.blendMode),divider:g.expanded ? 1:2,folder:g))
        }else{rows.append(.init(layer:layers[n.layer!]))}}};visit(tree);return rows}
        try validateClips(layers);var serial=0
        func close(_ name:String)->EncRecord{serial+=1;return .init(layer:.init(name:name),divider:1,folder:.init(id:serial,name:name,blendMode:"pass"))}

        var result=[EncRecord](),current=[String]()
        for l in layers{
            var same=0;while same<min(current.count,l.groups.count)&&current[same]==l.groups[same]{same+=1}
            if current.count>same{for i in (same..<current.count).reversed(){result.append(close(current[i]))}}
            if l.groups.count>same{for _ in same..<l.groups.count{result.append(EncRecord(layer:DrawingPsdLayer(name:"</Layer group>"),divider:3))}}
            current=l.groups;result.append(EncRecord(layer:l))
        }
        for i in current.indices.reversed(){result.append(close(current[i]))}
        return result
    }
    private struct Writer {
        var data=Data()
        mutating func byte(_ v:Int){data.append(UInt8(truncatingIfNeeded:v))}
        mutating func u16(_ v:Int){byte(v>>8);byte(v)}
        mutating func i32(_ v:Int){byte(v>>24);byte(v>>16);byte(v>>8);byte(v)}
        mutating func text(_ s:String){data.append(contentsOf:s.utf8)}
        mutating func box(_ b:Bounds){i32(b.top);i32(b.left);i32(b.bottom);i32(b.right)}
        mutating func block(_ b:Data){i32(b.count);data.append(b)}
        mutating func tag(_ key:String,_ payload:Data){text("8BIM");text(key);block(payload);if payload.count%2 != 0{byte(0)}}
        mutating func name(_ v:String){let ascii=v.utf16.map{(32...126).contains($0) ? UInt8($0):63}
            byte(ascii.count);data.append(contentsOf:ascii);for _ in 0..<((4-(ascii.count+1)%4)%4){byte(0)}}
    }
    static func encode(_ doc:DrawingLayeredPsd)throws->Data{
        let w=doc.width,h=doc.height
        try check(validCanvas(w,h) && (1...24).contains(doc.layers.count),"PSD scope needs 1–24 layers, up to 4096 pixels per side and six megapixels.")
        guard let merged=doc.composite else{throw DrawingLayeredPsdError.invalid("Actual merged artwork is required for PSD export.")}
        try check(merged.isValid&&merged.width==w&&merged.height==h)
        var pixels=0
        for l in doc.layers{
            try check((1...120).contains(l.name.utf16.count)&&l.groups.count<=12&&l.groups.allSatisfy{(1...120).contains($0.utf16.count)}&&(0...255).contains(l.opacity)&&blendKeys[l.blendMode] != nil)
            if let r=l.raster{try check(r.isValid&&Bounds(left:l.left,top:l.top,right:l.left+r.width,bottom:l.top+r.height).valid(w,h));pixels+=r.width*r.height}
            if let m=l.mask{try check(m.width>0&&m.height>0&&Bounds(left:m.left,top:m.top,right:m.left+m.width,bottom:m.top+m.height).valid(w,h)&&m.values.count==m.width*m.height&&(m.outside==0||m.outside==255));pixels+=m.width*m.height}
        }
        try check(pixels<=maxPixels,"Layered PSD exceeds the bounded pixel budget; reduce layers or canvas size.")
        let flat=try records(doc.layers,doc.tree);try check(flat.count<=72,"PSD has too many group boundaries.")
        let rgba=Array(merged.rgba),transparent=stride(from:3,to:rgba.count,by:4).contains{rgba[$0]<255},count=transparent ? 4:3
        var info=Writer();info.u16(transparent ? -flat.count:flat.count)
        for rec in flat{
            let l=rec.layer,r=l.raster
            let b=Bounds(left:l.left,top:l.top,right:l.left+(r?.width ?? 0),bottom:l.top+(r?.height ?? 0))
            info.box(b);info.u16(l.mask==nil ? 4:5)
            for id in [-1,0,1,2]{info.u16(id);info.i32(2+b.pixels)}
            if let m=l.mask{info.u16(-2);info.i32(2+m.values.count)}
            info.text("8BIM");info.text(blendKeys[l.blendMode]!);info.byte(l.opacity);info.byte(l.clipping ? 1:0)
            info.byte((l.visible ? 0:2)|(l.locked || l.alphaLock ? 1:0));info.byte(0)
            var extra=Writer()
            if let m=l.mask{extra.i32(20);extra.box(Bounds(left:m.left,top:m.top,right:m.left+m.width,bottom:m.top+m.height));extra.byte(m.outside);extra.byte(0);extra.u16(0)}
            else{extra.i32(0)}
            extra.i32(0);extra.name(l.name)
            var unicode=Writer();unicode.i32(l.name.utf16.count);for c in l.name.utf16{unicode.u16(Int(c))};extra.tag("luni",unicode.data)
            if l.locked || l.alphaLock{var protect=Writer();protect.i32(l.locked && rec.folder != nil ? Int(Int32.min) : (l.locked ? 7:1));extra.tag("lspf",protect.data)}
            if let g=rec.folder{var id=Writer();id.i32(g.id);extra.tag("lyid",id.data)}
            if rec.divider != 0{var dir=Writer();dir.i32(rec.divider);if let g=rec.folder{dir.text("8BIM");dir.text(g.blendMode=="pass" ? "pass":blendKeys[g.blendMode]!);dir.i32(0)};extra.tag("lsct",dir.data)}
            info.block(extra.data)
        }
        for rec in flat{
            let l=rec.layer
            let r=l.raster,n=(r?.width ?? 0)*(r?.height ?? 0)
            let bytes=r.map{Array($0.rgba)}
            for c in [3,0,1,2]{info.u16(0);if let bytes=bytes{info.data.append(contentsOf:(0..<n).map{bytes[$0*4+c]})}}
            if let m=l.mask{info.u16(0);info.data.append(m.values)}
        }
        if info.data.count%2 != 0{info.byte(0)}
        var outer=Writer();outer.block(info.data);outer.i32(0)
        var out=Writer();out.text("8BPS");out.u16(1);for _ in 0..<6{out.byte(0)};out.u16(count);out.i32(h);out.i32(w);out.u16(8);out.u16(3)
        out.i32(0);out.i32(0);out.block(outer.data);out.u16(0)
        for c in 0..<count{
            var plane=[UInt8](repeating:0,count:w*h)
            for j in 0..<plane.count{let a=Int(rgba[j*4+3]),v=Int(rgba[j*4+c]);plane[j]=UInt8(c==3 ? a:(transparent ? (v*a+255*(255-a)+127)/255:v))}
            out.data.append(contentsOf:plane)
        }
        try check(out.data.count<=maxBytes,"Layered PSD output exceeds 32 MB; reduce layer pixels.")
        return out.data
    }
}
