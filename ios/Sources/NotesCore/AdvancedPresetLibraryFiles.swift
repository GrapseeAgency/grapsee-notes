import Foundation

/// A single app-private offline preset library shared between the user's drawings.
/// Each writer supplies the exact previous bytes: two windows cannot silently overwrite each other.
/// The caller validates the portable studio schema before any write. No document data or provider URL is retained.
public actor AdvancedPresetLibraryFiles {
    public static let shared = AdvancedPresetLibraryFiles()
    public enum Failure:LocalizedError {
        case tooLarge,notRegular,changed
        public var errorDescription:String?{
            switch self{
            case .tooLarge:return "This preset library is empty or exceeds the supported file size."
            case .notRegular:return "Choose a regular preset library file."
            case .changed:return "The device library changed in another window. Reload before saving or deleting it."
            }
        }
    }
    private let directory:URL
    public static let maximumBytes=2*1024*1024
    public let byteLimit:Int
    public init(directory:URL?=nil,byteLimit:Int=AdvancedPresetLibraryFiles.maximumBytes){
        self.directory=directory ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("GrapseeNotes/StudioLibrary-v1",isDirectory:true)
        self.byteLimit=min(Self.maximumBytes,max(1,byteLimit))
    }
    private var url:URL{directory.appendingPathComponent("presets.json")}
    private func ensure()throws{
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        #if os(iOS)
        // App support is ordinarily eligible for device backup; this shelf is intentionally local-only.
        var d=directory,values=URLResourceValues();values.isExcludedFromBackup=true;try d.setResourceValues(values)
        #endif
    }
    public static func boundedRead(_ url:URL,limit:Int)throws->Data{
        guard (1...Self.maximumBytes).contains(limit) else{throw Failure.tooLarge}
        let metadata=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard metadata.isRegularFile==true,metadata.isSymbolicLink != true else{throw Failure.notRegular}
        if let size=metadata.fileSize,!(1...limit).contains(size){throw Failure.tooLarge}
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        var bytes=Data()
        while bytes.count<=limit{
            guard let chunk=try handle.read(upToCount:min(65536,limit+1-bytes.count)),!chunk.isEmpty else{break}
            bytes.append(chunk)
        }
        guard (1...limit).contains(bytes.count)else{throw Failure.tooLarge};return bytes
    }
    public func read()throws->Data?{
        do{return try Self.boundedRead(url,limit:byteLimit)}
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile{return nil}
    }
    @discardableResult public func replace(with data:Data,expecting previous:Data?)throws->Data{
        guard (1...byteLimit).contains(data.count)else{throw Failure.tooLarge}
        guard try read()==previous else{throw Failure.changed}
        if data==previous{return data}
        try ensure()
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to:url,options:.atomic)
        #endif
        return data
    }
    public func clear(expecting previous:Data?)throws{
        guard try read()==previous else{throw Failure.changed}
        guard previous != nil else{return}
        try FileManager.default.removeItem(at:url)
    }
}
