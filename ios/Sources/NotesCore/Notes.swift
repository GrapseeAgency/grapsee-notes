import Foundation

/// Only the existing stored text-size choices are interpreted. Unknown old
/// values fall back to System without rewriting UserDefaults on read.
enum PaperTextSizePreference:String,CaseIterable,Equatable,Sendable {
    case system,standard,large,extraLarge
    static func resolved(_ raw:String)->Self {Self(rawValue:raw) ?? .system}
    var label:String {
        switch self {
        case .system:return "System"
        case .standard:return "Standard"
        case .large:return "Large"
        case .extraLarge:return "Extra large"
        }
    }
}

// Navigation ownership is one value, not an independently mutable selected-tab
// flag plus a pushed screen. Tab selection cannot momentarily become Home.
enum NotesRootDestination: String, Equatable {
    case notes, folders, tags, more
}
enum ExpandedDestination: Hashable {
    case createFolder, search, tags, collection(String), favorites, detail(UUID), more
    case collections, tagForm(String?), collectionForm(String?), moveNote(UUID)
    case templates, attachments
    case archive, bin, versions(UUID), notifications, settings, appearance, reminder(UUID), allNotes, create, draftDesk
}
enum AppRoute: Hashable {
    case expanded(ExpandedDestination)
    case folder(String)
    case folderLibrary
}
struct NotesNavigationState: Equatable {
    var root: NotesRootDestination = .notes
    var activeFolder: String? = nil
    var path: [AppRoute] = []

    mutating func select(_ root: NotesRootDestination) {
        guard self.root != root || !path.isEmpty || activeFolder != nil else { return }
        self = NotesNavigationState(root: root)
    }

    mutating func push(_ route: AppRoute) {
        if path.last != route { path.append(route) }
    }

    mutating func back() {
        if !path.isEmpty { path.removeLast() }
        else if root == .folders && activeFolder != nil { activeFolder = nil }
        else { select(.notes) }
    }

    mutating func reconcile(notes: [Note], folders: [NoteFolder], tags: [NoteTag], collections: [NoteCollection]) {
        let noteIDs = Set(notes.map(\.id))
        let folderIDs = Set(folders.map(\.id))
        let tagIDs = Set(tags.map(\.id))
        let collectionIDs = Set((collections + NoteCollection.builtins).map(\.id))
        if let activeFolder, !folderIDs.contains(activeFolder) { self.activeFolder = nil }
        path = Array(path.prefix { route in
            switch route {
            case .folder(let id): return folderIDs.contains(id)
            case .expanded(.detail(let id)),.expanded(.moveNote(let id)),.expanded(.versions(let id)),.expanded(.reminder(let id)): return noteIDs.contains(id)
            case .expanded(.tagForm(let id)):return id.map{tagIDs.contains($0)} ?? true
            case .expanded(.collectionForm(let id)):return id.map{collectionIDs.contains($0)} ?? true
            case .expanded(.collection(let id)):
                return id.hasPrefix("tag:") ? tagIDs.contains(String(id.dropFirst(4))) : collectionIDs.contains(id)
            default: return true
            }
        })
    }
}

/// A user-selected cover is a bounded, private raster, not a note attachment,
/// linked file URL, photo-library identity or remote resource.
struct NoteCoverImage: Codable, Equatable, Sendable {
    static let maximumBytes=2*1024*1024
    static let maximumDimension=1024
    let data:Data
    let width:Int
    let height:Int
    let mimeType:String
    // Validation happens once when a bounded immutable image is constructed
    // (on the picker IO worker or notebook decoder), not on each UI Apply,
    // history comparison, validation and Save. Never persist trust as a flag.
    private let integrityValid:Bool
    init(data:Data,width:Int,height:Int,mimeType:String="image/png") {
        self.data=data;self.width=width;self.height=height;self.mimeType=mimeType
        integrityValid=Self.validate(data:data,width:width,height:height,mimeType:mimeType)
    }
    private enum CodingKeys:String,CodingKey {case data,width,height,mimeType}
    init(from decoder:Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self)
        self.init(data:try c.decode(Data.self,forKey:.data),width:try c.decode(Int.self,forKey:.width),
            height:try c.decode(Int.self,forKey:.height),mimeType:try c.decode(String.self,forKey:.mimeType))
    }
    func encode(to encoder:Encoder)throws{
        var c=encoder.container(keyedBy:CodingKeys.self)
        try c.encode(data,forKey:.data);try c.encode(width,forKey:.width)
        try c.encode(height,forKey:.height);try c.encode(mimeType,forKey:.mimeType)
    }
    private static let crcTable:[UInt32]=(0..<256).map{number in
        var value=UInt32(number)
        for _ in 0..<8{value=(value&1)==1 ? (value>>1)^0xedb88320:value>>1}
        return value
    }
    var isValid:Bool {integrityValid}
    private static func validate(data:Data,width:Int,height:Int,mimeType:String)->Bool {
        guard mimeType=="image/png",width>0,height>0,width<=Self.maximumDimension,height<=Self.maximumDimension,
              data.count>=45,data.count<=Self.maximumBytes else{return false}
        return data.withUnsafeBytes{raw in
            let bytes=raw.bindMemory(to:UInt8.self)
            let signature:[UInt8]=[137,80,78,71,13,10,26,10]
            guard bytes.prefix(8).elementsEqual(signature) else{return false}
            func u32(_ offset:Int)->UInt32 {
                (UInt32(bytes[offset])<<24)|(UInt32(bytes[offset+1])<<16)|(UInt32(bytes[offset+2])<<8)|UInt32(bytes[offset+3])
            }
            var offset=8,first=true,seenData=false
            while offset<=bytes.count-12 {
                let size=Int(u32(offset))
                guard size<=bytes.count-offset-12 else{return false}
                let type=u32(offset+4),payload=offset+8,end=payload+size
                var crc=UInt32.max
                for index in (offset+4)..<end{crc=Self.crcTable[Int((crc^UInt32(bytes[index]))&255)]^(crc>>8)}
                guard (crc^UInt32.max)==u32(end) else{return false}
                if first {
                    guard type==0x49484452,size==13,u32(payload)==UInt32(width),u32(payload+4)==UInt32(height),
                          bytes[payload+10]==0,bytes[payload+11]==0,bytes[payload+12]<=1 else{return false}
                    let depth=bytes[payload+8],color=bytes[payload+9]
                    switch color {
                    case 0:guard [1,2,4,8,16].contains(depth) else{return false}
                    case 2,4,6:guard [8,16].contains(depth) else{return false}
                    case 3:guard [1,2,4,8].contains(depth) else{return false}
                    default:return false
                    }
                    first=false
                } else if type==0x49484452{return false}
                if type==0x49444154,size>0{seenData=true}
                if type==0x49454e44{return seenData && size==0 && end+4==bytes.count}
                offset=end+4
            }
            return false
        }
    }
}

