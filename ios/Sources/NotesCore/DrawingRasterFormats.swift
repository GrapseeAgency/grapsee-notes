import Foundation
import CZlib

/// Straight-alpha interleaved 8-bit RGBA, not a UIKit image or a fake raster.
struct DrawingRgbaRaster: Equatable, Sendable {
    let width: Int
    let height: Int
    let rgba: Data
    var isValid: Bool {
        (1...4096).contains(width) && (1...4096).contains(height) &&
        width * height <= 16 * 1024 * 1024 && rgba.count == width * height * 4
    }
}

enum DrawingRasterFormatError: LocalizedError {
    case malformed, unsupported, tooLarge
    var errorDescription: String? {
        switch self {
        case .malformed: return "The PSD composite image is incomplete or invalid."
        case .unsupported: return "Only flattened Photoshop PSD version 1, 8-bit RGB/RGBA with Raw, PackBits or ZIP compression is supported."
        case .tooLarge: return "The PSD dimensions or file size exceed the drawing limit."
        }
    }
}

/// Genuine Photoshop PSD version 1 flattened composite import/export.
/// Layer/mask sections are skipped after validating their bounds; this is
/// explicitly not a layered Photoshop import or a claim to support CMYK,
/// 16/32-bit pixels. ZIP RGB8 composites are limited to six megapixels.
enum DrawingPsdCodec {
    private struct Reader {
        let bytes: [UInt8]
        var pos = 0
        var remaining: Int { bytes.count - pos }
        mutating func byte() throws -> Int {
            guard pos < bytes.count else { throw DrawingRasterFormatError.malformed }
            defer { pos += 1 }
            return Int(bytes[pos])
        }
        mutating func u16() throws -> Int { try (byte() << 8) | byte() }
        mutating func u32() throws -> Int { try (byte() << 24) | (byte() << 16) | (byte() << 8) | byte() }
        mutating func take(_ n: Int) throws -> ArraySlice<UInt8> {
            guard n >= 0, n <= remaining else { throw DrawingRasterFormatError.malformed }
            defer { pos += n }
            return bytes[pos..<(pos+n)]
        }
        mutating func skip(_ n:Int)throws {
            guard n>=0,n<=remaining else{throw DrawingRasterFormatError.malformed}
            pos+=n
        }
    }
    /// One complete, bounded RGB8 zlib member. Prediction restarts at each
    /// scanline, not merely at each channel. Data must consume exactly the member.
    static func inflatePlane(_ input:[UInt8],width:Int,rows:Int,predicted:Bool)throws->[UInt8]{
        guard width>=0,rows>=0,width<=4096,rows<=16384,input.count>0,input.count<=80*1024*1024 else {throw DrawingRasterFormatError.malformed}
        let n=width*rows;guard n<=24*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        var out=[UInt8](repeating:0,count:max(1,n))
        let ok=input.withUnsafeBufferPointer{src in out.withUnsafeMutableBufferPointer{dest in
            grapsee_psd_inflate_exact(src.baseAddress,UInt32(src.count),dest.baseAddress,UInt32(n))}}
        guard ok != 0 else{throw DrawingRasterFormatError.malformed}
        if n==0{return []}
        if predicted && width>1{for y in 0..<rows{for x in 1..<width{let i=y*width+x;out[i] = out[i] &+ out[i-1]}}}
        return out
    }
    static func decode(_ data: Data) throws -> DrawingRgbaRaster {
        guard data.count>=26,data.count<=80*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        var r=Reader(bytes:Array(data))
        guard try Array(r.take(4)) == [56,66,80,83] else{throw DrawingRasterFormatError.malformed}
        guard try r.u16()==1 else{throw DrawingRasterFormatError.unsupported}
        guard try r.take(6).allSatisfy({$0==0}) else{throw DrawingRasterFormatError.malformed}
        let channels=try r.u16(),h=try r.u32(),w=try r.u32(),depth=try r.u16(),mode=try r.u16()
        guard (3...4).contains(channels),depth==8,mode==3 else{throw DrawingRasterFormatError.unsupported}
        guard (1...4096).contains(w),(1...4096).contains(h),w*h<=16*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        for _ in 0..<3 {let size=try r.u32();try r.skip(size)}
        let compression=try r.u16()
        guard (0...3).contains(compression) else{throw DrawingRasterFormatError.unsupported}
        let pixels=w*h
        guard compression<2 || pixels<=6*1024*1024 else{throw DrawingRasterFormatError.tooLarge}
        var rgba=[UInt8](repeating:0,count:pixels*4)
        for i in 0..<pixels {rgba[i*4+3]=255}
        if compression==0{
            guard r.remaining==pixels*channels else{throw DrawingRasterFormatError.malformed}
            for channel in 0..<channels {for i in 0..<pixels {rgba[i*4+channel]=UInt8(try r.byte())}}
        }else if compression>=2{
            let planar=try inflatePlane(Array(r.take(r.remaining)),width:w,rows:h*channels,predicted:compression==3)
            for c in 0..<channels{for i in 0..<pixels{rgba[i*4+c]=planar[c*pixels+i]}}
        }else{
            var counts=[Int]();counts.reserveCapacity(channels*h)
            for _ in 0..<(channels*h){counts.append(try r.u16())}
            for channel in 0..<channels{for y in 0..<h{
                let row=Array(try r.take(counts[channel*h+y]))
                var input=0,x=0
                while input<row.count{
                    let code=Int(Int8(bitPattern:row[input]));input+=1
                    if code>=0 {
                        let n=code+1
                        guard input+n<=row.count,x+n<=w else{throw DrawingRasterFormatError.malformed}
                        for _ in 0..<n{rgba[(y*w+x)*4+channel]=row[input];input+=1;x+=1}
                    }else if code>=(-127){
                        let n=1-code
                        guard input<row.count,x+n<=w else{throw DrawingRasterFormatError.malformed}
                        let value=row[input];input+=1
                        for _ in 0..<n{rgba[(y*w+x)*4+channel]=value;x+=1}
                    } // -128 no-op
                }
                guard x==w else{throw DrawingRasterFormatError.malformed}
            }}
            guard r.remaining==0 else{throw DrawingRasterFormatError.malformed}
        }
        return DrawingRgbaRaster(width:w,height:h,rgba:Data(rgba))
    }

    static func encode(_ raster: DrawingRgbaRaster) throws -> Data{
        guard raster.isValid else{throw DrawingRasterFormatError.tooLarge}
        let pixels=raster.width*raster.height
        var result=Data();result.reserveCapacity(40+pixels*4)
        func u16(_ v:Int){result.append(UInt8((v>>8)&255));result.append(UInt8(v&255))}
        func u32(_ v:Int){for shift in [24,16,8,0]{result.append(UInt8((v>>shift)&255))}}
        result.append(contentsOf:[56,66,80,83]);u16(1);result.append(contentsOf:[0,0,0,0,0,0])
        u16(4);u32(raster.height);u32(raster.width);u16(8);u16(3)
        for _ in 0..<3{u32(0)};u16(0)
        raster.rgba.withUnsafeBytes{raw in
            let source=raw.bindMemory(to:UInt8.self)
            var plane=[UInt8](repeating:0,count:pixels)
            for channel in 0..<4{
                for i in 0..<pixels{plane[i]=source[i*4+channel]}
                result.append(contentsOf:plane)
            }
        }
        return result
    }
}
