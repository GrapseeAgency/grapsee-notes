import Foundation

public struct AdvancedImageOperationResult:Sendable{
    public let documentId,frameId,objectId:String
    public let original:DrawingObject
    public let pngBase64:String
    public let topLeft,bottomRight:DrawingPoint?
    public let cropAffine:AdvancedAffine?
    public let resetLegacyTransform:Bool
    public init(documentId:String,frameId:String,objectId:String,original:DrawingObject,pngBase64:String,topLeft:DrawingPoint?=nil,bottomRight:DrawingPoint?=nil,cropAffine:AdvancedAffine?=nil,resetLegacyTransform:Bool=false){
        self.documentId=documentId;self.frameId=frameId;self.objectId=objectId;self.original=original;self.pngBase64=pngBase64;self.topLeft=topLeft;self.bottomRight=bottomRight;self.cropAffine=cropAffine;self.resetLegacyTransform=resetLegacyTransform}
}
public struct AdvancedPreparedImageOperation:Sendable{
    public let raster:AdvancedRasterResult
    public let topLeft,bottomRight:DrawingPoint?
    public let cropAffine:AdvancedAffine?
    public let resetLegacyTransform:Bool
    public init(raster:AdvancedRasterResult,topLeft:DrawingPoint?=nil,bottomRight:DrawingPoint?=nil,cropAffine:AdvancedAffine?=nil,resetLegacyTransform:Bool=false){
        self.raster=raster;self.topLeft=topLeft;self.bottomRight=bottomRight;self.cropAffine=cropAffine;self.resetLegacyTransform=resetLegacyTransform}
}
public enum AdvancedImageOperations{
    public enum ImageError:LocalizedError{case invalid(String);public var errorDescription:String?{switch self{case .invalid(let s):return s}}}
    public static func sourceObject(document:DrawingDocument,id:String,operation:String)throws->DrawingObject{
        let frame=document.activeFrame,matches=document.activeFrame.layers.flatMap{l in l.objects.filter{$0.id==id}.map{(l,$0)}}
        guard matches.count==1 else{throw ImageError.invalid("Select one editable image or lifted pixel region.")}
        let(layer,o)=matches[0]
        guard AdvancedLayerTree.visible(layer,frame:frame),!AdvancedLayerTree.locked(layer,frame:frame),o.objectVisible != false else{throw ImageError.invalid("Unlock and show the image and its layer group first.")}
        guard o.kind=="image",o.shape != "region-cut",o.imageBase64 != nil,o.isValid else{throw ImageError.invalid("Select a valid editable image first.")}
        if layer.alphaLock==true&&["crop","upscale","remove"].contains(operation){throw ImageError.invalid("Turn off Alpha Lock before changing image geometry or alpha.")}
        return o
    }
    public static func sourceAffine(document:DrawingDocument,object:DrawingObject)throws->AdvancedAffine{
        guard let a=object.points.first,let b=object.points.last else{throw ImageError.invalid("Invalid image bounds.")}
        let pivot=GeometryPoint(x:(a.x+b.x)*Double(document.width)*0.5,y:(a.y+b.y)*Double(document.height)*0.5)
        let local=try AdvancedAffine.physical(width:document.width,height:document.height,translation:GeometryPoint(x:0,y:0),
            scaleX:object.scaleX,scaleY:object.scaleY,rotation:object.rotation,skewX:object.skewX,skewY:object.skewY,pivot:pivot)
        let result=(object.advancedAffine ?? AdvancedAffine()).after(local)
        guard result.isValid else{throw ImageError.invalid("Image transform exceeds the supported affine range.")};return result
    }
    public static func sourceMask(document:DrawingDocument,object:DrawingObject,width:Int,height:Int,selection:DrawingRasterSelection)throws->[Int]{
        guard (1...2048).contains(width),(1...2048).contains(height),selection.isValid,let a=object.points.first,let b=object.points.last else{throw ImageError.invalid("Invalid source dimensions or raster selection.")}
        let transform=try sourceAffine(document:document,object:object)
        func alpha(_ x:Int,_ y:Int)->Double{(0..<selection.width).contains(x)&&(0..<selection.height).contains(y) ? Double(selection.pixels[y*selection.width+x]>>24):0}
        var result=Array(repeating:0,count:width*height)
        for i in result.indices{let px=a.x+(b.x-a.x)*(Double(i%width)+0.5)/Double(width),py=a.y+(b.y-a.y)*(Double(i/width)+0.5)/Double(height)
            let q=transform.map(DrawingPoint(x:px,y:py)),sx=q.x*Double(selection.width)-0.5,sy=q.y*Double(selection.height)-0.5
            if sx < -1||sx>Double(selection.width)||sy < -1||sy>Double(selection.height){continue}
            let x=Int(floor(sx)),y=Int(floor(sy)),fx=sx-Double(x),fy=sy-Double(y)
            let top=alpha(x,y)*(1-fx)+alpha(x+1,y)*fx,bottom=alpha(x,y+1)*(1-fx)+alpha(x+1,y+1)*fx
            result[i]=max(0,min(255,Int((top*(1-fy)+bottom*fy).rounded())))}
        return result
    }
    public static func prepare(document:DrawingDocument,objectId:String,pixels:[UInt32],width:Int,height:Int,operation:String,cropRect:GeometryRect?=nil,
        selection:DrawingRasterSelection?=nil,center:GeometryPoint?=nil,radius:Double=24,strength:Double=0.5)throws->AdvancedPreparedImageOperation{
        guard (1...2048).contains(width),(1...2048).contains(height),pixels.count==width*height else{throw ImageError.invalid("Image supports up to 2048 pixels per side.")}
        guard ["crop","upscale","restore","remove","dodge","burn"].contains(operation),strength.isFinite,(0...1).contains(strength)else{throw ImageError.invalid("Unsupported operation or invalid strength.")}
        let o=try sourceObject(document:document,id:objectId,operation:operation)
        if operation=="crop"{
            guard let r=cropRect,r.x.isFinite,r.y.isFinite,r.width.isFinite,r.height.isFinite,r.x>=0,r.y>=0,r.width>=1,r.height>=1,r.x+r.width<=Double(width),r.y+r.height<=Double(height)
            else{throw ImageError.invalid("Crop rectangle must remain inside the original image.")}
            let x=Int(floor(r.x)),y=Int(floor(r.y)),right=Int(ceil(r.x+r.width)),bottom=Int(ceil(r.y+r.height)),cw=right-x,ch=bottom-y
            guard cw<width||ch<height else{throw ImageError.invalid("Choose a smaller crop rectangle.")}
            var out:[UInt32]=[]
            out.reserveCapacity(cw*ch)
            for row in 0..<ch{
                let rowStart=(y+row)*width+x
                for column in 0..<cw{out.append(pixels[rowStart+column])}
            }
            guard out.contains(where:{$0>>24 != 0})else{throw ImageError.invalid("Crop would contain no visible pixels.")}
            let a=o.points.first!,b=o.points.last!
            func point(_ px:Int,_ py:Int)->DrawingPoint{.init(x:a.x+(b.x-a.x)*Double(px)/Double(width),y:a.y+(b.y-a.y)*Double(py)/Double(height))}
            let affine=try sourceAffine(document:document,object:o)
            return .init(raster:.init(width:cw,height:ch,pixels:out),topLeft:point(x,y),bottomRight:point(right,bottom),cropAffine:affine==AdvancedAffine() ? nil:affine,resetLegacyTransform:true)
        }
        if operation=="upscale"{guard let out=AdvancedMaterialEffects.upscale2x(pixels:pixels,width:width,height:height)else{throw ImageError.invalid("2× Upscale supports original images up to 1024 pixels per side.")};return .init(raster:out)}
        let mask=try selection.map{try sourceMask(document:document,object:o,width:width,height:height,selection:$0)}
        if selection != nil,mask?.contains(where:{$0>0}) != true{throw ImageError.invalid("The raster selection does not intersect the selected image.")}
        if operation=="remove"{
            guard let mask else{throw ImageError.invalid("Select the actual pixels to repair first.")}
            guard let out=AdvancedMaterialEffects.removeSelected(pixels:pixels,width:width,height:height,mask:mask)else{throw ImageError.invalid("Choose a smaller bounded repair region with surrounding source pixels.")}
            guard out.pixels != pixels else{throw ImageError.invalid("No selected pixel change.")};return .init(raster:out)}
        guard strength>0 else{throw ImageError.invalid("Increase adjustment strength first.")}
        var out=pixels
        func mixPixel(_ a:UInt32,_ b:UInt32,_ t:Double)->UInt32{
            func ch(_ sh:Int)->UInt32{let x=Double((a>>sh)&255),y=Double((b>>sh)&255);return UInt32(max(0,min(255,(x+(y-x)*t).rounded())))}
            return (a&0xff000000)|(ch(16)<<16)|(ch(8)<<8)|ch(0)}
        if operation=="restore"{
            guard DrawingLearnedDenoise.apply(pixels:&out,width:width,height:height,amount:strength)else{throw ImageError.invalid("Learned Restore supports bounded image sizes.")}
            if let mask{for i in out.indices{out[i]=mixPixel(pixels[i],out[i],Double(mask[i])/255)}}
        }else{
            guard center != nil||mask != nil else{throw ImageError.invalid("Paint a local centre or select actual pixels first.")}
            if let center{guard center.x.isFinite,center.y.isFinite,(0...Double(width)).contains(center.x),(0...Double(height)).contains(center.y),radius.isFinite,(1...2048).contains(radius)else{throw ImageError.invalid("Choose an in-image brush centre and valid radius.")}}
            let target:UInt32=operation=="dodge" ? 0x00ffffff:0
            for i in out.indices{if out[i]>>24==0{continue};let spatial:Double
                if let center{let dx=Double(i%width)+0.5-center.x,dy=Double(i/width)+0.5-center.y;let q=max(0,min(1,1-hypot(dx,dy)/radius));spatial=q*q}else{spatial=1}
                let t=strength*spatial*(mask.map{Double($0[i])/255} ?? 1);out[i]=mixPixel(pixels[i],target,t)}
        }
        guard out != pixels else{throw ImageError.invalid("No actual image pixel change; adjust the region or strength.")}
        return .init(raster:.init(width:width,height:height,pixels:out))
    }
}
