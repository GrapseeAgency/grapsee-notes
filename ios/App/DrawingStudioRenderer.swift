import SwiftUI
import UIKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

// A single Core Graphics renderer supplies the on-screen artwork and the actual
// PNG/GIF exports. Guides, onion skins, selection outlines, and viewport chrome
// are presentation aids; they are deliberately excluded from exported artwork.
enum DrawingStudioRenderer {
    enum RenderError: LocalizedError {
        case invalidCanvas, missingFrame, encodingFailed, animationTooLarge, pixelEditTooLarge, liftUnavailable
        var errorDescription: String? {
            switch self {
            case .invalidCanvas: return "The drawing dimensions are unsupported."
            case .pixelEditTooLarge: return "This raster edit requires at most 4,194,304 original paper pixels. Resize the paper or select editable objects."
            case .liftUnavailable: return "Use a visible unlocked layer without a clipping mask or Alpha Lock dependency."
            case .missingFrame: return "The drawing frame no longer exists."
            case .encodingFailed: return "Grapsee could not encode the drawing."
            case .animationTooLarge: return "GIF export is limited to 2048 pixels per side and 24 million total frame pixels. Reduce the canvas size or the number of frames, then try again."
            }
        }
    }

    static func pngData(document: DrawingDocument, frameID: String? = nil, transparent: Bool = false) throws -> Data {
        guard let frame = document.frames.first(where: { $0.id == (frameID ?? document.activeFrameId) }) else {
            throw RenderError.missingFrame
        }
        let image = try raster(document: document, frame: frame, transparent: transparent)
        // Set the standard PNG pHYs chunk explicitly rather than relying
        // on implicit UIImage/CGImage metadata (often emitted at 72 dpi).
        // This changes no decoded raster pixel.
        guard let data=image.pngData() else{throw RenderError.encodingFailed}
        return try pngResolution(data,dpi:document.resolutionDpi ?? 300)
    }

    static func pngResolution(_ bytes:Data,dpi:Int)throws->Data {
        let signature=Data([137,80,78,71,13,10,26,10])
        guard bytes.prefix(8)==signature,(36...1200).contains(dpi) else{throw RenderError.encodingFailed}
        func integer(_ n:UInt32)->Data{Data([UInt8((n>>24)&255),UInt8((n>>16)&255),UInt8((n>>8)&255),UInt8(n&255)])}
        func read(_ i:Int)->UInt32{bytes[i..<(i+4)].reduce(0){($0<<8)|UInt32($1)}}
        func crc(_ d:Data)->UInt32 {
            var c:UInt32=0xffffffff
            for b in d{c ^= UInt32(b);for _ in 0..<8{c=(c&1)==1 ? (c>>1)^0xedb88320:c>>1}}
            return c^0xffffffff
        }
        let ppm=UInt32((Double(dpi)/0.0254).rounded())
        var phys=Data("pHYs".utf8);phys.append(integer(ppm));phys.append(integer(ppm));phys.append(1)
        var result=signature,position=8,header=false,ended=false
        while position+12<=bytes.count {
            let length=Int(read(position));guard length<=bytes.count-position-12 else{throw RenderError.encodingFailed}
            let end=position+12+length,type=String(decoding:bytes[(position+4)..<(position+8)],as:UTF8.self)
            if type != "pHYs"{result.append(bytes[position..<end])}
            if type=="IHDR" {
                guard !header,length==13 else{throw RenderError.encodingFailed}
                header=true;result.append(integer(9));result.append(phys);result.append(integer(crc(phys)))
            }
            position=end
            if type=="IEND"{ended=true;break}
        }
        guard header,ended,position==bytes.count else{throw RenderError.encodingFailed}
        return result
    }

    // PSD's RGB(A) composite uses straight alpha. Core Graphics renders
    // premultiplied RGBA; undo premultiplication explicitly before encoding.
    static func psdData(document:DrawingDocument) throws -> Data {
        guard let frame=document.frames.first(where:{$0.id==document.activeFrameId}) else{throw RenderError.missingFrame}
        let image=try raster(document:document,frame:frame,transparent:false)
        guard let cg=image.cgImage else{throw RenderError.encodingFailed}
        let w=cg.width,h=cg.height
        guard (1...4096).contains(w),(1...4096).contains(h),w*h<=16*1024*1024 else{throw RenderError.invalidCanvas}
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let success=bytes.withUnsafeMutableBytes{raw -> Bool in
            guard let ptr=raw.baseAddress,
                  let ctx=CGContext(data:ptr,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
            ctx.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true
        }
        guard success else{throw RenderError.encodingFailed}
        for i in stride(from:0,to:bytes.count,by:4) {
            let a=Int(bytes[i+3])
            if a==0 {bytes[i]=0;bytes[i+1]=0;bytes[i+2]=0}
            else if a<255 {for channel in 0..<3{bytes[i+channel]=UInt8(min(255,(Int(bytes[i+channel])*255+a/2)/a))}}
        }
        return try DrawingPsdCodec.encode(DrawingRgbaRaster(width:w,height:h,rgba:Data(bytes)))
    }

    static func pngData(raster:DrawingRgbaRaster) throws -> Data {
        guard raster.isValid,let provider=CGDataProvider(data:raster.rgba as CFData),
              let cg=CGImage(width:raster.width,height:raster.height,bitsPerComponent:8,bitsPerPixel:32,
                  bytesPerRow:raster.width*4,space:CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue|CGBitmapInfo.byteOrder32Big.rawValue),
                  provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent),
              let bytes=UIImage(cgImage:cg).pngData() else{throw RenderError.encodingFailed}
        // The editable project's validated import budget is 2 MiB. Do not
        // silently resize or flatten away colour/transparency to pass it.
        guard bytes.count<=2*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        return bytes
    }

    static func sampleColor(document:DrawingDocument,point:DrawingPoint) -> String? {
        guard let image = try? raster(document:document,frame:document.activeFrame,transparent:false,maximumSide:1536),
              let cg = image.cgImage, cg.width>0, cg.height>0 else{return nil}
        let x=min(cg.width-1,max(0,Int(point.x*Double(cg.width))))
        let y=min(cg.height-1,max(0,Int(point.y*Double(cg.height))))
        guard let pixel=cg.cropping(to:CGRect(x:CGFloat(x),y:CGFloat(y),width:1,height:1)) else{return nil}
        var bytes=[UInt8](repeating:0,count:4)
        let succeeded=bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let pointer=raw.baseAddress,
                  let ctx=CGContext(data:pointer,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
            ctx.draw(pixel,in:CGRect(x:0,y:0,width:1,height:1));return true
        }
        guard succeeded,bytes[3]>0 else{return nil}
        let alpha=Int(bytes[3])
        func unpremultiply(_ b:UInt8)->Int{min(255,(Int(b)*255+alpha/2)/alpha)}
        return String(format:"#%02X%02X%02X",unpremultiply(bytes[0]),unpremultiply(bytes[1]),unpremultiply(bytes[2]))
    }