enum NoteAttachmentKind:String,Codable,Equatable,Sendable {case file,image,scan,audio,drawing}
struct NoteAttachment: Codable, Equatable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    let name: String
    let data: Data
    /// Actual successful import date/provenance only; unknown old values remain nil.
    var addedAt:Date?=nil
    var sourceKind:NoteAttachmentKind?=nil
    var byteCount: Int { data.count }
    var hasPaperMetadata:Bool {addedAt != nil || sourceKind != nil}
    var validPaperMetadata:Bool {addedAt.map{$0.timeIntervalSince1970.isFinite} ?? true}
}
struct NoteTag: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    private var storedColor: Int? = nil
    var color: Int { storedColor ?? 0 }
    private var storedPinned:Bool?
    var pinned:Bool {storedPinned ?? false}
    init(id: String, name: String, color: Int = 0,pinned:Bool=false) {
        self.id = id; self.name = name; storedColor = color == 0 ? nil : color;storedPinned=pinned ? true:nil
    }
    private enum CodingKeys: String, CodingKey {
        case id, name
        case storedColor = "color",storedPinned = "pinned"
    }
}
enum PaperChecklistRule:String,Codable,Equatable,Hashable,Sendable {case open,complete,any}
enum PaperCollectionLocation:Codable,Equatable,Hashable,Sendable {case active,all,archived,unfiled,folder(String)}
enum PaperCollectionRule:Codable,Equatable,Hashable,Sendable {
    case tag(String),attachment(Bool),checklist(PaperChecklistRule),location(PaperCollectionLocation),editedWithinDays(Int)
}
private func validPaperRules(_ rules:[PaperCollectionRule],folders:[NoteFolder],tags:[NoteTag])->Bool {
    rules.count<=20 && Set(rules).count==rules.count && rules.allSatisfy{rule in
        switch rule {
        case .tag(let id):return tags.contains{$0.id==id}
        case .location(.folder(let id)):return folders.contains{$0.id==id}
        case .editedWithinDays(let days):return (1...3650).contains(days)
        default:return true
        }
    }
}
func paperCollectionPreview(_ notes:[Note],rules:[PaperCollectionRule],matchAll:Bool,now:Date=Date())->[Note] {
    guard rules.count<=20,Set(rules).count==rules.count,
          rules.allSatisfy({rule in
              if case .editedWithinDays(let d)=rule{return (1...3650).contains(d)}
              return true
          }) else{return []}
    let hasLocation=rules.contains{rule in if case .location=rule{return true};return false}
    func matches(_ note:Note,_ rule:PaperCollectionRule)->Bool {
        switch rule {
        case .tag(let id):return note.tags.contains(id)
        case .attachment(let has):return has == !note.attachments.isEmpty
        case .checklist(let rule):
            let tasks = note.richVersion==1 && note.kind != .checklist ? [] :
                note.body.components(separatedBy:"\n").compactMap{RichTextCore.parseTaskLine($0)}.filter{!$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
            switch rule{
            case .open:return tasks.contains{!$0.checked}
            case .complete:return !tasks.isEmpty && tasks.allSatisfy{ $0.checked }
            case .any:return !tasks.isEmpty
            }
        case .location(let location):
            switch location{
            case .active:return !note.archived
            case .all:return true
            case .archived:return note.archived
            case .unfiled:return note.folderId==nil
            case .folder(let id):return note.folderId==id
            }
        case .editedWithinDays(let days):
            return note.updatedAt>=now.addingTimeInterval(-Double(days)*86400) && note.updatedAt<=now
        }
    }
    return notes.filter{note in
        (hasLocation || !note.archived) && (rules.isEmpty || (matchAll ? rules.allSatisfy{matches(note,$0)} : rules.contains{matches(note,$0)}))
    }.sorted{a,b in a.updatedAt==b.updatedAt ? a.id.uuidString<b.id.uuidString : a.updatedAt>b.updatedAt}
}
struct NoteCollection: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let tagIDs: [String]
    private var storedMatchAll: Bool? = nil
    private var storedRequireAttachment: Bool? = nil
    private var storedDescription: String? = nil
    let paperRules:[PaperCollectionRule]?
    var initialTagIDs:[String]{
        guard let paperRules else{return tagIDs}
        var seen=Set<String>()
        return paperRules.compactMap{if case .tag(let id)=$0,seen.insert(id).inserted{return id};return nil}
    }
    var matchAll: Bool { storedMatchAll ?? false }
    var requireAttachment: Bool { storedRequireAttachment ?? false }
    var description: String { storedDescription ?? "" }
    init(id: String, name: String, tagIDs: [String], matchAll: Bool = false, requireAttachment: Bool = false, description: String = "",paperRules:[PaperCollectionRule]?=nil) {
        self.id = id; self.name = name; self.tagIDs = tagIDs; self.paperRules=paperRules
        storedMatchAll = matchAll ? true : nil; storedRequireAttachment = requireAttachment ? true : nil
        storedDescription = description.isEmpty ? nil : description
    }
    private enum CodingKeys: String, CodingKey {
        case id, name, tagIDs,paperRules
        case storedMatchAll = "matchAll", storedRequireAttachment = "requireAttachment", storedDescription = "description"
    }
    static let builtins = [
        NoteCollection(id: "today", name: "Today", tagIDs: [], description: "Notes created or updated today"),
        NoteCollection(id: "favorites", name: "Favorites", tagIDs: [], description: "Your pinned and starred notes"),
        NoteCollection(id: "recent", name: "Recent", tagIDs: [], description: "Recently viewed and updated notes"),
        NoteCollection(id: "archived", name: "Archived", tagIDs: [], description: "Your archived notes")
    ]
}
private func cleaned(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
private func validName(_ s: String) -> Bool { !cleaned(s).isEmpty && s.utf16.count <= 120 }
private func nameKey(_ s: String) -> String { cleaned(s).lowercased().precomposedStringWithCanonicalMapping }
private func uniqueNames<T>(_ values: [T], name: (T) -> String) -> Bool {
    Set(values.map { nameKey(name($0)) }).count == values.count
}

func validHiddenCover(_ hidden:Bool?,artworkIndex:Int?,customCover:NoteCoverImage?,paperCoverIndex:Int?)->Bool {
    hidden == nil || (hidden == true && artworkIndex == nil && customCover == nil && paperCoverIndex == nil)
}

struct Note: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var title: String
    var body: String
    var updatedAt: Date
    var viewedAt: Date? = nil
    var folderId: String? = nil
    var artworkIndex: Int? = nil
    var customCover:NoteCoverImage? = nil
    /// Explicit Paper p5 thumbnail, p6, p7; never the automatic identity.
    var paperCoverIndex:Int? = nil
    /// Explicit checklist date only; this does not request or schedule an OS notification.
    var checklistDueAt:Date? = nil
    var hideCover:Bool? = nil
    /// Exact actual archive transition date; old archived records may be unknown.
    var archivedAt:Date? = nil
    var themeIndex: Int? = nil
    var paperColor:String? = nil
    var penColor:String? = nil
    var richVersion: Int? = nil
    // Retain the exact pre-versioned source whenever a real migration changes
    // ambiguous legacy content. It is never reinterpreted on later edits.
    private(set) var legacyTextSource: String? = nil
    private var storedRichRuns: [RichRun]? = nil
    var richRuns: [RichRun] { get { storedRichRuns ?? [] } set { storedRichRuns = newValue.isEmpty ? nil : newValue } }
    private var storedKind: NoteKind? = nil
    var kind: NoteKind { get { storedKind ?? .note } set { storedKind = newValue == .note ? nil : newValue } }
    var resolvedArtworkIndex: Int {
        artworkIndex ?? id.uuidString.lowercased().utf8.reduce(0) { ($0 * 31 + Int($1)) % 8 }
    }
    private var storedPinned: Bool? = nil
    private var storedFavorite: Bool? = nil
    private var storedArchived: Bool? = nil
    private var storedTags: [String]? = nil
    private var storedAttachments: [NoteAttachment]? = nil
    @SparseVisual var inlineVisuals:[PaperInlineVisual]? = nil
    @SparseVisual var coverVisual:PaperVisual? = nil
    @SparseVisual var paperVisual:PaperVisual? = nil
    var hasVisuals:Bool{inlineVisuals != nil || coverVisual != nil || paperVisual != nil}
    @SparsePaperTemplate var templatePresentation:PaperTemplatePresentation? = nil
    @SparseChecklistRows var checklistRows:PaperChecklistRows?=nil
    @SparseNoteStickerPlacements private var storedStickerPlacements:[NoteStickerPlacement] = []

    var pinned: Bool { get { storedPinned ?? false } set { storedPinned = newValue ? true : nil } }
    var favorite: Bool { get { storedFavorite ?? false } set { storedFavorite = newValue ? true : nil } }
    var archived: Bool { get { storedArchived ?? false } set { storedArchived = newValue ? true : nil } }
    var tags: [String] { get { storedTags ?? [] } set { storedTags = newValue.isEmpty ? nil : newValue } }
    var attachments: [NoteAttachment] { get { storedAttachments ?? [] } set { storedAttachments = newValue.isEmpty ? nil : newValue } }
    var stickers:[NoteStickerPlacement] {get{storedStickerPlacements} set{storedStickerPlacements=newValue}}
    var hasStickerMetadata:Bool{!storedStickerPlacements.isEmpty}
    var validStickerMetadata:Bool{validNoteStickers(stickers)}

    init(id: UUID, title: String, body: String, updatedAt: Date, folderId: String? = nil,
         pinned: Bool = false, favorite: Bool = false, archived: Bool = false,
         tags: [String] = [], attachments: [NoteAttachment] = [], artworkIndex: Int? = nil, customCover:NoteCoverImage?=nil, themeIndex: Int? = nil,paperColor:String?=nil,penColor:String?=nil,kind: NoteKind = .note, richVersion: Int? = nil, richRuns: [RichRun] = [], legacyTextSource: String? = nil, paperCoverIndex:Int?=nil, checklistDueAt:Date?=nil, archivedAt:Date?=nil, hideCover:Bool?=nil, stickers:[NoteStickerPlacement]=[]) {
        self.id = id; self.title = title; self.body = body; self.updatedAt = updatedAt; self.folderId = folderId
        self.pinned = pinned; self.favorite = favorite; self.archived = archived; self.tags = tags; self.attachments = attachments; self.artworkIndex = artworkIndex; self.customCover=customCover;self.paperCoverIndex=paperCoverIndex;self.checklistDueAt=checklistDueAt;self.hideCover=hideCover;self.archivedAt=archivedAt; self.themeIndex=themeIndex;self.paperColor=paperColor;self.penColor=penColor; self.kind = kind; self.richVersion = richVersion; self.richRuns = richRuns; self.legacyTextSource = legacyTextSource;self.stickers=stickers
    }
    private enum CodingKeys: String, CodingKey {
        case id, title, body, updatedAt, viewedAt, folderId, artworkIndex,customCover,paperCoverIndex,checklistDueAt,hideCover,archivedAt, themeIndex,paperColor,penColor, richVersion, legacyTextSource
        case templatePresentation, inlineVisuals, coverVisual, paperVisual,checklistRows
        case storedRichRuns = "richRuns"
        case storedKind = "kind"
        case storedPinned = "pinned", storedFavorite = "favorite", storedArchived = "archived"
        case storedTags = "tags", storedAttachments = "attachments", storedStickerPlacements = "stickerPlacements"
    }

    static func == (lhs:Note,rhs:Note)->Bool {
        guard lhs.id==rhs.id, Array(lhs.title.utf16)==Array(rhs.title.utf16),
              Array(lhs.body.utf16)==Array(rhs.body.utf16), lhs.updatedAt==rhs.updatedAt,
              lhs.viewedAt==rhs.viewedAt, lhs.folderId==rhs.folderId else{return false}
        guard lhs.artworkIndex==rhs.artworkIndex,lhs.customCover==rhs.customCover,lhs.paperCoverIndex==rhs.paperCoverIndex,lhs.checklistDueAt==rhs.checklistDueAt,lhs.hideCover==rhs.hideCover,lhs.archivedAt==rhs.archivedAt, lhs.themeIndex==rhs.themeIndex,lhs.paperColor==rhs.paperColor,lhs.penColor==rhs.penColor, lhs.richVersion==rhs.richVersion,
              lhs.legacyTextSource.map({Array($0.utf16)})==rhs.legacyTextSource.map({Array($0.utf16)}),
              lhs.storedRichRuns==rhs.storedRichRuns, lhs.storedKind==rhs.storedKind else{return false}
        return lhs.storedPinned==rhs.storedPinned && lhs.storedFavorite==rhs.storedFavorite &&
               lhs.storedArchived==rhs.storedArchived && lhs.storedTags==rhs.storedTags &&
               lhs.storedAttachments==rhs.storedAttachments && lhs.storedStickerPlacements==rhs.storedStickerPlacements && lhs.templatePresentation==rhs.templatePresentation && lhs.checklistRows==rhs.checklistRows && lhs.inlineVisuals==rhs.inlineVisuals && lhs.coverVisual==rhs.coverVisual && lhs.paperVisual==rhs.paperVisual
    }

    /// Material writing/appearance/attachment changes create real prior versions.
    /// View, collection placement, labels and pin/archive state are not edits.
    func sameRevisionContent(_ other:Note)->Bool {
        guard Array(title.utf16)==Array(other.title.utf16), Array(body.utf16)==Array(other.body.utf16),
              attachments==other.attachments, stickers==other.stickers, templatePresentation==other.templatePresentation, checklistRows==other.checklistRows, inlineVisuals==other.inlineVisuals,coverVisual==other.coverVisual,paperVisual==other.paperVisual, artworkIndex==other.artworkIndex,
              customCover==other.customCover, paperCoverIndex==other.paperCoverIndex,hideCover==other.hideCover else{return false}
        guard checklistDueAt==other.checklistDueAt, themeIndex==other.themeIndex,
              paperColor==other.paperColor, penColor==other.penColor, kind==other.kind,
              richVersion==other.richVersion, richRuns==other.richRuns else{return false}
        return legacyTextSource.map{Array($0.utf16)}==other.legacyTextSource.map{Array($0.utf16)}
    }
    mutating func replaceRevisionContent(_ source:Note) {
        title=source.title;body=source.body;attachments=source.attachments;stickers=source.stickers;templatePresentation=source.templatePresentation;checklistRows=source.checklistRows;inlineVisuals=source.inlineVisuals;coverVisual=source.coverVisual;paperVisual=source.paperVisual
        artworkIndex=source.artworkIndex;customCover=source.customCover;paperCoverIndex=source.paperCoverIndex
        checklistDueAt=source.checklistDueAt;hideCover=source.hideCover;themeIndex=source.themeIndex;paperColor=source.paperColor;penColor=source.penColor
        kind=source.kind;richVersion=source.richVersion;richRuns=source.richRuns;legacyTextSource=source.legacyTextSource
    }

    mutating func preserveLegacySource(_ source:String?) {
        if legacyTextSource==nil { legacyTextSource=source }
    }

    var hasContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty ||
            customCover?.isValid == true || !stickers.isEmpty || templatePresentation != nil || hasVisuals
    }

    var displayTitle: String {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "Untitled note" : clean
    }
}


