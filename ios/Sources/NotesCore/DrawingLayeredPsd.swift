import Foundation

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
struct DrawingLayeredPsd: Sendable {
    let width: Int, height: Int
    var layers: [DrawingPsdLayer]
    var composite: DrawingRgbaRaster? = nil
}
enum DrawingLayeredPsdError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {if case let .invalid(message)=self{return message};return nil}
}
enum DrawingLayeredPsdCodec {
    static let maxBytes=32*1024*1024, maxSide=2048, maxPixels=6*1024*1024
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
        let mask:MaskMeta?,transparencyProtected:Bool,clipping:Bool
    }
    private static func decodePlane(_ input:Reader,_ w:Int,_ h:Int)throws->[UInt8]{
        var r=input
        try check(w>=0&&w<=maxSide&&h>=0&&h<=maxSide)
        let n=w*h,c=try r.u16()
        if c==0{try check(r.remaining==n);return try r.read(n)}
        try check(c==1,"This PSD channel uses unsupported ZIP or other compression; use Raw or PackBits RLE.")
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
        var divider=0,groupBlend="pass",lock=false,alphaLock=false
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
                let protection=try part.i32();try check([0,1,7].contains(protection),"Other partial PSD layer locking cannot be preserved.");lock=protection==7;alphaLock=protection==1
            case "iOpa":try check(try part.byte()==255,"PSD fill opacity differing from layer opacity is unsupported.")
            case "lyid","lclr","lnsr","fxrp","shmd","lyvr","clbl","infx","knko","lmgm","vmgm","tsly","lspc":break
            default:throw DrawingLayeredPsdError.invalid("PSD layer feature '\(key)' is unsupported; the original file remains unchanged.")
            }
        }
        try check(try extra.read(extra.remaining).allSatisfy{$0==0})
        try check(name.utf16.count<=120,"PSD layer name is too long.")
        guard let blend=byKey[rawBlend] ?? (divider != 0 && rawBlend=="pass" ? "normal":nil)else{throw DrawingLayeredPsdError.invalid("Unsupported PSD blend mode '\(rawBlend)'.")}
        return Record(bounds:b,channels:channels,name:name.isEmpty ? "Layer":name,blend:blend,opacity:opacity,visible:flags&2==0,locked:lock,divider:divider,groupBlend:groupBlend,mask:mask,transparencyProtected:alphaLock || flags&1 != 0,clipping:clipping==1)
    }
    static func decode(_ data:Data)throws->DrawingLayeredPsd{
        try check((26...maxBytes).contains(data.count),"PSD file exceeds the bounded 32 MB limit.")
        var r=Reader(Array(data));try check(try r.text(4)=="8BPS","Not a Photoshop PSD file.")
        try check(try r.u16()==1,"Only PSD version 1 is supported.")
        try check(try r.read(6).allSatisfy{$0==0})
        let channels=try r.u16(),h=try r.size(),w=try r.size(),depth=try r.u16(),mode=try r.u16()
        try check((3...4).contains(channels)&&depth==8&&mode==3,"Layered PSD requires 8-bit RGB/RGBA.")
        try check((1...maxSide).contains(w)&&(1...maxSide).contains(h),"PSD canvas exceeds 2048 pixels per side.")
        let c=try r.size();try r.skip(c);let i=try r.size();try r.skip(i)
        let outerLen=try r.size();var outer=try r.section(outerLen)
        if outer.remaining==0{return try flattened(data,w,h)}
        let length=try outer.size();var layers=try outer.section(length)
        if layers.remaining==0{return try flattened(data,w,h)}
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
        try check(layers.remaining<=1);try check(try layers.read(layers.remaining).allSatisfy{$0==0})
        if outer.remaining>=4{try check(try outer.size()==0,"PSD global layer masks are not supported.")}
        try check(try outer.read(outer.remaining).allSatisfy{$0==0},"Unsupported PSD global layer information.")
        var groupStack=[String](),groupCounts=[Int](),seenGroups=Set<[String]>(),output=[DrawingPsdLayer]()
        for index in records.indices.reversed(){
            let rec=records[index],(raster,mask)=decoded[index]
            switch rec.divider{
            case 1,2:
                try check(rec.visible&&rec.opacity==255 && !rec.locked && !rec.clipping && !rec.transparencyProtected && mask==nil&&rec.groupBlend=="pass","PSD groups with isolated blending, masks, hidden or partially opaque group attributes cannot be preserved.")
                try check(groupStack.count<12 && !rec.name.isEmpty);groupStack.append(rec.name);try check(seenGroups.insert(groupStack).inserted,"Duplicate PSD sibling group paths cannot be preserved.");groupCounts.append(output.count)
            case 3:try check(!groupStack.isEmpty,"Unmatched PSD group boundary.");try check(output.count>groupCounts.removeLast(),"Empty PSD groups cannot be represented in this bounded layer bridge.");groupStack.removeLast()
            default:
                output.append(DrawingPsdLayer(name:rec.name,left:rec.bounds.left,top:rec.bounds.top,raster:raster,visible:rec.visible,locked:rec.locked,opacity:rec.opacity,blendMode:rec.blend,groups:groupStack,mask:mask,clipping:rec.clipping,alphaLock:rec.transparencyProtected && !rec.locked))
            }
        }
        try check(groupStack.isEmpty&&(1...24).contains(output.count),"PSD needs 1–24 editable pixel layers and balanced groups.")
        let bottomToTop=Array(output.reversed());try validateClips(bottomToTop);return DrawingLayeredPsd(width:w,height:h,layers:bottomToTop)
    }
    /// Validate the real editable source stack before optional synthetic PSD paper can mask an orphan clip.
    static func validatedSourceLayers(_ document:DrawingDocument)throws->[DrawingLayer]{
        let frame=document.activeFrame,folders=frame.layerFolders ?? []
        func flatten(_ nodes:[AdvancedLayerNode])->[DrawingLayer]{nodes.flatMap{node in if let id=node.layerId{return frame.layers.filter{$0.id==id}};return flatten(node.children)}}
        let ordered=flatten(AdvancedLayerTree.nodes(frame));try check(ordered.count==frame.layers.count,"The drawing's layer hierarchy is invalid.")
        let metadata=ordered.map{l in DrawingPsdLayer(name:l.name,locked:l.locked,groups:l.folderId != nil ? AdvancedLayerTree.ancestors(l.folderId,folders:folders).reversed().map{$0.name}:(l.group.isEmpty ? []:l.group.components(separatedBy:" / ")),clipping:l.clippingMask==true,alphaLock:l.alphaLock==true)}
        try validateClips(metadata);return ordered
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
    private struct EncRecord {let layer:DrawingPsdLayer;var divider=0}
    private static func records(_ layers:[DrawingPsdLayer])->[EncRecord]{
        var result=[EncRecord](),current=[String]()
        for l in layers{
            var same=0;while same<min(current.count,l.groups.count)&&current[same]==l.groups[same]{same+=1}
            if current.count>same{for i in (same..<current.count).reversed(){result.append(EncRecord(layer:DrawingPsdLayer(name:current[i]),divider:1))}}
            if l.groups.count>same{for _ in same..<l.groups.count{result.append(EncRecord(layer:DrawingPsdLayer(name:"</Layer group>"),divider:3))}}
            current=l.groups;result.append(EncRecord(layer:l))
        }
        for i in current.indices.reversed(){result.append(EncRecord(layer:DrawingPsdLayer(name:current[i]),divider:1))}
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
        try check((1...maxSide).contains(w)&&(1...maxSide).contains(h)&&(1...24).contains(doc.layers.count),"PSD scope needs 1–24 layers, up to 2048 px.")
        guard let merged=doc.composite else{throw DrawingLayeredPsdError.invalid("Actual merged artwork is required for PSD export.")}
        try check(merged.isValid&&merged.width==w&&merged.height==h)
        var pixels=0
        for l in doc.layers{
            try check((1...120).contains(l.name.utf16.count)&&l.groups.count<=12&&l.groups.allSatisfy{(1...120).contains($0.utf16.count)}&&(0...255).contains(l.opacity)&&blendKeys[l.blendMode] != nil)
            if let r=l.raster{try check(r.isValid&&Bounds(left:l.left,top:l.top,right:l.left+r.width,bottom:l.top+r.height).valid(w,h));pixels+=r.width*r.height}
            if let m=l.mask{try check(m.width>0&&m.height>0&&Bounds(left:m.left,top:m.top,right:m.left+m.width,bottom:m.top+m.height).valid(w,h)&&m.values.count==m.width*m.height&&(m.outside==0||m.outside==255));pixels+=m.width*m.height}
        }
        try check(pixels<=maxPixels,"Layered PSD exceeds the bounded pixel budget; reduce layers or canvas size.")
        try validateClips(doc.layers);let flat=records(doc.layers);try check(flat.count<=72,"PSD has too many group boundaries.")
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
            if l.locked || l.alphaLock{var protect=Writer();protect.i32(l.locked ? 7:1);extra.tag("lspf",protect.data)}
            if rec.divider != 0{var dir=Writer();dir.i32(rec.divider);if rec.divider==1{dir.text("8BIM");dir.text("pass");dir.i32(0)};extra.tag("lsct",dir.data)}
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