    static func gifData(document: DrawingDocument) throws -> Data {
        guard !document.frames.isEmpty else { throw RenderError.missingFrame }
        // Match Android's explicit export work budget. No unannounced
        // downsampling of the user's animation or hidden resize.
        guard (1...2048).contains(document.width),(1...2048).contains(document.height),
              Int64(document.width)*Int64(document.height)*Int64(document.frames.count)<=24_000_000 else {
            throw RenderError.animationTooLarge
        }
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            bytes as CFMutableData, UTType.gif.identifier as CFString, document.frames.count, nil
        ) else { throw RenderError.encodingFailed }
        let properties = [kCGImagePropertyGIFDictionary:
            [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        CGImageDestinationSetProperties(destination, properties)
        for frame in document.frames {
            try autoreleasepool {
                let image = try raster(document: document, frame: frame, transparent: false)
                guard let cg = image.cgImage else { throw RenderError.encodingFailed }
                let seconds = max(0.02, Double(frame.durationMs) / 1000)
                let frameProperties = [kCGImagePropertyGIFDictionary:
                    [kCGImagePropertyGIFDelayTime: seconds, kCGImagePropertyGIFUnclampedDelayTime: seconds]] as CFDictionary
                CGImageDestinationAddImage(destination, cg, frameProperties)
            }
        }
        guard CGImageDestinationFinalize(destination) else { throw RenderError.encodingFailed }
        return bytes as Data
    }

    static func size(_ document: DrawingDocument) -> CGSize {
        CGSize(width: CGFloat(document.width), height: CGFloat(document.height))
    }

    /// Actual bounded animation preview; file export never consumes this
    /// reduced raster. The caller may pre-cache a work-budgeted frame set.
    static func framePreviewData(document:DrawingDocument,frameId:String,maximumSide:Int=480,transparent:Bool=false)throws->Data {
        guard (64...768).contains(maximumSide),let frame=document.frames.first(where:{$0.id==frameId}) else{throw RenderError.invalidCanvas}
        let image=try raster(document:document,frame:frame,transparent:transparent,maximumSide:maximumSide)
        guard let data=image.pngData() else{throw RenderError.encodingFailed};return data
    }

    private static func raster(document: DrawingDocument, frame: DrawingFrame, transparent: Bool, maximumSide: Int = 4096,layerAffines:[String:AdvancedAffine]=[:]) throws -> UIImage {
        let s = size(document)
        guard s.width >= 1, s.height >= 1, s.width <= 8192, s.height <= 8192,
              s.width * s.height <= 32_000_000 else { throw RenderError.invalidCanvas }
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(1,CGFloat(maximumSide)/max(s.width,s.height)); format.opaque = !transparent && document.transparentPaper != true
        if frame.layerFolders?.isEmpty==false || frame.layers.contains(where:{$0.clippingMask==true}) || !layerAffines.isEmpty{
            func depth(_ nodes:[AdvancedLayerNode])->Int{nodes.map{$0.folderId != nil ? 1+depth($0.children):0}.max() ?? 0}
            let pixels=Double(s.width*format.scale)*Double(s.height*format.scale)
            guard pixels*Double(depth(AdvancedLayerTree.nodes(frame))+3)<=48_000_000 else{throw RenderError.invalidCanvas}
        }
        return UIGraphicsImageRenderer(size: s, format: format).image { renderer in
            renderFrame(renderer.cgContext, document: document, frame: frame, transparent: transparent,rasterScale:format.scale,layerAffines:layerAffines)
        }
    }

    static func renderAdvancedAnimationPlan(_ plan:AdvancedAnimationRenderPlan,maximumSide:Int=1600)throws->UIImage{
        let doc=plan.document
        return try raster(document:doc,frame:doc.activeFrame,transparent:false,maximumSide:min(4096,max(64,maximumSide)),layerAffines:plan.layerAffines)
    }
    static func renderAdvancedAnimation(document:DrawingDocument,state:AdvancedAnimationState,sceneId:String,timeMs:Int,maximumSide:Int=1600,onion:Bool=false)throws->UIImage{
        try renderAdvancedAnimation(projection:AdvancedAnimationMedia.prepare(document:document,state:state),sceneId:sceneId,timeMs:timeMs,maximumSide:maximumSide,onion:onion)
    }
    static func renderAdvancedAnimation(projection:AdvancedAnimationProjection,sceneId:String,timeMs:Int,maximumSide:Int=1600,onion:Bool=false)throws->UIImage{
        let plan=try projection.project(sceneId:sceneId,timeMs:timeMs),doc=plan.document
        if !onion{return try renderAdvancedAnimationPlan(plan,maximumSide:maximumSide)}
        let s=size(doc),format=UIGraphicsImageRendererFormat();format.scale=min(1,CGFloat(min(4096,max(64,maximumSide)))/max(s.width,s.height));format.opaque=doc.transparentPaper != true
        let neighbors=try projection.onionSamples(sceneId:sceneId,timeMs:timeMs).map{sample -> (UIImage,CGFloat) in let p=try projection.project(sceneId:sample.sample.sceneId,timeMs:sample.sample.timeMs);return (try raster(document:p.document,frame:p.document.activeFrame,transparent:true,maximumSide:maximumSide,layerAffines:p.layerAffines),CGFloat(sample.opacity))}
        let current=try raster(document:doc,frame:doc.activeFrame,transparent:true,maximumSide:maximumSide,layerAffines:plan.layerAffines)
        return UIGraphicsImageRenderer(size:s,format:format).image{r in let full=CGRect(origin:.zero,size:s);if doc.transparentPaper != true{paper(r.cgContext,document:doc,bounds:full)};inContext(r.cgContext){for (image,alpha) in neighbors{image.draw(in:full,blendMode:.normal,alpha:alpha)};current.draw(in:full)}}
    }

    static func renderFrame(
        _ ctx: CGContext, document: DrawingDocument, frame: DrawingFrame,
        transparent: Bool = false, preview: DrawingObject? = nil, onion: Bool = false,
        preparedPixelPreview:UIImage?=nil, deferLivePixelPreview:Bool=false,
        rasterScale:CGFloat=1,layerAffines:[String:AdvancedAffine]=[:],
        cache: ((DrawingLayer) -> UIImage?)? = nil
    ) {
        let s = size(document)
        let full = CGRect(origin: .zero, size: s)
        ctx.saveGState()
        ctx.clip(to: full)
        if !transparent && document.transparentPaper != true { paper(ctx, document: document, bounds: full) }

        if onion, document.onionSkin,
           let index = document.frames.firstIndex(where: { $0.id == frame.id }), index > 0 {
            ctx.saveGState()
            ctx.setAlpha(0.24)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            renderFrame(ctx, document: document, frame: document.frames[index - 1], transparent: true,rasterScale:rasterScale)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        if frame.layerFolders?.isEmpty==false || frame.layers.contains(where:{$0.clippingMask==true || $0.objects.contains{$0.alphaLocked==true}}) || preview?.alphaLocked==true || !layerAffines.isEmpty {
            renderAdvancedHierarchy(ctx,document:document,frame:frame,preview:preview,preparedPixelPreview:preparedPixelPreview,
              deferLivePixelPreview:deferLivePixelPreview,rasterScale:rasterScale,layerAffines:layerAffines,cache:cache)
            ctx.restoreGState();return
        }
        for layer in frame.layers where layer.visible && layer.opacity > 0 {
            ctx.saveGState()
            // A layer is an isolated transparency group. Erasing affects only
            // its transparent pixels, never the paper or another layer.
            if let first=layer.mask.first,layer.mask.count>=3 {
                let path=CGMutablePath()
                path.move(to:canvasPoint(first,size:s))
                for p in layer.mask.dropFirst(){path.addLine(to:canvasPoint(p,size:s))}
                path.closeSubpath();ctx.addPath(path);ctx.clip()
            }
            ctx.setBlendMode(layerBlend(layer.blendMode))
            ctx.setAlpha(CGFloat(clamp(layer.opacity, 0, 1)))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            let live=layer.id == document.activeLayerId ? preview:nil
            let needsPixels=layer.objects.contains(where:isPixelBlend) || live.map(isPixelBlend)==true
            // Effects and alpha masks operate on the entire isolated layer,
            // including preview and erasure, before its opacity/blend mode.
            if layer.rasterMaskBase64 != nil || (layer.effect ?? "none") != "none" || heavyEffects(layer) {
                let interactive=cache != nil
                let scale=interactive ? min(1,1600/max(s.width,s.height)):rasterScale
                var image:UIImage
                if interactive,heavyEffects(layer) {
                    // Heavy local inference is scheduled through the view's
                    // bounded, coalesced cache. Never run it on main while
                    // the user is drawing or scrubbing a strength control.
                    if let live=live,isPixelBlend(live),let ready=preparedPixelPreview{image=ready}
                    else {
                        var current=layer;if let live=live{current.objects.append(live)}
                        if let ready=cache?(current){image=ready}
                        else if let live=live,!isPixelBlend(live),let base=cache?(layer){
                            image=previewOnBase(base,operation:live,size:s)
                        }else{
                            image=renderLayerRaw(current,size:s,pixelScale:min(1,480/max(s.width,s.height)))
                        }
                    }
                }else if let live=live,isPixelBlend(live) {
                    if let ready=preparedPixelPreview { image=ready }
                    else if deferLivePixelPreview {image=cache?(layer) ?? renderLayerImage(layer,size:s,pixelScale:scale)}
                    else {
                        var current=layer;current.objects.append(live)
                        image=renderLayerImage(current,size:s,pixelScale:scale)
                    }
                } else if let live=live {
                    var current=layer;current.objects.append(live)
                    image=renderLayerImage(current,size:s,pixelScale:interactive ? min(scale,768/max(s.width,s.height)):scale)
                } else {image=cache?(layer) ?? renderLayerImage(layer,size:s,pixelScale:scale)}
                if let mask=layer.rasterMaskBase64 {
                    if let masked=maskedRaster(image,base64:mask,size:s) {inContext(ctx){masked.draw(in:full)}}
                    // Invalid mask data must not reveal masked pixels.
                } else {inContext(ctx){image.draw(in:full)}}
            } else if needsPixels {
                if let live=live,isPixelBlend(live),let ready=preparedPixelPreview {
                    inContext(ctx){ready.draw(in:full)}
                }else{
                    let base=cache?(layer) ?? renderLayerImage(layer,size:s,pixelScale:rasterScale)
                    if let live=live,isPixelBlend(live),!deferLivePixelPreview,let blended=applyPixelBlend(base,object:live,sourceWidth:document.width) {
                        inContext(ctx){blended.draw(in:full)}
                    }else{
                        inContext(ctx){base.draw(in:full)}
                        if let live=live,!isPixelBlend(live){draw(live,context:ctx,size:s)}
                    }
                }
            } else {
                if let image=cache?(layer){inContext(ctx){image.draw(in:full)}}
                else{if layer.advancedDiagramGraph != nil{_ = AdvancedDiagramMedia.draw(context:ctx,layer:layer,size:s,sourceWidth:document.width)};for object in layer.objects{draw(object,context:ctx,size:s)}}
                if let live=live{draw(live,context:ctx,size:s)}
            }
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    /// Actual nested isolated folders and base-alpha clipping. Old flat
    /// documents keep the established native compositor exactly.
    private static func renderAdvancedHierarchy(_ ctx:CGContext,document:DrawingDocument,frame:DrawingFrame,preview:DrawingObject?,
      preparedPixelPreview:UIImage?,deferLivePixelPreview:Bool,rasterScale:CGFloat,layerAffines:[String:AdvancedAffine],cache:((DrawingLayer)->UIImage?)?){
        let s=size(document),full=CGRect(origin:.zero,size:s)
        let interactive=cache != nil
        let scale=interactive ? min(1,1600/max(s.width,s.height)):rasterScale
        let folders=Dictionary(uniqueKeysWithValues:(frame.layerFolders ?? []).map{($0.id,$0)})
        let layers=Dictionary(uniqueKeysWithValues:frame.layers.map{($0.id,$0)})
        struct Held{let image:UIImage;let opacity:Double}
        func imageRenderer(_ pixelScale:CGFloat)->UIGraphicsImageRenderer{
            let f=UIGraphicsImageRendererFormat();f.scale=pixelScale;f.opaque=false
            return UIGraphicsImageRenderer(size:s,format:f)
        }
        func drawImage(_ image:UIImage,to target:CGContext,opacity:Double,blend:String){
            target.saveGState();target.setBlendMode(layerBlend(blend));target.setAlpha(CGFloat(opacity))
            target.beginTransparencyLayer(auxiliaryInfo:nil);inContext(target){image.draw(in:full)}
            target.endTransparencyLayer();target.restoreGState()
        }
        func masked(_ image:UIImage,layer:DrawingLayer)->UIImage?{
            var result=image
            if let first=layer.mask.first,layer.mask.count>=3{
                let original=result
                result=imageRenderer(result.scale).image{r in
                    let path=CGMutablePath();path.move(to:canvasPoint(first,size:s))
                    for p in layer.mask.dropFirst(){path.addLine(to:canvasPoint(p,size:s))}
                    path.closeSubpath();r.cgContext.addPath(path);r.cgContext.clip();inContext(r.cgContext){original.draw(in:full)}
                }
            }
            if let mask=layer.rasterMaskBase64{return maskedRaster(result,base64:mask,size:s)}
            return result
        }
        func imageForLayer(_ layer:DrawingLayer)->UIImage?{
            let live=frame.id==document.activeFrameId && layer.id==document.activeLayerId ? preview:nil
            var current=layer;if let live{current.objects.append(live)}
            let image:UIImage
            if let live,isPixelBlend(live),let ready=preparedPixelPreview{image=ready}
            else if let live,isPixelBlend(live),deferLivePixelPreview{
                if let ready=cache?(layer){image=ready}
                else if interactive,heavyEffects(layer){image=renderLayerRaw(layer,size:s,pixelScale:min(scale,480/max(s.width,s.height)))}
                else{image=renderLayerImage(layer,size:s,pixelScale:scale)}
            }else if interactive,heavyEffects(layer){
                // Keep learned inference on the existing background cache.
                if let ready=cache?(current){image=ready}
                else{image=renderLayerRaw(current,size:s,pixelScale:min(scale,480/max(s.width,s.height)))}
            }else if live==nil,let ready=cache?(layer){image=ready}
            else{image=renderLayerImage(current,size:s,pixelScale:scale)}
            guard let cropped=masked(image,layer:layer)else{return nil}
            if let a=layerAffines[layer.id]{return imageRenderer(cropped.scale).image{r in r.cgContext.concatenate(CGAffineTransform(a:CGFloat(a.a),b:CGFloat(a.b)*s.height/s.width,c:CGFloat(a.c)*s.width/s.height,d:CGFloat(a.d),tx:CGFloat(a.tx)*s.width,ty:CGFloat(a.ty)*s.height));inContext(r.cgContext){cropped.draw(in:full)}}}
            return cropped
        }
        func drawNodes(_ nodes:[AdvancedLayerNode],to target:CGContext){
            var clipBase:Held?
            for node in nodes{
                if let id=node.folderId,let folder=folders[id]{
                    clipBase=nil
                    guard folder.visible,folder.opacity>0 else{continue}
                    let image=imageRenderer(scale).image{r in drawNodes(node.children,to:r.cgContext)}
                    drawImage(image,to:target,opacity:folder.opacity,blend:folder.blendMode)
                    clipBase=Held(image:image,opacity:folder.opacity)
                    continue
                }
                guard let id=node.layerId,let layer=layers[id]else{continue}
                let clipped=layer.clippingMask==true
                if !clipped{clipBase=nil}
                guard layer.visible,layer.opacity>0,(!clipped||clipBase != nil),let image=imageForLayer(layer)else{continue}
                if clipped,let base=clipBase{
                    let result=imageRenderer(image.scale).image{r in inContext(r.cgContext){
                        image.draw(in:full);base.image.draw(in:full,blendMode:.destinationIn,alpha:CGFloat(base.opacity))
                    }}
                    drawImage(result,to:target,opacity:layer.opacity,blend:layer.blendMode)
                }else{
                    drawImage(image,to:target,opacity:layer.opacity,blend:layer.blendMode);clipBase=Held(image:image,opacity:layer.opacity)
                }
            }
        }
        drawNodes(AdvancedLayerTree.nodes(frame),to:ctx)
    }

    static func isPixelBlend(_ object:DrawingObject)->Bool {
        object.kind=="blend" && ["pixel-smudge","pixel-blur","pixel-mix"].contains(object.shape)
    }

    private static func argb(_ image:UIImage)->(pixels:[UInt32],width:Int,height:Int)? {
        guard let cg=image.cgImage,cg.width>0,cg.height>0 else{return nil}
        let w=cg.width,h=cg.height
        guard w <= 4096,h <= 4096,w*h <= 16*1024*1024 else{return nil}
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let ok=bytes.withUnsafeMutableBytes{raw -> Bool in
            guard let pointer=raw.baseAddress,
                let bitmap=CGContext(data:pointer,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
            bitmap.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true
        }
        guard ok else{return nil}
        var pixels=[UInt32](repeating:0,count:w*h)
        for i in pixels.indices {
            let j=i*4,a=UInt32(bytes[j+3])
            if a>0 {
                func straight(_ value:UInt8)->UInt32{min(255,(UInt32(value)*255+a/2)/a)}
                pixels[i]=(a<<24)|(straight(bytes[j])<<16)|(straight(bytes[j+1])<<8)|straight(bytes[j+2])
            }
        }
        return (pixels,w,h)
    }

    private static func imageFromARGB(_ pixels:[UInt32],width:Int,height:Int,scale:CGFloat=1)->UIImage? {
        guard width>0,height>0,width<=4096,height<=4096,pixels.count==width*height else{return nil}
        var bytes=[UInt8](repeating:0,count:pixels.count*4)
        for i in pixels.indices {
            let p=pixels[i],j=i*4
            bytes[j]=UInt8((p>>16)&255);bytes[j+1]=UInt8((p>>8)&255)
            bytes[j+2]=UInt8(p&255);bytes[j+3]=UInt8((p>>24)&255)
        }
        guard let provider=CGDataProvider(data:Data(bytes) as CFData),
            let cg=CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,
                         bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue|CGBitmapInfo.byteOrder32Big.rawValue),
                         provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else{return nil}
        return UIImage(cgImage:cg,scale:scale,orientation:.up)
    }

    private static func applyPixelBlend(_ base:UIImage,object:DrawingObject,sourceWidth:Int)->UIImage? {
        guard var raster=argb(base) else{return nil}
        let original=object.alphaLocked==true ? raster.pixels:nil
        guard DrawingPixelTools.applyBlend(pixels:&raster.pixels,width:raster.width,height:raster.height,sourceWidth:sourceWidth,object:object) else {return nil}
        if let old=original{
            for i in raster.pixels.indices{
                let alpha=old[i]>>24
                raster.pixels[i]=alpha==0 ? 0:(raster.pixels[i]>>24==0 ? old[i]:(alpha<<24)|(raster.pixels[i]&0xffffff))
            }
        }
        return imageFromARGB(raster.pixels,width:raster.width,height:raster.height,scale:base.scale)
    }

    // Pixel operations consume the previously rendered active layer. Batch
    // contiguous geometry, materialize only at a real pixel operation, then
    // continue drawing the rest of the editable layer in document order.
    private static func renderLayerRaw(_ layer:DrawingLayer,size s:CGSize,pixelScale:CGFloat)->UIImage {
        let format=UIGraphicsImageRendererFormat()
        format.scale=pixelScale;format.opaque=false
        let renderer=UIGraphicsImageRenderer(size:s,format:format)
        var base:UIImage?=layer.advancedDiagramGraph != nil ? renderer.image{r in _ = AdvancedDiagramMedia.draw(context:r.cgContext,layer:layer,size:s,sourceWidth:Int(s.width))}:nil
        var batch:[DrawingObject]=[]
        func flush() {
            if batch.isEmpty,base != nil{return}
            let previous=base
            base=renderer.image{r in
                if let previous=previous{inContext(r.cgContext){previous.draw(in:CGRect(origin:.zero,size:s))}}
                for object in batch{draw(object,context:r.cgContext,size:s)}
            }
            batch.removeAll(keepingCapacity:true)
        }
        for object in layer.objects where object.objectVisible != false {
            if isPixelBlend(object) {
                autoreleasepool {
                    flush()
                    if let previous=base,let blended=applyPixelBlend(previous,object:object,sourceWidth:Int(s.width)){
                        base=blended
                    }
                }
            }else if object.alphaLocked==true{
                if object.kind=="erase" || object.shape=="region-cut"{continue}
                autoreleasepool{
                    flush()
                    if let previous=base{
                        let mark=renderer.image{r in draw(object,context:r.cgContext,size:s)}
                        base=renderer.image{r in inContext(r.cgContext){
                            previous.draw(in:CGRect(origin:.zero,size:s))
                            mark.draw(in:CGRect(origin:.zero,size:s),blendMode:.sourceAtop,alpha:1)
                        }}
                    }
                }
            }else{batch.append(object)}
        }
        flush()
        return base ?? renderer.image{_ in}
    }

    fileprivate static func heavyEffects(_ layer:DrawingLayer)->Bool{(layer.effect=="learned-denoise" && (layer.effectAmount ?? 1)>0) || (layer.advancedMaterial?.strength ?? 0)>0 || layer.advancedImageEffects?.isIdentity==false}
    private static func styled(_ image:UIImage,layer:DrawingLayer,sourceWidth:Int)->UIImage{
        let base=toned(image,effect:layer.effect ?? "none",amount:layer.effectAmount ?? 1)
        guard (layer.advancedMaterial?.strength ?? 0)>0 || layer.advancedImageEffects?.isIdentity==false else{return base}
        guard var raster=argb(base),AdvancedEffectLimits.allows(raster.width,raster.height,layer.advancedImageEffects) else{return base}
        if let stack=layer.advancedImageEffects,!stack.isIdentity{_ = AdvancedMaterialEffects.applyEffects(pixels:&raster.pixels,width:raster.width,height:raster.height,stack:stack,sourceWidth:sourceWidth)}
        if let overlay=layer.advancedMaterial,overlay.strength>0{
            var custom:[UInt32]?=nil
            if let source=overlay.customImage,let data=Data(base64Encoded:source.pngBase64),let image=UIImage(data:data),let raw=argb(image),raw.width==source.width,raw.height==source.height{custom=raw.pixels}
            _ = AdvancedMaterialEffects.applyMaterial(pixels:&raster.pixels,width:raster.width,height:raster.height,overlay:overlay,customPixels:custom)
        };return imageFromARGB(raster.pixels,width:raster.width,height:raster.height,scale:base.scale) ?? base
    }
    private static func toned(_ image:UIImage,effect:String,amount:Double=1)->UIImage {
        guard effect != "none",amount>0,var raster=argb(image) else{return image}
        let changed:Bool
        if effect=="learned-denoise" {
            changed=DrawingLearnedDenoise.apply(pixels:&raster.pixels,width:raster.width,height:raster.height,amount:amount)
        }else{changed=DrawingPixelTools.applyTone(pixels:&raster.pixels,effect:effect,amount:amount)}
        guard changed,let result=imageFromARGB(raster.pixels,width:raster.width,height:raster.height,scale:image.scale) else{return image}
        return result
    }

    private static func previewOnBase(_ image:UIImage,operation:DrawingObject,size:CGSize)->UIImage {
        let f=UIGraphicsImageRendererFormat();f.scale=image.scale;f.opaque=false
        return UIGraphicsImageRenderer(size:size,format:f).image{r in
            inContext(r.cgContext){image.draw(in:CGRect(origin:.zero,size:size))}
            draw(operation,context:r.cgContext,size:size)
        }
    }

    static func effectPreviewData(layer:DrawingLayer,width:Int,height:Int)->Data?{
        guard (1...4096).contains(width),(1...4096).contains(height),AdvancedEffectLimits.layer(width,height,layer) else{return nil}
        let s=CGSize(width:CGFloat(width),height:CGFloat(height))
        // At most 512 x 512 working/inference pixels, independent of
        // device density. Full-resolution exports never use this preview.
        return renderLayerImage(layer,size:s,pixelScale:min(1,512/max(s.width,s.height))).pngData()
    }

    private static func renderLayerImage(_ layer:DrawingLayer,size s:CGSize,pixelScale:CGFloat)->UIImage {
        styled(renderLayerRaw(layer,size:s,pixelScale:pixelScale),layer:layer,sourceWidth:Int(s.width.rounded()))
    }

    private static func maskedRaster(_ image:UIImage,base64:String,size:CGSize)->UIImage? {
        guard let bytes=Data(base64Encoded:base64),let mask=UIImage(data:bytes),mask.cgImage != nil else{return nil}
        let f=UIGraphicsImageRendererFormat();f.scale=image.scale;f.opaque=false
        let full=CGRect(origin:.zero,size:size)
        return UIGraphicsImageRenderer(size:size,format:f).image { r in
            inContext(r.cgContext) {
                image.draw(in:full)
                mask.draw(in:full,blendMode:.destinationIn,alpha:1)
            }
        }
    }

    /// PSD stores raw, independently editable layer pixels, not a flattened
    /// visible layer. Visibility, opacity, blend, polygon and alpha masks are
    /// separately encoded as metadata by the layered PSD codec.
    static func layerImageForPsd(document:DrawingDocument,layerId:String)throws->UIImage {
        guard DrawingLayeredPsdCodec.validCanvas(document.width,document.height),
              let layer=document.activeFrame.layers.first(where:{$0.id==layerId}) else {throw RenderError.invalidCanvas}
        return renderLayerImage(layer,size:size(document),pixelScale:1)
    }

    static func layerThumbnailData(document:DrawingDocument,layerId:String,maximumSide:Int=96)throws->Data{
        guard document.isValid,(32...256).contains(maximumSide),let layer=document.activeFrame.layers.first(where:{$0.id==layerId})else{throw RenderError.invalidCanvas}
        let s=size(document),scale=min(1,CGFloat(maximumSide)/max(s.width,s.height))
        var image=renderLayerImage(layer,size:s,pixelScale:scale)
        if let first=layer.mask.first,layer.mask.count>=3{
            let original=image,format=UIGraphicsImageRendererFormat();format.scale=scale;format.opaque=false
            image=UIGraphicsImageRenderer(size:s,format:format).image{r in
                let path=CGMutablePath();path.move(to:canvasPoint(first,size:s))
                for p in layer.mask.dropFirst(){path.addLine(to:canvasPoint(p,size:s))}
                path.closeSubpath();r.cgContext.addPath(path);r.cgContext.clip()
                inContext(r.cgContext){original.draw(in:CGRect(origin:.zero,size:s))}
            }
        }
        if let mask=layer.rasterMaskBase64{guard let clipped=maskedRaster(image,base64:mask,size:s)else{throw RenderError.encodingFailed};image=clipped}
        guard let data=image.pngData()else{throw RenderError.encodingFailed};return data
    }
    static func prepareLayerMerge(document:DrawingDocument,operation:String)throws->AdvancedLayerMergeResult{
        let plan=try AdvancedLayerTree.mergePlan(document,operation:operation)
        let actual=AdvancedLayerTree.mergeDocument(document,plan:plan)
        let image=try raster(document:actual,frame:actual.activeFrame,transparent:actual.transparentPaper==true)
        guard let data=image.pngData(),data.count<=2*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        return AdvancedLayerMergeResult(operation:operation,layerIds:plan.layerIds,pngBase64:data.base64EncodedString())
    }

    static func livePixelPreview(layer:DrawingLayer,width:Int,height:Int,operation:DrawingObject)->Data? {
        guard width>0,height>0,isPixelBlend(operation) else{return nil}
        let s=CGSize(width:CGFloat(width),height:CGFloat(height))
        let scale=min(1,768/max(s.width,s.height))
        let base=renderLayerRaw(layer,size:s,pixelScale:scale)
        let result=applyPixelBlend(base,object:operation,sourceWidth:width) ?? base
        return styled(result,layer:layer,sourceWidth:width).pngData()
    }

    private static let brushPreviewCache:NSCache<NSString,UIImage>={
        let cache=NSCache<NSString,UIImage>();cache.countLimit=48;cache.totalCostLimit=4*1024*1024
        return cache
    }()

    /// The swatch is separate from this neutral educational brush sample. The
    /// sample uses the real stroke renderer on a tiny disposable transparent
    /// surface; no artwork is added to the user's document.
    static func brushPreview(brush:DrawingBrushPreset,toolId:String,dark:Bool=true)->UIImage? {
        if let settings=brush.advancedBrush{
            return advancedBrushPreview(profile:AdvancedBrushProfile(id:"advanced.current",name:brush.name,category:"Custom",subtitle:"",
                baseToolId:brush.toolId,origin:"custom",settings:settings),width:160,height:60,mode:"stroke",color:dark ? "#E8E3CD":"#61563D")
        }
        let resolved=DrawingCatalog.find(toolId)?.kind=="stroke" || DrawingCatalog.find(toolId)?.kind=="erase" || DrawingCatalog.find(toolId)?.kind=="blend" ? toolId:brush.toolId
        let key=[resolved,String(Int(brush.size*10)),String(Int(brush.opacity*100)),String(Int(brush.smoothing*100)),String(brush.pressure),String(brush.tilt),String(dark)].joined(separator:"|") as NSString
        if let cached=brushPreviewCache.object(forKey:key){return cached}
        let width:CGFloat=160,height:CGFloat=60
        let sampleColor=dark ? "#E8E3CD":"#61563D"
        let demoPoints=(0...34).map{index->DrawingPoint in
            let q=Double(index)/34
            // A gently rising pressure-sensitive arc, never document art.
            return DrawingPoint(x:0.10+q*0.78,y:0.71-0.38*sin(q*Double.pi*0.83)-0.07*q,
                                pressure:brush.pressure ? 0.52+0.48*sin(q*Double.pi*0.9):1,
                                tilt:brush.tilt ? 0.28:0)
        }
        let previewSize=min(24,max(4,brush.size*0.9))
        let toolKind=DrawingCatalog.find(resolved)?.kind ?? "stroke"
        var marks:[DrawingObject]=[]
        let sampleID="00000000-0000-0000-0000-000000000001"
        if toolKind=="erase" || toolKind=="blend" {
            marks.append(DrawingObject(id:sampleID,kind:"stroke",toolId:"pencil.graphite",points:demoPoints,color:sampleColor,
                          size:previewSize,opacity:brush.opacity,smoothing:brush.smoothing,shape:"brush-v2"))
            let action=DrawingObject(id:"00000000-0000-0000-0000-000000000002",kind:toolKind,toolId:resolved,
                points:demoPoints[13...23].map{DrawingPoint(x:$0.x,y:$0.y+0.06)},color:sampleColor,
                size:previewSize*1.65,opacity:brush.opacity,smoothing:brush.smoothing,
                shape:toolKind=="blend" ? (resolved=="blend.mix" ? "pixel-mix":((resolved=="blend.blur" || resolved=="blend.soften") ? "pixel-blur":"pixel-smudge")):"")
            marks.append(action)
        }else{
            marks.append(DrawingObject(id:sampleID,kind:"stroke",toolId:resolved,points:demoPoints,
                color:sampleColor,size:previewSize,opacity:brush.opacity,smoothing:brush.smoothing,shape:"brush-v2"))
        }
        let result=renderLayerImage(DrawingLayer(objects:marks),size:CGSize(width:width,height:height),pixelScale:1)
        brushPreviewCache.setObject(result,forKey:key,cost:Int(width*height*4))
        return result
    }

    static func layerImage(_ layer: DrawingLayer, size s: CGSize) -> UIImage? {
        guard s.width > 0,s.height > 0 else{return nil}
        return renderLayerImage(layer,size:s,pixelScale:min(1,1600/max(s.width,s.height)))
    }

    struct FillRegion:Sendable {
        let base64:String
        let topLeft:DrawingPoint
        let bottomRight:DrawingPoint
    }

    static func fillRegion(document:DrawingDocument,point:DrawingPoint)throws->FillRegion {
        guard DrawingEditRaster.fits(document.width,document.height)else{throw RenderError.pixelEditTooLarge}
        let merged=try raster(document:document,frame:document.activeFrame,transparent:false)
        guard let colors=argb(merged),let rgb=UInt32(document.brush.color.dropFirst(),radix:16) else{throw RenderError.encodingFailed}
        let x=min(colors.width-1,max(0,Int((point.x*Double(colors.width-1)).rounded())))
        let y=min(colors.height-1,max(0,Int((point.y*Double(colors.height-1)).rounded())))
        guard let region=DrawingPixelTools.floodRegion(pixels:colors.pixels,width:colors.width,height:colors.height,seedX:x,seedY:y,color:0xff000000|rgb),
            region.width>0,region.height>0,
            let image=imageFromARGB(region.pixels,width:region.width,height:region.height),let bytes=image.pngData() else{throw RenderError.encodingFailed}
        guard bytes.count<=2*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        return FillRegion(base64:bytes.base64EncodedString(),
            topLeft:DrawingPoint(x:Double(region.left)/Double(colors.width),y:Double(region.top)/Double(colors.height)),
            bottomRight:DrawingPoint(x:Double(region.left+region.width)/Double(colors.width),y:Double(region.top+region.height)/Double(colors.height)))
    }

    /// Connected magic selection is computed from actual merged visible
    /// pixels. The preview is never committed into the artwork.
    static func advancedSelection(document:DrawingDocument,settings:AdvancedSelectionSettings,points:[DrawingPoint])throws->DrawingRasterSelection{
        guard document.isValid,settings.isValid,!points.isEmpty else{throw RenderError.invalidCanvas}
        let w=document.width,h=document.height
        guard DrawingEditRaster.fits(w,h)else{throw RenderError.pixelEditTooLarge}
        if ["rectangle","ellipse","freehand","polygon"].contains(settings.mode){
            guard let result=AdvancedSelection.shape(width:w,height:h,mode:settings.mode,points:points,antiAlias:settings.antiAlias)else{throw RenderError.encodingFailed};return result
        }
        let merged=try raster(document:document,frame:document.activeFrame,transparent:settings.mode=="subject")
        guard let pixels=argb(merged)else{throw RenderError.encodingFailed}
        if settings.mode=="subject"{return try AdvancedSelection.foreground(source:pixels.pixels,width:pixels.width,height:pixels.height,point:points.last!,tolerance:settings.tolerance)}
        guard let result=AdvancedSelection.pixels(source:pixels.pixels,width:pixels.width,height:pixels.height,settings:settings,points:points)else{throw RenderError.encodingFailed};return result
    }
    static func advancedSelectionMaskPNG(_ selection:DrawingRasterSelection,mode:String,existingBase64:String?=nil,existingPolygon:[DrawingPoint]=[])throws->String{
        guard selection.isValid,["replace","add","subtract","intersect"].contains(mode)else{throw RenderError.invalidCanvas}
        let w=selection.width,h=selection.height
        let pixels=try selectionMaskPixels(selection,mode:mode,existingBase64:existingBase64,polygon:existingPolygon)
        guard let image=imageFromARGB(pixels,width:w,height:h),let data=image.pngData(),data.count<=2*1024*1024 else{throw RenderError.encodingFailed}
        return data.base64EncodedString()
    }
    private static func selectionMaskPixels(_ selection:DrawingRasterSelection,mode:String,existingBase64:String?,polygon:[DrawingPoint]=[],invert:Bool=false)throws->[UInt32]{
        var prior:(pixels:[UInt32],width:Int,height:Int)?
        if let raw=existingBase64{
            guard let dims=DrawingEditRaster.dimensions(raw),DrawingEditRaster.fits(dims.width,dims.height),
                  let bytes=Data(base64Encoded:raw),let image=UIImage(data:bytes),let raster=argb(image),
                  raster.width==dims.width,raster.height==dims.height else{throw RenderError.encodingFailed}
            prior=raster
        }
        guard let result=DrawingEditRaster.composeMask(selection:selection,mode:mode,prior:prior?.pixels,priorWidth:prior?.width,priorHeight:prior?.height,polygon:polygon,invert:invert)else{throw RenderError.invalidCanvas}
        return result
    }
    static func magicSelection(document:DrawingDocument,point:DrawingPoint)throws->DrawingRasterSelection {
        guard DrawingEditRaster.fits(document.width,document.height)else{throw RenderError.pixelEditTooLarge}
        let merged=try raster(document:document,frame:document.activeFrame,transparent:false)
        guard let surface=argb(merged) else{throw RenderError.encodingFailed}
        let x=min(surface.width-1,max(0,Int((point.x*Double(surface.width-1)).rounded())))
        let y=min(surface.height-1,max(0,Int((point.y*Double(surface.height-1)).rounded())))
        guard let result=DrawingPixelTools.selectRegion(pixels:surface.pixels,width:surface.width,height:surface.height,seedX:x,seedY:y) else {throw RenderError.encodingFailed}
        return result
    }

    static func selectionMaskPNG(_ selection:DrawingRasterSelection,invert:Bool=false,existingBase64:String?=nil)throws->String {
        let w=selection.width,h=selection.height
        let pixels=try selectionMaskPixels(selection,mode:"intersect",existingBase64:existingBase64,invert:invert)
        guard let image=imageFromARGB(pixels,width:w,height:h),let data=image.pngData() else{throw RenderError.encodingFailed}
        guard data.count<=2*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        return data.base64EncodedString()
    }

    struct RasterLift:Sendable {
        let cutBase64:String
        let imageBase64:String
        let topLeft:DrawingPoint
        let bottomRight:DrawingPoint
    }

    /// Lift the selected pixels of the actual active layer at its original
    /// resolution, before its reversible layer effect. The original editable
    /// objects are kept: a separate cut and movable raster image constitute
    /// one atomic undoable edit. Reject oversized/no-art regions explicitly.
    static func prepareRasterLift(document:DrawingDocument,selection:DrawingRasterSelection)throws->RasterLift {
        let w=document.width,h=document.height,layer=document.activeLayer
        guard document.isValid,selection.isValid else{throw RenderError.invalidCanvas}
        guard DrawingEditRaster.fits(w,h)else{throw RenderError.pixelEditTooLarge}
        guard AdvancedLayerTree.canLiftPixels(layer,frame:document.activeFrame)else{throw RenderError.liftUnavailable}
        let original=renderLayerRaw(layer,size:size(document),pixelScale:1)
        guard let pixels=argb(original),pixels.width==w,pixels.height==h else{throw RenderError.encodingFailed}
        // Materialize real masked visibility once, then use the identical
        // bounded shared pixel-lift kernel as Android (no per-pixel polygon
        // path loop or platform-dependent nearest sampling).
        var visible:[UInt32]?=nil
        if !layer.mask.isEmpty || layer.rasterMaskBase64 != nil {
            let canvasSize=size(document),full=CGRect(origin:.zero,size:canvasSize)
            let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
            var masked=UIGraphicsImageRenderer(size:canvasSize,format:format).image { r in
                if let first=layer.mask.first,layer.mask.count>=3{
                    let path=CGMutablePath();path.move(to:canvasPoint(first,size:canvasSize))
                    for point in layer.mask.dropFirst(){path.addLine(to:canvasPoint(point,size:canvasSize))}
                    path.closeSubpath();r.cgContext.addPath(path);r.cgContext.clip()
                }
                inContext(r.cgContext){original.draw(in:full)}
            }
            if let encoded=layer.rasterMaskBase64 {
                guard let applied=maskedRaster(masked,base64:encoded,size:canvasSize) else{throw RenderError.encodingFailed}
                masked=applied
            }
            guard let colors=argb(masked),colors.width==w,colors.height==h else{throw RenderError.encodingFailed}
            visible=colors.pixels
        }
        guard let lifted=DrawingPixelTools.liftRegion(source:pixels.pixels,width:w,height:h,selection:selection,visible:visible),
              let image=imageFromARGB(lifted.image,width:lifted.width,height:lifted.height),let imageBytes=image.pngData(),
              let mask=imageFromARGB(lifted.cut,width:lifted.width,height:lifted.height),let cutBytes=mask.pngData() else{throw RenderError.encodingFailed}
        guard imageBytes.count<=2*1024*1024,cutBytes.count<=2*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        return RasterLift(cutBase64:cutBytes.base64EncodedString(),imageBase64:imageBytes.base64EncodedString(),
                          topLeft:DrawingPoint(x:Double(lifted.left)/Double(w),y:Double(lifted.top)/Double(h)),
                          bottomRight:DrawingPoint(x:Double(lifted.left+lifted.width)/Double(w),y:Double(lifted.top+lifted.height)/Double(h)))
    }

    static func selectionPreview(_ selection:DrawingRasterSelection)->UIImage? {
        let w=selection.width,h=selection.height
        guard DrawingEditRaster.fits(w,h),selection.pixels.count==w*h else{return nil}
        // Only display coverage is pooled. A narrow one-pixel selected line remains visible;
        // masks, fills and lifts continue to use exact original-resolution alpha.
        let scale=min(1,768/Double(max(w,h))),pw=max(1,Int((Double(w)*scale).rounded())),ph=max(1,Int((Double(h)*scale).rounded()))
        var fill=[UInt32](repeating:0,count:pw*ph)
        for i in selection.pixels.indices where (selection.pixels[i]>>24)>0 {
            let x=i%w,y=i/w
            let edge=x==0 || y==0 || x==w-1 || y==h-1 ||
                (selection.pixels[i-1]>>24)==0 || (selection.pixels[i+1]>>24)==0 ||
                (selection.pixels[i-w]>>24)==0 || (selection.pixels[i+w]>>24)==0
            let alpha:UInt32=(edge ? 210:54)*(selection.pixels[i]>>24)/255,target=(y*ph/h)*pw+x*pw/w
            fill[target]=(max(fill[target]>>24,alpha)<<24)|0x00e8c76a
        }
        return imageFromARGB(fill,width:pw,height:ph)
    }

    private static func layerBlend(_ value: String) -> CGBlendMode {
        switch value.lowercased() {
        case "multiply": return .multiply
        case "screen": return .screen
        case "overlay": return .overlay
        case "darken": return .darken
        case "lighten": return .lighten
        default: return .normal
        }
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        value.isFinite ? min(max(value, low), high) : low
    }

    private static func rgb(_ hex: String, effect: String = "none") -> UIColor {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let number = UInt32(raw, radix: 16) ?? 0x181B19
        var r = Double((number >> 16) & 255) / 255
        var g = Double((number >> 8) & 255) / 255
        var b = Double(number & 255) / 255
        switch effect {
        case "grayscale":
            let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
            r = l; g = l; b = l
        case "sepia":
            let nr = 0.393*r + 0.769*g + 0.189*b
            let ng = 0.349*r + 0.686*g + 0.168*b
            let nb = 0.272*r + 0.534*g + 0.131*b
            r = min(1,nr); g = min(1,ng); b = min(1,nb)
        case "brightness":
            r = min(1,r+0.15); g = min(1,g+0.15); b = min(1,b+0.15)
        default: break
        }
        return UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
    }

    private static func inContext(_ ctx: CGContext, _ body: () -> Void) {
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        body()
    }

    // Repeating deterministic fine fibre; a paper material, not a fake drawing.
    private static let paperTile: UIImage = {
        let side = 96
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: CGFloat(side), height: CGFloat(side)), format: format).image { renderer in
            let c = renderer.cgContext
            var seed: UInt64 = 0x315A3C79
            func random() -> Double {
                seed = seed &* 6364136223846793005 &+ 1
                return Double((seed >> 33) & 0xffff) / 65535
            }
            for _ in 0..<3300 {
                let x = CGFloat(random()) * CGFloat(side), y = CGFloat(random()) * CGFloat(side)
                let bright = random() > 0.52
                c.setStrokeColor((bright ? UIColor.white : UIColor.black).withAlphaComponent(0.022 + CGFloat(random()) * 0.025).cgColor)
                c.setLineWidth(0.5 + CGFloat(random()) * 0.4)
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x+0.8, y: y-0.5))
                c.strokePath()
            }
        }
    }()

