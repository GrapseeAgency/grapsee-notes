import Foundation

let activeEditorRecoveryMaxBytes=64*1024*1024

enum ActiveEditorRecoveryBaseStatus:Equatable,Sendable {case editable,conflict,alreadyCommitted}
enum ActiveEditorRecoveryError:Error,Equatable,Sendable {case changed,limit,invalidRecord}

/// This is an interrupted ordinary editor session, not a saved note, explicit
/// Save Draft or media checkpoint. It retains actual editing/base identity,
/// including the exact previous explicit draft only when the editor had one.
struct ActiveEditorRecovery:Codable,Equatable,Sendable {
    let sessionID:UUID
    let sequence:UInt64
    let draft:EditorDraft
    let explicitBase:EditorDraft?
    let explicitBaseSHA256:String?
    let mediaBaseID:UUID?
    let mediaBaseSHA256:String?
    init(sessionID:UUID=UUID(),sequence:UInt64,draft:EditorDraft,
         explicitBase:EditorDraft?=nil,explicitBaseSHA256:String?=nil,mediaBaseID:UUID?=nil,mediaBaseSHA256:String?=nil) {
        self.sessionID=sessionID;self.sequence=sequence;self.draft=draft
        self.explicitBase=explicitBase;self.explicitBaseSHA256=explicitBaseSHA256;self.mediaBaseID=mediaBaseID;self.mediaBaseSHA256=mediaBaseSHA256
    }
    var hasTemplateMetadata:Bool{draft.hasTemplateMetadata || explicitBase?.hasTemplateMetadata==true}
    var hasChecklistIdentity:Bool{draft.hasChecklistIdentity || explicitBase?.hasChecklistIdentity==true}
    var valid:Bool {
        sequence>0 && draft.validStructure && (explicitBase?.validStructure ?? true) &&
            (explicitBaseSHA256.map{hash in explicitBase != nil && hash.utf8.count==64 && hash.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil} ?? true) &&
            (mediaBaseSHA256.map{hash in mediaBaseID != nil && hash.utf8.count==64 && hash.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil} ?? true)
    }
    func baseStatus(in snapshot:NotesSnapshot)->ActiveEditorRecoveryBaseStatus {
        let current=snapshot.notes.first{$0.id==draft.id}
        if let current,draft.matchesCommitted(current){return .alreadyCommitted}
        guard draft.folderId.map({id in snapshot.folders.contains{$0.id==id}}) ?? true,
              Set(draft.tags).isSubset(of:Set(snapshot.tags.map(\.id))),
              !snapshot.deletedNotes.contains(where:{$0.id==draft.id}) else{return .conflict}
        guard let original=draft.original else{return current==nil ? .editable:.conflict}
        return current.map{original.sameEditorVersion($0)}==true ? .editable:.conflict
    }
}

/// One bounded independent atomic journal. The previous complete copy remains
/// if encoding, private storage, protection or CAS fails. No automatic eviction
/// and no mutation of notebook, explicit draft or interrupted-media files.
struct ActiveEditorRecoveryStore:Sendable {
    let url:URL
    private let maximumBytes:Int
    init(url:URL,maximumBytes:Int=activeEditorRecoveryMaxBytes) {
        precondition((1...activeEditorRecoveryMaxBytes).contains(maximumBytes))
        self.url=url;self.maximumBytes=maximumBytes
    }

    private struct Document:Codable{let version:Int;let recovery:ActiveEditorRecovery}
    private func decode(_ bytes:Data)throws->ActiveEditorRecovery {
        try validateStrictPrivateJSON(bytes)
        let document=try PaperVisualEnvelope.decode(Document.self,from:bytes,minimumVersion:2)
        guard document.version==(document.recovery.hasChecklistIdentity ? 3 : document.recovery.hasTemplateMetadata ? 2 : 1),document.recovery.valid else{throw ActiveEditorRecoveryError.invalidRecord}
        return document.recovery
    }
    private func observeLocked()throws->ActiveEditorRecoveryObservation?{
        guard let data=try readPrivateRegularFile(url,maximumBytes:maximumBytes) else{return nil}
        return ActiveEditorRecoveryObservation(record:try decode(data),bytes:data)
    }
    private func readLocked()throws->ActiveEditorRecovery? {try observeLocked()?.record}
    func read()throws->ActiveEditorRecovery? {try NotesPersistence.transaction{try readLocked()}}
    func observation()throws->ActiveEditorRecoveryObservation?{try NotesPersistence.transaction{try observeLocked()}}

