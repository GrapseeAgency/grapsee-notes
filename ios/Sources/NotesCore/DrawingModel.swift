import Foundation

private func drawingID() -> String { UUID().uuidString.lowercased() }
private func validDrawingID(_ id: String) -> Bool { UUID(uuidString:id)?.uuidString.lowercased()==id }
private func validDrawingColor(_ color:String)->Bool {
    color.utf8.count==7 && color.first=="#" && color.dropFirst().utf8.allSatisfy{(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}
}
internal let drawingLayerEffects:Set<String>=["none","grayscale","sepia","brightness","contrast","autoTone","learned-denoise"]
private func validRasterMask(_ value:String)->Bool{value.hasPrefix("iVBORw0KGgo") && DrawingObject.validImage(value)}
private func validNumber(_ n:Double,_ lo:Double,_ hi:Double)->Bool {n.isFinite && n>=lo && n<=hi}
// Asset labels alone already validate at 180 UTF-16 units. Preserve the
// caller's existing Character limit and any explicit format/page suffix.
internal func boundedDrawingAssetLabel(_ raw:String,characterLimit:Int,suffix:String="")->String{
    let suffixUnits=suffix.utf16.count
    guard characterLimit>=0,suffixUnits<=180 else{return ""}
    var end=raw.startIndex,units=suffixUnits
    for _ in 0..<characterLimit{
        guard end<raw.endIndex else{break}
        let next=raw.index(after:end)
        let clusterUnits=raw[end..<next].utf16.count
        guard clusterUnits<=180-units else{break}
        units+=clusterUnits;end=next
    }
    return String(raw[..<end])+suffix
}
public struct DrawingPoint: Codable, Equatable, Sendable {
    public var x:Double; public var y:Double; public var pressure:Double; public var tilt:Double;public var elapsedMs:Double?
    public init(x:Double,y:Double,pressure:Double=1,tilt:Double=0,elapsedMs:Double?=nil){self.x=x;self.y=y;self.pressure=pressure;self.tilt=tilt;self.elapsedMs=elapsedMs}
    public var isValid:Bool{validNumber(x,0,1)&&validNumber(y,0,1)&&validNumber(pressure,0,1)&&validNumber(tilt,0,1)&&(elapsedMs.map{validNumber($0,0,3600000)} ?? true)}
}
public struct DrawingGuide: Codable, Equatable, Sendable {
    public var kind:String; public var spacing:Double; public var snap:Bool
    public init(kind:String="none",spacing:Double=0.08,snap:Bool=false){self.kind=kind;self.spacing=spacing;self.snap=snap}
    public var isValid:Bool{["none","grid","ruler","perspective","isometric"].contains(kind)&&validNumber(spacing,0.01,0.5)}
}
public struct DrawingBrushPreset: Codable, Equatable, Sendable, Identifiable {
    public var id:String;public var name:String;public var toolId:String;public var color:String
    public var size:Double;public var opacity:Double;public var smoothing:Double;public var pressure:Bool;public var tilt:Bool;public var advancedBrush:AdvancedBrushSettings?
    public init(id:String=UUID().uuidString.lowercased(),name:String="Graphite",toolId:String="pencil.graphite",
      color:String="#748530",size:Double=12,opacity:Double=1,smoothing:Double=0.75,pressure:Bool=true,tilt:Bool=true,advancedBrush:AdvancedBrushSettings?=nil){
        self.id=id;self.name=name;self.toolId=toolId;self.color=color;self.size=size;self.opacity=opacity;self.smoothing=smoothing;self.pressure=pressure;self.tilt=tilt;self.advancedBrush=advancedBrush
    }
    public var isValid:Bool{
        validDrawingID(id) && (1...120).contains(name.count) &&
        (toolId=="diagram.note" || ["stroke","erase","blend","shape","path","stamp","fill","gradient"].contains(DrawingCatalog.find(toolId)?.kind ?? "")) &&
        validDrawingColor(color)&&validNumber(size,0.5,512)&&validNumber(opacity,0,1)&&validNumber(smoothing,0,1)&&(advancedBrush.map{$0.isValid&&DrawingCatalog.find(toolId)?.kind=="stroke"} ?? true)
    }
}
public struct DrawingObject: Codable, Equatable, Sendable, Identifiable {
    public var id:String;public var kind:String;public var toolId:String;public var points:[DrawingPoint]
    public var color:String;public var size:Double;public var opacity:Double;public var smoothing:Double
    public var shape:String;public var text:String;public var fontStyle:String;public var imageBase64:String?
    public var rotation:Double;public var scaleX:Double;public var scaleY:Double;public var secondaryColor:String;public var effect:String
    public var skewX:Double;public var skewY:Double;public var advancedBrush:AdvancedBrushSettings?;public var alphaLocked:Bool?;public var liftOrigin:[DrawingPoint]?;public var vectorRegion:GeometryRegion?;public var advancedVectorStyle:AdvancedVectorStyle?;public var objectVisible:Bool?;public var advancedAffine:AdvancedAffine?;public var advancedText:AdvancedTextStyle?;public var advancedTextPath:GeometryRegion?;public var advancedAssetName:String?;public var advancedAssetKind:String?;public var advancedTextPathObjectId:String?;public var sourceStrokeId:String?
    public init(id:String=UUID().uuidString.lowercased(),kind:String="stroke",toolId:String="pencil.graphite",
      points:[DrawingPoint]=[],color:String="#D8D4B5",size:Double=12,opacity:Double=1,smoothing:Double=0.75,
      shape:String="",text:String="",fontStyle:String="serif",imageBase64:String?=nil,rotation:Double=0,
      scaleX:Double=1,scaleY:Double=1,secondaryColor:String="#FFFFFF",effect:String="none",skewX:Double=0,skewY:Double=0,advancedBrush:AdvancedBrushSettings?=nil,alphaLocked:Bool?=nil,liftOrigin:[DrawingPoint]?=nil,vectorRegion:GeometryRegion?=nil,advancedVectorStyle:AdvancedVectorStyle?=nil,objectVisible:Bool?=nil,advancedAffine:AdvancedAffine?=nil,advancedText:AdvancedTextStyle?=nil,advancedTextPath:GeometryRegion?=nil,advancedAssetName:String?=nil,advancedAssetKind:String?=nil,advancedTextPathObjectId:String?=nil){
        self.id=id;self.kind=kind;self.toolId=toolId;self.points=points;self.color=color;self.size=size;self.opacity=opacity;self.smoothing=smoothing
        self.shape=shape;self.text=text;self.fontStyle=fontStyle;self.imageBase64=imageBase64;self.rotation=rotation
        self.scaleX=scaleX;self.scaleY=scaleY;self.secondaryColor=secondaryColor;self.effect=effect;self.skewX=skewX;self.skewY=skewY;self.advancedBrush=advancedBrush;self.alphaLocked=alphaLocked;self.liftOrigin=liftOrigin;self.vectorRegion=vectorRegion;self.advancedVectorStyle=advancedVectorStyle;self.objectVisible=objectVisible;self.advancedAffine=advancedAffine;self.advancedText=advancedText;self.advancedTextPath=advancedTextPath;self.advancedAssetName=advancedAssetName;self.advancedAssetKind=advancedAssetKind;self.advancedTextPathObjectId=advancedTextPathObjectId
    }
    public var isValid:Bool {
        guard validDrawingID(id),["stroke","erase","blend","shape","path","text","image","stamp","fill","gradient"].contains(kind),
          DrawingCatalog.find(toolId) != nil,!points.isEmpty,points.count<=20000,points.allSatisfy({$0.isValid}),
          validDrawingColor(color),validDrawingColor(secondaryColor),validNumber(size,0.5,512),
          validNumber(opacity,0,1),validNumber(smoothing,0,1),validNumber(rotation,-3600,3600),
          validNumber(scaleX,-16,16),validNumber(scaleY,-16,16),abs(scaleX)>=0.01,abs(scaleY)>=0.01,
          ["serif","sans","bold","italic","curve","mono"].contains(fontStyle),validNumber(skewX,-1,1),validNumber(skewY,-1,1),abs(1-skewX*skewY)>=0.02,["none","grayscale","sepia","brightness"].contains(effect),
          text.utf16.count<=10000 else{return false}
        if let sourceStrokeId,kind != "stroke" || !validDrawingID(sourceStrokeId){return false}
        if let advancedBrush,kind != "stroke" || !advancedBrush.isValid{return false}
        if (vectorRegion==nil) != (advancedVectorStyle==nil) || advancedAffine?.isValid==false{return false}
        if let vectorRegion,kind != "path" || shape != "advanced-vector" || !vectorRegion.isValid(normalized:true) || advancedVectorStyle?.isValid != true{return false}
        if let advancedText,kind != "text" || !advancedText.isValid || text.utf16.count>2000{return false}
        if let advancedTextPath,advancedText==nil || !advancedTextPath.isValid(normalized:true) || advancedTextPath.contours.count != 1{return false}
        if let id=advancedTextPathObjectId,!validDrawingID(id) || advancedTextPath==nil{return false}
        if let name=advancedAssetName,name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || name.utf16.count>180{return false}
        if let source=advancedAssetKind,!["png","jpeg","webp","heic","svg","psd","pdf","camera","scan","clipboard","project","3d-render"].contains(source){return false}
        if let liftOrigin,kind != "image" || shape != "region-lift" || liftOrigin.count != 2 || !liftOrigin.allSatisfy({$0.isValid}){return false}
        if kind=="image"{
            guard points.count==2,points[0].x<points[1].x,points[0].y<points[1].y,let imageBase64,Self.validImage(imageBase64) else{return false}
        } else if imageBase64 != nil{return false}
        let geometry=["line","rectangle","ellipse","triangle","polygon","arrow"]
        if kind=="shape" && (points.count != 2 || !geometry.contains(shape)){return false}
        if kind=="fill" && shape != "canvas" && (points.count != 2 || !geometry.contains(shape)){return false}
        if kind=="gradient" && points.count != 2{return false}
        if kind=="path" && shape=="svg-fill" && points.count<3{return false}
        if kind=="stamp" && !["leaf","flower","star","dots","sticker","pattern"].contains(shape){return false}
        if kind=="text" && text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return false}
        return true
    }
    internal static func validImage(_ value:String)->Bool{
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
    public var rasterMaskBase64:String?;public var effect:String?;public var effectAmount:Double?;public var folderId:String?;public var clippingMask:Bool?;public var alphaLock:Bool?;public var advancedDiagramGraph:GeometryDiagramGraph?;public var advancedDiagramStyle:AdvancedDiagramStyle?;public var advancedMaterial:AdvancedMaterialOverlay?;public var advancedImageEffects:AdvancedEffectStack?;public var psdMaskExtent:DrawingPsdMaskExtent?
    public init(id:String=UUID().uuidString.lowercased(),name:String="Layer 1",visible:Bool=true,locked:Bool=false,opacity:Double=1,
      blendMode:String="normal",objects:[DrawingObject]=[],group:String="",mask:[DrawingPoint]=[],rasterMaskBase64:String?=nil,effect:String?=nil,effectAmount:Double?=nil,folderId:String?=nil,clippingMask:Bool?=nil,alphaLock:Bool?=nil,advancedDiagramGraph:GeometryDiagramGraph?=nil,advancedDiagramStyle:AdvancedDiagramStyle?=nil,advancedMaterial:AdvancedMaterialOverlay?=nil,advancedImageEffects:AdvancedEffectStack?=nil){
        self.id=id;self.name=name;self.visible=visible;self.locked=locked;self.opacity=opacity;self.blendMode=blendMode;self.objects=objects;self.group=group;self.mask=mask;self.rasterMaskBase64=rasterMaskBase64;self.effect=effect;self.effectAmount=effectAmount;self.folderId=folderId;self.clippingMask=clippingMask;self.alphaLock=alphaLock;self.advancedDiagramGraph=advancedDiagramGraph;self.advancedDiagramStyle=advancedDiagramStyle;self.advancedMaterial=advancedMaterial;self.advancedImageEffects=advancedImageEffects
    }
    public var isValid:Bool{
        validDrawingID(id)&&(1...120).contains(name.count)&&validNumber(opacity,0,1) &&
        ["normal","multiply","screen","overlay","darken","lighten"].contains(blendMode)&&group.count<=120 &&
        (rasterMaskBase64.map(validRasterMask) ?? true) && (psdMaskExtent?.valid != false) && (advancedDiagramGraph?.isValid(normalized:true) != false) && (advancedDiagramStyle?.isValid != false) && (advancedMaterial?.isValid != false) && (advancedImageEffects?.isValid != false) && (effect.map{drawingLayerEffects.contains($0)} ?? true) && (effectAmount.map{validNumber($0,0,1)} ?? true) &&
        (mask.isEmpty || ((3...20000).contains(mask.count)&&mask.allSatisfy{$0.isValid}))&&objects.count<=4000 &&
        Set(objects.map{$0.id}).count==objects.count&&objects.allSatisfy{$0.isValid}
    }
}
public struct DrawingFrame: Codable, Equatable, Sendable, Identifiable {
    public var id:String;public var name:String;public var durationMs:Int;public var layers:[DrawingLayer];public var layerFolders:[AdvancedLayerFolder]?
    public init(id:String=UUID().uuidString.lowercased(),name:String="Frame 1",durationMs:Int=125,layers:[DrawingLayer]=[DrawingLayer()],layerFolders:[AdvancedLayerFolder]?=nil){
        self.id=id;self.name=name;self.durationMs=durationMs;self.layers=layers;self.layerFolders=layerFolders
    }
    public var isValid:Bool{validDrawingID(id)&&(1...120).contains(name.count)&&(40...10000).contains(durationMs) &&
        (1...24).contains(layers.count)&&Set(layers.map{$0.id}).count==layers.count&&layers.allSatisfy{$0.isValid}&&AdvancedLayerTree.valid(folders:layerFolders ?? [],layers:layers)}
}
public struct DrawingWorkspacePreset:Codable,Equatable,Sendable,Identifiable{
    public var id:String;public var name:String;public var brush:DrawingBrushPreset
    public var secondaryColor:String;public var guide:DrawingGuide
    public var fingerDrawing:Bool?;public var twoFingerUndo:Bool?
    public init(id:String=UUID().uuidString.lowercased(),name:String,brush:DrawingBrushPreset,secondaryColor:String,guide:DrawingGuide,
                fingerDrawing:Bool?=nil,twoFingerUndo:Bool?=nil){
        self.id=id;self.name=name;self.brush=brush;self.secondaryColor=secondaryColor;self.guide=guide
        self.fingerDrawing=fingerDrawing;self.twoFingerUndo=twoFingerUndo
    }
    public var isValid:Bool{validDrawingID(id)&&(1...120).contains(name.count)&&brush.isValid&&validDrawingColor(secondaryColor)&&guide.isValid}
}
public struct DrawingDocument: Codable, Equatable, Sendable, Identifiable {
    public var schemaVersion:Int;public var id:String;public var title:String;public var width:Int;public var height:Int
    public var background:String;public var frames:[DrawingFrame];public var activeFrameId:String;public var activeLayerId:String
    public var onionSkin:Bool;public var guide:DrawingGuide;public var paperTexture:Bool;public var presets:[DrawingBrushPreset]
    public var favorites:[String];public var recent:[String];public var brush:DrawingBrushPreset;public var secondaryColor:String
    public var resolutionDpi:Int?;public var swatches:[String]?;public var workspacePresets:[DrawingWorkspacePreset]?
    public var fingerDrawing:Bool?;public var twoFingerUndo:Bool?;public var transparentPaper:Bool?;public var advancedBrushState:AdvancedBrushState?;public var advancedColourState:AdvancedColourState?;public var advancedPaperSurface:String?;public var advancedGuideState:AdvancedGuideState?;public var advancedMaterialFavorites:[String]?;public var advancedAnimationState:AdvancedAnimationState?;public var advancedToolPresetState:AdvancedToolPresetState?;public var advancedInputSettings:AdvancedInputSettings?;public var advancedSelectionAntiAlias:Bool?;public var paperFeatures:[String]?
    public init(schemaVersion:Int=1,id:String=UUID().uuidString.lowercased(),title:String="Untitled Drawing",
      width:Int=1080,height:Int=1536,background:String="#181B19",frames:[DrawingFrame]=[DrawingFrame()],
      activeFrameId:String?=nil,activeLayerId:String?=nil,onionSkin:Bool=false,guide:DrawingGuide=DrawingGuide(),
      paperTexture:Bool=true,presets:[DrawingBrushPreset]=[],
      favorites:[String]=["pencil.sketch","paint.oil","texture.grain","stamp.flower"],recent:[String]=[],
      brush:DrawingBrushPreset=DrawingBrushPreset(),secondaryColor:String="#FFFFFF",resolutionDpi:Int?=nil,
      swatches:[String]?=nil,workspacePresets:[DrawingWorkspacePreset]?=nil,fingerDrawing:Bool?=nil,twoFingerUndo:Bool?=nil,transparentPaper:Bool?=nil,advancedBrushState:AdvancedBrushState?=nil,advancedColourState:AdvancedColourState?=nil,advancedPaperSurface:String?=nil,advancedGuideState:AdvancedGuideState?=nil,advancedMaterialFavorites:[String]?=nil,advancedAnimationState:AdvancedAnimationState?=nil,advancedToolPresetState:AdvancedToolPresetState?=nil,advancedInputSettings:AdvancedInputSettings?=nil,advancedSelectionAntiAlias:Bool?=nil,paperFeatures:[String]?=nil){
        self.schemaVersion=schemaVersion;self.id=id;self.title=title;self.width=width;self.height=height;self.background=background;self.frames=frames
        self.activeFrameId=activeFrameId ?? frames.first?.id ?? "";self.activeLayerId=activeLayerId ?? frames.first?.layers.first?.id ?? ""
        self.onionSkin=onionSkin;self.guide=guide;self.paperTexture=paperTexture;self.presets=presets
        self.favorites=favorites;self.recent=recent;self.brush=brush;self.secondaryColor=secondaryColor
        self.resolutionDpi=resolutionDpi;self.swatches=swatches;self.workspacePresets=workspacePresets
        self.fingerDrawing=fingerDrawing;self.twoFingerUndo=twoFingerUndo;self.transparentPaper=transparentPaper;self.advancedBrushState=advancedBrushState;self.advancedColourState=advancedColourState;self.advancedPaperSurface=advancedPaperSurface;self.advancedGuideState=advancedGuideState;self.advancedMaterialFavorites=advancedMaterialFavorites;self.advancedAnimationState=advancedAnimationState;self.advancedToolPresetState=advancedToolPresetState;self.advancedInputSettings=advancedInputSettings;self.advancedSelectionAntiAlias=advancedSelectionAntiAlias;self.paperFeatures=paperFeatures
    }
    public func requiredPaperFeatures()->[String]{
        var features=[String]()
        let storedBrush=brush.advancedBrush?.hasPaperGeometry==true || presets.contains{$0.advancedBrush?.hasPaperGeometry==true} ||
            (workspacePresets ?? []).contains{$0.brush.advancedBrush?.hasPaperGeometry==true}
        let storedLibrary=advancedBrushState?.hasPaperGeometry==true || advancedToolPresetState?.hasPaperProfileReferences==true
        let storedMarks=frames.contains{f in f.layers.contains{l in l.objects.contains{$0.advancedBrush?.hasPaperGeometry==true}}}
        if storedBrush || storedLibrary || storedMarks{features.append("brush-geometry")}
        if advancedColourState?.savedPalettes.contains(where:{$0.colors.count>12})==true{features.append("palette-18")}
        if advancedSelectionAntiAlias==true{features.append("selection-antialias")}
        if advancedBrushState?.hasPaperPresetMetadata==true{features.append("brush-preset-metadata")}
        if advancedInputSettings?.hasPaperInput==true{features.append("stylus-input")}
        if advancedAnimationState?.hasPaperAnimation==true{features.append("animation-playback")}
        return features.sorted()
    }
    public func normalizedPaperSchema()->DrawingDocument{
        let features=requiredPaperFeatures(),version=features.isEmpty ? 1:2
        let marker=features.isEmpty ? nil:features
        let aa:Bool?=advancedSelectionAntiAlias==true ? true:nil
        if schemaVersion==version && paperFeatures==marker && advancedSelectionAntiAlias==aa{return self}
        var d=self;d.schemaVersion=version;d.paperFeatures=marker;d.advancedSelectionAntiAlias=aa
        return d
    }
    public var activeFrame:DrawingFrame{frames.first{$0.id==activeFrameId} ?? frames.first ?? DrawingFrame()}
    public var activeLayer:DrawingLayer{activeFrame.layers.first{$0.id==activeLayerId} ?? activeFrame.layers.first ?? DrawingLayer()}
    public var isValid:Bool {
        let features=requiredPaperFeatures()
        guard schemaVersion==(features.isEmpty ? 1:2),paperFeatures==(features.isEmpty ? nil:features),advancedSelectionAntiAlias != false,validDrawingID(id),(1...240).contains(title.count),(64...4096).contains(width),(64...4096).contains(height),
          width*height<=16777216,validDrawingColor(background),validDrawingColor(secondaryColor),guide.isValid,brush.isValid,
          (1...60).contains(frames.count),Set(frames.map{$0.id}).count==frames.count,frames.allSatisfy({$0.isValid}),
          presets.count<=64,Set(presets.map{$0.id}).count==presets.count,presets.allSatisfy({$0.isValid}),
          favorites.count<=128,recent.count<=24,Set(favorites).count==favorites.count,Set(recent).count==recent.count,
          (favorites+recent).allSatisfy({DrawingCatalog.find($0) != nil}),
          let frame=frames.first(where:{$0.id==activeFrameId}),frame.layers.contains(where:{$0.id==activeLayerId}) else{return false}
        if advancedBrushState?.isValid==false || advancedColourState?.isValid==false{return false}
        if let surface=advancedPaperSurface,AdvancedPaperSurface(rawValue:surface)==nil{return false}
        if let state=advancedGuideState,!state.isValid(){return false}
        if let favorites=advancedMaterialFavorites,favorites.count>64 || Set(favorites).count != favorites.count || favorites.contains(where:{AdvancedMaterialCatalog.profile($0)==nil}){return false}
        if let presets=advancedToolPresetState,!presets.isValid{return false}
        if frames.contains(where:{$0.layers.contains{!AdvancedEffectLimits.layer(width,height,$0)}}){return false}
        if let dpi=resolutionDpi,!(36...1200).contains(dpi){return false}
        let colors=swatches ?? [],workspaces=workspacePresets ?? []
        guard colors.count<=64,Set(colors).count==colors.count,colors.allSatisfy(validDrawingColor),
          workspaces.count<=32,Set(workspaces.map{$0.id}).count==workspaces.count,workspaces.allSatisfy({$0.isValid})else{return false}
        let allLayers=frames.flatMap{$0.layers};let objects=allLayers.flatMap{$0.objects}
        if let input=advancedInputSettings,!input.isValid{return false}
        if let state=advancedAnimationState,Set(allLayers.map{$0.id}).count != allLayers.count || Set(objects.map{$0.id}).count != objects.count || !state.referencesExist(frameIds:Set(frames.map{$0.id}),objectIds:Set(objects.map{$0.id}),layerIds:Set(allLayers.map{$0.id})){return false}
        if let state=advancedToolPresetState{var ids=Set(state.vectorPresets.map{$0.id});ids.formUnion(state.effectPresets.map{$0.id});ids.formUnion(state.toolSets.map{$0.id});ids.formUnion(state.layoutPresets.map{$0.id});ids.formUnion((advancedBrushState ?? AdvancedBrushState()).allProfiles.map{$0.id});if state.shortcuts?.values.contains(where:{!ids.contains($0)})==true || state.tags?.keys.contains(where:{!ids.contains($0)})==true{return false}}
        var vectorCount:Int=0
        for object in objects{
            if let region=object.vectorRegion{
                for contour in region.contours{vectorCount += contour.nodes.count}
            }
            if let textPath=object.advancedTextPath{
                for contour in textPath.contours{vectorCount += contour.nodes.count}
            }
        }
        if vectorCount>180000{return false}
        var bytes:Int=0
        for layer in allLayers{
            bytes += layer.advancedMaterial?.customImage?.pngBase64.utf8.count ?? 0
            bytes += layer.rasterMaskBase64?.utf8.count ?? 0
        }
        for object in objects{bytes += object.imageBase64?.utf8.count ?? 0}
        if bytes>6*1024*1024{return false}
        let pointCount=objects.reduce(0){$0+$1.points.count}
        let imageBytes=objects.reduce(0){$0+($1.imageBase64?.utf8.count ?? 0)}
        let maskBytes=frames.flatMap{$0.layers}.reduce(0){$0+($1.rasterMaskBase64?.utf8.count ?? 0)}
        guard objects.count<=12000,pointCount<=180000,imageBytes+maskBytes<=6*1024*1024 else{return false}
        var estimated:Int=0
        for object in objects{
            estimated += 512
            if object.advancedBrush != nil{estimated += 768}
            estimated += object.points.count*120
            estimated += object.text.utf8.count*6
            estimated += object.imageBase64?.utf8.count ?? 0
        }
        for f in frames{for l in f.layers{estimated += 512+l.mask.count*120+(l.rasterMaskBase64?.utf8.count ?? 0)}}
        return estimated+(advancedBrushState?.editableCount ?? 0)*1024+(advancedColourState?.savedPalettes.count ?? 0)*1024<=7*1024*1024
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
        DrawingTool("select.magic","Magic Wand","selection","select","Select a connected pixel region"),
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
        DrawingTool("diagram.note","Diagram Note","diagrams","action","Editable text annotation"),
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
        DrawingTool("import.psd","Import PSD","import-export","action","Open compatible RGB PSD layers","Essential"),
        DrawingTool("export.psd","Export PSD","import-export","action","Export compatible raster layers","Essential"),
        DrawingTool("import.project","Import Drawing Project","import-export","action","Open editable .gdraw project","Essential"),
        DrawingTool("export.project","Export Drawing Project","import-export","action","Save editable .gdraw project","Essential"),
        DrawingTool("export.gif","Export Animated GIF","import-export","action","Export actual animation frames","Essential"),
        DrawingTool("import.svg","Import SVG (supported shapes)","import-export"),DrawingTool("share.png","Share PNG","import-export"),DrawingTool("color.harmony","Colour Harmony","colour"),DrawingTool("select.all","Select All","selection"),
        DrawingTool("blend.mix","Wet Mix","erasing","blend","Mix neighboring actual pixels"),
        DrawingTool("blend.blur","Gaussian-like Blur","erasing","blend","Diffuse nearby ink with a wider soft kernel"),
        DrawingTool("select.refine","Refine Selection","selection","action","Grow or shrink a connected pixel selection"),
        DrawingTool("layer.effect","Layer Effects","layers","action","Reversible whole-layer tone filter"),
        DrawingTool("effect.contrast","Contrast","effects","action","Adjust pixel contrast"),
        DrawingTool("effect.autoTone","Smart Auto Tone","effects","action","Local histogram-based enhancement, not AI"),
        DrawingTool("effect.learned-denoise","Learned Denoise (On-device)","effects","action","Local trained illustration-noise model"),
        DrawingTool("paper.resolution","Print Resolution","canvas","action","Set print density in DPI"),
        DrawingTool("color.swatches","Saved Swatches","colour","action","Save and recall personal colors"),
        DrawingTool("preset.workspace","Workspace Presets","presets","action","Save and restore studio tool settings"),
        DrawingTool("text.mono","Monospace Text","text","action","Editable fixed-width text"),
        DrawingTool("material.sticker","Heart Sticker","materials","stamp","Outlined heart motif","Artistic"),
        DrawingTool("stamp.pattern","Diamond Pattern","materials","stamp","Repeated diamond pattern","Artistic"),
        DrawingTool("stylus.shortcuts","Stylus & Gestures","stylus","action","Finger drawing and optional two-finger tap undo")]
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
    public static func encode(_ input:DrawingDocument)throws->Data{
        guard input.schemaVersion==1 && input.paperFeatures==nil || input.isValid else{throw Failure.invalidDocument}
        let doc=input.normalizedPaperSchema()
        guard doc.isValid else{throw Failure.invalidDocument}
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let data=try encoder.encode(doc)
        guard data.count<=maximumBytes else{throw Failure.tooLarge};return data
    }
    public static func decode(_ bytes:Data)throws->DrawingDocument{
        guard bytes.count<=maximumBytes else{throw Failure.tooLarge}
        // Validate the original UTF-8 bytes and decoded-key uniqueness before
        // Foundation can silently choose one duplicate value or recover input.
        do{try validateStrictPrivateJSON(bytes)}catch{throw Failure.invalidDocument}
        let doc=try JSONDecoder().decode(DrawingDocument.self,from:bytes)
        guard doc.isValid else{throw Failure.invalidDocument};return doc
    }
}
/// An inspector operation is bound to its exact document, frame and item.
public struct DrawingLayerPropertyTarget: Hashable, Sendable {
    public let documentID:String
    public let frameID:String
    public let itemID:String
    public let isGroup:Bool
    public init(documentID:String,frameID:String,itemID:String,isGroup:Bool){
        self.documentID=documentID;self.frameID=frameID;self.itemID=itemID;self.isGroup=isGroup
    }
}

public struct DrawingEngine:Sendable {
    public private(set) var document:DrawingDocument
    public private(set) var toolId:String
    public var brush:DrawingBrushPreset{document.brush}
    public private(set) var preview:DrawingObject?
    public private(set) var selection:Set<String>=[]
    private var gesture:[DrawingPoint]=[]
    private var blendSample:String?
    private var gestureBrush:DrawingBrushPreset?
    private var advancedPast:[AdvancedBrushSettings]=[]
    private var advancedFuture:[AdvancedBrushSettings]=[]
    public private(set) var selectionOutline:[DrawingPoint]=[]
    public var selectionGesture:[DrawingPoint]{DrawingCatalog.find(toolId)?.kind=="select" ? advancedPolygonVertices+gesture:[]}
    private var past:[DrawingDocument]=[];private var future:[DrawingDocument]=[]
    private struct LayerOpacityGesture:Sendable {
        let token:UUID
        let target:DrawingLayerPropertyTarget
        let original:DrawingDocument
        var latest:DrawingDocument
        let originalPast:[DrawingDocument]
        let originalFuture:[DrawingDocument]
        var recorded=false
    }
    private var layerOpacityGesture:LayerOpacityGesture?
    public var canUndo:Bool{!past.isEmpty};public var canRedo:Bool{!future.isEmpty}
    public init(document:DrawingDocument=DrawingDocument()){
        let normalized=document.normalizedPaperSchema()
        self.document=(document.schemaVersion==1 && document.paperFeatures==nil || document.isValid) && normalized.isValid ? normalized:DrawingDocument()
        self.toolId=Self.activeBrushTool(self.document.brush.toolId)
        self.advancedSelectionSettings=AdvancedSelectionSettings(antiAlias:self.document.advancedSelectionAntiAlias==true)
    }
    public var advancedBrushState:AdvancedBrushState{document.advancedBrushState ?? AdvancedBrushState()}
    public var canUndoAdvancedBrushEdit:Bool{!advancedPast.isEmpty}
    public var canRedoAdvancedBrushEdit:Bool{!advancedFuture.isEmpty}
    @discardableResult private mutating func applyAdvancedState(_ state:AdvancedBrushState,activate:Bool=true,includeColor:Bool=false)->Bool{
        guard state.isValid else{reportError("The advanced brush library limit was reached or a setting is invalid.");return false}
        var d=document;let profile=state.selectedProfile,settings=profile.settings
        if activate{
            d.brush.name=profile.name;d.brush.toolId=profile.baseToolId;advancedSelectionActive=false;d.brush.size=settings.size;d.brush.opacity=settings.opacity
            d.brush.smoothing=settings.smoothing;d.brush.pressure=true;d.brush.tilt=true;d.brush.advancedBrush=settings
            if includeColor,let color=profile.presetColor{d.brush.color=color;d.advancedColourState=advancedColourState.recording(color)}
            guard d.brush.isValid else{return false};cancel();toolId=profile.baseToolId
        }
        d.advancedBrushState=state;preferences(d);return true
    }
    @discardableResult public mutating func selectAdvancedBrush(_ id:String)->Bool{selectAdvancedBrush(id,includeColor:true)}
    @discardableResult public mutating func selectAdvancedBrush(_ id:String,includeColor:Bool)->Bool{
        guard let next=advancedBrushState.selecting(id)else{return false}
        if next.selectedId != advancedBrushState.selectedId{advancedPast.removeAll();advancedFuture.removeAll()}
        return applyAdvancedState(next,includeColor:includeColor)
    }
    /// Apply an explicit candidate without altering the saved profile.
    @discardableResult public mutating func applyPaperBrushPreset(id:String,sourceBrushID:String?=nil,settings:AdvancedBrushSettings,includeColor:Bool)->Bool{
        let old=advancedBrushState
        guard settings.isValid,sourceBrushID.map({id in old.allProfiles.contains{$0.id==id}}) ?? true,var next=old.selecting(id)else{return false}
        next.draftSettings=settings;next.draftSourceBrushId=sourceBrushID==id ? nil:sourceBrushID
        guard applyAdvancedState(next,includeColor:includeColor)else{return false}
        if old.selectedId != id || old.draftSourceBrushId != next.draftSourceBrushId{advancedPast.removeAll();advancedFuture.removeAll()}
        else if old.selectedProfile.settings != settings{advancedPast.append(old.selectedProfile.settings);if advancedPast.count>32{advancedPast.removeFirst()};advancedFuture.removeAll()}
        return true
    }
    @discardableResult public mutating func updateAdvancedBrushSettings(_ settings:AdvancedBrushSettings)->Bool{
        guard settings.isValid else{reportError("Choose valid advanced brush settings.");return false}
        var state=advancedBrushState;let old=state.selectedProfile.settings
        if old==settings{return applyAdvancedState(state)}
        state.draftSettings=settings;guard applyAdvancedState(state)else{return false}
        advancedPast.append(old);if advancedPast.count>32{advancedPast.removeFirst()};advancedFuture.removeAll();return true
    }
    @discardableResult public mutating func resetAdvancedBrush()->Bool{
        var state=advancedBrushState
        if state.draftSourceBrushId==nil{return updateAdvancedBrushSettings(state.savedSelectedProfile.settings)}
        state.draftSettings=nil;state.draftSourceBrushId=nil
        guard applyAdvancedState(state)else{return false};advancedPast.removeAll();advancedFuture.removeAll();return true
    }
    @discardableResult public mutating func undoAdvancedBrushEdit()->Bool{
        guard let next=advancedPast.popLast()else{return false}
        var state=advancedBrushState;let old=state.selectedProfile.settings;state.draftSettings=next
        guard applyAdvancedState(state)else{advancedPast.append(next);return false};advancedFuture.append(old);return true
    }
    @discardableResult public mutating func redoAdvancedBrushEdit()->Bool{
        guard let next=advancedFuture.popLast()else{return false}
        var state=advancedBrushState;let old=state.selectedProfile.settings;state.draftSettings=next
        guard applyAdvancedState(state)else{advancedFuture.append(next);return false};advancedPast.append(old);return true
    }
    @discardableResult public mutating func saveAdvancedBrush(_ name:String,asNew:Bool=true)->Bool{saveAdvancedBrush(name,asNew:asNew,includeColor:nil)}
    @discardableResult public mutating func saveAdvancedBrush(_ name:String,asNew:Bool=true,includeColor:Bool?)->Bool{
        guard let state=advancedBrushState.saved(name,asNew:asNew,includeColor:includeColor,selectedColor:brush.color)else{reportError("Name the brush or free a custom brush slot.");return false}
        guard applyAdvancedState(state)else{return false};advancedPast.removeAll();advancedFuture.removeAll();return true
    }
    @discardableResult public mutating func deleteAdvancedBrush(_ id:String)->Bool{
        let state=advancedBrushState;guard let next=state.removing(id)else{return false}
        let selected=state.selectedId==id;if selected{advancedPast.removeAll();advancedFuture.removeAll()}
        return applyAdvancedState(next,activate:selected&&brush.advancedBrush != nil)
    }
    @discardableResult public mutating func toggleAdvancedBrushFavorite(_ id:String)->Bool{
        var state=advancedBrushState;guard state.allProfiles.contains(where:{$0.id==id})else{return false}
        if state.favorites.contains(id){state.favorites.removeAll{$0==id}}else{state.favorites.append(id)}
        return applyAdvancedState(state,activate:false)
    }
    @discardableResult public mutating func createAdvancedBrushCollection(_ name:String,brushIds:[String])->Bool{
        guard let next=advancedBrushState.addingCollection(name,brushIds:brushIds)else{return false}
        return applyAdvancedState(next,activate:false)
    }
    @discardableResult public mutating func removeAdvancedBrushCollection(_ id:String)->Bool{
        var state=advancedBrushState;state.collections.removeAll{$0.id==id};return applyAdvancedState(state,activate:false)
    }
    public func exportAdvancedBrushes(_ ids:[String])throws->Data{
        let s=advancedBrushState,chosen=Set(ids)
        let profiles=s.allProfiles.filter{chosen.contains($0.id)}.map{$0.id==s.selectedId ? s.selectedProfile:$0}
        guard !chosen.isEmpty,chosen.count<=128,profiles.count==chosen.count else{throw AdvancedBrushCodec.Failure.invalidPack}
        let sets=s.collections.filter{$0.brushIds.allSatisfy{chosen.contains($0)}}
        return try AdvancedBrushCodec.encodePack(AdvancedBrushPack(profiles:profiles,collections:sets))
    }
    @discardableResult public mutating func importAdvancedBrushes(_ data:Data)->Bool{
        guard let pack=try? AdvancedBrushCodec.decodePack(data)else{reportError("This is not a supported Grapsee brush pack.");return false}
        guard let state=advancedBrushState.importing(pack)else{reportError("The brush pack exceeds the editable library limit.");return false}
        return applyAdvancedState(state,activate:false)
    }
    public var advancedColourState:AdvancedColourState{document.advancedColourState ?? AdvancedColourState()}
    @discardableResult public mutating func setAdvancedForeground(_ color:String,opacity:Double?=nil)->Bool{
        guard let c=AdvancedColourMath.canonical(color),validNumber(opacity ?? brush.opacity,0,1)else{return false}
        setBrush(opacity:opacity,color:c);var d=document;d.advancedColourState=advancedColourState.recording(c);preferences(d);return true
    }
    @discardableResult public mutating func setAdvancedBackgroundColor(_ color:String)->Bool{
        guard let c=AdvancedColourMath.canonical(color)else{return false}
        var d=document;d.secondaryColor=c;d.advancedColourState=advancedColourState.recording(c);preferences(d);return true
    }
    @discardableResult public mutating func swapAdvancedColours()->Bool{
        guard let fg=AdvancedColourMath.canonical(brush.color),let bg=AdvancedColourMath.canonical(document.secondaryColor)else{return false}
        setBrush(color:bg);var d=document;d.secondaryColor=fg;d.advancedColourState=advancedColourState.recording(bg);preferences(d);return true
    }
    @discardableResult public mutating func saveAdvancedPalette(_ name:String,colors:[String])->Bool{
        guard let next=advancedColourState.adding(name:name,colors:colors)else{reportError("Choose 2–18 unique valid colours and a palette name.");return false}
        var d=document;d.advancedColourState=next;preferences(d);return true
    }
    @discardableResult public mutating func removeAdvancedPalette(_ id:String)->Bool{
        guard let next=advancedColourState.removing(id)else{return false}
        var d=document;d.advancedColourState=next;preferences(d);return true
    }
    @discardableResult public mutating func applyAdvancedPalette(_ id:String)->Bool{
        let state=advancedColourState
        guard let palette=(state.savedPalettes+AdvancedColourMath.libraryPalettes).first(where:{$0.id==id})else{return false}
        let next=state.selecting(id) ?? AdvancedColourState(savedPalettes:state.savedPalettes,recentColors:state.recentColors,activePaletteId:nil)
        setBrush(color:palette.colors[0]);var d=document;d.secondaryColor=palette.colors[1]
        d.advancedColourState=next.recording(palette.colors[1]).recording(palette.colors[0]);preferences(d);return true
    }
    @discardableResult public mutating func clearAdvancedRecentColours()->Bool{
        let state=advancedColourState;var d=document
        d.advancedColourState=AdvancedColourState(savedPalettes:state.savedPalettes,recentColors:[],activePaletteId:state.activePaletteId)
        preferences(d);return true
    }
    @discardableResult public mutating func setAdvancedPaperSurface(_ id:String?,useDefaultColor:Bool=false)->Bool{
        let surface=id.flatMap{AdvancedPaperSurface(rawValue:$0)}
        if id != nil,surface==nil{reportError("Unknown paper material.");return false}
        var d=document;d.advancedPaperSurface=id
        if let surface{d.paperTexture=surface != .smooth;if useDefaultColor{d.background=surface.defaultHex}}
        return commit(d)
    }
    @discardableResult public mutating func setAdvancedPaperDimensions(width:Int,height:Int,dpi:Int)->Bool{
        guard AdvancedPaperPresets.valid(width:width,height:height),(36...1200).contains(dpi)else{reportError("Paper must be 64–4096 px per side with 36–1200 DPI.");return false}
        if document.frames.contains(where:{$0.layers.contains{!AdvancedEffectLimits.layer(width,height,$0)}}){
            reportError("Remove effects or materials that exceed the new paper’s processing limits before resizing.");return false
        }
        var d=document;d.width=width;d.height=height;d.resolutionDpi=dpi;return commit(d)
    }
    @discardableResult public mutating func setAdvancedPaperPreset(_ id:String,dpi:Int)->Bool{
        guard let dimensions=AdvancedPaperPresets.fromId(id,dpi:dpi)else{reportError("The chosen size and print density exceed the supported paper bounds.");return false}
        return setAdvancedPaperDimensions(width:dimensions.width,height:dimensions.height,dpi:dpi)
    }
    public var advancedGuideState:AdvancedGuideState{document.advancedGuideState ?? AdvancedGuideState()}
    public private(set) var advancedMeasurementActive=false
    public private(set) var advancedMeasurement:GeometryMeasurement?
    private var measuredGuidePoints:[DrawingPoint]=[]
    public var advancedMeasurementPoints:[DrawingPoint]{if advancedMeasurementActive,let first=gesture.first,let last=gesture.last{return [first,last]};return measuredGuidePoints}
    @discardableResult public mutating func setAdvancedGuideState(_ state:AdvancedGuideState)->Bool{
        guard state.isValid(),(try? state.paths(width:document.width,height:document.height)) != nil else{reportError("Guide spacing is too dense for this paper.");return false};var d=document;d.advancedGuideState=state;return commit(d)
    }
    @discardableResult public mutating func clearAdvancedGuideState()->Bool{var d=document;d.advancedGuideState=nil;return commit(d)}
    public func measureAdvancedGuide(from:GeometryPoint,to:GeometryPoint)->GeometryMeasurement?{try? advancedGuideState.measurement(a:from,b:to,dpi:Double(document.resolutionDpi ?? 300))}
    @discardableResult public mutating func beginAdvancedMeasurement()->Bool{cancel();clearSelection();advancedSelectionActive=false;advancedMeasurementActive=true;advancedMeasurement=nil;measuredGuidePoints=[];toolId="select.lasso";return true}
    public mutating func clearAdvancedMeasurement(){advancedMeasurementActive=false;advancedMeasurement=nil;measuredGuidePoints=[];cancel()}
    private var objectSnapAnchors:[GeometryPoint]=[]
    private var perspectiveAnchor:GeometryPoint?
    private mutating func prepareObjectSnap(){
        guard document.advancedGuideState?.snapObjects==true else{objectSnapAnchors=[];return};let w=Double(document.width),h=Double(document.height)
        let all=document.activeFrame.layers.filter{AdvancedLayerTree.visible($0,frame:document.activeFrame)}.flatMap{$0.objects}.filter{$0.objectVisible != false && !["erase","blend"].contains($0.kind) && !["canvas","region-cut"].contains($0.shape)}.suffix(192)
        objectSnapAnchors=all.flatMap{o -> [GeometryPoint] in
            let rect:GeometryRect?
            if let region=o.vectorRegion{rect=try? AdvancedVector.bounds(AdvancedVector.physical(region,width:document.width,height:document.height))}else{let pts=geometry(o).0;if let x=pts.map({$0.x}).min(),let y=pts.map({$0.y}).min(){rect=GeometryRect(x:x*w,y:y*h,width:(pts.map{$0.x}.max()!-x)*w,height:(pts.map{$0.y}.max()!-y)*h)}else{rect=nil}}
            guard let r=rect else{return []};return [GeometryPoint(x:r.x,y:r.y),GeometryPoint(x:r.x+r.width,y:r.y),GeometryPoint(x:r.x+r.width,y:r.y+r.height),GeometryPoint(x:r.x,y:r.y+r.height),r.center]
        }
    }
    private mutating func advancedSnap(_ point:DrawingPoint,state:AdvancedGuideState)->GeometryPoint{
        let w=Double(document.width),h=Double(document.height),p=GeometryPoint(x:point.x*w,y:point.y*h),tolerance=max(4,min(w,h)*0.012)
        if state.dynamicPerspective==true,state.mode=="perspective",state.perspectiveKind != "curved",let first=gesture.first{
            let start=GeometryPoint(x:first.x*w,y:first.y*h)
            func project(_ v:GeometryPoint)->GeometryPoint{let dx=start.x-v.x,dy=start.y-v.y,denom=dx*dx+dy*dy;guard denom>=1e-9 else{return p};let t=((p.x-v.x)*dx+(p.y-v.y)*dy)/denom;return GeometryPoint(x:v.x+t*dx,y:v.y+t*dy)}
            if hypot(p.x-start.x,p.y-start.y)>2,perspectiveAnchor==nil{perspectiveAnchor=state.vanishingPoints.map{GeometryPoint(x:$0.x*w,y:$0.y*h)}.filter{hypot($0.x-start.x,$0.y-start.y)>1e-6}.min{a,b in let aa=project(a),bb=project(b);return hypot(aa.x-p.x,aa.y-p.y)<hypot(bb.x-p.x,bb.y-p.y)}}
            if let perspectiveAnchor{return project(perspectiveAnchor)}
        }
        var guide=state;if state.dynamicPerspective==true,state.mode=="perspective"{guide.guideSnap=true}
        let q=(try? guide.snap(point:p,width:document.width,height:document.height,tolerance:tolerance)) ?? p
        if state.snapObjects==true,let anchor=objectSnapAnchors.min(by:{hypot($0.x-p.x,$0.y-p.y)<hypot($1.x-p.x,$1.y-p.y)}){let distance=hypot(anchor.x-p.x,anchor.y-p.y);if distance<=tolerance && (q==p || distance<hypot(q.x-p.x,q.y-p.y)){return anchor}}
        return q
    }
    private var mirrorIds:[String]=[]
    private func mirroredMarks(_ mark:DrawingObject)->[DrawingObject]{
        let symmetry=document.advancedGuideState?.symmetry ?? "none";guard symmetry != "none",["stroke","erase","blend","path","shape","stamp"].contains(mark.kind)else{return [mark]}
        var flips:[(Bool,Bool)]=[];if symmetry=="horizontal" || symmetry=="both"{flips.append((false,true))};if symmetry=="vertical" || symmetry=="both"{flips.append((true,false))};if symmetry=="both"{flips.append((true,true))}
        return [mark]+flips.enumerated().compactMap{index,flip in let (x,y)=flip;let points=mark.points.map{p in var q=p;if x{q.x=1-p.x};if y{q.y=1-p.y};return q};guard points != mark.points else{return nil};var value=mark;value.id=index<mirrorIds.count ? mirrorIds[index]:drawingID();value.points=points;if var brush=value.advancedBrush{brush.flipX=brush.flipX != x;brush.flipY=brush.flipY != y;value.advancedBrush=brush};return value}
    }
    public var advancedInputSettings:AdvancedInputSettings{document.advancedInputSettings ?? AdvancedInputSettings(fingerDrawing:document.fingerDrawing != false,twoFingerTap:document.twoFingerUndo==true ? "undo":"none",threeFingerTap:"none")}
    @discardableResult public mutating func setAdvancedInputSettings(_ settings:AdvancedInputSettings)->Bool{
        guard settings.isValid else{reportError("Invalid stylus calibration or gesture settings.");return false}
        cancel();var d=document;d.advancedInputSettings=settings;d.fingerDrawing=settings.fingerDrawing;d.twoFingerUndo=settings.twoFingerTap=="undo";preferences(d);return true
    }
    @discardableResult public mutating func switchAdvancedTool()->Bool{
        let previous=document.recent.first(where:{$0 != toolId && ["stroke","erase","blend","shape","path"].contains(DrawingCatalog.find($0)?.kind ?? "")}) ?? (toolId=="pencil.graphite" ? "erase.hard":"pencil.graphite")
        return selectTool(previous)
    }
    private var diagramDragID:String?
    private var diagramDragStart:DrawingPoint?
    private var diagramDragGraph:GeometryDiagramGraph?
    private var diagramDraft:GeometryDiagramGraph?
    @discardableResult public mutating func beginAdvancedDiagramGesture(_ point:DrawingPoint)->String?{beginAdvancedDiagramGesture(point,visibleNodeID:nil)}
    @discardableResult public mutating func beginAdvancedDiagramGesture(_ point:DrawingPoint,visibleNodeID:String?)->String?{
        cancel();guard layerEditable(document.activeLayer),let graph=advancedDiagramGraph else{return nil}
        let x=point.x*Double(document.width),y=point.y*Double(document.height)
        // Native hit testing supplies the visible topmost shape, not its bounding box.
        // Keep the original rect fallback for callers that do not provide a pick.
        let n:GeometryDiagramNode?
        if let visibleNodeID{n=graph.nodes.first{$0.id==visibleNodeID}}else{n=graph.nodes.last(where:{x >= $0.rect.x && x <= $0.rect.x+$0.rect.width && y >= $0.rect.y && y <= $0.rect.y+$0.rect.height})}
        guard let n else{return nil}
        diagramDragID=n.id;diagramDragStart=point;diagramDragGraph=graph;diagramDraft=graph;return n.id
    }
    public mutating func appendAdvancedDiagramGesture(_ point:DrawingPoint){
        guard let id=diagramDragID,let start=diagramDragStart,let graph=diagramDragGraph,let node=graph.nodes.first(where:{$0.id==id})else{return}
        let r=node.rect,x=min(max(0,Double(document.width)-r.width),max(0,r.x+(point.x-start.x)*Double(document.width))),y=min(max(0,Double(document.height)-r.height),max(0,r.y+(point.y-start.y)*Double(document.height)))
        diagramDraft=try? DrawingDiagramLayout.moveNode(graph:graph,id:id,rect:GeometryRect(x:x,y:y,width:r.width,height:r.height))
    }
    @discardableResult public mutating func endAdvancedDiagramGesture()->Bool{guard let graph=diagramDraft else{return false};let unchanged=graph==diagramDragGraph;cancelAdvancedDiagramGesture();return !unchanged&&setAdvancedDiagramGraph(graph)}
    public mutating func cancelAdvancedDiagramGesture(){diagramDragID=nil;diagramDragStart=nil;diagramDragGraph=nil;diagramDraft=nil}
    public var advancedDiagramGraph:GeometryDiagramGraph?{document.activeLayer.advancedDiagramGraph.flatMap{try? AdvancedDiagramState.physical(graph:$0,width:document.width,height:document.height)}}
    @discardableResult public mutating func setAdvancedDiagramGraph(_ graph:GeometryDiagramGraph?,style:AdvancedDiagramStyle?=nil)->Bool{
        var layer=document.activeLayer;guard layerEditable(layer)else{reportError(layerEditError(layer));return false};let selected=style ?? layer.advancedDiagramStyle ?? AdvancedDiagramStyle();guard selected.isValid else{return false}
        do{layer.advancedDiagramGraph=try graph.map{try AdvancedDiagramState.normalized(graph:$0,width:document.width,height:document.height)};layer.advancedDiagramStyle=graph==nil ? nil:selected;return commit(onLayer(layer))}catch{reportError(error.localizedDescription);return false}
    }
    /// Paper Add branch is one real edit: place and normalize only the new
    /// node, preserve the exact stored prior nodes/edges/style, and add the
    /// explicit connector if supplied. Explicit Layout remains a separate tool.
    @discardableResult public mutating func appendPaperDiagramNode(_ node:GeometryDiagramNode,edge:GeometryDiagramEdge?,kind:String,style:AdvancedDiagramStyle,gap:Double=16)->Bool{
        var layer=document.activeLayer
        guard layerEditable(layer)else{reportError(layerEditError(layer));return false}
        guard style.isValid else{reportError("Invalid diagram style.");return false}
        let stored=layer.advancedDiagramGraph,prior=advancedDiagramGraph
        guard stored==nil || prior != nil else{reportError("The current diagram geometry is unavailable.");return false}
        let previous=prior?.nodes ?? []
        guard !previous.contains(where:{$0.id==node.id}),edge.map({item in item.toId==node.id && previous.contains(where:{$0.id==item.fromId})}) ?? true else{
            reportError("The diagram branch source changed.");return false
        }
        let w=Double(document.width),h=Double(document.height)
        let paper=GeometryRect(x:w*0.05,y:h*0.05,width:w*0.9,height:h*0.9)
        let anchor=previous.first(where:{$0.id==edge?.fromId})?.rect.center ?? paper.center
        do{
            guard let rect=try DrawingDiagramLayout.paperFreeBranchRect(old:previous,size:node.rect,paper:paper,anchor:anchor,gap:gap) else{
                reportError("No free room for this branch. Move existing nodes, resize the canvas, or use explicit layout controls.");return false
            }
            var placed=node;placed.rect=rect
            let actualKind=stored?.kind ?? kind
            // Normalize one validated node only; never multiply/divide the
            // previous normalized coordinates and disturb their exact bits.
            let one=GeometryDiagramGraph(nodes:[placed],edges:[],kind:actualKind,rootId:placed.id)
            let normalized=try AdvancedDiagramState.normalized(graph:one,width:document.width,height:document.height)
            guard let newNode=normalized.nodes.first else{reportError("Invalid diagram branch.");return false}
            var exact=stored ?? GeometryDiagramGraph(nodes:[],edges:[],kind:actualKind,rootId:newNode.id)
            exact.nodes.append(newNode);if let edge{exact.edges.append(edge)}
            guard exact.isValid(normalized:true)else{reportError("Invalid diagram branch.");return false}
            layer.advancedDiagramGraph=exact
            if stored==nil{layer.advancedDiagramStyle=style}
            return commit(onLayer(layer))
        }catch{reportError(error.localizedDescription);return false}
    }
    @discardableResult public mutating func setAdvancedDiagramStyle(_ style:AdvancedDiagramStyle)->Bool{var l=document.activeLayer;guard l.advancedDiagramGraph != nil,style.isValid,layerEditable(l)else{return false};l.advancedDiagramStyle=style;return commit(onLayer(l))}
    @discardableResult public mutating func setDiagramNodePaint(_ id:String,paint:AdvancedDiagramNodePaint?)->Bool{
        var layer=document.activeLayer
        guard layerEditable(layer)else{reportError(layerEditError(layer));return false}
        guard var graph=layer.advancedDiagramGraph,paint?.isValid != false,
              let i=graph.nodes.firstIndex(where:{$0.id==id})else{return false}
        let next=paint?.isEmpty == true ? nil:paint
        guard graph.nodes[i].paint != next else{return false}
        graph.nodes[i].paint=next;layer.advancedDiagramGraph=graph;return commit(onLayer(layer))
    }
    @discardableResult public mutating func setDiagramEdgePaint(_ id:String,paint:AdvancedDiagramEdgePaint?)->Bool{
        var layer=document.activeLayer
        guard layerEditable(layer)else{reportError(layerEditError(layer));return false}
        guard var graph=layer.advancedDiagramGraph,paint?.isValid != false,
              let i=graph.edges.firstIndex(where:{$0.id==id})else{return false}
        let next=paint?.isEmpty == true ? nil:paint
        guard graph.edges[i].paint != next else{return false}
        graph.edges[i].paint=next;layer.advancedDiagramGraph=graph;return commit(onLayer(layer))
    }
    @discardableResult public mutating func setAdvancedMaterial(_ overlay:AdvancedMaterialOverlay?)->Bool{
        if let overlay,!overlay.isValid || !AdvancedEffectLimits.raster(document.width,document.height){reportError("Materials support up to 4,194,304 paper pixels and 4096 per side.");return false}
        var layer=document.activeLayer;guard layerEditable(layer)else{reportError(layerEditError(layer));return false};layer.advancedMaterial=overlay;return commit(onLayer(layer))
    }
    @discardableResult public mutating func setAdvancedImageEffects(_ stack:AdvancedEffectStack?)->Bool{
        if let stack,!stack.isValid || !AdvancedEffectLimits.allows(document.width,document.height,stack){reportError("Effects support up to 4,194,304 paper pixels; learned restore supports 2048 per side.");return false}
        var layer=document.activeLayer;guard layerEditable(layer)else{reportError(layerEditError(layer));return false};layer.advancedImageEffects=stack;return commit(onLayer(layer))
    }
    @discardableResult public mutating func toggleAdvancedMaterialFavorite(_ id:String)->Bool{
        guard AdvancedMaterialCatalog.profile(id) != nil else{return false};var d=document,ids=d.advancedMaterialFavorites ?? []
        if let i=ids.firstIndex(of:id){ids.remove(at:i)}else{ids.append(id)};guard ids.count<=64 else{return false};d.advancedMaterialFavorites=ids;preferences(d);return true
    }
    @discardableResult public mutating func commitAdvancedImageOperation(_ result:AdvancedImageOperationResult)->Bool{
        let layer=document.activeLayer;guard let old=layer.objects.first(where:{$0.id==result.objectId}),result.documentId==document.id,result.frameId==document.activeFrameId,old==result.original,old.kind=="image",old.shape != "region-cut",layerEditable(layer),layer.alphaLock != true else{reportError("Artwork changed or the layer is locked. Try again.");return false}
        guard validRasterMask(result.pngBase64)else{reportError("The resulting image exceeds the editable PNG limit.");return false};var o=old;o.imageBase64=result.pngBase64;o.liftOrigin=nil
        if let a=result.topLeft,let b=result.bottomRight{o.points=[a,b]};if result.resetLegacyTransform{o.advancedAffine=result.cropAffine;o.rotation=0;o.scaleX=1;o.scaleY=1;o.skewX=0;o.skewY=0};guard o.isValid else{return false}
        return objects(layer.objects.map{$0.id==o.id ? o:$0})
    }
    public var advancedAnimationState:AdvancedAnimationState?{document.advancedAnimationState}
    @discardableResult public mutating func setAdvancedAnimationState(_ state:AdvancedAnimationState?)->Bool{
        if let state,!animationReferences(state,document:document){reportError("Animation references artwork that no longer exists.");return false};var d=document;d.advancedAnimationState=state;return commit(d)
    }
    @discardableResult public mutating func seekAdvancedAnimation(_ timeMs:Int)->Bool{guard let state=document.advancedAnimationState?.seeking(timeMs)else{return false};var d=document;d.advancedAnimationState=state;preferences(d);return true}
    private func animationReferences(_ state:AdvancedAnimationState,document d:DrawingDocument)->Bool{
        let layers=d.frames.flatMap{$0.layers};return state.referencesExist(frameIds:Set(d.frames.map{$0.id}),objectIds:Set(layers.flatMap{$0.objects}.map{$0.id}),layerIds:Set(layers.map{$0.id}))
    }
    private func pruneAnimation(_ d:DrawingDocument)->DrawingDocument{
        guard let state=d.advancedAnimationState,!animationReferences(state,document:d)else{return d};var next=d
        let frames=Set(d.frames.map{$0.id}),layers=d.frames.flatMap{$0.layers},layerIds=Set(layers.map{$0.id}),objectIds=Set(layers.flatMap{$0.objects}.map{$0.id})
        func target(_ id:String,_ kind:String)->Bool{kind=="object" ? objectIds.contains(id):layerIds.contains(id)}
        let scenes=state.scenes.compactMap{item -> AdvancedAnimationScene? in var s=item;let clips=s.clips.filter{frames.contains($0.frameId)};guard var first=clips.first else{return nil};first.durationMs+=first.startMs;first.startMs=0;s.clips=[first]+Array(clips.dropFirst());s.tracks=s.tracks.filter{target($0.targetId,$0.targetKind)};s.motionPaths=s.motionPaths.filter{target($0.targetId,$0.targetKind)};return s}
        if let active=scenes.first(where:{$0.id==state.activeSceneId}) ?? scenes.first{var value=state;value.scenes=scenes;value.activeSceneId=active.id;value.playheadMs=active.id==state.activeSceneId ? min(state.playheadMs,active.durationMs):0;next.advancedAnimationState=value}else{next.advancedAnimationState=nil};return next
    }
    public var advancedToolPresetState:AdvancedToolPresetState{document.advancedToolPresetState ?? AdvancedToolPresetState()}
    private func toolPresetTargets(_ state:AdvancedToolPresetState,brushes:AdvancedBrushState?=nil)->Set<String>{var ids=Set(state.vectorPresets.map{$0.id});ids.formUnion(state.effectPresets.map{$0.id});ids.formUnion(state.toolSets.map{$0.id});ids.formUnion(state.layoutPresets.map{$0.id});ids.formUnion((brushes ?? advancedBrushState).allProfiles.map{$0.id});return ids}
    private mutating func installToolPresets(_ state:AdvancedToolPresetState)->Bool{
        let targets=toolPresetTargets(state)
        guard state.isValid,(state.shortcuts?.values.allSatisfy{targets.contains($0)} ?? true),(state.tags?.keys.allSatisfy{targets.contains($0)} ?? true),(try? AdvancedToolPresetCodec.export(state)) != nil else{reportError("Preset pack exceeds the bounded library or refers to missing tools.");return false};var d=document;d.advancedToolPresetState=state;preferences(d);return true
    }
    @discardableResult public mutating func saveAdvancedVectorPreset(_ name:String,objectId:String)->Bool{
        guard let region=advancedVectorRegion(objectId),let o=document.activeLayer.objects.first(where:{$0.id==objectId}),let n=try? AdvancedVector.normalized(region,width:document.width,height:document.height)else{return false}
        let style=o.advancedVectorStyle ?? AdvancedVectorStyle(fillColor:o.shape=="svg-fill" ? o.color:nil,strokeColor:o.shape=="svg-fill" ? nil:o.color,strokeWidth:o.size,opacity:o.opacity);var state=advancedToolPresetState;state.vectorPresets.append(AdvancedVectorPreset(name:name.trimmingCharacters(in:.whitespacesAndNewlines),region:n,style:style));return installToolPresets(state)
    }
    @discardableResult public mutating func applyAdvancedVectorPreset(_ id:String,at:GeometryPoint?=nil)->Bool{
        guard let preset=advancedToolPresetState.vectorPresets.first(where:{$0.id==id}),var region=try? AdvancedVector.physical(preset.region,width:document.width,height:document.height)else{return false}
        if let at,let c=try? AdvancedVector.bounds(region).center{guard let values=try? region.contours.map({try DrawingGeometry.transform(path:$0,translation:at-c)})else{return false};region=GeometryRegion(contours:values)}
        return insertAdvancedVector(region,style:preset.style)
    }
    @discardableResult public mutating func saveAdvancedEffectPreset(_ name:String)->Bool{guard let stack=document.activeLayer.advancedImageEffects else{reportError("Choose actual image adjustments or effects first.");return false};var s=advancedToolPresetState;s.effectPresets.append(AdvancedEffectPreset(name:name.trimmingCharacters(in:.whitespacesAndNewlines),stack:stack));return installToolPresets(s)}
    @discardableResult public mutating func applyAdvancedEffectPreset(_ id:String)->Bool{guard let p=advancedToolPresetState.effectPresets.first(where:{$0.id==id})else{return false};return setAdvancedImageEffects(p.stack)}
    @discardableResult public mutating func saveAdvancedToolSet(_ name:String,toolIds:[String])->Bool{var s=advancedToolPresetState;var seen=Set<String>();s.toolSets.append(AdvancedToolSet(name:name.trimmingCharacters(in:.whitespacesAndNewlines),toolIds:toolIds.filter{seen.insert($0).inserted}));return installToolPresets(s)}
    @discardableResult public mutating func applyAdvancedToolSet(_ id:String)->Bool{var s=advancedToolPresetState;guard s.toolSets.contains(where:{$0.id==id})else{return false};s.activeToolSetId=id;return installToolPresets(s)}
    @discardableResult public mutating func saveAdvancedLayoutPreset(_ name:String,layout:AdvancedWorkspaceLayout)->Bool{var s=advancedToolPresetState;s.layoutPresets.append(AdvancedLayoutPreset(name:name.trimmingCharacters(in:.whitespacesAndNewlines),layout:layout));return installToolPresets(s)}
    @discardableResult public mutating func applyAdvancedLayoutPreset(_ id:String)->Bool{var s=advancedToolPresetState;guard s.layoutPresets.contains(where:{$0.id==id})else{return false};s.activeLayoutId=id;return installToolPresets(s)}
    @discardableResult public mutating func clearAdvancedLayoutPreset()->Bool{var s=advancedToolPresetState;s.activeLayoutId=nil;return installToolPresets(s)}
    @discardableResult public mutating func clearAdvancedToolSet()->Bool{var s=advancedToolPresetState;s.activeToolSetId=nil;return installToolPresets(s)}
    public func advancedToolPresetTags(_ id:String)->[String]{advancedToolPresetState.tags?[id] ?? []}
    public func advancedToolPresetIdsMatchingTag(_ query:String)->Set<String>{let s=advancedToolPresetState;return query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? toolPresetTargets(s):AdvancedPresetTags.matching(s.tags ?? [:],query:query)}
    @discardableResult public mutating func setAdvancedToolPresetTags(_ id:String,tags:[String])->Bool{
        var s=advancedToolPresetState;guard toolPresetTargets(s).contains(id)else{return false}
        guard let labels=AdvancedPresetTags.canonical(tags)else{reportError("Use up to 12 distinct nonblank tags, each 48 UTF-8 bytes or fewer.");return false}
        var map=s.tags ?? [:];map[id]=labels.isEmpty ? nil:labels;s.tags=map.isEmpty ? nil:map;return installToolPresets(s)
    }
    public func isAdvancedToolPresetFavorite(_ id:String)->Bool{advancedBrushState.favorites.contains(id)||(advancedToolPresetState.favorites?.contains(id) ?? false)}
    @discardableResult public mutating func toggleAdvancedToolPresetFavorite(_ id:String)->Bool{
        if advancedBrushState.allProfiles.contains(where:{$0.id==id}){return toggleAdvancedBrushFavorite(id)}
        var s=advancedToolPresetState;guard toolPresetTargets(s).contains(id)else{return false};var list=s.favorites ?? []
        if list.contains(id){list.removeAll{$0==id}}else{list.append(id)};s.favorites=list.isEmpty ? nil:list;return installToolPresets(s)
    }
    @discardableResult public mutating func duplicateAdvancedToolPreset(_ id:String,name:String)->Bool{
        var s=advancedToolPresetState;let n=name.trimmingCharacters(in:.whitespacesAndNewlines);let newID:String
        if let p=s.vectorPresets.first(where:{$0.id==id}){let item=AdvancedVectorPreset(name:n,region:p.region,style:p.style);s.vectorPresets.append(item);newID=item.id}
        else if let p=s.effectPresets.first(where:{$0.id==id}){let item=AdvancedEffectPreset(name:n,stack:p.stack);s.effectPresets.append(item);newID=item.id}
        else if let p=s.toolSets.first(where:{$0.id==id}){let item=AdvancedToolSet(name:n,toolIds:p.toolIds);s.toolSets.append(item);newID=item.id}
        else if let p=s.layoutPresets.first(where:{$0.id==id}){let item=AdvancedLayoutPreset(name:n,layout:p.layout);s.layoutPresets.append(item);newID=item.id}
        else{return false};if let list=s.tags?[id]{var tags=s.tags ?? [:];tags[newID]=list;s.tags=tags};return installToolPresets(s)
    }
    @discardableResult public mutating func deleteAdvancedToolPreset(_ id:String)->Bool{var s=advancedToolPresetState;s.vectorPresets.removeAll{$0.id==id};s.effectPresets.removeAll{$0.id==id};s.toolSets.removeAll{$0.id==id};s.layoutPresets.removeAll{$0.id==id};if s.activeLayoutId==id{s.activeLayoutId=nil};if s.activeToolSetId==id{s.activeToolSetId=nil};s.shortcuts=s.shortcuts?.filter{$0.value != id};s.tags=s.tags?.filter{$0.key != id};if s.tags?.isEmpty==true{s.tags=nil};s.favorites=s.favorites?.filter{$0 != id};if s.favorites?.isEmpty==true{s.favorites=nil};return installToolPresets(s)}
    @discardableResult public mutating func setAdvancedToolPresetShortcut(_ id:String,key:String?)->Bool{var s=advancedToolPresetState;guard toolPresetTargets(s).contains(id)else{return false};var map=(s.shortcuts ?? [:]).filter{$0.value != id};if let key{let k=key.trimmingCharacters(in:.whitespacesAndNewlines).lowercased();guard k.utf8.count==1,k.unicodeScalars.allSatisfy({("abcdefghijklmnopqrstuvwxyz0123456789").unicodeScalars.contains($0)})else{return false};map[k]=id};s.shortcuts=map.isEmpty ? nil:map;return installToolPresets(s)}
    @discardableResult public mutating func applyAdvancedShortcut(_ key:String)->Bool{let s=advancedToolPresetState;guard let id=s.shortcuts?[key.lowercased()]else{return false};if advancedBrushState.allProfiles.contains(where:{$0.id==id}){return selectAdvancedBrush(id)};if s.vectorPresets.contains(where:{$0.id==id}){return applyAdvancedVectorPreset(id)};if s.effectPresets.contains(where:{$0.id==id}){return applyAdvancedEffectPreset(id)};if s.toolSets.contains(where:{$0.id==id}){return applyAdvancedToolSet(id)};return applyAdvancedLayoutPreset(id)}
    public func exportAdvancedToolPresets()throws->Data{try AdvancedToolPresetCodec.export(advancedToolPresetState)}
    @discardableResult public mutating func importAdvancedToolPresets(_ bytes:Data)->Bool{
        do{let incoming=try AdvancedToolPresetCodec.importPack(bytes);var old=advancedToolPresetState
            func merge<T:Equatable>(_ a:[T],_ b:[T],_ id:(T)->String)throws->[T]{var result=a;for item in b{if let prior=result.first(where:{id($0)==id(item)}){guard prior==item else{throw AdvancedVector.VectorError.invalid}}else{result.append(item)}};return result}
            old.vectorPresets=try merge(old.vectorPresets,incoming.vectorPresets,{$0.id});old.effectPresets=try merge(old.effectPresets,incoming.effectPresets,{$0.id});old.toolSets=try merge(old.toolSets,incoming.toolSets,{$0.id});old.layoutPresets=try merge(old.layoutPresets,incoming.layoutPresets,{$0.id});if old.activeLayoutId==nil{old.activeLayoutId=incoming.activeLayoutId};if old.activeToolSetId==nil{old.activeToolSetId=incoming.activeToolSetId};var map=old.shortcuts ?? [:];for (key,id) in incoming.shortcuts ?? [:] where map[key]==nil{map[key]=id};old.shortcuts=map.isEmpty ? nil:map
            var tags=old.tags ?? [:];for (id,labels) in incoming.tags ?? [:]{var seen=Set<String>();tags[id]=((tags[id] ?? [])+labels).filter{seen.insert($0.lowercased()).inserted}};old.tags=tags.isEmpty ? nil:tags
            var seen=Set<String>();let favorites=((old.favorites ?? [])+(incoming.favorites ?? [])).filter{seen.insert($0).inserted};old.favorites=favorites.isEmpty ? nil:favorites;return installToolPresets(old)
        }catch{reportError("Invalid or conflicting tool preset pack.");return false}
    }
    public func captureAdvancedStudioPresetLibrary()->AdvancedStudioPresetLibrary{.capture(brushes:advancedBrushState,tools:advancedToolPresetState)}
    /// Commit only the fully validated off-main result; no artwork mutation or history item.
    @discardableResult public mutating func applyAdvancedStudioPresetInstall(_ prepared:AdvancedStudioPresetInstall)->Bool{
        guard document==prepared.source else{reportError("The drawing changed while preparing the device library; try again.");return false}
        finishPendingLayerOpacityGesture();document=prepared.candidate;return true
    }
    @discardableResult public mutating func installAdvancedStudioPresetLibrary(_ library:AdvancedStudioPresetLibrary)->Bool{
        do{return applyAdvancedStudioPresetInstall(try AdvancedStudioPresetInstall.prepare(document:document,library:library))}
        catch{reportError(error.localizedDescription);return false}
    }
    @discardableResult public mutating func joinAdvancedVectors(_ ids:[String])->Bool{
        guard ids.count==2,Set(ids).count==2,let a=advancedVectorRegion(ids[0]),let b=advancedVectorRegion(ids[1]),a.contours.count==1,b.contours.count==1,!a.contours[0].closed,!b.contours[0].closed else{reportError("Select two open paths to join.");return false}
        let old=document.activeLayer.objects;guard let template=old.last(where:{ids.contains($0.id)}),let position=old.firstIndex(where:{ids.contains($0.id)})else{return false};var style=template.advancedVectorStyle ?? AdvancedVectorStyle(strokeColor:template.color,strokeWidth:template.size);style.shapeLabel="Joined path"
        do{let joined=try DrawingGeometry.joinPaths(a:a.contours[0],b:b.contours[0]);let mark=try AdvancedVector.mark(AdvancedVector.normalized(GeometryRegion(contours:[joined]),width:document.width,height:document.height),style:style);var rest=old.filter{!ids.contains($0.id)};rest.insert(mark,at:min(position,rest.count));guard objects(rest)else{return false};clearSelection();selection=[mark.id];return true}catch{reportError(error.localizedDescription);return false}
    }
    private func layerEditable(_ layer:DrawingLayer)->Bool{
        !AdvancedLayerTree.locked(layer,frame:document.activeFrame)&&AdvancedLayerTree.visible(layer,frame:document.activeFrame)
    }
    private func layerEditError(_ layer:DrawingLayer)->String{
        AdvancedLayerTree.locked(layer,frame:document.activeFrame) ? "Unlock the active layer or its group before editing":"Show the active layer and its group before editing"
    }
    @discardableResult public mutating func createLayerFolder(_ name:String,parentId:String?=nil,moveActiveLayer:Bool=true)->Bool{
        var f=document.activeFrame;let folders=f.layerFolders ?? []
        if let parentId,!folders.contains(where:{$0.id==parentId}){return false}
        guard !AdvancedLayerTree.ancestors(parentId,folders:folders).contains(where:{$0.locked})else{reportError("Unlock the parent group first.");return false}
        let index=f.layers.firstIndex{$0.id==document.activeLayerId} ?? 0
        let folder=AdvancedLayerFolder(name:name.trimmingCharacters(in:.whitespacesAndNewlines),parentId:parentId,order:index)
        guard folder.isValid else{return false}
        if moveActiveLayer,AdvancedLayerTree.locked(document.activeLayer,frame:f){reportError("Unlock the active layer first.");return false}
        let next=folders+[folder];f.layerFolders=next
        if moveActiveLayer{f.layers[index].folderId=folder.id;f.layers[index].group=AdvancedLayerTree.path(folder.id,folders:next)}
        return commit(onFrame(f))
    }
    @discardableResult public mutating func setLayerFolder(_ id:String,name:String?=nil,visible:Bool?=nil,locked:Bool?=nil,opacity:Double?=nil,blendMode:String?=nil)->Bool{
        var f=document.activeFrame;var folders=f.layerFolders ?? [];guard let index=folders.firstIndex(where:{$0.id==id})else{return false}
        var value=folders[index];value.name=name?.trimmingCharacters(in:.whitespacesAndNewlines) ?? value.name
        value.visible=visible ?? value.visible;value.locked=locked ?? value.locked;value.opacity=opacity ?? value.opacity;value.blendMode=blendMode ?? value.blendMode
        guard value.isValid else{return false};folders[index]=value;f.layerFolders=folders
        f.layers=AdvancedLayerTree.rewritePaths(f.layers,folders:folders);cancel();return commit(onFrame(f))
    }
    @discardableResult public mutating func setLayerFolderExpanded(_ id:String,expanded:Bool)->Bool{
        var f=document.activeFrame;guard var folders=f.layerFolders,let i=folders.firstIndex(where:{$0.id==id}),(folders[i].collapsed != true) != expanded else{return false}
        folders[i].collapsed=expanded ? nil:true;f.layerFolders=folders;return commit(onFrame(f))
    }
    @discardableResult public mutating func moveLayerToFolder(_ layerId:String,folderId:String?)->Bool{
        var f=document.activeFrame;let folders=f.layerFolders ?? []
        guard let index=f.layers.firstIndex(where:{$0.id==layerId})else{return false}
        if let folderId,!folders.contains(where:{$0.id==folderId}){return false}
        var layer=f.layers[index]
        guard !AdvancedLayerTree.locked(layer,frame:f),!AdvancedLayerTree.ancestors(folderId,folders:folders).contains(where:{$0.locked})else{reportError("Unlock the layer and destination group first.");return false}
        f.layers.remove(at:index);let position:Int
        if let folderId{
            let ids=AdvancedLayerTree.descendants(folderId,folders:folders)
            if let last=f.layers.lastIndex(where:{l in l.folderId.map{ids.contains($0)} ?? false}){position=last+1}
            else{position=min(f.layers.count,folders.first{$0.id==folderId}!.order)}
        }else{position=f.layers.count}
        layer.folderId=folderId;layer.group=AdvancedLayerTree.path(folderId,folders:folders);f.layers.insert(layer,at:position)
        cancel();return commit(onFrame(f))
    }
    @discardableResult public mutating func removeLayerFolder(_ id:String)->Bool{
        var f=document.activeFrame;let folders=f.layerFolders ?? [];guard let target=folders.first(where:{$0.id==id})else{return false}
        guard !target.locked,!AdvancedLayerTree.ancestors(target.parentId,folders:folders).contains(where:{$0.locked})else{reportError("Unlock this group before removing it.");return false}
        let next=folders.filter{$0.id != id}.map{item in var folder=item;if folder.parentId==id{folder.parentId=target.parentId};return folder}
        f.layers=f.layers.map{item in var l=item;if l.folderId==id{l.folderId=target.parentId;l.group=AdvancedLayerTree.path(target.parentId,folders:next)};return l}
        f.layerFolders=next.isEmpty ? nil:next;f.layers=AdvancedLayerTree.rewritePaths(f.layers,folders:next);return commit(onFrame(f))
    }
    @discardableResult public mutating func reorderLayerFolder(_ id:String,index:Int)->Bool{
        var f=document.activeFrame;var folders=f.layerFolders ?? [];guard let i=folders.firstIndex(where:{$0.id==id}),
          (0...f.layers.count).contains(index),!folders[i].locked,!AdvancedLayerTree.ancestors(folders[i].parentId,folders:folders).contains(where:{$0.locked})else{return false}
        let members=AdvancedLayerTree.descendants(id,folders:folders)
        let moving=f.layers.filter{l in l.folderId.map{members.contains($0)} ?? false}
        f.layers.removeAll{l in l.folderId.map{members.contains($0)} ?? false}
        let position=min(index,f.layers.count);f.layers.insert(contentsOf:moving,at:position);folders[i].order=position
        f.layerFolders=folders;return commit(onFrame(f))
    }
    @discardableResult public mutating func setLayerClipping(_ id:String,enabled:Bool)->Bool{
        let f=document.activeFrame;guard let i=f.layers.firstIndex(where:{$0.id==id})else{return false}
        var layer=f.layers[i];guard !AdvancedLayerTree.locked(layer,frame:f)else{reportError("Unlock the layer first.");return false}
        if enabled,!f.layers.prefix(i).contains(where:{$0.folderId==layer.folderId && $0.clippingMask != true}){
            reportError("A clipping mask needs a lower base layer in the same group.");return false
        }
        layer.clippingMask=enabled ? true:nil;return commit(onLayer(layer))
    }
    @discardableResult public mutating func setLayerAlphaLock(_ id:String,enabled:Bool)->Bool{
        guard var layer=document.activeFrame.layers.first(where:{$0.id==id}),!AdvancedLayerTree.locked(layer,frame:document.activeFrame)else{return false}
        layer.alphaLock=enabled ? true:nil;return commit(onLayer(layer))
    }
    @discardableResult public mutating func mergeLayers(operation:String,layerIds:[String],pngBase64:String)->Bool{
        let plan:AdvancedLayerMergePlan
        do{plan=try AdvancedLayerTree.mergePlan(document,operation:operation)}catch{reportError(error.localizedDescription);return false}
        guard plan.layerIds==layerIds,let dims=DrawingEditRaster.dimensions(pngBase64),dims.width==document.width,dims.height==document.height else{reportError("The layer selection changed or the merged PNG does not match the full paper resolution.");return false}
        var f=document.activeFrame
        let image=DrawingObject(kind:"image",toolId:"import.image",points:[DrawingPoint(x:0,y:0),DrawingPoint(x:1,y:1)],shape:"merged-layer",imageBase64:pngBase64)
        let merged=DrawingLayer(name:String(plan.name.prefix(120)),objects:[image],group:AdvancedLayerTree.path(plan.retainedFolderId,folders:f.layerFolders ?? []),folderId:plan.retainedFolderId)
        let original=f.layers;f.layers.removeAll{layerIds.contains($0.id)}
        let position=operation=="down" ? min(f.layers.count,original.firstIndex{$0.id==layerIds.first} ?? 0):f.layers.count
        f.layers.insert(merged,at:position);if operation=="flatten"{f.layerFolders=nil}
        let proposed=onFrame(f,layerID:merged.id)
        return commit(proposed)
    }
    private static func activeBrushTool(_ id:String)->String{id=="diagram.note" ? "shape.rectangle":id}
    public private(set) var lastError:String?
    public mutating func reportError(_ message:String){lastError=String(message.prefix(240))}
    public mutating func clearReportedError(){lastError=nil}
    private var advancedPolygonVertices:[DrawingPoint]=[]
    public private(set) var advancedSelectionSettings=AdvancedSelectionSettings()
    public private(set) var advancedSelectionActive=false
    @discardableResult public mutating func setAdvancedSelection(mode:String?=nil,combine:String?=nil,tolerance:Int?=nil,feather:Double?=nil,antiAlias:Bool?=nil)->Bool{
        let old=advancedSelectionSettings
        let next=AdvancedSelectionSettings(mode:mode ?? old.mode,combine:combine ?? old.combine,tolerance:tolerance ?? old.tolerance,feather:feather ?? old.feather,antiAlias:antiAlias ?? old.antiAlias)
        guard next.isValid else{reportError("Invalid advanced selection settings.");return false}
        if old.antiAlias != next.antiAlias{var d=document;d.advancedSelectionAntiAlias=next.antiAlias ? true:nil;preferences(d)}
        clearAdvancedMeasurement();if old.mode != next.mode{advancedPolygonVertices=[]};advancedSelectionSettings=next;advancedSelectionActive=true;toolId="select.lasso";return true
    }
    public mutating func finishAdvancedSelectionGesture()->[DrawingPoint]{
        guard advancedSelectionActive else{return []};let points=gesture;cancel()
        guard advancedSelectionSettings.mode=="polygon",let point=points.last else{return points}
        if points.count>2{let polygon=advancedPolygonVertices+points;advancedPolygonVertices=[];return polygon}
        if advancedPolygonVertices.count>=3,let first=advancedPolygonVertices.first,hypot(point.x-first.x,point.y-first.y)<0.035{let polygon=advancedPolygonVertices;advancedPolygonVertices=[];return polygon}
        if advancedPolygonVertices.count<512{advancedPolygonVertices.append(point)};return []
    }
    @discardableResult public mutating func applyAdvancedSelection(_ candidate:DrawingRasterSelection)->Bool{
        guard candidate.isValid else{return false};let options=advancedSelectionSettings
        if rasterSelection==nil && ["subtract","intersect"].contains(options.combine){reportError("Make an initial selection first.");return false}
        do{return installAdvancedSelection(expected:rasterSelection,options:options,result:try AdvancedSelection.prepare(prior:rasterSelection,candidate:candidate,settings:options))}
        catch{reportError(error.localizedDescription);return false}
    }
    @discardableResult public mutating func installAdvancedSelection(expected:DrawingRasterSelection?,options:AdvancedSelectionSettings,result:DrawingRasterSelection?)->Bool{
        guard advancedSelectionActive,rasterSelection==expected,advancedSelectionSettings==options,result?.isValid != false else{return false}
        clearSelection();rasterSelection=result;lastError=nil;return true
    }
    @discardableResult public mutating func invertAdvancedSelection()->Bool{
        guard let current=rasterSelection else{reportError("Select a region first.");return false}
        rasterSelection=AdvancedSelection.invert(current);lastError=nil;return true
    }
    @discardableResult public mutating func refineAdvancedSelection(feather:Double=0,expand:Int=0)->Bool{
        guard let current=rasterSelection else{reportError("Select a region first.");return false}
        guard feather.isFinite,(0...64).contains(feather),(-64...64).contains(expand)else{return false}
        guard let expanded=AdvancedSelection.expand(current,radius:expand)else{rasterSelection=nil;return true}
        rasterSelection=AdvancedSelection.feather(expanded,radius:Int(feather.rounded()));lastError=nil;return true
    }
    @discardableResult public mutating func setLayerMaskFromAdvancedSelection(_ base64:String,replacePolygon:Bool=false)->Bool{
        var layer=document.activeLayer
        guard rasterSelection != nil else{reportError("Select a region before editing the layer mask.");return false}
        guard layerEditable(layer)else{reportError(layerEditError(layer));return false}
        guard validRasterMask(base64)else{reportError("Invalid selection alpha mask.");return false}
        if rasterSelection?.width==document.width && rasterSelection?.height==document.height {guard let size=DrawingEditRaster.dimensions(base64),size.width==document.width,size.height==document.height else{reportError("Mask must match original paper resolution.");return false}}
        layer.rasterMaskBase64=base64;if replacePolygon{layer.mask=[]};return commit(onLayer(layer))
    }
    public private(set) var rasterSelection:DrawingRasterSelection?
    @discardableResult public mutating func setRasterSelection(_ value:DrawingRasterSelection)->Bool{
        guard value.isValid else{return false};clearSelection();rasterSelection=value;return true
    }
    @discardableResult public mutating func refineRasterSelection(_ radius:Int)->Bool{
        guard let current=rasterSelection else{reportError("Select a pixel region with Magic Wand first");return false}
        guard let next=current.isBinary ? DrawingPixelTools.refineSelection(current,radius:radius):AdvancedSelection.expand(current,radius:radius)else{reportError("The selected area would be empty or exceed the refine limit");return false}
        rasterSelection=next;return true
    }
    @discardableResult public mutating func deleteRasterSelection(_ base64:String)->Bool{
        guard rasterSelection != nil else{reportError("Select a pixel region first");return false}
        var l=document.activeLayer
        guard layerEditable(l)else{reportError(layerEditError(l));return false}
        guard validRasterMask(base64)else{reportError("Invalid raster selection mask");return false}
        l.rasterMaskBase64=base64;let result=commit(onLayer(l));if result{clearSelection()};return result
    }
    @discardableResult public mutating func liftRasterSelection(cutBase64:String,imageBase64:String,topLeft:DrawingPoint,bottomRight:DrawingPoint)->Bool{
        guard rasterSelection != nil else{reportError("Select a pixel region first");return false}
        let l=document.activeLayer
        guard DrawingEditRaster.fits(document.width,document.height),AdvancedLayerTree.canLiftPixels(l,frame:document.activeFrame) else{reportError("Unlock the active layer and its alpha before lifting pixels.");return false}
        guard let cutSize=DrawingEditRaster.dimensions(cutBase64),let imageSize=DrawingEditRaster.dimensions(imageBase64),cutSize.width==imageSize.width,cutSize.height==imageSize.height,DrawingEditRaster.fits(cutSize.width,cutSize.height)else{reportError("The selected artwork exceeds the editable PNG limit or mismatches its cut.");return false}
        if rasterSelection?.width==document.width && rasterSelection?.height==document.height{
            guard topLeft.isValid,bottomRight.isValid,abs((bottomRight.x-topLeft.x)*Double(document.width)-Double(cutSize.width))<=1e-6,
              abs((bottomRight.y-topLeft.y)*Double(document.height)-Double(cutSize.height))<=1e-6 else{reportError("The lift PNG must match original paper pixels.");return false}
        }
        let bounds=[topLeft,bottomRight]
        let cut=DrawingObject(kind:"image",toolId:"select.magic",points:bounds,shape:"region-cut",imageBase64:cutBase64)
        let lifted=DrawingObject(kind:"image",toolId:"select.magic",points:bounds,shape:"region-lift",imageBase64:imageBase64,liftOrigin:rasterSelection?.isBinary==false ? bounds:nil)
        guard cut.isValid,lifted.isValid else{reportError("The selected artwork has invalid bounds");return false}
        guard objects(l.objects+[cut,lifted])else{return false}
        clearSelection();selection=[lifted.id];cancel();toolId="transform.move";advancedSelectionActive=false;return true
    }
    @discardableResult public mutating func setLayerEffect(_ effect:String,amount:Double=1)->Bool{
        if effect=="learned-denoise",max(document.width,document.height)>2048{reportError("Learned Denoise supports paper up to 2048 pixels. Resize the paper first.");return false}
        var l=document.activeLayer
        guard layerEditable(l)else{reportError(layerEditError(l));return false}
        guard drawingLayerEffects.contains(effect),validNumber(amount,0,1)else{return false};l.effect=effect=="none" ? nil:effect;l.effectAmount=effect=="none" ? nil:amount;return commit(onLayer(l))
    }
    @discardableResult public mutating func setResolution(_ dpi:Int)->Bool{var d=document;d.resolutionDpi=dpi;return commit(d)}
    @discardableResult public mutating func setTransparentPaper(_ value:Bool)->Bool{var d=document;d.transparentPaper=value;return commit(d)}
    @discardableResult public mutating func addSwatch(_ color:String)->Bool{
        guard validDrawingColor(color)else{return false};var d=document;var list=d.swatches ?? [];let c=color.uppercased()
        if !list.contains(c){list.append(c)};guard list.count<=64 else{return false};d.swatches=list;preferences(d);return true
    }
    @discardableResult public mutating func removeSwatch(_ color:String)->Bool{
        var d=document;d.swatches=(d.swatches ?? []).filter{$0.uppercased() != color.uppercased()};preferences(d);return true
    }
    @discardableResult public mutating func setGestureSettings(fingerDrawing:Bool?=nil,twoFingerUndo:Bool?=nil)->Bool{
        var d=document;d.fingerDrawing=fingerDrawing ?? d.fingerDrawing;d.twoFingerUndo=twoFingerUndo ?? d.twoFingerUndo
        if var input=d.advancedInputSettings{if let fingerDrawing{input.fingerDrawing=fingerDrawing};if let twoFingerUndo{if twoFingerUndo{input.twoFingerTap="undo"}else if input.twoFingerTap=="undo"{input.twoFingerTap="none"}};d.advancedInputSettings=input}
        preferences(d);return true
    }
    @discardableResult public mutating func saveWorkspacePreset(_ name:String)->Bool{
        let p=DrawingWorkspacePreset(name:name.trimmingCharacters(in:.whitespacesAndNewlines),brush:brush,secondaryColor:document.secondaryColor,
          guide:document.guide,fingerDrawing:document.fingerDrawing,twoFingerUndo:document.twoFingerUndo)
        var d=document;var list=d.workspacePresets ?? [];guard p.isValid,list.count<32 else{return false}
        list.append(p);d.workspacePresets=list;preferences(d);return true
    }
    @discardableResult public mutating func applyWorkspacePreset(_ id:String)->Bool{
        guard let p=(document.workspacePresets ?? []).first(where:{$0.id==id})else{return false}
        cancel();toolId=Self.activeBrushTool(p.brush.toolId);var d=document;d.brush=p.brush;d.secondaryColor=p.secondaryColor;d.guide=p.guide
        d.fingerDrawing=p.fingerDrawing;d.twoFingerUndo=p.twoFingerUndo
        if var input=d.advancedInputSettings{input.fingerDrawing=p.fingerDrawing != false;if p.twoFingerUndo==true{input.twoFingerTap="undo"}else if input.twoFingerTap=="undo"{input.twoFingerTap="none"};d.advancedInputSettings=input}
        preferences(d);return true
    }
    @discardableResult public mutating func deleteWorkspacePreset(_ id:String)->Bool{
        var d=document;d.workspacePresets=(d.workspacePresets ?? []).filter{$0.id != id};preferences(d);return true
    }
    public var displayDocument:DrawingDocument{
        if let g=diagramDraft,let normalized=try? AdvancedDiagramState.normalized(graph:g,width:document.width,height:document.height){var layer=document.activeLayer;layer.advancedDiagramGraph=normalized;return onLayer(layer)}
        if let preview{let copies=Array(mirroredMarks(preview).dropFirst());if !copies.isEmpty{var layer=document.activeLayer;layer.objects += copies;return onLayer(layer)}}
        guard DrawingCatalog.find(toolId)?.kind=="transform",gesture.count>=2,!selection.isEmpty,
          let first=gesture.first,let last=gesture.last else{return document}
        return translatePreview(dx:last.x-first.x,dy:last.y-first.y) ?? document
    }
    @discardableResult private mutating func commit(_ proposed:DrawingDocument)->Bool{
        finishPendingLayerOpacityGesture()
        let value=pruneAnimation(proposed).normalizedPaperSchema()
        lastError=nil
        if value==document{return true};guard value.isValid else{lastError="Drawing limit reached or this operation is outside the canvas";return false}
        let changedLayer=value.activeLayerId != document.activeLayerId || value.activeFrameId != document.activeFrameId || value.width != document.width || value.height != document.height
        past.append(document);if past.count>32{past.removeFirst()};future.removeAll()
        document=value;if changedLayer{clearSelection()}else{selection.formIntersection(Set(document.activeLayer.objects.map{$0.id}))};return true
    }
    private mutating func preferences(_ value:DrawingDocument){
        finishPendingLayerOpacityGesture()
        if value.brush.isValid && validDrawingColor(value.secondaryColor) && value.presets.count<=64 &&
          value.presets.allSatisfy({$0.isValid}) && value.favorites.count<=128 && value.recent.count<=24 && value.advancedBrushState?.isValid != false && value.advancedColourState?.isValid != false &&
          value.frames.contains(where:{$0.id==value.activeFrameId && $0.layers.contains(where:{$0.id==value.activeLayerId})}){var d=value;if var state=d.advancedToolPresetState{let ids=toolPresetTargets(state,brushes:d.advancedBrushState ?? AdvancedBrushState());state.shortcuts=state.shortcuts?.filter{ids.contains($0.value)};state.tags=state.tags?.filter{ids.contains($0.key)};if state.tags?.isEmpty==true{state.tags=nil};d.advancedToolPresetState=state};document=d.normalizedPaperSchema()}
    }
    private func preservePreferences(_ value:DrawingDocument)->DrawingDocument{
        var d=value;d.brush=document.brush;d.presets=document.presets;d.favorites=document.favorites
        d.recent=document.recent;d.secondaryColor=document.secondaryColor;d.swatches=document.swatches
        d.workspacePresets=document.workspacePresets;d.fingerDrawing=document.fingerDrawing;d.twoFingerUndo=document.twoFingerUndo;d.advancedBrushState=document.advancedBrushState;d.advancedColourState=document.advancedColourState;d.advancedMaterialFavorites=document.advancedMaterialFavorites;d.advancedToolPresetState=document.advancedToolPresetState;d.advancedInputSettings=document.advancedInputSettings;d.advancedSelectionAntiAlias=document.advancedSelectionAntiAlias;return d.normalizedPaperSchema()
    }
    @discardableResult public mutating func replaceDocument(_ value:DrawingDocument)->Bool{
        guard value.isValid else{return false};finishPendingLayerOpacityGesture();document=value;toolId=Self.activeBrushTool(value.brush.toolId);advancedSelectionSettings=AdvancedSelectionSettings(antiAlias:value.advancedSelectionAntiAlias==true);advancedSelectionActive=false;clearAdvancedMeasurement();past.removeAll();future.removeAll();advancedPast.removeAll();advancedFuture.removeAll();clearSelection();cancel();return true
    }
    @discardableResult public mutating func undo()->Bool{
        cancel();guard let d=past.popLast() else{return false};future.append(document);document=preservePreferences(d);clearSelection();return true
    }
    @discardableResult public mutating func redo()->Bool{
        cancel();guard let d=future.popLast() else{return false};past.append(document);document=preservePreferences(d);clearSelection();return true
    }
    @discardableResult public mutating func selectTool(_ id:String)->Bool{
        guard let tool=DrawingCatalog.find(id) else{return false};cancel()
        if tool.kind != "action"{toolId=id;advancedSelectionActive=false;advancedPolygonVertices=[];clearAdvancedMeasurement()}
        var d=document
        if ["stroke","erase","blend","shape","path","stamp","fill","gradient"].contains(tool.kind){d.brush.toolId=id;d.brush.advancedBrush=nil}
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
        d.brush.smoothing=smoothing ?? brush.smoothing
        let chosen=d.advancedColourState != nil ? color.flatMap{AdvancedColourMath.canonical($0) ?? $0}:color
        d.brush.color=chosen ?? brush.color
        if let chosen,let state=d.advancedColourState,chosen.uppercased() != brush.color.uppercased(){d.advancedColourState=state.recording(chosen)}
        d.brush.pressure=pressure ?? brush.pressure;d.brush.tilt=tilt ?? brush.tilt
        if let old=brush.advancedBrush{
            var next=old;next.size=d.brush.size;next.opacity=d.brush.opacity;next.smoothing=d.brush.smoothing
            d.brush.advancedBrush=next
            if var state=d.advancedBrushState,state.selectedProfile.settings==old,next != old{state.draftSettings=next;d.advancedBrushState=state}
        }
        preferences(d)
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
        toolId=Self.activeBrushTool(p.toolId);var d=document;d.brush=p;preferences(d);return true
    }
    public mutating func deletePreset(_ id:String){var d=document;d.presets.removeAll{$0.id==id};preferences(d)}
    @discardableResult public mutating func setTitle(_ title:String)->Bool{
        var d=document;let t=title.trimmingCharacters(in:.whitespacesAndNewlines);d.title=t.isEmpty ? "Untitled Drawing":String(t.prefix(240));return commit(d)
    }
    @discardableResult public mutating func setBackground(_ color:String)->Bool{var d=document;d.background=color;return commit(d)}
    @discardableResult public mutating func setCanvasSize(width:Int,height:Int)->Bool{
        if document.frames.contains(where:{$0.layers.contains{!AdvancedEffectLimits.layer(width,height,$0)}}){
            reportError("Remove effects or materials that exceed the new paper’s processing limits before resizing.");return false
        }
        var d=document;d.width=width;d.height=height;return commit(d)
    }
    @discardableResult public mutating func setPaperTexture(_ enabled:Bool)->Bool{var d=document;d.paperTexture=enabled;return commit(d)}
    @discardableResult public mutating func setGuide(_ guide:DrawingGuide)->Bool{var d=document;d.guide=guide;d.advancedGuideState=nil;return commit(d)}
    @discardableResult public mutating func setOnionSkin(_ enabled:Bool)->Bool{var d=document;d.onionSkin=enabled;return commit(d)}
    private func onFrame(_ f:DrawingFrame,layerID:String?=nil)->DrawingDocument{
        var d=document;d.frames=d.frames.map{$0.id==f.id ? f:$0};d.activeLayerId=layerID ?? d.activeLayerId;return d
    }
    private func onLayer(_ layer:DrawingLayer)->DrawingDocument{
        var f=document.activeFrame;f.layers=f.layers.map{$0.id==layer.id ? layer:$0};return onFrame(f)
    }
    @discardableResult private mutating func objects(_ list:[DrawingObject])->Bool{
        var layer=document.activeLayer;guard layerEditable(layer)else{lastError=layerEditError(layer);return false}
        let existing=Set(layer.objects.map{$0.id})
        if layer.alphaLock==true,list.contains(where:{!existing.contains($0.id)&&($0.kind=="erase"||$0.shape=="region-cut")}){
            reportError("Turn off Alpha Lock before erasing or cutting pixels.");return false
        }
        layer.objects=layer.alphaLock==true ? list.map{item in var o=item;if !existing.contains(o.id){o.alphaLocked=true};return o}:list
        let paths=Dictionary(grouping:layer.objects.filter{$0.kind=="path"},by:{$0.id})
        layer.objects=layer.objects.map{item in var o=item;guard let id=o.advancedTextPathObjectId else{return o};guard let source=paths[id]?.first else{o.advancedTextPathObjectId=nil;return o}
            let region:GeometryRegion?
            if let r=source.vectorRegion{region=r}else if source.points.count>=2,source.toolId != "path.curve"{region=GeometryRegion(contours:[GeometryPath(nodes:source.points.map{GeometryNode(point:GeometryPoint(x:$0.x,y:$0.y))},closed:source.shape=="svg-fill")])}else{region=nil}
            if let first=region?.contours.first{o.advancedTextPath=GeometryRegion(contours:[first])};return o}
        return commit(onLayer(layer))
    }
    @discardableResult public mutating func addAdvancedLayer(_ name:String="Layer",folderId:String?=nil)->Bool{
        var frame=document.activeFrame;let folders=frame.layerFolders ?? []
        if let folderId,!folders.contains(where:{$0.id==folderId}){return false}
        guard !AdvancedLayerTree.ancestors(folderId,folders:folders).contains(where:{$0.locked})else{reportError("Unlock the destination group first.");return false}
        let layer=DrawingLayer(name:name=="Layer" ? "Layer \(frame.layers.count+1)":String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120)),group:AdvancedLayerTree.path(folderId,folders:folders),folderId:folderId)
        let members=folderId.map{AdvancedLayerTree.descendants($0,folders:folders)} ?? []
        let last=frame.layers.lastIndex{$0.folderId.map{members.contains($0)} ?? false}
        let position=folderId==nil ? frame.layers.count:last.map{$0+1} ?? min(frame.layers.count,folders.first{$0.id==folderId}?.order ?? 0)
        frame.layers.insert(layer,at:position);return commit(onFrame(frame,layerID:layer.id))
    }
    @discardableResult public mutating func addLayer(_ name:String="Layer")->Bool{
        var f=document.activeFrame;let parent=document.activeLayer.folderId
        guard !AdvancedLayerTree.ancestors(parent,folders:f.layerFolders ?? []).contains(where:{$0.locked})else{reportError("Unlock the group before adding a layer.");return false}
        let title=name=="Layer" ? "Layer \(f.layers.count+1)":String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120))
        let l=DrawingLayer(name:title,group:AdvancedLayerTree.path(parent,folders:f.layerFolders ?? []),folderId:parent)
        f.layers.append(l);return commit(onFrame(f,layerID:l.id))
    }
    @discardableResult public mutating func selectLayer(_ id:String)->Bool{
        guard document.activeFrame.layers.contains(where:{$0.id==id})else{return false}
        cancel();clearSelection();var d=document;d.activeLayerId=id;preferences(d);return true
    }
    @discardableResult public mutating func removeLayer(_ id:String)->Bool{
        var f=document.activeFrame;guard f.layers.count>1 else{lastError="Keep at least one layer";return false}
        guard let l=f.layers.first(where:{$0.id==id})else{return false}
        guard !AdvancedLayerTree.locked(l,frame:f)else{lastError="Unlock the layer or its group before deleting";return false}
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
    private func matchesLayerPropertyTarget(_ target:DrawingLayerPropertyTarget)->Bool{
        guard target.documentID==document.id,target.frameID==document.activeFrameId else{return false}
        let frame=document.activeFrame
        if target.isGroup{return frame.layerFolders?.contains(where:{$0.id==target.itemID})==true}
        return target.itemID==document.activeLayerId && frame.layers.contains(where:{$0.id==target.itemID})
    }
    @discardableResult public mutating func setLayerOpacity(target:DrawingLayerPropertyTarget,opacity:Double)->Bool{
        guard matchesLayerPropertyTarget(target),opacity.isFinite,(0...1).contains(opacity) else{return false}
        if target.isGroup{return setLayerFolder(target.itemID,opacity:opacity)}
        return setLayer(target.itemID,opacity:opacity)
    }
    @discardableResult public mutating func setLayerBlendMode(target:DrawingLayerPropertyTarget,blendMode:String)->Bool{
        guard matchesLayerPropertyTarget(target) else{return false}
        if target.isGroup{return setLayerFolder(target.itemID,blendMode:blendMode)}
        return setLayer(target.itemID,blendMode:blendMode)
    }
    /// The native inspector can preview every slider sample, but records one
    /// undo step for the whole gesture. No transient state is serialized.
    public mutating func beginLayerOpacityGesture(target:DrawingLayerPropertyTarget)->UUID?{
        guard matchesLayerPropertyTarget(target) else{return nil}
        cancel()
        let token=UUID()
        layerOpacityGesture=LayerOpacityGesture(token:token,target:target,original:document,latest:document,originalPast:past,originalFuture:future)
        return token
    }
    @discardableResult public mutating func updateLayerOpacityGesture(_ token:UUID,opacity:Double)->Bool{
        guard var state=layerOpacityGesture,state.token==token else{return false}
        guard document==state.latest,matchesLayerPropertyTarget(state.target) else{
            finishPendingLayerOpacityGesture();return false
        }
        guard opacity.isFinite,(0...1).contains(opacity) else{return false}
        var frame=document.activeFrame
        if state.target.isGroup{
            guard var groups=frame.layerFolders,let index=groups.firstIndex(where:{$0.id==state.target.itemID}) else{return false}
            groups[index].opacity=opacity;frame.layerFolders=groups
        }else{
            guard let index=frame.layers.firstIndex(where:{$0.id==state.target.itemID}) else{return false}
            frame.layers[index].opacity=opacity
        }
        let proposed=onFrame(frame)
        if proposed==document{return true}
        guard proposed.isValid else{return false}
        if !state.recorded{
            past.append(document);if past.count>32{past.removeFirst()};future.removeAll()
            state.recorded=true
        }
        document=proposed;state.latest=proposed;layerOpacityGesture=state;lastError=nil
        return true
    }
    @discardableResult public mutating func finishLayerOpacityGesture(_ token:UUID)->Bool{
        guard let state=layerOpacityGesture,state.token==token else{return false}
        let exact=document==state.latest
        finishPendingLayerOpacityGesture()
        return exact
    }
    private mutating func finishPendingLayerOpacityGesture(){
        guard let state=layerOpacityGesture else{return}
        layerOpacityGesture=nil
        // Dragging back to the starting value is not a change, and must
        // neither destroy the redo stack nor consume a bounded undo slot.
        if document==state.latest && document==state.original{
            past=state.originalPast;future=state.originalFuture
        }
    }
    @discardableResult public mutating func reorderLayer(_ id:String,index:Int)->Bool{
        var f=document.activeFrame;guard let old=f.layers.firstIndex(where:{$0.id==id}),f.layers.indices.contains(index)else{return false}
        let item=f.layers.remove(at:old);f.layers.insert(item,at:index);return commit(onFrame(f))
    }
    @discardableResult public mutating func addFrame(_ name:String="Frame")->Bool{
        var d=document;let f=DrawingFrame(name:name=="Frame" ? "Frame \(d.frames.count+1)":String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120)))
        d.frames.append(f);d.activeFrameId=f.id;d.activeLayerId=f.layers[0].id;return commit(d)
    }
    private func copiedFrame(_ source:DrawingFrame)->(DrawingFrame,[String:String])?{
        // Preserve valid layer-scoped legacy identities; never guess a
        // cross-layer reference when the old identifier is truly ambiguous.
        let occurrences=Dictionary(grouping:source.layers.flatMap{$0.objects},by:{$0.id})
        let localIDs=Dictionary(uniqueKeysWithValues:source.layers.map{layer in (layer.id,Dictionary(uniqueKeysWithValues:layer.objects.map{($0.id,drawingID())}))})
        var uniqueIDs=[String:String]()
        for ids in localIDs.values{for (id,newID) in ids where occurrences[id]?.count==1{uniqueIDs[id]=newID}}
        for layer in source.layers{
            let ids=localIDs[layer.id]!
            let refs=layer.objects.flatMap{[$0.advancedTextPathObjectId,$0.sourceStrokeId].compactMap{$0}}
            if refs.contains(where:{ids[$0]==nil && uniqueIDs[$0]==nil && (occurrences[$0]?.count ?? 0)>1}){return nil}
        }
        let layerIDs=Dictionary(uniqueKeysWithValues:source.layers.map{($0.id,drawingID())})
        let folderIDs=Dictionary(uniqueKeysWithValues:(source.layerFolders ?? []).map{($0.id,drawingID())})
        var frame=source;frame.id=drawingID();frame.name=String((source.name+" copy").prefix(120))
        frame.layers=source.layers.map{layer in
            var l=layer;l.id=layerIDs[layer.id]!;l.folderId=layer.folderId.flatMap{folderIDs[$0]}
            let ids=localIDs[layer.id]!
            func mapped(_ id:String)->String?{ids[id] ?? uniqueIDs[id]}
            l.objects=layer.objects.map{object in
                var o=object;o.id=ids[object.id]!
                o.advancedTextPathObjectId=object.advancedTextPathObjectId.flatMap(mapped)
                // Preserve genuine historical provenance when the source was already absent.
                o.sourceStrokeId=object.sourceStrokeId.map{mapped($0) ?? $0}
                return o
            }
            if var graph=layer.advancedDiagramGraph{
                let nodeIDs=Dictionary(uniqueKeysWithValues:graph.nodes.map{($0.id,drawingID())})
                graph.nodes=graph.nodes.map{node in var n=node;n.id=nodeIDs[node.id]!;return n}
                graph.edges=graph.edges.map{edge in var e=edge;e.id=drawingID();e.fromId=nodeIDs[edge.fromId]!;e.toId=nodeIDs[edge.toId]!;return e}
                graph.rootId=graph.rootId.flatMap{nodeIDs[$0]};l.advancedDiagramGraph=graph
            }
            return l
        }
        frame.layerFolders=source.layerFolders?.map{folder in var f=folder;f.id=folderIDs[folder.id]!;f.parentId=folder.parentId.flatMap{folderIDs[$0]};return f}
        return (frame,layerIDs)
    }
    @discardableResult public mutating func duplicateFrame()->Bool{
        var d=document
        guard let f=copiedFrame(d.activeFrame)?.0 else{reportError("Frame has ambiguous artwork identifiers.");return false}
        d.frames.append(f);d.activeFrameId=f.id;d.activeLayerId=f.layers.last!.id;return commit(d)
    }
    /// Append actual artwork and a real clip to the active scene in one undoable transaction.
    @discardableResult public mutating func appendAdvancedAnimationFrame(duplicate:Bool,sourceFrameID:String?=nil,initialState:AdvancedAnimationState?=nil)->Bool{
        guard document.frames.count<60 else{reportError("The drawing already has 60 frames.");return false}
        guard let source=document.frames.first(where:{$0.id==(sourceFrameID ?? document.activeFrameId)})else{return false}
        var state:AdvancedAnimationState
        if let stored=document.advancedAnimationState ?? initialState{state=stored}else{
            var elapsed=0;let clips=document.frames.map{frame in let clip=AdvancedFrameClip(frameId:frame.id,startMs:elapsed,durationMs:frame.durationMs);elapsed+=frame.durationMs;return clip}
            let scene=AdvancedAnimationScene(name:"Scene 1",durationMs:elapsed,clips:clips)
            state=AdvancedAnimationState(scenes:[scene],activeSceneId:scene.id,fps:12,onionPrevious:1,onionNext:0,onionOpacity:0.32)
        }
        guard animationReferences(state,document:document),var scene=state.activeScene else{reportError("Animation references artwork that no longer exists.");return false}
        if document.advancedAnimationState==nil{
            guard Set(state.scenes.flatMap{$0.clips}.map{$0.frameId})==Set(document.frames.map{$0.id}),state.scenes.allSatisfy({$0.tracks.isEmpty && $0.motionPaths.isEmpty})else{reportError("The new timeline must represent the existing frames.");return false}
        }
        let copied=duplicate ? copiedFrame(source):nil
        if duplicate && copied==nil{reportError("Frame has ambiguous artwork identifiers.");return false}
        let frame=copied?.0 ?? DrawingFrame(name:"Frame \(document.frames.count+1)",durationMs:max(40,Int((1000/Double(state.fps)).rounded())))
        let start=scene.durationMs
        guard start+frame.durationMs<=120000,scene.clips.count<120 else{reportError("The scene has reached its frame or duration limit.");return false}
        scene.durationMs+=frame.durationMs;scene.clips.append(AdvancedFrameClip(frameId:frame.id,startMs:start,durationMs:frame.durationMs))
        state.scenes=state.scenes.map{$0.id==scene.id ? scene:$0};state.playheadMs=start
        var d=document;d.frames.append(frame);d.activeFrameId=frame.id
        d.activeLayerId=source.id==document.activeFrameId ? copied?.1[document.activeLayerId] ?? frame.layers.last!.id:frame.layers.last!.id
        d.advancedAnimationState=state;d=d.normalizedPaperSchema()
        guard d.isValid else{reportError("The animation has reached a limit or contains invalid references.");return false};return commit(d)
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
    public mutating func clearSelection(){selection=[];selectionOutline=[];rasterSelection=nil;advancedPolygonVertices=[]}
    public mutating func selectAll(){clearSelection();selection=Set(document.activeLayer.objects.filter{$0.objectVisible != false && $0.kind != "erase" && !["canvas","region-cut"].contains($0.shape)}.map{$0.id})}
    @discardableResult public mutating func deleteSelection()->Bool{
        guard rasterSelection==nil else{reportError("Use the raster selection mask operation");return false}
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
    private mutating func normalized(_ p:DrawingPoint)->DrawingPoint?{
        guard p.x.isFinite,p.y.isFinite,p.pressure.isFinite,p.tilt.isFinite else{return nil}
        let modes=["stroke","shape","path","stamp","gradient","erase","blend"]
        let guide=document.advancedGuideState,useAdvanced=guide != nil && !advancedMeasurementActive && modes.contains(DrawingCatalog.find(toolId)?.kind ?? "")
        let snapped=useAdvanced ? advancedSnap(p,state:guide!):nil
        let (x,y)=snapped.map{($0.x/Double(document.width),$0.y/Double(document.height))} ?? (guide==nil && document.guide.snap && modes.contains(DrawingCatalog.find(toolId)?.kind ?? "") ? snapPoint(p.x,p.y):(p.x,p.y))
        let active=gestureBrush ?? brush
        let time=active.advancedBrush != nil ? p.elapsedMs.flatMap{validNumber($0,0,3600000) ? $0:nil}:nil
        return DrawingPoint(x:min(1,max(0,x)),y:min(1,max(0,y)),pressure:active.pressure && document.advancedInputSettings?.pressureEnabled != false ? min(1,max(0,p.pressure)):1,tilt:active.tilt ? min(1,max(0,p.tilt)):0,elapsedMs:time)
    }
    @discardableResult public mutating func begin(_ point:DrawingPoint,sampledColor:String?=nil)->Bool{
        cancel();lastError=nil;guard let kind=DrawingCatalog.find(toolId)?.kind else{return false}
        if advancedMeasurementActive || advancedSelectionActive{guard let p=normalized(point)else{return false};gesture=[p];return true}
        prepareObjectSnap();if let symmetry=document.advancedGuideState?.symmetry,symmetry != "none"{mirrorIds=(0..<3).map{_ in drawingID()}}
        if kind=="stroke",brush.advancedBrush != nil{var snapshot=brush;if document.advancedInputSettings?.pressureEnabled==false{snapshot.advancedBrush?.pressureEnabled=false};gestureBrush=snapshot}
        guard let p=normalized(point)else{return false}
        if !["pick","select"].contains(kind),!layerEditable(document.activeLayer){lastError=layerEditError(document.activeLayer);return false}
        if kind=="erase",document.activeLayer.alphaLock==true{reportError("Turn off Alpha Lock before erasing.");return false}
        if kind=="pick"{if let c=sampleColor(p){setBrush(color:c)};return true}
        if kind=="fill"{return fillAt(p)}
        if kind=="select" && toolId=="select.magic"{
            reportError("Magic Wand needs rendered pixels");return false
        }
        if kind=="select"{clearSelection()}
        if kind=="transform" && rasterSelection != nil{reportError("Select editable objects to transform; use Magic Wand selection for layer masks.");return false}
        if kind=="transform" && selection.isEmpty{
            selection=topObject(p,activeOnly:true).flatMap{$0.shape != "canvas" ? Set([$0.id]):nil} ?? []
            if selection.isEmpty{lastError="Select artwork to move";return false}
        }
        if !["select","transform"].contains(kind){clearSelection()}
        blendSample=sampledColor.flatMap{validDrawingColor($0) ? $0:nil};gesture=[p];updatePreview();return true
    }
    public mutating func append(_ point:DrawingPoint){
        guard let last=gesture.last,gesture.count<20000,var p=normalized(point)else{return}
        if ["stroke","erase","blend"].contains(DrawingCatalog.find(toolId)?.kind ?? "") && gesture.count>1{
            let retain=(gestureBrush ?? brush).smoothing*0.48;p.x=p.x*(1-retain)+last.x*retain;p.y=p.y*(1-retain)+last.y*retain
        }
        if hypot(p.x-last.x,p.y-last.y)<0.00013 && abs(p.pressure-last.pressure)<0.03{return}
        gesture.append(p);updatePreview()
    }
    private func shapeFor()->String{
        switch toolId{case "diagram.connector":return "arrow";case "diagram.box":return "rectangle";case "diagram.ellipse":return "ellipse";case "material.sticker":return "sticker";case "stamp.pattern":return "pattern"
        default:return toolId.split(separator:".").last.map(String.init) ?? ""}
    }
    private mutating func updatePreview(){
        guard let first=gesture.first,let last=gesture.last,let kind=DrawingCatalog.find(toolId)?.kind,!["select","transform"].contains(kind)else{return}
        let pts=["shape","gradient"].contains(kind) ? [first,last]:gesture
        let active=gestureBrush ?? brush
        let color=kind=="blend" ? blendSample ?? sampleColor(first) ?? document.background:active.color
        let shape:String
        switch kind{case "stroke":shape=active.advancedBrush != nil ? "advanced-brush-v1":"brush-v2";case "blend":shape=toolId=="blend.mix" ? "pixel-mix":(["blend.blur","blend.soften"].contains(toolId) ? "pixel-blur":"pixel-smudge")
        case "shape","stamp":shape=shapeFor();default:shape=""}
        preview=DrawingObject(id:preview?.id ?? drawingID(),kind:kind,toolId:toolId,points:pts,color:color,size:active.size,
          opacity:active.opacity,smoothing:active.smoothing,shape:shape,secondaryColor:document.secondaryColor,advancedBrush:kind=="stroke" ? active.advancedBrush:nil,alphaLocked:document.activeLayer.alphaLock==true ? true:nil)
    }
    @discardableResult public mutating func end()->Bool{
        if advancedMeasurementActive{guard let first=gesture.first,let last=gesture.last else{return false};measuredGuidePoints=[first,last];advancedMeasurement=measureAdvancedGuide(from:GeometryPoint(x:first.x*Double(document.width),y:first.y*Double(document.height)),to:GeometryPoint(x:last.x*Double(document.width),y:last.y*Double(document.height)));cancel();return advancedMeasurement != nil}
        if advancedSelectionActive{reportError("The advanced selection needs the rendered canvas.");cancel();return false}
        guard let first=gesture.first,let last=gesture.last else{preview=nil;return false}
        let pts=gesture;let obj=preview;let marks=obj.map(mirroredMarks) ?? [];let kind=DrawingCatalog.find(toolId)?.kind
        cancel()
        if kind=="select"{
            if pts.count==1{selectionOutline=[];selection=topObject(first,activeOnly:true).flatMap{$0.shape != "canvas" ? Set([$0.id]):nil} ?? [];return true}
            let lx=min(first.x,last.x),hx=max(first.x,last.x),ly=min(first.y,last.y),hy=max(first.y,last.y)
            selectionOutline=toolId=="select.lasso" && pts.count>=3 ? pts:[DrawingPoint(x:lx,y:ly),DrawingPoint(x:hx,y:ly),DrawingPoint(x:hx,y:hy),DrawingPoint(x:lx,y:hy)]
            let result=document.activeLayer.objects.filter{o in
                o.kind != "erase" && !["canvas","region-cut"].contains(o.shape) && intersects(o,selectionOutline)
            }
            selection=Set(result.map{$0.id});return true
        }
        if kind=="transform"{
            guard let proposed=translatePreview(dx:last.x-first.x,dy:last.y-first.y)else{return false}
            return commit(proposed)
        }
        guard obj != nil else{return false};return objects(document.activeLayer.objects+marks)
    }
    public mutating func cancel(){finishPendingLayerOpacityGesture();cancelAdvancedDiagramGesture();gesture.removeAll();preview=nil;blendSample=nil;gestureBrush=nil;mirrorIds=[];objectSnapAnchors=[];perspectiveAnchor=nil}
    private func transformedPoint(_ p:DrawingPoint,cx:Double,cy:Double,_ o:DrawingObject)->DrawingPoint{
        let w=Double(document.width),h=Double(document.height)
        let dx=(p.x-cx)*w,dy=(p.y-cy)*h
        let x=(dx+o.skewX*dy)*o.scaleX,y=(dy+o.skewY*dx)*o.scaleY
        let angle=o.rotation*Double.pi/180
        return DrawingPoint(x:cx+(x*cos(angle)-y*sin(angle))/w,y:cy+(x*sin(angle)+y*cos(angle))/h,pressure:p.pressure,tilt:p.tilt,elapsedMs:p.elapsedMs)
    }
    private func geometry(_ o:DrawingObject)->([DrawingPoint],Bool){
        if let affine=o.advancedAffine{var copy=o;copy.advancedAffine=nil;let r=geometry(copy);return(r.0.map(affine.map),r.1)}
        if let vector=o.vectorRegion,let paths=try? AdvancedVector.contours(vector,width:document.width,height:document.height){return(paths.flatMap{$0.0},paths.count==1 && paths[0].1)}
        if o.shape=="canvas"{return ([DrawingPoint(x:0,y:0),DrawingPoint(x:1,y:0),DrawingPoint(x:1,y:1),DrawingPoint(x:0,y:1)],true)}
        if ["shape","fill","image","text"].contains(o.kind),let a=o.points.first,let b=o.points.last{
            let cx=(a.x+b.x)/2,cy=(a.y+b.y)/2,rx=abs(a.x-b.x)/2,ry=abs(a.y-b.y)/2
            if o.kind=="text"{
                let lines=o.text.components(separatedBy:.newlines)
                let line=lines.map{$0.unicodeScalars.count}.max() ?? 1
                let tw=o.size*Double(max(1,line))*0.56/Double(document.width)
                let th=o.size*(0.95+1.2*Double(max(0,lines.count-1)))/Double(document.height)
                let top=a.y-(o.fontStyle=="curve" ? th+o.size/Double(document.height):th)
                // Advanced text renders around its actual baseline
                // alignment. Shift the existing deterministic hit estimate
                // before the same physical rotation/scale/affine; retain
                // legacy left geometry and its existing width/height math.
                let left:Double
                switch o.advancedText?.alignment{
                case "center":left=a.x-tw/2
                case "right":left=a.x-tw
                default:left=a.x
                }
                let pts=[DrawingPoint(x:left,y:top),DrawingPoint(x:left+tw,y:top),
                         DrawingPoint(x:left+tw,y:a.y+th*0.25),DrawingPoint(x:left,y:a.y+th*0.25)]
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
        return (o.points,o.kind=="path"&&o.shape=="svg-fill")
    }
    private func bounds(_ o:DrawingObject)->[Double]{
        let pts=geometry(o).0;let x=o.size/Double(document.width)/2,y=o.size/Double(document.height)/2
        return [(pts.map{$0.x}.min() ?? 0)-x,(pts.map{$0.y}.min() ?? 0)-y,
            (pts.map{$0.x}.max() ?? 0)+x,(pts.map{$0.y}.max() ?? 0)+y]
    }
    private func intersects(_ o:DrawingObject,_ region:[DrawingPoint])->Bool{
        guard o.objectVisible != false else{return false}
        if let vector=o.vectorRegion,let paths=try? AdvancedVector.contours(vector,width:document.width,height:document.height){
            if region.contains(where:{hit($0,o)}){return true}
            let boundary=Array(zip(region,Array(region.dropFirst())+Array(region.prefix(1))))
            for (points,closed) in paths where !points.isEmpty{
                if points.contains(where:{insidePolygon($0,region)}){return true}
                let pts=closed ? points+[points[0]]:points
                if zip(pts,pts.dropFirst()).contains(where:{edge in boundary.contains{segmentsCross(edge.0,edge.1,$0.0,$0.1)}}){return true}
            };return false
        }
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
        if o.objectVisible==false{return false}
        if let affine=o.advancedAffine,let inverse=affine.inverse(){var copy=o;copy.advancedAffine=nil;return hit(inverse.map(p),copy)}
        if let region=o.vectorRegion,let style=o.advancedVectorStyle{return AdvancedVector.hit(region,style:style,p:p,width:document.width,height:document.height)}
        let b=bounds(o)
        if o.kind=="path" && o.shape=="svg-fill"{return insidePolygon(p,o.points)}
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
            for o in l.objects.reversed() where o.shape != "region-cut" && hit(p,o){if o.kind=="erase"{break};return o}
        };return nil
    }
    public func sampleColor(_ p:DrawingPoint)->String?{topObject(p)?.color ?? document.background}
    @discardableResult public mutating func fillAt(_ point:DrawingPoint)->Bool{
        let candidate=topObject(point,activeOnly:true)
        let target=(candidate?.kind=="shape" && ["rectangle","ellipse","triangle","polygon"].contains(candidate?.shape ?? "")) ? candidate:nil
        let fill=DrawingObject(kind:"fill",toolId:"fill.solid",points:target?.points ?? [DrawingPoint(x:0,y:0),DrawingPoint(x:1,y:1)],
           color:brush.color,size:brush.size,opacity:brush.opacity,shape:target?.shape ?? "canvas",rotation:target?.rotation ?? 0,
           scaleX:target?.scaleX ?? 1,scaleY:target?.scaleY ?? 1,skewX:target?.skewX ?? 0,skewY:target?.skewY ?? 0)
        if document.activeLayer.alphaLock==true{return objects(document.activeLayer.objects+[fill])}
        var values=document.activeLayer.objects.filter{!(target==nil && $0.kind=="fill" && $0.shape=="canvas")};let i=values.firstIndex{$0.id==target?.id} ?? 0;values.insert(fill,at:i);return objects(values)
    }
    @discardableResult public mutating func insertFillRegion(_ base64:String,topLeft:DrawingPoint,bottomRight:DrawingPoint)->Bool{
        let value=DrawingObject(kind:"image",toolId:"fill.solid",points:[topLeft,bottomRight],color:brush.color,size:brush.size,
            opacity:brush.opacity,shape:"region",imageBase64:base64)
        guard value.isValid else{lastError="The fill region exceeds the editable image limit or is invalid";return false}
        return objects(document.activeLayer.objects+[value])
    }
    private func translatePreview(dx:Double,dy:Double)->DrawingDocument?{
        guard dx.isFinite,dy.isFinite,layerEditable(document.activeLayer)else{return nil}
        let selected=document.activeLayer.objects.filter{selection.contains($0.id)}
        guard !selected.isEmpty else{return nil}
        if selected.contains(where:{$0.vectorRegion != nil || $0.advancedAffine != nil}){
            let move=GeometryPoint(x:dx*Double(document.width),y:dy*Double(document.height))
            guard let changed=try? document.activeLayer.objects.map({selection.contains($0.id) ? try advancedTransform($0,translation:move,scaleX:1,scaleY:1,rotation:0,skewX:0,skewY:0,pivot:GeometryPoint(x:0,y:0)):$0})else{return nil}
            var l=document.activeLayer;l.objects=changed;return onLayer(l)
        }
        let all=selected.flatMap{$0.points}
        guard let lx=all.map({$0.x}).min(),let hx=all.map({$0.x}).max(),let ly=all.map({$0.y}).min(),let hy=all.map({$0.y}).max()else{return nil}
        let x=min(1-hx,max(-lx,dx)),y=min(1-hy,max(-ly,dy))
        var layer=document.activeLayer
        layer.objects=layer.objects.map{item in var o=item
            if selection.contains(o.id){o.points=o.points.map{p in DrawingPoint(x:min(1,max(0,p.x+x)),y:min(1,max(0,p.y+y)),pressure:p.pressure,tilt:p.tilt,elapsedMs:p.elapsedMs)}}
            return o
        }
        return onLayer(layer)
    }
    @discardableResult public mutating func selectAdvancedObject(_ objectId:String,additive:Bool=false)->Bool{
        guard let target=document.activeLayer.objects.first(where:{$0.id==objectId && $0.objectVisible != false && !["erase","blend"].contains($0.kind) && !["canvas","region-cut"].contains($0.shape)})else{return false}
        let before=selection;clearSelection();selection=additive ? before.union([target.id]):[target.id];cancel();return true
    }
    @discardableResult public mutating func setAdvancedObjectVisibility(_ objectId:String,visible:Bool)->Bool{
        guard document.activeLayer.objects.contains(where:{$0.id==objectId})else{return false}
        let result=objects(document.activeLayer.objects.map{item in var o=item;if o.id==objectId{o.objectVisible=visible ? nil:false};return o})
        if result && !visible{selection.remove(objectId)};return result
    }
    @discardableResult public mutating func selectAdvancedVector(_ objectId:String,additive:Bool=false)->Bool{
        guard advancedVectorRegion(objectId) != nil else{return false};return selectAdvancedObject(objectId,additive:additive)
    }
    public func advancedVectorRegion(_ objectId:String)->GeometryRegion?{
        guard let o=document.activeLayer.objects.first(where:{$0.id==objectId && $0.kind=="path"})else{return nil}
        let normalized:GeometryRegion
        if let r=o.vectorRegion{normalized=r}else{
            guard o.points.count>=2,o.toolId != "path.curve" else{return nil}
            normalized=GeometryRegion(contours:[GeometryPath(nodes:o.points.map{GeometryNode(point:GeometryPoint(x:$0.x,y:$0.y))},closed:o.shape=="svg-fill")])
        }
        return try? AdvancedVector.physical(normalized,width:document.width,height:document.height)
    }
    @discardableResult public mutating func commitAdvancedRasterWarp(_ result:AdvancedRasterWarpResult)->Bool{
        let layer=document.activeLayer;guard let original=layer.objects.first(where:{$0.id==result.objectId}),original==result.original,original.kind=="image",original.shape != "region-cut",layerEditable(layer),layer.alphaLock != true else{reportError("Artwork or selection changed; unlock the active layer and try again.");return false}
        guard validRasterMask(result.pngBase64),result.pngBase64 != original.imageBase64 else{reportError("Invalid or unchanged raster warp.");return false}
        return objects(layer.objects.map{item in var o=item;if o.id==original.id{o.imageBase64=result.pngBase64;o.liftOrigin=nil};return o})
    }
    @discardableResult public mutating func insertAdvancedVector(_ region:GeometryRegion,style:AdvancedVectorStyle)->Bool{
        guard region.isValid(),style.isValid else{return false}
        do{let value=try AdvancedVector.mark(AdvancedVector.normalized(region,width:document.width,height:document.height),style:style)
            guard objects(document.activeLayer.objects+[value])else{return false};clearSelection();selection=[value.id];return true
        }catch{reportError(error.localizedDescription);return false}
    }
    @discardableResult public mutating func updateAdvancedVector(_ objectId:String,region:GeometryRegion,style:AdvancedVectorStyle?=nil)->Bool{
        guard var target=document.activeLayer.objects.first(where:{$0.id==objectId && $0.kind=="path"})else{return false}
        let chosen=style ?? target.advancedVectorStyle ?? AdvancedVectorStyle(fillColor:target.shape=="svg-fill" ? target.color:nil,strokeColor:target.shape=="svg-fill" ? nil:target.color,strokeWidth:target.size,opacity:target.opacity)
        guard region.isValid(),chosen.isValid else{return false}
        do{let normalized=try AdvancedVector.normalized(region,width:document.width,height:document.height)
            target.shape="advanced-vector";target.advancedAffine=nil;target.rotation=0;target.scaleX=1;target.scaleY=1;target.skewX=0;target.skewY=0;target.opacity=1
            let changed=try AdvancedVector.change(target,region:normalized,style:chosen)
            return objects(document.activeLayer.objects.map{$0.id==objectId ? changed:$0})
        }catch{reportError(error.localizedDescription);return false}
    }
    @discardableResult public mutating func combineAdvancedVectors(_ ids:[String],operation:String)->Bool{
        guard ids.count==2,Set(ids).count==2,let a=advancedVectorRegion(ids[0]),let b=advancedVectorRegion(ids[1])else{reportError("Select exactly two closed vector paths.");return false}
        let old=document.activeLayer.objects;guard let template=old.last(where:{ids.contains($0.id)}),let position=old.firstIndex(where:{ids.contains($0.id)})else{return false}
        var style=template.advancedVectorStyle ?? AdvancedVectorStyle(fillColor:template.color,strokeColor:nil);style.shapeLabel="Combined path"
        do{let marks=try DrawingGeometry.combine(a:a,b:b,operation:operation).map{try AdvancedVector.mark(AdvancedVector.normalized($0,width:document.width,height:document.height),style:style)}
            var rest=old.filter{!ids.contains($0.id)};rest.insert(contentsOf:marks,at:min(position,rest.count));guard objects(rest)else{return false};clearSelection();selection=Set(marks.map{$0.id});return true
        }catch{reportError(error.localizedDescription);return false}
    }
    @discardableResult public mutating func offsetAdvancedVector(_ objectId:String,distance:Double)->Bool{
        guard let r=advancedVectorRegion(objectId),r.contours.count==1 else{reportError("Offset one simple contour at a time.");return false}
        do{return updateAdvancedVector(objectId,region:GeometryRegion(contours:[try DrawingGeometry.offset(path:r.contours[0],distance:distance)]))}catch{reportError(error.localizedDescription);return false}
    }
    /// The Paper Typography selection outline is the same real, transformed
    /// four-corner text geometry used for hit-testing. It belongs only to
    /// one currently selected visible advanced text object, never a stale id
    /// or a decorative rectangle inferred from the reference image.
    public func paperSelectedTextContour()->[DrawingPoint]?{
        guard selection.count==1,let id=selection.first,document.activeLayer.visible,
            let object=document.activeLayer.objects.first(where:{$0.id==id}),object.kind=="text",
            object.objectVisible != false,object.advancedText != nil else{return nil}
        let (points,closed)=geometry(object)
        guard closed,points.count==4,points.allSatisfy({$0.x.isFinite && $0.y.isFinite})else{return nil}
        return points
    }
    public func advancedObjectBounds(_ objectId:String)->GeometryRect?{
        guard let o=document.activeLayer.objects.first(where:{$0.id==objectId})else{return nil}
        if let region=o.vectorRegion{return try? AdvancedVector.bounds(AdvancedVector.physical(region,width:document.width,height:document.height))}
        let pts=geometry(o).0,w=Double(document.width),h=Double(document.height)
        guard let x=pts.map({$0.x}).min(),let y=pts.map({$0.y}).min()else{return nil}
        return GeometryRect(x:x*w,y:y*h,width:(pts.map{$0.x}.max()!-x)*w,height:(pts.map{$0.y}.max()!-y)*h)
    }
    public var advancedSelectionBounds:GeometryRect?{
        let rects=selection.compactMap(advancedObjectBounds);guard let x=rects.map({$0.x}).min(),let y=rects.map({$0.y}).min()else{return nil}
        return GeometryRect(x:x,y:y,width:rects.map{$0.x+$0.width}.max()!-x,height:rects.map{$0.y+$0.height}.max()!-y)
    }
    private func advancedTransform(_ o:DrawingObject,translation:GeometryPoint,scaleX:Double,scaleY:Double,rotation:Double,skewX:Double,skewY:Double,pivot:GeometryPoint)throws->DrawingObject{
        guard !["erase","blend"].contains(o.kind),!["canvas","region-cut"].contains(o.shape)else{throw AdvancedVector.VectorError.invalid}
        if let region=o.vectorRegion{
            let physical=try AdvancedVector.physical(region,width:document.width,height:document.height)
            let transformed=GeometryRegion(contours:try physical.contours.map{try DrawingGeometry.transform(path:$0,translation:translation,scaleX:scaleX,scaleY:scaleY,rotation:rotation,origin:pivot,skewX:skewX,skewY:skewY)})
            return try AdvancedVector.change(o,region:AdvancedVector.normalized(transformed,width:document.width,height:document.height))
        }
        let next=try AdvancedAffine.physical(width:document.width,height:document.height,translation:translation,scaleX:scaleX,scaleY:scaleY,rotation:rotation,skewX:skewX,skewY:skewY,pivot:pivot).after(o.advancedAffine ?? AdvancedAffine())
        guard next.isValid,o.points.map(next.map).allSatisfy({(-2...3).contains($0.x) && (-2...3).contains($0.y)})else{throw AdvancedVector.VectorError.invalid}
        var changed=o;changed.advancedAffine=next;changed.liftOrigin=nil;return changed
    }
    @discardableResult public mutating func transformAdvancedSelection(translation:GeometryPoint=GeometryPoint(x:0,y:0),scaleX:Double=1,scaleY:Double=1,rotation:Double=0,skewX:Double=0,skewY:Double=0,pivot:GeometryPoint?=nil)->Bool{
        guard let bounds=advancedSelectionBounds else{reportError("Select artwork first.");return false};let origin=pivot ?? bounds.center
        guard translation.valid,origin.valid,[scaleX,scaleY,rotation,skewX,skewY].allSatisfy({$0.isFinite}),abs(scaleX)>=0.01,abs(scaleY)>=0.01,abs(scaleX)<=16,abs(scaleY)<=16,abs(skewX)<=4,abs(skewY)<=4,abs(1-skewX*skewY)>=1e-6 else{return false}
        do{let values=try document.activeLayer.objects.map{selection.contains($0.id) ? try advancedTransform($0,translation:translation,scaleX:scaleX,scaleY:scaleY,rotation:rotation,skewX:skewX,skewY:skewY,pivot:origin):$0};return objects(values)}catch{reportError(error.localizedDescription);return false}
    }
    private mutating func arrangeAdvanced(_ mode:String,distribute:Bool,equalGaps:Bool=true)->Bool{
        let selected=document.activeLayer.objects.filter{selection.contains($0.id)};guard selected.count>=2 else{reportError("Select at least two objects.");return false}
        let rects=selected.compactMap{advancedObjectBounds($0.id)};guard rects.count==selected.count else{return false}
        do{let offsets=try distribute ? DrawingGeometry.distribute(rects:rects,axis:mode,equalGaps:equalGaps):DrawingGeometry.align(rects:rects,mode:mode)
            let moves=Dictionary(uniqueKeysWithValues:zip(selected.map{$0.id},offsets));let values=try document.activeLayer.objects.map{o in
                guard let m=moves[o.id]else{return o};return try advancedTransform(o,translation:m,scaleX:1,scaleY:1,rotation:0,skewX:0,skewY:0,pivot:GeometryPoint(x:0,y:0))}
            return objects(values)
        }catch{reportError(error.localizedDescription);return false}
    }
    @discardableResult public mutating func alignAdvancedSelection(_ mode:String)->Bool{arrangeAdvanced(mode,distribute:false)}
    @discardableResult public mutating func distributeAdvancedSelection(axis:String,equalGaps:Bool=true)->Bool{arrangeAdvanced(axis,distribute:true,equalGaps:equalGaps)}
    @discardableResult public mutating func insertAdvancedText(_ text:String,at:GeometryPoint,style:AdvancedTextStyle)->Bool{
        guard style.isValid,!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,text.utf16.count<=2000,at.valid,(0...Double(document.width)).contains(at.x),(0...Double(document.height)).contains(at.y)else{reportError("Choose valid text, font settings and paper position.");return false}
        let value=DrawingObject(kind:"text",toolId:"text.insert",points:[DrawingPoint(x:at.x/Double(document.width),y:at.y/Double(document.height))],color:style.fillColor,size:style.fontSize,text:text,advancedText:style)
        guard objects(document.activeLayer.objects+[value])else{return false};clearSelection();selection=[value.id];return true
    }
    @discardableResult public mutating func updateAdvancedText(_ objectId:String,text:String,at:GeometryPoint,style:AdvancedTextStyle)->Bool{
        guard var o=document.activeLayer.objects.first(where:{$0.id==objectId && $0.kind=="text"}),style.isValid,!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,text.utf16.count<=2000,at.valid,(0...Double(document.width)).contains(at.x),(0...Double(document.height)).contains(at.y)else{return false}
        let point=DrawingPoint(x:at.x/Double(document.width),y:at.y/Double(document.height)),old=o.points[0]
        if let path=o.advancedTextPath{guard let updated=try? path.contours.map({try DrawingGeometry.transform(path:$0,translation:GeometryPoint(x:point.x-old.x,y:point.y-old.y))})else{return false};o.advancedTextPath=GeometryRegion(contours:updated)}
        o.points=[point];o.text=text;o.size=style.fontSize;o.color=style.fillColor;o.advancedText=style;o.opacity=1;return objects(document.activeLayer.objects.map{$0.id==objectId ? o:$0})
    }
    @discardableResult public mutating func setAdvancedTextPath(_ objectId:String,pathObjectId:String?)->Bool{
        guard let target=document.activeLayer.objects.first(where:{$0.id==objectId && $0.advancedText != nil})else{return false}
        var path:GeometryRegion?=nil
        if let id=pathObjectId{guard let region=advancedVectorRegion(id),let first=region.contours.first,let normalized=try? AdvancedVector.normalized(GeometryRegion(contours:[first]),width:document.width,height:document.height)else{return false};path=normalized}
        return objects(document.activeLayer.objects.map{item in var o=item;if o.id==target.id{o.advancedTextPath=path;o.advancedTextPathObjectId=pathObjectId};return o})
    }
    @discardableResult public mutating func insertAdvancedImage(_ base64:String,name:String,sourceKind:String,topLeft:DrawingPoint=DrawingPoint(x:0.15,y:0.2),bottomRight:DrawingPoint=DrawingPoint(x:0.85,y:0.8))->Bool{
        let value=DrawingObject(kind:"image",toolId:"import.image",points:[topLeft,bottomRight],imageBase64:base64,advancedAssetName:boundedDrawingAssetLabel(name.trimmingCharacters(in:.whitespacesAndNewlines),characterLimit:180),advancedAssetKind:sourceKind)
        guard value.isValid,objects(document.activeLayer.objects+[value])else{return false};clearSelection();selection=[value.id];return true
    }
    @discardableResult public mutating func insertText(_ text:String,at:DrawingPoint=DrawingPoint(x:0.28,y:0.4),fontStyle:String="serif",fontSize:Double?=nil,color:String?=nil)->Bool{
        guard let p=normalized(at) else{return false};let o=DrawingObject(kind:"text",toolId:"text.insert",points:[p],color:color ?? brush.color,
          size:fontSize ?? max(24,min(512,brush.size*2)),opacity:brush.opacity,text:text.trimmingCharacters(in:.whitespacesAndNewlines),fontStyle:fontStyle)
        return objects(document.activeLayer.objects+[o])
    }
    @discardableResult public mutating func insertDiagramNote(_ text:String,at:DrawingPoint=DrawingPoint(x:0.28,y:0.4),fontSize:Double?=nil,color:String?=nil)->Bool{
        guard let p=normalized(at)else{return false}
        let o=DrawingObject(kind:"text",toolId:"diagram.note",points:[p],color:color ?? brush.color,size:fontSize ?? max(24,min(512,brush.size*2)),
           opacity:brush.opacity,shape:"diagram-note",text:text.trimmingCharacters(in:.whitespacesAndNewlines),fontStyle:"sans",secondaryColor:document.secondaryColor)
        return objects(document.activeLayer.objects+[o])
    }
    @discardableResult public mutating func updateText(_ objectID:String,text:String,fontStyle:String,fontSize:Double,at:DrawingPoint,color:String?=nil)->Bool{
        guard document.activeLayer.objects.contains(where:{$0.id==objectID && $0.kind=="text"})else{return false}
        let result=document.activeLayer.objects.map{item->DrawingObject in var o=item
            if o.id==objectID,let start=o.points.first{
                o.text=text.trimmingCharacters(in:.whitespacesAndNewlines);o.fontStyle=fontStyle;o.size=fontSize
                o.points=o.points.map{p in DrawingPoint(x:at.x+(p.x-start.x),y:at.y+(p.y-start.y),pressure:p.pressure,tilt:p.tilt,elapsedMs:p.elapsedMs)}
                o.color=color ?? o.color
            };return o
        }
        return objects(result)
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
        if selected.contains(where:{$0.vectorRegion != nil || $0.advancedAffine != nil}){return transformAdvancedSelection(translation:GeometryPoint(x:dx*Double(document.width),y:dy*Double(document.height)),scaleX:scale*(flipX ? -1:1),scaleY:scale*(flipY ? -1:1),rotation:rotation)}
        if scale==1 && rotation==0 && !flipX && !flipY{
            guard let proposed=translatePreview(dx:dx,dy:dy)else{return false};return commit(proposed)
        }
        let all=selected.flatMap{$0.points}
        guard let lx=all.map({$0.x}).min(),let hx=all.map({$0.x}).max(),let ly=all.map({$0.y}).min(),let hy=all.map({$0.y}).max()else{return false}
        let cx=(lx+hx)/2,cy=(ly+hy)/2,w=Double(document.width),h=Double(document.height),angle=rotation*Double.pi/180
        func point(_ p:DrawingPoint)->DrawingPoint{
            let x=(p.x-cx)*w*scale*(flipX ? -1:1),y=(p.y-cy)*h*scale*(flipY ? -1:1)
            return DrawingPoint(x:cx+dx+(x*cos(angle)-y*sin(angle))/w,y:cy+dy+(x*sin(angle)+y*cos(angle))/h,pressure:p.pressure,tilt:p.tilt,elapsedMs:p.elapsedMs)
        }
        let changed=document.activeLayer.objects.map{item->DrawingObject in
            guard selection.contains(item.id)else{return item}
            var o=item;let oriented=["image","shape","text","fill","stamp"].contains(o.kind)
            let localX=((o.points.map{$0.x}.min() ?? 0)+(o.points.map{$0.x}.max() ?? 0))/2
            let localY=((o.points.map{$0.y}.min() ?? 0)+(o.points.map{$0.y}.max() ?? 0))/2
            let center=point(DrawingPoint(x:localX,y:localY))
            if oriented && o.kind != "stamp"{
                o.points=o.points.map{p in DrawingPoint(x:center.x+(p.x-localX)*scale,y:center.y+(p.y-localY)*scale,pressure:p.pressure,tilt:p.tilt,elapsedMs:p.elapsedMs)}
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
    @discardableResult public mutating func maskSelection(rasterMaskBase64:String?=nil)->Bool{
        var l=document.activeLayer;guard layerEditable(l)else{return false}
        if rasterSelection != nil{
            guard let encoded=rasterMaskBase64,validRasterMask(encoded)else{reportError("The raster selection must be encoded as a valid alpha mask");return false}
            l.rasterMaskBase64=encoded;let result=commit(onLayer(l));if result{clearSelection()};return result
        }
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
        var l=document.activeLayer;guard !AdvancedLayerTree.locked(l,frame:document.activeFrame)else{return false};l.mask=[];l.rasterMaskBase64=nil;l.psdMaskExtent=nil;return commit(onLayer(l))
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
    @discardableResult public mutating func bendSelection(amount:Double,axis:String)->Bool{
        guard validNumber(amount,-0.3,0.3),["horizontal","vertical"].contains(axis)else{reportError("Choose a bend between -30% and 30%.");return false}
        let selected=document.activeLayer.objects.filter{selection.contains($0.id)}
        guard !selected.isEmpty,selected.allSatisfy({["stroke","path"].contains($0.kind)})else{reportError("Vector Bend requires selected editable strokes or paths.");return false}
        let vertical=axis=="vertical"
        func driver(_ p:DrawingPoint)->Double{vertical ? p.x:p.y}
        let all=selected.flatMap{$0.points};guard let lo=all.map(driver).min(),let hi=all.map(driver).max(),hi-lo>=1e-6 else{
            reportError("Choose the other bend direction for this geometry.");return false
        }
        let span=hi-lo
        func warp(_ p:DrawingPoint)->DrawingPoint{
            let t=(driver(p)-lo)/span,displacement=amount*4*t*(1-t)
            var q=p;if vertical{q.y+=displacement}else{q.x+=displacement};return q
        }
        var result:[DrawingObject]=[]
        for var item in document.activeLayer.objects{
            if !selection.contains(item.id){result.append(item);continue}
            var source=item.points
            if item.shape=="svg-fill",let first=source.first,first != source.last{source.append(first)}
            guard let first=source.first else{return false}
            var points=[warp(first)]
            if source.count>1{for i in 1..<source.count{
                let a=source[i-1],b=source[i],steps=max(1,Int(ceil(abs(driver(b)-driver(a))/span*24)))
                guard points.count+steps<=20000 else{reportError("The bent path exceeds the editable point limit.");return false}
                for n in 1...steps{
                    let t=Double(n)/Double(steps)
                    points.append(warp(DrawingPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t,pressure:a.pressure+(b.pressure-a.pressure)*t,tilt:a.tilt+(b.tilt-a.tilt)*t,elapsedMs:a.elapsedMs.flatMap{start in b.elapsedMs.map{start+($0-start)*t}})))
                }
            }}
            guard points.allSatisfy({$0.isValid})else{reportError("This bend would move artwork beyond the paper.");return false}
            item.points=points;result.append(item)
        }
        return objects(result)
    }
    @discardableResult public mutating func alignSelection()->Bool{
        let pts=document.activeLayer.objects.filter{selection.contains($0.id)}.flatMap{$0.points}
        guard let lx=pts.map({$0.x}).min(),let hx=pts.map({$0.x}).max(),let ly=pts.map({$0.y}).min(),let hy=pts.map({$0.y}).max()else{return false}
        return transformSelection(dx:0.5-(lx+hx)/2,dy:0.5-(ly+hy)/2)
    }
}
