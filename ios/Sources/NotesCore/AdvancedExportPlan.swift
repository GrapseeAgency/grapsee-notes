import Foundation

/// Exact preflight for the native export routes. The plan does not create a
/// file or destination; the caller must verify actual encoded dimensions.
public struct AdvancedExportPlan:Equatable,Sendable{
    public enum PlanError:LocalizedError{
        case invalid(String)
        public var errorDescription:String?{switch self{case .invalid(let reason):return reason}}
    }
    public let width,height:Int
    public let encodedWidth,encodedHeight:Int
    public let rendererMaximumSide:Int
    public let frames:Int?
    public static func make(format:String,sourceWidth:Int,sourceHeight:Int,requestedWidth:Int,requestedHeight:Int,preserveLayers:Bool,
                            legacyFrameCount:Int,timelineSampleCount:Int?,hasTimeline:Bool,layerCount:Int,webmAvailable:Bool=false)throws->Self{
        let w=requestedWidth,h=requestedHeight,side=max(w,h)
        guard (1...4096).contains(sourceWidth),(1...4096).contains(sourceHeight),(1...4096).contains(w),(1...4096).contains(h)
        else{throw PlanError.invalid("Choose output dimensions from 1 to 4096 pixels per side.")}
        let ordinary=Self(width:w,height:h,encodedWidth:w,encodedHeight:h,rendererMaximumSide:side,frames:nil)
        switch format{
        case "png","jpg","svg","pdf":return ordinary
        case "gdraw":
            guard w==sourceWidth,h==sourceHeight else{throw PlanError.invalid("Editable Grapsee projects preserve the original dimensions.")}
            return ordinary
        case "psd":
            guard DrawingLayeredPsdCodec.validCanvas(w,h) else{throw PlanError.invalid("PSD supports up to 4096 px per side and six megapixels. Choose a smaller flattened size or resize the editable document.")}
            if preserveLayers{
                guard w==sourceWidth,h==sourceHeight,(1...24).contains(layerCount)else{throw PlanError.invalid("Editable PSD keeps original dimensions and supports 1–24 actual layers.")}
            }
            return ordinary
        case "gif","mp4","webm","png-sequence":
            guard format != "webm" || webmAvailable else{throw PlanError.invalid("WebM requires a linked and available native encoder.")}
            guard (64...2048).contains(side) else{throw PlanError.invalid("Choose an animation export size from 64 to 2048 pixels on its longest side.")}
            if !hasTimeline{
                guard format=="gif",w==sourceWidth,h==sourceHeight,legacyFrameCount>0 else{throw PlanError.invalid("Create an actual timeline for MP4/PNG sequence. Frame GIF export preserves the original canvas dimensions.")}
                guard Int64(w)*Int64(h)*Int64(legacyFrameCount)<=24_000_000 else{throw PlanError.invalid("GIF exceeds 24 million total frame pixels. Resize the drawing or use fewer frames.")}
                return Self(width:w,height:h,encodedWidth:w,encodedHeight:h,rendererMaximumSide:side,frames:legacyFrameCount)
            }
            guard let count=timelineSampleCount,count>0,count<=(format=="gif" ? 120:7200)else{throw PlanError.invalid("Timeline sample limit exceeded. Choose lower FPS or a shorter timeline.")}
            // Render at the explicit requested aspect-preserving dimensions,
            // never silently stretch or upsample the source document.
            let factor=Double(side)/Double(max(sourceWidth,sourceHeight))
            let idealW=Double(sourceWidth)*factor,idealH=Double(sourceHeight)*factor
            guard w<=sourceWidth,h<=sourceHeight,abs(Double(w)-idealW)<1.01,abs(Double(h)-idealH)<1.01 else{
                throw PlanError.invalid("Animation keeps the original aspect ratio and cannot upscale. Choose an explicit fit size.")
            }
            let video=format=="mp4" || format=="webm"
            let ew=video ? (w+1)/2*2:w,eh=video ? (h+1)/2*2:h
            guard Int64(ew)*Int64(eh)*Int64(count)<=(format=="gif" ? 24_000_000:120_000_000)else{throw PlanError.invalid("Animation exceeds its total pixel budget. Choose a smaller size, lower FPS or shorter timeline.")}
            return Self(width:w,height:h,encodedWidth:ew,encodedHeight:eh,rendererMaximumSide:side,frames:count)
        default:throw PlanError.invalid("This output format has no supported native encoder.")
        }
    }
}
