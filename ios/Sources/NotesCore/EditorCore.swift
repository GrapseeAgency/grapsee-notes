import Foundation

enum NoteKind: String, Codable, Equatable, Sendable { case note, checklist }
enum EditorFormat: String, Equatable {
    case bold, italic, underline, strikethrough, heading, bullet, ordered, checklist, quote, link, code, alignLeft, alignCenter, alignRight
}
func validNoteColor(_ value:String?)->Bool {
    guard let value else{return true}
    return RichTextCore.canonicalValue(key:"color",value:value)==value
}
struct NoteThemeColors: Codable, Equatable, Sendable {
    let background:String
    let ink:String
    let muted:String
    let accent:String
    let edge:String
    let secondary:String
}
struct NoteTheme: Codable, Identifiable, Equatable, Sendable {
    let id:String
    let index:Int
    let title:String
    let meaning:String
    let light:NoteThemeColors
    let dark:NoteThemeColors
}
struct NoteCover: Codable, Equatable, Sendable, Identifiable {
    let index:Int
    let title:String
    let meaning:String
    var id:Int {index}
}
struct NoteTemplate: Codable, Identifiable, Equatable, Sendable {
    let id:String
    let title:String
    let description:String
    let noteTitle:String
    let body:String
    let checklist:Bool
    let runs:[RichRun]
    // Ephemeral exact preview owner; never serialize into old template sidecars.
    var preparedPaper:PaperTemplatePresentation?=nil
    private enum CodingKeys:String,CodingKey{case id,title,description,noteTitle,body,checklist,runs}
    var kind:NoteKind {checklist ? .checklist:.note}
    var richRuns:[RichRun] {runs}
    var isValid:Bool {
        !id.isEmpty && !title.isEmpty && !noteTitle.isEmpty &&
        RichTextCore.valid(body:body,version:1,runs:runs)
    }
}
private struct NotePersonalizationCatalog: Codable {
    let version:Int
    let themes:[NoteTheme]
    let covers:[NoteCover]
    let templates:[NoteTemplate]
}
private let notePersonalizationCatalog:NotePersonalizationCatalog? = {
    #if SWIFT_PACKAGE
    let bundle=Bundle.module
    #else
    let bundle=Bundle.main
    #endif
    guard let url=bundle.url(forResource:"note-personalization",withExtension:"json"),
          let data=try? Data(contentsOf:url),
          let catalog=try? JSONDecoder().decode(NotePersonalizationCatalog.self,from:data),
          catalog.version==1,catalog.themes.count==20,catalog.covers.count==20,catalog.templates.count==20,
          catalog.themes.map(\.index)==Array(0..<20),catalog.covers.map(\.index)==Array(0..<20),
          Set(catalog.themes.map(\.id)).count==20,Set(catalog.templates.map(\.id)).count==20,
          catalog.templates.allSatisfy(\.isValid) else{return nil}
    return catalog
}()
let noteThemes=notePersonalizationCatalog?.themes ?? []
let noteCovers=notePersonalizationCatalog?.covers ?? []
let noteTemplates=notePersonalizationCatalog?.templates ?? []

struct EditorTask: Identifiable, Equatable {
    let id: Int
    let text: String
    let checked: Bool
}

/// Checklist row IDs are line indices, not persistent task identifiers.
/// A delayed native action may only address rows in its exact displayed draft.
enum EditorTaskAction:Equatable,Sendable {
    case toggle(Int),delete([Int]),move(from:Int,to:Int)
}
struct EditorTaskActionSource:Sendable {
    let draftID:UUID
    private let body:String
    init(_ draft:EditorDraft){draftID=draft.id;body=draft.body}
    func matches(_ draft:EditorDraft)->Bool{
        draft.id==draftID && draft.kind == .checklist && draft.body.utf16.elementsEqual(body.utf16)
    }
    @discardableResult func apply(_ action:EditorTaskAction,to draft:inout EditorDraft)->Bool{
        guard matches(draft) else{return false}
        let ids=Set(draft.tasks.map(\.id))
        switch action{
        case .toggle(let id):
            guard ids.contains(id) else{return false}
            draft.toggleTask(id)
        case .delete(let selected):
            guard !selected.isEmpty,Set(selected).count==selected.count,ids.isSuperset(of:selected) else{return false}
            for id in selected.sorted(by:>){draft.deleteTask(id)}
        case .move(let from,let to):
            guard from != to,ids.contains(from),ids.contains(to) else{return false}
            draft.moveTask(from,to)
        }
        return true
    }
}

/// Ephemeral, exact confirmation identity. The card's deferred callbacks
/// can neither confirm nor dismiss an unrelated later card.
struct EditorTaskActionRequest:Sendable{
    let token=UUID()
    let source:EditorTaskActionSource
    let action:EditorTaskAction
}
struct EditorTaskConfirmationGate:Sendable{
    private(set) var current:EditorTaskActionRequest?
    private var committing:UUID?
    func matches(_ request:EditorTaskActionRequest)->Bool{current?.token==request.token}
    mutating func present(_ request:EditorTaskActionRequest)->Bool{
        guard current==nil else{return false}
        current=request;committing=nil;return true
    }
    mutating func begin(_ request:EditorTaskActionRequest)->Bool{
        guard matches(request),committing==nil else{return false}
        committing=request.token;return true
    }
    mutating func cancel(_ request:EditorTaskActionRequest)->Bool{
        guard matches(request) else{return false}
        invalidate();return true
    }
    mutating func take(_ request:EditorTaskActionRequest)->EditorTaskActionRequest?{
        guard matches(request),committing==request.token,let accepted=current else{return nil}
        invalidate();return accepted
    }
    mutating func invalidate(){current=nil;committing=nil}
}

/// Actual line order and visible content; a nil checkbox is real prose.
struct EditorBlock: Identifiable, Equatable {
    let id:Int
    let text:String
    let checked:Bool?
    let textRange:NSRange
}

struct EditorDraft: Codable, Equatable, Sendable {
    var id: UUID
    let original: Note?
    let origin: String?
    var title: String
    var body: String {
        didSet {
            // An edit not bound to a known field must not reinterpret text
            // under a different structural label. Retain all typed metadata.
            if !oldValue.utf16.elementsEqual(body.utf16){checklistRows=nil}
            if let p=templatePresentation,p.layoutAttached,!oldValue.utf16.elementsEqual(body.utf16) {
                templatePresentation=p.detached()
            }
        }
    }
    var updatedAt: Date
    var folderId: String?
    var artworkIndex: Int?
    var customCover:NoteCoverImage?
    var paperCoverIndex:Int?
    var checklistDueAt:Date?
    var hideCover:Bool?
    var themeIndex:Int?
    var paperColor:String?
    var penColor:String?
    var tags: [String]
    var pinned: Bool
    var favorite: Bool
    var archived: Bool
    var attachments: [NoteAttachment]
    var kind: NoteKind{didSet{if kind != .checklist{checklistRows=nil}}}
    var richVersion: Int? = nil
    var legacyTextSource: String? = nil
    private var storedRichRuns: [RichRun]? = nil
    private var storedTypingStyles: [String:String]? = nil
    @SparseVisual var inlineVisuals:[PaperInlineVisual]? = nil
    @SparseVisual var coverVisual:PaperVisual? = nil
    @SparseVisual var paperVisual:PaperVisual? = nil
    var hasVisuals:Bool{inlineVisuals != nil || coverVisual != nil || paperVisual != nil}
    @SparsePaperTemplate var templatePresentation:PaperTemplatePresentation? = nil
    @SparseChecklistRows var checklistRows:PaperChecklistRows?=nil
    var hasChecklistIdentity:Bool{checklistRows != nil || original?.checklistRows != nil}
    var hasTemplateMetadata:Bool{templatePresentation != nil || original?.templatePresentation != nil || hasVisuals || original?.hasVisuals==true}
    @SparseNoteStickerPlacements private var stickerPlacements:[NoteStickerPlacement] = []
    var stickers:[NoteStickerPlacement]{get{stickerPlacements}set{stickerPlacements=newValue}}
    var hasStickerMetadata:Bool{!stickerPlacements.isEmpty || original?.hasStickerMetadata==true}
    var richRuns: [RichRun] { get { storedRichRuns ?? [] } set { storedRichRuns=newValue.isEmpty ? nil : newValue } }
    var typingStyles: [String:String] { get { storedTypingStyles ?? [:] } set { storedTypingStyles=newValue.isEmpty ? nil : newValue } }
    var selectionLocation = 0
    var selectionLength = 0