    // Live UI writers additionally bind to exact original stored bytes, so
    // even a canonical-equivalent Unicode rewrite cannot be silently accepted.
    func checkpoint(_ next:ActiveEditorRecovery,expected:ActiveEditorRecoveryObservation?)throws->ActiveEditorRecoveryObservation{
        try NotesPersistence.transaction {
            guard try observeLocked()==expected else{throw ActiveEditorRecoveryError.changed}
            try save(next,expected:expected?.record)
            guard let actual=try observeLocked(),actual.record==next else{throw ActiveEditorRecoveryError.changed}
            return actual
        }
    }
    func discard(observed:ActiveEditorRecoveryObservation)throws{
        try NotesPersistence.transaction{
            guard try observeLocked()==observed else{throw ActiveEditorRecoveryError.changed}
            try discard(expected:observed.record)
        }
    }

    /// Avoid serializing obviously over-limit user bodies/media (especially
    /// embedded attachments) into another large buffer. This is a lower bound
    /// only: the exact encoded byte check below remains authoritative.
    private func preflight(_ record:ActiveEditorRecovery)throws {
        var remaining=maximumBytes
        func take(_ count:Int)throws {
            guard count>=0,count<=remaining else{throw ActiveEditorRecoveryError.limit}
            remaining-=count
        }
        func text(_ value:String?)throws {if let value{try take(value.utf8.count)}}
        func attachments(_ values:[NoteAttachment])throws {
            for attachment in values{try text(attachment.name);try take(attachment.data.count)}
        }
        func stickers(_ values:[NoteStickerPlacement])throws{
            // Standalone recovery stores the actual inline artwork. Each
            // placement and every original/explicit-base copy contributes a
            // lower bound, even when the notebook itself deduplicates assets.
            for placement in values{
                try text(placement.id)
                try text(placement.art.catalogId);try text(placement.art.title);try text(placement.art.sha256)
                try take(placement.art.byteCount)
            }
        }
        func note(_ value:Note)throws {
            try text(value.title);try text(value.body);try text(value.legacyTextSource)
            if let cover=value.customCover{try take(cover.data.count)}
            try attachments(value.attachments);try stickers(value.stickers)
            for run in value.richRuns{try text(run.key);try text(run.value)}
        }
        func draft(_ value:EditorDraft)throws{
            try text(value.title);try text(value.body);try text(value.legacyTextSource)
            if let cover=value.customCover{try take(cover.data.count)}
            try attachments(value.attachments);try stickers(value.stickers)
            for run in value.richRuns{try text(run.key);try text(run.value)}
            for (key,style) in value.typingStyles{try text(key);try text(style)}
            if let original=value.original{try note(original)}
        }
        try draft(record.draft)
        if let previous=record.explicitBase{try draft(previous)}
    }

    private func replaceLocked(_ next:ActiveEditorRecovery)throws {
        guard next.valid else{throw ActiveEditorRecoveryError.invalidRecord}
        try preflight(next)
        let data=try PaperVisualEnvelope.encode(Document(version:next.hasChecklistIdentity ? 3 : next.hasTemplateMetadata ? 2 : 1,recovery:next))
        guard data.count<=maximumBytes else{throw ActiveEditorRecoveryError.limit}
        guard try decode(data)==next else{throw ActiveEditorRecoveryError.invalidRecord}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtection])
        #else
        try data.write(to:url,options:.atomic)
        #endif
    }

    /// A delayed writer must match the entire exact preceding record and its
    /// immutable session/base, then advance sequence. No lost newer input.
    func save(_ next:ActiveEditorRecovery,expected:ActiveEditorRecovery?)throws {
        try NotesPersistence.transaction {
            guard try readLocked()==expected else{throw ActiveEditorRecoveryError.changed}
            if let expected {
                guard next.sessionID==expected.sessionID,next.sequence>expected.sequence,
                      next.draft.id==expected.draft.id,next.draft.original==expected.draft.original,
                      next.draft.origin==expected.draft.origin,next.explicitBase==expected.explicitBase,next.explicitBaseSHA256==expected.explicitBaseSHA256,
                      next.mediaBaseID==expected.mediaBaseID,next.mediaBaseSHA256==expected.mediaBaseSHA256 else{throw ActiveEditorRecoveryError.changed}
            }
            try replaceLocked(next)
        }
    }

    /// Explicit Resume changes the live owner, not the durable draft/base or
    /// generation. The old process/session cannot replace this claimed value.
    func claim(expected:ActiveEditorRecovery,newSessionID:UUID)throws->ActiveEditorRecovery {
        try NotesPersistence.transaction {
            guard try readLocked()==expected,newSessionID != expected.sessionID else{throw ActiveEditorRecoveryError.changed}
            let next=ActiveEditorRecovery(sessionID:newSessionID,sequence:expected.sequence,draft:expected.draft,
                explicitBase:expected.explicitBase,explicitBaseSHA256:expected.explicitBaseSHA256,mediaBaseID:expected.mediaBaseID,mediaBaseSHA256:expected.mediaBaseSHA256)
            try replaceLocked(next)
            return next
        }
    }

    /// Call only after real Save, explicit Save Draft, or confirmed Discard.
    /// A different record/process's newly written data is never removed.
    func discard(expected:ActiveEditorRecovery)throws {
        try NotesPersistence.transaction{
            guard try readLocked()==expected else{throw ActiveEditorRecoveryError.changed}
            try FileManager.default.removeItem(at:url)
        }
    }
}

