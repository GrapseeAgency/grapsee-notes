import Foundation

/// Only actual supplied landscape workspaces. Existing portrait routes are kept.
public enum AdvancedDrawingPage:String,CaseIterable,Identifiable,Sendable {
    case brushLibrary="brush-library",brushEditor="brush-editor",colourStudio="colour-studio"
    case layers,selection,shapes,vectorPaths="vector-paths",transform,guides,canvasPaper="canvas-paper",typography
    case materials,effects,diagrams,stylus,animation,importExport="import-export",presets
    public var id:String{rawValue}
    public var title:String{
        switch self {
        case .brushLibrary:return "Brush & Pencil Library"
        case .brushEditor:return "Advanced Brush Editor"
        case .colourStudio:return "Colour Studio"
        case .layers:return "Layers & Compositing"
        case .selection:return "Selection & Masking"
        case .shapes:return "Shapes & Geometry"
        case .vectorPaths:return "Vector Path Editor"
        case .transform:return "Transformation & Alignment"
        case .guides:return "Rulers, Grids & Perspective"
        case .canvasPaper:return "Canvas & Paper Settings"
        case .typography:return "Text & Calligraphy Studio"
        case .materials:return "Materials, Textures & Stamps"
        case .effects:return "Image Editing & Effects"
        case .diagrams:return "Diagrams & Mind Maps"
        case .stylus:return "Stylus & Gesture Settings"
        case .animation:return "Animation & Timeline"
        case .importExport:return "Import & Export Studio"
        case .presets:return "Custom Tool Presets"
        }
    }
    public var categoryIds:Set<String>{
        switch self{
        case .brushLibrary:return ["pencils","ink","painting","textured","erasing"]
        case .brushEditor:return []
        case .colourStudio:return ["colour"]
        case .layers:return ["layers"]
        case .selection:return ["selection"]
        case .shapes:return ["shapes"]
        case .vectorPaths:return ["vector"]
        case .transform:return ["transform"]
        case .guides:return ["guides"]
        case .canvasPaper:return ["canvas"]
        case .typography:return ["text"]
        case .materials:return ["materials"]
        case .effects:return ["effects"]
        case .diagrams:return ["diagrams"]
        case .stylus:return ["stylus"]
        case .animation:return ["animation"]
        case .importExport:return ["import-export"]
        case .presets:return ["presets"]
        }
    }
    public var modern:Bool{
        switch self{case .stylus,.animation,.importExport,.presets:return true;default:return false}
    }
    public static func forCategory(_ id:String?)->Self?{
        guard let id=id else{return nil};return allCases.first{ $0.categoryIds.contains(id)}
    }
}

public struct AdvancedRgb:Equatable,Sendable {
    public let red,green,blue:Int
    public init(red:Int,green:Int,blue:Int){self.red=red;self.green=green;self.blue=blue}
}
public struct AdvancedHsb:Equatable,Sendable {
    public let hue,saturation,brightness:Double
    public init(hue:Double,saturation:Double,brightness:Double){self.hue=hue;self.saturation=saturation;self.brightness=brightness}
}

