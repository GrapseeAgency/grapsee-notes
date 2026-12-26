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
    var richVersion: Int? = nil
    var legacyTextSource: String? = nil
    private var storedRichRuns: [RichRun]? = nil
    private var storedTypingStyles: [String:String]? = nil
    var richRuns: [RichRun] { get { storedRichRuns ?? [] } set { storedRichRuns=newValue.isEmpty ? nil : newValue } }
    var typingStyles: [String:String] { get { storedTypingStyles ?? [:] } set { storedTypingStyles=newValue.isEmpty ? nil : newValue } }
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
        richVersion=note?.richVersion;richRuns=note?.richRuns ?? [];legacyTextSource=note?.legacyTextSource
        if note == nil {richVersion=1}
        else {promoteLegacy()}
    }

    mutating func promoteLegacy() {
        guard richVersion==nil else{return}
        let projected=RichTextCore.importLegacy(body,kind:kind)
        if legacyTextSource==nil,
           Array(body.utf16) != Array(projected.body.utf16) || !projected.runs.isEmpty || projected.kind != kind {
            legacyTextSource=original?.body ?? body
        }
        body=projected.body;richRuns=projected.runs;kind=projected.kind;richVersion=1
        selectionLocation=min(selectionLocation,body.utf16.count);selectionLength=0
    }

    mutating func replaceText(_ value:String) {
        guard Array(value.utf16) != Array(body.utf16) else{return}
        let change=RichTextCore.replacement(old:body,new:value)
        richRuns=RichTextCore.remap(old:body,new:value,runs:richRuns,typing:typingStyles)
        body=value;richVersion=1
        selectionLocation=change.newEnd;selectionLength=0
    }
    private mutating func replaceCanonicalRange(_ range:NSRange,with value:String,inherit:Bool=true) {
        let source=body as NSString
        let old=body
        body=source.replacingCharacters(in:range,with:value)
        richRuns=RichTextCore.replaceRange(old:old,new:body,runs:richRuns,start:range.location,oldEnd:NSMaxRange(range),
            newEnd:range.location+value.utf16.count,typing:inherit ? typingStyles:[:],inherit:inherit)
        richVersion=1;selectionLocation=range.location+value.utf16.count;selectionLength=0
    }

    /// Consume only the currently selected slash trigger and apply the real
    /// style or authorized native handoff in one history transaction.
    @discardableResult
    mutating func applyCommand(key rawKey:String,value:String,slashRange:NSRange?=nil)->Bool {
        let key=RichTextCore.canonicalKey(rawKey)
        let valid = (key=="handoff" && value.isEmpty) || (key=="clear" && value.isEmpty) ||
            (key=="list" && value=="checklist") ||
            (RichTextCore.allKeys.contains(key) && (value.isEmpty || RichTextCore.canonicalValue(key:key,value:value) != nil))
        guard valid else{return false}
        if let slashRange {
            let source=body as NSString
            guard slashRange.location>=0,slashRange.length>0,slashRange.length<=97,
                  slashRange.location<=source.length,slashRange.length<=source.length-slashRange.location,
                  selection.length==0,selection.location==NSMaxRange(slashRange),Range(slashRange,in:body) != nil else{return false}
            let token=source.substring(with:slashRange)
            guard token.hasPrefix("/"),!token.dropFirst().contains("/"),
                  !token.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)}) else{return false}
            if slashRange.location>0 {
                let prior=source.substring(with:source.rangeOfComposedCharacterSequence(at:slashRange.location-1))
                guard prior.unicodeScalars.allSatisfy({CharacterSet.whitespacesAndNewlines.contains($0)}) else{return false}
            }
            replaceCanonicalRange(slashRange,with:"",inherit:false)
        }
        if key != "handoff" {applyStyle(key:key,value:value,toggle:RichTextCore.toggleKeys.contains(key))}
        return true
    }

    mutating func applyStyle(key rawKey:String,value rawValue:String,toggle:Bool=false) {
        let key=RichTextCore.canonicalKey(rawKey)
        if key=="clear" {
            let selected=RichTextCore.clamped(selection,in:body)
            if selected.length==0 {
                typingStyles=Dictionary(uniqueKeysWithValues:RichTextCore.allKeys.map{($0,"")})
            } else {
                for style in RichTextCore.allKeys {
                    let range=RichTextCore.paragraphKeys.contains(style) ? RichTextCore.paragraphRange(selected,in:body) : selected
                    richRuns=RichTextCore.apply(richRuns,key:style,value:nil,range:range)
                }
                typingStyles=[:]
            }
            richVersion=1;return
        }
        if key=="list",rawValue=="checklist" {format(.checklist);return}
        let value=rawValue.isEmpty ? nil : RichTextCore.canonicalValue(key:key,value:rawValue)
        guard rawValue.isEmpty || value != nil else{return}
        if rawValue.isEmpty, !RichTextCore.booleanKeys.contains(key),
           !["font","size","color","highlight","heading","align","list","link"].contains(key){return}
        let selected=RichTextCore.clamped(selection,in:body)
        let range=RichTextCore.paragraphKeys.contains(key) ? RichTextCore.paragraphRange(selected,in:body) : selected
        richVersion=1
        if range.length==0 {
            let current=typingStyles[key] ?? RichTextCore.styles(at:selected.location,body:body,runs:richRuns)[key]
            typingStyles[key]=(toggle && current==value) ? "" : (value ?? "")
            return
        }
        let nextValue=(toggle && value.map{ RichTextCore.covers(richRuns,key:key,value:$0,range:range) } == true) ? nil : value
        richRuns=RichTextCore.apply(richRuns,key:key,value:nextValue,range:range)
        typingStyles.removeValue(forKey:key)
    }
    var isExisting: Bool { original != nil }
    var selection: NSRange {
        get { NSRange(location: min(max(0, selectionLocation), body.utf16.count),
                      length: min(max(0, selectionLength), max(0, body.utf16.count - min(max(0, selectionLocation), body.utf16.count)))) }
        set {
            let clamped=RichTextCore.clamped(newValue,in:body)
            if clamped.location != selectionLocation || clamped.length != selectionLength {typingStyles=[:]}
            selectionLocation=clamped.location;selectionLength=clamped.length
        }
    }
    var validContent: Bool {
        if !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !attachments.isEmpty{return true}
        if kind == .checklist {return !intro.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || tasks.contains{!$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}}
        return !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    var validStructure: Bool {
        (original == nil || original?.id == id) &&
        (artworkIndex.map { (0...9).contains($0) } ?? true) &&
        RichTextCore.valid(body:body,version:richVersion,runs:richRuns) &&
        (legacyTextSource==nil || richVersion==1) &&
        typingStyles.allSatisfy { RichTextCore.allKeys.contains($0.key) && ($0.value.isEmpty || RichTextCore.canonicalValue(key:$0.key,value:$0.value)==$0.value) } &&
        Set(tags).count == tags.count && Set(attachments.map(\.id)).count == attachments.count &&
        attachments.allSatisfy { !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            $0.name.utf16.count <= 120 && !$0.data.isEmpty && $0.byteCount <= 10*1024*1024 }
    }
    var effectiveLegacySource: String? {
        if let legacyTextSource {return legacyTextSource}
        if let original,original.richVersion==nil,
           Array(original.body.utf16) != Array(body.utf16) || !richRuns.isEmpty || original.kind != kind {
            return original.body
        }
        return nil
    }
    func matchesCommitted(_ note: Note) -> Bool {
        id == note.id && Array(title.utf16)==Array(note.title.utf16) && Array(body.utf16)==Array(note.body.utf16) && folderId == note.folderId &&
        artworkIndex == note.artworkIndex && tags == note.tags && pinned == note.pinned &&
        favorite == note.favorite && archived == note.archived && attachments == note.attachments && kind == note.kind &&
        richVersion==note.richVersion && richRuns==note.richRuns &&
        effectiveLegacySource.map({Array($0.utf16)})==note.legacyTextSource.map({Array($0.utf16)})
    }
    func sameContent(_ other: EditorDraft) -> Bool {
        Array(title.utf16)==Array(other.title.utf16) && Array(body.utf16)==Array(other.body.utf16) && folderId == other.folderId &&
        artworkIndex == other.artworkIndex && tags == other.tags && pinned == other.pinned &&
        favorite == other.favorite && archived == other.archived && attachments == other.attachments && kind == other.kind &&
        richVersion==other.richVersion && richRuns==other.richRuns &&
        legacyTextSource.map({Array($0.utf16)})==other.legacyTextSource.map({Array($0.utf16)})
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
                let escape=richVersion==1 && kind == .checklist ? RichTextCore.checklistProseOffset(line) : 0
                for i in escape..<length { positions.append(bodyOffset+i) }
                introOffset += length-escape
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
        get { body.components(separatedBy: "\n").filter { taskMatch($0) == nil }.map {
            richVersion==1 && kind == .checklist ? RichTextCore.checklistProseText($0) : $0
        }.joined(separator: "\n") }
        set {
            let replacement=RichTextCore.replacement(old:intro,new:newValue)
            var prose = newValue.components(separatedBy: "\n").map{
                kind == .checklist ? RichTextCore.encodeProseLine($0) : $0
            }
            if newValue.isEmpty { prose = [] }
            let oldLines = body.isEmpty ? [] : body.components(separatedBy: "\n")
            var next: [(Int?,String)] = []
            var index = 0
            for (lineIndex,line) in oldLines.enumerated() {
                if taskMatch(line) != nil { next.append((lineIndex,line)) }
                else if index < prose.count { next.append((lineIndex,prose[index])); index += 1 }
            }
            if index < prose.count {
                let firstTask = next.firstIndex { taskMatch($0.1) != nil } ?? next.count
                next.insert(contentsOf: prose[index...].map{(nil,$0)}, at: firstTask)
            }
            let updated=RichTextCore.reassembleLines(old:body,runs:richRuns,rows:next,typing:typingStyles)
            body=updated.0;richRuns=updated.1;richVersion=1
            selectionLocation=canonicalRangeForIntroSelection(NSRange(location:replacement.newEnd,length:0))?.location ?? min(selectionLocation,body.utf16.count)
            selectionLength=0
        }
    }
    mutating func addTask(_ text: String) {
        let value = text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        kind = .checklist
        let prefix = !body.isEmpty && !body.hasSuffix("\n") ? "\n" : ""
        replaceCanonicalRange(NSRange(location:body.utf16.count,length:0),with:prefix+"- [ ] "+value,inherit:false)
    }
    mutating func toggleTask(_ index: Int) {
        var lines = body.components(separatedBy: "\n")
        guard lines.indices.contains(index), let match = taskMatch(lines[index]) else { return }
        let source = lines[index] as NSString
        let range = match.range(at: 2)
        lines[index] = source.replacingCharacters(in: range, with: source.substring(with: range) == " " ? "x" : " ")
        body = lines.joined(separator: "\n")
    }
    mutating func editTask(_ index: Int, text:String) {
        guard let target=taskTextRange(id:index) else{return}
        let value=text.components(separatedBy:.newlines).joined(separator:" ")
        let previous=(body as NSString).substring(with:target)
        let local=RichTextCore.replacement(old:previous,new:value)
        let inserted=(value as NSString).substring(with:NSRange(location:local.start,length:local.newEnd-local.start))
        replaceCanonicalRange(NSRange(location:target.location+local.start,length:local.oldEnd-local.start),
                              with:inserted,inherit:true)
    }
    mutating func deleteTask(_ index:Int) {
        let lines=body.components(separatedBy:"\n")
        guard lines.indices.contains(index),taskMatch(lines[index]) != nil else{return}
        let rows=lines.enumerated().filter{$0.offset != index}.map{(Optional($0.offset),$0.element)}
        let next=RichTextCore.reassembleLines(old:body,runs:richRuns,rows:rows)
        body=next.0;richRuns=next.1;selectionLocation=min(selectionLocation,body.utf16.count);selectionLength=0
    }
    mutating func moveTask(_ from:Int,_ to:Int) {
        let lines=body.components(separatedBy:"\n")
        let slots=lines.indices.filter{taskMatch(lines[$0]) != nil}
        guard let origin=slots.firstIndex(of:from),let destination=slots.firstIndex(of:to),origin != destination else{return}
        var taskOrder=slots
        let moved=taskOrder.remove(at:origin);taskOrder.insert(moved,at:destination)
        var order=Array(lines.indices)
        for (i,slot) in slots.enumerated(){order[slot]=taskOrder[i]}
        if let next=RichTextCore.reorderingLines(in:body,runs:richRuns,order:order){
            body=next.0;richRuns=next.1;selectionLocation=min(selectionLocation,body.utf16.count);selectionLength=0
        }
    }
    mutating func format(_ action: EditorFormat) {
        switch action {
        case .bold: applyStyle(key:"bold",value:"true",toggle:true)
        case .italic: applyStyle(key:"italic",value:"true",toggle:true)
        case .underline: applyStyle(key:"underline",value:"true",toggle:true)
        case .strikethrough: applyStyle(key:"strike",value:"true",toggle:true)
        case .code: applyStyle(key:"code",value:"true",toggle:true)
        case .heading: applyStyle(key:"heading",value:"2",toggle:true)
        case .bullet: applyStyle(key:"list",value:"bullet",toggle:true)
        case .ordered: applyStyle(key:"list",value:"numbered",toggle:true)
        case .quote: applyStyle(key:"quote",value:"true",toggle:true)
        case .alignLeft: applyStyle(key:"align",value:"left")
        case .alignCenter: applyStyle(key:"align",value:"center")
        case .alignRight: applyStyle(key:"align",value:"right")
        case .link: break // UI must collect a real, valid URL before applyStyle.
        case .checklist:
            let wasNote=kind == .note
            let source=body as NSString
            let range=RichTextCore.paragraphRange(selection,in:body)
            kind = .checklist
            let lines=body.components(separatedBy:"\n")
            var offset=0
            var insertions:[(Int,String)]=[]
            for line in lines {
                let length=line.utf16.count
                let selected=range.length>0 && offset>=range.location && offset<NSMaxRange(range)
                if selected,length>0,taskMatch(line)==nil,!line.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                    insertions.append((offset,"- [ ] "))
                } else if wasNote,!selected,RichTextCore.looksLikeLiteralTask(line) {
                    // Previously typed literal task-like prose is not a task
                    // unless selected by this explicit checklist command.
                    insertions.append((offset,String(RichTextCore.encodeProseLine(line).prefix(1))))
                }
                offset+=length+1
            }
            for (position,prefix) in insertions.reversed() where position<=source.length {
                replaceCanonicalRange(NSRange(location:position,length:0),with:prefix,inherit:false)
            }
        }
    }

}

extension Note {
    func sameEditorVersion(_ other: Note) -> Bool {
        var a = self, b = other
        a.viewedAt = nil; b.viewedAt = nil
        return Array(a.title.utf16)==Array(b.title.utf16) && Array(a.body.utf16)==Array(b.body.utf16) && a == b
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
        var draft=draft
        if Array(draft.body.utf16) != Array(current.body.utf16),draft.richRuns==current.richRuns,
           draft.kind==current.kind {
            var remapped=current;remapped.replaceText(draft.body)
            draft.richRuns=remapped.richRuns;draft.richVersion=1
        }
        if !current.sameContent(draft) || current.typingStyles != draft.typingStyles {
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
        guard [1,2].contains(document.version), document.draft.validStructure else { throw NotesError.invalidDocument }
        return document.draft
    }
    func save(_ draft: EditorDraft, expected: EditorDraft?) throws {
        guard draft.validStructure else { throw NotesError.invalidMetadata }
        guard try read() == expected else { throw NotesError.changedOnDisk }
        let bytes = try JSONEncoder().encode(Document(version: 2, draft: draft))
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