    init(note: Note?, folderId: String?, kind: NoteKind, origin: String? = nil, id: UUID = UUID()) {
        self.id = note?.id ?? id
        original = note; self.origin = origin
        title = note?.title ?? ""; body = note?.body ?? ""; updatedAt = note?.updatedAt ?? Date()
        self.folderId = note?.folderId ?? folderId
        artworkIndex = note?.artworkIndex;customCover=note?.customCover;paperCoverIndex=note?.paperCoverIndex;checklistDueAt=note?.checklistDueAt;hideCover=note?.hideCover;themeIndex=note?.themeIndex;paperColor=note?.paperColor;penColor=note?.penColor; tags = note?.tags ?? []; pinned = note?.pinned ?? false
        favorite = note?.favorite ?? false; archived = note?.archived ?? false
        attachments = note?.attachments ?? []; self.kind = note?.kind ?? kind
        richVersion=note?.richVersion;richRuns=note?.richRuns ?? [];legacyTextSource=note?.legacyTextSource;stickers=note?.stickers ?? [];templatePresentation=note?.templatePresentation;checklistRows=note?.checklistRows;inlineVisuals=note?.inlineVisuals;coverVisual=note?.coverVisual;paperVisual=note?.paperVisual
        if note == nil {richVersion=1}
        else {promoteLegacy()}
    }

    /// Explicit durable artwork selection. Custom and preset are mutually
    /// exclusive, so Automatic really restores the decorative default.
    @discardableResult
    mutating func selectArtwork(_ index:Int?)->Bool {
        guard index.map({(0...19).contains($0)}) ?? true else{return false}
        coverVisual=nil;artworkIndex=index;customCover=nil;paperCoverIndex=nil;hideCover=nil
        return true
    }
    @discardableResult
    mutating func setCustomCover(_ image:NoteCoverImage)->Bool {
        guard image.isValid else{return false}
        coverVisual=nil;customCover=image;artworkIndex=nil;paperCoverIndex=nil;hideCover=nil
        return true
    }
    @discardableResult
    mutating func selectPaperCover(_ index:Int?)->Bool {
        guard validPaperCover(index,artworkIndex:nil,customCover:nil) else{return false}
        coverVisual=nil;artworkIndex=nil;customCover=nil;paperCoverIndex=index;hideCover=nil
        return true
    }
    @discardableResult mutating func removeCover()->Bool {
        coverVisual=nil;artworkIndex=nil;customCover=nil;paperCoverIndex=nil;hideCover=true;return true
    }
    var hasPaperCoverMetadata:Bool {paperCoverIndex != nil || original?.paperCoverIndex != nil}
    var hasBatchBCoverMetadata:Bool {(paperCoverIndex ?? -1)>=3 || (original?.paperCoverIndex ?? -1)>=3}
    var hasBatchDMetadata:Bool {original?.archivedAt != nil || (paperCoverIndex ?? -1)>=10 || (original?.paperCoverIndex ?? -1)>=10}
    var hasBatchCMetadata:Bool {(paperCoverIndex ?? -1)>=5 || (original?.paperCoverIndex ?? -1)>=5 || checklistDueAt != nil || original?.checklistDueAt != nil || hideCover != nil || original?.hideCover != nil ||
        attachments.contains(where:{$0.hasPaperMetadata}) || original?.attachments.contains(where:{$0.hasPaperMetadata})==true}
    @discardableResult
    mutating func applyTheme(_ index:Int?)->Bool {
        guard index.map({(0...19).contains($0)}) ?? true else{return false}
        themeIndex=index;paperColor=nil;penColor=nil
        return true
    }
    @discardableResult
    mutating func setPaperColor(_ value:String?)->Bool {
        if let value,RichTextCore.canonicalValue(key:"color",value:value)==nil{return false}
        paperColor=value.flatMap{RichTextCore.canonicalValue(key:"color",value:$0)}
        return true
    }
    @discardableResult
    mutating func setPenColor(_ value:String?)->Bool {
        if let value,RichTextCore.canonicalValue(key:"color",value:value)==nil{return false}
        penColor=value.flatMap{RichTextCore.canonicalValue(key:"color",value:$0)}
        return true
    }
    /// Templates are deliberate, editable starter content. A nonempty
    /// title/body/attachment-bearing draft requires explicit replacement
    /// consent; folder, theme, artwork, tags and attachments stay intact.
    @discardableResult
    mutating func applyTemplate(_ template:NoteTemplate,replaceConfirmed:Bool=false)->Bool {
        guard template.isValid,replaceConfirmed || !hasWrittenContent else{return false}
        if let p=template.preparedPaper {
            guard p.templateId==template.id,let d=PaperDocumentTemplates.resolve(p),p.isValid(body:d.initialBody),
                  d.groups.map(\.key)==p.groups.map(\.key),RichTextCore.valid(body:d.initialBody,version:1,runs:d.initialRuns) else{return false}
            title=d.initialTitle;body=d.initialBody;kind=template.kind;richRuns=d.initialRuns;templatePresentation=p;checklistRows=nil
            if artworkIndex==nil,customCover==nil,paperCoverIndex==nil,hideCover != true,let index=PaperDocumentTemplates.defaultCover(template.id){_ = selectPaperCover(index)}
        }else{
            templatePresentation=nil;title=template.noteTitle;body=template.body;kind=template.kind;richRuns=template.richRuns
            if kind == .checklist{checklistRows=PaperChecklistRows.provision(body,new:true)}
        }
        richVersion=1;typingStyles=[:]
        selectionLocation=body.utf16.count;selectionLength=0
        return true
    }
    /// The editor passes the field instance and rendered text, not a persistent offset.
    /// A stale keyboard callback cannot type into a different template application.
    mutating func replacePaperField(id:String,expected:String,newValue:String,preferred:NSRange?=nil)->Bool {
        guard let p=templatePresentation,let range=p.fieldRanges(body:body)?[id],
            let result=p.replacingField(id:id,expected:expected,with:newValue,body:body,runs:richRuns) else{return false}
        if expected.utf16.elementsEqual(newValue.utf16){return true}
        let change=RichTextCore.replacement(old:expected,new:newValue,preferred:preferred)
        let exact=NSRange(location:range.location+change.start,length:change.oldEnd-change.start)
        replaceText(result.0,replacing:exact)
        templatePresentation=result.2
        return true
    }

    func leadWordRange()->NSRange? {
        let source=body as NSString
        guard source.length>0 else{return nil}
        let current=RichTextCore.clamped(selection,in:body)
        var range=source.lineRange(for:NSRange(location:current.location,length:0))
        if kind == .checklist,let block=blocks.first(where:{$0.textRange.location<=current.location && current.location<=NSMaxRange($0.textRange)}) {
            range=block.textRange
        }
        return RichTextCore.firstWordRange(body:body,within:range)
    }
    @discardableResult
    private mutating func applyLeadWord(_ enabled:Bool,toggle:Bool)->Bool {
        guard let word=leadWordRange() else{return false}
        let on=enabled && !(toggle && RichTextCore.covers(richRuns,key:"lead-word",value:"true",range:word))
        richRuns=RichTextCore.apply(richRuns,key:"lead-word",value:on ? "true":nil,range:word)
        typingStyles.removeValue(forKey:"lead-word");richVersion=1
        return true
    }

    mutating func promoteLegacy() {
        guard richVersion==nil else{return}
        let projected=RichTextCore.importLegacy(body,kind:kind)
        if legacyTextSource==nil,
           Array(body.utf16) != Array(projected.body.utf16) || !projected.runs.isEmpty || projected.kind != kind {
            legacyTextSource=original?.body ?? body
        }
        let priorRows=checklistRows
        body=projected.body;richRuns=projected.runs;kind=projected.kind;richVersion=1
        if let priorRows,priorRows.valid(body:body,kind:kind,template:templatePresentation){checklistRows=priorRows}
        selectionLocation=min(selectionLocation,body.utf16.count);selectionLength=0
    }

