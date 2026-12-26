import Foundation

enum NoteKind: String, Codable, Equatable { case note, checklist }
enum EditorFormat: String, Equatable {
    case bold, italic, underline, strikethrough, heading, bullet, ordered, checklist, quote, link, code, alignLeft, alignCenter, alignRight
}
struct EditorTask: Identifiable, Equatable {
    let id: Int
    let text: String
    let checked: Bool
}

struct EditorDraft: Codable, Equatable {
    var id: UUID
    let original: Note?
    let origin: String?
    var title: String
    var body: String
    var updatedAt: Date
    var folderId: String?
    var artworkIndex: Int?
    var tags: [String]
    var pinned: Bool
    var favorite: Bool
    var archived: Bool
    var attachments: [NoteAttachment]
    var kind: NoteKind
    var selectionLocation = 0
    var selectionLength = 0

    init(note: Note?, folderId: String?, kind: NoteKind, origin: String? = nil, id: UUID = UUID()) {
        self.id = note?.id ?? id
        original = note; self.origin = origin
        title = note?.title ?? ""; body = note?.body ?? ""; updatedAt = note?.updatedAt ?? Date()
        self.folderId = note?.folderId ?? folderId
        artworkIndex = note?.artworkIndex; tags = note?.tags ?? []; pinned = note?.pinned ?? false
        favorite = note?.favorite ?? false; archived = note?.archived ?? false
        attachments = note?.attachments ?? []; self.kind = note?.kind ?? kind
    }
    var isExisting: Bool { original != nil }
    var selection: NSRange {
        get { NSRange(location: min(max(0, selectionLocation), body.utf16.count),
                      length: min(max(0, selectionLength), max(0, body.utf16.count - min(max(0, selectionLocation), body.utf16.count)))) }
        set { selectionLocation = max(0, newValue.location); selectionLength = max(0, newValue.length) }
    }
    var validContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
    }
    var validStructure: Bool {
        (original == nil || original?.id == id) &&
        (artworkIndex.map { (0...9).contains($0) } ?? true) &&
        Set(tags).count == tags.count && Set(attachments.map(\.id)).count == attachments.count &&
        attachments.allSatisfy { !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            $0.name.utf16.count <= 120 && !$0.data.isEmpty && $0.byteCount <= 10*1024*1024 }
    }
    func matchesCommitted(_ note: Note) -> Bool {
        id == note.id && title == note.title && body == note.body && folderId == note.folderId &&
        artworkIndex == note.artworkIndex && tags == note.tags && pinned == note.pinned &&
        favorite == note.favorite && archived == note.archived && attachments == note.attachments && kind == note.kind
    }
    func sameContent(_ other: EditorDraft) -> Bool {
        title == other.title && body == other.body && folderId == other.folderId &&
        artworkIndex == other.artworkIndex && tags == other.tags && pinned == other.pinned &&
        favorite == other.favorite && archived == other.archived && attachments == other.attachments && kind == other.kind
    }

    private static let taskPattern = try! NSRegularExpression(pattern: #"^([ \t]*[-*+] \[)([ xX])(\][ \t]*)(.*)$"#)
    private func taskMatch(_ line: String) -> NSTextCheckingResult? {
        Self.taskPattern.firstMatch(in: line, range: NSRange(location: 0, length: line.utf16.count))
    }
    var tasks: [EditorTask] {
        body.components(separatedBy: "\n").enumerated().compactMap { index,line in
            guard let match = taskMatch(line) else { return nil }
            let source = line as NSString
            return EditorTask(id: index, text: source.substring(with: match.range(at: 4)), checked: source.substring(with: match.range(at: 2)) != " ")
        }
    }
    func taskTextRange(id: Int) -> NSRange? {
        let lines = body.components(separatedBy: "\n")
        guard lines.indices.contains(id), let match = taskMatch(lines[id]) else { return nil }
        let offset = lines.prefix(id).reduce(0) { $0 + $1.utf16.count + 1 }
        let range = match.range(at: 4)
        return NSRange(location: offset + range.location, length: range.length)
    }

    func canonicalRangeForIntroSelection(_ selected: NSRange) -> NSRange? {
        let lines = body.components(separatedBy: "\n")
        var bodyOffset = 0
        var introOffset = 0
        var positions: [Int] = []
        var previousProseEnd: Int? = nil
        for line in lines {
            let length = line.utf16.count
            if taskMatch(line) == nil {
                if let previousProseEnd {
                    positions.append(previousProseEnd == bodyOffset-1 ? previousProseEnd : -1)
                    introOffset += 1
                }
                for i in 0..<length { positions.append(bodyOffset+i) }
                introOffset += length
                previousProseEnd=bodyOffset+length
            }
            bodyOffset += length + 1
        }
        guard selected.location >= 0, selected.length >= 0,
              selected.location <= introOffset, selected.length <= introOffset-selected.location else { return nil }
        if selected.length == 0 {
            let start = selected.location < positions.count ? positions[selected.location] : (previousProseEnd ?? 0)
            guard start >= 0 else { return nil }
            return NSRange(location:start,length:0)
        }
        let span = Array(positions[selected.location..<(selected.location+selected.length)])
        guard let first=span.first, first>=0, span.enumerated().allSatisfy({ $0.element == first + $0.offset }) else { return nil }
        return NSRange(location:first,length:span.count)
    }
    var intro: String {
        get { body.components(separatedBy: "\n").filter { taskMatch($0) == nil }.joined(separator: "\n") }
        set {
            var prose = newValue.components(separatedBy: "\n")
            if newValue.isEmpty { prose = [] }
            let oldLines = body.isEmpty ? [] : body.components(separatedBy: "\n")
            var next: [String] = []
            var index = 0
            for line in oldLines {
                if taskMatch(line) != nil { next.append(line) }
                else if index < prose.count { next.append(prose[index]); index += 1 }
            }
            if index < prose.count {
                let firstTask = next.firstIndex { taskMatch($0) != nil } ?? next.count
                next.insert(contentsOf: prose[index...], at: firstTask)
            }
            body = next.joined(separator: "\n")
            selection = NSRange(location: body.utf16.count, length: 0)
        }
    }
    mutating func addTask(_ text: String) {
        let value = text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        if !body.isEmpty && !body.hasSuffix("\n") { body += "\n" }
        body += "- [ ] " + value
        selection = NSRange(location: body.utf16.count, length: 0)
    }
    mutating func toggleTask(_ index: Int) {
        var lines = body.components(separatedBy: "\n")
        guard lines.indices.contains(index), let match = taskMatch(lines[index]) else { return }
        let source = lines[index] as NSString
        let range = match.range(at: 2)
        lines[index] = source.replacingCharacters(in: range, with: source.substring(with: range) == " " ? "x" : " ")
        body = lines.joined(separator: "\n")
    }
    mutating func editTask(_ index: Int, text: String) {
        var lines = body.components(separatedBy: "\n")
        guard lines.indices.contains(index), let match = taskMatch(lines[index]) else { return }
        // One task row cannot inject additional Markdown lines into another row.
        lines[index] = (lines[index] as NSString).replacingCharacters(in: match.range(at: 4), with: text.components(separatedBy: .newlines).joined(separator: " "))
        body = lines.joined(separator: "\n")
    }
    mutating func deleteTask(_ index: Int) {
        var lines = body.components(separatedBy: "\n")
        guard lines.indices.contains(index), taskMatch(lines[index]) != nil else { return }
        lines.remove(at: index); body = lines.joined(separator: "\n")
    }
    mutating func moveTask(_ from: Int, _ to: Int) {
        var lines = body.components(separatedBy: "\n")
        let slots = lines.indices.filter { taskMatch(lines[$0]) != nil }
        guard let origin = slots.firstIndex(of: from), let destination = slots.firstIndex(of: to), origin != destination else { return }
        var taskLines = slots.map { lines[$0] }
        let moved = taskLines.remove(at: origin)
        taskLines.insert(moved, at: destination)
        for (index, slot) in slots.enumerated() { lines[slot] = taskLines[index] }
        body = lines.joined(separator: "\n")
    }
    mutating func format(_ action: EditorFormat) {
        let source = body as NSString
        var range = selection
        // Do not split a surrogate pair or Bengali grapheme at a selection edge.
        if range.length > 0 { range = source.rangeOfComposedCharacterSequences(for: range) }
        else if range.location < source.length {
            range.location = source.rangeOfComposedCharacterSequence(at: range.location).location
        }
        switch action {
        case .heading, .bullet, .ordered, .checklist, .quote:
            let lineRange = source.lineRange(for: range)
            let line = source.substring(with: lineRange)
            let prefix: String
            switch action {
            case .heading: prefix = "## "
            case .bullet: prefix = "- "
            case .ordered: prefix = "1. "
            case .checklist: prefix = "- [ ] "
            default: prefix = "> "
            }
            let parts = line.components(separatedBy: "\n")
            let transformed = parts.enumerated().map { i, value in
                if value.isEmpty && i == parts.count - 1 && line.hasSuffix("\n") { return value }
                return value.hasPrefix(prefix) ? String(value.dropFirst(prefix.count)) : prefix + value
            }.joined(separator: "\n")
            body = source.replacingCharacters(in: lineRange, with: transformed)
            selection = NSRange(location: lineRange.location + transformed.utf16.count, length: 0)
        default:
            let pair: (String,String)
            switch action {
            case .bold: pair = ("**","**")
            case .italic: pair = ("*","*")
            case .underline: pair = ("<u>","</u>")
            case .strikethrough: pair = ("~~","~~")
            case .link: pair = ("[","](https://)")
            case .code: pair = ("`","`")
            case .alignLeft: pair = ("<div align=\"left\">","</div>")
            case .alignCenter: pair = ("<div align=\"center\">","</div>")
            case .alignRight: pair = ("<div align=\"right\">","</div>")
            default: return
            }
            let text = source.substring(with: range)
            let left = pair.0.utf16.count, right = pair.1.utf16.count
            if range.location>=left, range.location+range.length+right<=source.length,
               source.substring(with:NSRange(location:range.location-left,length:left))==pair.0,
               source.substring(with:NSRange(location:range.location+range.length,length:right))==pair.1 {
                let full=NSRange(location:range.location-left,length:left+range.length+right)
                body=source.replacingCharacters(in:full,with:text)
                selection=NSRange(location:full.location,length:range.length)
            } else {
                body = source.replacingCharacters(in: range, with: pair.0 + text + pair.1)
                selection = NSRange(location: range.location + left, length: text.utf16.count)
            }
        }
    }
}