    private static let referencePaper = UIImage(named:"drawing_canvas_paper")
    private static let materialCache:NSCache<NSString,UIImage>={
        let cache=NSCache<NSString,UIImage>();cache.totalCostLimit=1024*1024;return cache
    }()
    static func advancedPaperTile(surfaceId:String,backgroundHex:String)->UIImage?{
        let key="\(surfaceId)|\(backgroundHex)" as NSString
        if let cached=materialCache.object(forKey:key){return cached}
        guard let pixels=AdvancedPaperTexture.tileArgb(surfaceId:surfaceId,backgroundHex:backgroundHex),
              let image=imageFromARGB(pixels,width:128,height:128)else{return nil}
        materialCache.setObject(image,forKey:key,cost:128*128*4);return image
    }
    private static func paperMaterial(_ document:DrawingDocument)->UIImage {
        if let id=document.advancedPaperSurface,let image=advancedPaperTile(surfaceId:id,backgroundHex:document.background){return image}
        // This asset is cropped only from the supplied blank-paper surface.
        // Never apply its dark colour to a user's chosen custom paper.
        if document.background.uppercased()=="#181B19",let referencePaper=referencePaper{return referencePaper}
        return paperTile
    }
    private static func paper(_ ctx: CGContext, document: DrawingDocument, bounds: CGRect) {
        ctx.setFillColor(rgb(document.background).cgColor); ctx.fill(bounds)
        guard document.paperTexture else { return }
        let tile=paperMaterial(document),tw=max(1,tile.size.width),th=max(1,tile.size.height)
        // Tile origin stays fixed in document coordinates while zooming/panning.
        let x=floor(bounds.minX/tw)*tw,y=floor(bounds.minY/th)*th
        let tiled=CGRect(x:x,y:y,width:ceil((bounds.maxX-x)/tw)*tw,height:ceil((bounds.maxY-y)/th)*th)
        ctx.saveGState();ctx.clip(to:bounds);inContext(ctx){tile.drawAsPattern(in:tiled)};ctx.restoreGState()
    }

    private static let checkerTile:UIImage={
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        return UIGraphicsImageRenderer(size:CGSize(width:64,height:64),format:format).image{r in
            UIColor(white:0.76,alpha:1).setFill();r.fill(CGRect(x:0,y:0,width:64,height:64))
            UIColor(white:0.92,alpha:1).setFill();r.fill(CGRect(x:0,y:0,width:32,height:32));r.fill(CGRect(x:32,y:32,width:32,height:32))
        }
    }()

    static func workspacePaper(_ ctx:CGContext,document:DrawingDocument,viewport:CGRect,documentBounds:CGRect) {
        if document.transparentPaper==true {
            // Checkerboard is a presentation aid, never exported.
            paper(ctx,document:document,bounds:viewport)
            ctx.saveGState();ctx.clip(to:documentBounds)
            inContext(ctx){checkerTile.drawAsPattern(in:documentBounds)}
            ctx.restoreGState()
        }else{paper(ctx,document:document,bounds:viewport)}
        if !documentBounds.contains(viewport) {
            // Preserve material continuity without representing the non-drawable
            // margins as artwork. Document touch hit testing remains exact.
            ctx.saveGState()
            let outside=CGMutablePath();outside.addRect(viewport);outside.addRect(documentBounds)
            ctx.addPath(outside);ctx.clip(using:.evenOdd)
            let dark=document.background.uppercased()=="#181B19"
            ctx.setFillColor((dark ? UIColor.black : UIColor.white).withAlphaComponent(dark ? 0.09:0.15).cgColor)
            ctx.fill(viewport);ctx.restoreGState()
            ctx.saveGState()
            ctx.setStrokeColor((dark ? UIColor.white:UIColor.black).withAlphaComponent(0.16).cgColor)
            ctx.setLineWidth(max(0.7,documentBounds.width/1150));ctx.stroke(documentBounds)
            ctx.restoreGState()
        }
    }

    static func canvasPoint(_ p: DrawingPoint, size: CGSize) -> CGPoint {
        CGPoint(x: CGFloat(p.x) * size.width, y: CGFloat(p.y) * size.height)
    }

    private static func objectRect(_ object: DrawingObject, size: CGSize) -> CGRect {
        let pts = object.points.map { canvasPoint($0, size: size) }
        guard let first = pts.first else { return .zero }
        if pts.count == 1 {
            return CGRect(x:first.x, y:first.y, width:CGFloat(max(1,object.size)), height:CGFloat(max(1,object.size)))
        }
        let last = pts[pts.count - 1]
        return CGRect(x: min(first.x,last.x), y: min(first.y,last.y),
                      width: max(1,abs(first.x-last.x)), height: max(1,abs(first.y-last.y)))
    }

    private static func shapePath(_ shape: String, pts: [CGPoint], bounds r: CGRect) -> CGPath {
        let path = CGMutablePath()
        let middle = CGPoint(x:r.midX,y:r.midY)
        switch shape {
        case "canvas": path.addRect(r)
        case "ellipse", "circle": path.addEllipse(in:r)
        case "line", "arrow":
            guard let first = pts.first, let last = pts.last else { return path }
            path.move(to:first); path.addLine(to:last)
            if shape == "arrow" {
                let angle = atan2(last.y-first.y,last.x-first.x)
                let length = min(40,max(10,hypot(last.x-first.x,last.y-first.y)*0.18))
                for delta in [CGFloat.pi/6, -CGFloat.pi/6] {
                    let tip = CGPoint(x:last.x-length*cos(angle+delta), y:last.y-length*sin(angle+delta))
                    path.move(to:last); path.addLine(to:tip)
                }
            }
        case "triangle", "polygon":
            let n = shape == "triangle" ? 3 : 6
            for i in 0..<n {
                let angle = -CGFloat.pi/2 + 2*CGFloat.pi*CGFloat(i)/CGFloat(n)
                let p = CGPoint(x:middle.x + r.width/2*cos(angle), y:middle.y + r.height/2*sin(angle))
                if i == 0 { path.move(to:p) } else { path.addLine(to:p) }
            }
            path.closeSubpath()
        default: path.addRect(r)
        }
        return path
    }

