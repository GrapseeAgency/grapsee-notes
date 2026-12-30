import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// An absent private file is not equivalent to a corrupt entry. Open the
/// actual regular leaf without following symlinks and verify the same
/// descriptor's length. Preserve existing per-store limits; notebooks and
/// drafts are not given a new arbitrary user-content limit.
func readPrivateRegularFile(_ url:URL, maximumBytes:Int=Int.max)throws->Data? {
    guard url.isFileURL,maximumBytes>0,!url.path.utf8.contains(0) else{throw NotesError.unreadable}
    let descriptor=url.path.withCString{open($0,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)}
    if descriptor<0 {
        if errno==ENOENT{return nil}
        throw NotesError.unreadable
    }
    let handle=FileHandle(fileDescriptor:descriptor,closeOnDealloc:true)
    defer{try? handle.close()}
    var info=stat()
    guard fstat(descriptor,&info)==0,(info.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG),
          info.st_size>0,UInt64(info.st_size)<=UInt64(maximumBytes) else{throw NotesError.unreadable}
    let size=Int(info.st_size)
    var bytes=Data()
    while bytes.count<size {
        guard let chunk=try handle.read(upToCount:min(65536,size-bytes.count)),!chunk.isEmpty,
              chunk.count<=size-bytes.count else{throw NotesError.unreadable}
        bytes.append(chunk)
    }
    if let extra=try handle.read(upToCount:1),!extra.isEmpty{throw NotesError.unreadable}
    return bytes
}

/// Foundation's JSON decoder may accept duplicate names and silently choose
/// one value. Validate the actual UTF-8 bytes with unique decoded keys,
/// conforming syntax and finite parser depth before the schema decoder can
/// authorize overwriting a saved local document.
func validateStrictPrivateJSON(_ bytes:Data)throws {
    try bytes.withUnsafeBytes{raw in
        var syntax=PrivateJSONSyntax(bytes:raw.bindMemory(to:UInt8.self))
        try syntax.validate()
    }
}

private struct PrivateJSONSyntax {
    let bytes:UnsafeBufferPointer<UInt8>
    private var index=0
    private let maximumDepth=64
    init(bytes:UnsafeBufferPointer<UInt8>){self.bytes=bytes}
    private var next:UInt8? {index<bytes.count ? bytes[index] : nil}

    mutating func validate()throws{
        space()
        try object(0)
        space()
        guard index==bytes.count else{throw NotesError.invalidDocument}
    }
    private mutating func space(){while let n=next,(n==9 || n==10 || n==13 || n==32){index+=1}}
    private mutating func take(_ byte:UInt8)->Bool {guard next==byte else{return false};index+=1;return true}
    private mutating func expect(_ byte:UInt8)throws {guard take(byte) else{throw NotesError.invalidDocument}}
    private func depth(_ level:Int)throws {guard level<=maximumDepth else{throw NotesError.invalidDocument}}

    private mutating func object(_ level:Int)throws {
        try depth(level);try expect(123);space()
        if take(125){return}
        var keys=Set<Data>()
        while true {
            let key=try string(captureKey:true)
            guard let key,keys.insert(key).inserted else{throw NotesError.invalidDocument}
            space();try expect(58)
            try value(level+1);space()
            if take(125){return}
            try expect(44);space()
        }
    }

    private mutating func array(_ level:Int)throws {
        try depth(level);try expect(91);space()
        if take(93){return}
        while true {
            try value(level+1);space()
            if take(93){return}
            try expect(44);space()
        }
    }

    private mutating func value(_ level:Int)throws {
        try depth(level);space()
        guard let n=next else{throw NotesError.invalidDocument}
        switch n {
        case 123:try object(level)
        case 91:try array(level)
        case 34:_=try string(captureKey:false)
        case 116:try literal([116,114,117,101])
        case 102:try literal([102,97,108,115,101])
        case 110:try literal([110,117,108,108])
        case 45,48...57:try number()
        default:throw NotesError.invalidDocument
        }
    }

    private mutating func literal(_ value:[UInt8])throws {for byte in value{try expect(byte)}}
    private mutating func digits()throws {
        let start=index
        while let n=next,(48...57).contains(n){index+=1}
        guard index>start else{throw NotesError.invalidDocument}
    }
    private mutating func number()throws {
        _=take(45)
        if !take(48){
            guard let n=next,(49...57).contains(n) else{throw NotesError.invalidDocument}
            try digits()
        }
        if take(46){try digits()}
        if take(101)||take(69){
            if !take(43){_=take(45)}
            try digits()
        }
    }

    /// Large body and base64 values are checked without copying or decoding
    /// another whole string. Only object names are decoded for identity.
    private mutating func string(captureKey:Bool)throws->Data? {
        let start=index
        var escaped=false
        try expect(34)
        while let n=next {
            index+=1
            if n==34 {
                guard captureKey else{return nil}
                if !escaped{return Data(bytes[(start+1)..<(index-1)])}
                let name=try JSONDecoder().decode(String.self,from:Data(bytes[start..<index]))
                return Data(name.utf8)
            }
            if n==92 {
                escaped=true
                guard let escape=next else{throw NotesError.invalidDocument}
                index+=1
                switch escape {
                case 34,47,92,98,102,110,114,116:break
                case 117:
                    let high=try hexUnit()
                    if (0xD800...0xDBFF).contains(high){
                        try expect(92);try expect(117)
                        let low=try hexUnit()
                        guard (0xDC00...0xDFFF).contains(low) else{throw NotesError.invalidDocument}
                    }else{
                        guard !(0xDC00...0xDFFF).contains(high) else{throw NotesError.invalidDocument}
                    }
                default:throw NotesError.invalidDocument
                }
            }else if n<32 {
                throw NotesError.invalidDocument
            }else if n>=128 {
                try continuation(n)
            }
        }
        throw NotesError.invalidDocument
    }

    private mutating func hexUnit()throws->Int {
        var value=0
        for _ in 0..<4 {
            guard let n=next else{throw NotesError.invalidDocument}
            index+=1
            let digit:Int
            switch n {
            case 48...57:digit=Int(n)-48
            case 65...70:digit=Int(n)-65+10
            case 97...102:digit=Int(n)-97+10
            default:throw NotesError.invalidDocument
            }
            value=value*16+digit
        }
        return value
    }

    private mutating func continuation(_ lead:UInt8)throws {
        let count:Int,minimum:Int
        var scalar:Int
        switch lead {
        case 0xC2...0xDF: count=1;minimum=0x80;scalar=Int(lead&0x1F)
        case 0xE0...0xEF: count=2;minimum=0x800;scalar=Int(lead&0x0F)
        case 0xF0...0xF4: count=3;minimum=0x10000;scalar=Int(lead&0x07)
        default:throw NotesError.invalidDocument
        }
        for _ in 0..<count {
            guard let n=next,(0x80...0xBF).contains(n) else{throw NotesError.invalidDocument}
            index+=1;scalar=(scalar<<6)|Int(n&0x3F)
        }
        guard scalar>=minimum,scalar<=0x10FFFF,!(0xD800...0xDFFF).contains(scalar) else{throw NotesError.invalidDocument}
    }
}