/// Plain offline projection; only stored, validated URL attributes are
/// included, never inferred URLs, remote previews or the legacy raw source.
func visibleNoteBody(_ note:Note)->String {
    note.richVersion==1 && note.kind == .checklist ? RichTextCore.checklistVisibleBody(note.body) : note.body
}
private func noteLinkTargets(_ note:Note)->[String] {
    guard note.richVersion==1 else{return []}
    var seen=Set<Data>()
    return note.richRuns.compactMap { run in
        guard run.key=="link",RichTextCore.canonicalValue(key:"link",value:run.value)==run.value,
              seen.insert(Data(run.value.utf8)).inserted else{return nil}
        return run.value
    }
}
func searchableNoteText(_ note:Note)->String {
    ([visibleNoteBody(note)]+noteLinkTargets(note)).joined(separator:"\n")
}
func plainShareNoteBody(_ note:Note)->String {
    let body=visibleNoteBody(note), visible=Data(body.utf8)
    let additional=noteLinkTargets(note).filter{visible.range(of:Data($0.utf8))==nil}
    return additional.isEmpty ? body : body+"\n\nLinks:\n"+additional.joined(separator:"\n")
}

let paperNoteCoverCount=13
let paperFolderIllustrationCount=9

func validPaperCover(_ index:Int?,artworkIndex:Int?,customCover:NoteCoverImage?)->Bool {
    index.map{(0..<paperNoteCoverCount).contains($0) && artworkIndex==nil && customCover==nil} ?? true
}

struct NoteFolder: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let art: Int
    private var storedColor: Int? = nil
    private var storedIcon: Int? = nil
    private var storedDescription: String? = nil
    private var storedCover: Int? = nil
    private(set) var paperIllustration:Int?
    private var storedPinned:Bool?
    var pinned:Bool {storedPinned ?? false}
    let parentId:String?
    private(set) var customCover:NoteCoverImage?
    private(set) var catalogArtworkID:String?
    private(set) var catalogArtworkSHA256:String?
    var hasCatalogArtwork:Bool{catalogArtworkID != nil || catalogArtworkSHA256 != nil}
    var validCatalogArtwork:Bool{
        guard hasCatalogArtwork else{return true}
        guard let id=catalogArtworkID,let digest=catalogArtworkSHA256,let cover=customCover,cover.isValid,paperIllustration==nil,
              id.range(of:"^[a-z0-9][a-z0-9:_-]{0,127}$",options:.regularExpression)==(id.startIndex..<id.endIndex),
              digest.utf8.count==64,digest.range(of:"^[0-9a-f]{64}$",options:.regularExpression)==(digest.startIndex..<digest.endIndex) else{return false}
        return paperAssetSHA256(cover.data)==digest && validPaperAlphaPng(cover.data,cover.width,cover.height)
    }
    var hasPaperMetadata:Bool {paperIllustration != nil || pinned || parentId != nil || customCover != nil}
    var color: Int { storedColor ?? 0 }
    var icon: Int { storedIcon ?? 0 }
    var description: String { storedDescription ?? "" }
    var cover: Int { storedCover ?? -1 }
    init(id: String, name: String, art: Int, color: Int = 0, icon: Int = 0, description: String = "", cover: Int = -1,
         paperIllustration:Int?=nil,pinned:Bool=false,parentId:String?=nil,customCover:NoteCoverImage?=nil,
         catalogArtworkID:String?=nil,catalogArtworkSHA256:String?=nil) {
        self.id = id; self.name = name; self.art = art
        storedColor = color == 0 ? nil : color; storedIcon = icon == 0 ? nil : icon
        storedDescription = description.isEmpty ? nil : description
        storedCover = cover == -1 ? nil : cover
        self.paperIllustration=paperIllustration;storedPinned=pinned ? true : nil
        self.parentId=parentId;self.customCover=customCover;self.catalogArtworkID=catalogArtworkID;self.catalogArtworkSHA256=catalogArtworkSHA256
    }
    private enum CodingKeys: String, CodingKey {
        case id, name, art
        case storedColor = "color", storedIcon = "icon", storedDescription = "description", storedCover = "cover"
        case paperIllustration,parentId,customCover,catalogArtworkID,catalogArtworkSHA256
        case storedPinned = "pinned"
    }

    /// Retain the actual unchanged optional metadata representation and
    /// historical UTF-16 names/descriptions, not a trimmed/rebuilt record.
    func withAppearance(color:Int,icon:Int,cover:Int,paperIllustration:Int?,customCover:NoteCoverImage?)->NoteFolder {
        let keep=self.customCover==customCover && paperIllustration==nil
        return withAppearance(color:color,icon:icon,cover:cover,paperIllustration:paperIllustration,customCover:customCover,
            catalogArtworkID:keep ? catalogArtworkID:nil,catalogArtworkSHA256:keep ? catalogArtworkSHA256:nil)
    }
    func withAppearance(color:Int,icon:Int,cover:Int,paperIllustration:Int?,customCover:NoteCoverImage?,
                        catalogArtworkID:String?,catalogArtworkSHA256:String?)->NoteFolder {
        var next=self
        if color != self.color{next.storedColor=color==0 ? nil:color}
        if icon != self.icon{next.storedIcon=icon==0 ? nil:icon}
        if cover != self.cover{next.storedCover=cover == -1 ? nil:cover}
        next.paperIllustration=paperIllustration;next.customCover=customCover
        next.catalogArtworkID=catalogArtworkID;next.catalogArtworkSHA256=catalogArtworkSHA256
        return next
    }
    static func ==(a:NoteFolder,b:NoteFolder)->Bool{
        Array(a.id.utf16)==Array(b.id.utf16) && Array(a.name.utf16)==Array(b.name.utf16) && a.art==b.art &&
        a.storedColor==b.storedColor && a.storedIcon==b.storedIcon && a.storedCover==b.storedCover &&
        a.storedDescription.map{Array($0.utf16)}==b.storedDescription.map{Array($0.utf16)} &&
        a.paperIllustration==b.paperIllustration && a.storedPinned==b.storedPinned &&
        a.parentId.map{Array($0.utf16)}==b.parentId.map{Array($0.utf16)} && a.customCover==b.customCover &&
        a.catalogArtworkID==b.catalogArtworkID && a.catalogArtworkSHA256==b.catalogArtworkSHA256
    }

    static let starters: [NoteFolder] = ["Personal", "Work", "Study", "Projects", "Ideas", "Reading"]
        .enumerated().map { NoteFolder(id: $0.element.lowercased(), name: $0.element, art: $0.offset) }
}

/// Immediate children only, stable pinned first (and optional name ordering).
func orderedChildFolders(_ folders:[NoteFolder],parentId:String?=nil,alphabetical:Bool=false)->[NoteFolder] {
    let indexed=folders.enumerated().filter{$0.element.parentId==parentId}
    return indexed.sorted{a,b in
        if a.element.pinned != b.element.pinned{return a.element.pinned}
        let an=nameKey(a.element.name), bn=nameKey(b.element.name)
        if alphabetical && an != bn{return an<bn}
        return a.offset<b.offset
    }.map(\.element)
}

/// Iterative traversal so malformed inputs cannot cause unbounded recursion.
func folderDescendantIDs(_ folders:[NoteFolder],rootID:String)->Set<String> {
    let byParent=Dictionary(grouping:folders,by:{$0.parentId})
    var seen:Set<String>=[rootID], pending=[rootID]
    while let current=pending.popLast(){
        for child in byParent[current] ?? [] where seen.insert(child.id).inserted{pending.append(child.id)}
    }
    seen.remove(rootID)
    return seen
}

private func validFolderGraph(_ folders:[NoteFolder])->Bool {
    var byId:[String:NoteFolder]=[:], finished=Set<String>()
    for f in folders{
        guard byId.updateValue(f,forKey:f.id)==nil else{return false}
    }
    for f in folders{
        var cursor:String?=f.id, path=Set<String>()
        while let id=cursor,!finished.contains(id){
            guard path.insert(id).inserted,let node=byId[id] else{return false}
            cursor=node.parentId
        }
        finished.formUnion(path)
    }
    return true
}
private func validPaperFolder(_ folder:NoteFolder)->Bool {
    (folder.paperIllustration.map{(-1..<paperFolderIllustrationCount).contains($0)} ?? true) &&
    (folder.customCover.map{$0.isValid && folder.paperIllustration==nil} ?? true) && folder.validCatalogArtwork
}