extension Note {
    func sameEditorVersion(_ other: Note) -> Bool {
        var a = self, b = other
        a.viewedAt = nil; b.viewedAt = nil
        return a == b
    }
}

struct EditorHistory {
    private(set) var current: EditorDraft
    private var undoStack: [EditorDraft] = []
    private var redoStack: [EditorDraft] = []
    init(_ draft: EditorDraft) { current = draft }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    mutating func replace(_ draft: EditorDraft) {
        if !current.sameContent(draft) {
            undoStack.append(current)
            if undoStack.count > 100 { undoStack.removeFirst() }
            redoStack = []
        }
        current = draft
    }
    mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(current); current = previous
    }
    mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(current); current = next
    }
}

struct EditorDraftStore {
    let url: URL
    private struct Document: Codable { let version: Int; let draft: EditorDraft }
    func read() throws -> EditorDraft? {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil { throw NotesError.unreadable }
        let bytes: Data
        do { bytes = try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
        let document = try JSONDecoder().decode(Document.self, from: bytes)
        guard document.version == 1, document.draft.validStructure else { throw NotesError.invalidDocument }
        return document.draft
    }
    func save(_ draft: EditorDraft, expected: EditorDraft?) throws {
        guard draft.validStructure else { throw NotesError.invalidMetadata }
        guard try read() == expected else { throw NotesError.changedOnDisk }
        let bytes = try JSONEncoder().encode(Document(version: 1, draft: draft))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: url, options: [.atomic])
        #endif
    }
    func discard(expected: EditorDraft?) throws {
        guard try read() == expected else { throw NotesError.changedOnDisk }
        if expected != nil { try FileManager.default.removeItem(at: url) }
    }
}