// The bytes are retained only in process for exact CAS. They are never
// exposed in UI, logs, or another note; the journal remains an independent
// bounded private file.
struct ActiveEditorRecoveryObservation:Equatable,Sendable{
    let record:ActiveEditorRecovery
    let bytes:Data
}
struct ActiveEditorRecoveryOffer:Equatable,Sendable{
    let observation:ActiveEditorRecoveryObservation
    let explicit:EditorDraft?
    let media:EditorMediaCheckpoint?
    let explicitBytes:Data?
    let explicitSHA256:String?
    let mediaBytes:Data?
    let mediaSHA256:String?
    let baseStatus:ActiveEditorRecoveryBaseStatus
    let currentNote:Note?
    var record:ActiveEditorRecovery{observation.record}
    // A separate, actual interrupted-media owner is not silently merged with
    // the active copy. The same saved media owner may be resumed when the
    // journal and current media agree on the complete draft identity.
    var hasSeparateMedia:Bool{
        guard let media else{return false}
        return media.id != record.mediaBaseID || record.mediaBaseSHA256==nil || mediaSHA256 != record.mediaBaseSHA256 ||
            media.draft.id != record.draft.id || media.draft.original != record.draft.original ||
            media.previousSavedDraft != record.explicitBase || media.previousSavedDraftSHA256 != record.explicitBaseSHA256
    }
    var previousExplicit:EditorDraft?{
        guard let expected=record.explicitBase,expected.id==record.draft.id,let explicit,let hash=record.explicitBaseSHA256,explicitSHA256==hash,expected==explicit,expected.sameContent(explicit),
              expected.original.map({a in explicit.original.map{a.sameEditorVersion($0)}==true}) ?? (explicit.original==nil)
        else{return nil}
        return explicit
    }
    var previousExplicitSHA256:String?{previousExplicit==nil ? nil:explicitSHA256}
    var previousMedia:EditorMediaCheckpoint?{hasSeparateMedia ? nil:media}
    var previousMediaSHA256:String?{previousMedia == nil ? nil:mediaSHA256}
}
func makeActiveEditorRecoveryOffer(_ observation:ActiveEditorRecoveryObservation,explicit:(EditorDraft,Data)?,
                                   media:(EditorMediaCheckpoint,Data)?,book:NotesSnapshot)->ActiveEditorRecoveryOffer{
    ActiveEditorRecoveryOffer(observation:observation,explicit:explicit?.0,media:media?.0,explicitBytes:explicit?.1,explicitSHA256:explicit.map{paperAssetSHA256($0.1)},
        mediaBytes:media?.1,mediaSHA256:media.map{paperAssetSHA256($0.1)},baseStatus:observation.record.baseStatus(in:book),
        currentNote:book.notes.first{$0.id==observation.record.draft.id})
}
func inspectActiveEditorRecovery(notebook:FileNotesStore,drafts:EditorDraftStore,media:EditorMediaCheckpointStore,
                                 recovery:ActiveEditorRecoveryStore)throws->ActiveEditorRecoveryOffer?{
    try NotesPersistence.transaction {
        guard let observation=try recovery.observation() else{return nil}
        let book=try notebook.snapshot()
        // Even when already committed, inspection is read-only. The
        // current copy remains until its exact explicit Discard.
        let explicit=try drafts.draftDeskRecord(),interrupted=try media.draftDeskRecord()
        return makeActiveEditorRecoveryOffer(observation,explicit:explicit,media:interrupted,book:book)
    }
}
struct ActiveEditorMediaOwner:Equatable,Sendable{
    let checkpoint:EditorMediaCheckpoint
    let rawSHA256:String
}
func exactActiveMediaOwner(_ expected:EditorMediaCheckpoint,media:EditorMediaCheckpointStore)throws->ActiveEditorMediaOwner{
    try NotesPersistence.transaction{
        guard let current=try media.draftDeskRecord(),current.0==expected,
              current.0.draft.sameContent(expected.draft) else{throw ActiveEditorRecoveryError.changed}
        return ActiveEditorMediaOwner(checkpoint:current.0,rawSHA256:paperAssetSHA256(current.1))
    }
}
func requireExactActiveMedia(_ expected:ActiveEditorMediaOwner,media:EditorMediaCheckpointStore)throws{
    guard try exactActiveMediaOwner(expected.checkpoint,media:media)==expected else{throw ActiveEditorRecoveryError.changed}
}
func discardExactActiveMedia(_ expected:ActiveEditorMediaOwner,media:EditorMediaCheckpointStore)throws{
    try NotesPersistence.transaction{
        try requireExactActiveMedia(expected,media:media)
        try media.discard(expected:expected.checkpoint)
    }
}
struct ActiveEditorSavedOwner:Equatable,Sendable{
    let draft:EditorDraft
    let rawSHA256:String
}
func exactActiveSavedOwner(_ expected:EditorDraft,drafts:EditorDraftStore)throws->ActiveEditorSavedOwner{
    try NotesPersistence.transaction{
        guard let current=try drafts.draftDeskRecord(),current.0==expected,current.0.sameContent(expected)
        else{throw ActiveEditorRecoveryError.changed}
        return ActiveEditorSavedOwner(draft:current.0,rawSHA256:paperAssetSHA256(current.1))
    }
}
/// A media checkpoint never infers ownership of an equal decoded explicit
/// copy. Only its own historical raw fingerprint can authorize that exact
/// saved owner, while legacy nil keeps both copies independently.
func historicalSavedOwner(_ checkpoint:EditorMediaCheckpoint,current:ActiveEditorSavedOwner?)->ActiveEditorSavedOwner?{
    guard let previous=checkpoint.previousSavedDraft,previous.id==checkpoint.draft.id,
          let historicalSHA=checkpoint.previousSavedDraftSHA256,
          let current,current.rawSHA256==historicalSHA,current.draft==previous,current.draft.sameContent(previous)
    else{return nil}
    return current
}
func historicalSavedOwner(_ checkpoint:EditorMediaCheckpoint,drafts:EditorDraftStore)throws->ActiveEditorSavedOwner?{
    try NotesPersistence.transaction{
        guard checkpoint.previousSavedDraftSHA256 != nil,let current=try drafts.draftDeskRecord() else{return nil}
        return historicalSavedOwner(checkpoint,current:ActiveEditorSavedOwner(draft:current.0,rawSHA256:paperAssetSHA256(current.1)))
    }
}
func requireExactActiveSaved(_ expected:ActiveEditorSavedOwner,drafts:EditorDraftStore)throws{
    guard try exactActiveSavedOwner(expected.draft,drafts:drafts)==expected else{throw ActiveEditorRecoveryError.changed}
}
func discardExactActiveSaved(_ expected:ActiveEditorSavedOwner,drafts:EditorDraftStore)throws{
    try NotesPersistence.transaction{
        try requireExactActiveSaved(expected,drafts:drafts);try drafts.discard(expected:expected.draft)
    }
}
func actualCommittedCopyID(_ draft:EditorDraft,notebook:FileNotesStore)throws->UUID?{
    let actual=try notebook.snapshot().notes.first{$0.id==draft.id}
    return actual.map{draft.matchesCommitted($0)}==true ? draft.id:nil
}
enum ActiveEditorOpeningRecovery:Sendable{
    case none,offer(ActiveEditorRecoveryOffer),media(ActiveEditorMediaOwner,committedID:UUID?)
}
/// Keep the existing actual interrupted-media route first. The independently
/// observed active editor recovery is retained, never silently merged with it.
func inspectOpeningActiveRecovery(notebook:FileNotesStore,drafts:EditorDraftStore,media:EditorMediaCheckpointStore,
                                  recovery:ActiveEditorRecoveryStore)throws->ActiveEditorOpeningRecovery{
    try NotesPersistence.transaction{
        guard let observed=try inspectActiveEditorRecovery(notebook:notebook,drafts:drafts,media:media,recovery:recovery)
        else{return .none}
        if let actual=observed.media{
            return .media(try exactActiveMediaOwner(actual,media:media),committedID:try actualCommittedCopyID(actual.draft,notebook:notebook))
        }
        return .offer(observed)
    }
}
func claimActiveEditorRecovery(expected:ActiveEditorRecoveryOffer,notebook:FileNotesStore,drafts:EditorDraftStore,
                               media:EditorMediaCheckpointStore,recovery:ActiveEditorRecoveryStore,newSessionID:UUID)throws->ActiveEditorRecoveryObservation{
    try NotesPersistence.transaction{
        guard let current=try inspectActiveEditorRecovery(notebook:notebook,drafts:drafts,media:media,recovery:recovery),
              current==expected,current.baseStatus != .alreadyCommitted,!current.hasSeparateMedia else{throw ActiveEditorRecoveryError.changed}
        let claimed=try recovery.claim(expected:current.record,newSessionID:newSessionID)
        guard let actual=try recovery.observation(),actual.record==claimed else{throw ActiveEditorRecoveryError.changed}
        return actual
    }
}
func verifyCommittedActiveRecovery(expected:ActiveEditorRecoveryOffer,notebook:FileNotesStore,drafts:EditorDraftStore,
                                   media:EditorMediaCheckpointStore,recovery:ActiveEditorRecoveryStore)throws->UUID{
    try NotesPersistence.transaction{
        guard let current=try inspectActiveEditorRecovery(notebook:notebook,drafts:drafts,media:media,recovery:recovery),
              current==expected,current.baseStatus == .alreadyCommitted,let id=current.currentNote?.id
        else{throw ActiveEditorRecoveryError.changed}
        return id
    }
}
func discardActiveEditorRecovery(expected:ActiveEditorRecoveryOffer,notebook:FileNotesStore,drafts:EditorDraftStore,
                                 media:EditorMediaCheckpointStore,recovery:ActiveEditorRecoveryStore)throws{
    try NotesPersistence.transaction{
        guard try inspectActiveEditorRecovery(notebook:notebook,drafts:drafts,media:media,recovery:recovery)==expected else{throw ActiveEditorRecoveryError.changed}
        try recovery.discard(observed:expected.observation)
    }
}
/// Call only after a genuine successful explicit removal of an owned copy.
/// Unknown/unreadable or an existing same-ID note, Bin, explicit or media
/// owner or journal always prevents staged-reminder removal.
func cancelStagedReminderAfterOwnedDiscard(_ expected:PaperReminder,draftID:UUID,notebook:FileNotesStore,
        drafts:EditorDraftStore,media:EditorMediaCheckpointStore,recovery:ActiveEditorRecoveryStore,reminders:PaperReminderStore)throws->Bool{
    try NotesPersistence.transaction{
        let book=try notebook.snapshot(),saved=try drafts.read(),interrupted=try media.read(),journal=try recovery.read()
        guard !book.notes.contains(where:{$0.id==draftID}),!book.deletedNotes.contains(where:{$0.id==draftID}),
              saved?.id != draftID,interrupted?.draft.id != draftID,interrupted?.previousSavedDraft?.id != draftID,
              journal?.draft.id != draftID,journal?.explicitBase?.id != draftID else{return false}
        guard expected.draftID==draftID,expected.status == .staged,try reminders.staged(draftID:draftID)==expected else{return false}
        try reminders.cancelDraft(draftID:draftID,expected:expected,checkExpected:true)
        return true
    }
}