/// Full original identity/content survives trash. Eligibility is informational only.
struct DeletedNote:Codable,Equatable,Identifiable,Sendable {
    let note:Note
    let deletedAt:Date
    var id:UUID{note.id}
    func eligibleForPermanentDelete(now:Date=Date())->Bool {now>=deletedAt.addingTimeInterval(30*86400)}
}
struct NoteRevision:Codable,Equatable,Identifiable,Sendable {
    var id:UUID=UUID()
    let note:Note
    let capturedAt:Date
    var noteId:UUID{note.id}
}
struct NotesSnapshot: Equatable, Sendable {
    var notes: [Note]
    var folders: [NoteFolder]
    var tags: [NoteTag] = []
    var collections: [NoteCollection] = []
    var recentSearches: [String] = []
    var deletedNotes:[DeletedNote]=[]
    var revisions:[NoteRevision]=[]
}
private func validHistoricalNote(_ note:Note)->Bool {
    guard note.hasContent,note.validStickerMetadata,paperValidPlacements(note.inlineVisuals),note.templatePresentation?.isValid(body:note.body) ?? true,note.checklistRows?.valid(body:note.body,kind:note.kind,template:note.templatePresentation) ?? true, (note.archived || note.archivedAt==nil),
          note.archivedAt.map({$0.timeIntervalSince1970.isFinite}) ?? true,
          note.artworkIndex.map({(0...19).contains($0)}) ?? true,
          note.customCover.map({$0.isValid && note.artworkIndex==nil}) ?? true,
          validPaperCover(note.paperCoverIndex,artworkIndex:note.artworkIndex,customCover:note.customCover),validHiddenCover(note.hideCover,artworkIndex:note.artworkIndex,customCover:note.customCover,paperCoverIndex:note.paperCoverIndex) else{return false}
    guard note.checklistDueAt.map({$0.timeIntervalSince1970.isFinite}) ?? true,
          note.themeIndex.map({(0...19).contains($0)}) ?? true,
          validNoteColor(note.paperColor),validNoteColor(note.penColor),
          RichTextCore.valid(body:note.body,version:note.richVersion,runs:note.richRuns),
          (note.legacyTextSource==nil || note.richVersion==1) else{return false}
    guard Set(note.tags).count==note.tags.count,note.tags.allSatisfy({!$0.isEmpty}),
          Set(note.attachments.map(\.id)).count==note.attachments.count else{return false}
    return note.attachments.allSatisfy{!$0.id.isEmpty && validName($0.name) && !$0.data.isEmpty &&
        $0.byteCount<=10*1024*1024 && $0.validPaperMetadata}
}

struct NotebookSearchResult: Equatable {
    let notes: [Note]
    let folders: [NoteFolder]
    let tags: [NoteTag]
    let collections: [NoteCollection]
}

enum NotesError: Error, Equatable, Sendable {
    case invalidDocument
    case unreadable
    case changedOnDisk
    case emptyNote
    case missingNote
    case duplicateNote
    case invalidFolder
    case invalidMetadata
}

/// In-process compare/read/write transactions share one recursive lock so
/// independently opened windows and background editor saves cannot both
/// overwrite the same expected on-disk snapshot.
enum NotesPersistence {
    private static let lock=NSRecursiveLock()
    static func transaction<T>(_ operation:()throws->T) rethrows->T {
        lock.lock();defer{lock.unlock()}
        return try operation()
    }
}
enum PaperNotebookExportError:Error,Equatable,LocalizedError,Sendable {
    case noSavedNotebook
    var errorDescription:String? {
        "No saved notebook file exists yet. Save a note or folder first."
    }
}

/// A fresh deliberate tap owns preparation, the actual native exporter, and
/// optional readback. Old callbacks cannot complete or dismiss a newer copy.
struct PaperNotebookExportLifecycle:Equatable,Sendable {
    enum Phase:Equatable,Sendable{case idle,preparing(UUID),presenting(UUID),verifying(UUID)}
    private(set) var phase:Phase = .idle
    private(set) var actionOwner=UUID()
    mutating func begin(renderedOwner:UUID)->UUID?{
        guard phase == .idle,actionOwner==renderedOwner else{return nil}
        let id=UUID();phase = .preparing(id);actionOwner=UUID();return id
    }
    mutating func prepared(_ id:UUID)->Bool{
        guard phase == .preparing(id) else{return false};phase = .presenting(id);return true
    }
    mutating func verify(_ id:UUID)->Bool{
        guard phase == .presenting(id) else{return false};phase = .verifying(id);return true
    }
    mutating func finish(_ expected:Phase)->Bool{
        guard expected != .idle,phase==expected else{return false}
        phase = .idle;actionOwner=UUID();return true
    }
    mutating func invalidate(){phase = .idle;actionOwner=UUID()}
}

/// Read only the actual selected output URL after the caller obtains
/// security-scoped access and file coordination. No external write/delete
/// or claim of verification without exact size and byte equality.
enum PaperNotebookCopyVerification:Equatable,Sendable{case verified,different,unavailable}
func inspectPaperNotebookCopy(at url:URL,expected:Data)throws->PaperNotebookCopyVerification {
    guard !expected.isEmpty else{throw NotesError.invalidMetadata}
    guard let current=try readPrivateRegularFile(url,maximumBytes:expected.count) else{return .unavailable}
    return current==expected ? .verified:.different
}
func verifyPaperNotebookCopy(at url:URL,expected:Data)throws->Bool {
    try inspectPaperNotebookCopy(at:url,expected:expected) == .verified
}

/// Highest understood schema; documents without Paper metadata still write v6.
let notebookReadSchemaVersion=13
struct FileNotesStore: Sendable {
    let url: URL

    private struct Header: Decodable {
        let version: Int
        let stickerAssets:[String:NotebookStickerPayload]?
        private enum CodingKeys:String,CodingKey{case version,stickerAssets}
        init(from decoder:Decoder)throws{
            let c=try decoder.container(keyedBy:CodingKeys.self)
            version=try c.decode(Int.self,forKey:.version)
            guard (1...notebookReadSchemaVersion).contains(version) else{throw NotesError.invalidDocument}
            if c.contains(.stickerAssets){
                guard version>=11 else{throw NotesError.invalidDocument}
                stickerAssets=try c.decode([String:NotebookStickerPayload].self,forKey:.stickerAssets)
            }else{stickerAssets=nil}
        }
    }

    private struct Document: Codable {
        let version: Int
        let notes: [Note]
        let folders: [NoteFolder]?
        let tags: [NoteTag]?
        let collections: [NoteCollection]?
        let recentSearches: [String]?
        let deletedNotes:[DeletedNote]?
        let revisions:[NoteRevision]?
    }
    private struct WriteDocument:Encodable{
        let version:Int
        let notes:[Note]
        let folders:[NoteFolder]?
        let tags:[NoteTag]?
        let collections:[NoteCollection]?
        let recentSearches:[String]?
        let deletedNotes:[DeletedNote]?
        let revisions:[NoteRevision]?
        let stickerAssets:[String:NotebookStickerPayload]?
    }

    func read() throws -> [Note] { try snapshot().notes }

    func snapshot() throws -> NotesSnapshot {
        guard let data=try readPrivateRegularFile(url) else {
            return NotesSnapshot(notes: [], folders: NoteFolder.starters)
        }
        return try decodeSnapshot(data)
    }

    /// Exact validated file bytes acquired inside the same local persistence
    /// lock as writes. The caller supplies its existing explicit export bound
    /// (not a new reading or writing limit for stored user notebooks).
    func validatedExportBytes(expected:NotesSnapshot,maximumBytes:Int)throws->Data{
        try NotesPersistence.transaction{
            guard maximumBytes>0 else{throw NotesError.invalidMetadata}
            guard let bytes=try readPrivateRegularFile(url,maximumBytes:maximumBytes) else{throw PaperNotebookExportError.noSavedNotebook}
            guard try decodeSnapshot(bytes)==expected else{throw NotesError.changedOnDisk}
            return bytes
        }
    }

    private func decodeSnapshot(_ data: Data) throws -> NotesSnapshot {
        try validateStrictPrivateJSON(data)
        let decoder = JSONDecoder()
        let header=try decoder.decode(Header.self,from:data),version=header.version
        let assets=try NotebookStickerAssets(header.stickerAssets)
        decoder.userInfo[.notebookStickerAssets]=assets
        let document = try PaperVisualEnvelope.decode(Document.self,from:data,decoder:decoder,minimumVersion:12)
        try assets.requireAllReferenced()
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
        // A downgraded schema must not be used to smuggle new fields into an older binary.
        guard version>=7 || (!(document.folders ?? []).contains(where:{$0.hasPaperMetadata}) &&
                              !document.notes.contains(where:{$0.paperCoverIndex != nil})) else{throw NotesError.invalidDocument}
        guard validFolderGraph(folders),folders.allSatisfy(validPaperFolder),
              Set(folders.map { nameKey($0.name) }).count == folders.count,
              folders.allSatisfy({ !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.utf16.count <= 120 && (0...5).contains($0.art) }),
              document.notes.allSatisfy({ note in note.folderId == nil || folders.contains { $0.id == note.folderId } }) else {
            throw NotesError.invalidDocument
        }
        if version >= 3 && (document.tags == nil || document.collections == nil || document.recentSearches == nil) {
            throw NotesError.invalidDocument
        }
        let tags = document.tags ?? []
        let collections = document.collections ?? []
        let recent = document.recentSearches ?? []
        guard version>=8 || (!tags.contains(where:{$0.pinned}) &&
              !collections.contains(where:{$0.paperRules != nil}) &&
              !document.notes.contains(where:{($0.paperCoverIndex ?? -1)>=3})) else{throw NotesError.invalidDocument}
        guard version>=9 || !document.notes.contains(where:{($0.paperCoverIndex ?? -1)>=5 ||  $0.checklistDueAt != nil || $0.hideCover != nil || $0.attachments.contains(where:{ $0.hasPaperMetadata })}) else{throw NotesError.invalidDocument}
        let deleted=document.deletedNotes ?? [],revisions=document.revisions ?? []
        guard (version==13)==(document.notes+deleted.map{$0.note}+revisions.map{$0.note}).contains(where:{$0.checklistRows != nil}) else{throw NotesError.invalidDocument}
        guard version>=12 || !(document.notes+deleted.map{$0.note}+revisions.map{$0.note}).contains(where:{$0.templatePresentation != nil || $0.hasVisuals}) else{throw NotesError.invalidDocument}
        guard version>=11 || (!(document.folders ?? []).contains(where:{$0.hasCatalogArtwork}) && !(document.notes+deleted.map{$0.note}+revisions.map{$0.note}).contains(where:{$0.hasStickerMetadata})) else{throw NotesError.invalidDocument}
        guard version>=10 || (deleted.isEmpty && revisions.isEmpty && !document.notes.contains(where:{$0.archivedAt != nil || ($0.paperCoverIndex ?? -1)>=10})) else{throw NotesError.invalidDocument}
        let durableIDs=Set(document.notes.map(\.id)+deleted.map(\.id))
        guard durableIDs.count==document.notes.count+deleted.count,
              deleted.allSatisfy({validHistoricalNote($0.note) && $0.deletedAt.timeIntervalSince1970.isFinite}),
              Set(revisions.map(\.id)).count==revisions.count,
              revisions.allSatisfy({durableIDs.contains($0.noteId) && validHistoricalNote($0.note) && $0.capturedAt.timeIntervalSince1970.isFinite})
        else{throw NotesError.invalidDocument}
        let tagIDs = Set(tags.map(\.id))
        let collectionIDs = Set(collections.map(\.id))
        let builtinIDs = Set(NoteCollection.builtins.map(\.id))
        guard tagIDs.count == tags.count, tags.allSatisfy({ !$0.id.isEmpty && validName($0.name) && (0...7).contains($0.color) }),
              uniqueNames(tags, name: { $0.name }), collectionIDs.count == collections.count,
              collectionIDs.isDisjoint(with: builtinIDs),
              uniqueNames(collections + NoteCollection.builtins, name: { $0.name }),
              collections.allSatisfy({ !$0.id.isEmpty && validName($0.name) && $0.description.utf16.count <= 240 && Set($0.tagIDs).count == $0.tagIDs.count && Set($0.tagIDs).isSubset(of: tagIDs) && ($0.paperRules.map{validPaperRules($0,folders:folders,tags:tags)} ?? true) }),
              folders.allSatisfy({ (0...7).contains($0.color) && (0...15).contains($0.icon) && $0.description.utf16.count <= 160 && (-1...5).contains($0.cover) }),
              recent.count <= 12, uniqueNames(recent, name: { $0 }), recent.allSatisfy({ !$0.isEmpty && $0.utf16.count <= 240 }),
              document.notes.allSatisfy({validHistoricalNote($0) && Set($0.tags).isSubset(of:tagIDs)}) else{throw NotesError.invalidDocument}
        return NotesSnapshot(notes:document.notes,folders:folders,tags:tags,collections:collections,recentSearches:recent,deletedNotes:deleted,revisions:revisions)
    }

