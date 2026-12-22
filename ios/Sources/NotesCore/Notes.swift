import Foundation

struct Note: Codable, Equatable, Identifiable {
    let id: UUID
    var title: String
    var body: String
    var updatedAt: Date

    var hasContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var displayTitle: String {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "Untitled note" : clean
    }
}

enum NotesError: Error, Equatable {
    case invalidDocument
    case unreadable
    case changedOnDisk
    case emptyNote
    case missingNote
    case duplicateNote
}

struct FileNotesStore {
    let url: URL

    private struct Header: Decodable {
        let version: Int
    }

    private struct Document: Codable {
        let version: Int
        let notes: [Note]
    }

    func read() throws -> [Note] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // A broken link is still an existing entry, not a fresh notes book.
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
                throw NotesError.unreadable
            }
            return []
        }
        let decoder = JSONDecoder()
        guard try decoder.decode(Header.self, from: data).version == 1 else {
            throw NotesError.invalidDocument
        }
        let document = try decoder.decode(Document.self, from: data)
        guard Set(document.notes.map(\.id)).count == document.notes.count,
              document.notes.allSatisfy(\.hasContent) else {
            throw NotesError.invalidDocument
        }
        return document.notes
    }

    fileprivate func replace(_ notes: [Note], expected: [Note]) throws {
        // Never replace an unreadable or independently changed book from stale memory.
        let disk = try read()
        guard disk == expected else { throw NotesError.changedOnDisk }
        let data = try JSONEncoder().encode(Document(version: 1, notes: notes))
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
    private(set) var isReadable = false

    mutating func reload() throws {
        isReadable = false
        notes = []
        notes = try store.read()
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
                       newID: UUID = UUID()) throws -> Note {
        guard isReadable else { throw NotesError.unreadable }
        var next = notes
        let value = Note(id: id ?? newID, title: title, body: body, updatedAt: now)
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

    private mutating func commit(_ next: [Note]) throws {
        do {
            try store.replace(next, expected: notes)
        } catch {
            // If preflight or the write fails, don't publish edits or allow further writes
            // until the user explicitly reloads the actual file.
            isReadable = false
            throw error
        }
        notes = next
    }
}
