import Foundation

/// Stored ZIP entries are already PNG-compressed. Write real CRCs, offsets and a central directory
/// incrementally; no fake renamed archive and no unbounded collection of frame PNGs.
public final class AdvancedAnimationZipWriter{
    public enum ZipError:LocalizedError{case invalid(String);public var errorDescription:String?{switch self{case .invalid(let s):return s}}}
    private struct Entry{let name:Data;let crc,size,offset:UInt32}
    private let file:FileHandle
    private var entries=[Entry](),offset:UInt64=0
    private var finished=false
    private let cap:UInt64=128*1024*1024
    public init(url:URL)throws{
        guard url.isFileURL,!FileManager.default.fileExists(atPath:url.path),FileManager.default.createFile(atPath:url.path,contents:nil)else{throw ZipError.invalid("Could not create private PNG sequence.")}
        file=try FileHandle(forWritingTo:url)
    }
    deinit{try? file.close()}
    private func u16(_ n:UInt16,_ data:inout Data){data.append(UInt8(n&255));data.append(UInt8(n>>8))}
    private func u32(_ n:UInt32,_ data:inout Data){u16(UInt16(n&65535),&data);u16(UInt16(n>>16),&data)}
    private func write(_ data:Data)throws{guard offset+UInt64(data.count)<=cap else{throw ZipError.invalid("PNG sequence exceeds the 128 MiB private file budget.")};try file.write(contentsOf:data);offset+=UInt64(data.count)}
    private func crc32(_ data:Data)->UInt32{
        let table=(0..<256).map{i->UInt32 in var n=UInt32(i);for _ in 0..<8{n=(n>>1)^((n&1)==1 ? 0xedb88320:0)};return n}
        var crc:UInt32=0xffffffff;for b in data{crc=(crc>>8)^table[Int((crc^UInt32(b))&255)]};return crc^0xffffffff
    }
    public func append(name:String,bytes:Data)throws{
        let n=Data(name.utf8);guard !finished,!n.isEmpty,n.count<=255,!name.contains("/"),!name.contains("\\"),name != ".",name != "..",!entries.contains(where:{$0.name==n}),entries.count<7202,
              bytes.count<=Int(UInt32.max),offset<=UInt64(UInt32.max)else{throw ZipError.invalid("Invalid PNG sequence entry.")}
        let e=Entry(name:n,crc:crc32(bytes),size:UInt32(bytes.count),offset:UInt32(offset));var head=Data()
        u32(0x04034b50,&head);u16(20,&head);u16(0x0800,&head);u16(0,&head);u16(0,&head);u16(0x0021,&head)
        u32(e.crc,&head);u32(e.size,&head);u32(e.size,&head);u16(UInt16(n.count),&head);u16(0,&head);head.append(n)
        try write(head);try write(bytes);entries.append(e)
    }
    public func finish()throws{
        guard !finished,!entries.isEmpty else{throw ZipError.invalid("PNG sequence has no entries or is already finalized.")}
        let start=UInt32(offset)
        for e in entries{var h=Data()
            u32(0x02014b50,&h);u16(20,&h);u16(20,&h);u16(0x0800,&h);u16(0,&h);u16(0,&h);u16(0x0021,&h)
            u32(e.crc,&h);u32(e.size,&h);u32(e.size,&h);u16(UInt16(e.name.count),&h);u16(0,&h);u16(0,&h);u16(0,&h);u16(0,&h);u32(0,&h);u32(e.offset,&h);h.append(e.name);try write(h)}
        let size=UInt32(offset)-start;var end=Data()
        u32(0x06054b50,&end);u16(0,&end);u16(0,&end);u16(UInt16(entries.count),&end);u16(UInt16(entries.count),&end);u32(size,&end);u32(start,&end);u16(0,&end)
        try write(end);try file.synchronize();try file.close();finished=true
    }
}