    fileprivate func replace(_ next: NotesSnapshot, expected: NotesSnapshot) throws {
        try NotesPersistence.transaction {
        // Never replace an unreadable or independently changed book from stale memory.
        let disk = try snapshot()
        guard disk == expected else { throw NotesError.changedOnDisk }
        // An idempotent action still checks disk freshness, but never rewrites
        // the notebook and attachment bytes if nothing actually changed.
        guard next != expected else { return }
        // Fail closed on old binaries only when genuinely new metadata is present.
        let hasB=next.tags.contains(where:{$0.pinned}) || next.collections.contains(where:{$0.paperRules != nil}) ||
            next.notes.contains(where:{($0.paperCoverIndex ?? -1)>=3})
        let hasA=next.folders.contains(where:{$0.hasPaperMetadata}) || next.notes.contains(where:{$0.paperCoverIndex != nil})
        let hasC=next.notes.contains(where:{($0.paperCoverIndex ?? -1)>=5 ||  $0.checklistDueAt != nil || $0.hideCover != nil || $0.attachments.contains(where:{ $0.hasPaperMetadata })})
        let hasD=next.deletedNotes.count>0 || next.revisions.count>0 || next.notes.contains(where:{$0.archivedAt != nil || ($0.paperCoverIndex ?? -1)>=10})
        let hasStickers=next.folders.contains(where:{$0.hasCatalogArtwork}) || (next.notes+next.deletedNotes.map{$0.note}+next.revisions.map{$0.note}).contains(where:{$0.hasStickerMetadata})
        let hasPresentation=(next.notes+next.deletedNotes.map{$0.note}+next.revisions.map{$0.note}).contains(where:{$0.templatePresentation != nil || $0.hasVisuals})
        let hasRows=(next.notes+next.deletedNotes.map{$0.note}+next.revisions.map{$0.note}).contains{$0.checklistRows != nil}
        let version=hasRows ? 13 : hasPresentation ? 12 : hasStickers ? 11 : (hasD ? 10 : (hasC ? 9 : (hasB ? 8 : (hasA ? 7 : 6))))
        let table=try NotebookStickerAssets.encode(next.notes+next.deletedNotes.map{$0.note}+next.revisions.map{$0.note})
        let encoder=JSONEncoder();encoder.userInfo[.notebookStickerReferences]=true
        let data=try PaperVisualEnvelope.encode(WriteDocument(version:version,notes:next.notes,folders:next.folders,tags:next.tags,collections:next.collections,recentSearches:next.recentSearches,
            deletedNotes:next.deletedNotes.isEmpty ? nil : next.deletedNotes,revisions:next.revisions.isEmpty ? nil:next.revisions,
            stickerAssets:table.isEmpty ? nil:table),encoder:encoder)
        // Validate the complete encoded document before touching the on-disk
        // notebook; a malformed mutation must not replace the last valid snapshot.
        guard try decodeSnapshot(data) == next else { throw NotesError.invalidDocument }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        }
    }
}

struct NotesBook: Sendable {
    let store: FileNotesStore
    private(set) var notes: [Note] = []
    private(set) var folders: [NoteFolder] = []
    private(set) var tags: [NoteTag] = []
    private(set) var collections: [NoteCollection] = []
    private(set) var recentSearches: [String] = []
    private(set) var deletedNotes:[DeletedNote]=[]
    private(set) var revisions:[NoteRevision]=[]
    private(set) var isReadable = false
    var allCollections: [NoteCollection] { NoteCollection.builtins + collections }
    var snapshotValue:NotesSnapshot {NotesSnapshot(notes:notes,folders:folders,tags:tags,collections:collections,recentSearches:recentSearches,deletedNotes:deletedNotes,revisions:revisions)}

    mutating func reload() throws {
        isReadable = false
        notes = []
        folders = []
        tags = []; collections = []; recentSearches = [];deletedNotes=[];revisions=[]
        let snapshot = try store.snapshot()
        notes = snapshot.notes
        folders = snapshot.folders
        tags = snapshot.tags; collections = snapshot.collections; recentSearches = snapshot.recentSearches
        deletedNotes=snapshot.deletedNotes;revisions=snapshot.revisions
        isReadable = true
    }

    func visible(_ query: String) -> [Note] {
        searchNotebook(query).notes
    }

    /// The Home pager needs only the newest eight active records. Preserve
    /// exact timestamp/UUID tie ordering without scanning/sorting unrelated
    /// search categories or materializing a complete sorted notebook.
    func recentHomeNotes() -> [Note] {
        guard isReadable else { return [] }
        func before(_ a:Note,_ b:Note)->Bool{
            if a.updatedAt != b.updatedAt {return a.updatedAt>b.updatedAt}
            return a.id.uuidString<b.id.uuidString
        }
        var best:[Note]=[];best.reserveCapacity(8)
        for note in notes where !note.archived {
            let index=best.firstIndex{before(note,$0)} ?? best.count
            if index<8{best.insert(note,at:index);if best.count>8{best.removeLast()}}
        }
        return best
    }

    func searchNotebook(_ query: String) -> NotebookSearchResult {
        guard isReadable else { return NotebookSearchResult(notes: [], folders: [], tags: [], collections: []) }
        func key(_ text: String) -> Data {
            Data(text.lowercased().precomposedStringWithCanonicalMapping.utf8)
        }
        let term = key(cleaned(query))
        // Match literal normalized scalars (including Bengali combining characters)
        // rather than language-blind ASCII folding or regex interpretation.
        func matches(_ text: String) -> Bool { term.isEmpty || key(text).range(of: term) != nil }
        let matchedTags = tags.filter { matches($0.name) }
        let tagIDs = Set(matchedTags.map(\.id))
        let matchedNotes = notes.filter { note in
            !note.archived && (term.isEmpty || matches(note.title) || matches(searchableNoteText(note)) ||
                               !tagIDs.isDisjoint(with: note.tags))
        }.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        return NotebookSearchResult(notes: matchedNotes,
            folders: folders.filter { matches($0.name) || matches($0.description) },
            tags: matchedTags,
            collections: allCollections.filter { matches($0.name) || matches($0.description) })
    }

