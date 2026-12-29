import Foundation

private func advancedID(_ prefix:String)->String{prefix+"."+UUID().uuidString.lowercased()}
private func validAdvancedID(_ value:String)->Bool{
    (1...100).contains(value.utf8.count)&&value.utf8.allSatisfy{byte in
        (48...57).contains(byte)||(65...90).contains(byte)||(97...122).contains(byte)||[45,46,95].contains(byte)
    }
}
private func finiteBrush(_ value:Double,_ low:Double,_ high:Double)->Bool{value.isFinite && (low...high).contains(value)}


/// Portable area-filtered single channel coverage. No input photograph or URL is kept.
public struct AdvancedBrushSource:Codable,Equatable,Sendable {
    public let width,height:Int;private let alpha:Data
    private enum CodingKeys:String,CodingKey{case width,height,alpha}
    private init(width:Int,height:Int,alpha:Data){self.width=width;self.height=height;self.alpha=alpha}
    public init(from decoder:Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self),w=try c.decode(Int.self,forKey:.width),h=try c.decode(Int.self,forKey:.height)
        let raw=try c.decode(String.self,forKey:.alpha)
        guard (1...96).contains(w),(1...96).contains(h),raw.utf8.count==4*((w*h+2)/3),let b=Data(base64Encoded:raw),b.count==w*h,b.base64EncodedString()==raw,b.contains(where:{$0 != 0})else{throw DrawingGeometryError.invalid("Invalid brush source.")}
        self.init(width:w,height:h,alpha:b)
    }
    public func encode(to encoder:Encoder)throws{var c=encoder.container(keyedBy:CodingKeys.self);try c.encode(width,forKey:.width);try c.encode(height,forKey:.height);try c.encode(alpha.base64EncodedString(),forKey:.alpha)}
    public var isValid:Bool{(1...96).contains(width)&&(1...96).contains(height)&&alpha.count==width*height}
    public var coverageBytes:Data{alpha}
    public var cacheToken:String{"\(width)x\(height):"+alpha.base64EncodedString()}
    internal func sample(_ u:Double,_ v:Double,repeated:Bool)->Double{
        let side=Double(max(width,height)),dx=repeated ? u*Double(width)-0.5:(u-0.5)*side+Double(width)*0.5-0.5,dy=repeated ? v*Double(height)-0.5:(v-0.5)*side+Double(height)*0.5-0.5
        let ix=Int(floor(dx)),iy=Int(floor(dy)),fx=dx-Double(ix),fy=dy-Double(iy)
        func value(_ x:Int,_ y:Int)->Double{let xx:Int,yy:Int
            if repeated{xx=(x%width+width)%width;yy=(y%height+height)%height}
            else{guard x>=0,x<width,y>=0,y<height else{return 0};xx=x;yy=y}
            return Double(alpha[yy*width+xx])/255}
        return (value(ix,iy)*(1-fx)+value(ix+1,iy)*fx)*(1-fy)+(value(ix,iy+1)*(1-fx)+value(ix+1,iy+1)*fx)*fy
    }
    /// True uses silhouette alpha. False uses alpha times inverse luminance, so white paper disappears.
    public static func fromPixels(_ pixels:[UInt32],width:Int,height:Int,useAlpha:Bool=false)throws->Self{
        guard AdvancedEffectLimits.raster(width,height),pixels.count==width*height else{throw DrawingGeometryError.invalid("Image exceeds the four-megapixel brush source limit.")}
        let ratio=min(1,96/Double(max(width,height))),w=max(1,Int((Double(width)*ratio).rounded())),h=max(1,Int((Double(height)*ratio).rounded()))
        var out=[UInt8](repeating:0,count:w*h)
        for y in 0..<h{for x in 0..<w{
            let x0=Double(x*width)/Double(w),x1=Double((x+1)*width)/Double(w),y0=Double(y*height)/Double(h),y1=Double((y+1)*height)/Double(h);var sum=0.0
            for j in Int(y0)..<min(height,Int(ceil(y1))){for i in Int(x0)..<min(width,Int(ceil(x1))){
                let p=pixels[j*width+i],a=Double(p>>24),r=Double((p>>16)&255),g=Double((p>>8)&255),b=Double(p&255)
                let lum=(54*r+183*g+19*b)/256,coverage=useAlpha ? a:a*(1-lum/255)
                sum+=coverage*(min(Double(i+1),x1)-max(Double(i),x0))*(min(Double(j+1),y1)-max(Double(j),y0))
            }}
            out[y*w+x]=UInt8(max(0,min(255,(sum/((x1-x0)*(y1-y0))).rounded())))
        }}
        guard out.contains(where:{$0 != 0})else{throw DrawingGeometryError.invalid("Source has no ink. Choose darker art or a nonempty alpha silhouette.")}
        return Self(width:w,height:h,alpha:Data(out))
    }
}

