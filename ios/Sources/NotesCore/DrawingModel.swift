import Foundation

private func drawingID() -> String { UUID().uuidString.lowercased() }
private func validDrawingID(_ id: String) -> Bool { UUID(uuidString:id)?.uuidString.lowercased()==id }
private func validDrawingColor(_ color:String)->Bool {
    color.utf8.count==7 && color.first=="#" && color.dropFirst().utf8.allSatisfy{(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}
}
private func validNumber(_ n:Double,_ lo:Double,_ hi:Double)->Bool {n.isFinite && n>=lo && n<=hi}
public struct DrawingPoint: Codable, Equatable, Sendable {
    public var x:Double; public var y:Double; public var pressure:Double; public var tilt:Double
    public init(x:Double,y:Double,pressure:Double=1,tilt:Double=0){self.x=x;self.y=y;self.pressure=pressure;self.tilt=tilt}
    public var isValid:Bool{validNumber(x,0,1)&&validNumber(y,0,1)&&validNumber(pressure,0,1)&&validNumber(tilt,0,1)}
}
public struct DrawingGuide: Codable, Equatable, Sendable {
    public var kind:String; public var spacing:Double; public var snap:Bool
    public init(kind:String="none",spacing:Double=0.08,snap:Bool=false){self.kind=kind;self.spacing=spacing;self.snap=snap}
    public var isValid:Bool{["none","grid","ruler","perspective","isometric"].contains(kind)&&validNumber(spacing,0.01,0.5)}
}
public struct DrawingBrushPreset: Codable, Equatable, Sendable, Identifiable {
    public var id:String;public var name:String;public var toolId:String;public var color:String
    public var size:Double;public var opacity:Double;public var smoothing:Double;public var pressure:Bool;public var tilt:Bool
    public init(id:String=UUID().uuidString.lowercased(),name:String="Graphite",toolId:String="pencil.graphite",
      color:String="#748530",size:Double=12,opacity:Double=1,smoothing:Double=0.75,pressure:Bool=true,tilt:Bool=true){
        self.id=id;self.name=name;self.toolId=toolId;self.color=color;self.size=size;self.opacity=opacity;self.smoothing=smoothing;self.pressure=pressure;self.tilt=tilt
    }
    public var isValid:Bool{
        validDrawingID(id) && (1...120).contains(name.count) &&
        ["stroke","erase","blend","shape","path","stamp","fill","gradient"].contains(DrawingCatalog.find(toolId)?.kind ?? "") &&
        validDrawingColor(color)&&validNumber(size,0.5,512)&&validNumber(opacity,0,1)&&validNumber(smoothing,0,1)
    }
}
public struct DrawingObject: Codable, Equatable, Sendable, Identifiable {
    public var id:String;public var kind:String;public var toolId:String;public var points:[DrawingPoint]
    public var color:String;public var size:Double;public var opacity:Double;public var smoothing:Double
    public var shape:String;public var text:String;public var fontStyle:String;public var imageBase64:String?
    public var rotation:Double;public var scaleX:Double;public var scaleY:Double;public var secondaryColor:String;public var effect:String
    public var skewX:Double;public var skewY:Double
    public init(id:String=UUID().uuidString.lowercased(),kind:String="stroke",toolId:String="pencil.graphite",
      points:[DrawingPoint]=[],color:String="#D8D4B5",size:Double=12,opacity:Double=1,smoothing:Double=0.75,
      shape:String="",text:String="",fontStyle:String="serif",imageBase64:String?=nil,rotation:Double=0,
      scaleX:Double=1,scaleY:Double=1,secondaryColor:String="#FFFFFF",effect:String="none",skewX:Double=0,skewY:Double=0){
        self.id=id;self.kind=kind;self.toolId=toolId;self.points=points;self.color=color;self.size=size;self.opacity=opacity;self.smoothing=smoothing
        self.shape=shape;self.text=text;self.fontStyle=fontStyle;self.imageBase64=imageBase64;self.rotation=rotation
        self.scaleX=scaleX;self.scaleY=scaleY;self.secondaryColor=secondaryColor;self.effect=effect;self.skewX=skewX;self.skewY=skewY
    }
    public var isValid:Bool {
        guard validDrawingID(id),["stroke","erase","blend","shape","path","text","image","stamp","fill","gradient"].contains(kind),
          DrawingCatalog.find(toolId) != nil,!points.isEmpty,points.count<=20000,points.allSatisfy({$0.isValid}),
          validDrawingColor(color),validDrawingColor(secondaryColor),validNumber(size,0.5,512),
          validNumber(opacity,0,1),validNumber(smoothing,0,1),validNumber(rotation,-3600,3600),
          validNumber(scaleX,-16,16),validNumber(scaleY,-16,16),abs(scaleX)>=0.01,abs(scaleY)>=0.01,
          ["serif","sans","bold","italic","curve"].contains(fontStyle),validNumber(skewX,-1,1),validNumber(skewY,-1,1),abs(1-skewX*skewY)>=0.02,["none","grayscale","sepia","brightness"].contains(effect),
          text.utf16.count<=10000 else{return false}
        if kind=="image"{
            guard points.count==2,points[0].x<points[1].x,points[0].y<points[1].y,let imageBase64,Self.validImage(imageBase64) else{return false}
        } else if imageBase64 != nil{return false}
        let geometry=["line","rectangle","ellipse","triangle","polygon","arrow"]
        if kind=="shape" && (points.count != 2 || !geometry.contains(shape)){return false}
        if kind=="fill" && shape != "canvas" && (points.count != 2 || !geometry.contains(shape)){return false}
        if kind=="gradient" && points.count != 2{return false}
        if kind=="stamp" && !["leaf","flower","star","dots"].contains(shape){return false}
        if kind=="text" && text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return false}
        return true
    }
    private static func validImage(_ value:String)->Bool{
        guard (8...3*1024*1024).contains(value.utf8.count),let data=Data(base64Encoded:value),(24...2*1024*1024).contains(data.count) else{return false}
        let b=Array(data)
        func u(_ i:Int)->Int{Int(b[i])}
        func int32(_ i:Int)->Int{u(i)*16777216+u(i+1)*65536+u(i+2)*256+u(i+3)}
        if Array(b[0...7])==[137,80,78,71,13,10,26,10] {
            guard Array(b[12...15])==[73,72,68,82],(1...4096).contains(int32(16)),(1...4096).contains(int32(20)),int32(8)==13 else{return false}
            var position=8;var hasData=false;var ended=false
            while position+12<=b.count{
                let n=int32(position);guard n>=0,position+12+n<=b.count else{return false}
                let type=String(bytes:b[(position+4)..<(position+8)],encoding:.ascii)
                var crc:UInt32=0xffffffff
                for byte in b[(position+4)..<(position+8+n)]{crc ^= UInt32(byte);for _ in 0..<8{crc=(crc>>1)^((crc&1)==1 ? 0xedb88320:0)}}
                guard Int(crc ^ 0xffffffff)==int32(position+n+8) else{return false}
                if type=="IDAT",n>0{hasData=true}
                if type=="IEND"{ended=n==0 && position+12==b.count;break};position+=12+n
            };return hasData&&ended
        }
        guard u(0)==255,u(1)==216,u(b.count-2)==255,u(b.count-1)==217 else{return false}
        var p=2
        while p+4<b.count{
            guard u(p)==255 else{return false};p+=1
            while p<b.count && u(p)==255{p+=1}
            guard p<b.count else{return false}
            let marker=u(p);p+=1
            if marker==0xD9 || marker==0xDA{return false}
            if (0xD0...0xD7).contains(marker) || marker==0x01{continue}
            guard p+2<=b.count else{return false};let length=u(p)*256+u(p+1)
            guard length>=2,p+length<=b.count else{return false}
            if [0xC0,0xC1,0xC2,0xC3,0xC5,0xC6,0xC7,0xC9,0xCA,0xCB,0xCD,0xCE,0xCF].contains(marker),length>=8{
                return (1...4096).contains(u(p+3)*256+u(p+4)) && (1...4096).contains(u(p+5)*256+u(p+6))
            }
            p+=length
        }
        return false
    }
}
public struct DrawingLayer: Codable, Equatable, Sendable, Identifiable {
    public var id:String;public var name:String;public var visible:Bool;public var locked:Bool
    public var opacity:Double;public var blendMode:String;public var objects:[DrawingObject];public var group:String;public var mask:[DrawingPoint]
    public init(id:String=UUID().uuidString.lowercased(),name:String="Layer 1",visible:Bool=true,locked:Bool=false,opacity:Double=1,
      blendMode:String="normal",objects:[DrawingObject]=[],group:String="",mask:[DrawingPoint]=[]){
        self.id=id;self.name=name;self.visible=visible;self.locked=locked;self.opacity=opacity;self.blendMode=blendMode;self.objects=objects;self.group=group;self.mask=mask
    }
    public var isValid:Bool{
        validDrawingID(id)&&(1...120).contains(name.count)&&validNumber(opacity,0,1) &&
        ["normal","multiply","screen","overlay","darken","lighten"].contains(blendMode)&&group.count<=120 &&
        (mask.isEmpty || ((3...20000).contains(mask.count)&&mask.allSatisfy{$0.isValid}))&&objects.count<=4000 &&
        Set(objects.map{$0.id}).count==objects.count&&objects.allSatisfy{$0.isValid}
    }
}
public struct DrawingFrame: Codable, Equatable, Sendable, Identifiable {
    public var id:String;public var name:String;public var durationMs:Int;public var layers:[DrawingLayer]
    public init(id:String=UUID().uuidString.lowercased(),name:String="Frame 1",durationMs:Int=125,layers:[DrawingLayer]=[DrawingLayer()]){
        self.id=id;self.name=name;self.durationMs=durationMs;self.layers=layers
    }
    public var isValid:Bool{validDrawingID(id)&&(1...120).contains(name.count)&&(40...10000).contains(durationMs) &&
        (1...24).contains(layers.count)&&Set(layers.map{$0.id}).count==layers.count&&layers.allSatisfy{$0.isValid}}
}
public struct DrawingDocument: Codable, Equatable, Sendable, Identifiable {
    public var schemaVersion:Int;public var id:String;public var title:String;public var width:Int;public var height:Int
    public var background:String;public var frames:[DrawingFrame];public var activeFrameId:String;public var activeLayerId:String
    public var onionSkin:Bool;public var guide:DrawingGuide;public var paperTexture:Bool;public var presets:[DrawingBrushPreset]
    public var favorites:[String];public var recent:[String];public var brush:DrawingBrushPreset;public var secondaryColor:String
    public init(schemaVersion:Int=1,id:String=UUID().uuidString.lowercased(),title:String="Untitled Drawing",
      width:Int=1080,height:Int=1536,background:String="#181B19",frames:[DrawingFrame]=[DrawingFrame()],
      activeFrameId:String?=nil,activeLayerId:String?=nil,onionSkin:Bool=false,guide:DrawingGuide=DrawingGuide(),
      paperTexture:Bool=true,presets:[DrawingBrushPreset]=[],
      favorites:[String]=["pencil.sketch","paint.oil","texture.grain","stamp.flower"],recent:[String]=[],
      brush:DrawingBrushPreset=DrawingBrushPreset(),secondaryColor:String="#FFFFFF"){
        self.schemaVersion=schemaVersion;self.id=id;self.title=title;self.width=width;self.height=height;self.background=background;self.frames=frames
        self.activeFrameId=activeFrameId ?? frames.first?.id ?? "";self.activeLayerId=activeLayerId ?? frames.first?.layers.first?.id ?? ""
        self.onionSkin=onionSkin;self.guide=guide;self.paperTexture=paperTexture;self.presets=presets
        self.favorites=favorites;self.recent=recent;self.brush=brush;self.secondaryColor=secondaryColor
    }
    public var activeFrame:DrawingFrame{frames.first{$0.id==activeFrameId} ?? frames.first ?? DrawingFrame()}
    public var activeLayer:DrawingLayer{activeFrame.layers.first{$0.id==activeLayerId} ?? activeFrame.layers.first ?? DrawingLayer()}
    public var isValid:Bool {
        guard schemaVersion==1,validDrawingID(id),(1...240).contains(title.count),(64...4096).contains(width),(64...4096).contains(height),
          width*height<=16777216,validDrawingColor(background),validDrawingColor(secondaryColor),guide.isValid,brush.isValid,
          (1...60).contains(frames.count),Set(frames.map{$0.id}).count==frames.count,frames.allSatisfy({$0.isValid}),
          presets.count<=64,Set(presets.map{$0.id}).count==presets.count,presets.allSatisfy({$0.isValid}),
          favorites.count<=128,recent.count<=24,Set(favorites).count==favorites.count,Set(recent).count==recent.count,
          (favorites+recent).allSatisfy({DrawingCatalog.find($0) != nil}),
          let frame=frames.first(where:{$0.id==activeFrameId}),frame.layers.contains(where:{$0.id==activeLayerId}) else{return false}
        let objects=frames.flatMap{$0.layers}.flatMap{$0.objects}
        let pointCount=objects.reduce(0){$0+$1.points.count}
        let imageBytes=objects.reduce(0){$0+($1.imageBase64?.utf8.count ?? 0)}
        guard objects.count<=12000,pointCount<=180000,imageBytes<=6*1024*1024 else{return false}
        var estimated=0
        for o in objects{estimated += 512+o.points.count*120+o.text.utf8.count*6+(o.imageBase64?.utf8.count ?? 0)}
        for f in frames{for l in f.layers{estimated += 512+l.mask.count*120}}
        return estimated<=7*1024*1024
    }
}
public struct DrawingCategory: Equatable, Sendable, Identifiable {
    public let id:String;public let name:String;public let description:String
    public init(_ id:String,_ name:String,_ description:String){self.id=id;self.name=name;self.description=description}
}
public struct DrawingTool: Equatable, Sendable, Identifiable {
    public let id:String;public let name:String;public let categoryId:String;public let kind:String;public let description:String;public let family:String
    public init(_ id:String,_ name:String,_ categoryId:String,_ kind:String="action",_ description:String?=nil,_ family:String="Essential"){
        self.id=id;self.name=name;self.categoryId=categoryId;self.kind=kind;self.description=description ?? name;self.family=family
    }
}
public enum DrawingCatalog {
    public static let families=["Essential","Sketch","Inking","Painting","Textures","Artistic"]
    public static let categories:[DrawingCategory]=[DrawingCategory("pencils","Pens & Pencils","Graphite, mechanical, sketch, charcoal"),
        DrawingCategory("ink","Ink & Calligraphy","Ink pens, dip pens, brush lettering"),
        DrawingCategory("painting","Painting & Natural Media","Watercolour, oil, gouache, acrylic"),
        DrawingCategory("textured","Textured Brushes","Grain, canvas, chalk, paper, fabric"),
        DrawingCategory("erasing","Erasing & Blending","Erasers, smudge, blur, mix, soften"),
        DrawingCategory("colour","Colour Studio","Palette, swatches, harmony, gradients"),
        DrawingCategory("shapes","Shapes & Geometry","Lines, shapes, polygons, guides"),
        DrawingCategory("vector","Vector Paths","Pen tool, paths, anchors, editing"),
        DrawingCategory("selection","Selection & Masking","Select, lasso, magic, mask, refine"),
        DrawingCategory("layers","Layers & Compositing","Layers, groups, blend modes, effects"),
        DrawingCategory("transform","Transform & Alignment","Move, scale, rotate, warp, align"),
        DrawingCategory("guides","Rulers & Perspective","Ruler, grid, guide, perspective, isometric"),
        DrawingCategory("canvas","Canvas & Paper","Size, resolution, background, paper"),
        DrawingCategory("text","Text & Typography","Text, fonts, styles, curves, type design"),
        DrawingCategory("diagrams","Diagrams & Mind Maps","Flowchart, mind map, connectors, notes"),
        DrawingCategory("effects","Image Effects","Adjust, filters, tone, FX, AI enhance"),
        DrawingCategory("materials","Materials & Stamps","Stamps, stickers, patterns, materials"),
        DrawingCategory("stylus","Stylus & Gestures","Pressure, tilt, shortcuts, hand gestures"),
        DrawingCategory("animation","Animation","Frame animation, timeline, onion skin"),
        DrawingCategory("import-export","Import & Export","Import images, PSD, SVG, export & share"),
        DrawingCategory("presets","Custom Presets","Save tools, brushes, workspaces and studio presets")]
    public static let tools:[DrawingTool]=[DrawingTool("pencil.graphite","Graphite Pencil","pencils","stroke","Soft textured graphite","Sketch"),
        DrawingTool("pencil.mechanical","Mechanical Pencil","pencils","stroke","Clean fine line","Sketch"),
        DrawingTool("pencil.sketch","Sketch Pencil","pencils","stroke","Pressure-sensitive sketch","Sketch"),
        DrawingTool("pencil.charcoal","Charcoal","pencils","stroke","Broad charcoal grain","Sketch"),
        DrawingTool("ink.fine","Fine Liner","ink","stroke","Crisp ink line","Inking"),
        DrawingTool("ink.dip","Dip Pen","ink","stroke","Pressure-sensitive ink","Inking"),
        DrawingTool("ink.calligraphy","Calligraphy","ink","stroke","Angled lettering nib","Inking"),
        DrawingTool("ink.brush","Ink Brush","ink","stroke","Tapered inking brush","Inking"),
        DrawingTool("paint.watercolour","Watercolour","painting","stroke","Translucent soft paint","Painting"),
        DrawingTool("paint.oil","Oil Brush","painting","stroke","Dense paint brush","Painting"),
        DrawingTool("paint.gouache","Gouache","painting","stroke","Opaque matte paint","Painting"),
        DrawingTool("paint.acrylic","Acrylic","painting","stroke","Firm opaque line","Painting"),
        DrawingTool("texture.grain","Grain","textured","stroke","Fine speckled grain","Textures"),
        DrawingTool("texture.canvas","Canvas Brush","textured","stroke","Crosshatched canvas","Textures"),
        DrawingTool("texture.chalk","Chalk","textured","stroke","Dry chalk granules","Textures"),
        DrawingTool("texture.paper","Paper Brush","textured","stroke","Paper-grained stroke","Textures"),
        DrawingTool("texture.fabric","Fabric Brush","textured","stroke","Textile-grained stroke","Textures"),
        DrawingTool("erase.hard","Hard Eraser","erasing","erase","Clear pixels on active layer"),
        DrawingTool("erase.soft","Soft Eraser","erasing","erase","Gradually clear layer pixels"),
        DrawingTool("blend.smudge","Smudge","erasing","blend","Drag and mix actual active-layer pixels"),
        DrawingTool("blend.soften","Soften","erasing","blend","Blur nearby active-layer pixels"),
        DrawingTool("color.pick","Colour Pick","colour","pick","Sample canvas colour"),
        DrawingTool("color.palette","Palette","colour"),
        DrawingTool("color.gradient","Gradient","colour","gradient","Two-colour gradient"),
        DrawingTool("fill.solid","Fill","colour","fill","Fill a connected colour region"),
        DrawingTool("shape.line","Line","shapes","shape"),
        DrawingTool("shape.rectangle","Rectangle","shapes","shape"),
        DrawingTool("shape.ellipse","Ellipse","shapes","shape"),
        DrawingTool("shape.triangle","Triangle","shapes","shape"),
        DrawingTool("shape.polygon","Polygon","shapes","shape"),
        DrawingTool("shape.arrow","Arrow","shapes","shape"),
        DrawingTool("path.pen","Pen Path","vector","path","Editable polyline"),
        DrawingTool("path.polyline","Polyline","vector","path","Straight point joins"),
        DrawingTool("path.curve","Curve","vector","path","Smoothed editable path"),
        DrawingTool("select.rect","Rectangle Select","selection","select"),
        DrawingTool("select.lasso","Lasso","selection","select"),
        DrawingTool("select.magic","Select by Colour","selection","select","Select matching-colour objects"),
        DrawingTool("select.clear","Deselect","selection"),
        DrawingTool("select.delete","Delete Selection","selection"),
        DrawingTool("layer.manage","Layers","layers"),
        DrawingTool("layer.add","New Layer","layers"),
        DrawingTool("layer.duplicate","Duplicate Layer","layers"),
        DrawingTool("layer.delete","Remove Layer","layers"),
        DrawingTool("transform.move","Move","transform","transform"),
        DrawingTool("transform.scale","Scale","transform"),
        DrawingTool("transform.rotate","Rotate","transform"),
        DrawingTool("transform.flip","Flip","transform"),
        DrawingTool("transform.align","Align to centre","transform"),
        DrawingTool("guide.grid","Grid","guides"),
        DrawingTool("guide.ruler","Ruler","guides"),
        DrawingTool("guide.perspective","Perspective","guides"),
        DrawingTool("guide.isometric","Isometric","guides"),
        DrawingTool("guide.none","No Guide","guides"),
        DrawingTool("paper.size","Canvas Size","canvas"),
        DrawingTool("paper.background","Paper Colour","canvas"),
        DrawingTool("paper.texture","Paper Texture","canvas"),
        DrawingTool("text.insert","Text","text"),
        DrawingTool("text.serif","Serif Text","text"),
        DrawingTool("text.sans","Sans Text","text"),
        DrawingTool("text.bold","Bold Text","text"),
        DrawingTool("text.italic","Italic Text","text"),
        DrawingTool("diagram.connector","Connector","diagrams","shape"),
        DrawingTool("diagram.box","Flowchart Box","diagrams","shape"),
        DrawingTool("diagram.ellipse","Mind Map Node","diagrams","shape"),
        DrawingTool("diagram.note","Diagram Note","diagrams","shape"),
        DrawingTool("effect.grayscale","Grayscale","effects"),
        DrawingTool("effect.sepia","Sepia","effects"),
        DrawingTool("effect.brightness","Brightness","effects"),
        DrawingTool("effect.reset","Reset Effects","effects"),
        DrawingTool("stamp.leaf","Leaf Stamp","materials","stamp","Leaf motif","Artistic"),
        DrawingTool("stamp.flower","Flower Stamp","materials","stamp","Five-petal flower","Artistic"),
        DrawingTool("stamp.star","Star Stamp","materials","stamp","Five-point star","Artistic"),
        DrawingTool("stamp.dots","Dot Pattern","materials","stamp","Dot cluster","Artistic"),
        DrawingTool("stylus.pressure","Pressure Response","stylus"),
        DrawingTool("stylus.tilt","Tilt Response","stylus"),
        DrawingTool("frame.manage","Frames","animation"),
        DrawingTool("frame.add","Add Frame","animation"),
        DrawingTool("frame.duplicate","Duplicate Frame","animation"),
        DrawingTool("frame.onion","Onion Skin","animation"),
        DrawingTool("frame.play","Play Preview","animation"),
        DrawingTool("import.image","Import Image","import-export"),
        DrawingTool("export.png","Export PNG","import-export"),
        DrawingTool("export.svg","Export SVG","import-export"),
        DrawingTool("preset.save","Save Brush Preset","presets"),
        DrawingTool("preset.manage","Custom Presets","presets"),
        DrawingTool("select.mask","Mask Selection","selection","action","Clip active layer to selection","Essential"),
        DrawingTool("select.unmask","Remove Layer Mask","selection","action","Restore hidden layer pixels","Essential"),
        DrawingTool("layer.group","Layer Groups","layers","action","Group and show/hide layers","Essential"),
        DrawingTool("transform.warp","Warp / Skew","transform","action","Shear selected geometry","Essential"),
        DrawingTool("path.anchor","Edit Anchors","vector","action","Move points along an editable path","Essential"),
        DrawingTool("text.curve","Curved Text","text","action","Text on an arc","Essential"),
        DrawingTool("import.psd","Import PSD (flattened)","import-export","action","Open compatible flattened RGB PSD","Essential"),
        DrawingTool("export.psd","Export PSD (flattened)","import-export","action","Export a compatible flattened RGB PSD","Essential"),
        DrawingTool("import.project","Import Drawing Project","import-export","action","Open editable .gdraw project","Essential"),
        DrawingTool("export.project","Export Drawing Project","import-export","action","Save editable .gdraw project","Essential"),
        DrawingTool("export.gif","Export Animated GIF","import-export","action","Export actual animation frames","Essential"),
        DrawingTool("import.svg","Import SVG (supported shapes)","import-export"),DrawingTool("share.png","Share PNG","import-export"),DrawingTool("color.harmony","Colour Harmony","colour"),DrawingTool("select.all","Select All","selection")]
    private static let byId=Dictionary(uniqueKeysWithValues:tools.map{($0.id,$0)})
    public static func find(_ id:String)->DrawingTool?{byId[id]}
    private static let essentialBrushIds=["pencil.graphite","pencil.mechanical","ink.fine","ink.brush","erase.hard","erase.soft","paint.watercolour","paint.oil"]
    public static func brushTools(_ family:String)->[DrawingTool]{
        family=="Essential" ? essentialBrushIds.compactMap{find($0)}:tools.filter{$0.family==family&&["stroke","stamp","erase","blend"].contains($0.kind)}
    }
}
public enum DrawingDocumentCodec {
    public static let maximumBytes=8*1024*1024
    public enum Failure:Error{case invalidDocument,tooLarge}
    public static func encode(_ doc:DrawingDocument)throws->Data{
        guard doc.isValid else{throw Failure.invalidDocument}
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let data=try encoder.encode(doc)
        guard data.count<=maximumBytes else{throw Failure.tooLarge};return data
    }
    public static func decode(_ bytes:Data)throws->DrawingDocument{
        guard bytes.count<=maximumBytes else{throw Failure.tooLarge}
        let doc=try JSONDecoder().decode(DrawingDocument.self,from:bytes)
        guard doc.isValid else{throw Failure.invalidDocument};return doc
    }
}
public struct DrawingEngine {
    public private(set) var document:DrawingDocument
    public private(set) var toolId:String
    public var brush:DrawingBrushPreset{document.brush}
    public private(set) var preview:DrawingObject?
    public private(set) var selection:Set<String>=[]
    private var gesture:[DrawingPoint]=[]
    private var blendSample:String?
    public private(set) var selectionOutline:[DrawingPoint]=[]
    public var selectionGesture:[DrawingPoint]{DrawingCatalog.find(toolId)?.kind=="select" ? gesture:[]}
    private var past:[DrawingDocument]=[];private var future:[DrawingDocument]=[]
    public var canUndo:Bool{!past.isEmpty};public var canRedo:Bool{!future.isEmpty}
    public init(document:DrawingDocument=DrawingDocument()){
        self.document=document.isValid ? document : DrawingDocument();self.toolId=self.document.brush.toolId
    }
    public private(set) var lastError:String?
    public mutating func reportError(_ message:String){lastError=String(message.prefix(240))}
    public var displayDocument:DrawingDocument{
        guard DrawingCatalog.find(toolId)?.kind=="transform",gesture.count>=2,!selection.isEmpty,
          let first=gesture.first,let last=gesture.last else{return document}
        return translatePreview(dx:last.x-first.x,dy:last.y-first.y) ?? document
    }
    @discardableResult private mutating func commit(_ value:DrawingDocument)->Bool{
        lastError=nil
        if value==document{return true};guard value.isValid else{lastError="Drawing limit reached or this operation is outside the canvas";return false}
        let changedLayer=value.activeLayerId != document.activeLayerId || value.activeFrameId != document.activeFrameId
        past.append(document);if past.count>32{past.removeFirst()};future.removeAll()
        document=value;if changedLayer{clearSelection()}else{selection.formIntersection(Set(document.activeLayer.objects.map{$0.id}))};return true
    }
    private mutating func preferences(_ value:DrawingDocument){
        if value.brush.isValid && validDrawingColor(value.secondaryColor) && value.presets.count<=64 &&
          value.presets.allSatisfy({$0.isValid}) && value.favorites.count<=128 && value.recent.count<=24 &&
          value.frames.contains(where:{$0.id==value.activeFrameId && $0.layers.contains(where:{$0.id==value.activeLayerId})}){document=value}
    }
    private func preservePreferences(_ value:DrawingDocument)->DrawingDocument{
        var d=value;d.brush=document.brush;d.presets=document.presets;d.favorites=document.favorites
        d.recent=document.recent;d.secondaryColor=document.secondaryColor;return d
    }
    @discardableResult public mutating func replaceDocument(_ value:DrawingDocument)->Bool{
        guard value.isValid else{return false};document=value;toolId=value.brush.toolId;past.removeAll();future.removeAll();clearSelection();cancel();return true
    }
    @discardableResult public mutating func undo()->Bool{
        cancel();guard let d=past.popLast() else{return false};future.append(document);document=preservePreferences(d);clearSelection();return true
    }
    @discardableResult public mutating func redo()->Bool{
        cancel();guard let d=future.popLast() else{return false};past.append(document);document=preservePreferences(d);clearSelection();return true
    }
    @discardableResult public mutating func selectTool(_ id:String)->Bool{
        guard let tool=DrawingCatalog.find(id) else{return false};cancel()
        if tool.kind != "action"{toolId=id}
        var d=document
        if ["stroke","erase","blend","shape","path","stamp","fill","gradient"].contains(tool.kind){d.brush.toolId=id}
        d.recent=Array(([id]+d.recent.filter{$0 != id}).prefix(24));preferences(d)
        return true
    }
    @discardableResult public mutating func recordToolUse(_ id:String)->Bool{
        guard DrawingCatalog.find(id) != nil else{return false}
        var d=document;d.recent=Array(([id]+d.recent.filter{$0 != id}).prefix(24));preferences(d);return true
    }
    public mutating func setBrush(size:Double?=nil,opacity:Double?=nil,smoothing:Double?=nil,color:String?=nil,
      pressure:Bool?=nil,tilt:Bool?=nil){
        var d=document;d.brush.size=size ?? brush.size;d.brush.opacity=opacity ?? brush.opacity
        d.brush.smoothing=smoothing ?? brush.smoothing;d.brush.color=color ?? brush.color
        d.brush.pressure=pressure ?? brush.pressure;d.brush.tilt=tilt ?? brush.tilt;preferences(d)
    }
    public mutating func setSecondaryColor(_ color:String){var d=document;d.secondaryColor=color;preferences(d)}
    public mutating func toggleFavorite(_ id:String){
        guard DrawingCatalog.find(id) != nil else{return};var d=document
        if d.favorites.contains(id){d.favorites.removeAll{$0==id}}else{d.favorites.append(id)};preferences(d)
    }
    @discardableResult public mutating func savePreset(_ name:String)->Bool{
        var p=brush;p.id=drawingID();p.name=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard p.isValid,document.presets.count<64 else{return false};var d=document;d.presets.append(p);preferences(d);return true
    }
    @discardableResult public mutating func applyPreset(_ id:String)->Bool{
        guard let p=document.presets.first(where:{$0.id==id})else{return false}
        toolId=p.toolId;var d=document;d.brush=p;preferences(d);return true
    }
    public mutating func deletePreset(_ id:String){var d=document;d.presets.removeAll{$0.id==id};preferences(d)}
    @discardableResult public mutating func setTitle(_ title:String)->Bool{
        var d=document;let t=title.trimmingCharacters(in:.whitespacesAndNewlines);d.title=t.isEmpty ? "Untitled Drawing":String(t.prefix(240));return commit(d)
    }
    @discardableResult public mutating func setBackground(_ color:String)->Bool{var d=document;d.background=color;return commit(d)}
    @discardableResult public mutating func setCanvasSize(width:Int,height:Int)->Bool{var d=document;d.width=width;d.height=height;return commit(d)}
    @discardableResult public mutating func setPaperTexture(_ enabled:Bool)->Bool{var d=document;d.paperTexture=enabled;return commit(d)}
    @discardableResult public mutating func setGuide(_ guide:DrawingGuide)->Bool{var d=document;d.guide=guide;return commit(d)}
    @discardableResult public mutating func setOnionSkin(_ enabled:Bool)->Bool{var d=document;d.onionSkin=enabled;return commit(d)}
    private func onFrame(_ f:DrawingFrame,layerID:String?=nil)->DrawingDocument{
        var d=document;d.frames=d.frames.map{$0.id==f.id ? f:$0};d.activeLayerId=layerID ?? d.activeLayerId;return d
    }
    private func onLayer(_ layer:DrawingLayer)->DrawingDocument{
        var f=document.activeFrame;f.layers=f.layers.map{$0.id==layer.id ? layer:$0};return onFrame(f)
    }
    @discardableResult private mutating func objects(_ list:[DrawingObject])->Bool{
        var layer=document.activeLayer;guard layer.visible,!layer.locked else{
            lastError=layer.locked ? "Unlock the active layer before editing":"Show the active layer before editing";return false
        }
        layer.objects=list;return commit(onLayer(layer))
    }
    @discardableResult public mutating func addLayer(_ name:String="Layer")->Bool{
        var f=document.activeFrame;let l=DrawingLayer(name:name=="Layer" ? "Layer \(f.layers.count+1)":String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120)))
        f.layers.append(l);return commit(onFrame(f,layerID:l.id))
    }
    @discardableResult public mutating func selectLayer(_ id:String)->Bool{
        guard document.activeFrame.layers.contains(where:{$0.id==id})else{return false}
        cancel();clearSelection();var d=document;d.activeLayerId=id;preferences(d);return true
    }
    @discardableResult public mutating func removeLayer(_ id:String)->Bool{
        var f=document.activeFrame;guard f.layers.count>1 else{lastError="Keep at least one layer";return false}
        guard let l=f.layers.first(where:{$0.id==id})else{return false}
        guard !l.locked else{lastError="Unlock the layer before deleting";return false}
        f.layers.removeAll{$0.id==id};return commit(onFrame(f,layerID:document.activeLayerId==id ? f.layers.last?.id:nil))
    }
    @discardableResult public mutating func duplicateLayer()->Bool{
        var f=document.activeFrame;var l=document.activeLayer;l.id=drawingID();l.name=String((l.name+" copy").prefix(120));l.locked=false
        l.objects=l.objects.map{var o=$0;o.id=drawingID();return o};f.layers.append(l);return commit(onFrame(f,layerID:l.id))
    }
    @discardableResult public mutating func setLayer(_ id:String,name:String?=nil,visible:Bool?=nil,locked:Bool?=nil,
      opacity:Double?=nil,blendMode:String?=nil)->Bool{
        guard var l=document.activeFrame.layers.first(where:{$0.id==id})else{return false};cancel()
        if let name{l.name=String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120))}
        l.visible=visible ?? l.visible;l.locked=locked ?? l.locked;l.opacity=opacity ?? l.opacity;l.blendMode=blendMode ?? l.blendMode
        return commit(onLayer(l))
    }
    @discardableResult public mutating func reorderLayer(_ id:String,index:Int)->Bool{
        var f=document.activeFrame;guard let old=f.layers.firstIndex(where:{$0.id==id}),f.layers.indices.contains(index)else{return false}
        let item=f.layers.remove(at:old);f.layers.insert(item,at:index);return commit(onFrame(f))
    }
    @discardableResult public mutating func addFrame(_ name:String="Frame")->Bool{
        var d=document;let f=DrawingFrame(name:name=="Frame" ? "Frame \(d.frames.count+1)":String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120)))
        d.frames.append(f);d.activeFrameId=f.id;d.activeLayerId=f.layers[0].id;return commit(d)
    }
    @discardableResult public mutating func duplicateFrame()->Bool{
        var d=document;var f=d.activeFrame;f.id=drawingID();f.name=String((f.name+" copy").prefix(120))
        f.layers=f.layers.map{var l=$0;l.id=drawingID();l.objects=l.objects.map{var o=$0;o.id=drawingID();return o};return l}
        d.frames.append(f);d.activeFrameId=f.id;d.activeLayerId=f.layers.last!.id;return commit(d)
    }
    @discardableResult public mutating func selectFrame(_ id:String)->Bool{
        guard let f=document.frames.first(where:{$0.id==id}),let l=f.layers.last else{return false}
        cancel();clearSelection();var d=document;d.activeFrameId=f.id;d.activeLayerId=l.id;preferences(d);return true
    }
    @discardableResult public mutating func removeFrame(_ id:String)->Bool{
        var d=document;guard d.frames.count>1 else{lastError="Keep at least one frame";return false}
        guard d.frames.contains(where:{$0.id==id})else{return false}
        d.frames.removeAll{$0.id==id}
        if d.activeFrameId==id{d.activeFrameId=d.frames.last!.id;d.activeLayerId=d.frames.last!.layers.last!.id};return commit(d)
    }
    @discardableResult public mutating func setFrameDuration(_ ms:Int)->Bool{var f=document.activeFrame;f.durationMs=ms;return commit(onFrame(f))}
    @discardableResult public mutating func setFrameName(_ name:String)->Bool{
        var f=document.activeFrame;f.name=String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120));return commit(onFrame(f))
    }
    @discardableResult public mutating func reorderFrame(_ id:String,index:Int)->Bool{
        var d=document;guard let old=d.frames.firstIndex(where:{$0.id==id}),d.frames.indices.contains(index)else{return false}
        let item=d.frames.remove(at:old);d.frames.insert(item,at:index);return commit(d)
    }
    public mutating func clearSelection(){selection=[];selectionOutline=[]}
    public mutating func selectAll(){selectionOutline=[];selection=Set(document.activeLayer.objects.filter{$0.kind != "erase" && $0.shape != "canvas"}.map{$0.id})}
    @discardableResult public mutating func deleteSelection()->Bool{
        guard !selection.isEmpty else{lastError="Select objects first";return false}
        return objects(document.activeLayer.objects.filter{!selection.contains($0.id)})
    }
    @discardableResult public mutating func applyEffect(_ effect:String)->Bool{
        guard ["none","grayscale","sepia","brightness"].contains(effect)else{return false}
        let values=document.activeLayer.objects.map{var o=$0;if selection.isEmpty || selection.contains(o.id){o.effect=effect};return o}
        return objects(values)
    }
    private func snapPoint(_ x:Double,_ y:Double)->(Double,Double){
        let step=document.guide.spacing,w=Double(document.width),h=Double(document.height)
        switch document.guide.kind{
        case "grid":return ((x/step).rounded()*step,(y/step).rounded()*step)
        case "ruler":return abs(x-0.5)*w<abs(y-0.5)*h ? (0.5,y):(x,0.5)
        case "perspective":
            let px=x*w,py=y*h,cx=w/2,cy=h/2
            var bestX=px,bestY=cy,best=abs(py-cy)
            for i in 0...12{for edge in [0.0,h]{
                let dx=w*Double(i)/12-cx,dy=edge-cy
                let t=min(1,max(0,((px-cx)*dx+(py-cy)*dy)/(dx*dx+dy*dy)))
                let qx=cx+t*dx,qy=cy+t*dy,distance=hypot(px-qx,py-qy)
                if distance<best{best=distance;bestX=qx;bestY=qy}
            }}
            return (bestX/w,bestY/h)
        case "isometric":
            let px=x*w,py=y*h,d=step*h,shift=0.577*px
            let up=((py-shift+w)/d).rounded()*d-w+shift
            let down=((py+shift+w)/d).rounded()*d-w-shift
            return (x,(abs(py-up)<abs(py-down) ? up:down)/h)
        default:return (x,y)
        }
    }
    private func normalized(_ p:DrawingPoint)->DrawingPoint?{
        guard p.x.isFinite,p.y.isFinite,p.pressure.isFinite,p.tilt.isFinite else{return nil}
        let modes=["stroke","shape","path","stamp","gradient","erase","blend"]
        let (x,y)=document.guide.snap && modes.contains(DrawingCatalog.find(toolId)?.kind ?? "") ? snapPoint(p.x,p.y):(p.x,p.y)
        return DrawingPoint(x:min(1,max(0,x)),y:min(1,max(0,y)),pressure:brush.pressure ? min(1,max(0,p.pressure)):1,tilt:brush.tilt ? min(1,max(0,p.tilt)):0)
    }
    @discardableResult public mutating func begin(_ point:DrawingPoint,sampledColor:String?=nil)->Bool{
        cancel();lastError=nil;guard let p=normalized(point),let kind=DrawingCatalog.find(toolId)?.kind else{return false}
        if !["pick","select"].contains(kind) && (document.activeLayer.locked || !document.activeLayer.visible){
            lastError=document.activeLayer.locked ? "Unlock the active layer before drawing":"Show the active layer before drawing";return false
        }
        if kind=="pick"{if let c=sampleColor(p){setBrush(color:c)};return true}
        if kind=="fill"{return fillAt(p)}
        if kind=="select" && toolId=="select.magic"{
            selectionOutline=[];let c=sampleColor(p);selection=Set(document.activeLayer.objects.filter{$0.color==c && $0.shape != "canvas" && !["erase","blend"].contains($0.kind)}.map{$0.id});return true
        }
        if kind=="transform" && selection.isEmpty{
            selection=topObject(p,activeOnly:true).flatMap{$0.shape != "canvas" ? Set([$0.id]):nil} ?? []
            if selection.isEmpty{lastError="Select artwork to move";return false}
        }
        blendSample=sampledColor.flatMap{validDrawingColor($0) ? $0:nil};gesture=[p];updatePreview();return true
    }
    public mutating func append(_ point:DrawingPoint){
        guard let last=gesture.last,gesture.count<20000,var p=normalized(point)else{return}
        if ["stroke","erase","blend"].contains(DrawingCatalog.find(toolId)?.kind ?? "") && gesture.count>1{
            let retain=brush.smoothing*0.48;p.x=p.x*(1-retain)+last.x*retain;p.y=p.y*(1-retain)+last.y*retain
        }
        if hypot(p.x-last.x,p.y-last.y)<0.00013 && abs(p.pressure-last.pressure)<0.03{return}
        gesture.append(p);updatePreview()
    }
    private func shapeFor()->String{
        switch toolId{case "diagram.connector":return "arrow";case "diagram.box","diagram.note":return "rectangle";case "diagram.ellipse":return "ellipse"
        default:return toolId.split(separator:".").last.map(String.init) ?? ""}
    }
    private mutating func updatePreview(){
        guard let first=gesture.first,let last=gesture.last,let kind=DrawingCatalog.find(toolId)?.kind,!["select","transform"].contains(kind)else{return}
        let pts=["shape","gradient"].contains(kind) ? [first,last]:gesture
        let color=kind=="blend" ? blendSample ?? sampleColor(first) ?? document.background:brush.color
        let shape:String
        switch kind{case "stroke":shape="brush-v2";case "blend":shape=toolId=="blend.soften" ? "pixel-blur":"pixel-smudge"
        case "shape","stamp":shape=shapeFor();default:shape=""}
        preview=DrawingObject(id:preview?.id ?? drawingID(),kind:kind,toolId:toolId,points:pts,color:color,size:brush.size,
          opacity:brush.opacity,smoothing:brush.smoothing,shape:shape,secondaryColor:document.secondaryColor)
    }
    @discardableResult public mutating func end()->Bool{
        guard let first=gesture.first,let last=gesture.last else{preview=nil;return false}
        let pts=gesture;let obj=preview;let kind=DrawingCatalog.find(toolId)?.kind
        cancel()
        if kind=="select"{
            if pts.count==1{selectionOutline=[];selection=topObject(first,activeOnly:true).flatMap{$0.shape != "canvas" ? Set([$0.id]):nil} ?? [];return true}
            let lx=min(first.x,last.x),hx=max(first.x,last.x),ly=min(first.y,last.y),hy=max(first.y,last.y)
            selectionOutline=toolId=="select.lasso" && pts.count>=3 ? pts:[DrawingPoint(x:lx,y:ly),DrawingPoint(x:hx,y:ly),DrawingPoint(x:hx,y:hy),DrawingPoint(x:lx,y:hy)]
            let result=document.activeLayer.objects.filter{o in
                o.kind != "erase" && o.shape != "canvas" && intersects(o,selectionOutline)
            }
            selection=Set(result.map{$0.id});return true
        }
        if kind=="transform"{
            guard let proposed=translatePreview(dx:last.x-first.x,dy:last.y-first.y)else{return false}
            return commit(proposed)
        }
        guard let obj else{return false};return objects(document.activeLayer.objects+[obj])
    }
    public mutating func cancel(){gesture.removeAll();preview=nil;blendSample=nil}
    private func transformedPoint(_ p:DrawingPoint,cx:Double,cy:Double,_ o:DrawingObject)->DrawingPoint{
        let w=Double(document.width),h=Double(document.height)
        let dx=(p.x-cx)*w,dy=(p.y-cy)*h
        let x=(dx+o.skewX*dy)*o.scaleX,y=(dy+o.skewY*dx)*o.scaleY
        let angle=o.rotation*Double.pi/180
        return DrawingPoint(x:cx+(x*cos(angle)-y*sin(angle))/w,y:cy+(x*sin(angle)+y*cos(angle))/h,pressure:p.pressure,tilt:p.tilt)
    }
    private func geometry(_ o:DrawingObject)->([DrawingPoint],Bool){
        if o.shape=="canvas"{return ([DrawingPoint(x:0,y:0),DrawingPoint(x:1,y:0),DrawingPoint(x:1,y:1),DrawingPoint(x:0,y:1)],true)}
        if ["shape","fill","image","text"].contains(o.kind),let a=o.points.first,let b=o.points.last{
            let cx=(a.x+b.x)/2,cy=(a.y+b.y)/2,rx=abs(a.x-b.x)/2,ry=abs(a.y-b.y)/2
            if o.kind=="text"{
                let lines=o.text.components(separatedBy:.newlines)
                let line=lines.map{$0.unicodeScalars.count}.max() ?? 1
                let tw=o.size*Double(max(1,line))*0.56/Double(document.width)
                let th=o.size*(0.95+1.2*Double(max(0,lines.count-1)))/Double(document.height)
                let top=a.y-(o.fontStyle=="curve" ? th+o.size/Double(document.height):th)
                let pts=[DrawingPoint(x:a.x,y:top),DrawingPoint(x:a.x+tw,y:top),
                         DrawingPoint(x:a.x+tw,y:a.y+th*0.25),DrawingPoint(x:a.x,y:a.y+th*0.25)]
                return (pts.map{transformedPoint($0,cx:a.x,cy:a.y,o)},true)
            }
            if ["line","arrow"].contains(o.shape){return (o.points.map{transformedPoint($0,cx:cx,cy:cy,o)},false)}
            let points:[DrawingPoint]
            if ["ellipse","triangle","polygon"].contains(o.shape){
                let n=o.shape=="triangle" ? 3:(o.shape=="polygon" ? 6:32)
                points=(0..<n).map{i in let t=Double(i)*2*Double.pi/Double(n)-Double.pi/2
                    return DrawingPoint(x:cx+cos(t)*rx,y:cy+sin(t)*ry)}
            }else{points=[DrawingPoint(x:cx-rx,y:cy-ry),DrawingPoint(x:cx+rx,y:cy-ry),
                DrawingPoint(x:cx+rx,y:cy+ry),DrawingPoint(x:cx-rx,y:cy+ry)]}
            return (points.map{transformedPoint($0,cx:cx,cy:cy,o)},true)
        }
        return (o.points,false)
    }
    private func bounds(_ o:DrawingObject)->[Double]{
        let pts=geometry(o).0;let x=o.size/Double(document.width)/2,y=o.size/Double(document.height)/2
        return [(pts.map{$0.x}.min() ?? 0)-x,(pts.map{$0.y}.min() ?? 0)-y,
            (pts.map{$0.x}.max() ?? 0)+x,(pts.map{$0.y}.max() ?? 0)+y]
    }
    private func intersects(_ o:DrawingObject,_ region:[DrawingPoint])->Bool{
        guard region.count>=3 else{return false}
        let (geom,closed)=geometry(o);guard !geom.isEmpty else{return false}
        if geom.contains(where:{insidePolygon($0,region)}){return true}
        if region.contains(where:{hit($0,o)}){return true}
        if closed && region.contains(where:{insidePolygon($0,geom)}){return true}
        func edges(_ points:[DrawingPoint],_ loop:Bool)->[(DrawingPoint,DrawingPoint)]{
            let p=loop&&points.count>1 ? points+[points[0]]:points
            return Array(zip(p,p.dropFirst()))
        }
        let boundary=edges(region,true)
        return edges(geom,closed).contains{(a,b) in boundary.contains{(c,d) in segmentsCross(a,b,c,d)}}
    }
    private func segmentsCross(_ a:DrawingPoint,_ b:DrawingPoint,_ c:DrawingPoint,_ d:DrawingPoint)->Bool{
        let eps=1e-9
        func side(_ p:DrawingPoint,_ q:DrawingPoint,_ r:DrawingPoint)->Double{(q.x-p.x)*(r.y-p.y)-(q.y-p.y)*(r.x-p.x)}
        func on(_ p:DrawingPoint,_ q:DrawingPoint,_ r:DrawingPoint)->Bool{
            r.x>=min(p.x,q.x)-eps && r.x<=max(p.x,q.x)+eps && r.y>=min(p.y,q.y)-eps && r.y<=max(p.y,q.y)+eps
        }
        let u=side(a,b,c),v=side(a,b,d),w=side(c,d,a),z=side(c,d,b)
        if (abs(u)<=eps&&on(a,b,c))||(abs(v)<=eps&&on(a,b,d))||(abs(w)<=eps&&on(c,d,a))||(abs(z)<=eps&&on(c,d,b)){return true}
        return ((u>eps&&v < -eps)||(u < -eps&&v>eps)) && ((w>eps&&z < -eps)||(w < -eps&&z>eps))
    }
    private func insidePolygon(_ p:DrawingPoint,_ v:[DrawingPoint])->Bool{
        guard v.count>=3 else{return false};var inside=false;var j=v.count-1
        for i in v.indices{let a=v[i],b=v[j]
            if (a.y>p.y) != (b.y>p.y) && p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x{inside.toggle()};j=i
        };return inside
    }
    private func hit(_ p:DrawingPoint,_ o:DrawingObject)->Bool{
        let b=bounds(o)
        if ["fill","shape"].contains(o.kind),o.points.count==2,["rectangle","ellipse","triangle","polygon"].contains(o.shape){
            let aa=o.points[0],bb=o.points[1],cx=(aa.x+bb.x)/2,cy=(aa.y+bb.y)/2
            let rx=abs(bb.x-aa.x)/2,ry=abs(bb.y-aa.y)/2
            guard rx>0,ry>0 else{return false}
            // Undo R * S * Sh in actual paper pixels rather than normalized square coordinates.
            let angle = -o.rotation*Double.pi/180
            let px=(p.x-cx)*Double(document.width),py=(p.y-cy)*Double(document.height)
            let x=(px*cos(angle)-py*sin(angle))/o.scaleX,y=(px*sin(angle)+py*cos(angle))/o.scaleY
            let det=1-o.skewX*o.skewY;guard abs(det)>=0.02 else{return false}
            let u=((x-o.skewX*y)/det)/(rx*Double(document.width)),v=((y-o.skewY*x)/det)/(ry*Double(document.height))
            if o.shape=="ellipse"{return u*u+v*v<=1}
            if o.shape=="rectangle"{return abs(u)<=1 && abs(v)<=1}
            let sides=o.shape=="triangle" ? 3:6
            let vertices=(0..<sides).map{i->DrawingPoint in let t=Double(i)*2*Double.pi/Double(sides)-Double.pi/2;return DrawingPoint(x:cos(t),y:sin(t))}
            return insidePolygon(DrawingPoint(x:u,y:v),vertices)
        }
        guard p.x>=b[0],p.x<=b[2],p.y>=b[1],p.y<=b[3] else{return false}
        if ["fill","shape","image","text","stamp","gradient"].contains(o.kind),!["line","arrow"].contains(o.shape){
            let (points,closed)=geometry(o);return closed ? insidePolygon(p,points):true
        }
        let w=Double(document.width),h=Double(document.height),px=p.x*w,py=p.y*h
        let geom=geometry(o).0
        if geom.count==1{let a=geom[0];return hypot(px-a.x*w,py-a.y*h)<=max(5,o.size/2)}
        guard geom.count>1 else{return false}
        for i in 1..<geom.count{let a=geom[i-1],c=geom[i]
            let x=a.x*w,y=a.y*h,dx=(c.x-a.x)*w,dy=(c.y-a.y)*h,len=dx*dx+dy*dy
            let t=len==0 ? 0:min(1,max(0,((px-x)*dx+(py-y)*dy)/len))
            if hypot(px-x-t*dx,py-y-t*dy)<=max(5,o.size/2){return true}
        };return false
    }
    private func topObject(_ p:DrawingPoint,activeOnly:Bool=false)->DrawingObject?{
        let layers=activeOnly ? [document.activeLayer]:Array(document.activeFrame.layers.reversed())
        for l in layers where l.visible && l.opacity>0 && (l.mask.isEmpty || insidePolygon(p,l.mask)){
            for o in l.objects.reversed() where hit(p,o){if o.kind=="erase"{break};return o}
        };return nil
    }
    public func sampleColor(_ p:DrawingPoint)->String?{topObject(p)?.color ?? document.background}
    @discardableResult public mutating func fillAt(_ point:DrawingPoint)->Bool{
        let candidate=topObject(point,activeOnly:true)
        let target=(candidate?.kind=="shape" && ["rectangle","ellipse","triangle","polygon"].contains(candidate?.shape ?? "")) ? candidate:nil
        let fill=DrawingObject(kind:"fill",toolId:"fill.solid",points:target?.points ?? [DrawingPoint(x:0,y:0),DrawingPoint(x:1,y:1)],
           color:brush.color,size:brush.size,opacity:brush.opacity,shape:target?.shape ?? "canvas",rotation:target?.rotation ?? 0,
           scaleX:target?.scaleX ?? 1,scaleY:target?.scaleY ?? 1,skewX:target?.skewX ?? 0,skewY:target?.skewY ?? 0)
        var values=document.activeLayer.objects.filter{!(target==nil && $0.kind=="fill" && $0.shape=="canvas")};let i=values.firstIndex{$0.id==target?.id} ?? 0;values.insert(fill,at:i);return objects(values)
    }
    @discardableResult public mutating func insertFillRegion(_ base64:String,topLeft:DrawingPoint,bottomRight:DrawingPoint)->Bool{
        let value=DrawingObject(kind:"image",toolId:"fill.solid",points:[topLeft,bottomRight],color:brush.color,size:brush.size,
            opacity:brush.opacity,shape:"region",imageBase64:base64)
        guard value.isValid else{lastError="The fill region exceeds the editable image limit or is invalid";return false}
        return objects(document.activeLayer.objects+[value])
    }
    private func translatePreview(dx:Double,dy:Double)->DrawingDocument?{
        guard dx.isFinite,dy.isFinite,!document.activeLayer.locked,document.activeLayer.visible else{return nil}
        let selected=document.activeLayer.objects.filter{selection.contains($0.id)}
        guard !selected.isEmpty else{return nil}
        let all=selected.flatMap{$0.points}
        guard let lx=all.map({$0.x}).min(),let hx=all.map({$0.x}).max(),let ly=all.map({$0.y}).min(),let hy=all.map({$0.y}).max()else{return nil}
        let x=min(1-hx,max(-lx,dx)),y=min(1-hy,max(-ly,dy))
        var layer=document.activeLayer
        layer.objects=layer.objects.map{item in var o=item
            if selection.contains(o.id){o.points=o.points.map{p in DrawingPoint(x:min(1,max(0,p.x+x)),y:min(1,max(0,p.y+y)),pressure:p.pressure,tilt:p.tilt)}}
            return o
        }
        return onLayer(layer)
    }
    @discardableResult public mutating func insertText(_ text:String,at:DrawingPoint=DrawingPoint(x:0.28,y:0.4),fontStyle:String="serif")->Bool{
        guard let p=normalized(at) else{return false};let o=DrawingObject(kind:"text",toolId:"text.insert",points:[p],color:brush.color,
          size:max(24,min(512,brush.size*2)),opacity:brush.opacity,text:text.trimmingCharacters(in:.whitespacesAndNewlines),fontStyle:fontStyle)
        return objects(document.activeLayer.objects+[o])
    }
    @discardableResult public mutating func insertObjects(_ values:[DrawingObject])->Bool{
        guard !values.isEmpty,values.count<=4000,values.allSatisfy({$0.isValid})else{return false}
        return objects(document.activeLayer.objects+values)
    }
    @discardableResult public mutating func insertImage(_ base64:String,topLeft:DrawingPoint=DrawingPoint(x:0.15,y:0.2),bottomRight:DrawingPoint=DrawingPoint(x:0.85,y:0.8))->Bool{
        objects(document.activeLayer.objects+[DrawingObject(kind:"image",toolId:"import.image",points:[topLeft,bottomRight],imageBase64:base64)])
    }
    @discardableResult public mutating func transformSelection(dx:Double=0,dy:Double=0,scale:Double=1,rotation:Double=0,flipX:Bool=false,flipY:Bool=false)->Bool{
        let selected=document.activeLayer.objects.filter{selection.contains($0.id)}
        guard !selected.isEmpty else{lastError="Select objects first";return false}
        guard validNumber(scale,0.1,8),validNumber(rotation,-360,360),dx.isFinite,dy.isFinite else{return false}
        if scale==1 && rotation==0 && !flipX && !flipY{
            guard let proposed=translatePreview(dx:dx,dy:dy)else{return false};return commit(proposed)
        }
        let all=selected.flatMap{$0.points}
        guard let lx=all.map({$0.x}).min(),let hx=all.map({$0.x}).max(),let ly=all.map({$0.y}).min(),let hy=all.map({$0.y}).max()else{return false}
        let cx=(lx+hx)/2,cy=(ly+hy)/2,w=Double(document.width),h=Double(document.height),angle=rotation*Double.pi/180
        func point(_ p:DrawingPoint)->DrawingPoint{
            let x=(p.x-cx)*w*scale*(flipX ? -1:1),y=(p.y-cy)*h*scale*(flipY ? -1:1)
            return DrawingPoint(x:cx+dx+(x*cos(angle)-y*sin(angle))/w,y:cy+dy+(x*sin(angle)+y*cos(angle))/h,pressure:p.pressure,tilt:p.tilt)
        }
        let changed=document.activeLayer.objects.map{item->DrawingObject in
            guard selection.contains(item.id)else{return item}
            var o=item;let oriented=["image","shape","text","fill","stamp"].contains(o.kind)
            let localX=((o.points.map{$0.x}.min() ?? 0)+(o.points.map{$0.x}.max() ?? 0))/2
            let localY=((o.points.map{$0.y}.min() ?? 0)+(o.points.map{$0.y}.max() ?? 0))/2
            let center=point(DrawingPoint(x:localX,y:localY))
            if oriented && o.kind != "stamp"{
                o.points=o.points.map{p in DrawingPoint(x:center.x+(p.x-localX)*scale,y:center.y+(p.y-localY)*scale,pressure:p.pressure,tilt:p.tilt)}
            }else{o.points=o.points.map(point)}
            o.size=min(512,max(0.5,o.size*scale))
            if oriented{
                let mirror:Double=flipX != flipY ? -1:1
                o.rotation=(o.rotation*mirror+rotation).truncatingRemainder(dividingBy:360)
                if flipX{o.scaleX *= -1};if flipY{o.scaleY *= -1}
            }
            return o
        }
        return objects(changed)
    }
    @discardableResult public mutating func setLayerGroup(_ id:String,group:String)->Bool{
        guard var layer=document.activeFrame.layers.first(where:{$0.id==id})else{return false}
        layer.group=String(group.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120));return commit(onLayer(layer))
    }
    @discardableResult public mutating func setGroupVisibility(_ group:String,visible:Bool)->Bool{
        var frame=document.activeFrame
        guard !group.isEmpty,frame.layers.contains(where:{$0.group==group})else{return false}
        frame.layers=frame.layers.map{var l=$0;if l.group==group{l.visible=visible};return l};return commit(onFrame(frame))
    }
    @discardableResult public mutating func maskSelection()->Bool{
        var l=document.activeLayer;guard !l.locked,l.visible else{return false}
        let pts=l.objects.filter{selection.contains($0.id)}.flatMap{$0.points}
        let mask:[DrawingPoint]
        if selectionOutline.count>=3{mask=selectionOutline}
        else{
            guard let a=pts.map({$0.x}).min(),let b=pts.map({$0.y}).min(),let c=pts.map({$0.x}).max(),let d=pts.map({$0.y}).max()else{return false}
            mask=[DrawingPoint(x:a,y:b),DrawingPoint(x:c,y:b),DrawingPoint(x:c,y:d),DrawingPoint(x:a,y:d)]
        }
        guard Set(mask.map{$0.x}).count>=2,Set(mask.map{$0.y}).count>=2 else{return false}
        l.mask=mask;return commit(onLayer(l))
    }
    @discardableResult public mutating func clearLayerMask()->Bool{
        var l=document.activeLayer;guard !l.locked else{return false};l.mask=[];return commit(onLayer(l))
    }
    @discardableResult public mutating func moveAnchor(_ objectId:String,index:Int,to:DrawingPoint)->Bool{
        guard to.isValid,let target=document.activeLayer.objects.first(where:{$0.id==objectId && $0.kind=="path"}),target.points.indices.contains(index)else{return false}
        let list=document.activeLayer.objects.map{item->DrawingObject in var o=item;if o.id==objectId{o.points[index]=to};return o};return objects(list)
    }
    @discardableResult public mutating func warpSelection(horizontal:Double=0.2,vertical:Double=0)->Bool{
        guard validNumber(horizontal,-0.6,0.6),validNumber(vertical,-0.6,0.6),!selection.isEmpty else{return false}
        let selected=document.activeLayer.objects.filter{selection.contains($0.id)}.flatMap{$0.points}
        guard !selected.isEmpty else{return false}
        let cx=selected.reduce(0,{$0+$1.x})/Double(selected.count),cy=selected.reduce(0,{$0+$1.y})/Double(selected.count)
        let changed=document.activeLayer.objects.map{item->DrawingObject in
            var o=item;guard selection.contains(o.id)else{return o}
            if ["shape","text","image","stamp","fill"].contains(o.kind){o.skewX=min(1,max(-1,o.skewX+horizontal));o.skewY=min(1,max(-1,o.skewY+vertical))}
            else{o.points=o.points.map{var p=$0;p.x=$0.x+($0.y-cy)*horizontal;p.y=$0.y+($0.x-cx)*vertical;return p}}
            return o
        }
        return objects(changed)
    }
    @discardableResult public mutating func alignSelection()->Bool{
        let pts=document.activeLayer.objects.filter{selection.contains($0.id)}.flatMap{$0.points}
        guard let lx=pts.map({$0.x}).min(),let hx=pts.map({$0.x}).max(),let ly=pts.map({$0.y}).min(),let hy=pts.map({$0.y}).max()else{return false}
        return transformSelection(dx:0.5-(lx+hx)/2,dy:0.5-(ly+hy)/2)
    }
}
