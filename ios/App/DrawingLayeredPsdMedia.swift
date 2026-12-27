import Foundation
import UIKit
import CoreGraphics

/// User-requested local PSD transfer. Each editable layer is independently
/// decoded/encoded, including actual alpha masks, not a composite screenshot.
enum DrawingLayeredPsdMedia {
    private static let separator=" / "
    private static func invalid(_ text:String)->DrawingLayeredPsdError{.invalid(text)}
    private static func raster(_ image:UIImage)throws->DrawingRgbaRaster{
        guard let cg=image.cgImage else{throw invalid("PSD layer image is unreadable.")}
        let w=cg.width,h=cg.height
        guard (1...DrawingLayeredPsdCodec.maxSide).contains(w),(1...DrawingLayeredPsdCodec.maxSide).contains(h) else{throw invalid("PSD layer exceeds canvas bounds.")}
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let drawn=bytes.withUnsafeMutableBytes{raw->Bool in
            guard let pointer=raw.baseAddress,
              let ctx=CGContext(data:pointer,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue)else{return false}
            ctx.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true
        }
        guard drawn else{throw invalid("Could not obtain real PSD layer pixels.")}
        for offset in stride(from:0,to:bytes.count,by:4){
            let a=Int(bytes[offset+3])
            if a==0{bytes[offset]=0;bytes[offset+1]=0;bytes[offset+2]=0}
            else if a<255{for c in 0..<3{bytes[offset+c]=UInt8(min(255,(Int(bytes[offset+c])*255+a/2)/a))}}
        }
        return DrawingRgbaRaster(width:w,height:h,rgba:Data(bytes))
    }
    private static func png(_ r:DrawingRgbaRaster)throws->String{
        let bytes=try DrawingStudioRenderer.pngData(raster:r)
        guard bytes.count<=2*1024*1024 else{throw invalid("A PSD layer exceeds the editable 2 MB image budget; reduce that layer's resolution without changing the original file.")}
        return bytes.base64EncodedString()
    }
    private static func maskPng(_ mask:DrawingPsdMask,w:Int,h:Int)throws->String{
        var rgba=[UInt8](repeating:255,count:w*h*4)
        for index in stride(from:3,to:rgba.count,by:4){rgba[index]=UInt8(mask.outside)}
        let values=Array(mask.values)
        for y in 0..<mask.height{for x in 0..<mask.width{rgba[((mask.top+y)*w+mask.left+x)*4+3]=values[y*mask.width+x]}}
        return try png(DrawingRgbaRaster(width:w,height:h,rgba:Data(rgba)))
    }
    static func decode(_ bytes:Data,title:String="Imported PSD")throws->DrawingDocument{
        let doc=try DrawingLayeredPsdCodec.decode(bytes), w=doc.width,h=doc.height
        guard w>=64,h>=64 else{throw invalid("PSD canvas is smaller than the editable drawing's 64-pixel minimum.")}
        let actualFolders=doc.layers.filter{!$0.groups.isEmpty}.allSatisfy{$0.blendMode=="normal" && $0.groups.count<=8 && !$0.groups.contains(where:{$0.contains("/")})}
        var folders=[[String]:AdvancedLayerFolder]()
        func folder(_ path:[String],_ order:Int)->String?{
            guard actualFolders,let name=path.last else{return nil}
            if let existing=folders[path]{return existing.id}
            let parent=folder(Array(path.dropLast()),order),record=AdvancedLayerFolder(name:name,parentId:parent,order:order)
            folders[path]=record;return record.id
        }
        var layers=[DrawingLayer]()
        for (index,l) in doc.layers.enumerated(){
            let group=l.groups.joined(separator:separator)
            guard group.utf16.count<=120 && !l.groups.contains(where:{$0.contains(separator)}) else{throw invalid("PSD group path exceeds the editable group-name budget.")}
            var objects=[DrawingObject]()
            if let pixels=l.raster{
                objects.append(DrawingObject(kind:"image",toolId:"import.image",points:[
                    DrawingPoint(x:Double(l.left)/Double(w),y:Double(l.top)/Double(h)),
                    DrawingPoint(x:Double(l.left+pixels.width)/Double(w),y:Double(l.top+pixels.height)/Double(h))],imageBase64:try png(pixels)))
            }
            var layer=DrawingLayer(name:l.name,visible:l.visible,locked:l.locked,opacity:Double(l.opacity)/255.0,blendMode:l.blendMode,objects:objects,group:group,folderId:folder(l.groups,index),clippingMask:l.clipping ? true:nil,alphaLock:l.alphaLock ? true:nil)
            if let m=l.mask{layer.rasterMaskBase64=try maskPng(m,w:w,h:h)}
            layers.append(layer)
        }
        guard let active=layers.last(where:{$0.visible && !$0.locked}) ?? layers.last else{throw invalid("PSD has no editable layers.")}
        let orderedFolders=folders.values.sorted{$0.order==$1.order ? $0.name<$1.name:$0.order<$1.order}
        let frame=DrawingFrame(layers:layers,layerFolders:orderedFolders.isEmpty ? nil:orderedFolders)
        var result=DrawingDocument()
        let trimmed=title.trimmingCharacters(in:.whitespacesAndNewlines)
        result.title=trimmed.isEmpty ? "Imported PSD":String(trimmed.prefix(240))
        result.width=w;result.height=h;result.frames=[frame];result.activeFrameId=frame.id;result.activeLayerId=active.id
        result.paperTexture=false;result.transparentPaper=true
        guard result.isValid else{throw invalid("PSD layers exceed the editable project's lossless storage budget. Reduce image sizes/layers and try again.")}
        _=try DrawingDocumentCodec.encode(result)
        return result
    }
    private static func cropped(_ r:DrawingRgbaRaster)->(Int,Int,DrawingRgbaRaster?){
        let pixels=Array(r.rgba);var l=r.width,t=r.height,right = -1,bottom = -1
        for y in 0..<r.height{for x in 0..<r.width where pixels[(y*r.width+x)*4+3]>0{
            l=min(l,x);t=min(t,y);right=max(right,x);bottom=max(bottom,y)
        }}
        guard right>=0 else{return(0,0,nil)}
        let w=right-l+1,h=bottom-t+1;var data=Data();data.reserveCapacity(w*h*4)
        for y in 0..<h{
            let start=((t+y)*r.width+l)*4;data.append(contentsOf:pixels[start..<(start+w*4)])
        }
        return(l,t,DrawingRgbaRaster(width:w,height:h,rgba:data))
    }
    private static func exportMask(_ layer:DrawingLayer,w:Int,h:Int)throws->DrawingPsdMask?{
        guard !layer.mask.isEmpty||layer.rasterMaskBase64 != nil else{return nil}
        var alpha=[UInt8](repeating:255,count:w*h)
        if let encoded=layer.rasterMaskBase64{
            guard let data=Data(base64Encoded:encoded),let image=UIImage(data:data)else{throw invalid("The saved PSD mask could not be read.")}
            // Match the native canvas renderer when a stored selection
            // mask was sampled at a lower bounded preview resolution.
            let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
            let rendered=UIGraphicsImageRenderer(size:CGSize(width:w,height:h),format:format).image{_ in
                image.draw(in:CGRect(x:0,y:0,width:w,height:h))
            }
            let values=Array(try raster(rendered).rgba)
            for i in 0..<alpha.count{alpha[i]=values[i*4+3]}
        }
        if !layer.mask.isEmpty{
            let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
            let renderer=UIGraphicsImageRenderer(size:CGSize(width:w,height:h),format:format)
            let image=renderer.image{_ in
                let path=UIBezierPath()
                for(index,p) in layer.mask.enumerated(){let point=CGPoint(x:p.x*Double(w),y:p.y*Double(h))
                    if index==0{path.move(to:point)}else{path.addLine(to:point)}}
                path.close();UIColor.white.setFill();path.fill()
            }
            let values=Array(try raster(image).rgba)
            for i in 0..<alpha.count{alpha[i]=UInt8((Int(values[i*4+3])*Int(alpha[i])+127)/255)}
        }
        return DrawingPsdMask(left:0,top:0,width:w,height:h,values:Data(alpha),outside:255)
    }
    private static func merged(_ document:DrawingDocument)throws->DrawingRgbaRaster{
        let bytes=try DrawingStudioRenderer.pngData(document:document,transparent:document.transparentPaper==true)
        guard let image=UIImage(data:bytes) else{throw invalid("Unable to render the actual merged PSD image.")}
        return try raster(image)
    }
    static func encode(_ document:DrawingDocument)throws->Data{
        guard document.isValid else{throw invalid("The drawing is invalid.")}
        let w=document.width,h=document.height
        guard w<=DrawingLayeredPsdCodec.maxSide,h<=DrawingLayeredPsdCodec.maxSide else{throw invalid("Layered PSD export is limited to 2048 pixels per side; no hidden resizing.")}
        let frame=document.activeFrame,folders=frame.layerFolders ?? []
        guard !frame.layers.contains(where:{$0.alphaLock==true && $0.locked}) else{throw invalid("PSD full lock already includes alpha protection; export GDRAW to preserve both independent controls.")}
        guard !folders.contains(where:{!$0.visible || $0.locked || $0.opacity != 1 || $0.blendMode != "normal" || $0.name.contains(separator)})else{throw invalid("This editable PSD subset cannot preserve non-neutral folder attributes. Export flattened PSD or GDRAW.")}
        let siblings=Dictionary(grouping:folders,by:{($0.parentId ?? "root")+"|"+$0.name})
        guard !siblings.values.contains(where:{$0.count>1}), !folders.contains(where:{f in !frame.layers.contains(where:{l in AdvancedLayerTree.ancestors(l.folderId,folders:folders).contains(where:{$0.id==f.id})})}) else{throw invalid("PSD path representation cannot preserve empty or identically named sibling folders. Use GDRAW.")}
        guard !frame.layers.contains(where:{$0.folderId != nil && $0.blendMode != "normal"})else{throw invalid("This editable PSD subset cannot preserve isolated folder blending. Export flattened PSD or GDRAW.")}
        let ordered=try DrawingLayeredPsdCodec.validatedSourceLayers(document)
        guard ordered.count+(document.transparentPaper==true ? 0:1)<=24 else{throw invalid("Editable PSD supports 24 layers including opaque canvas paper.")}
        var layers=[DrawingPsdLayer](),budget=0
        if document.transparentPaper != true{
            let blank=DrawingLayer(name:"Canvas paper"),frame=DrawingFrame(layers:[blank])
            var paper=document;paper.frames=[frame];paper.activeFrameId=frame.id;paper.activeLayerId=blank.id;paper.onionSkin=false;paper.transparentPaper=false;paper.advancedAnimationState=nil
            let pixels=try merged(paper);layers.append(DrawingPsdLayer(name:"Canvas paper",raster:pixels,locked:true));budget+=w*h
        }
        for l in ordered{
            let raw=try DrawingStudioRenderer.layerImageForPsd(document:document,layerId:l.id)
            let (left,top,pixels)=cropped(try raster(raw)),mask=try exportMask(l,w:w,h:h)
            budget+=(pixels.map{$0.width*$0.height} ?? 0)+(mask.map{$0.width*$0.height} ?? 0)
            guard budget<=DrawingLayeredPsdCodec.maxPixels else{throw invalid("Layered PSD export exceeds the bounded pixel budget; reduce layer sizes.")}
            layers.append(DrawingPsdLayer(name:l.name,left:left,top:top,raster:pixels,visible:l.visible,locked:l.locked,opacity:Int((l.opacity*255).rounded()),blendMode:l.blendMode,groups:l.folderId != nil ? AdvancedLayerTree.ancestors(l.folderId,folders:folders).reversed().map{$0.name} : (l.group.isEmpty ? []:l.group.components(separatedBy:separator)),mask:mask,clipping:l.clippingMask==true,alphaLock:l.alphaLock==true))
        }
        return try DrawingLayeredPsdCodec.encode(DrawingLayeredPsd(width:w,height:h,layers:layers,composite:try merged(document)))
    }
}
