import Foundation
import CoreGraphics
import ImageIO
import UIKit

/// Actual native media preparation; commit only through the engine CAS transaction.
/// The caller runs this on a background worker. No other layer is rasterized.
enum AdvancedRasterWarpMedia{
    private static func objectFor(_ document:DrawingDocument,_ id:String)throws->DrawingObject{
        let matches=document.activeFrame.layers.flatMap{l in l.objects.filter{$0.id==id}.map{(l,$0)}}
        guard matches.count==1 else{throw DrawingGeometryError.invalid("Select one existing editable image")}
        let(layer,obj)=matches[0]
        guard layer.visible,!layer.locked else{throw DrawingGeometryError.invalid("Unlock and show the image's layer before warping")}
        guard obj.kind=="image",obj.shape != "region-cut",obj.imageBase64 != nil,obj.isValid else{throw DrawingGeometryError.invalid("Select an editable raster image or lift a pixel selection first")}
        return obj
    }
    private static func source(_ object:DrawingObject)throws->(CGImageSource,Int,Int){
        guard let raw=object.imageBase64,let bytes=Data(base64Encoded:raw),(24...2*1024*1024).contains(bytes.count),
              let src=CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              let properties=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w=(properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,let h=(properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              (1...2048).contains(w),(1...2048).contains(h)else{throw DrawingGeometryError.invalid("Raster warp supports valid images up to 2048 px per side")}
        return(src,w,h)
    }
    static func dimensions(document:DrawingDocument,objectId:String)throws->(width:Int,height:Int){
        let(_,w,h)=try source(objectFor(document,objectId));return(w,h)
    }
    /// Preview the same bounded raw pixels and coordinate space as prepare.
    /// Decoded here on the background worker, never lazily decoded by SwiftUI.
    static func preview(document:DrawingDocument,objectId:String)throws->(width:Int,height:Int,image:CGImage){
        let(src,w,h)=try source(objectFor(document,objectId))
        guard let cg=CGImageSourceCreateImageAtIndex(src,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),cg.width==w,cg.height==h else{throw DrawingGeometryError.invalid("Image could not be decoded")}
        return(w,h,cg)
    }
    private static func argb(_ cg:CGImage,_ w:Int,_ h:Int)throws->[UInt32]{
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let ok=bytes.withUnsafeMutableBytes{raw->Bool in
            guard let ptr=raw.baseAddress,let context=CGContext(data:ptr,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue)else{return false}
            context.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true
        }
        guard ok else{throw DrawingGeometryError.invalid("Image pixels could not be decoded")}
        var pixels=[UInt32](repeating:0,count:w*h)
        for i in pixels.indices{let j=i*4,a=UInt32(bytes[j+3]);if a>0{func c(_ v:UInt8)->UInt32{min(255,(UInt32(v)*255+a/2)/a)};pixels[i]=(a<<24)|(c(bytes[j])<<16)|(c(bytes[j+1])<<8)|c(bytes[j+2])}}
        return pixels
    }
    private static func png(_ pixels:[UInt32],_ w:Int,_ h:Int)throws->Data{
        var bytes=[UInt8](repeating:0,count:pixels.count*4)
        for i in pixels.indices{let p=pixels[i],j=i*4;bytes[j]=UInt8((p>>16)&255);bytes[j+1]=UInt8((p>>8)&255);bytes[j+2]=UInt8(p&255);bytes[j+3]=UInt8((p>>24)&255)}
        guard let provider=CGDataProvider(data:Data(bytes) as CFData),let cg=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue|CGBitmapInfo.byteOrder32Big.rawValue),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)else{throw DrawingGeometryError.invalid("PNG encoding failed")}
        let data=NSMutableData()
        guard let destination=CGImageDestinationCreateWithData(data as CFMutableData,"public.png" as CFString,1,nil)else{throw DrawingGeometryError.invalid("PNG encoding failed")}
        CGImageDestinationAddImage(destination,cg,nil)
        guard CGImageDestinationFinalize(destination),data.length<=2*1024*1024 else{throw DrawingGeometryError.invalid("Warp output exceeds the 2 MiB editable image budget; reduce source dimensions")}
        return data as Data
    }
    static func prepare(document:DrawingDocument,objectId:String,mode:String,points:[GeometryPoint]=[],columns:Int=2,rows:Int=2,
                        center:GeometryPoint?=nil,delta:GeometryPoint?=nil,radius:Double=24,strength:Double=1)throws->AdvancedRasterWarpResult{
        let original=try objectFor(document,objectId), (src,w,h)=try source(original)
        func inside(_ p:GeometryPoint)->Bool{p.valid && (0...Double(w)).contains(p.x) && (0...Double(h)).contains(p.y)}
        guard ["perspective","distort","mesh","liquify"].contains(mode)else{throw DrawingGeometryError.invalid("Unsupported raster warp mode")}
        guard points.allSatisfy(inside)else{throw DrawingGeometryError.invalid("Keep control points within source image; the editable object retains its bounds")}
        if mode=="liquify"{guard let center,inside(center),delta != nil else{throw DrawingGeometryError.invalid("Choose the actual liquify centre and drag")}}
        guard let cg=CGImageSourceCreateImageAtIndex(src,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),cg.width==w,cg.height==h else{throw DrawingGeometryError.invalid("Image could not be decoded")}
        let pixels=try argb(cg,w,h),result:[UInt32]
        switch mode{
        case "perspective","distort":result=try AdvancedRasterWarp.perspective(pixels:pixels,width:w,height:h,quad:points)
        case "mesh":result=try AdvancedRasterWarp.mesh(pixels:pixels,width:w,height:h,columns:columns,rows:rows,points:points)
        default:result=try AdvancedRasterWarp.liquify(pixels:pixels,width:w,height:h,center:center!,delta:delta!,radius:radius,strength:strength)
        }
        guard result != pixels else{throw DrawingGeometryError.invalid("No pixel changes; adjust the warp controls first")}
        guard result.contains(where:{$0>>24 != 0})else{throw DrawingGeometryError.invalid("Warp would erase all visible pixels; adjust controls")}
        let encoded=try png(result,w,h).base64EncodedString();var candidate=original;candidate.imageBase64=encoded
        guard candidate.isValid else{throw DrawingGeometryError.invalid("Warp output is not a valid editable image")}
        return .init(objectId:objectId,original:original,pngBase64:encoded)
    }
}
