import Foundation
import AVFoundation
import CoreMedia
import CryptoKit

// Independent actual encoded file verification, not a rendering fallback.
struct Receipt:Encodable {
    let name:String,sha256:String,bytes:Int,width:Int,height:Int,frames:Int
    let fps:Double,duration:Double
}
let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let url=folder.appendingPathComponent("diagnostic-real-export.mp4")
let bytes=try Data(contentsOf:url)
guard bytes.count>1024 else{fatalError("Actual native file missing/empty")}
let asset=AVURLAsset(url:url)
let videos=asset.tracks(withMediaType:.video)
guard videos.count==1,asset.tracks(withMediaType:.audio).isEmpty,let track=videos.first else{fatalError("Expected one genuine silent drawing video track")}
let width=Int(abs(track.naturalSize.width).rounded()),height=Int(abs(track.naturalSize.height).rounded())
let fps=Double(track.nominalFrameRate),duration=CMTimeGetSeconds(asset.duration)
guard width==1920,height==1080,fps.isFinite,abs(fps-15)<0.1,duration.isFinite,abs(duration-10.0/15.0)<0.075 else{
    fatalError("Actual native video geometry/timing mismatch \(width)x\(height), \(fps)fps, \(duration)s")
}
let reader=try AVAssetReader(asset:asset)
let output=AVAssetReaderTrackOutput(track:track,outputSettings:nil)
guard reader.canAdd(output)else{fatalError("Actual native encoded sample reader unavailable")}
reader.add(output)
guard reader.startReading()else{fatalError("Actual native file cannot be read")}
var count=0
while let sample=output.copyNextSampleBuffer(){guard CMSampleBufferGetNumSamples(sample)>0 else{fatalError("Empty native video sample")};count += CMSampleBufferGetNumSamples(sample)}
guard reader.status == .completed,count==10 else{fatalError("Actual encoded video sample count \(count), reader status \(reader.status)")}
let sha=SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
let result=Receipt(name:url.lastPathComponent,sha256:sha,bytes:bytes.count,width:width,height:height,frames:count,fps:fps,duration:duration)
try JSONEncoder().encode(result).write(to:folder.appendingPathComponent("diagnostic-drawing-export-validation.json"),options:.withoutOverwriting)
print("Actual native AVFoundation MP4 1920x1080, 15fps, 10 samples, silent, sha=\(sha)")
