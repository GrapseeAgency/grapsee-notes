import Foundation

struct Note: Codable, Equatable, Identifiable {
    let id: UUID
    var title: String
    var body: String
    var updatedAt: Date
    var folderId: String? = nil

    var hasContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var displayTitle: String {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "Untitled note" : clean
    }
}

struct NoteFolder: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let art: Int

    static let starters: [NoteFolder] = ["Personal", "Work", "Study", "Projects", "Ideas", "Reading"]
        .enumerated().map { NoteFolder(id: $0.element.lowercased(), name: $0.element, art: $0.offset) }
}

struct NotesSnapshot: Equatable {
    var notes: [Note]
    var folders: [NoteFolder]
}

enum NotesError: Error, Equatable {
    case invalidDocument
    case unreadable
    case changedOnDisk
    case emptyNote
    case missingNote
    case duplicateNote
    case invalidFolder
}

struct FileNotesStore {
    let url: URL

    private struct Header: Decodable {
        let version: Int
    }

    private struct Document: Codable {
        let version: Int
        let notes: [Note]
        let folders: [NoteFolder]?
    }

    func read() throws -> [Note] { try snapshot().notes }

    func snapshot() throws -> NotesSnapshot {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // A broken link is still an existing entry, not a fresh notes book.
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
                throw NotesError.unreadable
            }
            return NotesSnapshot(notes: [], folders: NoteFolder.starters)
        }
        let decoder = JSONDecoder()
        let version = try decoder.decode(Header.self, from: data).version
        guard version == 1 || version == 2 else {
            throw NotesError.invalidDocument
        }
        let document = try decoder.decode(Document.self, from: data)
        guard Set(document.notes.map(\.id)).count == document.notes.count,
              document.notes.allSatisfy(\.hasContent) else {
            throw NotesError.invalidDocument
        }
        let folders: [NoteFolder]
        if version == 1 {
            guard document.notes.allSatisfy({ $0.folderId == nil }) else { throw NotesError.invalidDocument }
            folders = NoteFolder.starters
        } else {
            guard let stored = document.folders else { throw NotesError.invalidDocument }
            folders = stored
        }
        guard Set(folders.map(\.id)).count == folders.count,
              Set(folders.map { $0.name.lowercased() }).count == folders.count,
              folders.allSatisfy({ !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.utf16.count <= 120 && (0...5).contains($0.art) }),
              document.notes.allSatisfy({ note in note.folderId == nil || folders.contains { $0.id == note.folderId } }) else {
            throw NotesError.invalidDocument
        }
        return NotesSnapshot(notes: document.notes, folders: folders)
    }

    fileprivate func replace(_ next: NotesSnapshot, expected: NotesSnapshot) throws {
        // Never replace an unreadable or independently changed book from stale memory.
        let disk = try snapshot()
        guard disk == expected else { throw NotesError.changedOnDisk }
        let data = try JSONEncoder().encode(Document(version: 2, notes: next.notes, folders: next.folders))
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}

struct NotesBook {
    let store: FileNotesStore
    private(set) var notes: [Note] = []
    private(set) var folders: [NoteFolder] = []
    private(set) var isReadable = false

    mutating func reload() throws {
        isReadable = false
        notes = []
        folders = []
        let snapshot = try store.snapshot()
        notes = snapshot.notes
        folders = snapshot.folders
        isReadable = true
    }

    func visible(_ query: String) -> [Note] {
        guard isReadable else { return [] }
        func key(_ text: String) -> Data {
            Data(text.lowercased().precomposedStringWithCanonicalMapping.utf8)
        }
        let term = key(query.trimmingCharacters(in: .whitespacesAndNewlines))
        return notes.filter {
            // Match normalized scalars even when the query ends within a displayed grapheme.
            // A valid UTF-8 needle cannot begin at a continuation byte.
            term.isEmpty || key($0.title).range(of: term) != nil ||
                key($0.body).range(of: term) != nil
        }.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    @discardableResult
    mutating func save(id: UUID?, title: String, body: String, now: Date = Date(),
                       newID: UUID = UUID(), folderId: String? = nil, assignFolder: Bool = false) throws -> Note {
        guard isReadable else { throw NotesError.unreadable }
        var next = notes
        let targetFolder = assignFolder ? folderId : notes.first(where: { $0.id == id })?.folderId
        guard targetFolder == nil || folders.contains(where: { $0.id == targetFolder }) else { throw NotesError.invalidFolder }
        let value = Note(id: id ?? newID, title: title, body: body, updatedAt: now, folderId: targetFolder)
        guard value.hasContent else { throw NotesError.emptyNote }
        if let id {
            guard let index = next.firstIndex(where: { $0.id == id }) else {
                throw NotesError.missingNote
            }
            next[index] = value
        } else {
            guard !next.contains(where: { $0.id == newID }) else { throw NotesError.duplicateNote }
            next.append(value)
        }
        try commit(next)
        return value
    }

    mutating func delete(id: UUID) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard notes.contains(where: { $0.id == id }) else { throw NotesError.missingNote }
        try commit(notes.filter { $0.id != id })
    }

    mutating func createFolder(name: String) throws {
        guard isReadable else { throw NotesError.unreadable }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.utf16.count <= 120,
              !folders.contains(where: { $0.name.lowercased() == clean.lowercased() }) else { throw NotesError.invalidFolder }
        let next = folders + [NoteFolder(id: UUID().uuidString, name: clean, art: folders.count % 6)]
        try commit(notes, nextFolders: next)
    }

    private mutating func commit(_ next: [Note], nextFolders: [NoteFolder]? = nil) throws {
        let newFolders = nextFolders ?? folders
        do {
            try store.replace(NotesSnapshot(notes: next, folders: newFolders), expected: NotesSnapshot(notes: notes, folders: folders))
        } catch {
            // If preflight or the write fails, don't publish edits or allow further writes
            // until the user explicitly reloads the actual file.
            isReadable = false
            throw error
        }
        notes = next
        folders = newFolders
    }
}