    static func advancedVectorPath(_ region:GeometryRegion,size s:CGSize,closedOnly:Bool=false)->CGPath{
        let path=CGMutablePath()
        func pt(_ p:GeometryPoint)->CGPoint{CGPoint(x:p.x*Double(s.width),y:p.y*Double(s.height))}
        for contour in region.contours where !closedOnly || contour.closed{
            let nodes=contour.nodes;guard let first=nodes.first else{continue};path.move(to:pt(first.point))
            let count=contour.closed ? nodes.count:nodes.count-1
            for i in 0..<count{let a=nodes[i],b=nodes[(i+1)%nodes.count]
                if a.outgoing==nil && b.incoming==nil{path.addLine(to:pt(b.point))}else{path.addCurve(to:pt(b.point),control1:pt(a.outgoing ?? a.point),control2:pt(b.incoming ?? b.point))}
            };if contour.closed{path.closeSubpath()}
        };return path
    }
    private static func advancedVectorMark(_ o:DrawingObject,context ctx:CGContext,size s:CGSize){
        guard let r=o.vectorRegion,let style=o.advancedVectorStyle else{return}
        if let color=style.fillColor,style.fillOpacity>0,r.contours.contains(where:{$0.closed}){
            ctx.setAlpha(CGFloat(o.opacity*style.opacity*style.fillOpacity));ctx.setFillColor(rgb(color,effect:o.effect).cgColor);ctx.addPath(advancedVectorPath(r,size:s,closedOnly:true));ctx.drawPath(using:style.fillRule=="nonzero" ? .fill:.eoFill)
        }
        if let color=style.strokeColor,style.strokeOpacity>0,style.strokeWidth>0{
            ctx.setAlpha(CGFloat(o.opacity*style.opacity*style.strokeOpacity));ctx.setStrokeColor(rgb(color,effect:o.effect).cgColor);ctx.setLineWidth(CGFloat(style.strokeWidth))
            ctx.setLineCap(style.lineCap=="butt" ? .butt:style.lineCap=="square" ? .square:.round);ctx.setLineJoin(style.lineJoin=="miter" ? .miter:style.lineJoin=="bevel" ? .bevel:.round)
            if !style.dash.isEmpty{ctx.setLineDash(phase:0,lengths:style.dash.map{CGFloat($0)})}
            ctx.addPath(advancedVectorPath(r,size:s));ctx.strokePath()
        }
    }
    static func advancedUIFont(family:String,weight:Int,italic:Bool,size:CGFloat)->UIFont?{AdvancedTextRenderer.uiFont(family:family,weight:weight,italic:italic,size:size)}
    private static func draw(_ object: DrawingObject, context ctx: CGContext, size s: CGSize) {
        guard object.objectVisible != false else{return}

        let pts = object.points.map { canvasPoint($0,size:s) }
        let opacity = CGFloat(clamp(object.opacity,0,1))
        let color = rgb(object.color,effect:object.effect)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if let a=object.advancedAffine{ctx.concatenate(CGAffineTransform(a:CGFloat(a.a),b:CGFloat(a.b)*s.height/s.width,c:CGFloat(a.c)*s.width/s.height,d:CGFloat(a.d),tx:CGFloat(a.tx)*s.width,ty:CGFloat(a.ty)*s.height))}
        if object.vectorRegion != nil{advancedVectorMark(object,context:ctx,size:s);return}
        if object.advancedText != nil{AdvancedTextRenderer.draw(object,context:ctx,size:s);return}
        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.setLineWidth(CGFloat(max(0.5,object.size)))
        ctx.setStrokeColor(color.cgColor); ctx.setFillColor(color.cgColor)

        switch object.kind {
        case "shape", "fill":
            let rect = object.shape == "canvas" ? CGRect(origin:.zero,size:s) : objectRect(object,size:s)
            guard rect.width > 0, rect.height > 0 else { return }
            let path = shapePath(object.shape,pts:pts,bounds:rect)
            transformed(ctx,object:object,rect:rect)
            ctx.setAlpha(opacity); ctx.addPath(path)
            if object.kind == "fill" { ctx.fillPath() } else { ctx.strokePath() }
        case "gradient":
            guard let start = pts.first, let finish = pts.last, start != finish,
                  let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                     colors: [color.cgColor,rgb(object.secondaryColor,effect:object.effect).cgColor] as CFArray,
                     locations: [0,1]) else { return }
            ctx.setAlpha(opacity)
            ctx.drawLinearGradient(gradient,start:start,end:finish,
                                   options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        case "text":
            guard let anchor = pts.first, !object.text.isEmpty else { return }
            let fontSize = CGFloat(max(1,object.size))
            let font: UIFont
            switch object.fontStyle {
            case "serif", "curve": font = UIFont(name:"Georgia",size:fontSize) ?? UIFont.systemFont(ofSize:fontSize)
            case "bold": font = UIFont.boldSystemFont(ofSize:fontSize)
            case "italic": font = UIFont.italicSystemFont(ofSize:fontSize)
            case "mono": font = UIFont.monospacedSystemFont(ofSize:fontSize,weight:.regular)
            default: font = UIFont.systemFont(ofSize:fontSize)
            }
            let rect: CGRect
            if pts.count > 1 { rect = objectRect(object,size:s) }
            else { rect = CGRect(x:anchor.x,y:anchor.y,width:max(1,s.width-anchor.x),height:max(fontSize*1.4,s.height-anchor.y)) }
            let pivot=pts.count>1 ? rect:CGRect(origin:anchor,size:.zero)
            transformed(ctx, object:object, rect:pivot)
            ctx.setAlpha(opacity)
            inContext(ctx) {
                let attributes:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:color]
                if object.shape=="diagram-note" {
                    // A note is a durable text-backed diagram card, not the
                    // same free text mark as an ordinary Text tool.
                    let pad=max(4,fontSize*0.36),available=max(2,rect.width)
                    let maxWidth=min(available,max(fontSize*9,s.width*0.34))
                    let measured=(object.text as NSString).boundingRect(with:CGSize(width:max(1,maxWidth-2*pad),height:CGFloat.greatestFiniteMagnitude),
                        options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attributes,context:nil)
                    let box=CGRect(x:anchor.x,y:anchor.y,width:min(available,max(fontSize*3,ceil(measured.width)+2*pad)),
                                   height:min(max(1,s.height-anchor.y),max(fontSize*1.4,ceil(measured.height)+2*pad)))
                    let card=UIBezierPath(roundedRect:box,cornerRadius:min(pad,box.height/3))
                    rgb(object.secondaryColor).setFill();card.fill()
                    color.withAlphaComponent(0.55).setStroke();card.lineWidth=max(1,fontSize*0.035);card.stroke()
                    (object.text as NSString).draw(with:box.insetBy(dx:pad,dy:pad),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attributes,context:nil)
                } else if object.fontStyle=="curve" {
                    // Editable text follows a real upward arc, with each
                    // glyph tangentially oriented along its measured advance.
                    let glyphs=object.text.prefix(240).map{String($0) as NSString}
                    let widths=glyphs.map{$0.size(withAttributes:attributes).width}
                    let total=widths.reduce(0,+),radius=max(fontSize*2,total/CGFloat.pi)
                    var advance:CGFloat=0
                    for (index,glyph) in glyphs.enumerated() {
                        let half=widths[index]/2
                        let angle=(advance+half-total/2)/radius
                        ctx.saveGState()
                        ctx.translateBy(x:anchor.x+total/2+sin(angle)*radius,y:anchor.y+radius*(1-cos(angle)))
                        ctx.rotate(by:angle)
                        glyph.draw(at:CGPoint(x:-half,y:0),withAttributes:attributes)
                        ctx.restoreGState();advance+=widths[index]
                    }
                } else {
                    (object.text as NSString).draw(in:rect,withAttributes:attributes)
                }
            }
        case "image":
            guard let raw = object.imageBase64,
                  let image = imageFor(raw:raw,id:object.id,effect:object.shape=="region-cut" ? "none":object.effect) else { return }
            let rect = objectRect(object,size:s)
            transformed(ctx,object:object,rect:rect)
            ctx.setAlpha(opacity)
            if object.shape=="region-cut" {
                // Ordered alpha subtraction is a real cut from this isolated
                // layer, not a pasted paper-coloured image.
                inContext(ctx) { image.draw(in:rect,blendMode:.destinationOut,alpha:1) }
            }else if object.shape=="region-lift",object.liftOrigin==object.points,object.rotation==0,object.scaleX==1,object.scaleY==1,object.skewX==0,object.skewY==0,object.opacity==1,object.effect=="none"{
                // Complementary feather alpha restores actual initial ink;
                // moved pixels return to normal source-over compositing.
                inContext(ctx){image.draw(in:rect,blendMode:.plusLighter,alpha:1)}
            }else{inContext(ctx) { image.draw(in:rect) }}
        case "stamp":
            if let first=pts.first {
                let stampBounds=pts.dropFirst().reduce(CGRect(origin:first,size:.zero)){r,p in r.union(CGRect(origin:p,size:.zero))}
                transformed(ctx,object:object,rect:stampBounds)
            }
            for point in pts {
                ctx.saveGState()
                ctx.translateBy(x:point.x,y:point.y)
                let extent = CGFloat(max(1,object.size))
                ctx.scaleBy(x:extent,y:extent)
                ctx.setAlpha(opacity)
                stamp(ctx,shape:object.shape,color:color)
                ctx.restoreGState()
            }
        case "path" where object.shape=="svg-fill" || object.shape.hasPrefix("svg-stroke"):
            guard let first=pts.first else{return}
            if object.shape.hasPrefix("svg-stroke-"){
                let parts=object.shape.split(separator:"-").map(String.init)
                if parts.count==4 {
                    ctx.setLineCap(parts[2]=="butt" ? .butt:(parts[2]=="square" ? .square:.round))
                    ctx.setLineJoin(parts[3]=="miter" ? .miter:(parts[3]=="bevel" ? .bevel:.round))
                }
            }
            let path=CGMutablePath();path.move(to:first)
            for point in pts.dropFirst(){path.addLine(to:point)}
            ctx.setAlpha(opacity);ctx.addPath(path)
            if object.shape=="svg-fill"{ctx.closePath();ctx.fillPath()}
            else{ctx.strokePath()}
        case "stroke","path","erase","blend":
            if object.kind=="stroke",object.advancedBrush != nil{advancedStroke(ctx,object:object,size:s,color:color,opacity:opacity)}
            else{marks(ctx,object:object,pts:pts,color:color,opacity:opacity)}
        default: break
        }
    }

    private static func transformed(_ ctx: CGContext, object: DrawingObject, rect: CGRect) {
        ctx.translateBy(x:rect.midX,y:rect.midY)
        ctx.rotate(by:CGFloat(object.rotation) * .pi / 180)
        ctx.scaleBy(x:CGFloat(object.scaleX),y:CGFloat(object.scaleY))
        ctx.concatenate(CGAffineTransform(a:1,b:CGFloat(object.skewY),c:CGFloat(object.skewX),d:1,tx:0,ty:0))
        ctx.translateBy(x:-rect.midX,y:-rect.midY)
    }

    private static let imageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString,UIImage>(); cache.totalCostLimit = 32*1024*1024
        return cache
    }()
    private static let imageContext = CIContext(options:[.cacheIntermediates:false])
    private static func imageFor(raw:String,id:String,effect:String) -> UIImage? {
        let key = "\(id):\(raw.hashValue):\(effect)" as NSString
        if let cached = imageCache.object(forKey:key) { return cached }
        guard let bytes = Data(base64Encoded:raw), let source = UIImage(data:bytes) else { return nil }
        let name: String?
        switch effect {
        case "grayscale": name = "CIPhotoEffectMono"
        case "sepia": name = "CISepiaTone"
        case "brightness": name = "CIColorControls"
        default: name = nil
        }
        var selected = source
        if let name = name, let image = CIImage(image:source), let filter=CIFilter(name:name) {
            filter.setValue(image,forKey:kCIInputImageKey)
            if effect == "sepia" { filter.setValue(0.9,forKey:kCIInputIntensityKey) }
            if effect == "brightness" { filter.setValue(0.15,forKey:kCIInputBrightnessKey) }
            if let output = filter.outputImage, let result=imageContext.createCGImage(output,from:image.extent) { selected=UIImage(cgImage:result) }
        }
        let cost = selected.cgImage.map { $0.bytesPerRow * $0.height } ?? bytes.count
        imageCache.setObject(selected,forKey:key,cost:cost)
        return selected
    }

    private static func stamp(_ ctx:CGContext,shape:String,color:UIColor) {
        ctx.setFillColor(color.cgColor)
        switch shape {
        case "leaf":
            let p=CGMutablePath(); p.move(to:CGPoint(x:-0.43,y:0.30))
            p.addQuadCurve(to:CGPoint(x:0.46,y:-0.37),control:CGPoint(x:-0.35,y:-0.46))
            p.addQuadCurve(to:CGPoint(x:-0.43,y:0.30),control:CGPoint(x:0.48,y:0.35))
            p.closeSubpath(); ctx.addPath(p); ctx.fillPath()
            ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.4).cgColor); ctx.setLineWidth(0.035)
            ctx.move(to:CGPoint(x:-0.44,y:0.35)); ctx.addLine(to:CGPoint(x:0.31,y:-0.24)); ctx.strokePath()
        case "flower":
            for i in 0..<5 {
                ctx.saveGState(); ctx.rotate(by:CGFloat(i) * 2 * CGFloat.pi / 5)
                ctx.fillEllipse(in:CGRect(x:-0.16,y:-0.45,width:0.32,height:0.45)); ctx.restoreGState()
            }
            ctx.setFillColor(color.withAlphaComponent(0.9).cgColor); ctx.fillEllipse(in:CGRect(x:-0.13,y:-0.13,width:0.26,height:0.26))
        case "star":
            let p=CGMutablePath()
            for i in 0..<10 {
                let radius:CGFloat=i%2==0 ? 0.49:0.20, angle = CGFloat(i)*CGFloat.pi/5-CGFloat.pi/2
                let v=CGPoint(x:radius*cos(angle),y:radius*sin(angle))
                if i==0 {p.move(to:v)}else{p.addLine(to:v)}
            }
            p.closeSubpath();ctx.addPath(p);ctx.fillPath()
        case "sticker":
            let path=CGMutablePath();path.move(to:CGPoint(x:0,y:0.43))
            path.addCurve(to:CGPoint(x:0,y:-0.12),control1:CGPoint(x:-0.77,y:-0.16),control2:CGPoint(x:-0.27,y:-0.62))
            path.addCurve(to:CGPoint(x:0,y:0.43),control1:CGPoint(x:0.27,y:-0.62),control2:CGPoint(x:0.77,y:-0.16))
            path.closeSubpath();ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.92).cgColor);ctx.setLineWidth(0.14)
            ctx.addPath(path);ctx.strokePath();ctx.addPath(path);ctx.fillPath()
        case "pattern":
            for ix in -1...1 {for iy in -1...1 {
                let x=CGFloat(ix)*0.28,y=CGFloat(iy)*0.28,r:CGFloat=0.11
                let p=CGMutablePath();p.move(to:CGPoint(x:x,y:y-r));p.addLine(to:CGPoint(x:x+r,y:y))
                p.addLine(to:CGPoint(x:x,y:y+r));p.addLine(to:CGPoint(x:x-r,y:y));p.closeSubpath();ctx.addPath(p);ctx.fillPath()
            }}
        case "dots":
            for ix in -1...1 { for iy in -1...1 {
                let x=CGFloat(ix)*0.29; let y=CGFloat(iy)*0.29
                ctx.fillEllipse(in:CGRect(x:x-0.07,y:y-0.07,width:0.14,height:0.14))
            }}
        default: ctx.fillEllipse(in:CGRect(x:-0.25,y:-0.25,width:0.5,height:0.5))
        }
    }

    private static func vectorPath(_ points:[CGPoint],curved:Bool)->CGPath {
        let path=CGMutablePath()
        guard let first=points.first else{return path};path.move(to:first)
        if curved && points.count>=3 {
            for index in 1..<(points.count-1) {
                let current=points[index],next=points[index+1]
                let midpoint=CGPoint(x:(current.x+next.x)/2,y:(current.y+next.y)/2)
                path.addQuadCurve(to:midpoint,control:current)
            }
            if let last=points.last{path.addQuadCurve(to:last,control:points[points.count-2])}
        }else{for point in points.dropFirst(){path.addLine(to:point)}}
        return path
    }

    private static func profiledStroke(_ ctx:CGContext,object:DrawingObject,pts:[CGPoint],color:UIColor,opacity:CGFloat) {
        guard let first=pts.first else{return}
        let profile=DrawingBrushProfiles.profile(object.toolId)
        let base=CGFloat(object.size)
        let style=profile.style
        func width(_ p:DrawingPoint)->CGFloat {
            let pressure=clamp(p.pressure,0,1),tilt=clamp(p.tilt,0,1)
            let width=Double(base)*profile.width*(profile.minPressure+(1-profile.minPressure)*pow(pressure,profile.pressureExponent))*(1+tilt*profile.tiltWidth)
            return CGFloat(max(0.5,width))
        }
        func blendPoint(_ a:DrawingPoint,_ b:DrawingPoint,_ t:CGFloat)->DrawingPoint {
            let q=Double(t)
            return DrawingPoint(x:a.x+(b.x-a.x)*q,y:a.y+(b.y-a.y)*q,
                   pressure:a.pressure+(b.pressure-a.pressure)*q,tilt:a.tilt+(b.tilt-a.tilt)*q)
        }
        var seed:UInt64=(object.sourceStrokeId ?? object.id).utf8.reduce(1469598103934665603){($0^UInt64($1)) &* 1099511628211}
        func random()->CGFloat{seed=seed &* 6364136223846793005 &+ 1;return CGFloat((seed>>33)&0xffff)/65535}
        let textured=["grain","hatch","thread","bristle"].contains(style)
        let soft=["wash","matte"].contains(style)
        ctx.setFillColor(color.cgColor);ctx.setStrokeColor(color.cgColor);ctx.setLineCap(.round);ctx.setLineJoin(.round)
        func dab(_ p:CGPoint,_ state:DrawingPoint,_ direction:CGFloat,_ progress:CGFloat) {
            let w=width(state),density=opacity*CGFloat(profile.alpha)
            if textured {
                let count=max(1,profile.grainCount)
                for i in 0..<count {
                    let angle=random()*2*CGFloat.pi,r=sqrt(random())*w/2
                    let x=p.x+cos(angle)*r,y=p.y+sin(angle)*r
                    let grain=max(0.5,w*CGFloat(profile.grainSize)*(0.4+random()*1.3))
                    ctx.setAlpha(density*(0.18+random()*0.62)*CGFloat(0.35+0.65*state.pressure))
                    if style=="grain" {
                        ctx.fillEllipse(in:CGRect(x:x-grain/2,y:y-grain/2,width:grain,height:grain))
                    } else {
                        let angle:CGFloat
                        if style=="hatch"{angle=i%2==0 ? CGFloat.pi/4:-CGFloat.pi/4}
                        else if style=="thread"{angle=i%2==0 ? 0:CGFloat.pi/2}
                        else {angle=direction+CGFloat(random()*0.25-0.125)}
                        ctx.setLineWidth(max(0.5,grain*0.55))
                        ctx.move(to:CGPoint(x:x,y:y))
                        ctx.addLine(to:CGPoint(x:x+cos(angle)*grain*(style=="bristle" ? 4:2.5),y:y+sin(angle)*grain*(style=="bristle" ? 4:2.5)))
                        ctx.strokePath()
                    }
                }
            }else if soft {
                for layer in 0..<5 {
                    let d=w*(1-CGFloat(layer)*0.145)
                    ctx.setAlpha(density*(style=="wash" ? 0.08+CGFloat(layer)*0.10:0.20+CGFloat(layer)*0.12))
                    ctx.fillEllipse(in:CGRect(x:p.x-d/2,y:p.y-d/2,width:d,height:d))
                }
            }else{
                var d=w
                if style=="taper"{d*=0.35+0.65*sin(progress*CGFloat.pi)}
                ctx.setAlpha(density)
                if style=="nib"{
                    ctx.saveGState();ctx.translateBy(x:p.x,y:p.y);ctx.rotate(by:CGFloat.pi/4)
                    ctx.fill(CGRect(x:-d/2,y:-max(0.65,d*0.14),width:d,height:max(1.2,d*0.28)));ctx.restoreGState()
                }else{
                    ctx.fillEllipse(in:CGRect(x:p.x-d/2,y:p.y-d/2,width:d,height:d))
                }
            }
        }
        if pts.count==1 {dab(first,object.points[0],0,0.5);return}
        let distances=zip(pts,pts.dropFirst()).map{pair in hypot(pair.1.x-pair.0.x,pair.1.y-pair.0.y)}
        let length=distances.reduce(0,+)
        // Continuous strokes use the same pressure profile and sample spacing on
        // both platforms rather than depending on UI touch event frequency.
        let maxDabs:CGFloat=textured ? 8000:14000
        let step=max(0.75,base*(textured ? 0.16:(soft ? 0.11:0.13)),length/maxDabs)
        var distance:CGFloat=0
        dab(first,object.points[0],atan2(pts[1].y-first.y,pts[1].x-first.x),0)
        var remaining=step
        for i in 1..<pts.count {
            let a=pts[i-1],b=pts[i],segment=distances[i-1]
            guard segment>0.008 else{continue}
            let direction=atan2(b.y-a.y,b.x-a.x)
            while remaining<=segment {
                let t=remaining/segment,progress=(distance+remaining)/max(1,length)
                dab(CGPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t),blendPoint(object.points[i-1],object.points[i],t),direction,progress)
                remaining+=step
            }
            distance+=segment;remaining-=segment
        }
        if let last=pts.last,let point=object.points.last {
            dab(last,point,atan2(last.y-pts[pts.count-2].y,last.x-pts[pts.count-2].x),1)
        }
    }

    private static let advancedTipCache:NSCache<NSString,UIImage>={
        let c=NSCache<NSString,UIImage>();c.totalCostLimit=3*1024*1024;c.countLimit=90;return c
    }()
    private static func advancedTip(_ settings:AdvancedBrushSettings,variant:Int,color:UIColor)->UIImage?{
        var red:CGFloat=0,green:CGFloat=0,blue:CGFloat=0,alpha:CGFloat=0
        guard color.getRed(&red,green:&green,blue:&blue,alpha:&alpha)else{return nil}
        let r=UInt32((clamp(Double(red),0,1)*255).rounded()),g=UInt32((clamp(Double(green),0,1)*255).rounded()),b=UInt32((clamp(Double(blue),0,1)*255).rounded())
        let rgb=(r<<16)|(g<<8)|b
        let key=[settings.shape,String(settings.hardness),String(settings.flipX),String(settings.flipY),String(settings.textureEnabled),
                 settings.textureKind,String(settings.textureScale),settings.textureBlend,String(settings.grainStrength),String(variant),String(rgb),settings.tipSource?.cacheToken ?? "",settings.textureSource?.cacheToken ?? ""].joined(separator:"|") as NSString
        if let cached=advancedTipCache.object(forKey:key){return cached}
        let mask=AdvancedBrushRaster.tipMask(settings:settings,variant:variant),side=AdvancedBrushRaster.tipSide
        guard mask.count==side*side else{return nil}
        let pixels=mask.map{(UInt32($0)<<24)|rgb}
        guard let image=imageFromARGB(pixels,width:side,height:side)else{return nil}
        advancedTipCache.setObject(image,forKey:key,cost:side*side*4);return image
    }
    /// Actual opaque/transparent tip dabs. Texture and stroke geometry are
    /// generated by the same pure kernel as Android; group alpha is applied
    /// once at the stroke level rather than accumulating pen opacity.
    private static func advancedStroke(_ ctx:CGContext,object:DrawingObject,size:CGSize,color:UIColor,opacity:CGFloat){
        guard let settings=object.advancedBrush,opacity>0 else{return}
        let dabs=AdvancedBrushRaster.dabs(points:object.points,paperWidth:Double(size.width),paperHeight:Double(size.height),
            size:object.size,settings:settings,strokeId:object.sourceStrokeId ?? object.id)
        guard !dabs.isEmpty else{return}
        var tips:[Int:UIImage]=[:]
        ctx.saveGState()
        let grouped=opacity<0.99999
        if grouped{ctx.setAlpha(opacity);ctx.beginTransparencyLayer(auxiliaryInfo:nil)}
        for dab in dabs where dab.alpha>0{
            let tip:UIImage
            if let saved=tips[dab.variant]{tip=saved}
            else{guard let image=advancedTip(settings,variant:dab.variant,color:color)else{continue};tips[dab.variant]=image;tip=image}
            let rx=CGFloat(dab.diameter*0.5),ry=rx*CGFloat(dab.roundness)
            guard rx>0,ry>0 else{continue}
            ctx.saveGState();ctx.translateBy(x:CGFloat(dab.x),y:CGFloat(dab.y));ctx.rotate(by:CGFloat(dab.angle)*CGFloat.pi/180)
            ctx.setAlpha(CGFloat(dab.alpha));inContext(ctx){tip.draw(in:CGRect(x:-rx,y:-ry,width:2*rx,height:2*ry))}
            ctx.restoreGState()
        }
        if grouped{ctx.endTransparencyLayer()}
        ctx.restoreGState()
    }
    /// Real disposable sample rendered by the same stroke compositor.
    static func advancedBrushPreview(profile:AdvancedBrushProfile,width:Int,height:Int,mode:String="stroke",color:String="#E9DFC6")->UIImage?{
        guard profile.isValid,(24...1024).contains(width),(16...768).contains(height),color.count==7,color.first=="#",
              UInt32(color.dropFirst(),radix:16) != nil else{return nil}
        let s=CGSize(width:CGFloat(width),height:CGFloat(height));let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
        return UIGraphicsImageRenderer(size:s,format:format).image{renderer in
            for (index,sample) in AdvancedBrushRaster.previewSamples(mode:mode).enumerated(){
                let cap=mode=="library" ? Double(height)*0.19:(mode=="tip" ? Double(min(width,height))*0.72:Double(height)*0.62)
                let factor=mode=="library" ? 1.35:1.0
                let diameter=clamp(min(profile.settings.size*factor,cap)*sample.sizeMultiplier,0.5,512)
                let mark=DrawingObject(id:profile.id+"-sample-"+String(index),kind:"stroke",toolId:profile.baseToolId,points:sample.points,
                    color:color,size:diameter,opacity:profile.settings.opacity,smoothing:profile.settings.smoothing,shape:"advanced-brush-v1",advancedBrush:profile.settings)
                draw(mark,context:renderer.cgContext,size:s)
            }
        }
    }
    private static func marks(_ ctx:CGContext,object:DrawingObject,pts:[CGPoint],color:UIColor,opacity:CGFloat) {
        guard let start=pts.first else { return }
        // Previously saved drawings retain their old stroke implementation.
        // Only new brush-v2 marks use the shared calibrated brush profile.
        if object.kind=="stroke",object.shape=="brush-v2" {
            profiledStroke(ctx,object:object,pts:pts,color:color,opacity:opacity);return
        }
        let tool=object.toolId
        let base=CGFloat(max(0.5,object.size))
        let eraser=object.kind=="erase"
        let blended=object.kind=="blend"
        let textured=tool.hasPrefix("texture.") || tool=="pencil.charcoal" || tool=="pencil.sketch" || tool=="paint.oil"
        let soft=tool=="erase.soft" || blended || tool=="paint.watercolour" || tool=="paint.gouache"
        let opacityFactor:CGFloat
        switch tool {
        case "paint.watercolour":opacityFactor=0.55
        case "paint.gouache":opacityFactor=0.92
        case "pencil.graphite","pencil.sketch","pencil.mechanical","pencil.charcoal":opacityFactor=0.86
        default:opacityFactor=blended ? 0.32:1
        }
        if eraser { ctx.setBlendMode(.destinationOut) }

        func width(_ index:Int) -> CGFloat {
            let point=object.points[min(index,object.points.count-1)]
            let pressure=CGFloat(clamp(point.pressure,0.05,1))
            let tilt=CGFloat(clamp(point.tilt,0,1))
            let nib:CGFloat
            if tool=="pencil.mechanical" || tool=="ink.fine" { nib=0.65 }
            else if tool=="ink.calligraphy" {
                let before=pts[max(0,index-1)], after=pts[min(pts.count-1,index+1)]
                let angle=atan2(after.y-before.y,after.x-before.x)
                nib=0.30+0.87*abs(sin(angle-CGFloat.pi/4))+0.30*tilt
            }
            else if tool=="ink.brush" {
                let progress=CGFloat(index)/CGFloat(max(1,pts.count-1))
                nib=0.50+0.65*sin(progress*CGFloat.pi)
            }
            else if tool=="ink.dip" {nib=0.72+0.55*pressure}
            else if tool=="pencil.graphite" || tool=="pencil.charcoal" { nib=0.75+0.5*tilt }
            else { nib=1 }
            return max(0.5,base*nib*(0.22+0.78*pressure))
        }
        var seed: UInt64 = (object.sourceStrokeId ?? object.id).utf8.reduce(1469598103934665603) { ($0 ^ UInt64($1)) &* 1099511628211 }
        func random() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1; return CGFloat((seed>>33)&0xffff)/65535 }
        func dab(_ p:CGPoint,_ w:CGFloat) {
            if soft {
                // Layer-isolated graduated coverage also produces a genuine
                // soft eraser rather than painting the paper colour.
                for ring in 0..<5 {
                    let fraction=1-CGFloat(ring)*0.14
                    ctx.setFillColor(color.cgColor)
                    let density:CGFloat=tool=="paint.gouache" ? 0.20+CGFloat(ring)*0.09:0.07+CGFloat(ring)*0.025
                    ctx.setAlpha(opacity*opacityFactor*density)
                    let d=w*fraction;ctx.fillEllipse(in:CGRect(x:p.x-d/2,y:p.y-d/2,width:d,height:d))
                }
            } else if textured {
                let dots=tool=="texture.fabric" || tool=="texture.canvas" ? 8:(tool=="pencil.charcoal" ? 18:12)
                for index in 0..<dots {
                    let angle=random()*2*CGFloat.pi, radius=sqrt(random())*w/2
                    let grain:CGFloat=tool=="texture.grain" || tool=="texture.paper" ? 0.08:(tool=="texture.chalk" ? 0.30:0.17)
                    let d=max(0.5,w*(0.04+random()*grain)),x=p.x+cos(angle)*radius,y=p.y+sin(angle)*radius
                    ctx.setFillColor(color.cgColor);ctx.setStrokeColor(color.cgColor)
                    ctx.setAlpha(opacity*opacityFactor*(0.12+random()*(tool=="paint.oil" ? 0.72:0.4)))
                    if tool=="texture.fabric" || tool=="texture.canvas" || tool=="texture.paper" || tool=="pencil.sketch" || tool=="paint.oil" {
                        let strand:CGFloat
                        if tool=="texture.canvas"{strand=index%2==0 ? 0:CGFloat.pi/2}
                        else if tool=="texture.fabric"{strand=index%2==0 ? CGFloat.pi/4:-CGFloat.pi/4}
                        else if tool=="texture.paper"{strand = -CGFloat.pi/6}
                        else if tool=="paint.oil"{strand = -CGFloat.pi/9}
                        else{strand = CGFloat.pi*0.33}
                        ctx.setLineWidth(max(0.5,d*0.42));ctx.move(to:CGPoint(x:x,y:y))
                        ctx.addLine(to:CGPoint(x:x+cos(strand)*d*2.7,y:y+sin(strand)*d*2.7));ctx.strokePath()
                    }else{ctx.fillEllipse(in:CGRect(x:x-d/2,y:y-d/2,width:d,height:d))}
                }
            } else {
                ctx.setFillColor(color.cgColor);ctx.setAlpha(opacity*opacityFactor)
                ctx.fillEllipse(in:CGRect(x:p.x-w/2,y:p.y-w/2,width:w,height:w))
            }
        }
        if pts.count==1 { dab(start,width(0));return }
        if object.kind=="path" {
            ctx.setAlpha(opacity*opacityFactor);ctx.setLineWidth(width(0))
            ctx.addPath(vectorPath(pts,curved:tool=="path.curve"));ctx.strokePath();return
        }
        // Draw one continuous pressure-sensitive polyline; sample dabs along
        // soft/texture segments at bounded spacing instead of depending on the
        // device's event delivery frequency.
        var previous=start
        for index in 1..<pts.count {
            let point=pts[index], a=width(index-1), b=width(index)
            if soft || textured {
                let distance=hypot(point.x-previous.x,point.y-previous.y)
                let count=max(1,min(256,Int(ceil(distance/max(1,(a+b)*0.11)))))
                for sample in 0..<count {
                    let t=CGFloat(sample)/CGFloat(count)
                    dab(CGPoint(x:previous.x+(point.x-previous.x)*t,y:previous.y+(point.y-previous.y)*t),a+(b-a)*t)
                }
            } else {
                ctx.setStrokeColor(color.cgColor);ctx.setAlpha(opacity*opacityFactor);ctx.setLineWidth((a+b)*0.5)
                ctx.move(to:previous);ctx.addLine(to:point);ctx.strokePath()
            }
            previous=point
        }
        dab(previous,width(pts.count-1))
    }

    private static func advancedGuides(_ ctx:CGContext,document:DrawingDocument,state:AdvancedGuideState){
        guard state.opacity>0,let paths=try? state.paths(width:document.width,height:document.height)else{return}
        let s=size(document);ctx.saveGState();defer{ctx.restoreGState()};ctx.clip(to:CGRect(origin:.zero,size:s));ctx.setStrokeColor(rgb(state.color).cgColor);ctx.setAlpha(CGFloat(state.opacity));ctx.setLineWidth(max(0.5,s.width/1300))
        func pt(_ p:GeometryPoint)->CGPoint{CGPoint(x:p.x,y:p.y)}
        for guide in paths{let nodes=guide.nodes;guard let first=nodes.first else{continue};let path=CGMutablePath();path.move(to:pt(first.point));let count=guide.closed ? nodes.count:nodes.count-1
            for i in 0..<count{let a=nodes[i],b=nodes[(i+1)%nodes.count];if a.outgoing==nil && b.incoming==nil{path.addLine(to:pt(b.point))}else{path.addCurve(to:pt(b.point),control1:pt(a.outgoing ?? a.point),control2:pt(b.incoming ?? b.point))}};if guide.closed{path.closeSubpath()};ctx.addPath(path);ctx.strokePath()
        }
    }
    private static func guideMeasurement(_ ctx:CGContext,engine:DrawingEngine){
        let points=engine.advancedMeasurementPoints;guard let first=points.first,let last=points.last,points.count>=2 else{return}
        let s=size(engine.document),a=canvasPoint(first,size:s),b=canvasPoint(last,size:s);ctx.saveGState();defer{ctx.restoreGState()}
        let color=UIColor(red:0.96,green:0.87,blue:0.57,alpha:1);ctx.setStrokeColor(color.cgColor);ctx.setLineWidth(max(1,s.width/500));ctx.move(to:a);ctx.addLine(to:b);ctx.strokePath()
        for q in [a,b]{ctx.strokeEllipse(in:CGRect(x:q.x-4,y:q.y-4,width:8,height:8))}
        guard let result=engine.measureAdvancedGuide(from:GeometryPoint(x:Double(a.x),y:Double(a.y)),to:GeometryPoint(x:Double(b.x),y:Double(b.y)))else{return}
        let label=String(format:"%.2f %@ • %.1f°",result.length,engine.advancedGuideState.measurementUnit,result.angle) as NSString
        let attrs:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:max(12,s.width/70)),.foregroundColor:color];let measured=label.size(withAttributes:attrs);let q=CGPoint(x:max(4,min(s.width-measured.width-4,(a.x+b.x)/2)),y:max(4,min(s.height-measured.height-4,(a.y+b.y)/2-measured.height-6)))
        ctx.setFillColor(UIColor(red:0.14,green:0.17,blue:0.15,alpha:0.92).cgColor);ctx.fill(CGRect(origin:q,size:measured).insetBy(dx:-5,dy:-3));inContext(ctx){label.draw(at:q,withAttributes:attrs)}
    }
    static func guides(_ ctx:CGContext, document:DrawingDocument) {
        if let state=document.advancedGuideState{advancedGuides(ctx,document:document,state:state);return}

        let guide=document.guide, s=size(document)
        guard guide.kind != "none" else { return }
        let spacing=max(8,min(s.width,s.height)*CGFloat(clamp(guide.spacing,0.015,0.5)))
        ctx.saveGState();defer{ctx.restoreGState()}
        ctx.setStrokeColor(UIColor(red:0.88,green:0.80,blue:0.54,alpha:0.25).cgColor)
        ctx.setLineWidth(max(0.65,s.width/1200));let path=CGMutablePath()
        switch guide.kind {
        case "ruler":
            path.move(to:CGPoint(x:0,y:s.height/2));path.addLine(to:CGPoint(x:s.width,y:s.height/2))
            path.move(to:CGPoint(x:s.width/2,y:0));path.addLine(to:CGPoint(x:s.width/2,y:s.height))
            for x in stride(from:CGFloat(0),through:s.width,by:spacing) {
                path.move(to:CGPoint(x:x,y:s.height/2-7));path.addLine(to:CGPoint(x:x,y:s.height/2+7))
            }
            for y in stride(from:CGFloat(0),through:s.height,by:spacing) {
                path.move(to:CGPoint(x:s.width/2-7,y:y));path.addLine(to:CGPoint(x:s.width/2+7,y:y))
            }
        case "perspective":
            let vanishing=CGPoint(x:s.width/2,y:s.height*0.4)
            for x in stride(from:CGFloat(0),through:s.width,by:spacing) {
                path.move(to:vanishing);path.addLine(to:CGPoint(x:x,y:s.height))
                path.move(to:vanishing);path.addLine(to:CGPoint(x:x,y:0))
            }
            path.move(to:CGPoint(x:0,y:vanishing.y));path.addLine(to:CGPoint(x:s.width,y:vanishing.y))
        case "isometric":
            for x in stride(from:-s.height,through:s.width+s.height,by:spacing) {
                path.move(to:CGPoint(x:x,y:0));path.addLine(to:CGPoint(x:x+s.height,y:s.height))
                path.move(to:CGPoint(x:x,y:0));path.addLine(to:CGPoint(x:x-s.height,y:s.height))
            }
        default:
            for x in stride(from:CGFloat(0),through:s.width,by:spacing) {path.move(to:CGPoint(x:x,y:0));path.addLine(to:CGPoint(x:x,y:s.height))}
            for y in stride(from:CGFloat(0),through:s.height,by:spacing) {path.move(to:CGPoint(x:0,y:y));path.addLine(to:CGPoint(x:s.width,y:y))}
        }
        ctx.addPath(path);ctx.strokePath()
    }

    static func selection(_ ctx:CGContext,engine:DrawingEngine,rasterPreview:UIImage?=nil,
                          textSelectionInk:UIColor?=nil,pointsPerPixel:CGFloat=1) {
        let document=engine.document,s=size(document)
        if let preview=rasterPreview{inContext(ctx){preview.draw(in:CGRect(origin:.zero,size:s))}}
        if engine.advancedMeasurementActive || engine.advancedMeasurement != nil{guideMeasurement(ctx,engine:engine);return}
        guard !engine.selection.isEmpty || !engine.selectionGesture.isEmpty else { return }
        let selected=document.activeLayer.objects.filter{engine.selection.contains($0.id)}
        ctx.saveGState();defer{ctx.restoreGState()}
        ctx.setStrokeColor(UIColor(red:0.98,green:0.89,blue:0.62,alpha:0.9).cgColor)
        ctx.setLineWidth(max(1,s.width/550));ctx.setLineDash(phase:0,lengths:[8,5])
        let gesture=engine.selectionGesture.map{canvasPoint($0,size:s)}
        if let first=gesture.first,let last=gesture.last,gesture.count>1 {
            if engine.advancedSelectionActive && engine.advancedSelectionSettings.mode=="ellipse"{
                ctx.strokeEllipse(in:CGRect(x:min(first.x,last.x),y:min(first.y,last.y),width:abs(last.x-first.x),height:abs(last.y-first.y)))
            }else if engine.toolId=="select.lasso" && (!engine.advancedSelectionActive || ["polygon","freehand","quick"].contains(engine.advancedSelectionSettings.mode)) {
                ctx.move(to:first);for point in gesture.dropFirst(){ctx.addLine(to:point)}
                if !engine.advancedSelectionActive || engine.advancedSelectionSettings.mode=="freehand"{ctx.closePath()};ctx.strokePath()
            }else{
                ctx.stroke(CGRect(x:min(first.x,last.x),y:min(first.y,last.y),width:abs(last.x-first.x),height:abs(last.y-first.y)))
            }
        }
        // Typography's Paper Text route supplies a real themed contour.
        // Keep the physical transformed hit corners, not an axis-aligned
        // bounding box or a padded baseline anchor. No simulated handles.
        if let ink=textSelectionInk,selected.count==1,let object=selected.first,
           object.kind=="text",object.advancedText != nil{
            // Hidden or stale text is not a visible selection: never fall
            // through to a misleading generic text bounding box.
            guard pointsPerPixel.isFinite,pointsPerPixel>0,
                let outline=engine.paperSelectedTextContour(),let first=outline.first else{return}
            ctx.setStrokeColor(ink.cgColor);ctx.setLineWidth(1.3/pointsPerPixel)
            ctx.setLineDash(phase:0,lengths:[])
            ctx.move(to:canvasPoint(first,size:s))
            for point in outline.dropFirst(){ctx.addLine(to:canvasPoint(point,size:s))}
            ctx.closePath();ctx.strokePath()
            return
        }
        for object in selected {
            let pts=object.points.map{canvasPoint($0,size:s)}
            if let bounds=engine.advancedObjectBounds(object.id),(object.vectorRegion != nil || object.advancedAffine != nil){
                ctx.stroke(CGRect(x:bounds.x,y:bounds.y,width:bounds.width,height:bounds.height).insetBy(dx:-4,dy:-4));continue
            }
            guard let first=pts.first else {continue}
            let rect=pts.dropFirst().reduce(CGRect(origin:first,size:CGSize(width:1,height:1))) {r,p in r.union(CGRect(origin:p,size:CGSize(width:1,height:1)))}
            let pad=max(4,CGFloat(object.size)/2)
            ctx.stroke(rect.insetBy(dx:-pad,dy:-pad))
        }
    }
}

