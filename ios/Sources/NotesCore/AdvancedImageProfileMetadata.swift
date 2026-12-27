import Foundation

/// Insert or remove the actual ICC payload without re-encoding raster pixels.
/// Input is the app's own encoded PNG/JPEG. The PNG iCCP deflate stream uses
/// RFC1950 stored blocks; JPEG uses ordered ICC_PROFILE APP2 chunks.
public enum AdvancedImageProfileMetadata {
    public enum MetadataError:LocalizedError{
        case invalid
        public var errorDescription:String?{"The encoded image or ICC color profile is invalid."}
    }
    private static let maxImage=128*1024*1024,maxProfile=4*1024*1024
    private static let signature:[UInt8]=[137,80,78,71,13,10,26,10]
    private static let jpegICCPrefix=Data("ICC_PROFILE\0".utf8)
    private static func checkedProfile(_ profile:Data?)throws->Data?{
        guard let profile else{return nil}
        guard (128...maxProfile).contains(profile.count),readU32(profile,0)==UInt32(profile.count),
              profile[36..<40]==Data("acsp".utf8)else{throw MetadataError.invalid}
        return profile
    }
    public static func png(_ data:Data,profile:Data?)throws->Data{
        let profile=try checkedProfile(profile)
        guard data.count>=33,data.count<=maxImage,data.prefix(8)==Data(signature)else{throw MetadataError.invalid}
        var output=Data(signature),pos=8,seenHeader=false,seenEnd=false
        while pos+12<=data.count{
            let size=Int(readU32(data,pos));guard size<=maxImage,pos+12+size<=data.count else{throw MetadataError.invalid}
            let type=String(bytes:data[(pos+4)..<(pos+8)],encoding:.ascii)
            if !seenHeader{
                guard type=="IHDR",size==13 else{throw MetadataError.invalid}
                output.append(data[pos..<(pos+size+12)]);seenHeader=true
                if let profile{
                    var payload=Data("sRGB".utf8);payload.append(0);payload.append(0);payload.append(zlibStored(profile))
                    output.append(chunk("iCCP",payload:payload))
                }
            }else if type != "iCCP" && (profile==nil || type != "sRGB"){
                output.append(data[pos..<(pos+size+12)])
            }
            pos+=size+12
            if type=="IEND"{guard size==0,pos==data.count else{throw MetadataError.invalid};seenEnd=true;break}
        }
        guard seenHeader,seenEnd,output.count<=maxImage else{throw MetadataError.invalid}
        return output
    }
    public static func jpeg(_ data:Data,profile:Data?)throws->Data{
        let profile=try checkedProfile(profile)
        guard data.count>=4,data.count<=maxImage,data.prefix(2)==Data([0xff,0xd8]),data.suffix(2)==Data([0xff,0xd9]) else{throw MetadataError.invalid}
        var output=Data([0xff,0xd8]),pos=2,inserted=false
        func addICC(){if !inserted{if let profile{output.append(jpegICC(profile))};inserted=true}}
        while pos<data.count{
            let start=pos
            guard data[pos]==0xff else{throw MetadataError.invalid}
            while pos<data.count,data[pos]==0xff{pos+=1}
            guard pos<data.count else{throw MetadataError.invalid}
            let marker=data[pos];pos+=1
            guard marker != 0,marker != 0xd8 else{throw MetadataError.invalid}
            if marker != 0xe0{addICC()}
            if marker==0xda{output.append(data[start..<data.count]);guard output.count<=maxImage else{throw MetadataError.invalid};return output}
            guard marker != 0xd9 else{throw MetadataError.invalid}
            if marker==0x01 || (0xd0...0xd7).contains(marker){output.append(data[start..<pos]);continue}
            guard pos+2<=data.count else{throw MetadataError.invalid}
            let length=Int(data[pos])*256+Int(data[pos+1]),end=pos+length
            guard length>=2,end<=data.count else{throw MetadataError.invalid}
            let isICC=marker==0xe2 && length>=2+jpegICCPrefix.count && data[(pos+2)..<(pos+2+jpegICCPrefix.count)]==jpegICCPrefix
            if !isICC{output.append(data[start..<end])}
            pos=end
        }
        throw MetadataError.invalid
    }
    private static func jpegICC(_ profile:Data)->Data{
        let maxChunk=65519
        let count=(profile.count+maxChunk-1)/maxChunk
        var output=Data()
        for i in 0..<count{
            let begin=i*maxChunk,end=min(profile.count,begin+maxChunk)
            let length=2+jpegICCPrefix.count+2+end-begin
            output.append(contentsOf:[0xff,0xe2,UInt8(length>>8),UInt8(length&255)])
            output.append(jpegICCPrefix);output.append(UInt8(i+1));output.append(UInt8(count));output.append(profile[begin..<end])
        }
        return output
    }
    private static func readU32(_ data:Data,_ p:Int)->UInt32{
        UInt32(data[p])<<24 | UInt32(data[p+1])<<16 | UInt32(data[p+2])<<8 | UInt32(data[p+3])
    }
    private static func u32(_ value:UInt32)->Data{Data([UInt8(value>>24),UInt8((value>>16)&255),UInt8((value>>8)&255),UInt8(value&255)])}
    private static func chunk(_ type:String,payload:Data)->Data{
        var bytes=Data(type.utf8);bytes.append(payload)
        var crc:UInt32=0xffffffff
        for byte in bytes{crc ^= UInt32(byte);for _ in 0..<8{crc=(crc>>1)^((crc&1)==1 ? 0xedb88320:0)}}
        var out=u32(UInt32(payload.count));out.append(bytes);out.append(u32(crc^0xffffffff));return out
    }
    private static func zlibStored(_ bytes:Data)->Data{
        var out=Data([0x78,0x01]),p=0,a:UInt32=1,b:UInt32=0
        while p<bytes.count{
            let count=min(65535,bytes.count-p),n=UInt16(count),inverse = ~n
            out.append(p+count==bytes.count ? 1:0)
            out.append(contentsOf:[UInt8(n&255),UInt8(n>>8),UInt8(inverse&255),UInt8(inverse>>8)])
            out.append(bytes[p..<(p+count)]);p+=count
        }
        for byte in bytes{a=(a+UInt32(byte))%65521;b=(b+a)%65521}
        out.append(u32(b<<16|a))
        return out
    }
}
