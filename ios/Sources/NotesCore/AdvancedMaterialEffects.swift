import Foundation

public struct AdvancedMaterialProfile:Equatable,Sendable,Identifiable{
    public let id,name,category,pattern,baseColor:String
    public let scaleBias,grainBias:Double
}
public enum AdvancedMaterialCatalog{
    public static let categories=["paper-canvas","natural","fabric-cloth","stone-earth","metal-industrial","wood-surface","water-sky","vintage-artistic"]
    private static func p(_ id:String,_ name:String,_ c:Int,_ pattern:String,_ color:String,_ s:Double,_ g:Double)->AdvancedMaterialProfile{
        .init(id:id,name:name,category:categories[c],pattern:pattern,baseColor:color,scaleBias:s,grainBias:g)
    }
    public static let profiles:[AdvancedMaterialProfile]=[
        p("watercolour-paper","Watercolour Paper",0,"paper","#E2C8A0",1.0,1.0),
        p("cold-pressed-paper","Cold Pressed Paper",0,"paper","#D4C8B1",1.6,0.88),
        p("hot-pressed-paper","Hot Pressed Paper",0,"paper","#F1E5D4",0.68,0.35),
        p("canvas","Canvas",0,"weave","#D4C2A2",0.94,0.76),
        p("parchment","Parchment",0,"cloud","#D5A969",1.8,0.8),
        p("rice-paper","Rice Paper",0,"fiber","#EEE4C8",0.88,0.8),
        p("leaves","Leaves",1,"leaf","#81994D",1.8,0.75),
        p("bark","Bark",1,"wood","#6E4932",1.4,1.0),
        p("moss","Moss",1,"moss","#647746",0.95,1.4),
        p("sand","Sand",1,"speckle","#D3AF7B",0.72,0.95),
        p("flower-petal","Flower Petal",1,"leaf","#DCA3BA",0.8,0.25),
        p("cotton","Cotton",2,"weave","#E1DFD3",0.68,0.65),
        p("linen","Linen",2,"weave","#BDAE8D",1.2,0.8),
        p("twill","Twill",2,"twill","#797B9D",0.84,0.65),
        p("denim","Denim",2,"twill","#476B99",0.7,1.0),
        p("velvet","Velvet",2,"fiber","#7D3B59",0.55,0.5),
        p("stone","Stone",3,"stone","#A09D91",1.27,1.1),
        p("marble","Marble",3,"marble","#D7D5D1",1.7,0.7),
        p("granite","Granite",3,"speckle","#767E83",0.67,1.4),
        p("terracotta","Terracotta",3,"stone","#B66F54",0.9,0.6),
        p("clay","Clay",3,"cloud","#9D7B67",0.85,0.7),
        p("brushed-steel","Brushed Steel",4,"brushed","#B9C4C9",0.75,0.7),
        p("brushed-gold","Brushed Gold",4,"brushed","#C6A459",1.02,0.7),
        p("oxidized-copper","Oxidized Copper",4,"moss","#639C8C",1.5,1.0),
        p("iron","Iron",4,"speckle","#70747C",0.66,1.1),
        p("wood","Wood",5,"wood","#A66E44",1.2,0.85),
        p("oak","Oak",5,"wood","#C09057",1.5,0.75),
        p("walnut","Walnut",5,"wood","#654333",0.9,0.8),
        p("bamboo","Bamboo",5,"fiber","#C0B674",1.75,0.6),
        p("cork","Cork",5,"stone","#AD8154",0.55,0.85),
        p("clouds","Clouds",6,"cloud","#A9C6E0",2.1,0.42),
        p("water-ripple","Water Ripple",6,"water","#72A7BB",1.3,0.55),
        p("ocean","Ocean",6,"water","#32698E",1.7,0.65),
        p("mist","Mist",6,"cloud","#D7DCE3",1.4,0.2),
        p("ice","Ice",6,"stone","#C7E3EC",1.4,0.45),
        p("oil-paint","Oil Paint",7,"impasto","#B58B6C",0.9,1.1),
        p("gouache","Gouache",7,"paper","#E5B6A1",1.15,0.58),
        p("aged-paper","Aged Paper",7,"marble","#C9A36F",1.33,0.65),
        p("charcoal-grain","Charcoal Grain",7,"speckle","#77726B",0.52,1.6),
        p("film-grain","Film Grain",7,"speckle","#B9B5AC",0.45,0.7)]
    public static func profile(_ id:String)->AdvancedMaterialProfile?{profiles.first{$0.id==id}}
    public static let featuredIds=["watercolour-paper","oil-paint","canvas","parchment","cotton","linen","stone","wood","leaves","clouds","marble"]
    public static let blendModes=["normal","multiply","screen","overlay","soft-light"]
}
public struct AdvancedMaterialImage:Codable,Equatable,Sendable{
    public var name:String
    public var width,height:Int
    public var pngBase64:String
    public init(name:String,width:Int,height:Int,pngBase64:String){self.name=name;self.width=width;self.height=height;self.pngBase64=pngBase64}
    public var isValid:Bool{
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,name.utf8.count<=240,(1...768).contains(width),(1...768).contains(height),
              (24...2796204).contains(pngBase64.utf8.count),let d=Data(base64Encoded:pngBase64),(33...2097152).contains(d.count) else{return false}
        let b=Array(d);func u32(_ i:Int)->Int{Int(b[i])*16777216+Int(b[i+1])*65536+Int(b[i+2])*256+Int(b[i+3])}
        guard Array(b[0..<8])==[137,80,78,71,13,10,26,10],u32(8)==13,Array(b[12..<16])==[73,72,68,82],u32(16)==width,u32(20)==height else{return false}
        var pos=8,hasData=false
        while pos+12<=b.count{let n=u32(pos);guard n>=0,pos+12+n<=b.count else{return false}
            let type=String(bytes:b[(pos+4)..<(pos+8)],encoding:.ascii);var crc:UInt32=0xffffffff
            for byte in b[(pos+4)..<(pos+8+n)]{crc ^= UInt32(byte);for _ in 0..<8{crc=(crc>>1)^((crc&1)==1 ? 0xedb88320:0)}}
            guard Int(crc^0xffffffff)==u32(pos+n+8)else{return false}
            if type=="IDAT",n>0{hasData=true};if type=="IEND"{return n==0&&pos+12==b.count&&hasData};pos+=12+n}
        return false
    }
}
public struct AdvancedMaterialOverlay:Codable,Equatable,Sendable{
    public var materialId:String;public var strength,scale:Double;public var blendMode:String
    public var grain,roughness,height,detail:Double;public var customImage:AdvancedMaterialImage?
    public init(materialId:String="watercolour-paper",strength:Double=0.72,scale:Double=1,blendMode:String="multiply",grain:Double=0.45,roughness:Double=0.58,height:Double=0.32,detail:Double=0.8,customImage:AdvancedMaterialImage?=nil){
        self.materialId=materialId;self.strength=strength;self.scale=scale;self.blendMode=blendMode;self.grain=grain;self.roughness=roughness;self.height=height;self.detail=detail;self.customImage=customImage}
    public var isValid:Bool{
        let validImage=materialId=="custom" ? customImage?.isValid==true:AdvancedMaterialCatalog.profile(materialId) != nil&&customImage==nil
        return validImage&&[strength,grain,roughness,height,detail].allSatisfy{$0.isFinite&&(0...1).contains($0)}&&scale.isFinite&&(0.25...4).contains(scale)&&AdvancedMaterialCatalog.blendModes.contains(blendMode)
    }
}
public struct AdvancedImageAdjustments:Codable,Equatable,Sendable{
    public var exposure,contrast,highlights,shadows,saturation,temperature,tint,clarity,detail:Double
    public init(exposure:Double=0,contrast:Double=0,highlights:Double=0,shadows:Double=0,saturation:Double=0,temperature:Double=0,tint:Double=0,clarity:Double=0,detail:Double=0){
        self.exposure=exposure;self.contrast=contrast;self.highlights=highlights;self.shadows=shadows;self.saturation=saturation;self.temperature=temperature;self.tint=tint;self.clarity=clarity;self.detail=detail}
    public var isValid:Bool{exposure.isFinite&&(-3...3).contains(exposure)&&[contrast,highlights,shadows,saturation,temperature,tint,clarity,detail].allSatisfy{$0.isFinite&&(-1...1).contains($0)}}
}
public struct AdvancedImageEffectProfile:Equatable,Sendable,Identifiable{public let id,name,category:String}
public enum AdvancedImageCatalog{
    public static let categories=["enhance","colour-grade","artistic","lighting","atmosphere","vintage","creative","ai-assist","frame","nature"]
    private static func p(_ id:String,_ name:String,_ c:Int)->AdvancedImageEffectProfile{.init(id:id,name:name,category:categories[c])}
    public static let effects:[AdvancedImageEffectProfile]=[
        p("auto-tone","Auto Tone",0),
        p("clarity","Clarity",0),
        p("detail","Detail",0),
        p("vivid","Vivid",1),
        p("cinematic","Cinematic",1),
        p("warm","Warm",1),
        p("moody","Moody",1),
        p("pastel","Pastel",1),
        p("manga-screentone","Manga Screentone",2),p("paint","Paint",2),
        p("sketch","Sketch",2),
        p("texture","Texture",2),
        p("glow","Glow",3),
        p("rays","Rays",3),
        p("hdr","HDR",3),
        p("fog","Fog",4),
        p("mist","Mist",4),
        p("haze","Haze",4),
        p("film","Film",5),
        p("grain","Grain",5),
        p("fade","Fade",5),
        p("glitch","Glitch",6),
        p("neon","Neon",6),
        p("duotone","Duotone",6),
        p("restore-learned","Learned Denoise Restore",7),
        p("vignette","Vignette",8),
        p("frame","Border Frame",8),
        p("botanical","Botanical Tone",9)]
    public static func effect(_ id:String)->AdvancedImageEffectProfile?{effects.first{$0.id==id}}
}
public struct AdvancedImageEffect:Codable,Equatable,Sendable{
    public var effectId:String;public var amount:Double;public var screenTone:AdvancedScreenTone?
    public init(effectId:String,amount:Double=1,screenTone:AdvancedScreenTone?=nil){self.effectId=effectId;self.amount=amount;self.screenTone=screenTone}
    public var isValid:Bool{(screenTone==nil || (effectId=="manga-screentone" && screenTone?.isValid==true)) && AdvancedImageCatalog.effect(effectId) != nil&&amount.isFinite&&(0...1).contains(amount)}
}
public struct AdvancedEffectStack:Codable,Equatable,Sendable{
    public var adjustments:AdvancedImageAdjustments;public var effects:[AdvancedImageEffect]
    public init(adjustments:AdvancedImageAdjustments=AdvancedImageAdjustments(),effects:[AdvancedImageEffect]=[]){self.adjustments=adjustments;self.effects=effects}
    public var isValid:Bool{adjustments.isValid&&effects.count<=12&&effects.allSatisfy{$0.isValid}}
    public var isIdentity:Bool{adjustments==AdvancedImageAdjustments()&&effects.allSatisfy{$0.amount==0}}
}
public struct AdvancedRasterResult:Equatable,Sendable{
    public let width,height:Int;public let pixels:[UInt32]
    public init(width:Int,height:Int,pixels:[UInt32]){self.width=width;self.height=height;self.pixels=pixels}
}
/// Straight ARGB local material processing. All callers must use an isolated off-main candidate.
public enum AdvancedMaterialEffects{
    private typealias RGB=(Double,Double,Double)
    private static func valid(_ p:[UInt32],_ w:Int,_ h:Int)->Bool{(1...2048).contains(w)&&(1...2048).contains(h)&&p.count==w*h}
    private static func clamp(_ x:Double)->Double{max(0,min(1,x))}
    private static func c(_ v:UInt32,_ shift:Int)->Double{Double((v >> shift)&255)/255}
    private static func pack(_ a:UInt32,_ r:Double,_ g:Double,_ b:Double)->UInt32{
        (a << 24)|(UInt32((clamp(r)*255).rounded()) << 16)|(UInt32((clamp(g)*255).rounded()) << 8)|UInt32((clamp(b)*255).rounded())}
    private static func mix(_ a:Double,_ b:Double,_ t:Double)->Double{a+(b-a)*t}
    private static func lum(_ r:Double,_ g:Double,_ b:Double)->Double{0.2126*r+0.7152*g+0.0722*b}
    private static func lum(_ v:UInt32)->Double{lum(c(v,16),c(v,8),c(v,0))}
    private static func hash(_ x:Int,_ y:Int,_ seed:Int)->Double{
        var n=UInt32(truncatingIfNeeded:x)&*0x1f123bb5 &+ UInt32(truncatingIfNeeded:y)&*0x5f356495 &+ UInt32(truncatingIfNeeded:seed)&*0x369dea0f
        n=(n^(n>>16))&*0x7feb352d;n=(n^(n>>15))&*0x846ca68b;n=n^(n>>16);return Double(n)/4294967295}
    private static func noise(_ x:Double,_ y:Double,_ s:Int)->Double{
        let i=Int(floor(x)),j=Int(floor(y)),fx=x-Double(i),fy=y-Double(j),u=fx*fx*(3-2*fx),v=fy*fy*(3-2*fy)
        let a=mix(hash(i,j,s),hash(i+1,j,s),u),b=mix(hash(i,j+1,s),hash(i+1,j+1,s),u);return mix(a,b,v)}
    private static func fractal(_ x:Double,_ y:Double,_ s:Int)->Double{0.57*noise(x,y,s)+0.28*noise(x*2.1,y*2.1,s+1)+0.15*noise(x*4.3,y*4.3,s+2)}
    private static func cellular(_ x:Double,_ y:Double)->Double{
        let i=Int(floor(x)),j=Int(floor(y));var d1=1e9,d2=1e9
        for dy in -1...1{for dx in -1...1{let px=Double(i+dx)+hash(i+dx,j+dy,15),py=Double(j+dy)+hash(i+dx,j+dy,46);let a=px-x,b=py-y,d=a*a+b*b;if d<d1{d2=d1;d1=d}else if d<d2{d2=d}}};return clamp((sqrt(d2)-sqrt(d1))*3)}
    private static func pattern(_ id:String,_ x:Double,_ y:Double)->Double{
        let n=fractal(x,y,11),pi=Double.pi,v:Double
        switch id{
        case "paper":v=0.48+0.40*(n-0.5)+0.15*(noise(x*8,y*2,51)-0.5)
        case "fiber":v=0.47+0.40*(noise(x*9,y*0.75,71)-0.5)+0.22*(n-0.5)
        case "weave":v=0.5+0.19*cos(x*pi*5)+0.16*cos(y*pi*5)+0.12*(n-0.5)
        case "twill":v=0.5+0.2*cos((x+y)*pi*4)+0.12*cos(x*pi*7)+0.16*(n-0.5)
        case "leaf":let a=0.23*cos((x+0.38*sin(y))*pi),b=0.18*abs(sin((y+0.6*abs(sin(x)))*pi*2));v=0.39+a+b+0.35*(n-0.5)
        case "moss":v=0.34+0.37*n+0.26*noise(x*8,y*8,29)
        case "speckle":v=0.25+0.62*hash(Int(floor(x*6)),Int(floor(y*6)),41)+0.13*n
        case "stone":v=0.25+0.47*cellular(x*0.8,y*0.8)+0.25*n
        case "marble":v=0.63+0.27*sin((x*0.65+y*0.8+2.1*n)*pi)+0.14*(n-0.5)
        case "brushed":v=0.375+0.25*noise(x*0.18,y*12,25)+0.17*(n-0.5)
        case "wood":let a=x*0.6+0.8*noise(x*0.6,y*0.17,53)+0.3*noise(x*3,y*0.22,54);v=0.44+0.26*sin(a*pi*2)+0.25*(n-0.5)
        case "cloud":v=0.19+0.65*n+0.15*noise(x*0.45,y*0.45,102)
        case "water":let a=0.22*sin(y*pi*2+0.9*sin(x*pi*0.7)+n),b=0.22*cos(y*pi*0.8+x*0.8);v=0.43+a+b+0.12*(n-0.5)
        case "impasto":v=0.46+0.22*sin((x+y*0.48+2*n)*pi*2)+0.36*(noise(x*2,y*6,94)-0.5)
        default:v=n}
        return clamp(v)}
    private static func blend(_ a:Double,_ b:Double,_ mode:String)->Double{
        switch mode{case "multiply":return a*b;case "screen":return 1-(1-a)*(1-b);case "overlay":return a<0.5 ? 2*a*b:1-2*(1-a)*(1-b)
        case "soft-light":return b<0.5 ? a-(1-2*b)*a*(1-a):a+(2*b-1)*(sqrt(a)-a);default:return b}}
    private static func texture(_ p:AdvancedMaterialProfile,_ x:Int,_ y:Int,_ s:AdvancedMaterialOverlay)->Double{
        let period=14*s.scale*p.scaleBias,u=Double(x)/period,v=Double(y)/period,base=pattern(p.pattern,u,v)
        let grain=(hash(x,y,121)-0.5)*s.grain*p.grainBias*0.42
        let fine=(noise(u*6,v*6,126)-0.5)*s.detail*0.30
        let emboss=(base-pattern(p.pattern,u+0.065,v+0.065))*s.height*1.4
        return clamp(0.5+(base-0.5)*(0.5+s.roughness)+grain+fine+emboss)}
    public static func materialPreview(materialId:String,size:Int=96,settings:AdvancedMaterialOverlay?=nil)->AdvancedRasterResult?{
        guard (16...256).contains(size),let p=AdvancedMaterialCatalog.profile(materialId),let color=UInt32(p.baseColor.dropFirst(),radix:16)else{return nil}
        var s=settings ?? .init(materialId:materialId);s.materialId=materialId;s.customImage=nil;guard s.isValid else{return nil}
        return .init(width:size,height:size,pixels:(0..<size*size).map{i in let k=0.52+0.85*texture(p,i%size,i/size,s);return pack(255,c(color,16)*k,c(color,8)*k,c(color,0)*k)})}
    public static func applyMaterial(pixels:inout [UInt32],width:Int,height:Int,overlay:AdvancedMaterialOverlay,customPixels:[UInt32]?=nil)->Bool{
        guard AdvancedEffectLimits.raster(width,height),pixels.count==width*height,overlay.isValid else{return false}
        let p=AdvancedMaterialCatalog.profile(overlay.materialId),custom=overlay.customImage
        if p==nil{guard let ci=custom,customPixels?.count==ci.width*ci.height else{return false}}
        if overlay.strength==0{return true};let color=p.flatMap{UInt32($0.baseColor.dropFirst(),radix:16)} ?? 0
        for i in pixels.indices{let old=pixels[i],a=old>>24;if a==0{continue};let x=i%width,y=i/width;var strength=overlay.strength;let r,g,b:Double
            if let p=p{let k=0.56+0.88*texture(p,x,y,overlay);r=clamp(c(color,16)*k);g=clamp(c(color,8)*k);b=clamp(c(color,0)*k)}
            else{guard let custom=custom,let data=customPixels else{return false};let cw=custom.width,ch=custom.height,sx=Int(floor(Double(x)/overlay.scale))%cw,sy=Int(floor(Double(y)/overlay.scale))%ch
                let t=data[sy*cw+sx];strength*=c(t,24);let k=1+(lum(t)-0.5)*overlay.roughness*0.35+(hash(x,y,121)-0.5)*overlay.grain*0.22
                let dx=(sx+1)%cw,dy=(sy+1)%ch;let shade=(lum(t)-lum(data[dy*cw+dx]))*overlay.height*0.6,detail=(hash(x,y,126)-0.5)*overlay.detail*0.12
                r=clamp(c(t,16)*k+shade+detail);g=clamp(c(t,8)*k+shade+detail);b=clamp(c(t,0)*k+shade+detail)}
            func f(_ sh:Int,_ v:Double)->Double{let o=c(old,sh);return mix(o,blend(o,v,overlay.blendMode),strength)}
            pixels[i]=pack(a,f(16,r),f(8,g),f(0,b))}
        return true}
    private static func linear(_ v:Double)->Double{v<=0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)}
    private static func srgb(_ v:Double)->Double{v<=0.0031308 ? v*12.92:1.055*pow(v,1/2.4)-0.055}
    private static func adjust(_ pixels:inout [UInt32],_ a:AdvancedImageAdjustments){
        if a==AdvancedImageAdjustments(){return};let exp=pow(2,a.exposure),table=(0..<256).map{clamp(srgb(clamp(linear(Double($0)/255)*exp)))}
        for i in pixels.indices{let v=pixels[i],alpha=v>>24;if alpha==0{continue}
            let r=table[Int((v>>16)&255)],g=table[Int((v>>8)&255)],b=table[Int(v&255)],l=lum(r,g,b)
            let shift=0.42*(a.highlights*l*l+a.shadows*(1-l)*(1-l))
            func s(_ x:Double)->Double{(x-0.5)*(1+a.contrast*0.8)+0.5+shift}
            let rr=s(r),gg=s(g),bb=s(b),gray=lum(rr,gg,bb),sat=1+a.saturation
            let red=gray+(rr-gray)*sat+a.temperature*0.12+a.tint*0.035
            let green=gray+(gg-gray)*sat-a.tint*0.10
            let blue=gray+(bb-gray)*sat-a.temperature*0.12+a.tint*0.035
            pixels[i]=pack(alpha,red,green,blue)}}
    private static func avg(_ src:[UInt32],_ w:Int,_ h:Int,_ x:Int,_ y:Int,_ radius:Int)->RGB{
        var a=0.0,r=0.0,g=0.0,b=0.0;for dy in -radius...radius{for dx in -radius...radius{let v=src[max(0,min(h-1,y+dy))*w+max(0,min(w-1,x+dx))],z=c(v,24);a+=z;r+=c(v,16)*z;g+=c(v,8)*z;b+=c(v,0)*z}}
        return a>0 ? (r/a,g/a,b/a):(0,0,0)}
    private static func detail(_ p:inout [UInt32],_ w:Int,_ h:Int,_ amount:Double,_ radius:Int){
        if amount==0{return};let src=p
        for i in p.indices{let v=src[i],a=v>>24;if a==0{continue};let z=avg(src,w,h,i%w,i/w,radius),r=c(v,16),g=c(v,8),b=c(v,0);p[i]=pack(a,r+(r-z.0)*amount,g+(g-z.1)*amount,b+(b-z.2)*amount)}}
    private static func range(_ src:[UInt32])->(Double,Double){
        var hist=Array(repeating:0,count:256),n=0;for v in src where v>>24>=128{hist[max(0,min(255,Int((lum(v)*255).rounded())))]+=1;n+=1}
        if n==0{return (0,1)};let t=Int(Double(n)*0.015);var acc=0,lo=0,hi=255
        while lo<255&&acc+hist[lo]<=t{acc+=hist[lo];lo+=1};acc=0;while hi>0&&acc+hist[hi]<=t{acc+=hist[hi];hi-=1}
        return hi-lo<16 ? (0,1):(Double(lo)/255,Double(hi)/255)}
    private static func effect(_ p:inout [UInt32],_ w:Int,_ h:Int,_ e:AdvancedImageEffect)->Bool{
        if e.amount==0{return true}
        if e.effectId=="restore-learned"{return DrawingLearnedDenoise.apply(pixels:&p,width:w,height:h,amount:e.amount)}
        if ["clarity","detail","hdr"].contains(e.effectId){detail(&p,w,h,e.amount*(e.effectId=="hdr" ? 1.35:0.8),e.effectId=="detail" ? 1:2);return true}
        // Copy only for spatial sampling. Non-spatial reads are unchanged per pixel.
        let spatial=["paint","sketch","glow","glitch","neon"].contains(e.effectId),src=spatial ? p:[]
        let ratio=e.effectId=="auto-tone" ? range(p):(0.0,1.0)
        for i in p.indices{let v=spatial ? src[i]:p[i],a=v>>24;if a==0{continue};let x=i%w,y=i/w,u=(Double(x)+0.5)/Double(w),t=(Double(y)+0.5)/Double(h)
            let r=c(v,16),g=c(v,8),b=c(v,0),l=lum(r,g,b);let rgb:RGB
            switch e.effectId{
            case "auto-tone":let d=ratio.1-ratio.0;rgb=((r-ratio.0)/d,(g-ratio.0)/d,(b-ratio.0)/d)
            case "vivid":rgb=(l+(r-l)*1.4,g*1.03+(g-l)*0.36,l+(b-l)*1.4)
            case "cinematic":rgb=(r*0.95+l*0.13,g*0.95+(1-l)*0.045,b*0.9+(1-l)*0.13)
            case "warm":rgb=(r*1.08+0.035,g*1.02+0.016,b*0.89)
            case "moody":rgb=(r*0.77+0.025,g*0.86+0.025,b*0.92+0.035)
            case "pastel":rgb=(0.22+0.72*(l+(r-l)*0.66),0.22+0.72*(l+(g-l)*0.66),0.22+0.72*(l+(b-l)*0.66))
            case "paint":let z=avg(src,w,h,x,y,2);rgb=((z.0*14).rounded(.toNearestOrEven)/14,(z.1*14).rounded(.toNearestOrEven)/14,(z.2*14).rounded(.toNearestOrEven)/14)
            case "sketch","neon":
                let dx=lum(src[y*w+min(w-1,x+1)])-lum(src[y*w+max(0,x-1)])
                let dy=lum(src[min(h-1,y+1)*w+x])-lum(src[max(0,y-1)*w+x]),edge=clamp(hypot(dx,dy)*2.3)
                if e.effectId=="sketch"{let ink=clamp(1-edge-0.32*(1-l));rgb=(ink,ink,ink)}else{rgb=(0.12*r+edge*0.95,0.11*g+edge*0.48,0.14*b+edge)}
            case "texture":let k=0.83+0.34*pattern("impasto",Double(x)/11,Double(y)/11);rgb=(r*k,g*k,b*k)
            case "glow":let z=avg(src,w,h,x,y,3);rgb=(r+(1-r)*z.0*z.0*0.5,g+(1-g)*z.1*z.1*0.5,b+(1-b)*z.2*z.2*0.5)
            case "rays":let radial=clamp(1-hypot(u-0.22,t-0.12)),angle=atan2(t-0.12,u-0.22),f=radial*radial*(0.5+0.5*cos(angle*14))*0.31;rgb=(mix(r,1,f),mix(g,0.91,f),mix(b,0.72,f))
            case "fog","mist","haze":let f:Double;switch e.effectId{case "fog":f=0.48*clamp(t+0.15+0.15*noise(u*5,t*3,21));case "mist":f=0.30*noise(u*6,t*4,22);default:f=0.17+0.11*(1-t)};rgb=(mix(r,0.82,f),mix(g,0.85,f),mix(b,0.88,f))
            case "film":rgb=(0.06+r*0.87+0.05*l,0.055+g*0.86,0.04+b*0.75)
            case "grain":let z=(hash(x,y,101)-0.5)*0.24;rgb=(r+z,g+z,b+z)
            case "fade":rgb=(0.12+r*0.78,0.11+g*0.78,0.1+b*0.77)
            case "glitch":let off=Int(floor((hash(0,y/7,67)-0.5)*Double(max(2,w/25))+0.5));func sample(_ xx:Int,_ sh:Int)->Double{let q=src[y*w+max(0,min(w-1,xx))];return q>>24==0 ? c(v,sh):c(q,sh)};rgb=(sample(x+off,16),g,sample(x-off,0))
            case "duotone":rgb=(mix(0.10,0.98,l),mix(0.15,0.76,l),mix(0.28,0.51,l))
            case "vignette":let k=1-0.62*clamp(hypot((u-0.5)*1.5,(t-0.5)*1.5));rgb=(r*k,g*k,b*k)
            case "frame":let edge=min(u,t,1-u,1-t);rgb=edge<0.045 ? (0.10,0.085,0.075):edge<0.055 ? (0.79,0.67,0.43):(r,g,b)
            case "botanical":rgb=(r*0.94+0.025,g*1.07+0.035,b*0.88+0.015)
            default:return false}
            p[i]=pack(a,mix(r,clamp(rgb.0),e.amount),mix(g,clamp(rgb.1),e.amount),mix(b,clamp(rgb.2),e.amount))}
        return true}
    public static func applyEffects(pixels:inout [UInt32],width:Int,height:Int,stack:AdvancedEffectStack,sourceWidth:Int?=nil)->Bool{
        guard AdvancedEffectLimits.allows(width,height,stack),pixels.count==width*height,(1...4096).contains(sourceWidth ?? width),stack.isValid else{return false};if stack.isIdentity{return true}
        adjust(&pixels,stack.adjustments);detail(&pixels,width,height,stack.adjustments.clarity,2);detail(&pixels,width,height,stack.adjustments.detail,1)
        for e in stack.effects{if e.effectId=="manga-screentone"{if !(e.screenTone ?? AdvancedScreenTone()).apply(pixels:&pixels,width:width,height:height,sourceWidth:sourceWidth,amount:e.amount){return false}} else if !effect(&pixels,width,height,e){return false}};return true}
    /// Actual alpha-correct 2x resample, not semantic detail generation.
    public static func upscale2x(pixels:[UInt32],width:Int,height:Int)->AdvancedRasterResult?{
        guard valid(pixels,width,height),width<=1024,height<=1024 else{return nil};let w=width*2,h=height*2
        func sample(_ x:Double,_ y:Double)->UInt32{
            let xx=max(0,min(Double(width-1),x)),yy=max(0,min(Double(height-1),y)),x0=Int(floor(xx)),y0=Int(floor(yy)),fx=xx-Double(x0),fy=yy-Double(y0)
            var a=0.0,r=0.0,g=0.0,b=0.0
            for dy in 0...1{for dx in 0...1{let v=pixels[min(height-1,y0+dy)*width+min(width-1,x0+dx)],k=(dx==0 ? 1-fx:fx)*(dy==0 ? 1-fy:fy)*c(v,24);a+=k;r+=k*c(v,16);g+=k*c(v,8);b+=k*c(v,0)}}
            return a<1e-8 ? 0:pack(UInt32((a*255).rounded()),r/a,g/a,b/a)}
        let result=(0..<w*h).map{i in sample((Double(i%w)+0.5)/2-0.5,(Double(i/w)+0.5)/2-0.5)}
        return .init(width:w,height:h,pixels:result)}
    /// Explicit masked harmonic repair, local classical algorithm, not AI semantic removal.
    public static func removeSelected(pixels:[UInt32],width:Int,height:Int,mask:[Int])->AdvancedRasterResult?{
        guard valid(pixels,width,height),mask.count==pixels.count,mask.allSatisfy({(0...255).contains($0)})else{return nil}
        let n=pixels.count,selected=mask.indices.filter{mask[$0]>0};guard !selected.isEmpty,selected.count<n,selected.count<=min(120000,max(1,n/4))else{return nil}
        func neighbors(_ i:Int,_ fn:(Int)->Void){let x=i%width,y=i/width;if x>0{fn(i-1)};if x+1<width{fn(i+1)};if y>0{fn(i-width)};if y+1<height{fn(i+width)}}
        var owner=Array(repeating:-1,count:n),queue=[Int](),head=0;queue.reserveCapacity(selected.count)
        for i in selected{neighbors(i){j in if mask[j]==0&&owner[i]==(-1){owner[i]=j;queue.append(i)}}}
        while head<queue.count{let i=queue[head];head+=1;neighbors(i){j in if mask[j]>0&&owner[j]==(-1){owner[j]=owner[i];queue.append(j)}}}
        guard queue.count==selected.count else{return nil}
        func premul(_ v:UInt32)->[Double]{let a=c(v,24);return [a,c(v,16)*a,c(v,8)*a,c(v,0)*a]}
        var index=Array(repeating:-1,count:n);for(j,i) in selected.enumerated(){index[i]=j}
        var current=selected.map{premul(pixels[owner[$0]])}
        for _ in 0..<24{var next=Array(repeating:[0.0,0.0,0.0,0.0],count:selected.count)
            for(j,i) in selected.enumerated(){var num=0;neighbors(i){k in let v=index[k]>=0 ? current[index[k]]:premul(pixels[k]);num+=1;for ch in 0..<4{next[j][ch]+=v[ch]}}
                if num>0{for ch in 0..<4{next[j][ch]/=Double(num)}}};current=next}
        var result=pixels;for(j,i) in selected.enumerated(){let v=premul(pixels[i]),f=Double(mask[i])/255,q=(0..<4).map{mix(v[$0],current[j][$0],f)},a=q[0];result[i]=a<1e-8 ? 0:pack(UInt32((a*255).rounded()),q[1]/a,q[2]/a,q[3]/a)}
        return .init(width:width,height:height,pixels:result)}
}