    @discardableResult
    mutating func save(id: UUID?, title: String, body: String, now: Date = Date(),
                       newID: UUID = UUID(), folderId: String? = nil, assignFolder: Bool = false, initialCollectionID: String? = nil, expectedNote: Note? = nil, artworkIndex: Int? = nil, assignArtwork: Bool = false, themeIndex:Int?=nil, assignTheme:Bool=false) throws -> Note {
        guard isReadable else { throw NotesError.unreadable }
        if let id, let expectedNote, notes.first(where: { $0.id == id }) != expectedNote {
            throw NotesError.changedOnDisk
        }
        if assignArtwork, let artworkIndex, !(0...19).contains(artworkIndex) { throw NotesError.invalidMetadata }
        if assignTheme,let themeIndex,!(0...19).contains(themeIndex){throw NotesError.invalidMetadata}
        var next = notes
        let targetFolder = assignFolder ? folderId : notes.first(where: { $0.id == id })?.folderId
        guard targetFolder == nil || folders.contains(where: { $0.id == targetFolder }) else { throw NotesError.invalidFolder }
        var value = notes.first(where: { $0.id == id }) ?? Note(id: id ?? newID, title: title, body: body, updatedAt: now, folderId: targetFolder,richVersion:1)
        if value.richVersion == 1 {value.richRuns=RichTextCore.remap(old:value.body,new:body,runs:value.richRuns)}
        value.title = title; value.body = body; value.updatedAt = now; value.folderId = targetFolder
        if assignArtwork { value.artworkIndex = artworkIndex;value.customCover=nil;value.paperCoverIndex=nil;value.hideCover=nil }
        if assignTheme {value.themeIndex=themeIndex;value.paperColor=nil;value.penColor=nil}
        // Collection-origin metadata belongs to the initial atomic save. Editing
        // an existing note must not implicitly modify its labels or archive status.
        if id == nil, let collectionID = initialCollectionID {
            switch collectionID {
            case "favorites": value.favorite = true
            case "pinned": value.pinned = true
            case "archived": value.archived = true;value.archivedAt=now
            case "today", "recent": break
            default:
                if collectionID.hasPrefix("tag:") {
                    let tag = String(collectionID.dropFirst(4))
                    guard tags.contains(where: { $0.id == tag }) else { throw NotesError.invalidMetadata }
                    value.tags = [tag]
                } else {
                    guard let collection = collections.first(where: { $0.id == collectionID }) else { throw NotesError.invalidMetadata }
                    value.tags = collection.initialTagIDs
                    // The editor opens detail once this new note is committed,
                    // so record that imminent view in the same transaction.
                    if collection.requireAttachment { value.viewedAt = now }
                }
            }
        }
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

    func makeEditorDraft(note: Note?, folderId: String?, initialCollectionID: String?, kind: NoteKind) throws -> EditorDraft {
        guard isReadable else { throw NotesError.unreadable }
        var draft = EditorDraft(note: note, folderId: folderId, kind: kind, origin: initialCollectionID)
        if note == nil, let origin = initialCollectionID {
            switch origin {
            case "favorites": draft.favorite = true
            case "pinned": draft.pinned = true
            case "archived": draft.archived = true
            case "today", "recent": break
            default:
                if origin.hasPrefix("tag:") {
                    let id = String(origin.dropFirst(4))
                    guard tags.contains(where: { $0.id == id }) else { throw NotesError.invalidMetadata }
                    draft.tags = [id]
                } else {
                    guard let collection = collections.first(where: { $0.id == origin }) else { throw NotesError.invalidMetadata }
                    draft.tags = collection.initialTagIDs
                }
            }
        }
        return draft
    }

    @discardableResult
    mutating func saveEditorDraft(_ draft: EditorDraft, now: Date = Date()) throws -> Note {
        guard isReadable else { throw NotesError.unreadable }
        guard draft.validContent else { throw NotesError.emptyNote }
        guard draft.validStructure,
              draft.folderId == nil || folders.contains(where: { $0.id == draft.folderId }),
              Set(draft.tags).isSubset(of: Set(tags.map(\.id))) else { throw NotesError.invalidMetadata }
        let current = notes.first(where: { $0.id == draft.id })
        // Retry after commit/draft-cleanup interruption must never create a
        // second identity or replace a newer note.
        if let current, draft.matchesCommitted(current) { try commit(notes); return current }
        if let original = draft.original {
            guard let current, original.sameEditorVersion(current) else { throw NotesError.changedOnDisk }
            let baseline=EditorDraft(note:original,folderId:original.folderId,kind:original.kind,origin:draft.origin,id:draft.id)
            if draft.sameContent(baseline) {try commit(notes);return current}
        } else if current != nil {
            throw NotesError.duplicateNote
        }
        var value = current ?? Note(id: draft.id, title: draft.title, body: draft.body, updatedAt: now)
        value.title = draft.title; value.body = draft.body; value.updatedAt = now
        value.folderId = draft.folderId; value.kind = draft.kind; value.artworkIndex = draft.artworkIndex;value.customCover=draft.customCover;value.paperCoverIndex=draft.paperCoverIndex;value.checklistDueAt=draft.checklistDueAt;value.hideCover=draft.hideCover;value.themeIndex=draft.themeIndex;value.paperColor=draft.paperColor;value.penColor=draft.penColor
        value.richVersion=draft.richVersion;value.richRuns=draft.richRuns
        if draft.richVersion==1 { value.preserveLegacySource(draft.effectiveLegacySource) }
        value.tags = draft.tags; value.pinned = draft.pinned; value.favorite = draft.favorite
        if value.archived != draft.archived{value.archivedAt=draft.archived ? now:nil}
        value.archived = draft.archived; value.attachments = draft.attachments;value.stickers=draft.stickers;value.templatePresentation=draft.templatePresentation;value.checklistRows=draft.checklistRows;value.inlineVisuals=draft.inlineVisuals;value.coverVisual=draft.coverVisual;value.paperVisual=draft.paperVisual
        if current == nil, let origin = draft.origin, collections.first(where: { $0.id == origin })?.requireAttachment == true {
            value.viewedAt = now
        }
        let next = current == nil ? notes + [value] : notes.map { $0.id == value.id ? value : $0 }
        // Sidecar is prepared before the durable write; only the exact
        // committed notebook revision can later enter the desk ledger.
        try NotesPersistence.transaction{
            guard try store.snapshot()==snapshotValue else{throw NotesError.changedOnDisk}
            try DeskActualCommitIntent.prepare(store.url,old:current,new:value,now:now)
            try commit(next)
        }
        return value
    }

    /// User-confirmed deletion accepts a view timestamp written after the
    /// confirmation was shown, but never a changed note, cover or attachment.
    /// Keep the underlying full-snapshot CAS (including unrelated records).
    mutating func deleteEditorNote(_ expected: Note) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard let latest=notes.first(where:{$0.id==expected.id}) else {
            // A retry after an already successful deletion remains idempotent,
            // but still checks the snapshot against the current disk.
            try commit(notes)
            return
        }
        guard expected.sameEditorVersion(latest) else {throw NotesError.changedOnDisk}
        try delete(id:latest.id,expectedNote:latest)
    }

    /// All former note deletes become reversible; explicit permanent APIs are separate.
    mutating func delete(id:UUID,expectedNote:Note?=nil)throws {try moveToTrash(id:id,expectedNote:expectedNote)}
    mutating func moveToTrash(id:UUID,expectedNote:Note?=nil)throws{
        guard isReadable else{throw NotesError.unreadable}
        guard let note=notes.first(where:{$0.id==id}) else{throw NotesError.missingNote}
        if let expectedNote,note != expectedNote{throw NotesError.changedOnDisk}
        try commit(notes.filter{$0.id != id},nextDeletedNotes:[DeletedNote(note:note,deletedAt:Date())]+deletedNotes)
    }
    private func validateSelected(_ selected:[Note])throws{
        guard !selected.isEmpty,Set(selected.map(\.id)).count==selected.count,
              selected.allSatisfy({n in notes.first(where:{$0.id==n.id})==n}) else{throw NotesError.changedOnDisk}
    }
    mutating func moveToTrashBatch(expected:[Note])throws{
        guard isReadable else{throw NotesError.unreadable}
        try validateSelected(expected)
        let ids=Set(expected.map(\.id)),stamp=Date()
        try commit(notes.filter{!ids.contains($0.id)},nextDeletedNotes:expected.map{DeletedNote(note:$0,deletedAt:stamp)}+deletedNotes)
    }
    mutating func restoreArchived(expected:[Note])throws{
        guard isReadable else{throw NotesError.unreadable}
        try validateSelected(expected)
        guard expected.allSatisfy(\.archived) else{throw NotesError.invalidMetadata}
        let ids=Set(expected.map(\.id))
        try commit(notes.map{n in var value=n;if ids.contains(n.id){value.archived=false;value.archivedAt=nil};return value})
    }
    private func restoredRecord(_ deleted:DeletedNote,remap:Bool,folderId:String?,tagIDs:[String]?)throws->Note{
        var note=deleted.note
        guard !notes.contains(where:{$0.id==note.id}) else{throw NotesError.duplicateNote}
        if remap{
            guard let tagIDs else{throw NotesError.invalidMetadata}
            note.folderId=folderId;note.tags=tagIDs
        }else{
            guard folderId==nil,tagIDs==nil else{throw NotesError.invalidMetadata}
        }
        guard note.folderId==nil || folders.contains(where:{$0.id==note.folderId}) else{throw NotesError.invalidFolder}
        guard Set(note.tags).count==note.tags.count,Set(note.tags).isSubset(of:Set(tags.map(\.id))) else{throw NotesError.invalidMetadata}
        return note
    }
    mutating func restoreDeleted(id:UUID,remap:Bool=false,folderId:String?=nil,tagIDs:[String]?=nil)throws{
        guard isReadable else{throw NotesError.unreadable}
        guard let deleted=deletedNotes.first(where:{$0.id==id}) else{throw NotesError.missingNote}
        let restored=try restoredRecord(deleted,remap:remap,folderId:folderId,tagIDs:tagIDs)
        try commit(notes+[restored],nextDeletedNotes:deletedNotes.filter{$0.id != id})
    }
    private func validateDeletedSelection(_ expected:[DeletedNote])throws{
        guard !expected.isEmpty,Set(expected.map(\.id)).count==expected.count,
            expected.allSatisfy({d in deletedNotes.first(where:{$0.id==d.id})==d}) else{throw NotesError.changedOnDisk}
    }
    mutating func restoreDeletedBatch(expected:[DeletedNote])throws{
        guard isReadable else{throw NotesError.unreadable}
        try validateDeletedSelection(expected)
        let restored=try expected.map{try restoredRecord($0,remap:false,folderId:nil,tagIDs:nil)}
        let ids=Set(expected.map(\.id))
        try commit(notes+restored,nextDeletedNotes:deletedNotes.filter{!ids.contains($0.id)})
    }
    mutating func restoreAllDeleted(expected:[DeletedNote])throws{
        guard deletedNotes==expected else{throw NotesError.changedOnDisk}
        try restoreDeletedBatch(expected:expected)
    }
    /// Explicit confirmed permanent action only, and remove only this note's history.
    mutating func permanentlyDelete(id:UUID,expected:DeletedNote?=nil)throws{
        guard isReadable else{throw NotesError.unreadable}
        guard let actual=deletedNotes.first(where:{$0.id==id}) else{throw NotesError.missingNote}
        if let expected,expected != actual{throw NotesError.changedOnDisk}
        try permanentlyDeleteBatch(expected:[actual])
    }
    mutating func permanentlyDeleteBatch(expected:[DeletedNote])throws{
        guard isReadable else{throw NotesError.unreadable}
        try validateDeletedSelection(expected)
        let ids=Set(expected.map(\.id))
        try commit(notes,nextDeletedNotes:deletedNotes.filter{!ids.contains($0.id)},nextRevisions:revisions.filter{!ids.contains($0.noteId)})
    }
    mutating func permanentlyDeleteAll(expected:[DeletedNote])throws{
        guard deletedNotes==expected else{throw NotesError.changedOnDisk}
        try permanentlyDeleteBatch(expected:expected)
    }
    mutating func restoreRevision(noteId:UUID,revisionId:UUID,expected:Note?=nil)throws{
        guard isReadable else{throw NotesError.unreadable}
        guard var live=notes.first(where:{$0.id==noteId}),
              let past=revisions.first(where:{$0.id==revisionId && $0.noteId==noteId})?.note else{throw NotesError.missingNote}
        if let expected,live != expected{throw NotesError.changedOnDisk}
        if live.sameRevisionContent(past){try commit(notes);return}
        live.replaceRevisionContent(past);live.updatedAt=Date()
        try commit(notes.map{$0.id==noteId ? live : $0})
    }
    mutating func deleteRevision(noteId:UUID,revisionId:UUID)throws{
        guard isReadable else{throw NotesError.unreadable}
        guard revisions.contains(where:{$0.noteId==noteId && $0.id==revisionId}) else{throw NotesError.missingNote}
        try commit(notes,nextRevisions:revisions.filter{!($0.noteId==noteId && $0.id==revisionId)})
    }

