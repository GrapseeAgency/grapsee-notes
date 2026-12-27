import Foundation

/// No provider URL is retained. The caller decodes/validates the bounded bytes
/// with the sticker codec before storing them. Disk records never use user text as a path.
public actor AdvancedStickerFiles {
    public static let shared = AdvancedStickerFiles()
    public struct Record: Identifiable, Sendable, Equatable {
        public let id: UUID, name: String, size: Int
    }
    public enum Failure: LocalizedError {
        case full, tooLarge, name, corrupt
        public var errorDescription: String? {
            switch self {
            case .full: return "Your sticker shelf is full. Export or remove a sticker first."
            case .tooLarge: return "A sticker file must be between 1 byte and 4 MiB."
            case .name: return "Give this sticker a name (1–120 characters)."
            case .corrupt: return "This sticker file is unreadable."
            }
        }
    }
    public static let maximumBytes = 4 * 1024 * 1024
    private let directory: URL, maxEntries: Int, budget: Int
    public init(directory: URL? = nil, maxEntries: Int = 64, budget: Int = 64 * 1024 * 1024) {
        self.directory = directory ?? FileManager.default.urls(for:.applicationSupportDirectory, in:.userDomainMask)[0]
            .appendingPathComponent("GrapseeNotes/Stickers-v1",isDirectory:true)
        self.maxEntries = maxEntries; self.budget = budget
    }
    private func path(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString.lowercased()+".sticker") }
    private func ensure() throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    }
    /// An eight-byte header plus short UTF-8 name precedes the untouched external format.
    /// Never deserialize all gallery artworks to list the shelf.
    private static let magic = Data([0x47,0x53,0x48,1])
    private func header(_ file: FileHandle) throws -> (name:String, size:Int) {
        let prefix = try file.read(upToCount:8) ?? Data()
        guard prefix.count == 8, Data(prefix.prefix(4)) == Self.magic else {throw Failure.corrupt}
        let length = Int(prefix[4])*256+Int(prefix[5])
        guard (1...480).contains(length),prefix[6] == 0,prefix[7] == 0,
              let bytes = try file.read(upToCount:length),bytes.count == length,
              let name = String(data:bytes,encoding:.utf8) else {throw Failure.corrupt}
        return (name,8+length)
    }
    public func list() throws -> [Record] {
        try ensure()
        let urls = try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.fileSizeKey,.creationDateKey,.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles])
        return urls.compactMap { url -> (Record,Date)? in
            guard url.pathExtension == "sticker",let id = UUID(uuidString:url.deletingPathExtension().lastPathComponent),
                  let meta = try? url.resourceValues(forKeys:[.fileSizeKey,.creationDateKey,.isRegularFileKey,.isSymbolicLinkKey]),
                  meta.isRegularFile == true,meta.isSymbolicLink != true,let size = meta.fileSize,
                  let file = try? FileHandle(forReadingFrom:url) else{return nil}
            defer {try? file.close()}; guard let h = try? header(file),(1...Self.maximumBytes).contains(size-h.size) else{return nil}
            return (Record(id:id,name:h.name,size:size-h.size),meta.creationDate ?? .distantPast)
        }.sorted{ $0.1 == $1.1 ? $0.0.id.uuidString < $1.0.id.uuidString : $0.1 > $1.1 }.map(\.0)
    }
    @discardableResult public func put(name: String, bytes: Data) throws -> Record {
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        let label=Data(clean.utf8)
        guard (1...120).contains(clean.count),(1...480).contains(label.count) else{throw Failure.name}
        guard (1...Self.maximumBytes).contains(bytes.count) else{throw Failure.tooLarge}
        let records=try list()
        guard records.count<maxEntries,records.reduce(bytes.count,{$0+$1.size})<=budget else{throw Failure.full}
        let id=UUID();var data=Self.magic
        data.append(contentsOf:[UInt8(label.count/256),UInt8(label.count%256),0,0]);data.append(label);data.append(bytes)
        #if os(iOS)
        try data.write(to:path(id),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to:path(id),options:.atomic)
        #endif
        return Record(id:id,name:clean,size:bytes.count)
    }
    public func bytes(id: UUID) throws -> Data {
        let file=try FileHandle(forReadingFrom:path(id));defer{try? file.close()}
        _ = try header(file);return try Self.readBounded(file)
    }
    public func remove(id: UUID) throws { try FileManager.default.removeItem(at:path(id)) }
    public static func readBounded(_ file: FileHandle) throws -> Data {
        var result=Data()
        while result.count<=maximumBytes {
            guard let chunk=try file.read(upToCount:min(65536,maximumBytes+1-result.count)),!chunk.isEmpty else{break}
            result.append(chunk)
        }
        guard (1...maximumBytes).contains(result.count) else{throw Failure.tooLarge}
        return result
    }
}