public enum AdvancedColourMath {
    public static let harmonyModes=["analogous","complementary","triadic","tetradic","split"]
    public static let generatorStyles=["warm-countryside","muted-botanical","cool-coast","night-bloom","neutral-ink","vivid-illustration"]
    public static func fromHex(_ hex:String)->AdvancedRgb?{
        let s=hex.trimmingCharacters(in:.whitespacesAndNewlines)
        let raw=s.hasPrefix("#") ? String(s.dropFirst()) : s
        guard raw.utf8.count==6,raw.utf8.allSatisfy({(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}),
              let c=Int(raw,radix:16)else{return nil}
        return AdvancedRgb(red:(c>>16)&255,green:(c>>8)&255,blue:c&255)
    }
    public static func fromRGB(red:Int,green:Int,blue:Int)->String?{
        guard (0...255).contains(red),(0...255).contains(green),(0...255).contains(blue)else{return nil}
        return String(format:"#%02X%02X%02X",red,green,blue)
    }
    public static func canonical(_ hex:String)->String?{
        guard let c=fromHex(hex)else{return nil}
        return fromRGB(red:c.red,green:c.green,blue:c.blue)
    }
    private static func hueWrap(_ hue:Double)->Double{
        let h=hue.truncatingRemainder(dividingBy:360);return (h+360).truncatingRemainder(dividingBy:360)
    }
    public static func fromHSB(hue:Double,saturation:Double,brightness:Double)->String?{
        guard hue.isFinite,(0...360).contains(hue),saturation.isFinite,(0...1).contains(saturation),
            brightness.isFinite,(0...1).contains(brightness)else{return nil}
        let h=hueWrap(hue)/60
        let chroma=brightness*saturation
        let x=chroma*(1-abs(h.truncatingRemainder(dividingBy:2)-1))
        let m=brightness-chroma
        let rgb:(Double,Double,Double)
        switch Int(h){
        case 0:rgb=(chroma,x,0)
        case 1:rgb=(x,chroma,0)
        case 2:rgb=(0,chroma,x)
        case 3:rgb=(0,x,chroma)
        case 4:rgb=(x,0,chroma)
        default:rgb=(chroma,0,x)
        }
        func channel(_ c:Double)->Int{min(255,max(0,Int(((c+m)*255).rounded())))}
        return fromRGB(red:channel(rgb.0),green:channel(rgb.1),blue:channel(rgb.2))
    }
    public static func toHSB(_ hex:String)->AdvancedHsb?{
        guard let c=fromHex(hex)else{return nil}
        let r=Double(c.red)/255,g=Double(c.green)/255,b=Double(c.blue)/255
        let hi=max(r,g,b),lo=min(r,g,b),d=hi-lo
        let h:Double
        if d==0{h=0}else if hi==r{h=60*((g-b)/d)}else if hi==g{h=60*((b-r)/d+2)}else{h=60*((r-g)/d+4)}
        return AdvancedHsb(hue:hueWrap(h),saturation:hi==0 ? 0 : d/hi,brightness:hi)
    }
    private static func clamped(_ x:Double)->Double{max(0,min(1,x))}
    private static func color(_ h:Double,_ s:Double,_ v:Double)->String{
        // All paths provide finite bounded valid parameters.
        fromHSB(hue:hueWrap(h),saturation:clamped(s),brightness:clamped(v))!
    }
    private static func variation(_ value:Int)->Double{Double(max(0,min(4,value))-2)*0.06}
    public static func harmony(hex:String,mode:String,variant:Int=0)->[String]{
        guard let base=toHSB(hex),let seed=canonical(hex)else{return []}
        let kind=mode.lowercased()
        let offsets:[Double]
        switch kind{
        case "analogous":offsets=[-40,-20,0,20,40]
        case "complementary":offsets=[0,0,180,180,180]
        case "triadic":offsets=[0,120,240,120,240]
        case "tetradic":offsets=[0,90,180,270,0]
        case "split":offsets=[0,150,210,150,210]
        default:return []
        }
        let seedIndex=kind=="analogous" ? 2 : 0
        let sat=max(0.24,base.saturation),v=max(0.35,base.brightness),change=variation(variant)
        let factors:[Double]=[0.84,0.60,1,0.86,0.68],values:[Double]=[0.80,0.98,0.90,1,0.70]
        return offsets.enumerated().map { (i,off) in
            if i==seedIndex{return seed}
            return color(base.hue+off,sat*factors[i]+change,v*values[i]-change)
        }
    }
    public static func generatedPalette(seedHex:String,style:String,variant:Int=0)->[String]{
        guard let base=toHSB(seedHex)else{return []}
        let shift=Double(max(0,min(4,variant))-2)*7
        let offsets:[Double],sats:[Double],values:[Double]
        switch style{
        case "warm-countryside":
            offsets=[52,25,12,-3,-19];sats=[0.62,0.26,0.49,0.69,0.72];values=[0.44,0.93,0.85,0.78,0.60]
        case "muted-botanical":
            offsets=[20,38,55,-9,-29];sats=[0.45,0.39,0.23,0.30,0.38];values=[0.40,0.63,0.82,0.88,0.55]
        case "cool-coast":
            offsets=[135,155,180,199,225];sats=[0.48,0.37,0.22,0.38,0.48];values=[0.42,0.68,0.90,0.78,0.50]
        case "night-bloom":
            offsets=[170,195,232,275,315];sats=[0.34,0.48,0.52,0.42,0.44];values=[0.25,0.40,0.54,0.65,0.77]
        case "neutral-ink":
            offsets=[0,0,0,0,0];sats=[0.04,0.06,0.09,0.12,0.16];values=[0.12,0.30,0.52,0.74,0.92]
        case "vivid-illustration":
            offsets=[0,72,144,216,288];sats=[0.80,0.76,0.87,0.74,0.83];values=[0.92,0.84,0.90,0.76,0.89]
        default:return []
        }
        return offsets.indices.map { i in
            color(base.hue+offsets[i]+shift,clamped(sats[i]+(base.saturation-0.5)*0.14),
                clamped(values[i]+(base.brightness-0.65)*0.12))
        }
    }
    public static let libraryPalettes=[
        AdvancedPalette(id:"builtin-lexora-classic",name:"Lexora Classic",colors:["#657D5A","#9A9F69","#F3EBDD","#D9A251","#AC6042"]),
        AdvancedPalette(id:"builtin-countryside-dawn",name:"Countryside Dawn",colors:["#6C8586","#E3CCA8","#D5AB72","#BF896C","#8A666B"]),
        AdvancedPalette(id:"builtin-night-bloom",name:"Night Bloom",colors:["#85979B","#536A7A","#47425A","#684C58","#8C5556"]),
        AdvancedPalette(id:"builtin-quiet-ink",name:"Quiet Ink",colors:["#171E21","#404A47","#7B827B","#C5C1AD","#F1E9D8"]),
        AdvancedPalette(id:"builtin-botanical-gold",name:"Botanical Gold",colors:["#354B35","#6D8047","#A6A26B","#E7BC76","#C98357"]),
        AdvancedPalette(id:"builtin-paper-notebook",name:"Notebook",colors:["#FC8A98","#EE9C60","#EDBD39","#6BC49A","#4CAABD","#6799E7","#7423D1","#A780F8","#CDADF1","#9F99D3","#555699","#353361","#164368","#285C81","#3FA9C8","#75C8DB","#7DDAB8","#388A79"])
    ]
}
public struct AdvancedPalette:Codable,Equatable,Identifiable,Sendable {
    public let id:String
    public let name:String
    public let colors:[String]
    public init(id:String=UUID().uuidString.lowercased(),name:String,colors:[String]){self.id=id;self.name=name;self.colors=colors}
    public var isValid:Bool{
        let idIsAscii=id.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) ||
                [UInt8(45),UInt8(46),UInt8(95)].contains(byte)
        }
        let idValid=(1...80).contains(id.utf8.count) && idIsAscii
        let nameValid = !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.utf8.count<=240
        let colorValid=(2...18).contains(colors.count) && Set(colors).count==colors.count &&
            colors.allSatisfy{AdvancedColourMath.canonical($0)==$0}
        return idValid && nameValid && colorValid
    }
}
public struct AdvancedColourState:Codable,Equatable,Sendable {
    public let savedPalettes:[AdvancedPalette]
    public let recentColors:[String]
    public let activePaletteId:String?
    public init(savedPalettes:[AdvancedPalette]=[],recentColors:[String]=[],activePaletteId:String?=nil){
        self.savedPalettes=savedPalettes;self.recentColors=recentColors;self.activePaletteId=activePaletteId
    }
    public var isValid:Bool{
        let palettesValid=savedPalettes.count<=64 && Set(savedPalettes.map{$0.id}).count==savedPalettes.count &&
            savedPalettes.allSatisfy{$0.isValid}
        let recentValid=recentColors.count<=24 && Set(recentColors).count==recentColors.count &&
            recentColors.allSatisfy{AdvancedColourMath.canonical($0)==$0}
        let selectionValid=activePaletteId==nil || savedPalettes.contains{$0.id==activePaletteId}
        return palettesValid && recentValid && selectionValid
    }
    public func recording(_ hex:String)->Self{
        guard let c=AdvancedColourMath.canonical(hex)else{return self}
        return Self(savedPalettes:savedPalettes,recentColors:Array(([c]+recentColors.filter{$0 != c}).prefix(24)),activePaletteId:activePaletteId)
    }
    public func adding(name:String,colors:[String],id:String=UUID().uuidString.lowercased())->Self?{
        guard (2...18).contains(colors.count),savedPalettes.count<64,!savedPalettes.contains(where:{$0.id==id})else{return nil}
        let normalized=colors.compactMap{AdvancedColourMath.canonical($0)};guard normalized.count==colors.count else{return nil}
        let p=AdvancedPalette(id:id,name:name.trimmingCharacters(in:.whitespacesAndNewlines),colors:normalized)
        guard p.isValid else{return nil}
        return Self(savedPalettes:savedPalettes+[p],recentColors:recentColors,activePaletteId:id)
    }
    public func removing(_ id:String)->Self?{
        guard savedPalettes.contains(where:{$0.id==id})else{return nil}
        return Self(savedPalettes:savedPalettes.filter{$0.id != id},recentColors:recentColors,activePaletteId:activePaletteId==id ? nil:activePaletteId)
    }
    public func selecting(_ id:String)->Self?{
        guard savedPalettes.contains(where:{$0.id==id})else{return nil}
        return Self(savedPalettes:savedPalettes,recentColors:recentColors,activePaletteId:id)
    }
}
public enum AdvancedPaperSurface:String,CaseIterable,Identifiable,Sendable {
    case smooth,textured,watercolour,toned,kraft,parchment,canvas,linen
    public var id:String{rawValue}
    public var title:String{rawValue.capitalized}
    public var defaultHex:String{
        switch self{
        case .smooth:return "#F5EBD5"
        case .textured:return "#F1E2C9"
        case .watercolour:return "#E9D6B3"
        case .toned:return "#CFA772"
        case .kraft:return "#BC9057"
        case .parchment:return "#E2C48D"
        case .canvas:return "#F0E0C0"
        case .linen:return "#E9D8B5"
        }
    }
}
public struct AdvancedPaperDimensions:Equatable,Sendable {
    public let width,height:Int
    public init(width:Int,height:Int){self.width=width;self.height=height}
}
public enum AdvancedPaperPresets {
    public static let ids=["custom","a4","a3","square","16:9","4:3"]
    public static func valid(width:Int,height:Int)->Bool{
        (64...4096).contains(width)&&(64...4096).contains(height)&&Int64(width)*Int64(height)<=16_777_216
    }
    public static func fromMillimetres(width:Double,height:Double,dpi:Int)->AdvancedPaperDimensions?{
        guard width.isFinite,height.isFinite,width>0,height>0,(36...1200).contains(dpi)else{return nil}
        let w=width*Double(dpi)/25.4,h=height*Double(dpi)/25.4
        guard w.isFinite,h.isFinite,w<=4096.49,h<=4096.49 else{return nil}
        let wi=Int(w.rounded()),hi=Int(h.rounded())
        return valid(width:wi,height:hi) ? AdvancedPaperDimensions(width:wi,height:hi) : nil
    }
    public static func fromId(_ id:String,dpi:Int)->AdvancedPaperDimensions?{
        switch id{
        case "a4":return fromMillimetres(width:297,height:210,dpi:dpi)
        case "a3":return fromMillimetres(width:420,height:297,dpi:dpi)
        case "square":return AdvancedPaperDimensions(width:1080,height:1080)
        case "16:9":return AdvancedPaperDimensions(width:1920,height:1080)
        case "4:3":return AdvancedPaperDimensions(width:1600,height:1200)
        default:return nil
        }
    }
}
public enum AdvancedPaperTexture {
    private static func noise(_ x:Int,_ y:Int,_ salt:Int)->Int{
        var n=UInt32(truncatingIfNeeded:x)&*374761393
        n=n&+(UInt32(truncatingIfNeeded:y)&*668265263)
        n=n&+(UInt32(truncatingIfNeeded:salt)&*1442695041)
        n=(n^(n>>13))&*1274126177
        return Int((n^(n>>16))>>24)-128
    }
    private static func coarse(_ x:Int,_ y:Int,_ step:Int,_ side:Int,_ salt:Int)->Int{
        let cells=side/step,gx=x/step,gy=y/step,rx=x%step,ry=y%step
        let a=noise(gx%cells,gy%cells,salt),b=noise((gx+1)%cells,gy%cells,salt)
        let c=noise(gx%cells,(gy+1)%cells,salt),d=noise((gx+1)%cells,(gy+1)%cells,salt)
        let ab=a*(step-rx)*(step-ry)+b*rx*(step-ry)
        let cd=c*(step-rx)*ry+d*rx*ry
        return (ab+cd)/(step*step)
    }
    public static func tileArgb(surfaceId:String,backgroundHex:String,side:Int=128)->[UInt32]?{
        guard let surface=AdvancedPaperSurface(rawValue:surfaceId),let rgb=AdvancedColourMath.fromHex(backgroundHex),
              [64,128,256].contains(side)else{return nil}
        var result=[UInt32](repeating:0,count:side*side)
        for i in result.indices{
            let x=i%side,y=i/side
            let n=noise(x,y,1)
            let c=coarse(x,y,16,side,3)
            let m=coarse(x,y,8,side,5)
            let z:Int
            switch surface{
            case .smooth:z=0
            case .textured:z=n/10+m/20
            case .watercolour:z=c/12+m/9+n/12
            case .toned:z=c/10+n/24
            case .kraft:z=c/9+n/11+((x+y*3)%7==0 ? -9 : 2)
            case .parchment:z=c/7+m/14+n/20
            case .canvas:z=n/18+((x%4<2)==(y%4<2) ? 8 : -8)
            case .linen:z=n/18+(x%4==0 ? -11 : 2)+(y%8==0 ? -5 : 1)
            }
            let r=UInt32(max(0,min(255,rgb.red+z)))
            let g=UInt32(max(0,min(255,rgb.green+z)))
            let b=UInt32(max(0,min(255,rgb.blue+z)))
            let redBits:UInt32=r<<16
            let greenBits:UInt32=g<<8
            result[i]=(UInt32(255)<<24)|redBits|greenBits|b
        }
        return result
    }
}