    @discardableResult
    mutating func createFolder(name: String, color: Int = 0, icon: Int = 0, description: String = "", cover: Int = -1,
                               paperIllustration:Int?=nil,pinned:Bool=false,parentId:String?=nil,customCover:NoteCoverImage?=nil,
                               catalogArtworkID:String?=nil,catalogArtworkSHA256:String?=nil) throws -> NoteFolder {
        guard isReadable else { throw NotesError.unreadable }
        let clean = cleaned(name)
        guard validName(clean), !folders.contains(where: { nameKey($0.name) == nameKey(clean) }),
              (0...7).contains(color), (0...15).contains(icon),
              description.utf16.count <= 160, (-1...5).contains(cover) else { throw NotesError.invalidFolder }
        let value=NoteFolder(id: UUID().uuidString, name: clean, art: cover >= 0 ? cover : folders.count % 6,
                             color:color,icon:icon,description:description,cover:cover,paperIllustration:paperIllustration,
                             pinned:pinned,parentId:parentId,customCover:customCover,
                             catalogArtworkID:catalogArtworkID,catalogArtworkSHA256:catalogArtworkSHA256)
        let next=folders+[value]
        guard validPaperFolder(value),validFolderGraph(next) else{throw NotesError.invalidFolder}
        try commit(notes,nextFolders:next)
        return value
    }

    /// Explicit edit preserves durable folder identity, children and original art.
    mutating func updateFolder(id:String,name:String,color:Int,icon:Int,description:String,cover:Int,
                               paperIllustration:Int?,pinned:Bool,parentId:String?,customCover:NoteCoverImage?) throws {
        let old=folders.first(where:{$0.id==id})
        let keep=old?.customCover==customCover && paperIllustration==nil
        try updateFolder(id:id,name:name,color:color,icon:icon,description:description,cover:cover,paperIllustration:paperIllustration,
            pinned:pinned,parentId:parentId,customCover:customCover,catalogArtworkID:keep ? old?.catalogArtworkID:nil,
            catalogArtworkSHA256:keep ? old?.catalogArtworkSHA256:nil)
    }
    mutating func updateFolder(id:String,name:String,color:Int,icon:Int,description:String,cover:Int,
                               paperIllustration:Int?,pinned:Bool,parentId:String?,customCover:NoteCoverImage?,
                               catalogArtworkID:String?,catalogArtworkSHA256:String?) throws {
        guard isReadable else{throw NotesError.unreadable}
        guard let old=folders.first(where:{$0.id==id}) else{throw NotesError.invalidFolder}
        let clean=cleaned(name)
        guard validName(clean),!folders.contains(where:{$0.id != id && nameKey($0.name)==nameKey(clean)}),
              (0...7).contains(color),(0...15).contains(icon),description.utf16.count<=160,(-1...5).contains(cover) else{throw NotesError.invalidFolder}
        let value=NoteFolder(id:id,name:clean,art:old.art,color:color,icon:icon,description:description,cover:cover,
                             paperIllustration:paperIllustration,pinned:pinned,parentId:parentId,customCover:customCover,
                             catalogArtworkID:catalogArtworkID,catalogArtworkSHA256:catalogArtworkSHA256)
        let next=folders.map{$0.id==id ? value : $0}
        guard validPaperFolder(value),validFolderGraph(next) else{throw NotesError.invalidFolder}
        try commit(notes,nextFolders:next)
    }

    /// Exact appearance-only CAS: -1 hides the Paper illustration, nil
    /// keeps Automatic and 0...8 remain the existing presets. The older app's
    /// existing validator refuses -1. Do not trim or rebuild historical names.
    mutating func updateFolderAppearance(expected:NoteFolder,color:Int,icon:Int,cover:Int,paperIllustration:Int?,customCover:NoteCoverImage?)throws{
        let keep=expected.customCover==customCover && paperIllustration==nil
        try updateFolderAppearance(expected:expected,color:color,icon:icon,cover:cover,paperIllustration:paperIllustration,customCover:customCover,
            catalogArtworkID:keep ? expected.catalogArtworkID:nil,catalogArtworkSHA256:keep ? expected.catalogArtworkSHA256:nil)
    }
    mutating func updateFolderAppearance(expected:NoteFolder,color:Int,icon:Int,cover:Int,paperIllustration:Int?,customCover:NoteCoverImage?,
                                         catalogArtworkID:String?,catalogArtworkSHA256:String?)throws{
        guard isReadable else{throw NotesError.unreadable}
        guard let actual=folders.first(where:{$0.id==expected.id}),actual==expected else{throw NotesError.changedOnDisk}
        guard (0...7).contains(color),(0...15).contains(icon),(-1...5).contains(cover) else{throw NotesError.invalidFolder}
        let updated=actual.withAppearance(color:color,icon:icon,cover:cover,paperIllustration:paperIllustration,customCover:customCover,
            catalogArtworkID:catalogArtworkID,catalogArtworkSHA256:catalogArtworkSHA256)
        guard validPaperFolder(updated) else{throw NotesError.invalidFolder}
        try commit(notes,nextFolders:folders.map{$0.id==actual.id ? updated:$0})
    }

    /// No cascade or silent relocation: require an explicitly selected empty leaf.
    mutating func deleteEmptyFolder(id:String) throws {
        guard isReadable else{throw NotesError.unreadable}
        guard folders.contains(where:{$0.id==id}),
              !folders.contains(where:{$0.parentId==id}),!notes.contains(where:{$0.folderId==id}),
              !collections.contains(where:{c in c.paperRules?.contains(.location(.folder(id)))==true}) else{throw NotesError.invalidFolder}
        try commit(notes,nextFolders:folders.filter{$0.id != id})
    }

    private func assigningTag(_ id:String,noteIDs:[UUID]?)throws->[Note]{
        guard let noteIDs else{return notes}
        let wanted=Set(noteIDs)
        guard wanted.count==noteIDs.count,wanted.isSubset(of:Set(notes.map(\.id))) else{throw NotesError.invalidMetadata}
        return notes.map{note in
            var n=note
            if wanted.contains(n.id) && !n.tags.contains(id){n.tags.append(id)}
            else if !wanted.contains(n.id) && n.tags.contains(id){n.tags.removeAll{$0==id}}
            return n
        }
    }
    @discardableResult
    mutating func createTag(name: String, color: Int = 0,pinned:Bool=false,noteIDs:[UUID]?=nil) throws -> NoteTag {
        guard isReadable else { throw NotesError.unreadable }
        let name = cleaned(name)
        guard validName(name), (0...7).contains(color), !tags.contains(where: { nameKey($0.name) == nameKey(name) }) else { throw NotesError.invalidMetadata }
        let tag = NoteTag(id: UUID().uuidString, name: name, color: color,pinned:pinned)
        try commit(try assigningTag(tag.id,noteIDs:noteIDs), nextTags: tags + [tag])
        return tag
    }

    mutating func editTag(id: String, name: String, color: Int? = nil,pinned:Bool?=nil,noteIDs:[UUID]?=nil) throws {
        guard isReadable else { throw NotesError.unreadable }
        let n = cleaned(name)
        guard validName(n), color.map({ (0...7).contains($0) }) ?? true, tags.contains(where: { $0.id == id }),
              !tags.contains(where: { $0.id != id && nameKey($0.name) == nameKey(n) }) else { throw NotesError.invalidMetadata }
        try commit(try assigningTag(id,noteIDs:noteIDs), nextTags: tags.map { $0.id == id ? NoteTag(id: id, name: n, color: color ?? $0.color,pinned:pinned ?? $0.pinned) : $0 })
    }