/// Immutable per-stroke advanced brush settings; nil on legacy artwork.
public struct AdvancedBrushSettings:Codable,Equatable,Sendable{
    public var size:Double
    public var opacity:Double
    public var flow:Double
    public var smoothing:Double
    public var spacing:Double
    public var hardness:Double
    public var roundness:Double
    public var angle:Double
    public var shape:String
    public var rotateWithStroke:Bool
    public var flipX:Bool
    public var flipY:Bool
    public var scatter:Double
    public var jitter:Double
    public var pressureSize:Double
    public var pressureOpacity:Double
    public var pressureCurve:[Double]
    public var tiltSize:Double
    public var tiltOpacity:Double
    public var tiltAngle:Double
    public var speedSize:Double
    public var speedOpacity:Double
    public var speedCurve:Double
    public var textureEnabled:Bool
    public var textureKind:String
    public var textureScale:Double
    public var textureBlend:String
    public var grainStrength:Double
    public var stabilization:Double?;public var tipSource,textureSource:AdvancedBrushSource?
    public var taper:Double?;public var pressureEnabled:Bool?
    public var hasPaperGeometry:Bool{taper != nil || pressureEnabled != nil}
    public init(size:Double=24.0,
        opacity:Double=1.0,
        flow:Double=0.92,
        smoothing:Double=0.75,
        spacing:Double=0.12,
        hardness:Double=0.62,
        roundness:Double=1.0,
        angle:Double=0.0,
        shape:String="round-soft",
        rotateWithStroke:Bool=false,
        flipX:Bool=false,
        flipY:Bool=false,
        scatter:Double=0.0,
        jitter:Double=0.0,
        pressureSize:Double=0.75,
        pressureOpacity:Double=0.35,
        pressureCurve:[Double]=[0.0,0.3333333333333333,0.6666666666666666,1.0],
        tiltSize:Double=0.35,
        tiltOpacity:Double=0.0,
        tiltAngle:Double=0.0,
        speedSize:Double=0.0,
        speedOpacity:Double=0.0,
        speedCurve:Double=1.0,
        textureEnabled:Bool=false,
        textureKind:String="paper",
        textureScale:Double=1.0,
        textureBlend:String="multiply",
        grainStrength:Double=0.0,stabilization:Double?=nil,tipSource:AdvancedBrushSource?=nil,textureSource:AdvancedBrushSource?=nil,taper:Double?=nil,pressureEnabled:Bool?=nil){
        self.size=size
        self.opacity=opacity
        self.flow=flow
        self.smoothing=smoothing
        self.spacing=spacing
        self.hardness=hardness
        self.roundness=roundness
        self.angle=angle
        self.shape=shape
        self.rotateWithStroke=rotateWithStroke
        self.flipX=flipX
        self.flipY=flipY
        self.scatter=scatter
        self.jitter=jitter
        self.pressureSize=pressureSize
        self.pressureOpacity=pressureOpacity
        self.pressureCurve=pressureCurve
        self.tiltSize=tiltSize
        self.tiltOpacity=tiltOpacity
        self.tiltAngle=tiltAngle
        self.speedSize=speedSize
        self.speedOpacity=speedOpacity
        self.speedCurve=speedCurve
        self.textureEnabled=textureEnabled
        self.textureKind=textureKind
        self.textureScale=textureScale
        self.textureBlend=textureBlend
        self.grainStrength=grainStrength;self.stabilization=stabilization;self.tipSource=tipSource;self.textureSource=textureSource;self.taper=taper;self.pressureEnabled=pressureEnabled
    }
    public var isValid:Bool{
        guard finiteBrush(size,0.5,512),finiteBrush(angle,-180,180),finiteBrush(tiltAngle,0,180),finiteBrush(speedCurve,0.25,4),
          finiteBrush(textureScale,0.2,4),spacing>=0.04,roundness>=0.05 else{return false}
        return tipSource?.isValid != false && textureSource?.isValid != false && (stabilization.map{finiteBrush($0,0,1)} ?? true) && (taper.map{finiteBrush($0,0,1)} ?? true) && [opacity,flow,smoothing,spacing,hardness,roundness,scatter,jitter,pressureSize,pressureOpacity,tiltSize,tiltOpacity,speedSize,speedOpacity,grainStrength].allSatisfy{finiteBrush($0,0,1)} &&
          AdvancedBrushCatalog.shapes.contains(shape)&&AdvancedBrushCatalog.textures.contains(textureKind)&&AdvancedBrushCatalog.textureBlends.contains(textureBlend) &&
          pressureCurve.count==4&&pressureCurve.allSatisfy{finiteBrush($0,0,1)}&&zip(pressureCurve,pressureCurve.dropFirst()).allSatisfy{$0.0<=$0.1}
    }
}
public struct AdvancedBrushProfile:Codable,Equatable,Sendable,Identifiable{
    public var id:String;public var name:String;public var category:String;public var subtitle:String;public var baseToolId:String
    public var origin:String;public var settings:AdvancedBrushSettings
    public var presetColor:String?;public var sourceBrushId:String?
    public var hasPaperPresetMetadata:Bool{presetColor != nil || sourceBrushId != nil}
    public init(id:String,name:String,category:String,subtitle:String,baseToolId:String,origin:String="built-in",settings:AdvancedBrushSettings=AdvancedBrushSettings(),presetColor:String?=nil,sourceBrushId:String?=nil){
        self.id=id;self.name=name;self.category=category;self.subtitle=subtitle;self.baseToolId=baseToolId;self.origin=origin;self.settings=settings;self.presetColor=presetColor;self.sourceBrushId=sourceBrushId
    }
    public var isValid:Bool{
        validAdvancedID(id)&&(1...120).contains(name.count)&&AdvancedBrushCatalog.categories.contains(category)&&subtitle.count<=160 &&
        DrawingCatalog.find(baseToolId)?.kind=="stroke"&&["built-in","custom","imported"].contains(origin)&&settings.isValid &&
        (presetColor.map{AdvancedColourMath.canonical($0)==$0} ?? true) && (sourceBrushId.map{validAdvancedID($0)} ?? true)
    }
}
public struct AdvancedBrushCollection:Codable,Equatable,Sendable,Identifiable{
    public var id:String;public var name:String;public var brushIds:[String]
    public init(id:String=UUID().uuidString.lowercased(),name:String,brushIds:[String]){self.id=id;self.name=name;self.brushIds=brushIds}
    public var isValid:Bool{validAdvancedID(id)&&(1...120).contains(name.count)&&(1...128).contains(brushIds.count)&&Set(brushIds).count==brushIds.count&&brushIds.allSatisfy(validAdvancedID)}
}
public enum AdvancedBrushCatalog{
    public static let paperProfileIds:Set<String> = ["advanced.paper-studio-pen","advanced.paper-fine-liner","advanced.paper-sumi-ink","advanced.paper-dry-ink","advanced.paper-felt-pen"]
    public static let categories=["Pencils & Graphite","Pens & Ink","Calligraphy","Painting","Watercolour","Oils & Acrylic","Charcoal & Chalk","Pastel","Textured","Effects","Spray & Particles","Nature","Pattern & Stamp","Custom"]
    public static let shapes=["round-soft","round-hard","square","diamond","star","grain","bristle","cloud","speckle","ring","leaf","flower","cross"]
    public static let textures=["paper","canvas","grain","fabric","chalk"]
    public static let textureBlends=["multiply","screen","overlay"]
    private static func p(_ id:String,_ name:String,_ category:String,_ subtitle:String,_ tool:String,_ settings:AdvancedBrushSettings)->AdvancedBrushProfile{
        AdvancedBrushProfile(id:"advanced."+id,name:name,category:category,subtitle:subtitle,baseToolId:tool,settings:settings)
    }
    public static let builtIns:[AdvancedBrushProfile]={
        var result:[AdvancedBrushProfile]=[]
        result.append(p("studio-pencil","Studio Pencil","Pencils & Graphite","Graphite · Versatile","pencil.graphite",AdvancedBrushSettings(size:24.0,flow:0.9,spacing:0.12,hardness:0.62,shape:"grain",pressureSize:0.78,tiltSize:0.65,textureEnabled:true,textureKind:"paper",grainStrength:0.66)))
        result.append(p("soft-sketch","Soft Sketch","Pencils & Graphite","Pencil · Smooth","pencil.sketch",AdvancedBrushSettings(size:32.0,flow:0.49,spacing:0.1,hardness:0.32,shape:"round-soft",pressureSize:0.72,tiltSize:0.55,grainStrength:0.57)))
        result.append(p("mechanical-pencil","Mechanical Pencil","Pencils & Graphite","Precise · Clean","pencil.mechanical",AdvancedBrushSettings(size:5.0,flow:1.0,spacing:0.08,hardness:0.94,shape:"round-hard",pressureSize:0.22,pressureOpacity:0.08,textureEnabled:false,grainStrength:0.0)))
        result.append(p("textured-pencil","Textured Pencil","Pencils & Graphite","Rough · Natural","pencil.graphite",AdvancedBrushSettings(size:27.0,flow:0.69,spacing:0.16,hardness:0.47,roundness:0.72,shape:"grain",textureEnabled:true,textureKind:"canvas",grainStrength:0.82)))
        result.append(p("conte-pencil","Conte Pencil","Pencils & Graphite","Grainy · Artistic","pencil.charcoal",AdvancedBrushSettings(size:21.0,flow:0.74,spacing:0.17,hardness:0.68,roundness:0.64,angle:22.0,shape:"square",textureEnabled:true,textureKind:"paper",grainStrength:0.61)))
        result.append(p("graphite-wash","Graphite Wash","Pencils & Graphite","Soft · Shaded","pencil.sketch",AdvancedBrushSettings(size:58.0,flow:0.21,spacing:0.14,hardness:0.1,roundness:0.71,shape:"round-soft",pressureOpacity:0.83,tiltSize:0.91,grainStrength:0.38)))
        result.append(p("graphite-2h","Graphite 2H","Pencils & Graphite","Fine · Firm","pencil.mechanical",AdvancedBrushSettings(size:9.0,flow:0.82,spacing:0.1,hardness:0.83,shape:"grain",pressureSize:0.31,grainStrength:0.25)))
        result.append(p("graphite-6b","Graphite 6B","Pencils & Graphite","Dark · Broad","pencil.graphite",AdvancedBrushSettings(size:36.0,flow:0.95,spacing:0.09,hardness:0.55,roundness:0.75,shape:"grain",tiltSize:0.81,grainStrength:0.46)))
        result.append(p("inking-pen","Inking Pen","Pens & Ink","Clean · Controlled","ink.fine",AdvancedBrushSettings(size:14.0,flow:1.0,spacing:0.08,hardness:0.96,shape:"round-hard",pressureSize:0.65,pressureOpacity:0.02,grainStrength:0.0)))
        result.append(p("technical-pen","Technical Pen","Pens & Ink","Uniform · Fine","ink.fine",AdvancedBrushSettings(size:6.0,flow:1.0,spacing:0.05,hardness:1.0,shape:"round-hard",pressureSize:0.0,pressureOpacity:0.0,tiltSize:0.0)))
        result.append(p("dip-nib","Dip Nib","Pens & Ink","Elastic · Tapered","ink.dip",AdvancedBrushSettings(size:19.0,flow:0.98,spacing:0.09,hardness:0.92,roundness:0.49,shape:"diamond",rotateWithStroke:true,pressureSize:0.95,speedSize:0.26)))
        result.append(p("ink-brush","Ink Brush","Pens & Ink","Sweeping · Bold","ink.brush",AdvancedBrushSettings(size:44.0,flow:0.93,spacing:0.08,hardness:0.8,roundness:0.54,shape:"bristle",rotateWithStroke:true,pressureSize:0.96,grainStrength:0.25)))
        result.append(p("broad-nib","Broad Nib","Calligraphy","Angular · Formal","ink.calligraphy",AdvancedBrushSettings(size:28.0,flow:0.99,spacing:0.09,hardness:0.94,roundness:0.19,angle:36.0,shape:"square",rotateWithStroke:false,pressureSize:0.35)))
        result.append(p("italic-nib","Italic Nib","Calligraphy","Slanted · Expressive","ink.calligraphy",AdvancedBrushSettings(size:33.0,flow:0.97,spacing:0.11,hardness:0.91,roundness:0.28,angle:-36.0,shape:"diamond",pressureSize:0.5)))
        result.append(p("brush-lettering","Brush Lettering","Calligraphy","Taper · Responsive","ink.brush",AdvancedBrushSettings(size:42.0,flow:0.96,spacing:0.07,hardness:0.86,roundness:0.47,shape:"round-hard",rotateWithStroke:true,pressureSize:1.0,speedSize:0.47)))
        result.append(p("soft-round","Soft Round","Painting","Feathered · Airy","paint.gouache",AdvancedBrushSettings(size:72.0,flow:0.92,smoothing:0.76,spacing:0.12,hardness:0.42,shape:"round-soft",rotateWithStroke:true,jitter:0.08,textureEnabled:true,textureKind:"paper",grainStrength:0.38)))
        result.append(p("opaque-round","Opaque Round","Painting","Even · Matte","paint.gouache",AdvancedBrushSettings(size:49.0,flow:0.95,spacing:0.12,hardness:0.65,shape:"round-hard",pressureSize:0.6,grainStrength:0.12)))
        result.append(p("flat-paint","Flat Paint","Painting","Flat · Sculptural","paint.acrylic",AdvancedBrushSettings(size:48.0,flow:0.91,spacing:0.13,hardness:0.83,roundness:0.45,shape:"square",rotateWithStroke:true,grainStrength:0.17)))
        result.append(p("dry-gouache","Dry Gouache","Painting","Dry · Flecked","paint.gouache",AdvancedBrushSettings(size:46.0,flow:0.54,spacing:0.19,hardness:0.57,shape:"bristle",scatter:0.08,textureEnabled:true,textureKind:"canvas",grainStrength:0.8)))
        result.append(p("watercolour-wash","Watercolour Wash","Watercolour","Translucent · Diffuse","paint.watercolour",AdvancedBrushSettings(size:84.0,flow:0.13,spacing:0.18,hardness:0.14,shape:"round-soft",pressureOpacity:0.9,textureEnabled:true,textureKind:"paper",grainStrength:0.28)))
        result.append(p("wet-on-wet","Wet-on-Wet","Watercolour","Soft · Blooming","paint.watercolour",AdvancedBrushSettings(size:92.0,flow:0.12,spacing:0.25,hardness:0.08,shape:"cloud",scatter:0.12,textureEnabled:true,textureKind:"grain",grainStrength:0.34)))
        result.append(p("dry-watercolour","Dry Watercolour","Watercolour","Broken · Granulating","paint.watercolour",AdvancedBrushSettings(size:57.0,flow:0.34,spacing:0.22,hardness:0.46,shape:"grain",textureEnabled:true,textureKind:"paper",grainStrength:0.75)))
        result.append(p("oil-paint","Oil Paint","Oils & Acrylic","Rich · Bristled","paint.oil",AdvancedBrushSettings(size:53.0,flow:0.88,spacing:0.13,hardness:0.69,roundness:0.69,shape:"bristle",rotateWithStroke:true,grainStrength:0.32)))
        result.append(p("flat-oil","Flat Oil","Oils & Acrylic","Heavy · Flat","paint.oil",AdvancedBrushSettings(size:64.0,flow:0.94,spacing:0.14,hardness:0.77,roundness:0.37,shape:"bristle",rotateWithStroke:true,grainStrength:0.25)))
        result.append(p("acrylic-edge","Acrylic Edge","Oils & Acrylic","Crisp · Opaque","paint.acrylic",AdvancedBrushSettings(size:42.0,flow:1.0,spacing:0.07,hardness:0.96,roundness:0.56,shape:"square",rotateWithStroke:true,grainStrength:0.05)))
        result.append(p("charcoal-stick","Charcoal Stick","Charcoal & Chalk","Rich · Expressive","pencil.charcoal",AdvancedBrushSettings(size:48.0,flow:0.75,spacing:0.15,hardness:0.54,roundness:0.72,shape:"grain",tiltSize:0.72,grainStrength:0.77)))
        result.append(p("compressed-charcoal","Compressed Charcoal","Charcoal & Chalk","Deep · Bold","pencil.charcoal",AdvancedBrushSettings(size:38.0,flow:0.94,spacing:0.11,hardness:0.73,roundness:0.63,shape:"square",textureEnabled:true,textureKind:"paper",grainStrength:0.57)))
        result.append(p("charcoal-grain","Charcoal Grain","Charcoal & Chalk","Dust · Rough","pencil.charcoal",AdvancedBrushSettings(size:62.0,flow:0.43,spacing:0.24,hardness:0.35,shape:"grain",scatter:0.11,textureEnabled:true,textureKind:"chalk",grainStrength:0.93)))
        result.append(p("white-chalk","Chalk Block","Charcoal & Chalk","Dusty · Broken","texture.chalk",AdvancedBrushSettings(size:55.0,flow:0.73,spacing:0.17,hardness:0.67,roundness:0.7,shape:"square",textureEnabled:true,textureKind:"chalk",grainStrength:0.81)))
        result.append(p("soft-pastel","Soft Pastel","Pastel","Velvety · Powdered","texture.chalk",AdvancedBrushSettings(size:64.0,flow:0.56,spacing:0.13,hardness:0.31,shape:"grain",textureEnabled:true,textureKind:"paper",grainStrength:0.59)))
        result.append(p("oil-pastel","Oil Pastel","Pastel","Dense · Waxy","paint.oil",AdvancedBrushSettings(size:43.0,flow:0.87,spacing:0.17,hardness:0.63,shape:"round-hard",textureEnabled:true,textureKind:"canvas",grainStrength:0.35)))
        result.append(p("canvas-grain","Canvas Grain","Textured","Woven · Tactile","texture.canvas",AdvancedBrushSettings(size:49.0,flow:0.69,spacing:0.15,hardness:0.55,shape:"round-hard",textureEnabled:true,textureKind:"canvas",textureScale:1.2,grainStrength:0.71)))
        result.append(p("paper-grain","Paper Grain","Textured","Fine · Organic","texture.paper",AdvancedBrushSettings(size:37.0,flow:0.6,spacing:0.11,hardness:0.42,shape:"grain",textureEnabled:true,textureKind:"paper",textureScale:0.8,grainStrength:0.6)))
        result.append(p("fabric-thread","Fabric Thread","Textured","Crosswoven · Fine","texture.fabric",AdvancedBrushSettings(size:46.0,flow:0.76,spacing:0.18,hardness:0.6,shape:"bristle",textureEnabled:true,textureKind:"fabric",textureScale:1.7,grainStrength:0.47)))
        result.append(p("cloud-texture","Cloud Texture","Textured","Clouded · Soft","texture.grain",AdvancedBrushSettings(size:80.0,flow:0.26,spacing:0.22,hardness:0.2,shape:"cloud",scatter:0.09,textureEnabled:true,textureKind:"grain",grainStrength:0.73)))
        result.append(p("soft-airbrush","Soft Airbrush","Spray & Particles","Mist · Smooth","paint.watercolour",AdvancedBrushSettings(size:90.0,flow:0.11,spacing:0.11,hardness:0.02,shape:"round-soft",pressureOpacity:0.9,grainStrength:0.04)))
        result.append(p("speckle-spray","Speckle Spray","Spray & Particles","Particles · Random","texture.grain",AdvancedBrushSettings(size:66.0,flow:0.62,spacing:0.36,hardness:0.82,shape:"speckle",scatter:0.32,jitter:0.48,grainStrength:0.88)))
        result.append(p("fine-dust","Fine Dust","Spray & Particles","Fine · Sparse","texture.chalk",AdvancedBrushSettings(size:63.0,flow:0.41,spacing:0.32,hardness:0.38,shape:"speckle",scatter:0.54,jitter:0.24,grainStrength:0.93)))
        result.append(p("luminous-dots","Luminous Dots","Effects","Halo · Beaded","paint.watercolour",AdvancedBrushSettings(size:55.0,flow:0.65,spacing:0.62,hardness:0.15,shape:"ring",scatter:0.15,jitter:0.26)))
        result.append(p("shimmer","Shimmer","Effects","Faceted · Sparkling","texture.grain",AdvancedBrushSettings(size:36.0,flow:0.89,spacing:0.52,hardness:0.91,shape:"star",scatter:0.2,jitter:0.63)))
        result.append(p("soft-glow","Soft Glow","Effects","Haze · Feathered","paint.watercolour",AdvancedBrushSettings(size:114.0,flow:0.09,spacing:0.21,hardness:0.04,shape:"round-soft",textureEnabled:true,textureKind:"grain",textureBlend:"screen",grainStrength:0.14)))
        result.append(p("leaf-brush","Leaf Brush","Nature","Botanical · Sprig","paint.gouache",AdvancedBrushSettings(size:46.0,flow:0.82,spacing:0.78,hardness:0.87,roundness:0.65,shape:"leaf",rotateWithStroke:true,jitter:0.18)))
        result.append(p("petal-brush","Petal Brush","Nature","Floral · Soft","paint.gouache",AdvancedBrushSettings(size:43.0,flow:0.7,spacing:0.76,hardness:0.51,roundness:0.94,shape:"flower",rotateWithStroke:true,jitter:0.33)))
        result.append(p("foliage-mist","Foliage Mist","Nature","Clustered · Organic","texture.grain",AdvancedBrushSettings(size:63.0,flow:0.42,spacing:0.41,hardness:0.49,shape:"leaf",scatter:0.42,jitter:0.79,grainStrength:0.45)))
        result.append(p("diamond-stamp","Diamond Stamp","Pattern & Stamp","Geometric · Repeat","ink.fine",AdvancedBrushSettings(size:34.0,flow:1.0,spacing:1.0,hardness:0.96,shape:"diamond",pressureSize:0.1)))
        result.append(p("star-stamp","Star Stamp","Pattern & Stamp","Decorative · Repeat","paint.acrylic",AdvancedBrushSettings(size:40.0,flow:0.97,spacing:0.95,hardness:0.96,shape:"star",rotateWithStroke:true)))
        result.append(p("cross-stamp","Cross Stamp","Pattern & Stamp","Hatched · Repeat","ink.fine",AdvancedBrushSettings(size:33.0,flow:0.91,spacing:0.91,hardness:0.92,angle:13.0,shape:"cross",pressureSize:0.1)))
        result.append(p("dotted-border","Dotted Border","Pattern & Stamp","Even · Spaced","ink.fine",AdvancedBrushSettings(size:20.0,flow:1.0,spacing:1.0,hardness:1.0,shape:"round-hard",pressureSize:0.0,pressureOpacity:0.0)))
        result.append(p("felt-marker","Felt Marker","Painting","Smooth · Firm","paint.acrylic",AdvancedBrushSettings(size:32.0,flow:0.74,spacing:0.11,hardness:0.83,roundness:0.48,angle:15.0,shape:"round-hard",grainStrength:0.04)))
        result.append(p("paper-studio-pen","Studio pen","Pens & Ink","Clean · Tapered","ink.fine",AdvancedBrushSettings(size:6.0,flow:1.0,smoothing:0.65,spacing:0.12,hardness:0.97,shape:"round-hard",pressureSize:0.75,pressureOpacity:0.02,taper:0.47)))
        result.append(p("paper-fine-liner","Fine liner","Pens & Ink","Precise · Uniform","ink.fine",AdvancedBrushSettings(size:3.0,flow:1.0,smoothing:0.56,spacing:0.06,hardness:1.0,shape:"round-hard",pressureSize:0.0,pressureOpacity:0.0,tiltSize:0.0)))
        result.append(p("paper-sumi-ink","Sumi ink","Pens & Ink","Expressive · Wet","ink.brush",AdvancedBrushSettings(size:32.0,flow:0.82,smoothing:0.70,spacing:0.10,hardness:0.64,roundness:0.58,shape:"bristle",rotateWithStroke:true,pressureSize:0.92,pressureOpacity:0.27,tiltSize:0.48,grainStrength:0.23,taper:0.81)))
        result.append(p("paper-dry-ink","Dry ink","Pens & Ink","Broken · Textured","ink.dip",AdvancedBrushSettings(size:18.0,flow:0.68,smoothing:0.56,spacing:0.17,hardness:0.82,roundness:0.74,shape:"grain",scatter:0.04,jitter:0.12,pressureSize:0.62,pressureOpacity:0.2,textureEnabled:true,textureKind:"paper",grainStrength:0.86,taper:0.30)))
        result.append(p("paper-felt-pen","Felt pen","Pens & Ink","Soft · Opaque","ink.fine",AdvancedBrushSettings(size:13.0,flow:0.94,smoothing:0.62,spacing:0.10,hardness:0.76,roundness:0.95,shape:"round-hard",pressureSize:0.16,pressureOpacity:0.08,tiltSize:0.10,taper:0.14)))
        return result
    }()
}
public struct AdvancedBrushState:Codable,Equatable,Sendable{
    public var selectedId:String;public var draftSettings:AdvancedBrushSettings?
    public var custom:[AdvancedBrushProfile];public var imported:[AdvancedBrushProfile];public var favorites:[String];public var recent:[String]
    public var collections:[AdvancedBrushCollection];public var draftSourceBrushId:String?
    public var hasPaperPresetMetadata:Bool{draftSourceBrushId != nil || (custom+imported).contains{$0.hasPaperPresetMetadata}}
    public init(selectedId:String="advanced.studio-pencil",draftSettings:AdvancedBrushSettings?=nil,custom:[AdvancedBrushProfile]=[],imported:[AdvancedBrushProfile]=[],
                favorites:[String]=[],recent:[String]=[],collections:[AdvancedBrushCollection]=[],draftSourceBrushId:String?=nil){
        self.selectedId=selectedId;self.draftSettings=draftSettings;self.custom=custom;self.imported=imported;self.favorites=favorites;self.recent=recent;self.collections=collections;self.draftSourceBrushId=draftSourceBrushId
    }
    public var hasPaperGeometry:Bool{
        if draftSettings?.hasPaperGeometry==true || (custom+imported).contains(where:{$0.settings.hasPaperGeometry}){return true}
        let references=[selectedId]+(draftSourceBrushId.map{[$0]} ?? [])+favorites+recent+collections.flatMap{$0.brushIds}
        return references.contains{AdvancedBrushCatalog.paperProfileIds.contains($0)}
    }
    public var allProfiles:[AdvancedBrushProfile]{AdvancedBrushCatalog.builtIns+custom+imported}
    public var savedSelectedProfile:AdvancedBrushProfile{allProfiles.first{$0.id==selectedId} ?? AdvancedBrushCatalog.builtIns[0]}
    public var selectedProfile:AdvancedBrushProfile{
        var p=savedSelectedProfile;p.settings=draftSettings ?? p.settings
        if let source=draftSourceBrushId.flatMap({id in allProfiles.first{$0.id==id}}){p.baseToolId=source.baseToolId;p.sourceBrushId=source.id}
        return p
    }
    public var editableCount:Int{custom.count+imported.count}
    public var isValid:Bool{
        guard editableCount<=128,custom.allSatisfy({$0.origin=="custom"&&$0.isValid}),imported.allSatisfy({$0.origin=="imported"&&$0.isValid}),
          draftSettings?.isValid != false,favorites.count<=256,recent.count<=32,collections.count<=32 else{return false}
        let ids=allProfiles.map{$0.id},set=Set(ids)
        return ids.count==set.count&&set.contains(selectedId)&&(draftSourceBrushId==nil || (draftSettings != nil && draftSourceBrushId.map{set.contains($0)}==true))&&Set(favorites).count==favorites.count&&Set(recent).count==recent.count &&
          (favorites+recent).allSatisfy{set.contains($0)}&&Set(collections.map{$0.id}).count==collections.count &&
          collections.allSatisfy{$0.isValid&&$0.brushIds.allSatisfy{set.contains($0)}}
    }
    public func selecting(_ id:String)->AdvancedBrushState?{
        guard allProfiles.contains(where:{$0.id==id})else{return nil}
        var next=self;if id != selectedId{next.draftSettings=nil;next.draftSourceBrushId=nil};next.selectedId=id
        next.recent=Array(([id]+recent.filter{$0 != id}).prefix(32));return next
    }
    public func saved(_ name:String,asNew:Bool,includeColor:Bool?=nil,selectedColor:String?=nil)->AdvancedBrushState?{
        let title=name.trimmingCharacters(in:.whitespacesAndNewlines);guard (1...120).contains(title.count)else{return nil}
        var next=self;var value=selectedProfile
        if includeColor==true{guard let c=selectedColor.flatMap({AdvancedColourMath.canonical($0)})else{return nil};value.presetColor=c}
        else if includeColor==false{value.presetColor=nil}
        if let source=draftSourceBrushId{value.sourceBrushId=source}
        else if value.sourceBrushId==nil,includeColor != nil,value.origin != "custom"{value.sourceBrushId=value.id}
        value.name=title
        if !asNew,let index=custom.firstIndex(where:{$0.id==selectedId}){next.custom[index]=value}
        else{value.id=advancedID("custom");value.category="Custom";value.origin="custom";next.custom.append(value)}
        next.selectedId=value.id;next.draftSettings=nil;next.draftSourceBrushId=nil;next.recent=Array(([value.id]+recent.filter{$0 != value.id}).prefix(32))
        return next.isValid ? next:nil
    }
    public func removing(_ id:String)->AdvancedBrushState?{
        guard (custom+imported).contains(where:{$0.id==id}),draftSourceBrushId != id || selectedId==id else{return nil}
        var next=self;next.custom.removeAll{$0.id==id};next.imported.removeAll{$0.id==id}
        next.favorites.removeAll{$0==id};next.recent.removeAll{$0==id}
        next.collections=collections.compactMap{item in var c=item;c.brushIds.removeAll{$0==id};return c.brushIds.isEmpty ? nil:c}
        if selectedId==id{next.selectedId=AdvancedBrushCatalog.builtIns[0].id;next.draftSettings=nil;next.draftSourceBrushId=nil};return next
    }
    public func addingCollection(_ name:String,brushIds:[String])->AdvancedBrushState?{
        var seen=Set<String>();var next=self
        next.collections.append(AdvancedBrushCollection(id:advancedID("set"),name:name.trimmingCharacters(in:.whitespacesAndNewlines),brushIds:brushIds.filter{seen.insert($0).inserted}))
        return next.isValid ? next:nil
    }
    public func importing(_ pack:AdvancedBrushPack)->AdvancedBrushState?{
        guard pack.isValid,editableCount+pack.profiles.count<=128 else{return nil}
        var next=self;var ids:[String:String]=[:]
        for item in pack.profiles{var p=item;p.id=advancedID("imported");p.origin="imported";ids[item.id]=p.id;next.imported.append(p)}
        for set in pack.collections{
            let members=set.brushIds.compactMap{ids[$0]};if !members.isEmpty{next.collections.append(AdvancedBrushCollection(id:advancedID("set"),name:set.name,brushIds:members))}
        }
        return next.isValid ? next:nil
    }
}
public struct AdvancedBrushPack:Codable,Equatable,Sendable{
    public var schemaVersion:Int;public var kind:String;public var profiles:[AdvancedBrushProfile];public var collections:[AdvancedBrushCollection]
    public init(schemaVersion:Int=1,kind:String="grapsee-brush-pack",profiles:[AdvancedBrushProfile],collections:[AdvancedBrushCollection]=[]){
        self.schemaVersion=schemaVersion;self.kind=kind;self.profiles=profiles;self.collections=collections
    }
    public var requiredSchemaVersion:Int{profiles.contains{$0.settings.hasPaperGeometry || $0.hasPaperPresetMetadata || AdvancedBrushCatalog.paperProfileIds.contains($0.id)} ? 2:1}
    public func normalizedSchema()->AdvancedBrushPack{var p=self;p.schemaVersion=requiredSchemaVersion;return p}
    public var isValid:Bool{
        let ids=Set(profiles.map{$0.id})
        return schemaVersion==requiredSchemaVersion&&kind=="grapsee-brush-pack"&&(1...128).contains(profiles.count)&&ids.count==profiles.count&&profiles.allSatisfy{$0.isValid} &&
            collections.count<=32&&Set(collections.map{$0.id}).count==collections.count&&collections.allSatisfy{$0.isValid&&$0.brushIds.allSatisfy{ids.contains($0)}}
    }
}
public enum AdvancedBrushCodec{
    public static let maximumPackBytes=512*1024
    public enum Failure:Error{case invalidPack,tooLarge}
    public static func encodePack(_ input:AdvancedBrushPack)throws->Data{
        guard (1...2).contains(input.schemaVersion) else{throw Failure.invalidPack}
        let pack=input.normalizedSchema()
        guard pack.isValid else{throw Failure.invalidPack}
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];let data=try encoder.encode(pack)
        guard data.count<=maximumPackBytes else{throw Failure.tooLarge};return data
    }
    public static func decodePack(_ data:Data)throws->AdvancedBrushPack{
        guard data.count<=maximumPackBytes else{throw Failure.tooLarge}
        let pack=try JSONDecoder().decode(AdvancedBrushPack.self,from:data);guard pack.isValid else{throw Failure.invalidPack};return pack
    }
}