/// Deterministic alpha-weighted OKLab clusters, each represented by an actual source pixel.
public enum AdvancedArtworkPalette{
    private struct Lab{let l:Double,a:Double,b:Double
        func distance(_ o:Self)->Double{(l-o.l)*(l-o.l)+(a-o.a)*(a-o.a)+(b-o.b)*(b-o.b)}
    }
    private static func linear(_ v:Double)->Double{v<=0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)}
    private static func lab(_ r:Double,_ g:Double,_ b:Double)->Lab{
        let x=linear(r/255),y=linear(g/255),z=linear(b/255)
        let l=cbrt(0.4122214708*x+0.5363325363*y+0.0514459929*z),m=cbrt(0.2119034982*x+0.6806995451*y+0.1073969566*z),s=cbrt(0.0883024619*x+0.2817188376*y+0.6299787005*z)
        return Lab(l:0.2104542553*l+0.7936177850*m-0.0040720468*s,a:1.9779984951*l-2.4285922050*m+0.4505937099*s,b:0.0259040371*l+0.7827717662*m-0.8086757660*s)
    }
    private static func index(_ p:UInt32)->Int{Int((p>>19)&31)*1024+Int((p>>11)&31)*32+Int((p>>3)&31)}
    private struct Bin{let key:Int,weight:Int64,r:Double,g:Double,b:Double,lab:Lab}
    public static func extract(_ pixels:[UInt32],width:Int,height:Int,count:Int=5)throws->[String]{
        guard (1...512).contains(width),(1...512).contains(height),pixels.count==width*height,(2...12).contains(count)else{throw DrawingGeometryError.invalid("Palette extraction needs a bounded 512-pixel artwork preview and 2–12 colors.")}
        var weights=[Int64](repeating:0,count:32768),rs=weights,gs=weights,bs=weights
        for p in pixels{let alpha=Int64(p>>24);if alpha<32{continue};let k=index(p);weights[k]+=alpha;rs[k]+=alpha*Int64((p>>16)&255);gs[k]+=alpha*Int64((p>>8)&255);bs[k]+=alpha*Int64(p&255)}
        var bins=[Bin]()
        for k in weights.indices where weights[k]>0{let w=Double(weights[k]),r=Double(rs[k])/w,g=Double(gs[k])/w,b=Double(bs[k])/w;bins.append(Bin(key:k,weight:weights[k],r:r,g:g,b:b,lab:lab(r,g,b)))}
        guard var first=bins.first else{return []};for bin in bins.dropFirst() where bin.weight>first.weight{first=bin}
        let clusters=min(count,bins.count);var centers=[first.lab]
        while centers.count<clusters{func score(_ b:Bin)->Double{centers.map{b.lab.distance($0)}.min()!*sqrt(Double(b.weight))};var best=bins[0],bestScore=score(best)
            for bin in bins.dropFirst(){let q=score(bin);if q>bestScore{best=bin;bestScore=q}};centers.append(best.lab)}
        var assignment=[Int](repeating:0,count:bins.count)
        func assign(){for i in bins.indices{let p=bins[i].lab;var c=0,d=centers[0].distance(p);for v in centers.indices.dropFirst(){let q=centers[v].distance(p);if q<d{c=v;d=q}};assignment[i]=c}}
        for _ in 0..<10{assign();var l=[Double](repeating:0,count:clusters),a=l,b=l,w=[Int64](repeating:0,count:clusters)
            for i in bins.indices{let c=assignment[i],v=bins[i],weight=Double(v.weight);w[c]+=v.weight;l[c]+=v.lab.l*weight;a[c]+=v.lab.a*weight;b[c]+=v.lab.b*weight}
            for c in centers.indices where w[c]>0{let weight=Double(w[c]);centers[c]=Lab(l:l[c]/weight,a:a[c]/weight,b:b[c]/weight)}
        };assign()
        let binByKey=Dictionary(uniqueKeysWithValues:bins.map{($0.key,$0)});var bestRgb=[Int](repeating:-1,count:32768),bestDist=[Double](repeating:.infinity,count:32768)
        for p in pixels where p>>24>=32{let rgb=Int(p&0xffffff),k=index(UInt32(rgb)),bin=binByKey[k]!
            let dr=Double((rgb>>16)&255)-bin.r,dg=Double((rgb>>8)&255)-bin.g,db=Double(rgb&255)-bin.b,d=dr*dr+dg*dg+db*db
            if d<bestDist[k] || (d==bestDist[k] && (bestRgb[k]<0 || rgb<bestRgb[k])){bestRgb[k]=rgb;bestDist[k]=d}}
        var coverage=[Int64](repeating:0,count:clusters),chosen=[Int](repeating:-1,count:clusters),score=[Double](repeating:.infinity,count:clusters)
        for i in bins.indices{let bin=bins[i],c=assignment[i],rgb=bestRgb[bin.key];coverage[c]+=bin.weight
            let d=lab(Double((rgb>>16)&255),Double((rgb>>8)&255),Double(rgb&255)).distance(centers[c])
            if d<score[c] || (d==score[c] && (chosen[c]<0 || rgb<chosen[c])){score[c]=d;chosen[c]=rgb}}
        var seen=Set<Int>()
        return centers.indices.filter{chosen[$0]>=0}.sorted{coverage[$0]==coverage[$1] ? chosen[$0]<chosen[$1]:coverage[$0]>coverage[$1]}.compactMap{let rgb=chosen[$0];return seen.insert(rgb).inserted ? String(format:"#%06X",rgb):nil}
    }
}