    mutating func deleteTag(id: String) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard tags.contains(where: { $0.id == id }) else { throw NotesError.invalidMetadata }
        let nextNotes = notes.map { note -> Note in
            var n = note; n.tags = n.tags.filter { $0 != id }; return n
        }
        let nextCollections = collections.map {
            NoteCollection(id: $0.id, name: $0.name, tagIDs: $0.tagIDs.filter { $0 != id },
                           matchAll: $0.matchAll, requireAttachment: $0.requireAttachment, description: $0.description,paperRules:$0.paperRules?.filter{ $0 != .tag(id) })
        }
        try commit(nextNotes, nextTags: tags.filter { $0.id != id }, nextCollections: nextCollections)
    }

    @discardableResult
    mutating func createCollection(name: String, tagIDs: [String] = [], matchAll: Bool = false,
                                   requireAttachment: Bool = false, description: String = "",paperRules:[PaperCollectionRule]?=nil) throws -> NoteCollection {
        guard isReadable else { throw NotesError.unreadable }
        let n = cleaned(name)
        guard validName(n), !allCollections.contains(where: { nameKey($0.name) == nameKey(n) }),
              description.utf16.count <= 240,
              Set(tagIDs).count == tagIDs.count, Set(tagIDs).isSubset(of: Set(tags.map(\.id))) else { throw NotesError.invalidMetadata }
        let value = NoteCollection(id: UUID().uuidString, name: n, tagIDs: tagIDs, matchAll: matchAll,
                                   requireAttachment: requireAttachment, description: description,paperRules:paperRules)
        guard paperRules.map({validPaperRules($0,folders:folders,tags:tags)}) ?? true else{throw NotesError.invalidMetadata}
        try commit(notes, nextCollections: collections + [value])
        return value
    }

    mutating func updateCollection(id: String, name: String, tagIDs: [String], matchAll: Bool? = nil,
                                   requireAttachment: Bool? = nil, description: String? = nil,paperRules:[PaperCollectionRule]?=nil) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard let original = collections.first(where: { $0.id == id }) else { throw NotesError.invalidMetadata }
        let matchAll = matchAll ?? original.matchAll
        let requireAttachment = requireAttachment ?? original.requireAttachment
        let description = description ?? original.description
        let rules=paperRules ?? original.paperRules
        guard rules.map({validPaperRules($0,folders:folders,tags:tags)}) ?? true else{throw NotesError.invalidMetadata}
        let n = cleaned(name)
        guard validName(n), collections.contains(where: { $0.id == id }), description.utf16.count <= 240,
              !allCollections.contains(where: { $0.id != id && nameKey($0.name) == nameKey(n) }),
              Set(tagIDs).count == tagIDs.count, Set(tagIDs).isSubset(of: Set(tags.map(\.id))) else { throw NotesError.invalidMetadata }
        try commit(notes, nextCollections: collections.map { $0.id == id ?
            NoteCollection(id: id, name: n, tagIDs: tagIDs, matchAll: matchAll, requireAttachment: requireAttachment, description: description,paperRules:rules) : $0 })
    }

    mutating func deleteCollection(id: String) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard collections.contains(where: { $0.id == id }) else { throw NotesError.invalidMetadata }
        try commit(notes, nextCollections: collections.filter { $0.id != id })
    }

    mutating func moveNote(id:UUID,folderId:String?,expected:Note?=nil) throws{
        guard isReadable else{throw NotesError.unreadable}
        guard var note=notes.first(where:{$0.id==id}) else{throw NotesError.missingNote}
        guard expected.map({$0==note}) ?? true else{throw NotesError.changedOnDisk}
        guard folderId==nil || folders.contains(where:{$0.id==folderId}) else{throw NotesError.invalidFolder}
        note.folderId=folderId
        try commit(notes.map{$0.id==id ? note : $0})
    }

    mutating func markViewed(id: UUID, now: Date = Date()) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard var note = notes.first(where: { $0.id == id }) else { throw NotesError.missingNote }
        note.viewedAt = max(note.viewedAt ?? now, now)
        try commit(notes.map { $0.id == id ? note : $0 })
    }

    mutating func bindOrdinaryChecklistRows(expected:Note,now:Date=Date())throws{
        guard let current=notes.first(where:{$0.id==expected.id}),current.sameEditorVersion(expected),current.kind == .checklist,current.templatePresentation?.layoutAttached != true else{throw NotesError.changedOnDisk}
        if current.checklistRows != nil{return}
        guard let rows=PaperChecklistRows.provision(current.body) else{throw NotesError.invalidMetadata}
        var updated=current;updated.checklistRows=rows
        try NotesPersistence.transaction{
            guard try store.snapshot()==snapshotValue else{throw NotesError.changedOnDisk}
            try DeskActualCommitIntent.prepare(store.url,old:current,new:updated,now:now)
            try commit(notes.map{$0.id==current.id ? updated:$0})
        }
    }

    mutating func toggleChecklist(id: UUID, line: Int, now: Date = Date()) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard var note = notes.first(where: { $0.id == id }) else { throw NotesError.missingNote }
        var lines = note.body.components(separatedBy: "\n")
        guard lines.indices.contains(line) else { throw NotesError.invalidMetadata }
        let text = lines[line] as NSString
        guard let parsed=RichTextCore.parseTaskLine(lines[line]) else {throw NotesError.invalidMetadata}
        let range=parsed.checkboxRange
        lines[line] = text.replacingCharacters(in: range, with: text.substring(with: range) == " " ? "x" : " ")
        let old=note
        let offset=lines.prefix(line).reduce(0){$0+$1.utf16.count+1}
        note.body = lines.joined(separator: "\n"); note.updatedAt = now
        if note.kind == .checklist,note.templatePresentation?.layoutAttached != true{
            note.checklistRows=PaperChecklistRows.replacing(old:old.body,new:note.body,prior:old.checklistRows,range:NSRange(location:offset+range.location,length:range.length),inserted:range.length,now:now)
        }
        try NotesPersistence.transaction{
            guard try store.snapshot()==snapshotValue else{throw NotesError.changedOnDisk}
            try DeskActualCommitIntent.prepare(store.url,old:old,new:note,now:now)
            try commit(notes.map { $0.id == id ? note : $0 })
        }
    }

    func collectionNotes(id: String, now: Date = Date(), calendar: Calendar = .current) -> [Note] {
        guard isReadable else { return [] }
        switch id {
        case "today": return visible("").filter { calendar.isDate($0.updatedAt, inSameDayAs: now) }
        case "favorites": return visible("").filter { $0.favorite || $0.pinned }
        case "recent":
            guard let beginning = calendar.date(byAdding: .day, value: -7, to: now) else { return [] }
            return visible("").filter { note in
                let activity = max(note.updatedAt, note.viewedAt ?? note.updatedAt)
                return activity >= beginning && activity <= now
            }.sorted { lhs, rhs in
                let a = max(lhs.updatedAt, lhs.viewedAt ?? lhs.updatedAt)
                let b = max(rhs.updatedAt, rhs.viewedAt ?? rhs.updatedAt)
                return a == b ? lhs.id.uuidString < rhs.id.uuidString : a > b
            }
        case "archived": return notes.filter(\.archived).sorted { $0.updatedAt > $1.updatedAt }
        default:
            if id.hasPrefix("tag:") {
                let tag = String(id.dropFirst(4))
                guard tags.contains(where: { $0.id == tag }) else { return [] }
                return visible("").filter { $0.tags.contains(tag) }
            }
            guard let collection = collections.first(where: { $0.id == id }) else { return [] }
            if let rules=collection.paperRules{return paperCollectionPreview(notes,rules:rules,matchAll:collection.matchAll,now:now)}
            let wanted = Set(collection.tagIDs)
            return visible("").filter { note in
                if collection.requireAttachment && note.attachments.isEmpty { return false }
                let actual = Set(note.tags)
                return wanted.isEmpty || (collection.matchAll ? wanted.isSubset(of: actual) : !wanted.isDisjoint(with: actual))
            }
        }
    }

    mutating func setNoteMetadata(id: UUID, pinned: Bool? = nil, favorite: Bool? = nil, archived: Bool? = nil, tags: [String]? = nil) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard var note = notes.first(where: { $0.id == id }) else { throw NotesError.missingNote }
        if let tags {
            guard Set(tags).count == tags.count, Set(tags).isSubset(of: Set(self.tags.map(\.id))) else { throw NotesError.invalidMetadata }
            note.tags = tags
        }
        if let pinned { note.pinned = pinned }
        if let favorite { note.favorite = favorite }
        if let archived,archived != note.archived {
            note.archived=archived
            note.archivedAt=archived ? Date():nil
        }
        try commit(notes.map { $0.id == id ? note : $0 })
    }

    mutating func addAttachment(id: UUID, name: String, data: Data,addedAt:Date?=Date(),sourceKind:NoteAttachmentKind? = .file) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard var note = notes.first(where: { $0.id == id }) else { throw NotesError.missingNote }
        let clean = cleaned(name)
        guard validName(clean), !data.isEmpty, data.count <= 10*1024*1024 else { throw NotesError.invalidMetadata }
        guard addedAt.map({$0.timeIntervalSince1970.isFinite}) ?? true else{throw NotesError.invalidMetadata}
        note.attachments.append(NoteAttachment(name:clean,data:data,addedAt:addedAt,sourceKind:sourceKind))
        try commit(notes.map { $0.id == id ? note : $0 })
    }
    /// One explicit actual batch unlink across selected notes; never deletes external file bytes.
    mutating func removeAttachments(expected:NotesSnapshot,selected:[(noteId:UUID,attachmentId:String)])throws{
        guard isReadable else{throw NotesError.unreadable}
        guard snapshotValue==expected else{throw NotesError.changedOnDisk}
        guard !selected.isEmpty else{throw NotesError.invalidMetadata}
        var byNote:[UUID:Set<String>]=[:]
        for pair in selected{
            guard byNote[pair.noteId,default:[]].insert(pair.attachmentId).inserted,
                  let owner=notes.first(where:{$0.id==pair.noteId}),
                  owner.attachments.contains(where:{$0.id==pair.attachmentId}) else{throw NotesError.changedOnDisk}
        }
        try commit(notes.map{n in
            guard let ids=byNote[n.id] else{return n}
            var value=n;value.attachments.removeAll{ids.contains($0.id)};return value
        })
    }
    mutating func removeAttachment(id: UUID, attachmentID: String) throws {
        guard isReadable else { throw NotesError.unreadable }
        guard var note = notes.first(where: { $0.id == id }) else { throw NotesError.missingNote }
        guard note.attachments.contains(where: { $0.id == attachmentID }) else { throw NotesError.invalidMetadata }
        note.attachments.removeAll { $0.id == attachmentID }
        try commit(notes.map { $0.id == id ? note : $0 })
    }

    mutating func rememberSearch(_ query: String) throws {
        guard isReadable else { throw NotesError.unreadable }
        let clean = cleaned(query)
        guard !clean.isEmpty, clean.utf16.count <= 240 else { return }
        let history = Array(([clean] + recentSearches.filter { nameKey($0) != nameKey(clean) }).prefix(12))
        if history != recentSearches { try commit(notes, nextSearches: history) }
    }
    mutating func clearRecentSearches() throws {
        guard isReadable else { throw NotesError.unreadable }
        if !recentSearches.isEmpty { try commit(notes, nextSearches: []) }
    }

    private mutating func commit(_ next:[Note],nextFolders:[NoteFolder]?=nil,nextTags:[NoteTag]?=nil,
                                 nextCollections:[NoteCollection]?=nil,nextSearches:[String]?=nil,
                                 nextDeletedNotes:[DeletedNote]?=nil,nextRevisions:[NoteRevision]?=nil)throws{
        let before=NotesSnapshot(notes:notes,folders:folders,tags:tags,collections:collections,recentSearches:recentSearches,
                                 deletedNotes:deletedNotes,revisions:revisions)
        let existing=Dictionary(uniqueKeysWithValues:notes.map{($0.id,$0)})
        let changed=next.compactMap{n->Note? in
            guard let old=existing[n.id],!old.sameRevisionContent(n) else{return nil}
            return old
        }
        let stamp=Date()
        let history=changed.map{NoteRevision(note:$0,capturedAt:stamp)}+(nextRevisions ?? revisions)
        let after=NotesSnapshot(notes:next,folders:nextFolders ?? folders,tags:nextTags ?? tags,
                                collections:nextCollections ?? collections,recentSearches:nextSearches ?? recentSearches,
                                deletedNotes:nextDeletedNotes ?? deletedNotes,revisions:history)
        do{try store.replace(after,expected:before)}
        catch{isReadable=false;throw error}
        notes=after.notes;folders=after.folders;tags=after.tags;collections=after.collections;recentSearches=after.recentSearches
        deletedNotes=after.deletedNotes;revisions=after.revisions
    }
}