// UIKit touches are used directly: coalesced touch samples and actual Pencil
// force/altitude arrive from the platform. A two-finger motion moves the
// viewport, not the document. The model alone owns history and persistence.
struct DrawingCanvas: UIViewRepresentable {
    @Environment(\.advancedViewportFitGeneration) var fitGeneration
    @Binding var engine: DrawingEngine
    @Binding var zoom: Double
    var pan: Bool = false
    var showAdvancedGuides:Bool=true
    var diagramEditing:Bool=false
    var diagramControls:NativeDiagramControls?=nil
    var vectorControls:NativeVectorControls?=nil
    var textSelectionInk:UIColor?=nil
    var onViewport:((DrawingRulerProjection)->Void)?=nil

    func makeUIView(context:Context) -> DrawingCanvasView {
        let view = DrawingCanvasView(frame:.zero)
        view.configure(engine:$engine,zoom:$zoom,pan:pan,showAdvancedGuides:showAdvancedGuides,diagramEditing:diagramEditing,diagramControls:diagramControls,vectorControls:vectorControls,textSelectionInk:textSelectionInk,onViewport:onViewport,fitGeneration:fitGeneration)
        return view
    }
    func updateUIView(_ view:DrawingCanvasView,context:Context) {
        view.configure(engine:$engine,zoom:$zoom,pan:pan,showAdvancedGuides:showAdvancedGuides,diagramEditing:diagramEditing,diagramControls:diagramControls,vectorControls:vectorControls,textSelectionInk:textSelectionInk,onViewport:onViewport,fitGeneration:fitGeneration)
    }
}

