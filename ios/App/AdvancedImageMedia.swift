import Foundation
import CoreGraphics
import ImageIO
import UIKit

/// Actual native decode/encode around the independent image operation kernel.
enum AdvancedImageMedia{
    private static func source(_ document:DrawingDocument,_ id:String,_ operation:String)throws->(DrawingObject,CGImageSource,Int,Int){
        let o=try AdvancedImageOperations.sourceObject(document:document,id:id,operation:operation)
        guard let raw=o.imageBase64,let bytes=Data(base64Encoded:raw),(24...2097152).contains(bytes.count),
              let src=CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              let p=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w=(p[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,let h=(p[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              (1...2048).contains(w),(1...2048).contains(h)else{throw AdvancedImageOperations.ImageError.invalid("Editable image operation requires a valid source up to 2048 pixels per side.")}
        return(o,src,w,h)
    }
    static func dimensions(document:DrawingDocument,objectId:String)throws->(width:Int,height:Int){let(_,_,w,h)=try source(document,objectId,"inspect");return(w,h)}
    /// Exact current source for the actual selected operation, not a metadata
    /// probe. Eagerly decode the original bytes with the same ImageIO path and
    /// raw pixel dimensions used by prepare; never re-encode or mutate them.
    static func operationPreview(document:DrawingDocument,objectId:String,operation:String)throws->(width:Int,height:Int,bytes:Data){
        let(object,src,w,h)=try source(document,objectId,operation)
        guard let raw=object.imageBase64,let bytes=Data(base64Encoded:raw),
            let decoded=CGImageSourceCreateImageAtIndex(src,0,[kCGImageSourceShouldCache:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
            decoded.width==w,decoded.height==h else{
            throw AdvancedImageOperations.ImageError.invalid("The selected image could not be decoded for this operation.")
        }
        return(w,h,bytes)
    }
    private static func argb(_ cg:CGImage,_ w:Int,_ h:Int)throws->[UInt32]{
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let ok=bytes.withUnsafeMutableBytes{raw->Bool in
            guard let ptr=raw.baseAddress,let ctx=CGContext(data:ptr,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue)else{return false}
            ctx.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true}
        guard ok else{throw AdvancedImageOperations.ImageError.invalid("Source image pixels could not be decoded.")}
        var pixels=[UInt32](repeating:0,count:w*h)
        for i in pixels.indices{let j=i*4,a=UInt32(bytes[j+3]);if a>0{func c(_ v:UInt8)->UInt32{min(255,(UInt32(v)*255+a/2)/a)};pixels[i]=(a<<24)|(c(bytes[j])<<16)|(c(bytes[j+1])<<8)|c(bytes[j+2])}}
        return pixels
    }
    private static func png(_ r:AdvancedRasterResult)throws->Data{
        var rgba=[UInt8](repeating:0,count:r.pixels.count*4)
        for i in r.pixels.indices{let p=r.pixels[i],j=i*4;rgba[j]=UInt8((p>>16)&255);rgba[j+1]=UInt8((p>>8)&255);rgba[j+2]=UInt8(p&255);rgba[j+3]=UInt8(p>>24)}
        guard let provider=CGDataProvider(data:Data(rgba) as CFData),let cg=CGImage(width:r.width,height:r.height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:r.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue|CGBitmapInfo.byteOrder32Big.rawValue),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)else{throw AdvancedImageOperations.ImageError.invalid("PNG encoding failed.")}
        let data=NSMutableData()
        guard let dest=CGImageDestinationCreateWithData(data as CFMutableData,"public.png" as CFString,1,nil)else{throw AdvancedImageOperations.ImageError.invalid("PNG encoding failed.")}
        CGImageDestinationAddImage(dest,cg,nil)
        guard CGImageDestinationFinalize(dest),data.length<=2097152 else{throw AdvancedImageOperations.ImageError.invalid("Result exceeds the 2 MiB editable image budget. Choose a smaller crop or source.")}
        return data as Data
    }
    static func prepare(document:DrawingDocument,objectId:String,operation:String,cropRect:GeometryRect?=nil,selection:DrawingRasterSelection?=nil,
        center:GeometryPoint?=nil,radius:Double=24,strength:Double=0.5)throws->AdvancedImageOperationResult{
        let(o,src,w,h)=try source(document,objectId,operation)
        guard let cg=CGImageSourceCreateImageAtIndex(src,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),cg.width==w,cg.height==h else{throw AdvancedImageOperations.ImageError.invalid("Image could not be decoded.")}
        let pixels=try argb(cg,w,h),r=try AdvancedImageOperations.prepare(document:document,objectId:objectId,pixels:pixels,width:w,height:h,
            operation:operation,cropRect:cropRect,selection:selection,center:center,radius:radius,strength:strength)
        let encoded=try png(r.raster).base64EncodedString()
        var candidate=o;candidate.imageBase64=encoded
        if let a=r.topLeft,let b=r.bottomRight{candidate.points=[a,b]}
        if r.resetLegacyTransform{candidate.rotation=0;candidate.scaleX=1;candidate.scaleY=1;candidate.skewX=0;candidate.skewY=0;candidate.advancedAffine=r.cropAffine}
        candidate.liftOrigin=nil
        guard candidate.isValid else{throw AdvancedImageOperations.ImageError.invalid("Operation did not produce a valid editable image.")}
        return .init(documentId:document.id,frameId:document.activeFrameId,objectId:objectId,original:o,pngBase64:encoded,topLeft:r.topLeft,bottomRight:r.bottomRight,cropAffine:r.cropAffine,resetLegacyTransform:r.resetLegacyTransform)
    }
}
