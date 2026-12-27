import Foundation

/// Editable reusable artwork. Portable files contain only selected marks, never the source note.
public struct AdvancedSticker:Equatable,Sendable,Identifiable {
    public static let maximumBytes=4*1024*1024
    public let id,name:String;public let width,height:Int;public let marks:[DrawingObject]
    public var artwork:DrawingDocument{
        let layer=DrawingLayer(name:"Sticker",objects:marks)
        return DrawingDocument(title:name,width:width,height:height,frames:[DrawingFrame(layers:[layer])],paperTexture:false,transparentPaper:true)
    }
    /// Fit the selected artwork, rather than the mostly empty original sheet, in shelf previews.
    public var previewArtwork:DrawingDocument{
        let paper=artwork,probe=DrawingEngine(document:paper),rects=marks.compactMap{probe.advancedObjectBounds($0.id)}
        guard rects.count==marks.count,let left=rects.map({$0.x}).min(),let right=rects.map({$0.x+$0.width}).max(),let top=rects.map({$0.y}).min(),let bottom=rects.map({$0.y+$0.height}).max() else{return paper}
        let w=right-left,h=bottom-top,pad=marks.map{max(1,$0.size,$0.advancedVectorStyle?.strokeWidth ?? 0)}.max() ?? 1
        let fit=min(1,230.4/max(1,w),230.4/max(1,h));var zoom=max(0.05,min(256,218/(max(w,h)+pad*2)/fit))
        var tmp=DrawingEngine(document:.init(title:name,width:256,height:256,paperTexture:false,transparentPaper:true))
        while zoom>=0.05{if (try? place(into:&tmp,at:.init(x:0.5,y:0.5),scale:zoom,maxScale:256))==true{return tmp.document};zoom*=0.5}
        return paper
    }
    private static func fail(_ message:String)->DrawingGeometryError{.invalid(message)}
    private static func portable(_ o:DrawingObject)->Bool{
        o.isValid && o.objectVisible != false && o.alphaLocked != true && ["stroke","stamp","shape","fill","image","path","text"].contains(o.kind) && !["canvas","region-cut"].contains(o.shape) && o.opacity>0
    }
    private func check()throws{
        guard UUID(uuidString:id)?.uuidString.lowercased()==id,name==name.trimmingCharacters(in:.whitespacesAndNewlines),!name.isEmpty,name.utf8.count<=120,!name.unicodeScalars.contains(where:{$0.value<32}),(64...4096).contains(width),(64...4096).contains(height),(1...256).contains(marks.count),Set(marks.map{$0.id}).count==marks.count,marks.allSatisfy(Self.portable),artwork.isValid else{throw Self.fail("Invalid or unsupported editable sticker.")}
        let ids=Set(marks.filter{$0.kind=="path"}.map{$0.id})
        guard marks.allSatisfy({$0.advancedTextPathObjectId.map{ids.contains($0)} ?? true})else{throw Self.fail("Unresolved sticker text path.")}
    }
    private struct Wire:Codable {let format:String;let version:Int;let id,name:String;let width,height:Int;let objects:[DrawingObject]}
    public func encode()throws->Data{
        try check();let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
        let data=try enc.encode(Wire(format:"grapsee-editable-sticker",version:1,id:id,name:name,width:width,height:height,objects:marks))
        guard data.count<=Self.maximumBytes else{throw Self.fail("A sticker must be four MiB or smaller.")};return data
    }
    public static func decode(_ bytes:Data)throws->Self{
        guard (1...maximumBytes).contains(bytes.count)else{throw fail("Invalid sticker file size.")}
        var validator=try PortablePresetJson(bytes);try validator.check()
        guard let header=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],Set(header.keys)==Set(["format","version","id","name","width","height","objects"]),let objs=header["objects"] as? [Any],(1...256).contains(objs.count)else{throw fail("Invalid sticker fields or object count.")}
        let w=try JSONDecoder().decode(Wire.self,from:bytes)
        guard w.format=="grapsee-editable-sticker",w.version==1 else{throw fail("Unsupported sticker version.")}
        let item=Self(id:w.id,name:w.name,width:w.width,height:w.height,marks:w.objects);try item.check();return item
    }
    public static func capture(engine:DrawingEngine,name:String)throws->Self{
        let doc=engine.document,l=doc.activeLayer,selected=engine.selection
        guard (1...256).contains(selected.count)else{throw fail("Select 1 to 256 editable objects on one layer first.")}
        guard AdvancedLayerTree.visible(l,frame:doc.activeFrame),l.opacity==1,l.blendMode=="normal",l.clippingMask != true,l.mask.isEmpty,l.rasterMaskBase64==nil,(l.effect ?? "none")=="none",l.advancedMaterial==nil,l.advancedImageEffects?.isIdentity != false,AdvancedLayerTree.ancestors(l.folderId,folders:doc.activeFrame.layerFolders ?? []).allSatisfy({$0.opacity==1 && $0.blendMode=="normal"}) else{throw fail("Layer masks, effects and blending cannot be captured independently. Use plain source objects.")}
        let picked=l.objects.filter{selected.contains($0.id)}
        guard picked.count==selected.count,picked.allSatisfy(portable),let first=l.objects.firstIndex(where:{selected.contains($0.id)})else{throw fail("Select visible independent objects, not cuts or blended pixels.")}
        guard !l.objects.dropFirst(first+1).contains(where:{$0.objectVisible != false && (["blend","erase"].contains($0.kind)||$0.shape=="region-cut")})else{throw fail("A later eraser or blend affects this artwork. Place the clean objects on a separate layer first.")}
        guard picked.allSatisfy({$0.advancedTextPathObjectId.map(selected.contains) ?? true})else{throw fail("Include the linked text path in the sticker selection.")}
        let marks=picked.map{item->DrawingObject in var o=item;o.liftOrigin=nil;return o}
        let value=Self(id:UUID().uuidString.lowercased(),name:name.trimmingCharacters(in:.whitespacesAndNewlines),width:doc.width,height:doc.height,marks:marks)
        _=try value.encode();return value
    }
    @discardableResult public func insert(into engine:inout DrawingEngine,at:DrawingPoint=DrawingPoint(x:0.5,y:0.5),scale:Double=1)throws->Bool{try place(into:&engine,at:at,scale:scale,maxScale:8)}
    private func place(into engine:inout DrawingEngine,at:DrawingPoint,scale:Double,maxScale:Double)throws->Bool{
        try check();guard at.isValid,(0.05...maxScale).contains(scale)else{throw Self.fail("Invalid sticker placement.")}
        let dest=engine.document,dl=dest.activeLayer
        guard AdvancedLayerTree.visible(dl,frame:dest.activeFrame),!AdvancedLayerTree.locked(dl,frame:dest.activeFrame),dl.alphaLock != true else{throw Self.fail("Choose a visible, unlocked destination layer with Alpha Lock off.")}
        let probe=DrawingEngine(document:artwork),rects=marks.compactMap{probe.advancedObjectBounds($0.id)}
        guard rects.count==marks.count,let left=rects.map({$0.x}).min(),let right=rects.map({$0.x+$0.width}).max(),let top=rects.map({$0.y}).min(),let bottom=rects.map({$0.y+$0.height}).max() else{throw Self.fail("Missing sticker bounds.")}
        let dw=Double(dest.width),dh=Double(dest.height),k=min(1,0.9*dw/max(1,right-left),0.9*dh/max(1,bottom-top))*scale
        let map=AdvancedAffine(a:k*Double(width)/dw,d:k*Double(height)/dh,tx:at.x-k*(left+right)/(2*dw),ty:at.y-k*(top+bottom)/(2*dh))
        guard let inv=map.inverse()else{throw Self.fail("Invalid sticker transform.")}
        let ids=Dictionary(uniqueKeysWithValues:marks.map{($0.id,UUID().uuidString.lowercased())})
        func point(_ p:GeometryPoint)->GeometryPoint{.init(x:p.x*map.a+map.tx,y:p.y*map.d+map.ty)}
        func region(_ r:GeometryRegion)->GeometryRegion{.init(contours:r.contours.map{path in var p=path;p.nodes=path.nodes.map{n in var v=n;v.point=point(n.point);v.incoming=n.incoming.map(point);v.outgoing=n.outgoing.map(point);return v};return p})}
        let inserted=marks.map{item->DrawingObject in var o=item;o.id=ids[item.id]!;o.points=item.points.map(map.map);o.size*=k
            o.vectorRegion=item.vectorRegion.map(region);o.advancedTextPath=item.advancedTextPath.map(region)
            if var style=item.advancedVectorStyle{style.strokeWidth*=k;style.dash=style.dash.map{$0*k};o.advancedVectorStyle=style}
            if var t=item.advancedText{t.fontSize*=k;t.tracking*=k;t.strokeWidth*=k;o.advancedText=t}
            o.advancedAffine=item.advancedAffine.map{map.after($0).after(inv)}
            o.advancedTextPathObjectId=item.advancedTextPathObjectId.flatMap{ids[$0]}
            o.sourceStrokeId=item.kind=="stroke" ? (item.sourceStrokeId ?? item.id):nil;o.liftOrigin=nil
            return o
        }
        guard inserted.allSatisfy({$0.isValid})else{throw Self.fail("Sticker crosses the editable paper or style bounds. Move or resize it first.")}
        guard engine.insertObjects(inserted) else{return false}
        for (i,o) in inserted.enumerated(){_=engine.selectAdvancedObject(o.id,additive:i>0)};return true
    }
}