final class DrawingCanvasView:UIView,UIGestureRecognizerDelegate,UIPencilInteractionDelegate {
    private struct CacheEntry {
        let layer:DrawingLayer
        let size:CGSize
        let image:UIImage
    }
    private var engine:Binding<DrawingEngine>?
    private var zoom:Binding<Double>?
    private var isPan=false
    private var showAdvancedGuides=true
    private var textSelectionInk:UIColor?
    private var diagramEditing=false
    private var diagramControls:NativeDiagramControls?=nil
    private var pickSource:NativeDiagramPickSource?
    private var pickPlan:DiagramHitMap?
    private var pickBuilding=false
    private let pickCache=DiagramRouteCache(capacity:2)
    // A tap/drag on a cold graph is retained in physical document coordinates.
    // Layout runs once for the newest source, never per move on the touch thread.
    private struct PendingDiagramFinger {
        let source:NativeDiagramPickSource
        let start:DrawingPoint
        var latest:DrawingPoint
        let hitSlop:Double
        var ended:Bool
    }
    private var pendingDiagramFinger:PendingDiagramFinger?
    private var activeDiagramDrag=false
    private var diagramDragSource:NativeDiagramPickSource?
    private var nonNodeDiagramTouch=false
    private var vectorControls:NativeVectorControls?
    private var onViewport:((DrawingRulerProjection)->Void)?
    private var lastViewport:DrawingRulerProjection?
    private var vectorGesture:NativeVectorGesture?
    private var viewportAngle:CGFloat=0
    private var viewportOffset=CGPoint.zero
    private var tracking:UITouch?
    private var trackingStartTimestamp:TimeInterval?
    private var panningGesture=false
    private var cached:[String:CacheEntry]=[:]
    private var documentID:String?
    private var fillingToken:UUID?
    private struct BlendRequest:Equatable,Sendable {
        let documentID:String
        let layer:DrawingLayer
        let preview:DrawingObject
        let width:Int
        let height:Int
    }
    private var pendingBlend:BlendRequest?
    private var runningBlend:BlendRequest?
    private var readyBlend:(request:BlendRequest,image:UIImage)?
    private struct EffectRequest:Equatable,Sendable {
        let documentID:String
        let layer:DrawingLayer
        let width:Int
        let height:Int
    }
    private var effectCache:[String:CacheEntry]=[:]
    private var pendingEffects:[String:EffectRequest]=[:]
    private var failedEffects:[String:EffectRequest]=[:]
    private var runningEffect:EffectRequest?
    private var previousZoom:Double=1
    private var lastFitGeneration=0
    private var rasterSelectionCache:DrawingRasterSelection?
    private var rasterSelectionPreview:UIImage?
    private var selectedPixelCount=0
    private lazy var pencilInteraction:UIPencilInteraction={
        let interaction=UIPencilInteraction();interaction.delegate=self;return interaction
    }()
    private var pencilReturn:(toolID:String,brush:DrawingBrushPreset,advancedID:String?)?
    private lazy var tapUndo:UITapGestureRecognizer={
        let g=UITapGestureRecognizer(target:self,action:#selector(twoFingerUndo(_:)))
        g.numberOfTouchesRequired=2;g.numberOfTapsRequired=1;g.delegate=self
        return g
    }()
    private lazy var tapThree:UITapGestureRecognizer={
        let g=UITapGestureRecognizer(target:self,action:#selector(fingerTap(_:)));g.numberOfTouchesRequired=3;g.delegate=self;return g
    }()
    private lazy var rotateGesture:UIRotationGestureRecognizer={
        let g=UIRotationGestureRecognizer(target:self,action:#selector(rotateChanged(_:)));g.delegate=self;return g
    }()
    private lazy var swipeGestures:[UISwipeGestureRecognizer]=[UISwipeGestureRecognizer.Direction.left,.right,.up,.down].map{direction in
        let g=UISwipeGestureRecognizer(target:self,action:#selector(threeFingerSwipe(_:)));g.direction=direction;g.numberOfTouchesRequired=3;g.delegate=self;return g
    }
    private lazy var pinch:UIPinchGestureRecognizer={
        let g=UIPinchGestureRecognizer(target:self,action:#selector(pinchChanged(_:)));g.delegate=self;return g
    }()
    private lazy var drag:UIPanGestureRecognizer={
        let g=UIPanGestureRecognizer(target:self,action:#selector(panChanged(_:)))
        g.minimumNumberOfTouches=2;g.maximumNumberOfTouches=2;g.delegate=self;return g
    }()

    override init(frame:CGRect) {
        super.init(frame:frame);isOpaque = false; backgroundColor = .clear
        isMultipleTouchEnabled=true;isAccessibilityElement=true
        accessibilityIdentifier="drawing-canvas";accessibilityLabel="Drawing canvas"
        accessibilityHint="Draw inside the paper. Pinch or pan to reach its edges."
        accessibilityTraits=[.allowsDirectInteraction]
        contentMode = .redraw
        addInteraction(pencilInteraction)
        addGestureRecognizer(pinch);addGestureRecognizer(drag);addGestureRecognizer(tapUndo);addGestureRecognizer(tapThree);addGestureRecognizer(rotateGesture);swipeGestures.forEach{addGestureRecognizer($0)}
    }
    required init?(coder:NSCoder){fatalError("init(coder:) is unsupported")}

    override var canBecomeFirstResponder:Bool {true}
    override var keyCommands:[UIKeyCommand]? {
        let standard=[UIKeyCommand(input:"z",modifierFlags:.command,action:#selector(keyUndo)),
                      UIKeyCommand(input:"z",modifierFlags:[.command,.shift],action:#selector(keyRedo))]
        return standard+(engine?.wrappedValue.advancedToolPresetState.shortcuts ?? [:]).keys.sorted().map{UIKeyCommand(input:$0,modifierFlags:[],action:#selector(keyPreset(_:)))}
    }
    @objc private func keyUndo(){cancelMark();mutate{_=$0.undo()}}
    @objc private func keyRedo(){cancelMark();mutate{_=$0.redo()}}
    @objc private func keyPreset(_ command:UIKeyCommand){guard let key=command.input else{return};cancelMark();mutate{_=$0.applyAdvancedShortcut(key)}}
    /// Native Apple Pencil event; no synthetic gesture, hardware connection
    /// guess or permission request. A compatible connected Pencil invokes this.
    func pencilInteractionDidTap(_ interaction:UIPencilInteraction){
        guard window != nil,let binding=engine,let action=binding.wrappedValue.document.advancedInputSettings?.pencilDoubleTap,action != "none" else{return}
        if action=="undo" || action=="redo"{gestureAction(action);return}
        guard action=="eraser" else{return}
        cancelMark()
        mutate{model in
            if DrawingCatalog.find(model.toolId)?.kind=="erase"{
                if let saved=pencilReturn{
                    if let advancedID=saved.advancedID,model.selectAdvancedBrush(advancedID,includeColor:false){}
                    else{guard model.selectTool(saved.toolID)else{pencilReturn=nil;return}}
                    model.setBrush(size:saved.brush.size,opacity:saved.brush.opacity,smoothing:saved.brush.smoothing,
                        color:saved.brush.color,pressure:saved.brush.pressure,tilt:saved.brush.tilt)
                    pencilReturn=nil
                }else{_ = model.switchAdvancedTool()}
            }else{
                pencilReturn=(model.toolId,model.brush,model.brush.advancedBrush==nil ? nil:model.advancedBrushState.selectedId)
                _ = model.selectTool("erase.hard")
            }
        }
    }
    private func gestureAction(_ action:String){
        if action=="none"{return};cancelMark()
        if action=="fit"{viewportOffset = .zero;viewportAngle=0;zoom?.wrappedValue=1;setNeedsDisplay();return}
        mutate{m in if action=="undo"{_ = m.undo()}else if action=="redo"{_ = m.redo()}else if action=="switch-tool"{_ = m.switchAdvancedTool()}}
    }
    @objc private func twoFingerUndo(_ gesture:UITapGestureRecognizer){
        guard gesture.state == .ended,let d=engine?.wrappedValue.document else{return}
        gestureAction(d.advancedInputSettings?.twoFingerTap ?? (d.twoFingerUndo==true ? "undo":"none"))
    }
    @objc private func fingerTap(_ gesture:UITapGestureRecognizer){guard gesture.state == .ended else{return};gestureAction(engine?.wrappedValue.document.advancedInputSettings?.threeFingerTap ?? "none")}
    @objc private func threeFingerSwipe(_ gesture:UISwipeGestureRecognizer){guard gesture.state == .ended else{return};gestureAction(engine?.wrappedValue.document.advancedInputSettings?.threeFingerSwipe ?? "none")}
    @objc private func rotateChanged(_ gesture:UIRotationGestureRecognizer){
        switch gesture.state{
        case .began:cancelMark();panningGesture=true
        case .changed:
            guard let doc=engine?.wrappedValue.document else{return}
            let anchor=gesture.location(in:self),r=canvasRect(document:doc,zoom:zoom?.wrappedValue ?? 1)
            let delta=gesture.rotation,dx=r.midX-anchor.x,dy=r.midY-anchor.y
            viewportOffset.x += anchor.x+cos(delta)*dx-sin(delta)*dy-r.midX
            viewportOffset.y += anchor.y+sin(delta)*dx+cos(delta)*dy-r.midY
            viewportAngle=(viewportAngle+delta).truncatingRemainder(dividingBy:2*CGFloat.pi);gesture.rotation=0
            keepOffsetVisible(document:doc,zoom:zoom?.wrappedValue ?? 1);setNeedsDisplay()
        case .ended,.cancelled,.failed:panningGesture=false
        default:break
        }
    }
    override func layoutSubviews(){
        super.layoutSubviews()
        if let doc=engine?.wrappedValue.document{keepOffsetVisible(document:doc,zoom:zoom?.wrappedValue ?? 1);setNeedsDisplay()}
    }

    func configure(engine:Binding<DrawingEngine>,zoom:Binding<Double>,pan:Bool,showAdvancedGuides:Bool,diagramEditing:Bool,diagramControls:NativeDiagramControls?,vectorControls:NativeVectorControls?,textSelectionInk:UIColor?,onViewport:((DrawingRulerProjection)->Void)?,fitGeneration:Int) {
        let document=engine.wrappedValue.document
        if documentID != document.id {
            pencilReturn=nil
            viewportOffset = .zero;viewportAngle=0; cached.removeAll();fillingToken=nil;documentID=document.id
            pendingBlend=nil;readyBlend=nil;rasterSelectionCache=nil;rasterSelectionPreview=nil
            pendingEffects.removeAll();effectCache.removeAll();failedEffects.removeAll()
        }
        if lastFitGeneration != fitGeneration {viewportOffset = .zero;viewportAngle=0;lastFitGeneration=fitGeneration}
        if previousZoom != zoom.wrappedValue && !panningGesture { keepOffsetVisible(document:document, zoom:zoom.wrappedValue) }
        previousZoom=zoom.wrappedValue
        self.engine=engine;self.zoom=zoom;isPan=pan;self.showAdvancedGuides=showAdvancedGuides;self.diagramEditing=diagramEditing;self.diagramControls=diagramControls;updateDiagramSource(diagramControls == nil ? nil:NativeDiagramPickSource(document))
        if let gesture=vectorGesture,gesture.sourceID != vectorControls?.sourceID || gesture.originalPath != vectorControls?.path || gesture.draftCount != vectorControls?.draft?.count {
            tracking=nil;trackingStartTimestamp=nil;vectorGesture=nil
        }
        if onViewport==nil {lastViewport=nil};self.onViewport=onViewport
        self.vectorControls=vectorControls;self.textSelectionInk=textSelectionInk
        accessibilityIdentifier=diagramEditing ? "advanced-diagram-node-overlay":"drawing-canvas"
        let settings=document.advancedInputSettings
        if DrawingCatalog.find(engine.wrappedValue.toolId)?.kind != "erase"{pencilReturn=nil}
        pencilInteraction.isEnabled=(settings?.pencilDoubleTap ?? "none") != "none"
        drag.minimumNumberOfTouches=pan ? 1:2;drag.maximumNumberOfTouches=pan ? 2:2
        drag.isEnabled=pan||settings?.twoFingerPan != false;pinch.isEnabled=settings?.pinchZoom != false
        rotateGesture.isEnabled=settings?.twoFingerRotate==true
        tapUndo.isEnabled=(settings?.twoFingerTap ?? (document.twoFingerUndo==true ? "undo":"none")) != "none"
        tapThree.isEnabled=(settings?.threeFingerTap ?? "none") != "none"
        for swipe in swipeGestures{swipe.isEnabled=(settings?.threeFingerSwipe ?? "none") != "none"}
        let direct=NSNumber(value:UITouch.TouchType.direct.rawValue),pencil=NSNumber(value:UITouch.TouchType.pencil.rawValue)
        let recognizers:[UIGestureRecognizer]=[drag,pinch,rotateGesture,tapUndo,tapThree]+swipeGestures.map{$0 as UIGestureRecognizer}
        for recognizer in recognizers{recognizer.allowedTouchTypes=AdvancedInputSettings.rejectsPalms(settings) ? [direct]:[direct,pencil]}
        let selectedRaster=engine.wrappedValue.rasterSelection
        if selectedRaster != rasterSelectionCache {
            rasterSelectionCache=selectedRaster
            selectedPixelCount=selectedRaster?.pixels.reduce(0){$0+($1==0 ? 0:1)} ?? 0
            rasterSelectionPreview=selectedRaster.flatMap(DrawingStudioRenderer.selectionPreview)
        }
        let visible=document.activeFrame.layers.filter{$0.visible}
        let total=document.activeFrame.layers.reduce(0){$0+$1.objects.count}
        let canvasAccessibility="Objects \(total); Layers \(document.activeFrame.layers.count); Visible layers \(visible.count); Frames \(document.frames.count); Selected objects \(engine.wrappedValue.selection.count); Raster selection \(selectedRaster != nil ? "active":"none"); Selected pixels \(selectedRaster == nil ? 0:selectedPixelCount)"
        if diagramEditing{
            let graph=document.activeLayer.advancedDiagramGraph
            accessibilityValue=canvasAccessibility+"; Diagram nodes \(graph?.nodes.count ?? 0); Connectors \(graph?.edges.count ?? 0)"
        }else{accessibilityValue=canvasAccessibility}
        // Invalidate layers from another frame rather than retaining every
        // animation frame in the display cache.
        let ids=Set(document.activeFrame.layers.map(\.id))
        cached=cached.filter{ids.contains($0.key)}
        effectCache=effectCache.filter{ids.contains($0.key)}
        pendingEffects=pendingEffects.filter{ids.contains($0.key)}
        failedEffects=failedEffects.filter{ids.contains($0.key)}
        queueBlend(engine.wrappedValue)
        setNeedsDisplay()
    }

    private func factor(_ document:DrawingDocument,zoom:Double) -> CGFloat {
        let s=DrawingStudioRenderer.size(document)
        guard s.width>0,s.height>0 else{return 1}
        return min(bounds.width/s.width,bounds.height/s.height)*CGFloat(min(4,max(0.25,zoom)))
    }
    private func canvasRect(document:DrawingDocument,zoom:Double) -> CGRect {
        let size=DrawingStudioRenderer.size(document), f=factor(document,zoom:zoom)
        return CGRect(x:(bounds.width-size.width*f)/2+viewportOffset.x,y:(bounds.height-size.height*f)/2+viewportOffset.y,width:size.width*f,height:size.height*f)
    }
    private func keepOffsetVisible(document:DrawingDocument,zoom:Double) {
        let f=factor(document,zoom:zoom), s=DrawingStudioRenderer.size(document)
        let c=abs(cos(viewportAngle)),r=abs(sin(viewportAngle))
        let maxX=max(0,((s.width*c+s.height*r)*f-bounds.width)/2)
        let maxY=max(0,((s.width*r+s.height*c)*f-bounds.height)/2)
        viewportOffset=CGPoint(x:min(maxX,max(-maxX,viewportOffset.x)),y:min(maxY,max(-maxY,viewportOffset.y)))
    }
    private func queueBlend(_ model:DrawingEngine) {
        guard let preview=model.preview,DrawingStudioRenderer.isPixelBlend(preview) else {
            pendingBlend=nil;readyBlend=nil;return
        }
        let d=model.document
        let request=BlendRequest(documentID:d.id,layer:d.activeLayer,preview:preview,width:d.width,height:d.height)
        if let ready=readyBlend,(ready.request.documentID != request.documentID || ready.request.layer != request.layer || ready.request.preview.id != request.preview.id){
            readyBlend=nil
        }
        if request==pendingBlend || request==runningBlend || request==readyBlend?.request{return}
        pendingBlend=request;startBlend()
    }

    // A live blur/smudge is a real pixel operation, not a painted soft line.
    // Coalesce to the most recent transient point set at a bounded interactive
    // raster size, off main. The committed document/export render uses full
    // resolution and never consumes a stale preview.
    private func startBlend() {
        guard runningBlend==nil,let request=pendingBlend else{return}
        pendingBlend=nil;runningBlend=request
        Task { @MainActor [weak self] in
            let bytes=await Task.detached(priority:.userInitiated){
                DrawingStudioRenderer.livePixelPreview(layer:request.layer,width:request.width,height:request.height,operation:request.preview)
            }.value
            guard let self=self else{return}
            self.runningBlend=nil
            if let current=self.engine?.wrappedValue,current.document.id==request.documentID,
               current.document.activeLayer==request.layer,current.preview?.id==request.preview.id,
               let bytes=bytes,let image=UIImage(data:bytes) {
                self.readyBlend=(request,image);self.setNeedsDisplay()
            }
            self.startBlend()
        }
    }

    private func queueEffect(_ request:EffectRequest) {
        if request==runningEffect || request==pendingEffects[request.layer.id] || request==failedEffects[request.layer.id] {return}
        // If a newer live brush sample is already queued, asking for the
        // committed base must not displace it. An actual changed/undone
        // committed document without a live preview still replaces stale work.
        if let model=engine?.wrappedValue,model.preview != nil,
           request.layer.id==model.document.activeLayerId,
           request.layer.objects.count==model.document.activeLayer.objects.count {
            if pendingEffects[request.layer.id]?.layer.objects.count == request.layer.objects.count+1 ||
                (runningEffect?.layer.id==request.layer.id && runningEffect?.layer.objects.count==request.layer.objects.count+1){return}
        }
        pendingEffects[request.layer.id]=request
        startEffect()
    }

    private func startEffect() {
        guard runningEffect==nil,let key=pendingEffects.keys.sorted().first,
              let request=pendingEffects.removeValue(forKey:key) else{return}
        runningEffect=request
        accessibilityHint="Updating the actual local image effect. Your drawing remains editable."
        Task { @MainActor [weak self] in
            let bytes=await Task.detached(priority:.userInitiated){
                DrawingStudioRenderer.effectPreviewData(layer:request.layer,width:request.width,height:request.height)
            }.value
            guard let self=self else{return}
            self.runningEffect=nil
            if let model=self.engine?.wrappedValue,model.document.id==request.documentID,
               model.document.width==request.width,model.document.height==request.height,
               let current=model.document.activeFrame.layers.first(where:{$0.id==request.layer.id}) {
                var live=current
                if current.id==model.document.activeLayerId,let preview=model.preview{live.objects.append(preview)}
                if request.layer==current || request.layer==live {
                    if let bytes=bytes,let image=UIImage(data:bytes){
                        let s=CGSize(width:CGFloat(request.width),height:CGFloat(request.height))
                        self.effectCache[current.id]=CacheEntry(layer:request.layer,size:s,image:image)
                        self.failedEffects[current.id]=nil
                        self.setNeedsDisplay()
                    }else{
                        self.failedEffects[current.id]=request
                        self.mutate{$0.reportError("The local image effect preview could not be prepared.")}
                    }
                }
            }
            if self.pendingEffects.isEmpty{self.accessibilityHint="Draw inside the paper. Pinch or pan to reach its edges."}
            self.startEffect()
        }
    }

    override func draw(_ rect:CGRect) {
        guard let ctx=UIGraphicsGetCurrentContext(),let engine=engine?.wrappedValue else{return}
        let document=engine.displayDocument, s=DrawingStudioRenderer.size(document)
        let z=zoom?.wrappedValue ?? 1, r=canvasRect(document:document,zoom:z)
        guard s.width>0,s.height>0,r.width>0,r.height>0 else{return}
        if onViewport != nil {
            let projection=DrawingRulerProjection(center:.init(x:Double(r.midX),y:Double(r.midY)),pointsPerPixel:Double(r.width/s.width),angle:Double(viewportAngle),pageWidth:document.width,pageHeight:document.height)
            if lastViewport != projection {lastViewport=projection;DispatchQueue.main.async{[weak self] in guard let self,self.lastViewport==projection else{return};self.onViewport?(projection)}}
        }
        ctx.saveGState();ctx.clip(to:bounds);ctx.translateBy(x:r.midX,y:r.midY);ctx.rotate(by:viewportAngle);ctx.translateBy(x:-r.midX,y:-r.midY);ctx.translateBy(x:r.minX,y:r.minY)
        ctx.scaleBy(x:r.width/s.width,y:r.height/s.height)
        let full=CGRect(origin:.zero,size:s),sx=r.width/s.width,sy=r.height/s.height
        let workspace=CGRect(x:-r.minX/sx,y:-r.minY/sy,width:bounds.width/sx,height:bounds.height/sy)
        DrawingStudioRenderer.workspacePaper(ctx,document:document,viewport:workspace,documentBounds:full)
        ctx.clip(to:full)
        let ready:UIImage?
        if let value=readyBlend,value.request.documentID==document.id,value.request.layer==document.activeLayer,
           value.request.preview.id==engine.preview?.id{ready=value.image}else{ready=nil}
        DrawingStudioRenderer.renderFrame(ctx,document:document,frame:document.activeFrame,transparent:true,preview:engine.preview,onion:true,
                           preparedPixelPreview:ready,deferLivePixelPreview:true) { [weak self] layer in
            guard let self=self else{return nil}
            if DrawingStudioRenderer.heavyEffects(layer) {
                if let hit=self.effectCache[layer.id],hit.layer==layer,hit.size==s{return hit.image}
                self.queueEffect(EffectRequest(documentID:document.id,layer:layer,width:document.width,height:document.height))
                return nil
            }
            if let hit=self.cached[layer.id],hit.layer==layer,hit.size==s{return hit.image}
            guard let image=DrawingStudioRenderer.layerImage(layer,size:s) else{return nil}
            // Bound live raster cache; uncached layers render directly.
            if self.cached.count>=8 {self.cached.removeAll(keepingCapacity:true)}
            self.cached[layer.id]=CacheEntry(layer:layer,size:s,image:image)
            return image
        }
        if showAdvancedGuides{DrawingStudioRenderer.guides(ctx,document:document)}
        DrawingStudioRenderer.selection(ctx,engine:engine,rasterPreview:rasterSelectionPreview,
            textSelectionInk:textSelectionInk,pointsPerPixel:sx)
        if let selected=diagramControls?.selection{diagramHalo(selected,in:ctx,document:document,pointsPerPixel:sx)}
        vectorControls?.draw(in:ctx,scale:Double(sx),gesture:vectorGesture)
        ctx.restoreGState()
    }

    private func updateDiagramSource(_ next:NativeDiagramPickSource?) {
        guard next != pickSource else{return}
        pickSource=next;pickPlan=nil;pendingDiagramFinger=nil
        if activeDiagramDrag,diagramDragSource != next {
            activeDiagramDrag=false;nonNodeDiagramTouch=true;diagramDragSource=nil
            // Do not publish during a UIKit representable update; discard only
            // this obsolete gesture, never a later stroke or a newer undo state.
            DispatchQueue.main.async{[weak self] in
                guard let self,self.diagramDragSource==nil else{return}
                self.mutate{$0.cancelAdvancedDiagramGesture()}
            }
        };startDiagramBuild()
    }
    private func startDiagramBuild(){
        guard !pickBuilding,let source=pickSource else{return}
        pickBuilding=true;let cache=pickCache
        Task{@MainActor [weak self] in
            let prepared=await Task.detached(priority:.userInitiated){source.prepare(cache)}.value
            guard let self else{return};self.pickBuilding=false
            guard self.pickSource==source else{self.startDiagramBuild();return}
            self.pickPlan=prepared
            if let waiting=self.pendingDiagramFinger,waiting.source==source {
                self.pendingDiagramFinger=nil
                if let prepared{self.startDiagramFinger(waiting,prepared)}else{self.nonNodeDiagramTouch=true}
            };self.setNeedsDisplay()
        }
    }
    private func startDiagramFinger(_ sample:PendingDiagramFinger,_ prepared:DiagramHitMap){
        guard diagramEditing,diagramControls != nil,pickSource==sample.source,
              let doc=engine?.wrappedValue.document,NativeDiagramPickSource(doc)==sample.source else{return}
        let p=GeometryPoint(x:sample.start.x*Double(doc.width),y:sample.start.y*Double(doc.height))
        if let id=prepared.nodeAt(p){
            diagramControls?.select(.node(id))
            var started=false
            mutate{model in
                started=model.beginAdvancedDiagramGesture(sample.start,visibleNodeID:id) != nil
                if started && sample.latest != sample.start{model.appendAdvancedDiagramGesture(sample.latest)}
                if started && sample.ended{_ = model.endAdvancedDiagramGesture()}
            }
            activeDiagramDrag=started && !sample.ended;diagramDragSource=activeDiagramDrag ? sample.source:nil;nonNodeDiagramTouch=(!started) && !sample.ended
        }else{
            let edge=prepared.connectorAt(p,hitSlop:sample.hitSlop)
            diagramControls?.select(edge.map(DiagramCanvasElement.connector))
            nonNodeDiagramTouch = !sample.ended
        }
    }
    private func diagramHalo(_ item:DiagramCanvasElement,in ctx:CGContext,document:DrawingDocument,pointsPerPixel:CGFloat) {
        guard pointsPerPixel>0,let source=pickSource,source.layerID==document.activeLayerId else{return}
        let path:GeometryPath?
        switch item {
        case .node(let id):
            guard var n=document.activeLayer.advancedDiagramGraph?.nodes.first(where:{$0.id==id}) else{return}
            let w=Double(document.width),h=Double(document.height),r=n.rect
            n.rect = .init(x:r.x*w,y:r.y*h,width:r.width*w,height:r.height*h)
            path=try? DrawingDiagramLayout.nodePath(node:n,cornerRadius:source.style.cornerRadius)
        case .connector(let id):path=pickPlan?.path(for:id)
        }
        guard let path else{return}
        let cg=AdvancedDiagramMedia.path(path),k=1/pointsPerPixel
        ctx.saveGState();defer{ctx.restoreGState()};ctx.setLineJoin(.round);ctx.setLineCap(.round)
        ctx.setLineWidth(3*k);ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.60).cgColor);ctx.addPath(cg);ctx.strokePath()
        ctx.setLineDash(phase:0,lengths:[4*k,3*k]);ctx.setLineWidth(1.5*k)
        ctx.setStrokeColor(UIColor(red:1,green:0.85,blue:0.48,alpha:1).cgColor);ctx.addPath(cg);ctx.strokePath()
    }

    private func point(_ touch:UITouch,insideRequired:Bool) -> DrawingPoint? {
        guard let doc=engine?.wrappedValue.document else{return nil}
        let r=canvasRect(document:doc,zoom:zoom?.wrappedValue ?? 1), raw=touch.type == .pencil ? touch.preciseLocation(in:self):touch.location(in:self)
        let dx=raw.x-r.midX,dy=raw.y-r.midY,angle = -viewportAngle
        let p=CGPoint(x:r.midX+dx*cos(angle)-dy*sin(angle),y:r.midY+dx*sin(angle)+dy*cos(angle))
        guard r.width>0,r.height>0,(!insideRequired || r.contains(p)) else{return nil}
        let x=Double(min(1,max(0,(p.x-r.minX)/r.width))), y=Double(min(1,max(0,(p.y-r.minY)/r.height)))
        let pencil=touch.type == .pencil
        let model=engine?.wrappedValue
        let pressure=pencil && model?.brush.pressure==true && touch.maximumPossibleForce>0 ? Double(touch.force/touch.maximumPossibleForce):1
        let tilt=pencil && model?.brush.tilt==true ? Double(1-touch.altitudeAngle/(CGFloat.pi/2)):0
        let elapsed=trackingStartTimestamp.map{max(0,(touch.timestamp-$0)*1000)}
        let point=DrawingPoint(x:x,y:y,pressure:pressure,tilt:tilt,elapsedMs:elapsed)
        return doc.advancedInputSettings?.calibrated(point,width:doc.width,height:doc.height,stylus:pencil) ?? point
    }
    private func mutate(_ body:(inout DrawingEngine)->Void) {
        guard let binding=engine else{return}
        var current=binding.wrappedValue;body(&current);binding.wrappedValue=current;queueBlend(current);setNeedsDisplay()
    }
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
        let activeCount=event?.allTouches?.filter{$0.phase != .ended && $0.phase != .cancelled}.count ?? touches.count
        let settings=engine?.wrappedValue.document.advancedInputSettings
        let rejectPalms=AdvancedInputSettings.rejectsPalms(settings)
        if tracking?.type == .pencil && rejectPalms{return}
        if activeCount > 1 && !(rejectPalms && touches.contains(where:{$0.type == .pencil})){cancelMark();return}
        guard !isPan,!panningGesture else{return}
        let candidate=touches.first(where:{$0.type == .pencil}) ?? touches.first
        guard let touch=candidate else{return}
        if tracking != nil{if touch.type == .pencil && rejectPalms{cancelMark()}else{return}}
        guard let point=point(touch,insideRequired:true)else{return}
        if !diagramEditing && touch.type != .pencil && (settings?.fingerDrawing ?? (engine?.wrappedValue.document.fingerDrawing != false))==false{return}
        if !isFirstResponder{_ = becomeFirstResponder()}
        if let control=vectorControls,let d=engine?.wrappedValue.document{
            let p=GeometryPoint(x:point.x*Double(d.width),y:point.y*Double(d.height))
            let scale=Double(factor(d,zoom:zoom?.wrappedValue ?? 1))
            if let g=control.start(at:p,scale:scale){
                vectorGesture=g;tracking=touch;trackingStartTimestamp=touch.timestamp
                if case .edit(let i,_)=g.kind{control.onSelect(i)}
                setNeedsDisplay()
            }
            return
        }
        if diagramEditing{
            pendingDiagramFinger=nil;activeDiagramDrag=false;diagramDragSource=nil;nonNodeDiagramTouch=false
            guard let source=pickSource,let doc=engine?.wrappedValue.document else{diagramControls?.select(nil);return}
            let scale=Double(factor(doc,zoom:zoom?.wrappedValue ?? 1))
            let sample=PendingDiagramFinger(source:source,start:point,latest:point,
                hitSlop:(touch.type == .pencil ? 3:8)/max(0.001,scale),ended:false)
            tracking=touch;trackingStartTimestamp=touch.timestamp
            if let plan=pickPlan{startDiagramFinger(sample,plan)}else{pendingDiagramFinger=sample;startDiagramBuild()};return
        }
        if let model=engine?.wrappedValue,model.advancedSelectionActive{
            guard fillingToken==nil else{return}
            tracking=touch;trackingStartTimestamp=touch.timestamp;mutate{_=$0.begin(point)};return
        }
        if let model=engine?.wrappedValue,model.toolId=="select.magic" {
            guard fillingToken==nil else{return}
            let token=UUID(),snapshot=model.document;fillingToken=token
            Task { @MainActor [weak self] in
                do {
                    let selection=try await Task.detached(priority:.userInitiated){
                        try DrawingStudioRenderer.magicSelection(document:snapshot,point:point)
                    }.value
                    guard let self=self,self.fillingToken==token else{return}
                    self.fillingToken=nil
                    guard let current=self.engine?.wrappedValue,current.document==snapshot,current.toolId=="select.magic" else{return}
                    self.mutate{_=$0.setRasterSelection(selection)}
                }catch {
                    guard let self=self,self.fillingToken==token else{return}
                    self.fillingToken=nil
                    guard self.engine?.wrappedValue.document==snapshot else{return}
                    self.mutate{$0.reportError("This connected colour selection could not be made. Try a smaller canvas.")}
                }
            }
            return
        }
        if let model=engine?.wrappedValue,model.toolId=="fill.solid" {
            guard fillingToken==nil else{return}
            let token=UUID(),snapshot=model.document;fillingToken=token
            Task { @MainActor [weak self] in
                do {
                    let patch=try await Task.detached(priority:.userInitiated) {
                        try DrawingStudioRenderer.fillRegion(document:snapshot,point:point)
                    }.value
                    guard let self=self,self.fillingToken==token else{return}
                    self.fillingToken=nil
                    guard let current=self.engine?.wrappedValue,current.document==snapshot,current.toolId=="fill.solid" else{return}
                    self.mutate{_=$0.insertFillRegion(patch.base64,topLeft:patch.topLeft,bottomRight:patch.bottomRight)}
                }catch {
                    guard let self=self,self.fillingToken==token else{return}
                    self.fillingToken=nil
                    guard self.engine?.wrappedValue.document==snapshot else{return}
                    self.mutate{$0.reportError((error as? LocalizedError)?.errorDescription ?? "The selected area could not be filled. Try a smaller canvas.")}
                }
            }
            return
        }
        if let model=engine?.wrappedValue,model.toolId=="color.pick" {
            let token=UUID(),snapshot=model.document;fillingToken=token
            Task { @MainActor [weak self] in
                let sampled=await Task.detached(priority:.userInitiated){
                    DrawingStudioRenderer.sampleColor(document:snapshot,point:point)
                }.value
                guard let self=self,self.fillingToken==token else{return}
                self.fillingToken=nil
                guard let current=self.engine?.wrappedValue,current.document==snapshot,current.toolId=="color.pick",let sampled=sampled else{return}
                self.mutate{$0.setBrush(color:sampled)}
            }
            return
        }
        // New blend-v2 objects use actual active-layer pixels, without an
        // expensive synchronous merged-canvas color sample on pointer down.
        tracking=touch;trackingStartTimestamp=touch.timestamp
        var initial=point;initial.elapsedMs=0;mutate{_=$0.begin(initial,sampledColor:nil)}
    }
    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard let touch=tracking,touches.contains(touch) else{return}
        if var g=vectorGesture,let d=engine?.wrappedValue.document,let p=point(touch,insideRequired:false){
            g.end=GeometryPoint(x:p.x*Double(d.width),y:p.y*Double(d.height));vectorGesture=g;setNeedsDisplay();return
        }
        if diagramEditing || activeDiagramDrag || nonNodeDiagramTouch || pendingDiagramFinger != nil{
            if pendingDiagramFinger != nil{if let p=point(touch,insideRequired:false){pendingDiagramFinger?.latest=p};return}
            if nonNodeDiagramTouch || !activeDiagramDrag{return}
        }
        let samples=event?.coalescedTouches(for:touch) ?? [touch]
        let points=samples.compactMap{point($0,insideRequired:false)}
        mutate{model in for point in points{if diagramEditing{model.appendAdvancedDiagramGesture(point)}else{model.append(point)}}}
    }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard let touch=tracking,touches.contains(touch) else{return}
        let endpoint=point(touch,insideRequired:false)
        tracking=nil;trackingStartTimestamp=nil
        if var g=vectorGesture{
            vectorGesture=nil
            if let d=engine?.wrappedValue.document,let endpoint{g.end=GeometryPoint(x:endpoint.x*Double(d.width),y:endpoint.y*Double(d.height))}
            if let control=vectorControls,g.sourceID==control.sourceID,g.originalPath==control.path,g.draftCount==control.draft?.count{control.finish(g)}
            setNeedsDisplay();return
        }
        if diagramEditing || activeDiagramDrag || nonNodeDiagramTouch || pendingDiagramFinger != nil{
            if pendingDiagramFinger != nil{if let endpoint{pendingDiagramFinger?.latest=endpoint};pendingDiagramFinger?.ended=true;return}
            if activeDiagramDrag{let expected=diagramDragSource;mutate{model in
                guard expected == NativeDiagramPickSource(model.document) else{model.cancelAdvancedDiagramGesture();return}
                if let endpoint{model.appendAdvancedDiagramGesture(endpoint)};_ = model.endAdvancedDiagramGesture()}}
            diagramDragSource=nil
            activeDiagramDrag=false;nonNodeDiagramTouch=false;return
        }
        if let model=engine?.wrappedValue,model.advancedSelectionActive{
            let snapshot=model.document,options=model.advancedSelectionSettings,prior=model.rasterSelection,token=UUID()
            var points:[DrawingPoint]=[];mutate{state in if let endpoint{state.append(endpoint)};points=state.finishAdvancedSelectionGesture()}
            guard !points.isEmpty,fillingToken==nil else{return};fillingToken=token;let captured=points
            Task { @MainActor [weak self] in
                do{
                    let selected=try await Task.detached(priority:.userInitiated){try AdvancedSelection.prepare(prior:prior,candidate:DrawingStudioRenderer.advancedSelection(document:snapshot,settings:options,points:captured),settings:options)}.value
                    guard let self,self.fillingToken==token else{return};self.fillingToken=nil
                    guard let state=self.engine?.wrappedValue,state.document==snapshot,state.advancedSelectionActive,state.advancedSelectionSettings==options else{return}
                    self.mutate{_=$0.installAdvancedSelection(expected:prior,options:options,result:selected)}
                }catch{
                    guard let self,self.fillingToken==token else{return};self.fillingToken=nil
                    if self.engine?.wrappedValue.document==snapshot{self.mutate{$0.reportError("No matching region was found. Draw a larger selection or adjust tolerance.")}}
                }
            };return
        }
        mutate{model in if let endpoint=endpoint{model.append(endpoint)};model.end()}
    }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {
        if let touch=tracking,touches.contains(touch){cancelMark()}
    }
    private func cancelMark() {
        pendingDiagramFinger=nil;activeDiagramDrag=false;diagramDragSource=nil;nonNodeDiagramTouch=false
        if tracking != nil{tracking=nil;trackingStartTimestamp=nil;if vectorGesture != nil{vectorGesture=nil;setNeedsDisplay()}else{mutate{$0.cancel()}}}
    }
    @objc private func pinchChanged(_ recognizer:UIPinchGestureRecognizer) {
        guard let zoom=zoom,let doc=engine?.wrappedValue.document else{return}
        switch recognizer.state {
        case .began:cancelMark();panningGesture=true
        case .changed:
            let old=zoom.wrappedValue, next=min(4,max(0.25,old*Double(recognizer.scale)))
            let center=recognizer.location(in:self), r=canvasRect(document:doc,zoom:old)
            if r.width>0,r.height>0,old>0 {
                let ratio=CGFloat(next/old)
                let targetOrigin=CGPoint(x:center.x-(center.x-r.minX)*ratio,y:center.y-(center.y-r.minY)*ratio)
                let s=DrawingStudioRenderer.size(doc),f=factor(doc,zoom:next)
                viewportOffset=CGPoint(x:targetOrigin.x-(bounds.width-s.width*f)/2,y:targetOrigin.y-(bounds.height-s.height*f)/2)
            }
            keepOffsetVisible(document:doc,zoom:next);zoom.wrappedValue=next;recognizer.scale=1;setNeedsDisplay()
        case .ended,.cancelled,.failed:panningGesture=false
        default:break
        }
    }
    @objc private func panChanged(_ recognizer:UIPanGestureRecognizer) {
        guard let doc=engine?.wrappedValue.document else{return}
        switch recognizer.state {
        case .began:cancelMark();panningGesture=true
        case .changed:
            let delta=recognizer.translation(in:self)
            viewportOffset.x+=delta.x;viewportOffset.y+=delta.y
            keepOffsetVisible(document:doc,zoom:zoom?.wrappedValue ?? 1)
            recognizer.setTranslation(.zero,in:self);setNeedsDisplay()
        case .ended,.cancelled,.failed:panningGesture=false
        default:break
        }
    }
    override func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer)->Bool {
        if tracking?.type == .pencil && AdvancedInputSettings.rejectsPalms(engine?.wrappedValue.document.advancedInputSettings){return false}
        return gestureRecognizer.isEnabled
    }
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldRecognizeSimultaneouslyWith otherGestureRecognizer:UIGestureRecognizer)->Bool {
        let viewport:[UIGestureRecognizer]=[pinch,drag,rotateGesture]
        return viewport.contains(where:{$0===gestureRecognizer})&&viewport.contains(where:{$0===otherGestureRecognizer})
    }
}


// SVG preserves editable vector geometry where possible; layers with pixel
// operations (eraser, textured brushes, image effects, text wrapping, stamps)
// are embedded as real rendered PNG layers to preserve the actual appearance.
// This is a mixed-format SVG, not a claim that raster marks are vector paths.
extension DrawingStudioRenderer {
    static func svgData(document:DrawingDocument) throws -> Data {
        guard let frame=document.frames.first(where:{$0.id==document.activeFrameId}) else {throw RenderError.missingFrame}
        let s=size(document)
        guard s.width>=1,s.height>=1,s.width<=8192,s.height<=8192,s.width*s.height<=32_000_000 else {throw RenderError.invalidCanvas}
        if !(frame.layerFolders ?? []).isEmpty || frame.layers.contains(where:{$0.clippingMask == true || $0.objects.contains{$0.alphaLocked == true}}) {
            // Preserve real isolated groups and clipping in SVG. These pixel
            // operations cannot be described faithfully as independent paths.
            let png=try pngData(document:document)
            let w=Int(s.width),h=Int(s.height)
            return Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\"><image width=\"\(w)\" height=\"\(h)\" href=\"data:image/png;base64,\(png.base64EncodedString())\"/></svg>".utf8)
        }
        func n(_ value:CGFloat)->String { String(Double(value)) }
        func xml(_ value:String)->String {
            value.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;").replacingOccurrences(of:"'",with:"&apos;")
        }
        func colour(_ value:String,effect:String)->String {
            var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
            _=rgb(value,effect:effect).getRed(&r,green:&g,blue:&b,alpha:&a)
            return String(format:"#%02X%02X%02X",Int(r*255),Int(g*255),Int(b*255))
        }
        func pathData(_ path:CGPath)->String {
            var result=""
            func point(_ p:CGPoint)->String {n(p.x)+" "+n(p.y)}
            path.applyWithBlock { element in
                switch element.pointee.type {
                case .moveToPoint: result+="M "+point(element.pointee.points[0])+" "
                case .addLineToPoint: result+="L "+point(element.pointee.points[0])+" "
                case .addQuadCurveToPoint: result+="Q "+point(element.pointee.points[0])+" "+point(element.pointee.points[1])+" "
                case .addCurveToPoint: result+="C "+point(element.pointee.points[0])+" "+point(element.pointee.points[1])+" "+point(element.pointee.points[2])+" "
                case .closeSubpath: result+="Z "
                @unknown default: break
                }
            }
            return result
        }
        func requiresPixels(_ object:DrawingObject)->Bool {
            if object.objectVisible==false{return false}
            if object.advancedAffine != nil && object.vectorRegion==nil{return true}
            if ["erase","blend","stamp","image","text"].contains(object.kind) {return true}
            if object.kind=="stroke",object.shape=="brush-v2" || object.advancedBrush != nil{return true}
            if object.rotation != 0 || object.scaleX != 1 || object.scaleY != 1 || object.skewX != 0 || object.skewY != 0 {return true}
            return object.kind=="stroke" && (object.toolId.hasPrefix("texture.") || ["pencil.charcoal","pencil.sketch","paint.oil","paint.watercolour","paint.gouache","ink.brush","ink.calligraphy","ink.dip"].contains(object.toolId))
        }
        var defs="", body=document.transparentPaper==true ? "":"<rect width=\"\(n(s.width))\" height=\"\(n(s.height))\" fill=\"\(colour(document.background,effect:"none"))\"/>"
        let material=paperMaterial(document)
        if document.transparentPaper != true,document.paperTexture,let bytes=material.pngData() {
            let w=n(material.size.width),h=n(material.size.height)
            defs+="<pattern id=\"paper\" width=\"\(w)\" height=\"\(h)\" patternUnits=\"userSpaceOnUse\"><image width=\"\(w)\" height=\"\(h)\" href=\"data:image/png;base64,\(bytes.base64EncodedString())\"/></pattern>"
            body+="<rect width=\"\(n(s.width))\" height=\"\(n(s.height))\" fill=\"url(#paper)\"/>"
        }
        var gradientIndex=0, layerIndex=0
        for layer in frame.layers where layer.visible && layer.opacity>0 {
            layerIndex+=1
            var maskAttribute=""
            if !layer.mask.isEmpty {
                let id="layer-mask-"+String(layerIndex)
                let points=layer.mask.map{let p=canvasPoint($0,size:s);return n(p.x)+","+n(p.y)}.joined(separator:" ")
                defs+="<clipPath id=\"\(id)\"><polygon points=\"\(points)\"/></clipPath>"
                maskAttribute=" clip-path=\"url(#\(id))\""
            }
            let blend=["multiply","screen","overlay","darken","lighten"].contains(layer.blendMode) ? layer.blendMode:"normal"
            body+="<g aria-label=\"\(xml(layer.name))\" opacity=\"\(clamp(layer.opacity,0,1))\" style=\"mix-blend-mode:\(blend)\"\(maskAttribute)>"
            if layer.rasterMaskBase64 != nil || (layer.effect ?? "none") != "none" || heavyEffects(layer) || layer.advancedDiagramGraph != nil || layer.objects.contains(where:requiresPixels) {
                let raw=renderLayerImage(layer,size:s,pixelScale:1)
                let image:UIImage
                if let mask=layer.rasterMaskBase64 {
                    guard let masked=maskedRaster(raw,base64:mask,size:s) else{throw RenderError.encodingFailed}
                    image=masked
                }else{image=raw}
                guard let data=image.pngData() else {throw RenderError.encodingFailed}
                body+="<image width=\"\(n(s.width))\" height=\"\(n(s.height))\" href=\"data:image/png;base64,\(data.base64EncodedString())\"/>"
            } else {
                for object in layer.objects where object.objectVisible != false {
                    if let region=object.vectorRegion,let style=object.advancedVectorStyle{
                        if let m=object.advancedAffine{
                            let w=Double(s.width),h=Double(s.height)
                            body+="<g transform=\"matrix(\(m.a) \(m.b*h/w) \(m.c*w/h) \(m.d) \(m.tx*w) \(m.ty*h))\">"
                        }
                        if let fill=style.fillColor,let stroke=style.strokeColor,style.fillOpacity>0,style.strokeOpacity>0,style.strokeWidth>0,region.contours.allSatisfy({$0.closed}){
                            let path=EditableSvgCurves.encode(region.contours,width:Double(s.width),height:Double(s.height)),alpha=object.opacity*style.opacity
                            let dash=style.dash.isEmpty ? "":" stroke-dasharray=\"\(style.dash.map{String($0)}.joined(separator:" "))\""
                            body+="<path aria-label=\"\(xml(style.shapeLabel))\" d=\"\(path)\" fill=\"\(colour(fill,effect:object.effect))\" fill-rule=\"\(style.fillRule ?? "evenodd")\" fill-opacity=\"\(alpha*style.fillOpacity)\" stroke=\"\(colour(stroke,effect:object.effect))\" stroke-opacity=\"\(alpha*style.strokeOpacity)\" stroke-width=\"\(style.strokeWidth)\" stroke-linecap=\"\(style.lineCap)\" stroke-linejoin=\"\(style.lineJoin)\"\(dash)/>"
                            if object.advancedAffine != nil{body+="</g>"};continue
                        }
                        if let fill=style.fillColor,style.fillOpacity>0,region.contours.contains(where:{$0.closed}){
                            let path=EditableSvgCurves.encode(region.contours.filter{$0.closed},width:Double(s.width),height:Double(s.height));let alpha=object.opacity*style.opacity*style.fillOpacity
                            body+="<path aria-label=\"\(xml(style.shapeLabel))\" d=\"\(path)\" fill=\"\(colour(fill,effect:object.effect))\" fill-rule=\"\(style.fillRule ?? "evenodd")\" fill-opacity=\"\(alpha)\"/>"
                        }
                        if let stroke=style.strokeColor,style.strokeOpacity>0,style.strokeWidth>0{
                            let path=EditableSvgCurves.encode(region.contours,width:Double(s.width),height:Double(s.height));let alpha=object.opacity*style.opacity*style.strokeOpacity
                            let dash=style.dash.isEmpty ? "":" stroke-dasharray=\"\(style.dash.map{String($0)}.joined(separator:" "))\""
                            body+="<path aria-label=\"\(xml(style.shapeLabel))\" d=\"\(path)\" fill=\"none\" stroke=\"\(colour(stroke,effect:object.effect))\" stroke-width=\"\(style.strokeWidth)\" stroke-opacity=\"\(alpha)\" stroke-linecap=\"\(style.lineCap)\" stroke-linejoin=\"\(style.lineJoin)\"\(dash)/>"
                        };if object.advancedAffine != nil{body+="</g>"};continue
                    }
                    let pts=object.points.map{canvasPoint($0,size:s)}
                    let color=colour(object.color,effect:object.effect)
                    let alpha=CGFloat(clamp(object.opacity,0,1)), base=CGFloat(max(0.5,object.size))
                    switch object.kind {
                    case "shape","fill":
                        let rect=object.shape=="canvas" ? CGRect(origin:.zero,size:s):objectRect(object,size:s)
                        let path=pathData(shapePath(object.shape,pts:pts,bounds:rect))
                        if object.kind=="fill" {body+="<path d=\"\(path)\" fill=\"\(color)\" opacity=\"\(n(alpha))\"/>"}
                        else {body+="<path d=\"\(path)\" fill=\"none\" stroke=\"\(color)\" stroke-width=\"\(n(base))\" stroke-linecap=\"round\" stroke-linejoin=\"round\" opacity=\"\(n(alpha))\"/>"}
                    case "gradient":
                        guard let start=pts.first,let finish=pts.last,start != finish else {continue}
                        gradientIndex+=1;let id="gradient"+String(gradientIndex)
                        defs+="<linearGradient id=\"\(id)\" gradientUnits=\"userSpaceOnUse\" x1=\"\(n(start.x))\" y1=\"\(n(start.y))\" x2=\"\(n(finish.x))\" y2=\"\(n(finish.y))\"><stop offset=\"0\" stop-color=\"\(color)\"/><stop offset=\"1\" stop-color=\"\(colour(object.secondaryColor,effect:object.effect))\"/></linearGradient>"
                        body+="<rect width=\"\(n(s.width))\" height=\"\(n(s.height))\" fill=\"url(#\(id))\" opacity=\"\(n(alpha))\"/>"
                    case "stroke","path":
                        guard let first=pts.first else {continue}
                        let tool=object.toolId
                        let opacity=alpha*(tool.hasPrefix("pencil.") ? 0.86:1)
                        func width(_ index:Int)->CGFloat {
                            let p=object.points[index],pressure=CGFloat(clamp(p.pressure,0.05,1)),tilt=CGFloat(clamp(p.tilt,0,1))
                            var nib:CGFloat=1
                            if tool=="pencil.mechanical" || tool=="ink.fine"{nib=0.65}
                            else if tool=="ink.calligraphy"{nib=0.55+0.6*tilt}
                            else if tool=="pencil.graphite"{nib=0.75+0.5*tilt}
                            return max(0.5,base*nib*(0.22+0.78*pressure))
                        }
                        if object.kind=="path",(object.shape=="svg-fill" || object.shape.hasPrefix("svg-stroke")) {
                            let p=CGMutablePath();p.move(to:first);for point in pts.dropFirst(){p.addLine(to:point)}
                            if object.shape=="svg-fill"{p.closeSubpath()}
                            let d=pathData(p)
                            if object.shape=="svg-fill"{body+="<path d=\"\(d)\" fill=\"\(color)\" opacity=\"\(n(alpha))\"/>"}
                            else{
                                let parts=object.shape.split(separator:"-").map(String.init)
                                let cap=parts.count==4 && ["butt","round","square"].contains(parts[2]) ? parts[2]:"round"
                                let join=parts.count==4 && ["miter","round","bevel"].contains(parts[3]) ? parts[3]:"round"
                                body+="<path d=\"\(d)\" fill=\"none\" stroke=\"\(color)\" stroke-width=\"\(n(base))\" stroke-linecap=\"\(cap)\" stroke-linejoin=\"\(join)\" opacity=\"\(n(alpha))\"/>"
                            }
                        }else if object.kind=="path",pts.count>1 {
                            let path=pathData(vectorPath(pts,curved:tool=="path.curve"))
                            body+="<path d=\"\(path)\" fill=\"none\" stroke=\"\(color)\" stroke-width=\"\(n(width(0)))\" opacity=\"\(n(opacity))\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
                        } else {
                            if pts.count>1 {
                                for i in 1..<pts.count {let a=pts[i-1],b=pts[i]
                                    body+="<line x1=\"\(n(a.x))\" y1=\"\(n(a.y))\" x2=\"\(n(b.x))\" y2=\"\(n(b.y))\" stroke=\"\(color)\" stroke-width=\"\(n((width(i-1)+width(i))/2))\" stroke-linecap=\"round\" opacity=\"\(n(opacity))\"/>"
                                }
                            }
                            if let last=pts.last{body+="<circle cx=\"\(n(last.x))\" cy=\"\(n(last.y))\" r=\"\(n(width(pts.count-1)/2))\" fill=\"\(color)\" opacity=\"\(n(opacity))\"/>"}
                        }
                    default:break
                    }
                }
            }
            body+="</g>"
        }
        let result="<?xml version=\"1.0\" encoding=\"UTF-8\"?><svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(n(s.width))\" height=\"\(n(s.height))\" viewBox=\"0 0 \(n(s.width)) \(n(s.height))\"><title>\(xml(document.title))</title><defs>\(defs)</defs>\(body)</svg>"
        return Data(result.utf8)
    }
}