    mutating func replaceText(_ value:String,replacing explicitRange:NSRange?=nil) {
        guard Array(value.utf16) != Array(body.utf16) else{return}
        let change=RichTextCore.replacement(old:body,new:value,preferred:explicitRange ?? selection)
        let prior=templatePresentation,oldBody=body,oldRows=checklistRows
        let source=body as NSString
        let inserted=(value as NSString).substring(with:NSRange(location:change.start,length:change.newEnd-change.start))
        let atParagraphEnd=change.start==source.length || (change.start<source.length && source.character(at:change.start)==10)
        let inherited=RichTextCore.styles(at:change.start,body:body,runs:richRuns)
        let startsNormal=kind == .note && change.start==change.oldEnd && inserted=="\n" && atParagraphEnd &&
            ((typingStyles["heading"] ?? inherited["heading"] ?? "") != "" || (typingStyles["bold"] ?? inherited["bold"]) == "true")
        richRuns=RichTextCore.replaceRange(old:body,new:value,runs:richRuns,start:change.start,oldEnd:change.oldEnd,
                                          newEnd:change.newEnd,typing:typingStyles)
        var retained:PaperTemplatePresentation?
        if let p=prior,let ranges=p.fieldRanges(body:body){
            let owners=ranges.filter{$0.value.location<=change.start && NSMaxRange($0.value)>=change.oldEnd}
            if owners.count==1,let owner=owners.first{
                let before=source.substring(with:owner.value) as NSString
                let within=NSRange(location:change.start-owner.value.location,length:change.oldEnd-change.start)
                let next=before.replacingCharacters(in:within,with:inserted)
                if let result=p.replacingField(id:owner.key,expected:before as String,with:next,body:body,runs:[]),result.0.utf16.elementsEqual(value.utf16){retained=result.2}
            }
        }
        body=value;if let retained{templatePresentation=retained};richVersion=1
        if kind == .checklist,prior?.layoutAttached != true{
            checklistRows=PaperChecklistRows.replacing(old:oldBody,new:body,prior:oldRows,range:NSRange(location:change.start,length:change.oldEnd-change.start),inserted:change.newEnd-change.start)
        }
        selectionLocation=change.newEnd;selectionLength=0
        if startsNormal {
            // Keep the original styled paragraph. The new body paragraph has
            // explicit no-inheritance overrides, including all inline marks.
            typingStyles=Dictionary(uniqueKeysWithValues:RichTextCore.allKeys.map{($0,"")})
            // A following existing separator belongs to the newly created
            // blank paragraph, not to the preceding heading/bold paragraph.
            let newSource=body as NSString
            if selectionLocation<newSource.length,newSource.character(at:selectionLocation)==10 {
                let emptyRange=NSRange(location:selectionLocation,length:1)
                for key in RichTextCore.allKeys {
                    richRuns=RichTextCore.apply(richRuns,key:key,value:nil,range:emptyRange)
                }
            }
        }
    }
    /// Native Return/Backspace preflight for an empty structured paragraph.
    /// Return on text stays normal insertion/continuation; Backspace on text
    /// stays actual deletion. Never consume a selected text deletion or an IME
    /// composition, and never alter checklist row structure.
    @discardableResult
    mutating func handleBlockInput(range:NSRange,replacement:String)->Bool {
        guard kind == .note else{return false}
        let source=body as NSString
        guard range.location>=0,range.location<=source.length,
              range.length>=0,range.length<=source.length-range.location else{return false}
        let caret:Int
        if replacement=="\n",range.length==0 {caret=range.location}
        else if replacement.isEmpty,range.length==1,
                source.character(at:range.location)==10 {caret=NSMaxRange(range)}
        else{return false}
        guard caret==0 || source.character(at:caret-1)==10 else{return false}
        let paragraph=source.lineRange(for:NSRange(location:caret,length:0))
        let text=source.substring(with:paragraph).trimmingCharacters(in:.newlines)
        guard text.isEmpty else{return false}
        let styles=RichTextCore.styles(at:caret,body:body,runs:richRuns)
        let keys=["list","quote","callout","indent"]
        let active=keys.filter {key in
            guard let value=typingStyles[key] ?? styles[key] else{return false}
            return !value.isEmpty
        }
        guard !active.isEmpty else{return false}
        for key in active {
            if paragraph.length>0 {richRuns=RichTextCore.apply(richRuns,key:key,value:nil,range:paragraph)}
            else if caret>0 {
                // A trailing empty paragraph has no range of its own. The
                // preceding final separator stores whether continuation is
                // active; clearing that separator survives durable note save.
                richRuns=RichTextCore.apply(richRuns,key:key,value:nil,range:NSRange(location:caret-1,length:1))
            }
            typingStyles[key]=""
        }
        richVersion=1;selectionLocation=caret;selectionLength=0
        return true
    }

    private mutating func replaceCanonicalRange(_ range:NSRange,with value:String,inherit:Bool=true) {
        let source=body as NSString
        let old=body,oldRows=checklistRows,ordinary=kind == .checklist && templatePresentation?.layoutAttached != true
        body=source.replacingCharacters(in:range,with:value)
        if ordinary{checklistRows=PaperChecklistRows.replacing(old:old,new:body,prior:oldRows,range:range,inserted:value.utf16.count)}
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
        let beforeLead=key=="lead-word" ? self:nil
        if let slashRange {
            let source=body as NSString
            guard slashRange.location>=0,slashRange.length>0,slashRange.length<=45,
                  slashRange.location<=source.length,slashRange.length<=source.length-slashRange.location,
                  selection.length==0,selection.location==NSMaxRange(slashRange),Range(slashRange,in:body) != nil else{return false}
            let token=source.substring(with:slashRange)
            let query=token.dropFirst()
            guard token.hasPrefix("/"),query.first != " ",
                  query.unicodeScalars.allSatisfy({CharacterSet.alphanumerics.contains($0) || $0.value==45 || $0.value==32}) else{return false}
            if slashRange.location>0 {
                let prior=source.substring(with:source.rangeOfComposedCharacterSequence(at:slashRange.location-1))
                guard prior.unicodeScalars.allSatisfy({CharacterSet.whitespacesAndNewlines.contains($0)}) else{return false}
            }
            replaceCanonicalRange(slashRange,with:"",inherit:false)
        }
        if key=="lead-word" {
            if applyLeadWord(!value.isEmpty,toggle:true){return true}
            if let beforeLead {self=beforeLead}
            return false
        }
        if key != "handoff" {applyStyle(key:key,value:value,toggle:RichTextCore.toggleKeys.contains(key))}
        return true
    }