/// A single process's writer; all durable operations are serial CAS on a
/// detached worker. UI does not infer protection merely from having typed.
enum ActiveEditorProtection:Equatable,Sendable {
    case idle,pending,saved,earlierKept,unavailable(lastCopy:Bool)
}
private enum ActiveEditorCheckpointOutcome:Sendable{
    case written(ActiveEditorRecoveryObservation)
    case changed(hasRecord:Bool)
    case unavailable
}
@MainActor final class ActiveEditorRecoverySession {
    let store:ActiveEditorRecoveryStore
    private let initial:EditorDraft
    private let explicitBase:EditorDraft?
    private let explicitBaseSHA256:String?
    private let mediaBaseID:UUID?
    private let mediaBaseSHA256:String?
    private let sessionID:UUID
    private let protectsInitialContent:Bool
    private var current:ActiveEditorRecoveryObservation?
    private var desired:EditorDraft?
    private var debounce:Task<Void,Never>?
    private var inFlight:Task<Bool,Never>?
    private var debounceID=UUID()
    private var paused=false
    private(set) var protection:ActiveEditorProtection
    var onProtectionChanged:((ActiveEditorProtection)->Void)?
    init(store:ActiveEditorRecoveryStore,initial:EditorDraft,explicitBase:EditorDraft?,explicitBaseSHA256:String?=nil,mediaBaseID:UUID?,mediaBaseSHA256:String?=nil,
         claimed:ActiveEditorRecoveryObservation?=nil){
        self.store=store;self.initial=initial
        // Claim retains the original immutable durable bases; a previously
        // removed media/explicit copy is not reassigned to another owner.
        self.explicitBase=claimed == nil ? explicitBase:claimed?.record.explicitBase
        self.explicitBaseSHA256=claimed == nil ? explicitBaseSHA256:claimed?.record.explicitBaseSHA256
        self.mediaBaseID=claimed == nil ? mediaBaseID:claimed?.record.mediaBaseID
        self.mediaBaseSHA256=claimed == nil ? mediaBaseSHA256:claimed?.record.mediaBaseSHA256
        self.sessionID=claimed?.record.sessionID ?? UUID()
        // A real chosen template/prefilled new draft already contains an
        // intentional change at entry. Blank or existing committed/saved
        // drafts are not given a phantom automatic recovery copy.
        // Resuming an actual interrupted media copy brings existing
        // unpublished editing state into the live editor, even without a
        // new keystroke. Before that potentially sole durable media copy is
        // ever cleared, establish an independent exact active journal.
        self.protectsInitialContent=claimed==nil &&
            (mediaBaseID != nil || (initial.original==nil && initial.validContent && explicitBase==nil))
        self.current=claimed
        self.protection=claimed==nil ? .idle:.saved
    }
    var hasOwnedCopy:Bool{current != nil}
    private func set(_ value:ActiveEditorProtection){
        if protection != value{protection=value;onProtectionChanged?(value)}
    }
    private func matchesOwner(_ draft:EditorDraft)->Bool{
        draft.id==initial.id && draft.original==initial.original && draft.origin==initial.origin
    }
    private func sameCheckpoint(_ a:EditorDraft,_ b:EditorDraft)->Bool{
        a.id==b.id && a.sameContent(b) && a.typingStyles==b.typingStyles
    }
    @discardableResult private func accept(_ draft:EditorDraft,force:Bool=false)->Bool{
        guard matchesOwner(draft) else{
            set(hasOwnedCopy ? .earlierKept:.unavailable(lastCopy:false));return false
        }
        if !hasOwnedCopy,inFlight==nil,!protectsInitialContent,initial.sameContent(draft){
            desired=nil;cancelDebounce();set(.idle);return false
        }
        if let pending=desired,sameCheckpoint(pending,draft){if force{desired=draft};return false}
        if let actual=current?.record.draft,sameCheckpoint(actual,draft),desired==nil{return false}
        desired=draft
        set(.pending)
        return true
    }
    /// Caret-only updates do not create a journal; a valid latest edit
    /// supersedes a queued older edit, and returning to the original through
    /// Undo still checkpoints that exact content if a recovery copy exists.
    func observe(_ draft:EditorDraft){
        guard !paused,accept(draft),desired != nil else{return}
        schedule()
    }
    private func schedule(){
        debounce?.cancel();let token=UUID();debounceID=token
        debounce=Task{@MainActor [weak self] in
            do{try await Task.sleep(nanoseconds:500_000_000)}catch{return}
            guard let self,!Task.isCancelled,!self.paused,self.debounceID==token else{return}
            _=await self.flushQueued()
        }
    }
    private func cancelDebounce(){debounce?.cancel();debounce=nil;debounceID=UUID()}
    private func flushQueued() async -> Bool{
        // Await the exact existing writer rather than allow its completion
        // to clear a later request; no queue of disk writes accumulates.
        while true {
            if let inFlight {
                let success=await inFlight.value
                if !success{return false}
                continue
            }
            guard let snapshot=desired else{return true}
            guard matchesOwner(snapshot) else{return false}
            let expected=current,sequence=expected?.record.sequence ?? 0
            guard sequence<UInt64.max else{set(.unavailable(lastCopy:hasOwnedCopy));return false}
            if let existing=expected?.record.draft,sameCheckpoint(existing,snapshot){
                desired=nil;set(.saved);return true
            }
            guard current != nil || ((mediaBaseID==nil || mediaBaseSHA256 != nil) && (explicitBase==nil || explicitBaseSHA256 != nil)) else{
                set(.unavailable(lastCopy:false));return false
            }
            let next=ActiveEditorRecovery(sessionID:sessionID,sequence:sequence+1,draft:snapshot,
                                          explicitBase:explicitBase,explicitBaseSHA256:explicitBaseSHA256,mediaBaseID:mediaBaseID,mediaBaseSHA256:mediaBaseSHA256)
            let source=store
            let operation=Task{@MainActor [weak self] ()->Bool in
                let result=await Task.detached(priority:.utility){()->ActiveEditorCheckpointOutcome in
                    do{return .written(try source.checkpoint(next,expected:expected))}
                    catch{
                        if error as? ActiveEditorRecoveryError == .changed{
                            do{return .changed(hasRecord:try source.observation() != nil)}
                            catch{return .unavailable}
                        }
                        return .unavailable
                    }
                }.value
                guard let self else{return false}
                self.inFlight=nil
                switch result {
                case .written(let actual):
                    self.current=actual
                    if let latest=self.desired,self.sameCheckpoint(latest,snapshot){self.desired=nil}
                    self.set(self.desired==nil ? .saved:.pending)
                    return true
                case .changed(let hasRecord):
                    // Only the real observed independent copy warrants a
                    // kept-owner status. Unknown/absent is not a saved claim.
                    self.set(hasRecord ? .earlierKept:.unavailable(lastCopy:false))
                    return false
                case .unavailable:
                    self.set(.unavailable(lastCopy:self.hasOwnedCopy));return false
                }
            }
            inFlight=operation
            if !(await operation.value){return false}
        }
    }
    /// Used by a real background transition, an external media handoff and
    /// before deliberate save/discard. The actual latest snapshot is frozen
    /// and the one current durable writer fully settles first.
    @discardableResult func pauseAndFlush(_ draft:EditorDraft)async->Bool{
        paused=true;cancelDebounce()
        guard matchesOwner(draft) else{
            _=await flushQueued()
            set(hasOwnedCopy ? .earlierKept:.unavailable(lastCopy:false))
            return false
        }
        accept(draft,force:true)
        guard await flushQueued() else{return false}
        // A completed callback alone isn't protection after another window
        // claimed/discarded the journal. Verify the actual current bytes
        // again before an older media checkpoint may be removed.
        guard let expected=current else{return !protectsInitialContent && initial.sameContent(draft)}
        do{
            let source=store
            let actual=try await Task.detached(priority:.utility){try source.observation()}.value
            guard current==expected,actual==expected else{
                set(actual==nil ? .unavailable(lastCopy:false):.earlierKept);return false
            }
            return true
        }catch{
            set(.unavailable(lastCopy:false));return false
        }
    }
    func resume(_ draft:EditorDraft){
        paused=false
        _=accept(draft)
        guard desired != nil else{return}
        schedule()
    }
    /// A successful note/explicit draft save or confirmed discard only.
    /// A stale process cannot delete a newer independent journal.
    func removeAfterSuccess()async throws{
        paused=true;cancelDebounce()
        if let inFlight{_ = await inFlight.value}
        guard let expected=current else{return}
        try await Task.detached(priority:.utility){[store] in try store.discard(observed:expected)}.value
        current=nil;desired=nil;set(.idle)
    }
}
