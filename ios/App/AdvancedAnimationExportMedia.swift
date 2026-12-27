import Foundation
import UIKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import AVFoundation
import CoreVideo
#if canImport(GrapseeWebM)
import GrapseeWebM
#endif

struct AdvancedAnimationExportReceipt:Sendable{
    let url:URL
    let format:String
    let width,height,frames,sourceDurationMs,encodedDurationMs:Int
    let note:String
}
/// Native animation file encoding on an isolated export worker. Renderer must be the real evaluated
/// DrawingStudioRenderer with onion disabled. No network, no user file mutation before success.
enum AdvancedAnimationExportMedia{
    enum ExportError:LocalizedError{case invalid(String);var errorDescription:String?{switch self{case .invalid(let s):return s}}}
    static let maxFileBytes=128*1024*1024
    #if canImport(GrapseeWebM)
    static let availableVideoFormats=["mp4","webm"]
    #else
    static let availableVideoFormats=["mp4"] // Only offer an encoder that is actually linked.
    #endif
    static func export(document:DrawingDocument,state:AdvancedAnimationState,format:String,maximumSide:Int,destination:URL,
        progress:@escaping @Sendable(Double)->Void={_ in},renderer:@escaping @Sendable(DrawingDocument,AdvancedAnimationState,String,Int,Int)throws->UIImage)async throws->AdvancedAnimationExportReceipt{
        if format=="gif"||format=="png-sequence"{
            let task=Task.detached(priority:.userInitiated){try stillSequence(document:document,state:state,format:format,maximumSide:maximumSide,destination:destination,progress:progress,renderer:renderer)}
            return try await withTaskCancellationHandler(operation:{try await task.value},onCancel:{task.cancel()})
        }
        #if canImport(GrapseeWebM)
        if format=="webm"{
            let task=Task.detached(priority:.userInitiated){try webm(document:document,state:state,maximumSide:maximumSide,destination:destination,progress:progress,renderer:renderer)}
            return try await withTaskCancellationHandler(operation:{try await task.value},onCancel:{task.cancel()})
        }
        #endif
        guard format=="mp4" else{throw ExportError.invalid("WebM encoding is not available on this iPhone route. Choose native MP4, GIF or PNG sequence.")}
        return try await video(document:document,state:state,maximumSide:maximumSide,destination:destination,progress:progress,renderer:renderer)
    }
    private static func plan(_ document:DrawingDocument,_ state:AdvancedAnimationState,_ format:String,_ maximumSide:Int,_ destination:URL)throws->[AdvancedExportSample]{
        guard document.isValid,state.isValid,(64...2048).contains(maximumSide),destination.isFileURL,!FileManager.default.fileExists(atPath:destination.path)else{throw ExportError.invalid("Choose a valid animation, explicit export size and new private filename.")}
        guard let samples=state.exportSamples(maxFrames:format=="gif" ? 120:7200),!samples.isEmpty else{throw ExportError.invalid(format=="gif" ? "GIF supports up to 120 rendered samples. Select lower FPS or a shorter animation.":"Animation exceeds 7200 samples.")}
        return samples
    }
    private static func temporary(_ destination:URL,_ ext:String)->URL{
        destination.deletingLastPathComponent().appendingPathComponent(".grapsee-animation-"+UUID().uuidString).appendingPathExtension(ext)
    }
    private static func dimensions(_ document:DrawingDocument,_ state:AdvancedAnimationState,_ s:AdvancedExportSample,_ maximumSide:Int,
        _ renderer:(DrawingDocument,AdvancedAnimationState,String,Int,Int)throws->UIImage)throws->(Int,Int){
        try autoreleasepool{guard let cg=try renderer(document,state,s.sceneId,s.sceneTimeMs,maximumSide).cgImage,(1...maximumSide).contains(cg.width),(1...maximumSide).contains(cg.height)else{throw ExportError.invalid("Native renderer returned invalid export dimensions.")};return(cg.width,cg.height)}
    }
    private static func image(_ document:DrawingDocument,_ state:AdvancedAnimationState,_ s:AdvancedExportSample,_ maximumSide:Int,_ w:Int,_ h:Int,
        _ renderer:(DrawingDocument,AdvancedAnimationState,String,Int,Int)throws->UIImage)throws->UIImage{
        try Task.checkCancellation();let image=try renderer(document,state,s.sceneId,s.sceneTimeMs,maximumSide)
        guard let cg=image.cgImage,cg.width==w,cg.height==h else{throw ExportError.invalid("Rendered frames returned inconsistent dimensions.")};return image
    }
    private static func size(_ url:URL)throws->Int{let a=try FileManager.default.attributesOfItem(atPath:url.path);return (a[.size] as? NSNumber)?.intValue ?? 0}
    private static func finish(_ tmp:URL,_ destination:URL)throws{
        try Task.checkCancellation();let bytes=try size(tmp);guard bytes>0,bytes<=maxFileBytes,!FileManager.default.fileExists(atPath:destination.path)else{throw ExportError.invalid("Export file is too large or the destination already exists.")}
        try FileManager.default.moveItem(at:tmp,to:destination)
    }
    private static func stillSequence(document:DrawingDocument,state:AdvancedAnimationState,format:String,maximumSide:Int,destination:URL,
        progress:@escaping @Sendable(Double)->Void,renderer:@escaping @Sendable(DrawingDocument,AdvancedAnimationState,String,Int,Int)throws->UIImage)throws->AdvancedAnimationExportReceipt{
        let samples=try plan(document,state,format,maximumSide,destination),total=samples.reduce(0){$0+$1.durationMs}
        let(w,h)=try dimensions(document,state,samples[0],maximumSide,renderer)
        guard Int64(w)*Int64(h)*Int64(samples.count)<=(format=="gif" ? 24_000_000:120_000_000)else{throw ExportError.invalid("Export exceeds the bounded pixel budget. Choose smaller dimensions or a shorter timeline.")}
        let tmp=temporary(destination,format=="gif" ? "gif":"zip");defer{try? FileManager.default.removeItem(at:tmp)}
        var encoded=total;progress(0)
        if format=="gif"{
            guard let dst=CGImageDestinationCreateWithURL(tmp as CFURL,UTType.gif.identifier as CFString,samples.count,nil)else{throw ExportError.invalid("GIF encoder unavailable.")}
            CGImageDestinationSetProperties(dst,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
            var rounded=0
            for(i,s) in samples.enumerated(){try autoreleasepool{
                let frame=try image(document,state,s,maximumSide,w,h,renderer);guard let cg=frame.cgImage else{throw ExportError.invalid("Missing rendered GIF frame.")}
                let end=max(rounded+10,((s.globalTimeMs+s.durationMs+5)/10)*10),seconds=Double(end-rounded)/1000
                let props=[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:seconds,kCGImagePropertyGIFUnclampedDelayTime:seconds]] as CFDictionary
                CGImageDestinationAddImage(dst,cg,props);rounded=end}
                progress(Double(i+1)/Double(samples.count)*0.9)}
            guard CGImageDestinationFinalize(dst),let src=CGImageSourceCreateWithURL(tmp as CFURL,nil),CGImageSourceGetCount(src)==samples.count else{throw ExportError.invalid("GIF file could not be verified.")}
            var actual=0
            for i in 0..<samples.count{
                guard let meta=CGImageSourceCopyPropertiesAtIndex(src,i,nil) as? [CFString:Any],let gif=meta[kCGImagePropertyGIFDictionary] as? [CFString:Any],
                      let delay=(gif[kCGImagePropertyGIFUnclampedDelayTime] ?? gif[kCGImagePropertyGIFDelayTime]) as? NSNumber else{throw ExportError.invalid("GIF timing metadata missing.")}
                actual+=Int((delay.doubleValue*1000).rounded())}
            guard abs(actual-rounded)<=10*samples.count else{throw ExportError.invalid("Encoded GIF timing differs from the requested timeline.")};encoded=actual
        }else{
            let zip=try AdvancedAnimationZipWriter(url:tmp);var manifest=[[String:Any]]()
            for(i,s) in samples.enumerated(){try autoreleasepool{
                let f=try image(document,state,s,maximumSide,w,h,renderer);guard let bytes=f.pngData()else{throw ExportError.invalid("PNG encoding failed.")}
                let name=String(format:"frame-%05d.png",i+1);try zip.append(name:name,bytes:bytes)
                manifest.append(["file":name,"sceneId":s.sceneId,"frameId":s.frameId,"sceneTimeMs":s.sceneTimeMs,"globalTimeMs":s.globalTimeMs,"durationMs":s.durationMs])}
                progress(Double(i+1)/Double(samples.count)*0.95)}
            try zip.append(name:"timeline.json",bytes:JSONSerialization.data(withJSONObject:["format":"grapsee-animation-png-sequence","width":w,"height":h,"fps":state.fps,"durationMs":total,"frames":manifest],options:[.prettyPrinted,.sortedKeys]));try zip.finish()
        }
        try finish(tmp,destination);progress(1)
        return .init(url:destination,format:format,width:w,height:h,frames:samples.count,sourceDurationMs:total,encodedDurationMs:encoded,
                     note:format=="gif" ? "GIF stores centisecond delays.":"Contains every PNG and exact timeline.json durations.")
    }
    #if canImport(GrapseeWebM)
    private static func webm(document:DrawingDocument,state:AdvancedAnimationState,maximumSide:Int,destination:URL,
        progress:@escaping @Sendable(Double)->Void,renderer:@escaping @Sendable(DrawingDocument,AdvancedAnimationState,String,Int,Int)throws->UIImage)throws->AdvancedAnimationExportReceipt{
        let samples=try plan(document,state,"webm",maximumSide,destination),total=samples.reduce(0){$0+$1.durationMs}
        let(sw,sh)=try dimensions(document,state,samples[0],maximumSide,renderer),w=(sw+1)/2*2,h=(sh+1)/2*2
        guard Int64(w)*Int64(h)*Int64(samples.count)<=120_000_000 else{throw ExportError.invalid("WebM exceeds the bounded export pixel budget.")}
        let tmp=temporary(destination,"webm");defer{try? FileManager.default.removeItem(at:tmp)}
        let hex=UInt32(document.background.dropFirst(),radix:16) ?? 0
        let kbps=max(300,min(16000,w*h*state.fps*18/100_000))
        var problem=[CChar](repeating:0,count:256)
        let encoder=tmp.path.withCString{path in problem.withUnsafeMutableBufferPointer{buffer in
            grapsee_webm_open(path,Int32(w),Int32(h),Int32(state.fps),Int32(kbps),Int32(total),hex,buffer.baseAddress,buffer.count)
        }}
        guard let encoder else{throw ExportError.invalid(problem.withUnsafeBufferPointer{String(cString:$0.baseAddress!)})}
        defer{grapsee_webm_close(encoder)}
        let matte=CGColor(red:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
        progress(0)
        for(i,s) in samples.enumerated(){try autoreleasepool{
            let f=try image(document,state,s,maximumSide,sw,sh,renderer)
            guard let cg=f.cgImage else{throw ExportError.invalid("Missing rendered WebM frame.")}
            var pixels=[UInt32](repeating:0,count:w*h)
            let drawn=pixels.withUnsafeMutableBytes{bytes -> Bool in
                guard let ctx=CGContext(data:bytes.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)else{return false}
                ctx.setFillColor(matte);ctx.fill(CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));ctx.draw(cg,in:CGRect(x:0,y:CGFloat(h-sh),width:CGFloat(sw),height:CGFloat(sh)));return true
            }
            guard drawn else{throw ExportError.invalid("Unable to allocate WebM pixel buffer.")}
            let ok=pixels.withUnsafeBufferPointer{grapsee_webm_frame(encoder,$0.baseAddress,$0.count,Int32(s.globalTimeMs),Int32(s.durationMs))}
            guard ok != 0 else{throw ExportError.invalid(String(cString:grapsee_webm_error(encoder)))}
        };progress(Double(i+1)/Double(samples.count)*0.95)}
        try Task.checkCancellation()
        guard grapsee_webm_finish(encoder) != 0 else{throw ExportError.invalid(String(cString:grapsee_webm_error(encoder)))}
        try finish(tmp,destination);progress(1)
        return .init(url:destination,format:"webm",width:w,height:h,frames:samples.count,sourceDurationMs:total,encodedDurationMs:total,note:"Actual offline VP8 WebM, millisecond sample timing; transparent paper uses the drawing background. Odd dimensions are padded by at most one pixel.")
    }
    #endif
    private static func video(document:DrawingDocument,state:AdvancedAnimationState,maximumSide:Int,destination:URL,
        progress:@escaping @Sendable(Double)->Void,renderer:@escaping @Sendable(DrawingDocument,AdvancedAnimationState,String,Int,Int)throws->UIImage)async throws->AdvancedAnimationExportReceipt{
        let samples=try plan(document,state,"mp4",maximumSide,destination),total=samples.reduce(0){$0+$1.durationMs},(sw,sh)=try dimensions(document,state,samples[0],maximumSide,renderer)
        let w=(sw+1)/2*2,h=(sh+1)/2*2
        guard Int64(w)*Int64(h)*Int64(samples.count)<=120_000_000 else{throw ExportError.invalid("Export exceeds the bounded pixel budget. Choose smaller dimensions or a shorter animation.")}
        let tmp=temporary(destination,"mp4");defer{try? FileManager.default.removeItem(at:tmp)}
        let writer=try AVAssetWriter(outputURL:tmp,fileType:.mp4)
        let bitrate=max(300_000,min(16_000_000,w*h*state.fps*18/100))
        let videoSettings:[String:Any]=[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:w,AVVideoHeightKey:h,
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:bitrate,AVVideoExpectedSourceFrameRateKey:state.fps,AVVideoMaxKeyFrameIntervalKey:state.fps,AVVideoAllowFrameReorderingKey:false]]
        guard writer.canApply(outputSettings:videoSettings,forMediaType:.video)else{throw ExportError.invalid("Native H.264 encoder does not support this size.")}
        let input=AVAssetWriterInput(mediaType:.video,outputSettings:videoSettings);input.expectsMediaDataInRealTime=false
        guard writer.canAdd(input)else{throw ExportError.invalid("Native H.264 input unavailable.")}
        writer.add(input)
        let adapt=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h,kCVPixelBufferCGImageCompatibilityKey as String:true,kCVPixelBufferCGBitmapContextCompatibilityKey as String:true])
        guard writer.startWriting()else{throw writer.error ?? ExportError.invalid("Native video encoder could not start.")}
        writer.startSession(atSourceTime:.zero)
        let hex=UInt32(document.background.dropFirst(),radix:16) ?? 0
        let matte=CGColor(red:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
        do{
            progress(0)
            for(i,s) in samples.enumerated(){
                let deadline=Date().addingTimeInterval(30)
                while !input.isReadyForMoreMediaData{try Task.checkCancellation();guard writer.status == .writing,Date()<deadline else{throw writer.error ?? ExportError.invalid("Native video input did not become ready.")};try await Task.sleep(nanoseconds:10_000_000)}
                try autoreleasepool{
                    let f=try image(document,state,s,maximumSide,sw,sh,renderer)
                    guard let cg=f.cgImage,let pool=adapt.pixelBufferPool else{throw ExportError.invalid("Native video pixel buffer unavailable.")}
                    var buffer:CVPixelBuffer?;guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault,pool,&buffer)==kCVReturnSuccess,let buffer else{throw ExportError.invalid("Unable to allocate video frame.")}
                    guard CVPixelBufferLockBaseAddress(buffer,[])==kCVReturnSuccess else{throw ExportError.invalid("Unable to lock native video buffer.")}
                    do{
                        defer{CVPixelBufferUnlockBaseAddress(buffer,[])}
                        guard let data=CVPixelBufferGetBaseAddress(buffer),let ctx=CGContext(data:data,width:w,height:h,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(buffer),space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)else{throw ExportError.invalid("Unable to render native video frame.")}
                        ctx.setFillColor(matte);ctx.fill(CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)))
                        ctx.draw(cg,in:CGRect(x:0,y:CGFloat(h-sh),width:CGFloat(sw),height:CGFloat(sh)))
                    }
                    guard adapt.append(buffer,withPresentationTime:CMTime(value:Int64(s.globalTimeMs),timescale:1000))else{throw writer.error ?? ExportError.invalid("Native encoder rejected frame.")}
                }
                let bytes=(try? size(tmp)) ?? 0;guard bytes<=maxFileBytes else{throw ExportError.invalid("Video exceeds the private file budget.")}
                progress(Double(i+1)/Double(samples.count)*0.9)
            }
            try Task.checkCancellation()
            writer.endSession(atSourceTime:CMTime(value:Int64(total),timescale:1000));input.markAsFinished()
            await withCheckedContinuation{(continuation:CheckedContinuation<Void,Never>) in writer.finishWriting{continuation.resume()}}
            guard writer.status == .completed else{throw writer.error ?? ExportError.invalid("Native video encoder did not finish.")}
            let asset=AVURLAsset(url:tmp),duration=try await asset.load(.duration),tracks=try await asset.loadTracks(withMediaType:.video)
            guard let track=tracks.first else{throw ExportError.invalid("Encoded MP4 has no video track.")}
            let actualSize=try await track.load(.naturalSize),seconds=CMTimeGetSeconds(duration)
            guard seconds.isFinite,abs(actualSize.width-CGFloat(w))<1,abs(actualSize.height-CGFloat(h))<1 else{throw ExportError.invalid("Encoded video dimensions or duration could not be verified.")}
            let actual=Int((seconds*1000).rounded());guard abs(actual-total)<=max(120,2000/state.fps)else{throw ExportError.invalid("Encoded video duration differs from the timeline.")}
            try finish(tmp,destination);progress(1)
            return .init(url:destination,format:"mp4",width:w,height:h,frames:samples.count,sourceDurationMs:total,encodedDurationMs:actual,note:"Native H.264 video is opaque. Transparent paper uses the drawing background; odd dimensions are padded by at most one pixel.")
        }catch{writer.cancelWriting();throw error}
    }
}