    mutating func applyStyle(key rawKey:String,value rawValue:String,toggle:Bool=false) {
        let key=RichTextCore.canonicalKey(rawKey)
        if key=="lead-word" {
            guard rawValue.isEmpty || rawValue=="true" else{return}
            _=applyLeadWord(!rawValue.isEmpty,toggle:toggle)
            return
        }
        if key=="clear" {
            let selected=RichTextCore.clamped(selection,in:body)
            if selected.length==0 {
                typingStyles=Dictionary(uniqueKeysWithValues:RichTextCore.allKeys.map{($0,"")})
            } else {
                for style in RichTextCore.allKeys {
                    let range=RichTextCore.paragraphKeys.contains(style) ? RichTextCore.paragraphRange(selected,in:body) : selected
                    if style=="lead-word" {
                        richRuns.removeAll{$0.key==style && $0.start<NSMaxRange(selected) && $0.end>selected.location}
                    } else {richRuns=RichTextCore.apply(richRuns,key:style,value:nil,range:range)}
                }
                typingStyles=[:]
            }
            richVersion=1;return
        }
        if key=="list",rawValue=="checklist" {format(.checklist);return}
        let value=rawValue.isEmpty ? nil : RichTextCore.canonicalValue(key:key,value:rawValue)
        guard rawValue.isEmpty || value != nil else{return}
        if rawValue.isEmpty, !RichTextCore.booleanKeys.contains(key),
           !RichTextCore.allKeys.contains(key){return}
        let selected=RichTextCore.clamped(selection,in:body)
        if key=="link",selected.length==0 {
            if let value {
                // An explicit URL command at a caret creates visible linked
                // text, not an invisible pending hyperlink.
                replaceCanonicalRange(selected,with:value)
                richRuns=RichTextCore.apply(richRuns,key:key,value:value,
                    range:NSRange(location:selected.location,length:value.utf16.count))
                typingStyles[key]=""
            } else {
                let point=selected.location
                if let run=richRuns.first(where:{$0.key=="link" && $0.start<=point && point<$0.end}) ??
                    richRuns.first(where:{$0.key=="link" && $0.end==point}) {
                    richRuns=RichTextCore.apply(richRuns,key:key,value:nil,
                        range:NSRange(location:run.start,length:run.end-run.start))
                }
                typingStyles[key]=""
            }
            richVersion=1
            return
        }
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
    var hasWrittenContent:Bool {
        if !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return true}
        if kind == .checklist {return !intro.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || tasks.contains{!$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}}
        return !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    var validContent:Bool {validNoteStickers(stickers) && (hasWrittenContent || !attachments.isEmpty || customCover?.isValid == true || (original != nil && hideCover == true) || !stickers.isEmpty || templatePresentation != nil || hasVisuals)}
    var validStructure: Bool {
        (original == nil || original?.id == id) && (checklistRows?.valid(body:body,kind:kind,template:templatePresentation) ?? true) && (original.map{$0.checklistRows?.valid(body:$0.body,kind:$0.kind,template:$0.templatePresentation) ?? true} ?? true) && paperValidPlacements(inlineVisuals) && paperValidPlacements(original?.inlineVisuals) && (templatePresentation?.isValid(body:body) ?? true) &&
        (original.map{$0.templatePresentation?.isValid(body:$0.body) ?? true} ?? true) &&
        validNoteStickers(stickers) && (original?.validStickerMetadata ?? true) &&
        (artworkIndex.map { (0...19).contains($0) } ?? true) && (customCover.map{$0.isValid && artworkIndex==nil} ?? true) &&
        validPaperCover(paperCoverIndex,artworkIndex:artworkIndex,customCover:customCover) && validHiddenCover(hideCover,artworkIndex:artworkIndex,customCover:customCover,paperCoverIndex:paperCoverIndex) &&
        (checklistDueAt.map{$0.timeIntervalSince1970.isFinite} ?? true) &&
        (original.flatMap{$0.checklistDueAt}.map{$0.timeIntervalSince1970.isFinite} ?? true) &&
        (original?.attachments.allSatisfy{$0.validPaperMetadata} ?? true) &&
        (original.map{$0.archived || $0.archivedAt==nil} ?? true) &&
        (original.flatMap{$0.archivedAt}.map{$0.timeIntervalSince1970.isFinite} ?? true) &&
        (original.map{validPaperCover($0.paperCoverIndex,artworkIndex:$0.artworkIndex,customCover:$0.customCover) && validHiddenCover($0.hideCover,artworkIndex:$0.artworkIndex,customCover:$0.customCover,paperCoverIndex:$0.paperCoverIndex)} ?? true) && (themeIndex.map{(0...19).contains($0)} ?? true) && validNoteColor(paperColor) && validNoteColor(penColor) &&
        RichTextCore.valid(body:body,version:richVersion,runs:richRuns) &&
        (legacyTextSource==nil || richVersion==1) &&
        typingStyles.allSatisfy { RichTextCore.allKeys.contains($0.key) && ($0.value.isEmpty || RichTextCore.canonicalValue(key:$0.key,value:$0.value)==$0.value) } &&
        Set(tags).count == tags.count && Set(attachments.map(\.id)).count == attachments.count &&
        attachments.allSatisfy { !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            $0.name.utf16.count <= 120 && !$0.data.isEmpty && $0.byteCount <= 10*1024*1024 && $0.validPaperMetadata }
    }
    static func == (lhs:EditorDraft,rhs:EditorDraft)->Bool {
        lhs.id==rhs.id && lhs.original==rhs.original && lhs.origin==rhs.origin &&
        lhs.updatedAt==rhs.updatedAt && lhs.selectionLocation==rhs.selectionLocation &&
        lhs.selectionLength==rhs.selectionLength && lhs.typingStyles==rhs.typingStyles &&
        lhs.sameContent(rhs)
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
        artworkIndex == note.artworkIndex && customCover==note.customCover && paperCoverIndex==note.paperCoverIndex && checklistDueAt==note.checklistDueAt && hideCover==note.hideCover && themeIndex==note.themeIndex && paperColor==note.paperColor && penColor==note.penColor && tags == note.tags && pinned == note.pinned &&
        favorite == note.favorite && archived == note.archived && attachments == note.attachments && stickers==note.stickers && templatePresentation==note.templatePresentation && checklistRows==note.checklistRows && inlineVisuals==note.inlineVisuals && coverVisual==note.coverVisual && paperVisual==note.paperVisual && kind == note.kind &&
        richVersion==note.richVersion && richRuns==note.richRuns &&
        effectiveLegacySource.map({Array($0.utf16)})==note.legacyTextSource.map({Array($0.utf16)})
    }
    func sameContent(_ other: EditorDraft) -> Bool {
        Array(title.utf16)==Array(other.title.utf16) && Array(body.utf16)==Array(other.body.utf16) && folderId == other.folderId &&
        artworkIndex == other.artworkIndex && customCover==other.customCover && paperCoverIndex==other.paperCoverIndex && checklistDueAt==other.checklistDueAt && hideCover==other.hideCover && themeIndex==other.themeIndex && paperColor==other.paperColor && penColor==other.penColor && tags == other.tags && pinned == other.pinned &&
        favorite == other.favorite && archived == other.archived && attachments == other.attachments && stickers==other.stickers && templatePresentation==other.templatePresentation && checklistRows==other.checklistRows && inlineVisuals==other.inlineVisuals && coverVisual==other.coverVisual && paperVisual==other.paperVisual && kind == other.kind &&
        richVersion==other.richVersion && richRuns==other.richRuns &&
        legacyTextSource.map({Array($0.utf16)})==other.legacyTextSource.map({Array($0.utf16)})
    }

    private func taskMatch(_ line:String)->RichTaskLine? {RichTextCore.parseTaskLine(line)}
    var tasks:[EditorTask] {
        body.components(separatedBy:"\n").enumerated().compactMap { index,line in
            guard let parsed=taskMatch(line) else{return nil}
            return EditorTask(id:index,text:parsed.text,checked:parsed.checked)
        }
    }
    func taskTextRange(id:Int)->NSRange? {
        let lines=body.components(separatedBy:"\n")
        guard lines.indices.contains(id),let parsed=taskMatch(lines[id]) else{return nil}
        let offset=lines.prefix(id).reduce(0){$0+$1.utf16.count+1}
        return NSRange(location:offset+parsed.textRange.location,length:parsed.textRange.length)
    }

    var blocks:[EditorBlock] {
        var offset=0
        return body.components(separatedBy:"\n").enumerated().map { index,line in
            let length=line.utf16.count
            defer{offset+=length+1}
            if let parsed=taskMatch(line) {
                return EditorBlock(id:index,text:parsed.text,checked:parsed.checked,
                    textRange:NSRange(location:offset+parsed.prefixLength,length:parsed.text.utf16.count))
            }
            let text=richVersion==1 && kind == .checklist ? RichTextCore.checklistProseText(line) : line
            let visible=text.utf16.count
            return EditorBlock(id:index,text:text,checked:nil,
                textRange:NSRange(location:offset+length-visible,length:visible))
        }
    }
    func blockTextRange(id:Int)->NSRange? {blocks.first{$0.id==id}?.textRange}

    /// Enter in a real task either creates its following unchecked task at
    /// the exact caret or replaces an empty unchecked marker with true prose.
    /// Adjacent mixed paragraphs and all unselected text survive.
    @discardableResult
    mutating func enterChecklistTask(_ id:Int,selection local:NSRange)->Int? {
        let lines=body.components(separatedBy:"\n")
        guard kind == .checklist,lines.indices.contains(id),let parsed=taskMatch(lines[id]),
              Range(local,in:parsed.text) != nil,
              local.location>=0,local.length>=0,NSMaxRange(local)<=parsed.text.utf16.count else{return nil}
        let start=lines.prefix(id).reduce(0){$0+$1.utf16.count+1}
        if parsed.text.isEmpty,!parsed.checked,local.length==0 {
            replaceCanonicalRange(NSRange(location:start,length:parsed.prefixLength),with:"",inherit:false)
            typingStyles=[:]
            return selectionLocation
        }
        let canonical=NSRange(location:start+parsed.prefixLength+local.location,length:local.length)
        replaceCanonicalRange(canonical,with:"\n- [ ] ",inherit:false)
        typingStyles=[:]
        return selectionLocation
    }

    /// Edit one actual prose block without rearranging task rows. Literal
    /// task-looking prose is escaped internally, never promoted accidentally.
    mutating func editProseBlock(_ id:Int,text value:String,replacing explicitRange:NSRange?=nil) {
        let lines=body.components(separatedBy:"\n")
        guard kind == .checklist,lines.indices.contains(id),taskMatch(lines[id])==nil else{return}
        let oldLine=lines[id],oldText=RichTextCore.checklistProseText(oldLine)
        guard !oldText.utf16.elementsEqual(value.utf16) else{return}
        let lineStart=lines.prefix(id).reduce(0){$0+$1.utf16.count+1}
        let escape=oldLine.utf16.count-oldText.utf16.count
        let displayed=RichTextCore.replacement(old:oldText,new:value,preferred:explicitRange)
        let newLine=value.components(separatedBy:"\n").map(RichTextCore.encodeProseLine).joined(separator:"\n")
        let rawPreferred=NSRange(location:displayed.start+escape,length:displayed.oldEnd-displayed.start)
        let actual=RichTextCore.replacement(old:oldLine,new:newLine,preferred:rawPreferred)
        let inserted=(newLine as NSString).substring(with:NSRange(location:actual.start,length:actual.newEnd-actual.start))
        replaceCanonicalRange(NSRange(location:lineStart+actual.start,length:actual.oldEnd-actual.start),with:inserted)
        // Translate the displayed caret through all inserted internal escapes.
        let visiblePrefix=(value as NSString).substring(to:displayed.newEnd)
        let prefixLines=visiblePrefix.components(separatedBy:"\n")
        let fullLines=value.components(separatedBy:"\n")
        let escapedBefore=fullLines.prefix(prefixLines.count).reduce(0){$0+RichTextCore.encodeProseLine($1).utf16.count-$1.utf16.count}
        selectionLocation=lineStart+displayed.newEnd+escapedBefore
        selectionLength=0
    }
    @discardableResult
    mutating func enterChecklistProse(_ id:Int,selection local:NSRange)->Int? {
        guard let block=blocks.first(where:{$0.id==id && $0.checked==nil}),
              local.location>=0,local.length>=0,NSMaxRange(local)<=block.text.utf16.count,
              Range(local,in:block.text) != nil else{return nil}
        let value=(block.text as NSString).replacingCharacters(in:local,with:"\n")
        editProseBlock(id,text:value,replacing:local)
        return selectionLocation
    }
    @discardableResult
    mutating func appendChecklistProse()->Int? {
        guard kind == .checklist else{return nil}
        if let last=blocks.last,last.checked==nil,last.text.isEmpty {
            selection=NSRange(location:last.textRange.location,length:0)
            return selectionLocation
        }
        replaceCanonicalRange(NSRange(location:body.utf16.count,length:0),with:"\n",inherit:false)
        typingStyles=[:]
        return selectionLocation
    }

    private struct ProseSegment {
        let line:Int
        let introStart:Int
        let introEnd:Int
        let bodyStart:Int
        let bodyEnd:Int
        let lineStart:Int
    }
    private var proseSegments:[ProseSegment] {
        var result:[ProseSegment]=[]
        var bodyOffset=0,introOffset=0
        for (index,line) in body.components(separatedBy:"\n").enumerated() {
            let length=line.utf16.count
            if taskMatch(line)==nil {
                if !result.isEmpty {introOffset+=1}
                let escape=richVersion==1 && kind == .checklist ? RichTextCore.checklistProseOffset(line) : 0
                let visible=length-escape
                result.append(ProseSegment(line:index,introStart:introOffset,introEnd:introOffset+visible,
                                           bodyStart:bodyOffset+escape,bodyEnd:bodyOffset+length,lineStart:bodyOffset))
                introOffset+=visible
            }
            bodyOffset+=length+1
        }
        return result
    }
    func canonicalRangeForIntroSelection(_ selected:NSRange)->NSRange? {
        guard selected.location>=0,selected.length>=0,selected.location<=intro.utf16.count,
              selected.length<=intro.utf16.count-selected.location,Range(selected,in:intro) != nil else{return nil}
        if selected.length==0 && proseSegments.isEmpty{return NSRange(location:0,length:0)}
        let end=NSMaxRange(selected)
        guard let first=proseSegments.first(where:{$0.introStart<=selected.location && selected.location<=$0.introEnd}),
              let last=proseSegments.first(where:{$0.introStart<=end && end<=$0.introEnd}) else{return nil}
        let a=first.bodyStart+selected.location-first.introStart
        let b=last.bodyStart+end-last.introStart
        guard b>=a,b-a==selected.length else{return nil}
        return NSRange(location:a,length:b-a)
    }
    func introSelection(forCanonical selected:NSRange)->NSRange? {
        guard selected.location>=0,selected.length>=0,selected.location<=body.utf16.count,
              selected.length<=body.utf16.count-selected.location,Range(selected,in:body) != nil else{return nil}
        if selected.length==0 && selected.location==0 && proseSegments.isEmpty {return NSRange(location:0,length:0)}
        let end=NSMaxRange(selected)
        guard let first=proseSegments.first(where:{$0.bodyStart<=selected.location && selected.location<=$0.bodyEnd}),
              let last=proseSegments.first(where:{$0.bodyStart<=end && end<=$0.bodyEnd}) else{return nil}
        let a=first.introStart+selected.location-first.bodyStart
        let b=last.introStart+end-last.bodyStart
        guard b>=a,b-a==selected.length else{return nil}
        return NSRange(location:a,length:b-a)
    }

    var intro:String {
        get {body.components(separatedBy:"\n").filter{taskMatch($0)==nil}.map{
            richVersion==1 && kind == .checklist ? RichTextCore.checklistProseText($0) : $0
        }.joined(separator:"\n")}
        set {replaceIntro(newValue)}
    }
    mutating func replaceIntro(_ value:String,replacing explicitRange:NSRange?=nil) {
        let previous=intro
        let preferred=explicitRange ?? introSelection(forCanonical:selection)
        let replacement=RichTextCore.replacement(old:previous,new:value,preferred:preferred)
        var preferredByLine:[Int:NSRange]=[:]
        let visibleRange=NSRange(location:replacement.start,length:replacement.oldEnd-replacement.start)
        if let canonical=canonicalRangeForIntroSelection(visibleRange),
           let segment=proseSegments.first(where:{$0.bodyStart<=canonical.location && NSMaxRange(canonical)<=$0.bodyEnd}) {
            preferredByLine[segment.line]=NSRange(location:canonical.location-segment.lineStart,length:canonical.length)
        }
        var prose=value.components(separatedBy:"\n").map{kind == .checklist ? RichTextCore.encodeProseLine($0) : $0}
        if value.isEmpty{prose=[]}
        let oldLines=body.isEmpty ? [] : body.components(separatedBy:"\n")
        var next:[(Int?,String)]=[];var index=0
        for (lineIndex,line) in oldLines.enumerated() {
            if taskMatch(line) != nil {next.append((lineIndex,line))}
            else if index<prose.count {next.append((lineIndex,prose[index]));index+=1}
        }
        if index<prose.count {
            let firstTask=next.firstIndex{taskMatch($0.1) != nil} ?? next.count
            next.insert(contentsOf:prose[index...].map{(nil,$0)},at:firstTask)
        }
        let updated=RichTextCore.reassembleLines(old:body,runs:richRuns,rows:next,typing:typingStyles,preferred:preferredByLine)
        let oldBody=body,oldRows=checklistRows,ordinary=kind == .checklist && templatePresentation?.layoutAttached != true
        body=updated.0;richRuns=updated.1;richVersion=1
        if ordinary{checklistRows=PaperChecklistRows.reassembled(old:oldBody,new:body,prior:oldRows,order:next.map{$0.0})}
        selectionLocation=canonicalRangeForIntroSelection(NSRange(location:replacement.newEnd,length:0))?.location ?? min(selectionLocation,body.utf16.count)
        selectionLength=0
    }
    /// Explicit Add Task creates a genuine editable unchecked row. Preserve
    /// preceding blank prose instead of converting it into a checkbox.
    @discardableResult
    mutating func appendChecklistTask()->Int? {
        guard kind == .checklist else{return nil}
        let prefix=body.isEmpty ? "" : "\n"
        replaceCanonicalRange(NSRange(location:body.utf16.count,length:0),with:prefix+"- [ ] ",inherit:false)
        typingStyles=[:]
        return selectionLocation
    }
    mutating func addTask(_ text: String) {
        let value=text.components(separatedBy:.newlines).joined(separator:" ")
        guard !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        kind = .checklist
        let prefix = body.isEmpty ? "" : "\n"
        replaceCanonicalRange(NSRange(location:body.utf16.count,length:0),with:prefix+"- [ ] "+value,inherit:false)
    }
    mutating func toggleTask(_ index: Int) {
        var lines = body.components(separatedBy: "\n")
        guard lines.indices.contains(index), let match = taskMatch(lines[index]) else { return }
        let source = lines[index] as NSString
        let range=match.checkboxRange
        lines[index] = source.replacingCharacters(in: range, with: source.substring(with: range) == " " ? "x" : " ")
        let structured=templatePresentation,oldBody=body,oldRows=checklistRows
        let offset=lines.prefix(index).reduce(0){$0+$1.utf16.count+1}
        body = lines.joined(separator: "\n")
        if kind == .checklist,structured?.layoutAttached != true{
            checklistRows=PaperChecklistRows.replacing(old:oldBody,new:body,prior:oldRows,range:NSRange(location:offset+range.location,length:range.length),inserted:range.length)
        }
        // This explicit checkbox action changes only one literal marker and
        // preserves every stable document field. No unrelated edit is inferred.
        if let structured,structured.layoutAttached,structured.isValid(body:body){templatePresentation=structured}
    }
    mutating func editTask(_ index:Int,text:String,replacing explicitRange:NSRange?=nil) {
        guard let target=taskTextRange(id:index) else{return}
        let value=text.components(separatedBy:.newlines).joined(separator:" ")
        let previous=(body as NSString).substring(with:target)
        let selected=selection
        let preferred=explicitRange ?? (selected.location>=target.location && NSMaxRange(selected)<=NSMaxRange(target)
            ? NSRange(location:selected.location-target.location,length:selected.length) : nil)
        let local=RichTextCore.replacement(old:previous,new:value,preferred:preferred)
        let inserted=(value as NSString).substring(with:NSRange(location:local.start,length:local.newEnd-local.start))
        replaceCanonicalRange(NSRange(location:target.location+local.start,length:local.oldEnd-local.start),
                              with:inserted,inherit:true)
    }
    private func selectionAfterLineOrder(_ order:[Int],oldLines:[String])->NSRange {
        let selected=selection
        var offsets:[Int]=[];var offset=0
        for line in oldLines {offsets.append(offset);offset+=line.utf16.count+1}
        var newOffsets:[Int:Int]=[:];offset=0
        for index in order {newOffsets[index]=offset;offset+=oldLines[index].utf16.count+1}
        func oldLine(at position:Int)->Int? {
            oldLines.indices.first(where:{offsets[$0]<=position && position<=offsets[$0]+oldLines[$0].utf16.count})
        }
        guard let line=oldLine(at:selected.location) else{return NSRange(location:0,length:0)}
        guard let mapped=newOffsets[line] else {
            if let following=order.first(where:{$0>line}),let start=newOffsets[following] {return NSRange(location:start,length:0)}
            if let previous=order.last,let start=newOffsets[previous] {return NSRange(location:start+oldLines[previous].utf16.count,length:0)}
            return NSRange(location:0,length:0)
        }
        let start=mapped+selected.location-offsets[line]
        if let last=oldLine(at:NSMaxRange(selected)),last==line {
            return NSRange(location:start,length:selected.length)
        }
        return NSRange(location:start,length:0)
    }
    mutating func deleteTask(_ index:Int) {
        let lines=body.components(separatedBy:"\n")
        guard lines.indices.contains(index),taskMatch(lines[index]) != nil else{return}
        let order=lines.indices.filter{$0 != index}
        let mapped=selectionAfterLineOrder(order,oldLines:lines)
        let rows=order.map{(Optional($0),lines[$0])}
        let next=RichTextCore.reassembleLines(old:body,runs:richRuns,rows:rows)
        let oldBody=body,oldRows=checklistRows,ordinary=kind == .checklist && templatePresentation?.layoutAttached != true
        body=next.0;richRuns=next.1
        if ordinary{checklistRows=PaperChecklistRows.reassembled(old:oldBody,new:body,prior:oldRows,order:order.map(Optional.some))}
        let safe=RichTextCore.clamped(mapped,in:body);selectionLocation=safe.location;selectionLength=safe.length
    }
    mutating func moveTask(_ from:Int,_ to:Int) {
        let lines=body.components(separatedBy:"\n")
        let slots=lines.indices.filter{taskMatch(lines[$0]) != nil}
        guard let origin=slots.firstIndex(of:from),let destination=slots.firstIndex(of:to),origin != destination else{return}
        var taskOrder=slots
        let moved=taskOrder.remove(at:origin);taskOrder.insert(moved,at:destination)
        var order=Array(lines.indices)
        for (i,slot) in slots.enumerated(){order[slot]=taskOrder[i]}
        let mapped=selectionAfterLineOrder(order,oldLines:lines)
        if let next=RichTextCore.reorderingLines(in:body,runs:richRuns,order:order){
            let oldBody=body,oldRows=checklistRows,ordinary=kind == .checklist && templatePresentation?.layoutAttached != true
            body=next.0;richRuns=next.1
            if ordinary{checklistRows=PaperChecklistRows.reassembled(old:oldBody,new:body,prior:oldRows,order:order.map(Optional.some))}
            let safe=RichTextCore.clamped(mapped,in:body);selectionLocation=safe.location;selectionLength=safe.length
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
        // Every editor mutation supplies its already mapped, authoritative
        // spans. Re-diffing equal span arrays would retarget repeated-character
        // edits when UIKit's actual replacement range is newer than selection.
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

/// Highest understood editor and media checkpoint schemas, not forced writer versions.
let draftReadSchemaVersion=11
let mediaCheckpointReadSchemaVersion=11
struct EditorDraftStore: Sendable {
    let url: URL
    private struct Document: Codable { let version: Int; let draft: EditorDraft }
    private func decode(_ bytes:Data) throws -> EditorDraft {
        try validateStrictPrivateJSON(bytes)
        let document = try PaperVisualEnvelope.decode(Document.self,from:bytes,minimumVersion:10)
        guard (1...draftReadSchemaVersion).contains(document.version), (document.version>=5 || !document.draft.hasPaperCoverMetadata), (document.version>=6 || !document.draft.hasBatchBCoverMetadata), (document.version>=7 || !document.draft.hasBatchCMetadata), (document.version>=8 || !document.draft.hasBatchDMetadata), (document.version>=9 || !document.draft.hasStickerMetadata),(document.version>=10 || !document.draft.hasTemplateMetadata),((document.version==11)==document.draft.hasChecklistIdentity), document.draft.validStructure else { throw NotesError.invalidDocument }
        return document.draft
    }
    func read() throws -> EditorDraft? {
        guard let bytes=try readPrivateRegularFile(url) else{return nil}
        return try decode(bytes)
    }
    func draftDeskRecord()throws->(EditorDraft,Data)?{
        guard let bytes=try readPrivateRegularFile(url) else{return nil}
        return (try decode(bytes),bytes)
    }
    func save(_ draft: EditorDraft, expected: EditorDraft?) throws {
        try NotesPersistence.transaction {
        guard draft.validStructure else { throw NotesError.invalidMetadata }
        guard try read() == expected else { throw NotesError.changedOnDisk }
        let version=draft.hasChecklistIdentity ? 11 : draft.hasTemplateMetadata ? 10 : draft.hasStickerMetadata ? 9 : (draft.hasBatchDMetadata ? 8 : (draft.hasBatchCMetadata ? 7 : (draft.hasBatchBCoverMetadata ? 6 : (draft.hasPaperCoverMetadata ? 5 : 4))))
        let bytes = try PaperVisualEnvelope.encode(Document(version: version, draft: draft))
        try validateStrictPrivateJSON(bytes)
        let verified=try PaperVisualEnvelope.decode(Document.self,from:bytes,minimumVersion:10)
        guard verified.version==version,verified.draft.validStructure,verified.draft==draft else{throw NotesError.invalidDocument}
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: url, options: [.atomic])
        #endif
        }
    }
    func discard(expected: EditorDraft?) throws {
        try NotesPersistence.transaction {
            guard try read() == expected else { throw NotesError.changedOnDisk }
            if expected != nil { try FileManager.default.removeItem(at: url) }
        }
    }
}

/// Recovery is scoped to an explicitly requested external media handoff.
/// It is not an autosave or committed note, and does not assert a recovered
/// attachment: the system callback may be lost when iOS terminates the app.
enum EditorMediaHandoff: String, Codable, Equatable, Sendable { case file, image, scan, cover }
struct EditorMediaCheckpoint: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let kind: EditorMediaHandoff
    let draft: EditorDraft
    let previousSavedDraft: EditorDraft?
    // Only an actual observed historical explicit owner can grant later
    // destructive authority. Older media versions never inferred one.
    let previousSavedDraftSHA256:String?
    private enum CodingKeys:String,CodingKey{case id,kind,draft,previousSavedDraft,previousSavedDraftSHA256}
    init(id:UUID=UUID(),kind:EditorMediaHandoff,draft:EditorDraft,previousSavedDraft:EditorDraft?,previousSavedDraftSHA256:String?=nil) {
        self.id=id;self.kind=kind;self.draft=draft;self.previousSavedDraft=previousSavedDraft;self.previousSavedDraftSHA256=previousSavedDraftSHA256
    }
    init(from decoder:Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self)
        id=try c.decode(UUID.self,forKey:.id);kind=try c.decode(EditorMediaHandoff.self,forKey:.kind)
        draft=try c.decode(EditorDraft.self,forKey:.draft);previousSavedDraft=try c.decodeIfPresent(EditorDraft.self,forKey:.previousSavedDraft)
        previousSavedDraftSHA256=c.contains(.previousSavedDraftSHA256) ? try c.decode(String.self,forKey:.previousSavedDraftSHA256):nil
    }
    var isValid:Bool{
        draft.validStructure && (previousSavedDraft?.validStructure ?? true) &&
        (previousSavedDraftSHA256.map{hash in previousSavedDraft != nil && hash.utf8.count==64 && hash.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil} ?? true)
    }
    var hasPreviousSavedFingerprint:Bool{previousSavedDraftSHA256 != nil}
    var hasPaperCoverMetadata:Bool {draft.hasPaperCoverMetadata || previousSavedDraft?.hasPaperCoverMetadata==true}
    var hasBatchBCoverMetadata:Bool {draft.hasBatchBCoverMetadata || previousSavedDraft?.hasBatchBCoverMetadata==true}
    var hasBatchCMetadata:Bool {draft.hasBatchCMetadata || previousSavedDraft?.hasBatchCMetadata==true}
    var hasBatchDMetadata:Bool {draft.hasBatchDMetadata || previousSavedDraft?.hasBatchDMetadata==true}
    var hasTemplateMetadata:Bool {draft.hasTemplateMetadata || previousSavedDraft?.hasTemplateMetadata==true}
    var hasChecklistIdentity:Bool{draft.hasChecklistIdentity || previousSavedDraft?.hasChecklistIdentity==true}
    var hasStickerMetadata:Bool {draft.hasStickerMetadata || previousSavedDraft?.hasStickerMetadata==true}
}

struct EditorMediaCheckpointStore: Sendable {
    let url:URL
    private struct Document:Codable {let version:Int;let checkpoint:EditorMediaCheckpoint}
    private func decode(_ bytes:Data)throws->EditorMediaCheckpoint {
        try validateStrictPrivateJSON(bytes)
        let document=try PaperVisualEnvelope.decode(Document.self,from:bytes,minimumVersion:10)
        guard (1...mediaCheckpointReadSchemaVersion).contains(document.version), (document.version>=4 || !document.checkpoint.hasPaperCoverMetadata), (document.version>=5 || !document.checkpoint.hasBatchBCoverMetadata), (document.version>=6 || !document.checkpoint.hasBatchCMetadata), (document.version>=7 || !document.checkpoint.hasBatchDMetadata),(document.version>=8 || !document.checkpoint.hasStickerMetadata),(document.version>=10 || !document.checkpoint.hasTemplateMetadata),((document.version==11)==document.checkpoint.hasChecklistIdentity),(document.version>=10 || ((document.version==9)==document.checkpoint.hasPreviousSavedFingerprint)),document.checkpoint.isValid else{throw NotesError.invalidDocument}
        return document.checkpoint
    }
    func read()throws->EditorMediaCheckpoint? {
        guard let bytes=try readPrivateRegularFile(url) else{return nil}
        return try decode(bytes)
    }
    func draftDeskRecord()throws->(EditorMediaCheckpoint,Data)?{
        guard let bytes=try readPrivateRegularFile(url) else{return nil}
        return (try decode(bytes),bytes)
    }
    func save(_ checkpoint:EditorMediaCheckpoint,expected:EditorMediaCheckpoint?)throws {
        try NotesPersistence.transaction {
        guard checkpoint.isValid else{throw NotesError.invalidMetadata}
        guard try read()==expected else{throw NotesError.changedOnDisk}
        let version=checkpoint.hasChecklistIdentity ? 11 : checkpoint.hasTemplateMetadata ? 10 : checkpoint.hasPreviousSavedFingerprint ? 9 : (checkpoint.hasStickerMetadata ? 8 : (checkpoint.hasBatchDMetadata ? 7 : (checkpoint.hasBatchCMetadata ? 6 : (checkpoint.hasBatchBCoverMetadata ? 5 : (checkpoint.hasPaperCoverMetadata ? 4 : 3)))))
        let bytes=try PaperVisualEnvelope.encode(Document(version:version,checkpoint:checkpoint))
        guard try decode(bytes)==checkpoint else{throw NotesError.invalidDocument}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        #if os(iOS)
        try bytes.write(to:url,options:[.atomic,.completeFileProtection])
        #else
        try bytes.write(to:url,options:[.atomic])
        #endif
        }
    }
    func discard(expected:EditorMediaCheckpoint)throws {
        try NotesPersistence.transaction {
            guard try read()==expected else{throw NotesError.changedOnDisk}
            try FileManager.default.removeItem(at:url)
        }
    }
}


/// Read-only recovery lookup. Even an exact already-committed copy is
/// retained until a deliberate explicit discard of its current owner.
enum EditorRecoveryLookup:Sendable {
    case none,saved(EditorDraft),media(EditorMediaCheckpoint),committedSaved(EditorDraft),committedMedia(EditorMediaCheckpoint)
}
func recoverEditorMedia(notebook:FileNotesStore,media:EditorMediaCheckpointStore)throws->EditorMediaCheckpoint? {
    try NotesPersistence.transaction {
        guard let checkpoint=try media.read() else{return nil}
        _=try notebook.snapshot()
        return checkpoint
    }
}
func lookupEditorRecovery(notebook:FileNotesStore,drafts:EditorDraftStore,media:EditorMediaCheckpointStore)throws->EditorRecoveryLookup {
    try NotesPersistence.transaction {
        let current=try notebook.snapshot()
        if let checkpoint=try media.read(){
            if let note=current.notes.first(where:{$0.id==checkpoint.draft.id}),checkpoint.draft.matchesCommitted(note){
                return .committedMedia(checkpoint)
            }
            return .media(checkpoint)
        }
        guard let draft=try drafts.read() else{return .none}
        if let note=current.notes.first(where:{$0.id==draft.id}),draft.matchesCommitted(note){return .committedSaved(draft)}
        return .saved(draft)
    }
}

/// A read-only, in-app widget snapshot. No cleanup, save, reminder mutation
/// or permission prompt is performed merely by looking at the desk.
struct PaperDraftDeskMetrics:Equatable,Sendable{
    let words:Int
    let characters:Int
    let preview:String
}
struct PaperDraftDeskSnapshot:Equatable,Sendable{
    let saved:EditorDraft?
    let media:EditorMediaCheckpoint?
    let activeRecovery:ActiveEditorRecoveryOffer?
    let savedNote:Note?
    let mediaNote:Note?
    let savedMetrics:PaperDraftDeskMetrics?
    let mediaMetrics:PaperDraftDeskMetrics?
    let recoveryMetrics:PaperDraftDeskMetrics?
    fileprivate let savedBytes:Data?
    let savedSHA256:String?
    fileprivate let mediaBytes:Data?
    let mediaSHA256:String?
    var savedMatchesCommitted:Bool{
        guard let saved,let savedNote else{return false}
        return saved.matchesCommitted(savedNote)
    }
    var mediaMatchesCommitted:Bool{
        guard let media,let mediaNote else{return false}
        return media.draft.matchesCommitted(mediaNote)
    }
    var hasProtectedMedia:Bool{media != nil && !mediaMatchesCommitted}
    var mayResumeSaved:Bool{saved != nil && !savedMatchesCommitted && !hasProtectedMedia}
    var mayStartNew:Bool{saved==nil && media==nil && activeRecovery==nil}
    var primaryAction:PaperDraftDeskAction?{
        if hasProtectedMedia{return .reviewMedia}
        if activeRecovery != nil{return .reviewRecovery}
        if mayResumeSaved{return .resumeSaved}
        if savedMatchesCommitted{return .openCommittedSaved}
        if mediaMatchesCommitted{return .openCommittedMedia}
        if mayStartNew{return .new}
        return nil
    }
    // Read the actual visible writing, not raw checklist storage markers.
    // This widget-only linguistic count leaves existing Notes counters alone.
    static func visibleBody(_ draft:EditorDraft)->String{
        guard draft.richVersion==1,draft.kind == .checklist else{return draft.body}
        return draft.body.components(separatedBy:"\n").map{RichTextCore.parseTaskLine($0)?.text ?? RichTextCore.checklistProseText($0)}.joined(separator:"\n")
    }
    static func wordCount(_ draft:EditorDraft)->Int{countWords(visibleBody(draft))}
    static func metrics(_ draft:EditorDraft)->PaperDraftDeskMetrics{
        let body=visibleBody(draft)
        return PaperDraftDeskMetrics(words:countWords(body),characters:body.count,preview:String(body.prefix(160)))
    }
    static func detailCounts(_ draft:EditorDraft,metrics:PaperDraftDeskMetrics)->String{
        let words=metrics.words,attachments=draft.attachments.count,stickers=draft.stickers.count
        let counts="\(words) "+(words==1 ? "word":"words")+" · \(attachments) "+(attachments==1 ? "attachment":"attachments")
        return stickers==0 ? counts:counts+" · \(stickers) "+(stickers==1 ? "sticker":"stickers")
    }
    private static func countWords(_ body:String)->Int{
        #if canImport(Darwin)
        // The actual Apple linguistic word boundaries match the reference's
        // word-like intent. Emoji/punctuation-only tokens do not count.
        var count=0
        body.enumerateSubstrings(in:body.startIndex..<body.endIndex,options:.byWords){word,_,_,_ in
            if word?.contains(where:{$0.isLetter || $0.isNumber})==true{count+=1}
        }
        return count
        #else
        // Swift corelibs Foundation does not implement .byWords. The Linux
        // host regression fallback counts Unicode grapheme letter/number
        // runs (and internal apostrophes), not an Apple segmentation claim.
        let characters=Array(body)
        var count=0,inWord=false
        for index in characters.indices{
            let c=characters[index]
            if c.isLetter || c.isNumber{
                if !inWord{count+=1;inWord=true}
            }else if inWord,(c=="'" || c=="’"),index+1<characters.count,
                     characters[index+1].isLetter || characters[index+1].isNumber{
                continue
            }else{inWord=false}
        }
        return count
        #endif
    }
}
/// Ephemeral UI request incarnation. It never becomes saved draft metadata.
struct PaperDraftDeskLoadKey:Hashable,Sendable{
    let root:UUID?
    let refresh:UUID
    func mayBegin(current:Self,opening:Bool,cancelled:Bool)->Bool{
        self==current && !opening && !cancelled
    }
    func mayPublish(current:Self,token:UUID,owner:UUID,active:Bool,cancelled:Bool)->Bool{
        self==current && token==owner && active && !cancelled
    }
    func isReady(completed:Self?,loading:Bool)->Bool{completed==self && !loading}
}

enum PaperDraftDeskAction:Equatable,Sendable{
    case new,resumeSaved,reviewMedia,reviewRecovery,openCommittedSaved,openCommittedMedia
}
enum PaperDraftDeskOpening:Sendable{
    case new,saved(EditorDraft),media(EditorMediaCheckpoint),recovery(ActiveEditorRecoveryOffer),committed(UUID)
}
func readPaperDraftDesk(notebook:FileNotesStore,drafts:EditorDraftStore,media:EditorMediaCheckpointStore,
                        recovery:ActiveEditorRecoveryStore?=nil)throws->PaperDraftDeskSnapshot{
    try NotesPersistence.transaction {
        // Decode each actual regular file once. Retain the exact bytes used
        // for the display, so selection CAS also catches same-ID rewrites,
        // Unicode-equivalent bytes or metadata changes.
        let saved=try drafts.draftDeskRecord()
        let interrupted=try media.draftDeskRecord()
        let actual=try notebook.snapshot()
        let savedNote=saved.flatMap{record in actual.notes.first{$0.id==record.0.id}}
        let mediaNote=interrupted.flatMap{record in actual.notes.first{$0.id==record.0.draft.id}}
        let journal=try recovery?.observation()
        let offer=journal.map{makeActiveEditorRecoveryOffer($0,explicit:saved,media:interrupted,book:actual)}
        return PaperDraftDeskSnapshot(saved:saved?.0,media:interrupted?.0,activeRecovery:offer,savedNote:savedNote,mediaNote:mediaNote,
            savedMetrics:saved.map{PaperDraftDeskSnapshot.metrics($0.0)},
            mediaMetrics:interrupted.map{PaperDraftDeskSnapshot.metrics($0.0.draft)},
            recoveryMetrics:journal.map{PaperDraftDeskSnapshot.metrics($0.record.draft)},
            savedBytes:saved?.1,savedSHA256:saved.map{paperAssetSHA256($0.1)},mediaBytes:interrupted?.1,mediaSHA256:interrupted.map{paperAssetSHA256($0.1)})
    }
}
func verifyPaperDraftDeskAction(_ action:PaperDraftDeskAction,expected:PaperDraftDeskSnapshot,
                                notebook:FileNotesStore,drafts:EditorDraftStore,media:EditorMediaCheckpointStore,
                                recovery:ActiveEditorRecoveryStore?=nil)throws->PaperDraftDeskOpening{
    try NotesPersistence.transaction {
        let current=try readPaperDraftDesk(notebook:notebook,drafts:drafts,media:media,recovery:recovery)
        guard current==expected else{throw NotesError.changedOnDisk}
        switch action{
        case .new:
            guard current.mayStartNew else{throw NotesError.changedOnDisk}
            return .new
        case .resumeSaved:
            guard current.mayResumeSaved,let saved=current.saved else{throw NotesError.changedOnDisk}
            return .saved(saved)
        case .reviewMedia:
            guard current.hasProtectedMedia,let checkpoint=current.media else{throw NotesError.changedOnDisk}
            return .media(checkpoint)
        case .reviewRecovery:
            guard let offer=current.activeRecovery else{throw NotesError.changedOnDisk}
            return .recovery(offer)
        case .openCommittedSaved:
            guard current.savedMatchesCommitted,let note=current.savedNote else{throw NotesError.changedOnDisk}
            return .committed(note.id)
        case .openCommittedMedia:
            guard current.mediaMatchesCommitted,let note=current.mediaNote else{throw NotesError.changedOnDisk}
            return .committed(note.id)
        }
    }
}

// These functional entry points transact on EditorDraft, hence the editor's
// existing history, checkpoint, Save/Reopen and single-step undo all see the
// same complete mutation. Extra attachments are never consumed implicitly.
extension EditorDraft{
    func acceptsVisualAnchor(_ kind:String,_ id:String?)->Bool{
        if kind=="end"{return id==nil}
        guard let id,let p=templatePresentation,p.layoutAttached else{return false}
        return kind=="group" ? p.groups.contains{$0.id==id} : kind=="field" && p.groups.contains{$0.fields.contains{$0.id==id}}
    }
    @discardableResult mutating func insertVisual(_ visual:PaperVisual,at kind:String="end",id:String?=nil)->Bool{
        let current=inlineVisuals ?? [];guard current.count<64,acceptsVisualAnchor(kind,id) else{return false}
        inlineVisuals=current+[PaperInlineVisual(anchorKind:kind,anchorId:id,visual:visual)];return true
    }
    @discardableResult mutating func removeVisual(_ id:String)->Bool{
        guard var items=inlineVisuals,let i=items.firstIndex(where:{$0.id==id}) else{return false}
        items.remove(at:i);inlineVisuals=items.isEmpty ? nil:items;return true
    }
    @discardableResult mutating func changeVisual(_ expected:PaperInlineVisual,to visual:PaperVisual,anchorKind:String,anchorID:String?)->Bool{
        guard var items=inlineVisuals,let i=items.firstIndex(of:expected) else{return false}
        // Keep a detached/orphaned original if editing only its label/content.
        guard (expected.anchorKind==anchorKind && expected.anchorId==anchorID) || acceptsVisualAnchor(anchorKind,anchorID) else{return false}
        let next=PaperInlineVisual(id:expected.id,anchorKind:anchorKind,anchorId:anchorID,visual:visual)
        guard next != expected else{return false};items[i]=next;inlineVisuals=items;return true
    }
    @discardableResult mutating func moveVisual(_ id:String,by delta:Int)->Bool{
        guard var items=inlineVisuals,let i=items.firstIndex(where:{$0.id==id}),(-1...1).contains(delta),delta != 0 else{return false}
        let g=items[i]
        let peers=items.indices.filter{items[$0].anchorKind==g.anchorKind && items[$0].anchorId==g.anchorId}
        guard let old=peers.firstIndex(of:i),peers.indices.contains(old+delta) else{return false}
        items.swapAt(i,peers[old+delta]);inlineVisuals=items;return true
    }
}
func paperVisuals(at kind:String,id:String?,items:[PaperInlineVisual]?,model:PaperTemplatePresentation?)->[PaperInlineVisual]{
    (items ?? []).filter{p in
        let available:Bool
        if let model,model.layoutAttached{
            available=p.anchorKind=="group" ? model.groups.contains{$0.id==p.anchorId} : p.anchorKind=="field" && model.groups.contains{$0.fields.contains{$0.id==p.anchorId}}
        }else{available=false}
        return available ? (p.anchorKind==kind && p.anchorId==id) : kind=="end"
    }
}

extension EditorDraft{
    @discardableResult mutating func addPaperBook(expected:PaperTemplatePresentation)->Bool{
        guard var m=templatePresentation,m==expected,m.templateId=="paper-reading-log",m.layoutAttached,m.groups.count<128,
              let definition=PaperDocumentTemplates.resolve(m),let shape=definition.groups.last else{return false}
        let id=UUID().uuidString.lowercased()
        let fields=shape.fields.map{PaperTemplateField(id:UUID().uuidString.lowercased(),key:$0.key,kind:$0.kind,lineCount:1)}
        guard !fields.isEmpty else{return false}
        m.groups.append(PaperTemplateGroup(id:id,key:"entry-"+id,kind:shape.kind,fields:fields))
        let n=body.utf16.count,value=body+String(repeating:"\n",count:fields.count)
        guard m.isValid(body:value) else{return false}
        replaceText(value,replacing:NSRange(location:n,length:0));templatePresentation=m
        selectionLocation=n+1;selectionLength=0;return true
    }
    @discardableResult mutating func removePaperBook(id:String,expected:PaperTemplatePresentation)->Bool{
        guard var m=templatePresentation,m==expected,m.templateId=="paper-reading-log",m.layoutAttached,m.groups.count>1,
              let idx=m.groups.firstIndex(where:{$0.id==id}),let ranges=m.fieldRanges(body:body),
              let first=m.groups[idx].fields.first.flatMap({ranges[$0.id]}),let last=m.groups[idx].fields.last.flatMap({ranges[$0.id]})
        else{return false}
        let ns=body as NSString;var start=first.location,end=NSMaxRange(last)
        if end<ns.length{end+=1}else if start>0{start-=1}
        let range=NSRange(location:start,length:end-start),value=ns.replacingCharacters(in:range,with:"")
        m.groups.remove(at:idx);m.ratings.removeValue(forKey:id)
        guard m.isValid(body:value) else{return false}
        replaceText(value,replacing:range);templatePresentation=m;return true
    }
}
