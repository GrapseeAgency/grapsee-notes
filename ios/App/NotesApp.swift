import Foundation
import SwiftUI
import Combine
import UniformTypeIdentifiers
import QuickLook
import UIKit

@main
struct GrapseeNotesApp: App {
    @UIApplicationDelegateAdaptor(AdvancedWorkspaceOrientationDelegate.self) private var orientationDelegate
    @AppStorage("grapsee.appearance.style") private var appearanceStyle="paper"
    @AppStorage("grapsee.appearance.mode") private var appearanceMode="system"
    @AppStorage("grapsee.paper.textSize") private var paperTextSize="system"
    @Environment(\.dynamicTypeSize) private var systemTextSize
    private var resolvedTextSize:DynamicTypeSize{
        let stored=PaperTextSizePreference.resolved(paperTextSize)
        if systemTextSize.isAccessibilitySize || appearanceStyle=="legacy" || stored == .system{return systemTextSize}
        switch stored {
        case .large:return .xLarge
        case .extraLarge:return .xxxLarge
        case .standard:return .large
        case .system:return systemTextSize
        }
    }
    var body: some Scene {
        WindowGroup {
            NotesList().environment(\.grapseePaperEnabled,appearanceStyle != "legacy").dynamicTypeSize(resolvedTextSize)
                .preferredColorScheme(appearanceMode=="dark" ? .dark : appearanceMode=="light" ? .light:nil)
        }
    }
}

/// The Paper notification UI receives only the current local notebook,
/// and resolves a note title on demand instead of copying content into
/// a notification payload or storing it in the reminder sidecar.
struct PaperReminderUIContext {
    let service:PaperReminderService
    let noteTitle:(UUID)->String?
    let openNote:(UUID)->Void
    let panelVisibility:(Bool)->Void
}
private struct PaperReminderUIContextKey:EnvironmentKey {
    static let defaultValue:PaperReminderUIContext?=nil
}
extension EnvironmentValues{
    var paperReminderUI:PaperReminderUIContext? {
        get{self[PaperReminderUIContextKey.self]}
        set{self[PaperReminderUIContextKey.self]=newValue}
    }
}

@MainActor
private final class NotesState: ObservableObject {
    @Published private(set) var book: NotesBook? {didSet{bookRevision &+= 1}}
    private var bookRevision:UInt64=0
    @Published var reminderNotice:String?
    var reminderService:PaperReminderService?{
        guard let book,book.isReadable else{return nil}
        return PaperReminderService.forNotebook(book.store.url)
    }
    func activateReminderAfterNoteSave(draftID:UUID,noteID:UUID)async{
        guard let service=reminderService else{return}
        do{
            let wasStaged=try service.staged(draftID:draftID) != nil
            if let reminder=try await service.noteSaved(draftID:draftID,noteID:noteID){
                if wasStaged && reminder.status == .scheduled{
                    reminderNotice="Your note was saved. "+PaperReminderPresentation.status(reminder)+". Next alert: "+PaperReminderPresentation.date(reminder.triggerAt,zoneID:reminder.zoneID)+"."
                }else if wasStaged && reminder.status == .delivered{
                    reminderNotice="Your note was saved. The reminder was delivered."
                }else if wasStaged || reminder.status == .pending{
                    reminderNotice="Your note was saved. "+reminder.status.displayLabel+(reminder.failure.map{". "+$0} ?? ". Open Notifications to review the reminder.")
                }
            }
        }catch{
            reminderNotice="Your note was saved. The reminder could not be verified; open Notifications to review it."
        }
    }
    func cancelReminderAfterNoteDelete(_ noteID:UUID)async{
        guard let service=reminderService else{return}
        do{
            try await service.noteDeleted(noteID:noteID)
        }catch{
            reminderNotice="The note was deleted, but reminder cleanup could not be verified. Review Notifications."
        }
    }
    func observedStagedDraftReminder(_ draftID:UUID)->PaperReminder?{try? reminderService?.staged(draftID:draftID)}
    func cancelReminderAfterDraftDiscard(_ draftID:UUID,expected:PaperReminder?)async{
        guard let service=reminderService,let expected else{return}
        do{_ = try await service.cancelDraftIfUnowned(draftID:draftID,expected:expected)}
        catch{reminderNotice="The recovery copy was discarded, but its staged reminder could not be cleared safely."}
    }

    func reload()async {
        let store:FileNotesStore
        if let book{store=book.store}
        else {
            #if DEBUG
            // Explicit disposable fixture flags always choose their private
            // isolated store. Failure must never fall through to user notes.
            if PaperDrawingNativeFixture.requested || PaperBatchDFixture.requested || PaperBatchCFixture.requested || PaperBatchBFixture.requested || PaperBatchAFixture.requested || PaperPhase1Fixture.requested{
                let fixtureStore:FileNotesStore
                do{
                    if PaperDrawingNativeFixture.requested{fixtureStore=try PaperDrawingNativeFixture.store()}
                    else if PaperBatchDFixture.requested{fixtureStore=try PaperBatchDFixture.store()}
                    else if PaperBatchCFixture.requested{fixtureStore=try PaperBatchCFixture.store()}
                    else if PaperBatchBFixture.requested{fixtureStore=try PaperBatchBFixture.store()}
                    else if PaperBatchAFixture.requested{fixtureStore=try PaperBatchAFixture.store()}
                    else{fixtureStore=try PaperPhase1Fixture.store()}
                }catch{return}
                let revision=bookRevision
                let loaded=await Task.detached(priority:.userInitiated){var current=NotesBook(store:fixtureStore);try? current.reload();return current}.value
                if bookRevision==revision{book=loaded}
                return
            }
            #endif
            guard let folder=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first else{return}
            store=FileNotesStore(url:folder.appendingPathComponent("GrapseeNotes",isDirectory:true).appendingPathComponent("notes-v1.json"))
        }
        let revision=bookRevision
        let loaded=await Task.detached(priority:.userInitiated){
            var current=NotesBook(store:store);try? current.reload();return current
        }.value
        if bookRevision==revision{book=loaded}
    }

    @discardableResult
    func save(id: UUID?, title: String, body: String, folderId: String?, initialCollectionID: String? = nil, expected: Note? = nil) throws -> Note {
        guard var current = book, current.isReadable else { throw NotesError.unreadable }
        defer { book = current }
        return try current.save(id: id, title: title, body: body, folderId: folderId, assignFolder: true, initialCollectionID: initialCollectionID, expectedNote: expected)
    }

    var draftStore: EditorDraftStore? {
        book.map { EditorDraftStore(url: $0.store.url.deletingLastPathComponent().appendingPathComponent("editor-draft.json")) }
    }

    var mediaCheckpointStore:EditorMediaCheckpointStore? {
        book.map { EditorMediaCheckpointStore(url:$0.store.url.deletingLastPathComponent().appendingPathComponent("editor-handoff.json")) }
    }
    var activeRecoveryStore:ActiveEditorRecoveryStore?{
        book.map{ActiveEditorRecoveryStore(url:$0.store.url.deletingLastPathComponent().appendingPathComponent("editor-active-recovery.json"))}
    }

    /// Capture an immutable per-window snapshot before leaving the actor.
    /// The store serializes compare-and-swap and atomic write across windows.
    /// Never install an older returned snapshot over a newer local mutation.
    private func editorWrite<T:Sendable>(_ operation:@escaping @Sendable (inout NotesBook)throws->T) async throws->T {
        guard let initial=book,initial.isReadable else{throw NotesError.unreadable}
        let revision=bookRevision
        let completed=await Task.detached(priority:.userInitiated) { () -> (NotesBook,Result<T,Error>) in
            var current=initial
            do {
                // Merge unrelated newer notes before applying the original
                // editor's exact note/draft expectation; never overwrite a
                // changed original. Store CAS still guards interleavings.
                let result=try NotesPersistence.transaction {
                    try current.reload()
                    return try operation(&current)
                }
                return (current,.success(result))
            } catch{return (current,.failure(error))}
        }.value
        if bookRevision==revision {book=completed.0}
        else {
            // A local reload/mutation happened while I/O was in flight. Read
            // latest disk state off-main, installing only if still current.
            let refreshedRevision=bookRevision
            let latest=await Task.detached(priority:.userInitiated) {
                var current=NotesBook(store:initial.store)
                try? current.reload()
                return current
            }.value
            if bookRevision==refreshedRevision {book=latest}
        }
        return try completed.1.get()
    }
    // Form saves share the same serialized off-main atomic write path as
    // the editor; the UI never encodes the whole notebook during a tap.
    func mutateAsync(_ operation:@escaping @Sendable (inout NotesBook)throws->Void) async throws {
        try await editorWrite(operation)
    }
    func saveEditor(_ draft: EditorDraft) async throws -> Note {
        try await editorWrite {try $0.saveEditorDraft(draft)}
    }
    func saveDrawingEditor(_ draft:EditorDraft) async throws->Note{
        try await editorWrite{try $0.saveDrawingEditorDraft(draft)}
    }
    func deleteEditor(_ original:Note) async throws {
        try await editorWrite {try $0.deleteEditorNote(original)}
        await cancelReminderAfterNoteDelete(original.id)
    }

    func createFolder(name: String) throws {
        guard var current = book else { throw NotesError.unreadable }
        defer { book = current }
        try current.createFolder(name: name)
    }

    func mutate(_ action: (inout NotesBook) throws -> Void) throws {
        guard var current = book else { throw NotesError.unreadable }
        defer { book = current }
        try action(&current)
    }

    func delete(id: UUID, expected: Note? = nil) throws {
        guard var current = book, current.isReadable else { throw NotesError.unreadable }
        defer { book = current }
        try current.delete(id: id, expectedNote: expected)
    }
}

private struct AttachmentPickerRequest: Identifiable {
    let id = UUID()
    let noteID: UUID
}
private struct PickedAttachment: Sendable {
    let name: String
    let data: Data
}
private struct AttachmentPreview: Identifiable, Sendable {
    let id = UUID()
    let directory: URL
    let url: URL
}

/// The immutable request lives in the presented sheet. UIKit delivers an
/// explicit cancellation as well as selection, unlike an orphaned mutable
/// target assigned before SwiftUI's file-importer presentation.
private struct NotesAttachmentPicker: UIViewControllerRepresentable {
    let completion: (URL?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let completion: (URL?) -> Void
        private var completed = false
        init(completion: @escaping (URL?) -> Void) { self.completion = completion }
        private func finish(_ url: URL?) {
            guard !completed else { return }
            completed = true
            completion(url)
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(urls.first) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }
    }
}

private enum EditorExit {
    case openDetail(UUID)
    case removedDetail(UUID)
}

@MainActor
private final class DrawingRoute: Identifiable {
    let id=UUID()
    let document:DrawingDocument
    let alreadySaved:Bool
    // Only the deliberate new drawing inherits its caller's exact folder.
    // Opening an existing saved drawing always keeps its own note metadata.
    let newFolderID:String?
    var original:Note?
    init(document:DrawingDocument,original:Note?=nil,newFolderID:String?=nil){
        self.document=document;self.original=original;self.newFolderID=newFolderID;alreadySaved=original != nil
    }
}

private struct EditRoute: Identifiable {
    let id = UUID()
    let note: Note?
    var folderId: String? = nil
    var initialCollectionID: String? = nil
    var initialText: String = ""
    var initialScan=false
    var initialTemplate:NoteTemplate?=nil
    var draft: EditorDraft? = nil
    var previousSavedDraft: EditorDraft? = nil
    var previousSavedSHA256:String? = nil
    var previousMediaCheckpoint: EditorMediaCheckpoint? = nil
    var previousMediaSHA256:String? = nil
    var claimedRecovery:ActiveEditorRecoveryObservation? = nil
}

/// Ephemeral route ownership, not a remembered folder preference. An explicit
/// Create opened from a real folder must retain that exact destination.
private struct PaperCreateOrigin{
    let navigation:NotesNavigationState
    let folderID:String?
    func belongs(to current:NotesNavigationState)->Bool{
        navigation.root==current.root && current.path.starts(with:navigation.path)
    }
}

@MainActor
private struct NotesList: View {
    @Environment(\.colorScheme) private var drawingColorScheme
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.scenePhase) private var scenePhase
    @State private var refreshingReminders=false
    @State private var reminderPanelVisible=false
    @State private var routingReminder=false
    @State private var queuedReminderNote:UUID?
    @StateObject private var state = NotesState()
    @State private var route: EditRoute?
    @State private var drawingRoute:DrawingRoute?
    @State private var requestedEditor: EditRoute?
    private struct PresentedMediaRecovery{
        let id=UUID()
        let owner:ActiveEditorMediaOwner
        let committedID:UUID?
        let alongsideEditorRecovery:Bool
        let navigation:NotesNavigationState
        let requestedID:UUID?
    }
    private struct PresentedSavedRecovery{
        let id=UUID()
        let owner:ActiveEditorSavedOwner
        let committedID:UUID?
        let navigation:NotesNavigationState
        let requestedID:UUID?
    }
    @State private var presentedMediaRecovery:PresentedMediaRecovery?
    @State private var presentedSavedRecovery:PresentedSavedRecovery?
    private var recoveredMediaCheckpoint:EditorMediaCheckpoint?{presentedMediaRecovery?.owner.checkpoint}
    private var recoveredDraft:EditorDraft?{presentedSavedRecovery?.owner.draft}
    private struct PresentedActiveRecovery{
        let id=UUID()
        let offer:ActiveEditorRecoveryOffer
        let navigation:NotesNavigationState
        let requestedID:UUID?
    }
    @State private var activeRecoveryOffer:PresentedActiveRecovery?
    @State private var confirmingRecoveryDiscard:UUID?
    @State private var deferredRecovery:ActiveEditorRecoveryObservation?
    @State private var editorCleanupNotice:String?
    @State private var draftRecoveryError: String?
    @State private var pendingEditorExit: EditorExit?
    @State private var started = false
    @State private var openingEditorID:UUID?
    @State private var reloadingNotebook=false
    @State private var rootMutation=false
    @State private var navigation = NotesNavigationState()
    @State private var paperDraftDeskRefresh=UUID()
    @State private var paperRequestedFolderParent:String?
    @State private var paperCreateOrigin:PaperCreateOrigin?
    @State private var paperFolderSearchOrigins:[PaperCreateOrigin]=[]
    @State private var attachmentRequest: AttachmentPickerRequest?
    @State private var activeAttachmentRequest: AttachmentPickerRequest?
    @State private var readingAttachment: AttachmentPickerRequest?
    @State private var preview: AttachmentPreview?
    @State private var preparingPreviewID: UUID?
    @State private var attachmentError: String?
    @State private var metadataError = false
    @State private var deleteTarget: Note?
    @State private var showDeleteError = false

    // A NavigationStack may deliver a path update after a tab transition.
    // Bind each update to the root that owned it; never let a retired stack's
    // write change the active tab or its new path.
    private var rootPath:Binding<[AppRoute]> {
        let owner=navigation.root
        return Binding(get:{
            navigation.root==owner ? navigation.path:[]
        },set:{ path in
            guard navigation.root==owner,navigation.path != path else{return}
            navigation.path=path
            prunePaperCreateOrigins()
        })
    }

    var body: some View {
        NavigationStack(path: rootPath) {
            Group {
                if !started {
                    ProgressView("Loading notes")
                } else if let book = state.book, book.isReadable {
                    switch navigation.root {
                    case .folders:
                        folderPage(book, active: $navigation.activeFolder, goHome: { goRoot("notes") })
                    case .tags:
                        expandedPage(book, .tags)
                    case .more:
                        expandedPage(book, .more)
                    case .notes:
                        NotesHome(notes:paper ? []:book.recentHomeNotes(),
                        pinnedNotes:paper ? paperRankedNotes(book.notes,pinned:true,limit:2):[],
                        paperRecentNotes:paper ? paperRankedNotes(book.notes,pinned:false,limit:8):[],
                        openPinned:{navigate(.favorites)},onPin:{paperMetadata($0,pinned:!$0.pinned)},
                        onFavorite:{paperMetadata($0,favorite:!$0.favorite)},onArchive:{paperMetadata($0,archived:true)},newNote: {
                            openEditor(EditRoute(note: nil))
                        }, checklist: {
                            openEditor(EditRoute(note: nil, initialText: "- [ ] "))
                        }, scan:{
                            openEditor(EditRoute(note:nil,initialScan:true))
                        }, draw:{openDrawing()}, open: { navigate(.detail($0.id)) }, search: {
                            navigate(.search)
                        }, viewAll: {
                            navigate(paper ? .allNotes:.search)
                        }, delete: { deleteTarget = $0 },
                        folders: { goRoot("folders") }, folderCount: book.folders.count,
                        tagCount: book.tags.count, collectionCount: book.allCollections.count,
                        archiveCount: book.collectionNotes(id: "archived").count,
                        tags: { goRoot("tags") }, collections: { if paper{navigate(.collections)}else{goRoot("tags")} },
                        archive: { navigate(paper ? .archive:.collection("archived")) }, more: { goRoot("more") },
                        createPage:{navigate(.create)},notifications:{navigate(.notifications)})
                    }
                } else {
                    unavailable
                }
            }
            .navigationBarHidden(true)
            .navigationDestination(for: AppRoute.self) { destination in
                if let book = state.book, book.isReadable {
                    switch destination {
                    case .expanded(let page): expandedPage(book, page).navigationBarHidden(true)
                    case .folder(let id):
                        StackedFolderPage(folderID: id) { binding in
                            folderPage(book, active: binding, goHome: pop, detailBackToCaller: true)
                        }.navigationBarHidden(true)
                    case .folderLibrary:
                        StackedFolderPage(folderID: nil) { binding in
                            folderPage(book, active: binding, goHome: pop)
                        }.navigationBarHidden(true)
                    }
                } else { unavailable }
            }
        }
        .environment(\.paperDraftDeskUI,PaperDraftDeskUIContext(refreshID:paperDraftDeskRefresh,open:openPaperDraftDesk))
        .environment(\.paperReminderUI,state.reminderService.map{service in
            PaperReminderUIContext(service:service,noteTitle:{id in
                state.book?.notes.first(where:{$0.id==id})?.displayTitle
            },openNote:{id in openReminderNote(id)},panelVisibility:{reminderPanelVisible=$0})
        })
        .task {
            guard !started else { return }
            await reloadNotebook()
            await inspectStartupRecovery()
            started=true
            await refreshReminderLifecycle()
        }
        .onChange(of:navigation){current in
            if let presented=activeRecoveryOffer,presented.navigation != current{clearActiveRecovery(presented)}
            if let presented=presentedMediaRecovery,presented.navigation != current{clearPresentedMedia(presented)}
            if let presented=presentedSavedRecovery,presented.navigation != current{clearPresentedSaved(presented)}
        }
        .onChange(of:scenePhase){phase in
            if phase == .active{Task{@MainActor in await refreshReminderLifecycle()}}
        }
        .onReceive(NotificationCenter.default.publisher(for:PaperReminderService.responseAvailable)){_ in
            consumeReminderResponse()
        }
        .onChange(of:canOpenReminderNote){available in
            if available{consumeReminderResponse()}
        }
        .fullScreenCover(item:$drawingRoute,onDismiss:consumeReminderResponse){session in
            DrawingStudioView(document:session.document,alreadySaved:session.alreadySaved,onClose:{
                guard drawingRoute?.id==session.id else{return}
                drawingRoute=nil
            },onSave:{document in
                guard drawingRoute?.id==session.id else{throw NotesError.changedOnDisk}
                let original=session.original,newFolderID=session.newFolderID
                let draft=try await Task.detached(priority:.userInitiated){
                    try makeDrawingNoteDraft(document:document,original:original,newFolderID:newFolderID)
                }.value
                guard drawingRoute?.id==session.id,session.original==original else{throw NotesError.changedOnDisk}
                let committed=try await state.saveDrawingEditor(draft)
                guard drawingRoute?.id==session.id else{throw NotesError.changedOnDisk}
                session.original=committed
            },savedDrawings:{
                guard drawingRoute?.id==session.id,let notes=state.book?.notes else{return []}
                return await Task.detached(priority:.userInitiated){
                    var results:[DrawingStudioSaved]=[]
                    for note in notes where !note.archived {
                        for attachment in note.attachments where isDrawingNoteAttachment(attachment){
                            if let document=try? decodeDrawingNoteAttachment(attachment){
                                results.append(DrawingStudioSaved(ownerID:note.id,document:document))
                            }
                        }
                    }
                    return results
                }.value
            },onOpen:{entry in
                guard drawingRoute?.id==session.id,
                      let note=state.book?.notes.first(where:{$0.id==entry.ownerID}),
                      let attachment=note.attachments.first(where:{$0.id==entry.document.id}),
                      isDrawingNoteAttachment(attachment) else{throw NotesError.missingNote}
                let decoded=try await Task.detached(priority:.userInitiated){
                    try decodeDrawingNoteAttachment(attachment)
                }.value
                guard let document=decoded else{throw DrawingNotesBridgeError.invalidDrawing}
                guard drawingRoute?.id==session.id,document==entry.document,
                      let latest=state.book?.notes.first(where:{$0.id==note.id}),
                      latest.attachments.contains(attachment) else{throw NotesError.changedOnDisk}
                session.original=latest
                return document
            },onNew:{
                session.original=nil
                return newDrawingDocument()
            })
        }
        .sheet(item: $route, onDismiss: finishEditorExit) { route in
            if let draft = route.draft {
                EditorHost(initial: draft, previousSavedDraft: route.previousSavedDraft,previousSavedSHA256:route.previousSavedSHA256,previousMediaCheckpoint:route.previousMediaCheckpoint,previousMediaSHA256:route.previousMediaSHA256,
                    recoveryStore:state.activeRecoveryStore,claimedRecovery:route.claimedRecovery,initialScan:route.initialScan,
                    folders: state.book?.folders ?? [], tags: state.book?.tags ?? [],reminderService:state.reminderService,
                    templateStore:state.book.map{PaperTemplateStore(url:$0.store.url.deletingLastPathComponent().appendingPathComponent("paper-templates-v1.json"),builtIns:paperAdditionalTemplates+noteTemplates)},
                    onReload: reloadNotebook,
                    onCommit: { edited in
                        let note = try await state.saveEditor(edited)
                        await state.activateReminderAfterNoteSave(draftID:edited.id,noteID:note.id)
                        if edited.original == nil, let origin = edited.origin,
                           state.book?.collections.first(where: { $0.id == origin })?.requireAttachment == true,
                           edited.attachments.isEmpty {
                            pendingEditorExit = .openDetail(note.id)
                        }
                    },
                    onSaveDraft: { edited, expected in
                        guard let store = state.draftStore else { throw NotesError.unreadable }
                        try await Task.detached(priority:.userInitiated){
                            try NotesPersistence.transaction{
                                if let expected{try requireExactActiveSaved(expected,drafts:store)}
                                try store.save(edited,expected:expected?.draft)
                            }
                        }.value
                    },
                    onDiscardDraft: { expected in
                        guard let store = state.draftStore else { throw NotesError.unreadable }
                        try await Task.detached(priority:.userInitiated){try discardExactActiveSaved(expected,drafts:store)}.value
                    },
                    onCheckpoint: { checkpoint,expected in
                        guard let store=state.mediaCheckpointStore else{throw NotesError.unreadable}
                        return try await Task.detached(priority:.userInitiated){
                            try NotesPersistence.transaction{
                                if let expected{try requireExactActiveMedia(expected,media:store)}
                                try store.save(checkpoint,expected:expected?.checkpoint)
                                return try exactActiveMediaOwner(checkpoint,media:store)
                            }
                        }.value
                    },
                    onClearCheckpointAsync: { expected in
                        guard let store=state.mediaCheckpointStore else{throw NotesError.unreadable}
                        try await Task.detached(priority:.userInitiated){try discardExactActiveMedia(expected,media:store)}.value
                    },
                    onCleanupWarning: { notice in editorCleanupNotice=(editorCleanupNotice.map{$0+"\n"} ?? "")+notice },
                    onDelete: { edited in
                        guard let original = edited.original else { throw NotesError.missingNote }
                        try await state.deleteEditor(original)
                        pendingEditorExit = .removedDetail(original.id)
                    })
            }
        }
        .sheet(item: $attachmentRequest, onDismiss: finishAttachmentPickerDismissal) { request in
            NotesAttachmentPicker { selection in completeAttachmentPicker(request, selection: selection) }
        }
        .quickLookPreview(previewBinding)
        .overlay {
            if let presented=activeRecoveryOffer{
                let offer=presented.offer
                if confirmingRecoveryDiscard==presented.id{
                    NotesDecisionCard(title:"Discard recovery copy?",message:"Only this private recovery copy will be removed. Any separately saved draft, interrupted-media copy or saved note is kept.",
                        confirm:"Discard recovery copy",cancel:"Keep copy",destructive:true,
                        action:{discardActiveRecovery(presented)},dismiss:{
                            if currentRecovery(presented),!rootMutation{confirmingRecoveryDiscard=nil}
                        }).accessibilityElement(children:.contain).accessibilityIdentifier("active-editor-recovery-discard")
                }else{
                    NotesDecisionCard(title:"Recover unsaved editor",
                        message:activeRecoveryMessage(offer),
                        confirm:offer.baseStatus == .alreadyCommitted ? "Open saved note":offer.hasSeparateMedia ? "Review interrupted media":"Resume",
                        cancel:"Later",alternative:"Discard recovery copy",
                        alternativeAction:{
                            if currentRecovery(presented),!rootMutation{confirmingRecoveryDiscard=presented.id}
                        },action:{
                            if offer.baseStatus == .alreadyCommitted{openCommittedRecovery(presented)}
                            else if offer.hasSeparateMedia{deferActiveRecovery(presented,reviewMedia:true)}
                            else{resumeActiveRecovery(presented)}
                        },dismiss:{deferActiveRecovery(presented,reviewMedia:false)})
                        .accessibilityElement(children:.contain).accessibilityIdentifier("active-editor-recovery-offer")
                }
            }else if let presented=presentedMediaRecovery{
                let committed=presented.committedID != nil
                NotesDecisionCard(title:committed ? "Interrupted copy already saved":"Recover unsaved note",
                    message:(committed ? "This exact interrupted copy is already saved as a note. The private copy is kept until you explicitly discard it.":"An external file, cover selection or document scan was interrupted. Your note, previously applied cover and staged files were preserved. The interrupted item must be selected again.")+(presented.alongsideEditorRecovery ? " An editor recovery copy is also kept separately.":""),
                    confirm:committed ? "Open saved note":"Resume",cancel:"Later",alternative:"Discard recovery copy",
                    alternativeAction:{discardPresentedMedia(presented)},action:{resumePresentedMedia(presented)},
                    dismiss:{if currentMedia(presented),!rootMutation{clearPresentedMedia(presented)}})
                    .accessibilityElement(children:.contain).accessibilityIdentifier("editor-media-recovery-offer")
            } else if let reminderNotice=state.reminderNotice {
                NotesDecisionCard(title:"Reminder status",message:reminderNotice,confirm:"OK",
                    action:{state.reminderNotice=nil;consumeReminderResponse()},dismiss:{state.reminderNotice=nil;consumeReminderResponse()})
            } else if let editorCleanupNotice {
                NotesDecisionCard(title:"Saved with recovery copy",message:editorCleanupNotice,confirm:"OK",
                    action:{self.editorCleanupNotice=nil},dismiss:{self.editorCleanupNotice=nil})
            } else if let presented=presentedSavedRecovery{
                let committed=presented.committedID != nil
                NotesDecisionCard(title:committed ? "Draft copy already saved":"Saved draft",
                    message:committed ? "This exact draft is already saved as a note. The private copy is kept until you explicitly discard it.":"A private draft is waiting. Resume it, or discard it and open your requested editor.",
                    confirm:committed ? "Open saved note":"Resume draft",cancel:"Cancel",
                    alternative:"Discard draft and continue",alternativeAction:{discardPresentedSaved(presented)},
                    action:{resumePresentedSaved(presented)},dismiss:{if currentSaved(presented),!rootMutation{clearPresentedSaved(presented)}})
                    .accessibilityElement(children:.contain).accessibilityIdentifier("editor-saved-recovery-offer")
            } else if let draftRecoveryError {
                NotesDecisionCard(title: "Draft unavailable", message: draftRecoveryError, confirm: "OK",
                    alternative: requestedEditor != nil ? "Open without recovering" : nil,
                    alternativeAction: {
                        if let requested=requestedEditor {
                            requestedEditor=nil;self.draftRecoveryError=nil;beginEditor(requested)
                        }
                    },
                    action: { requestedEditor=nil;self.draftRecoveryError=nil }, dismiss: { requestedEditor=nil;self.draftRecoveryError=nil })
            } else if let note = deleteTarget {
                NotesDecisionCard(title: "Move note to Bin?", message: "This local note and its attached copies can be restored from Recently Deleted.",
                    confirm: "Move to Bin", cancel: "Cancel", destructive: true,
                    action: {
                        guard !rootMutation else{return}
                        rootMutation=true;deleteTarget=nil
                        Task { @MainActor in
                            defer{rootMutation=false}
                            do {try await state.deleteEditor(note)}
                            catch{showDeleteError=true}
                        }
                    }, dismiss: { deleteTarget = nil })
            } else if showDeleteError {
                NotesDecisionCard(title: "Couldn’t delete note", message: "The notebook changed or could not be written. No deletion was confirmed.",
                    confirm: "Reload notebook", cancel: "Close", action: { Task {await reloadNotebook();showDeleteError=false} },
                    dismiss: { showDeleteError=false })
            } else if metadataError {
                NotesDecisionCard(title: "Couldn’t update notebook", message: "Reload the notebook before trying again.",
                    confirm: "Reload notebook", cancel: "Close", action: { Task {await reloadNotebook();metadataError=false} },
                    dismiss: { metadataError=false })
            } else if let attachmentError {
                NotesDecisionCard(title: "Attachment unavailable", message: attachmentError,
                    confirm: "OK", action: { self.attachmentError=nil }, dismiss: { self.attachmentError=nil })
            } else if readingAttachment != nil || preparingPreviewID != nil || openingEditorID != nil || reloadingNotebook || rootMutation {
                VStack {
                    ProgressView(readingAttachment != nil ? "Importing attachment…":preparingPreviewID != nil ? "Preparing preview…":openingEditorID != nil ? "Opening editor…":reloadingNotebook ? "Loading notes…":"Updating notes…").padding(14)
                        .background(.regularMaterial, in: Capsule())
                        .accessibilityIdentifier("attachment-import-progress")
                    Spacer()
                }.padding(.top, 16).allowsHitTesting(false)
            }
        }
    }

    private func presentMedia(_ owner:ActiveEditorMediaOwner,committedID:UUID?,alongsideRecovery:Bool){
        presentedMediaRecovery=PresentedMediaRecovery(owner:owner,committedID:committedID,alongsideEditorRecovery:alongsideRecovery,
                                                       navigation:navigation,requestedID:requestedEditor?.id)
    }
    private func presentSaved(_ owner:ActiveEditorSavedOwner,committedID:UUID?){
        presentedSavedRecovery=PresentedSavedRecovery(owner:owner,committedID:committedID,navigation:navigation,requestedID:requestedEditor?.id)
    }
    private func currentMedia(_ presented:PresentedMediaRecovery)->Bool{
        presentedMediaRecovery?.id==presented.id && requestedEditor?.id==presented.requestedID &&
            navigation==presented.navigation && route==nil && drawingRoute==nil
    }
    private func currentSaved(_ presented:PresentedSavedRecovery)->Bool{
        presentedSavedRecovery?.id==presented.id && requestedEditor?.id==presented.requestedID &&
            navigation==presented.navigation && route==nil && drawingRoute==nil
    }
    private func clearPresentedMedia(_ presented:PresentedMediaRecovery){
        guard presentedMediaRecovery?.id==presented.id else{return}
        presentedMediaRecovery=nil;requestedEditor=nil;paperDraftDeskRefresh=UUID()
    }
    private func clearPresentedSaved(_ presented:PresentedSavedRecovery){
        guard presentedSavedRecovery?.id==presented.id else{return}
        presentedSavedRecovery=nil;requestedEditor=nil;paperDraftDeskRefresh=UUID()
    }
    private func discardPresentedMedia(_ presented:PresentedMediaRecovery){
        guard currentMedia(presented),!rootMutation,let store=state.mediaCheckpointStore else{return}
        let request=requestedEditor,id=presented.owner.checkpoint.draft.id,expected=presented.owner
        let staged=state.observedStagedDraftReminder(id);rootMutation=true
        Task{@MainActor in
            defer{rootMutation=false}
            do{
                try await Task.detached(priority:.userInitiated){try discardExactActiveMedia(expected,media:store)}.value
                await state.cancelReminderAfterDraftDiscard(id,expected:staged)
                guard currentMedia(presented) else{return}
                clearPresentedMedia(presented);rootMutation=false
                if let request{openEditor(request)}
                else{await inspectStartupRecovery()}
            }catch{
                guard currentMedia(presented) else{return}
                clearPresentedMedia(presented);draftRecoveryError="The interrupted media recovery copy could not be discarded safely."
            }
        }
    }
    private func resumePresentedMedia(_ presented:PresentedMediaRecovery){
        guard currentMedia(presented),!rootMutation,let store=state.mediaCheckpointStore,
              let drafts=state.draftStore,let notebook=state.book?.store else{return}
        let expected=presented.owner,committedID=presented.committedID;rootMutation=true
        Task{@MainActor in
            defer{rootMutation=false}
            do{
                let saved=try await Task.detached(priority:.userInitiated){()->ActiveEditorSavedOwner? in
                    try NotesPersistence.transaction{
                        try requireExactActiveMedia(expected,media:store)
                        guard try actualCommittedCopyID(expected.checkpoint.draft,notebook:notebook)==committedID else{throw ActiveEditorRecoveryError.changed}
                        guard committedID==nil else{return nil}
                        return try historicalSavedOwner(expected.checkpoint,drafts:drafts)
                    }
                }.value
                guard currentMedia(presented),state.book?.store.url==notebook.url else{return}
                if let id=committedID{
                    await reloadNotebook()
                    guard currentMedia(presented),state.book?.notes.contains(where:{$0.id==id})==true else{throw NotesError.changedOnDisk}
                    clearPresentedMedia(presented);navigate(.detail(id))
                }else{
                    clearPresentedMedia(presented)
                    let draft=expected.checkpoint.draft
                    route=EditRoute(note:draft.original,folderId:draft.folderId,initialCollectionID:draft.origin,draft:draft,
                        previousSavedDraft:saved?.draft,previousSavedSHA256:saved?.rawSHA256,
                        previousMediaCheckpoint:expected.checkpoint,previousMediaSHA256:expected.rawSHA256)
                }
            }catch{
                guard currentMedia(presented) else{return}
                clearPresentedMedia(presented);draftRecoveryError="The interrupted-media recovery copy or saved note changed. It has not been replaced."
            }
        }
    }
    private func discardPresentedSaved(_ presented:PresentedSavedRecovery){
        guard currentSaved(presented),!rootMutation,let store=state.draftStore else{return}
        let request=requestedEditor,id=presented.owner.draft.id,expected=presented.owner
        let staged=state.observedStagedDraftReminder(id);rootMutation=true
        Task{@MainActor in
            defer{rootMutation=false}
            do{
                try await Task.detached(priority:.userInitiated){try discardExactActiveSaved(expected,drafts:store)}.value
                await state.cancelReminderAfterDraftDiscard(id,expected:staged)
                guard currentSaved(presented) else{return}
                clearPresentedSaved(presented);rootMutation=false
                if let request{openEditor(request)}
            }catch{
                guard currentSaved(presented) else{return}
                clearPresentedSaved(presented);draftRecoveryError="The saved draft could not be discarded safely."
            }
        }
    }
    private func resumePresentedSaved(_ presented:PresentedSavedRecovery){
        guard currentSaved(presented),!rootMutation,let store=state.draftStore,let notebook=state.book?.store else{return}
        let expected=presented.owner,committedID=presented.committedID;rootMutation=true
        Task{@MainActor in
            defer{rootMutation=false}
            do{
                try await Task.detached(priority:.userInitiated){
                    try NotesPersistence.transaction{
                        try requireExactActiveSaved(expected,drafts:store)
                        guard try actualCommittedCopyID(expected.draft,notebook:notebook)==committedID else{throw ActiveEditorRecoveryError.changed}
                    }
                }.value
                guard currentSaved(presented),state.book?.store.url==notebook.url else{return}
                if let id=committedID{
                    await reloadNotebook()
                    guard currentSaved(presented),state.book?.notes.contains(where:{$0.id==id})==true else{throw NotesError.changedOnDisk}
                    clearPresentedSaved(presented);navigate(.detail(id))
                }else{
                    clearPresentedSaved(presented)
                    let draft=expected.draft
                    route=EditRoute(note:draft.original,folderId:draft.folderId,initialCollectionID:draft.origin,draft:draft,
                        previousSavedDraft:draft,previousSavedSHA256:expected.rawSHA256)
                }
            }catch{
                guard currentSaved(presented) else{return}
                clearPresentedSaved(presented);draftRecoveryError="The saved draft or note changed. It has not been replaced."
            }
        }
    }
    private func currentRecovery(_ presented:PresentedActiveRecovery)->Bool{
        activeRecoveryOffer?.id==presented.id && requestedEditor?.id==presented.requestedID &&
            navigation==presented.navigation && route==nil && drawingRoute==nil
    }
    private func presentActiveRecovery(_ offer:ActiveEditorRecoveryOffer){
        activeRecoveryOffer=PresentedActiveRecovery(offer:offer,navigation:navigation,requestedID:requestedEditor?.id);confirmingRecoveryDiscard=nil
    }
    private func activeRecoveryMessage(_ offer:ActiveEditorRecoveryOffer)->String{
        if offer.baseStatus == .alreadyCommitted{return "This exact recovery copy is already saved as a note. Your independently saved drafts remain separate."}
        if offer.hasSeparateMedia{return "An interrupted-media copy and an editor recovery copy are both kept separately. Review the interrupted media first. Nothing will be merged automatically."}
        var text="A private copy of your last protected edit is available. Resume it or keep it for later. It has not been saved as a note."
        if offer.baseStatus == .conflict{text += " The original note or its location changed; saving will require the existing conflict decision."}
        if offer.explicit != nil,offer.previousExplicit==nil{text += " A different explicitly saved draft is kept separately."}
        return text
    }
    private func clearActiveRecovery(_ presented:PresentedActiveRecovery){
        guard activeRecoveryOffer?.id==presented.id else{return}
        activeRecoveryOffer=nil;confirmingRecoveryDiscard=nil;requestedEditor=nil;paperDraftDeskRefresh=UUID()
    }
    private func inspectStartupRecovery()async{
        guard route==nil,let book=state.book,book.isReadable,let drafts=state.draftStore,
              let media=state.mediaCheckpointStore,let recovery=state.activeRecoveryStore else{return}
        let owner=navigation,token=UUID()
        guard openingEditorID==nil else{return};openingEditorID=token
        defer{if openingEditorID==token{openingEditorID=nil}}
        do{
            let result=try await Task.detached(priority:.userInitiated){
                try inspectOpeningActiveRecovery(notebook:book.store,drafts:drafts,media:media,recovery:recovery)
            }.value
            guard openingEditorID==token,route==nil,navigation==owner,activeRecoveryOffer==nil else{return}
            switch result{
            case .media(let owner,let committedID):presentMedia(owner,committedID:committedID,alongsideRecovery:true)
            case .offer(let offer) where offer.observation != deferredRecovery:presentActiveRecovery(offer)
            default:openingEditorID=nil;await showStartupMedia()
            }
        }catch{
            guard openingEditorID==token,route==nil,navigation==owner else{return}
            draftRecoveryError="A private recovery copy could not be read. It has not been replaced."
        }
    }
    private func showStartupMedia(alongsideRecovery:Bool=false)async{
        guard let media=state.mediaCheckpointStore,let notebook=state.book?.store,route==nil,activeRecoveryOffer==nil else{return}
        let owner=navigation,token=UUID()
        guard openingEditorID==nil else{return};openingEditorID=token
        defer{if openingEditorID==token{openingEditorID=nil}}
        do{
            let result=try await Task.detached(priority:.userInitiated){()->(ActiveEditorMediaOwner,UUID?)? in
                try NotesPersistence.transaction{
                    guard let actual=try recoverEditorMedia(notebook:notebook,media:media) else{return nil}
                    return (try exactActiveMediaOwner(actual,media:media),try actualCommittedCopyID(actual.draft,notebook:notebook))
                }
            }.value
            guard openingEditorID==token,navigation==owner,route==nil,activeRecoveryOffer==nil else{return}
            if let result{presentMedia(result.0,committedID:result.1,alongsideRecovery:alongsideRecovery)}
        }catch{
            guard openingEditorID==token,navigation==owner,route==nil else{return}
            draftRecoveryError="An interrupted media recovery copy could not be read. It has not been replaced."
        }
    }
    private func deferActiveRecovery(_ presented:PresentedActiveRecovery,reviewMedia:Bool){
        guard currentRecovery(presented),!rootMutation else{return}
        let request=requestedEditor
        deferredRecovery=presented.offer.observation;clearActiveRecovery(presented)
        if let request{openEditor(request)}
        else if reviewMedia{Task{@MainActor in await showStartupMedia(alongsideRecovery:true)}}
    }
    private func resumeActiveRecovery(_ presented:PresentedActiveRecovery){
        guard currentRecovery(presented),!rootMutation,!presented.offer.hasSeparateMedia,
              let notebook=state.book?.store,let drafts=state.draftStore,let media=state.mediaCheckpointStore,let recovery=state.activeRecoveryStore else{return}
        let offer=presented.offer;rootMutation=true
        Task{@MainActor in
            defer{rootMutation=false}
            do{
                let claimed=try await Task.detached(priority:.userInitiated){
                    try claimActiveEditorRecovery(expected:offer,notebook:notebook,drafts:drafts,media:media,recovery:recovery,newSessionID:UUID())
                }.value
                guard currentRecovery(presented),state.book?.store.url==notebook.url else{return}
                clearActiveRecovery(presented);deferredRecovery=nil
                let draft=claimed.record.draft
                route=EditRoute(note:draft.original,folderId:draft.folderId,initialCollectionID:draft.origin,draft:draft,
                                previousSavedDraft:offer.previousExplicit,previousSavedSHA256:offer.previousExplicitSHA256,previousMediaCheckpoint:offer.previousMedia,
                                previousMediaSHA256:offer.previousMediaSHA256,claimedRecovery:claimed)
            }catch{
                guard currentRecovery(presented) else{return}
                clearActiveRecovery(presented);draftRecoveryError="This recovery copy changed or could not be safely opened. Nothing was replaced. Open an editor to check again."
            }
        }
    }
    private func discardActiveRecovery(_ presented:PresentedActiveRecovery){
        guard currentRecovery(presented),confirmingRecoveryDiscard==presented.id,!rootMutation,
              let notebook=state.book?.store,let drafts=state.draftStore,let media=state.mediaCheckpointStore,let recovery=state.activeRecoveryStore else{return}
        let offer=presented.offer,id=offer.record.draft.id,request=requestedEditor
        let staged=state.observedStagedDraftReminder(id);rootMutation=true
        Task{@MainActor in
            defer{rootMutation=false}
            do{
                try await Task.detached(priority:.userInitiated){
                    try discardActiveEditorRecovery(expected:offer,notebook:notebook,drafts:drafts,media:media,recovery:recovery)
                }.value
                await state.cancelReminderAfterDraftDiscard(id,expected:staged)
                guard currentRecovery(presented),state.book?.store.url==notebook.url else{return}
                clearActiveRecovery(presented);deferredRecovery=nil
                rootMutation=false
                if let request{openEditor(request)}
                else{await showStartupMedia()}
            }catch{
                guard currentRecovery(presented) else{return}
                clearActiveRecovery(presented);draftRecoveryError="The recovery copy changed or could not be discarded safely. Nothing was replaced."
            }
        }
    }
    private func openCommittedRecovery(_ presented:PresentedActiveRecovery){
        guard currentRecovery(presented),!rootMutation,presented.offer.baseStatus == .alreadyCommitted,
              let notebook=state.book?.store,let drafts=state.draftStore,let media=state.mediaCheckpointStore,let recovery=state.activeRecoveryStore else{return}
        let offer=presented.offer,id=offer.record.draft.id;rootMutation=true
        Task{@MainActor in
            defer{rootMutation=false}
            do{
                let verified=try await Task.detached(priority:.userInitiated){
                    try verifyCommittedActiveRecovery(expected:offer,notebook:notebook,drafts:drafts,media:media,recovery:recovery)
                }.value
                guard verified==id,currentRecovery(presented),state.book?.store.url==notebook.url else{return}
                await reloadNotebook()
                guard currentRecovery(presented),state.book?.store.url==notebook.url else{return}
                clearActiveRecovery(presented)
                if state.book?.notes.contains(where:{$0.id==id})==true{navigate(.detail(id))}
                else{draftRecoveryError="The previously saved note is not available in the current notebook."}
            }catch{
                guard currentRecovery(presented) else{return}
                clearActiveRecovery(presented);draftRecoveryError="The already-saved note or recovery copy changed. Check the notebook again."
            }
        }
    }

    private func openEditor(_ request:EditRoute) {
        guard route==nil,drawingRoute==nil,recoveredDraft==nil,recoveredMediaCheckpoint==nil,activeRecoveryOffer==nil,openingEditorID==nil,preparingPreviewID==nil,preview==nil,!rootMutation else{return}
        guard let media=state.mediaCheckpointStore,let drafts=state.draftStore,let recovery=state.activeRecoveryStore,
              let book=state.book,book.isReadable else{return}
        let token=UUID(),base=navigation
        openingEditorID=token
        Task { @MainActor in
            defer{if openingEditorID==token{openingEditorID=nil}}
            do {
                let active=try await Task.detached(priority:.userInitiated){
                    try inspectOpeningActiveRecovery(notebook:book.store,drafts:drafts,media:media,recovery:recovery)
                }.value
                guard openingEditorID==token,navigation==base,route==nil else{return}
                switch active{
                case .media(let owner,let committedID):
                    requestedEditor=request;presentMedia(owner,committedID:committedID,alongsideRecovery:true);return
                case .offer(let offer) where offer.observation != deferredRecovery:
                    requestedEditor=request;presentActiveRecovery(offer);return
                default:break
                }
                let (result,mediaOwner,savedOwner)=try await Task.detached(priority:.userInitiated){()->(EditorRecoveryLookup,ActiveEditorMediaOwner?,ActiveEditorSavedOwner?) in
                    try NotesPersistence.transaction{
                        let result=try lookupEditorRecovery(notebook:book.store,drafts:drafts,media:media)
                        switch result{
                        case .media(let checkpoint),.committedMedia(let checkpoint):return (result,try exactActiveMediaOwner(checkpoint,media:media),nil)
                        case .saved(let draft),.committedSaved(let draft):return (result,nil,try exactActiveSavedOwner(draft,drafts:drafts))
                        case .none:return (result,nil,nil)
                        }
                    }
                }.value
                guard openingEditorID==token,navigation==base,route==nil else{return}
                switch result{
                case .media(let checkpoint),.committedMedia(let checkpoint):
                    guard let mediaOwner,mediaOwner.checkpoint==checkpoint else{throw NotesError.changedOnDisk}
                    let committedID:UUID?;if case .committedMedia=result{committedID=checkpoint.draft.id}else{committedID=nil}
                    requestedEditor=request;presentMedia(mediaOwner,committedID:committedID,alongsideRecovery:false)
                case .saved(let draft),.committedSaved(let draft):
                    guard let savedOwner,savedOwner.draft==draft else{throw NotesError.changedOnDisk}
                    let committedID:UUID?;if case .committedSaved=result{committedID=draft.id}else{committedID=nil}
                    requestedEditor=request;presentSaved(savedOwner,committedID:committedID)
                case .none:beginEditor(request)
                }
            }catch{
                guard openingEditorID==token,navigation==base,route==nil else{return}
                requestedEditor=request
                draftRecoveryError="A private saved draft or recovery copy could not be read. It has not been replaced. You can open an editor without recovering it; saving a note will not replace the damaged copy."
            }
        }
    }

    @MainActor private func openPaperDraftDesk(_ action:PaperDraftDeskAction,expected:PaperDraftDeskSnapshot,
                                                displayedRootRefresh:UUID,stillCurrent:@MainActor ()->Bool)async throws{
        guard stillCurrent(),displayedRootRefresh==paperDraftDeskRefresh,paper,expandedPageIsCurrent(.draftDesk),canOpenReminderNote,!routingReminder,
              let book=state.book,book.isReadable,let drafts=state.draftStore,let media=state.mediaCheckpointStore,
              let recovery=state.activeRecoveryStore
        else{throw NotesError.changedOnDisk}
        let owner=navigation,token=UUID()
        openingEditorID=token
        defer{if openingEditorID==token{openingEditorID=nil}}
        let result=try await Task.detached(priority:.userInitiated){
            try verifyPaperDraftDeskAction(action,expected:expected,notebook:book.store,drafts:drafts,media:media,recovery:recovery)
        }.value
        try Task.checkCancellation()
        guard stillCurrent(),displayedRootRefresh==paperDraftDeskRefresh,openingEditorID==token,navigation==owner,
              paper,expandedPageIsCurrent(.draftDesk),route==nil,drawingRoute==nil,
              requestedEditor==nil,recoveredDraft==nil,recoveredMediaCheckpoint==nil,activeRecoveryOffer==nil,preview==nil,
              preparingPreviewID==nil,attachmentRequest==nil,activeAttachmentRequest==nil,readingAttachment==nil,
              !rootMutation,!reloadingNotebook,!routingReminder,!reminderPanelVisible,draftRecoveryError==nil,
              editorCleanupNotice==nil,deleteTarget==nil,!showDeleteError,!metadataError,attachmentError==nil,
              state.reminderNotice==nil,state.book?.isReadable==true,state.book?.store.url==book.store.url
        else{throw NotesError.changedOnDisk}
        switch result{
        case .new:
            beginEditor(EditRoute(note:nil))
        case .saved(let draft):
            guard let rawSHA=expected.savedSHA256 else{throw NotesError.changedOnDisk}
            route=EditRoute(note:draft.original,folderId:draft.folderId,initialCollectionID:draft.origin,
                            draft:draft,previousSavedDraft:draft,previousSavedSHA256:rawSHA)
        case .media(let checkpoint):
            // The same native editor recovery route as the existing explicit
            // Resume action, with exact original media/explicit expectations.
            let draft=checkpoint.draft
            guard let rawSHA=expected.mediaSHA256 else{throw NotesError.changedOnDisk}
            let explicit=expected.saved.flatMap{saved in expected.savedSHA256.map{ActiveEditorSavedOwner(draft:saved,rawSHA256:$0)}}
            let owned=historicalSavedOwner(checkpoint,current:explicit)
            route=EditRoute(note:draft.original,folderId:draft.folderId,initialCollectionID:draft.origin,
                            draft:draft,previousSavedDraft:owned?.draft,previousSavedSHA256:owned?.rawSHA256,
                            previousMediaCheckpoint:checkpoint,previousMediaSHA256:rawSHA)
        case .recovery(let offer):
            presentActiveRecovery(offer)
        case .committed(let id):
            guard state.book?.notes.contains(where:{$0.id==id})==true else{throw NotesError.changedOnDisk}
            navigate(.detail(id))
        }
    }

    private func beginEditor(_ request: EditRoute) {
        do {
            guard let book=state.book else { throw NotesError.unreadable }
            var next=request
            let latest:Note?
            if let original=request.note {
                guard let found=book.notes.first(where:{$0.id==original.id}) else{throw NotesError.missingNote}
                latest=found
            }else{latest=nil}
            if latest==nil,let folderID=request.folderId,!book.folders.contains(where:{$0.id==folderID}){
                throw NotesError.invalidMetadata
            }
            next.draft=try book.makeEditorDraft(note: latest, folderId: request.folderId,
                initialCollectionID: request.initialCollectionID, kind: request.initialText.isEmpty ? .note : .checklist)
            if let template=request.initialTemplate{
                guard latest==nil,var draft=next.draft,draft.applyTemplate(template) else{throw NotesError.invalidMetadata}
                next.draft=draft
            }
            route=next
        } catch { draftRecoveryError="The requested note, template or collection is no longer available." }
    }

    private func finishEditorExit() {
        paperDraftDeskRefresh=UUID()
        let outcome = pendingEditorExit
        pendingEditorExit = nil
        switch outcome {
        case .openDetail(let id):
            // Saved atomically with its initial view. Do not perform a second
            // write or change the stack before the editor has dismissed.
            if state.book?.isReadable == true, state.book?.notes.contains(where: { $0.id == id }) == true {
                navigation.push(.expanded(.detail(id)))
            }
        case .removedDetail(let id):
            if navigation.path.last == .expanded(.detail(id)) { pop() }
        case nil: break
        }
        consumeReminderResponse()
    }

    private func refreshReminderLifecycle()async{
        guard !refreshingReminders,let service=state.reminderService else{return}
        refreshingReminders=true
        defer{refreshingReminders=false;consumeReminderResponse()}
        // Read/reconcile existing local requests only. This does not request
        // permission, and no new reminder is made during launch.
        do{_ = try await service.reconcile()}catch{}
    }
    private var canOpenReminderNote:Bool{
        started && state.book?.isReadable==true && route==nil && drawingRoute==nil &&
            requestedEditor==nil && recoveredDraft==nil && recoveredMediaCheckpoint==nil && activeRecoveryOffer==nil &&
            openingEditorID==nil && preview==nil && attachmentRequest==nil && activeAttachmentRequest==nil &&
            readingAttachment==nil && preparingPreviewID==nil && !rootMutation && !reloadingNotebook &&
            deleteTarget==nil && !showDeleteError && !metadataError && attachmentError==nil &&
            draftRecoveryError==nil && editorCleanupNotice==nil && state.reminderNotice==nil && !reminderPanelVisible
    }
    private func openReminderNote(_ id:UUID){
        queuedReminderNote=id
        consumeReminderResponse()
    }
    private func consumeReminderResponse(){
        // Do not consume an OS response while an editor or a drawing owns
        // the navigation. A subsequent genuine dismissal consumes it once.
        guard canOpenReminderNote,!routingReminder,let service=state.reminderService else{return}
        guard let id=queuedReminderNote ?? service.takeOpenedNote() else{return}
        queuedReminderNote=nil;routingReminder=true
        Task{@MainActor in
            defer{
                routingReminder=false
                if queuedReminderNote != nil && canOpenReminderNote{consumeReminderResponse()}
            }
            // Re-read persisted notes; a tap cannot navigate to a stale,
            // deleted or ambiguous identity from a previous window.
            await reloadNotebook()
            guard canOpenReminderNote else{if queuedReminderNote==nil{queuedReminderNote=id};return}
            guard state.book?.notes.contains(where:{$0.id==id})==true else{return}
            navigate(.detail(id))
            if navigation.path.last == .expanded(.detail(id)){
                do{try service.acknowledgeOpenedNote(id)}
                catch{state.reminderNotice="The note opened, but its reminder could not be marked read."}
            }
        }
    }

    private func reloadNotebook()async {
        guard !reloadingNotebook else{return}
        reloadingNotebook=true;defer{reloadingNotebook=false}
        await state.reload()
        if let book=state.book,book.isReadable {
            navigation.reconcile(notes:book.notes,folders:book.folders,tags:book.tags,collections:book.collections)
            prunePaperCreateOrigins()
        }
    }

    private func prunePaperCreateOrigins(){
        let current=navigation
        if let origin=paperCreateOrigin,!origin.belongs(to:current){paperCreateOrigin=nil}
        paperFolderSearchOrigins.removeAll{!$0.belongs(to:current)}
    }
    private func navigate(_ page: ExpandedDestination,folderContext:String?=nil) {
        let next = AppRoute.expanded(page)
        guard navigation.path.last != next else { return }
        if page == .create{
            let searchOrigin=paperFolderSearchOrigins.last{origin in
                origin.navigation.root==navigation.root && origin.navigation.path==navigation.path
            }
            let folderID=folderContext ?? searchOrigin?.folderID
            if let folderID,state.book?.folders.contains(where:{$0.id==folderID}) != true{metadataError=true;return}
            navigation.push(next)
            paperCreateOrigin=PaperCreateOrigin(navigation:navigation,folderID:folderID)
            return
        }
        if page == .search,let folderContext{
            guard state.book?.folders.contains(where:{$0.id==folderContext})==true else{metadataError=true;return}
            navigation.push(next)
            paperFolderSearchOrigins.append(PaperCreateOrigin(navigation:navigation,folderID:folderContext))
            return
        }
        // Each pushed Search owns its native query state, so an independently
        // opened Search cannot overwrite an earlier Search when returning.
        if case .detail(let id)=page {
            guard state.book?.notes.contains(where:{$0.id==id})==true else{return}
            navigation.push(next)
            // Opening real content must not wait on a full notebook rewrite.
            // Recent-view metadata is still committed using the serial CAS path.
            Task { @MainActor in
                do{try await state.mutateAsync{try $0.markViewed(id:id)}}
                catch{if navigation.path.contains(next){metadataError=true}}
            }
            return
        }
        navigation.push(next)
    }
    private func pop() {
        navigation.back()
        prunePaperCreateOrigins()
    }
    private func goRoot(_ root: String) {
        guard let destination = NotesRootDestination(rawValue: root.lowercased()) else { return }
        navigation.select(destination)
        prunePaperCreateOrigins()
    }
    private func validatedPaperCreateOrigin(_ expected:NotesNavigationState)->PaperCreateOrigin?{
        guard let origin=paperCreateOrigin,origin.navigation==expected else{metadataError=true;return nil}
        if let folderID=origin.folderID,state.book?.folders.contains(where:{$0.id==folderID}) != true{
            metadataError=true;return nil
        }
        return origin
    }
    private func openPaperCreateEditor(initialText:String="",initialScan:Bool=false){
        guard route==nil,drawingRoute==nil,recoveredDraft==nil,recoveredMediaCheckpoint==nil,openingEditorID==nil,
              preparingPreviewID==nil,preview==nil,state.mediaCheckpointStore != nil,state.draftStore != nil,
              state.book?.isReadable==true else{return}
        guard expandedPageIsCurrent(.create),let origin=paperCreateOrigin,origin.navigation==navigation else{
            metadataError=true;return
        }
        if let folderID=origin.folderID,state.book?.folders.contains(where:{$0.id==folderID}) != true{
            // A real previously selected folder may have disappeared. Do not
            // silently turn this request into an unfiled note.
            metadataError=true;return
        }
        let request=EditRoute(note:nil,folderId:origin.folderID,initialText:initialText,initialScan:initialScan)
        pop()
        openEditor(request)
    }

    private func paperMetadata(_ expected:Note,pinned:Bool?=nil,favorite:Bool?=nil,archived:Bool?=nil){
        Task{@MainActor in
            do {
                try await state.mutateAsync{current in
                    guard let latest=current.notes.first(where:{$0.id==expected.id}) else{throw NotesError.missingNote}
                    if let pinned,latest.pinned != expected.pinned && latest.pinned != pinned{throw NotesError.changedOnDisk}
                    if let favorite,latest.favorite != expected.favorite && latest.favorite != favorite{throw NotesError.changedOnDisk}
                    if let archived,latest.archived != expected.archived && latest.archived != archived{throw NotesError.changedOnDisk}
                    try current.setNoteMetadata(id:expected.id,pinned:pinned,favorite:favorite,archived:archived)
                }
            }catch{metadataError=true}
        }
    }

    private func folderPage(_ book: NotesBook, active: Binding<String?>, goHome: @escaping () -> Void, detailBackToCaller: Bool = false) -> some View {
        NotesFoldersView(folders: book.folders, notes: book.visible(""),
            goHome: goHome, goNotesRoot: {goRoot("notes")}, goFoldersRoot: {goRoot("folders")},
            detailBackToCaller: detailBackToCaller, open: { navigate(.detail($0.id)) },
            newNote: { openEditor(EditRoute(note: nil, folderId: $0)) },
            createFolder: { paperRequestedFolderParent=nil;navigate(.createFolder) },
            createChildFolder:{parent in paperRequestedFolderParent=parent;navigate(.createFolder)},
            checklistHere:{id in openEditor(EditRoute(note:nil,folderId:id,initialText:"- [ ] "))},
            scanHere:{id in openEditor(EditRoute(note:nil,folderId:id,initialScan:true))},
            onPinNote:{paperMetadata($0,pinned:!$0.pinned)},onFavoriteNote:{paperMetadata($0,favorite:!$0.favorite)},
            onArchiveNote:{paperMetadata($0,archived:true)},onDeleteNote:{deleteTarget=$0},
            onUpdateFolder:{expected,name,pinned in
                try await state.mutateAsync{current in
                    guard current.folders.first(where:{$0.id==expected.id})==expected else{throw NotesError.changedOnDisk}
                    try current.updateFolder(id:expected.id,name:name,color:expected.color,icon:expected.icon,
                        description:expected.description,cover:expected.cover,paperIllustration:expected.paperIllustration,
                        pinned:pinned,parentId:expected.parentId,customCover:expected.customCover)
                }
            },
            appearanceSnapshot:book.snapshotValue,
            onUpdateFolderAppearance:{expected,snapshot,choice in
                try await state.mutateAsync{current in
                    guard current.snapshotValue==snapshot,current.folders.first(where:{$0.id==expected.id})==expected else{throw NotesError.changedOnDisk}
                    try current.updateFolderAppearance(expected:expected,color:choice.color,icon:choice.icon,
                        cover:choice.legacyCover,paperIllustration:choice.illustration,customCover:choice.custom,
                        catalogArtworkID:choice.catalogArtworkID,catalogArtworkSHA256:choice.catalogArtworkSHA256)
                }
            },
            createMenu:{openEditor(EditRoute(note:nil))},
            checklist:{openEditor(EditRoute(note:nil,initialText:"- [ ] "))},
            scan:{openEditor(EditRoute(note:nil,initialScan:true))},draw:{openDrawing(folderID:paper ? active.wrappedValue:nil)},globalSearch:{navigate(.search,folderContext:paper ? active.wrappedValue:nil)},
            createPage:{navigate(.create,folderContext:active.wrappedValue)},notifications:{navigate(.notifications)},
            tags: { goRoot("tags") }, more: { goRoot("more") }, active: active)
    }

    private func expandedPage(_ book: NotesBook, _ page: ExpandedDestination) -> some View {
        ExpandedNotesPage(book: book, destination: page, onBack:{
            if expandedPageIsCurrent(page){pop()}
        },
            onNavigate:{target in
                guard expandedPageIsCurrent(page),let current=state.book,current.isReadable else{return}
                if case .collection(let id)=target {
                    if id.hasPrefix("tag:"){
                        guard current.tags.contains(where:{$0.id==String(id.dropFirst(4))}) else{metadataError=true;return}
                    }else if !current.allCollections.contains(where:{$0.id==id}){metadataError=true;return}
                }
                switch target{
                case .tagForm(let id):
                    if let id,!current.tags.contains(where:{$0.id==id}){metadataError=true;return}
                case .collectionForm(let id):
                    if let id,!current.collections.contains(where:{$0.id==id}){metadataError=true;return}
                case .moveNote(let id),.versions(let id),.reminder(let id):
                    guard current.notes.contains(where:{$0.id==id}) else{metadataError=true;return}
                default:break
                }
                if target == .createFolder{
                    if page == .create{
                        guard let origin=validatedPaperCreateOrigin(navigation) else{return}
                        paperRequestedFolderParent=origin.folderID
                    }else{paperRequestedFolderParent=nil}
                }
                navigate(target)
            }, onRoot: goRoot,
            onOpen: { openEditor(EditRoute(note: $0, folderId: $0.folderId)) },
            onRead:{navigate(.detail($0.id))},
            onCreateChecklist:{
                if page == .create{openPaperCreateEditor(initialText:"- [ ] ")}
                else{openEditor(EditRoute(note:nil,initialText:"- [ ] "))}
            },
            onCreateScan:{
                if page == .create{openPaperCreateEditor(initialScan:true)}
                else{openEditor(EditRoute(note:nil,initialScan:true))}
            },
            onCreateDrawing:{
                if page == .create{openPaperCreateDrawing()}
                else{openDrawing()}
            },
            onNew: { folderID in
                if page == .create{openPaperCreateEditor();return}
                let origin: String?
                switch page {
                case .collection(let id): origin = id
                case .favorites: origin = "favorites"
                default: origin = nil
                }
                openEditor(EditRoute(note: nil, folderId: folderID, initialCollectionID: origin))
            },
            onNewFavoriteContext: { origin in
                guard page == .favorites, origin == "pinned" || origin == "favorites" else { return }
                openEditor(EditRoute(note: nil, initialCollectionID: origin))
            },
            onCreateFolder: { name, color, icon, description, cover in
                try await state.mutateAsync { _ = try $0.createFolder(name: name, color: color, icon: icon, description: description, cover: cover) }
            },
            paperInitialFolderParent:paperRequestedFolderParent,
            onCreatePaperFolder:{name,choice,description,parent,pin in
                try await state.mutateAsync{current in
                    _ = try current.createFolder(name:name,color:choice.color,icon:choice.icon,description:description,
                        cover:choice.legacyCover,paperIllustration:choice.illustration,pinned:pin,parentId:parent,customCover:choice.custom,
                        catalogArtworkID:choice.catalogArtworkID,catalogArtworkSHA256:choice.catalogArtworkSHA256)
                }
            },
            onCreateTag: { name, color in try await state.mutateAsync { _ = try $0.createTag(name: name, color: color) } },
            onEditTag:{expected,name,color in
                try await state.mutateAsync{current in
                    guard current.tags.first(where:{$0.id==expected.id})==expected else{throw NotesError.changedOnDisk}
                    try current.editTag(id:expected.id,name:name,color:color)
                }
            },
            onDeleteTag:{expected in
                try await state.mutateAsync{current in
                    guard let latest=current.tags.first(where:{$0.id==expected.id}) else{return}
                    guard latest==expected else{throw NotesError.changedOnDisk}
                    try current.deleteTag(id:expected.id)
                }
            },
            onCreateCollection: { name, tags, all, attachment, description in
                try await state.mutateAsync { _ = try $0.createCollection(name: name, tagIDs: tags, matchAll: all, requireAttachment: attachment, description: description) }
            },
            onEditCollection:{expected,name,tags,all,attachment,description in
                try await state.mutateAsync{current in
                    guard current.collections.first(where:{$0.id==expected.id})==expected else{throw NotesError.changedOnDisk}
                    try current.updateCollection(id:expected.id,name:name,tagIDs:tags,matchAll:all,requireAttachment:attachment,description:description)
                }
            },
            onSaveNoteTags:{expected,tags in
                try await state.mutateAsync{current in
                    guard let latest=current.notes.first(where:{$0.id==expected.id}),
                          Set(latest.tags)==Set(expected.tags) || Set(latest.tags)==Set(tags) else{throw NotesError.changedOnDisk}
                    try current.setNoteMetadata(id:expected.id,tags:tags)
                }
            },
            onDeleteCollection:{expected in
                try await state.mutateAsync{current in
                    guard let latest=current.collections.first(where:{$0.id==expected.id}) else{return}
                    guard latest==expected else{throw NotesError.changedOnDisk}
                    try current.deleteCollection(id:expected.id)
                }
            },
            onSavePaperTag:{expected,name,color,pinned,selected,original in
                try await state.mutateAsync{current in
                    let ids=selected.sorted{$0.uuidString<$1.uuidString}
                    if let expected{
                        guard current.tags.first(where:{$0.id==expected.id})==expected else{throw NotesError.changedOnDisk}
                        let actual=Set(current.notes.filter{$0.tags.contains(expected.id)}.map(\.id))
                        guard actual==original else{throw NotesError.changedOnDisk}
                        try current.editTag(id:expected.id,name:name,color:color,pinned:pinned,noteIDs:ids)
                    }else{
                        _ = try current.createTag(name:name,color:color,pinned:pinned,noteIDs:ids)
                    }
                }
            },
            onSavePaperCollection:{expected,name,all,rules in
                try await state.mutateAsync{current in
                    if let expected{
                        guard current.collections.first(where:{$0.id==expected.id})==expected else{throw NotesError.changedOnDisk}
                        try current.updateCollection(id:expected.id,name:name,tagIDs:expected.tagIDs,
                            matchAll:all,requireAttachment:expected.requireAttachment,description:expected.description,paperRules:rules)
                    }else{
                        _ = try current.createCollection(name:name,matchAll:all,paperRules:rules ?? [])
                    }
                }
            },
            onMovePaperNote:{expected,target in
                try await state.mutateAsync{current in
                    guard let latest=current.notes.first(where:{$0.id==expected.id}),
                          expected.sameEditorVersion(latest) else{throw NotesError.changedOnDisk}
                    try current.moveNote(id:expected.id,folderId:target,expected:latest)
                }
            },
            onRestoreTrash:{expected,remap,folder,tags in
                try await state.mutateAsync{current in
                    guard current.deletedNotes.first(where:{$0.id==expected.id})==expected else{throw NotesError.changedOnDisk}
                    try current.restoreDeleted(id:expected.id,remap:remap,folderId:folder,tagIDs:tags)
                }
            },
            onRestoreTrashAll:{expected in try await state.mutateAsync{try $0.restoreAllDeleted(expected:expected)}},
            onPurgeTrashAll:{expected in try await state.mutateAsync{try $0.permanentlyDeleteAll(expected:expected)}},
            onRestoreTrashSelection:{expected in try await state.mutateAsync{try $0.restoreDeletedBatch(expected:expected)}},
            onPurgeTrashSelection:{expected in try await state.mutateAsync{try $0.permanentlyDeleteBatch(expected:expected)}},
            onArchiveRestore:{expected in try await state.mutateAsync{try $0.restoreArchived(expected:expected)}},
            onArchiveTrash:{expected in
                try await state.mutateAsync{try $0.moveToTrashBatch(expected:expected)}
                for note in expected{await state.cancelReminderAfterNoteDelete(note.id)}
            },
            onRestoreVersion:{expected,revision in
                try await state.mutateAsync{current in
                    guard current.revisions.contains(revision),let latest=current.notes.first(where:{$0.id==expected.id}),expected.sameEditorVersion(latest) else{throw NotesError.changedOnDisk}
                    try current.restoreRevision(noteId:expected.id,revisionId:revision.id,expected:latest)
                }
            },
            onDeleteVersion:{revision in
                try await state.mutateAsync{current in
                    guard current.revisions.contains(revision) else{throw NotesError.changedOnDisk}
                    try current.deleteRevision(noteId:revision.noteId,revisionId:revision.id)
                }
            },
            onUsePaperTemplate:{template in
                openPaperTemplate(template,from:page)
            },
            onAddPaperDerivative:{noteID,source,name,data in
                try await state.mutateAsync{current in
                    guard let note=current.notes.first(where:{$0.id==noteID}),note.attachments.contains(source) else{throw NotesError.changedOnDisk}
                    try current.addAttachment(id:noteID,name:name,data:data,addedAt:Date(),sourceKind:.image)
                }
            },
            onRemovePaperAttachments:{snapshot,selected in
                try await state.mutateAsync{try $0.removeAttachments(expected:snapshot,selected:selected)}
            },
            onToggleChecklist:{expected,line in
                try await state.mutateAsync{current in
                    // The line index belongs to the exact displayed body.
                    // Never toggle another row after a concurrent reorder/edit.
                    guard let latest=current.notes.first(where:{$0.id==expected.id}),
                          latest.body.utf16.elementsEqual(expected.body.utf16),
                          latest.kind==expected.kind,latest.richVersion==expected.richVersion else{throw NotesError.changedOnDisk}
                    try current.toggleChecklist(id:expected.id,line:line)
                }
            },
            onRemoveAttachment:{id,expected in
                try await state.mutateAsync{current in
                    guard let latest=current.notes.first(where:{$0.id==id}) else{throw NotesError.missingNote}
                    guard let attached=latest.attachments.first(where:{$0.id==expected.id}) else{return}
                    guard attached==expected else{throw NotesError.changedOnDisk}
                    try current.removeAttachment(id:id,attachmentID:expected.id)
                }
            },
            onDeleteNote:{expected in
                try await state.mutateAsync{current in
                    guard let latest=current.notes.first(where:{$0.id==expected.id}) else{return}
                    // A recent-view timestamp alone is not a competing edit.
                    guard expected.sameEditorVersion(latest) else{throw NotesError.changedOnDisk}
                    try current.delete(id:expected.id,expectedNote:latest)
                }
                await state.cancelReminderAfterNoteDelete(expected.id)
            },
            onMetadata:{expected,pinned,favorite,archived,tags in
                try await state.mutateAsync{current in
                    guard let latest=current.notes.first(where:{$0.id==expected.id}) else{throw NotesError.missingNote}
                    // Explicit labeled target states are idempotent. Preserve
                    // unrelated text/cover/attachment edits on the latest note.
                    if let pinned,latest.pinned != expected.pinned && latest.pinned != pinned{throw NotesError.changedOnDisk}
                    if let favorite,latest.favorite != expected.favorite && latest.favorite != favorite{throw NotesError.changedOnDisk}
                    if let archived,latest.archived != expected.archived && latest.archived != archived{throw NotesError.changedOnDisk}
                    if let tags,Set(latest.tags) != Set(expected.tags) && Set(latest.tags) != Set(tags){throw NotesError.changedOnDisk}
                    try current.setNoteMetadata(id:expected.id,pinned:pinned,favorite:favorite,archived:archived,tags:tags)
                }
            },
            onRememberSearch:{query in try await state.mutateAsync{try $0.rememberSearch(query)}},
            onClearSearch:{try await state.mutateAsync{try $0.clearRecentSearches()}},
            onPickAttachment:pickAttachment,
            onViewAttachment:previewAttachment,
            onOpenFolder:{id in
                guard expandedPageIsCurrent(page),state.book?.folders.contains(where:{$0.id==id})==true else{metadataError=true;return}
                navigation.push(.folder(id))
            },
            onOpenFolderLibrary:{if expandedPageIsCurrent(page){navigation.push(.folderLibrary)}})
    }

    private func openPaperTemplate(_ template:NoteTemplate,from page:ExpandedDestination)->Bool{
        guard page == .templates,expandedPageIsCurrent(page),template.isValid,
              route==nil,drawingRoute==nil,recoveredDraft==nil,recoveredMediaCheckpoint==nil,openingEditorID==nil,
              preparingPreviewID==nil,preview==nil,state.mediaCheckpointStore != nil,state.draftStore != nil,
              state.book?.isReadable==true else{return false}
        var folderID:String?=nil
        if navigation.path.dropLast().last == .expanded(.create){
            // The template gallery is genuinely a child of this exact Create
            // route; recover that caller before constructing the new draft.
            var owner=navigation;owner.path.removeLast()
            guard let origin=validatedPaperCreateOrigin(owner) else{return false}
            folderID=origin.folderID
        }
        openEditor(EditRoute(note:nil,folderId:folderID,initialTemplate:template))
        return true
    }
    private func expandedPageIsCurrent(_ page:ExpandedDestination)->Bool {
        if navigation.path.last == .expanded(page){return true}
        guard navigation.path.isEmpty else{return false}
        return (navigation.root == .tags && page == .tags) || (navigation.root == .more && page == .more)
    }
    private func pickAttachment(_ noteID: UUID) {
        guard attachmentRequest == nil, activeAttachmentRequest == nil, route == nil,drawingRoute==nil, preview == nil, preparingPreviewID==nil else { return }
        guard readingAttachment == nil else {
            attachmentError = "A selected file is still being imported. Wait for it to finish before selecting another."
            return
        }
        guard state.book?.notes.contains(where: { $0.id == noteID }) == true else {
            attachmentError = "This note no longer exists."
            return
        }
        let request = AttachmentPickerRequest(noteID: noteID)
        activeAttachmentRequest = request
        attachmentRequest = request
    }

    private func finishAttachmentPickerDismissal() {
        // Interactive dismissal may not call the UIKit delegate. Keep the
        // request until dismissal completes, then discard any unselected target.
        if attachmentRequest == nil { activeAttachmentRequest = nil }
    }

    private func completeAttachmentPicker(_ request: AttachmentPickerRequest, selection: URL?) {
        guard activeAttachmentRequest?.id == request.id else { return }
        activeAttachmentRequest = nil
        attachmentRequest = nil
        guard let selection else { return }
        readingAttachment = request
        Task {
            do {
                let picked = try await Task.detached(priority: .userInitiated) {
                    try Self.readPickedAttachment(selection)
                }.value
                guard readingAttachment?.id == request.id else { return }
                do {
                    try await state.mutateAsync { try $0.addAttachment(id:request.noteID,name:picked.name,data:picked.data) }
                } catch NotesError.missingNote {
                    attachmentError = "The note was deleted before this file could be attached."
                } catch NotesError.invalidMetadata {
                    attachmentError = "This file name or content cannot be stored in the notebook."
                } catch {
                    attachmentError = "The file was read, but the notebook could not save it. Reload and try again."
                }
            } catch {
                if readingAttachment?.id == request.id {
                    attachmentError = "Choose a readable, nonempty file up to 10 MB."
                }
            }
            if readingAttachment?.id == request.id { readingAttachment = nil }
        }
    }

    nonisolated private static func readPickedAttachment(_ url: URL) throws -> PickedAttachment {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var outcome: Result<PickedAttachment, Error>?
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { readableURL in
            outcome = Result {
                let resource = try readableURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                let bound = 10 * 1024 * 1024
                guard resource.isRegularFile == true, let size = resource.fileSize, size > 0, size <= bound else {
                    throw NotesError.invalidMetadata
                }
                let handle = try FileHandle(forReadingFrom: readableURL)
                defer { try? handle.close() }
                var bytes = Data()
                while bytes.count <= bound {
                    let remaining = min(64 * 1024, bound + 1 - bytes.count)
                    guard let chunk = try handle.read(upToCount: remaining), !chunk.isEmpty else { break }
                    bytes.append(chunk)
                }
                guard !bytes.isEmpty, bytes.count <= bound, bytes.count == size else { throw NotesError.invalidMetadata }
                return PickedAttachment(name: url.lastPathComponent, data: bytes)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw NotesError.unreadable }
        return try outcome.get()
    }

    private var previewBinding: Binding<URL?> {
        let presentedID = preview?.id
        return Binding(get: { preview?.url }, set: { value in
            guard value == nil, let current = preview, current.id == presentedID else { return }
            preview = nil
            try? FileManager.default.removeItem(at: current.directory)
        })
    }

    private var canOpenDrawing:Bool{
        drawingRoute==nil && route==nil && requestedEditor==nil && recoveredMediaCheckpoint==nil && activeRecoveryOffer==nil &&
            openingEditorID==nil && attachmentRequest==nil && readingAttachment==nil && preparingPreviewID==nil &&
            preview==nil && !rootMutation && !reloadingNotebook && state.book?.isReadable==true
    }
    private func openPaperCreateDrawing(){
        guard canOpenDrawing else{return}
        guard expandedPageIsCurrent(.create),let origin=paperCreateOrigin,origin.navigation==navigation else{
            metadataError=true;return
        }
        if let folderID=origin.folderID,state.book?.folders.contains(where:{$0.id==folderID}) != true{
            metadataError=true;return
        }
        let folderID=origin.folderID
        pop()
        openDrawing(folderID:folderID)
    }
    private func openDrawing(folderID:String?=nil){
        guard canOpenDrawing else{return}
        if let folderID,state.book?.folders.contains(where:{$0.id==folderID}) != true{metadataError=true;return}
        #if DEBUG
        if PaperDrawingNativeFixture.requested{
            guard let fixture=try? PaperDrawingNativeFixture.drawing(base:newDrawingDocument())else{metadataError=true;return}
            drawingRoute=DrawingRoute(document:fixture,newFolderID:folderID)
            return
        }
        if PaperPhase1Fixture.requested{
            guard let fixture=try? PaperPhase1Fixture.drawing() else{metadataError=true;return}
            drawingRoute=DrawingRoute(document:fixture,newFolderID:folderID)
            return
        }
        #endif
        drawingRoute=DrawingRoute(document:newDrawingDocument(),newFolderID:folderID)
    }
    /// Only deliberate NEW drawing creation takes the chosen Paper default.
    /// Reopening/editing any existing GDRAW preserves its actual pixel space,
    /// background, profile, brush and layers regardless of app appearance.
    private func newDrawingDocument()->DrawingDocument{
        guard paper else{return DrawingDocument()}
        let dark=drawingColorScheme == .dark
        // The newly registered Studio pen is a real pressure-sensitive
        // profile; its taper/spacing/smoothing are saved with this new drawing.
        let profile=AdvancedBrushCatalog.builtIns.first(where:{$0.id=="advanced.paper-studio-pen"})
        let ink=dark ? "#BA9CFF":"#6923DA"
        if let profile{
            let settings=profile.settings
            return DrawingDocument(schemaVersion:2,title:"Untitled drawing",width:1200,height:1600,background:dark ? "#191827":"#FFFFFF",
                paperTexture:false,brush:DrawingBrushPreset(name:profile.name,toolId:profile.baseToolId,color:ink,size:settings.size,
                    opacity:settings.opacity,smoothing:settings.smoothing,pressure:settings.pressureEnabled ?? true,advancedBrush:settings),
                advancedBrushState:AdvancedBrushState(selectedId:profile.id,favorites:[profile.id]),advancedPaperSurface:"smooth").normalizedPaperSchema()
        }
        return DrawingDocument(title:"Untitled drawing",width:1200,height:1600,background:dark ? "#191827":"#FFFFFF",
            paperTexture:false,brush:DrawingBrushPreset(name:"Studio pen",toolId:"ink.fine",color:ink,size:6),advancedPaperSurface:"smooth")
    }

    private func openDrawingAttachment(_ attachment:NoteAttachment,owner:Note){
        let token=UUID(),origin=navigation
        preparingPreviewID=token
        Task{@MainActor in
            defer{if preparingPreviewID==token{preparingPreviewID=nil}}
            do{
                let decoded=try await Task.detached(priority:.userInitiated){
                    try decodeDrawingNoteAttachment(attachment)
                }.value
                guard let document=decoded else{throw DrawingNotesBridgeError.invalidDrawing}
                guard preparingPreviewID==token,navigation==origin,drawingRoute==nil,route==nil,
                      attachmentRequest==nil,let latest=state.book?.notes.first(where:{$0.id==owner.id}),
                      latest.attachments.contains(attachment) else{return}
                drawingRoute=DrawingRoute(document:document,original:latest)
            }catch{
                if preparingPreviewID==token,navigation==origin{attachmentError="This editable drawing could not be opened. Its saved file has been preserved."}
            }
        }
    }

    private func previewAttachment(_ attachment: NoteAttachment) {
        guard preview == nil, preparingPreviewID==nil,route == nil,drawingRoute==nil, attachmentRequest == nil else { return }
        guard state.book?.notes.contains(where: { $0.attachments.contains(attachment) }) == true else {
            attachmentError = "This attachment was removed."
            return
        }
        if isDrawingNoteAttachment(attachment){
            let matches=state.book?.notes.filter{$0.attachments.contains(attachment)} ?? []
            guard matches.count==1,let owner=matches.first else{attachmentError="The saved drawing has an ambiguous owner.";return}
            openDrawingAttachment(attachment,owner:owner);return
        }
        let token=UUID(), origin=navigation
        preparingPreviewID=token
        Task { @MainActor in
            defer{if preparingPreviewID==token{preparingPreviewID=nil}}
            do {
                let prepared=try await Task.detached(priority:.userInitiated) {
                    let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
                    do {
                        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
                        let url=directory.appendingPathComponent(try Self.safePreviewName(attachment.name))
                        try attachment.data.write(to:url,options:[.atomic,.completeFileProtection])
                        return AttachmentPreview(directory:directory,url:url)
                    }catch{try? FileManager.default.removeItem(at:directory);throw error}
                }.value
                guard preparingPreviewID==token,navigation==origin,route==nil,attachmentRequest==nil,
                      state.book?.notes.contains(where:{$0.attachments.contains(attachment)})==true else {
                    try? FileManager.default.removeItem(at:prepared.directory);return
                }
                preview=prepared
            }catch{if preparingPreviewID==token,navigation==origin{attachmentError="This local attachment could not be previewed."}}
        }
    }

    nonisolated private static func safePreviewName(_ name:String)throws->String {
        let safe=name.replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"\\",with:"_")
        guard !safe.isEmpty,safe != ".",safe != "..",!safe.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else{throw NotesError.invalidMetadata}
        return safe
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Notes unavailable").font(.headline)
            Text("The notes file couldn’t be opened. No notes were replaced.")
            Button("Retry loading notes") { Task{await reloadNotebook()} }
        }
        .padding()
    }

}

private struct StackedFolderPage<Content: View>: View {
    @State private var active: String?
    let content: (Binding<String?>) -> Content
    init(folderID: String?, content: @escaping (Binding<String?>) -> Content) {
        _active = State(initialValue: folderID)
        self.content = content
    }
    var body: some View { content($active) }
}

struct NotesEditorPalette {
    let dark: Bool
    var background: Color { dark ? Color(red: 0.05, green: 0.09, blue: 0.14) : Color(red: 0.97, green: 0.94, blue: 0.89) }
    var surface: Color { dark ? Color(red: 0.09, green: 0.14, blue: 0.20) : Color(red: 1, green: 0.98, blue: 0.95) }
    var ink: Color { dark ? Color(red: 0.96, green: 0.91, blue: 0.82) : Color(red: 0.18, green: 0.17, blue: 0.12) }
    var secondary: Color { dark ? Color(red: 0.76, green: 0.74, blue: 0.70) : Color(red: 0.37, green: 0.34, blue: 0.27) }
    var accent: Color { dark ? Color(red: 0.93, green: 0.76, blue: 0.48) : Color(red: 0.29, green: 0.34, blue: 0.13) }
    var border: Color { dark ? Color(red: 0.46, green: 0.37, blue: 0.25) : Color(red: 0.75, green: 0.64, blue: 0.45) }
    var danger: Color { dark ? Color(red: 1, green: 0.62, blue: 0.58) : Color(red: 0.63, green: 0.15, blue: 0.13) }
}

// Genuine app-owned confirmation surface. Visual face and native touch
// target are separate; semantic icons describe the actual action.
struct NotesDecisionCard: View {
    let title: String
    let message: String
    let confirm: String
    var cancel: String? = nil
    var destructive = false
    var alternative: String? = nil
    var alternativeAction: (() -> Void)? = nil
    var headerGlyph:String?=nil
    var confirmGlyph:String?=nil
    let action: () -> Void
    let dismiss: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var actionGlyph:String{
        if let confirmGlyph{return confirmGlyph}
        let word=confirm.lowercased()
        if destructive||word.contains("delete")||word.contains("discard")||word.contains("remove"){return "trash"}
        if word.contains("reload")||word.contains("retry"){return "arrow.clockwise"}
        if word.contains("resume")||word.contains("recover"){return "arrow.uturn.forward"}
        if word.contains("replace"){return "doc.on.doc"}
        return "checkmark"
    }
    private var titleGlyph:String{
        if let headerGlyph{return headerGlyph}
        if destructive{return "exclamationmark.triangle"}
        if title.localizedCaseInsensitiveContains("unavailable")||title.localizedCaseInsensitiveContains("couldn’t")||title.localizedCaseInsensitiveContains("attention"){return "exclamationmark.circle"}
        if title.localizedCaseInsensitiveContains("draft")||title.localizedCaseInsensitiveContains("recover"){return "doc.text"}
        return actionGlyph
    }
    var body: some View {
        let p=NotesEditorPalette(dark:scheme == .dark)
        ZStack {
            Color.black.opacity(0.43).ignoresSafeArea().onTapGesture(perform:dismiss).accessibilityHidden(true)
            ViewThatFits(in:.vertical){
                panel(p)
                ScrollView{panel(p)}.scrollIndicators(.hidden)
            }.padding(24)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func panel(_ p:NotesEditorPalette)->some View{
        VStack(alignment:.leading,spacing:14){
            HStack(spacing:12){
                Image(systemName:titleGlyph).font(.system(size:25,weight:.medium))
                    .foregroundStyle(destructive ? p.danger:p.accent)
                    .frame(width:44,height:44)
                    .background(p.surface,in:RoundedRectangle(cornerRadius:14))
                    .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(p.border,lineWidth:0.8))
                    .accessibilityHidden(true)
                Text(title).font(.system(.title2,design:.serif)).foregroundStyle(p.ink)
                    .accessibilityAddTraits(.isHeader).fixedSize(horizontal:false,vertical:true)
            }
            Text(message).font(.body).foregroundStyle(p.secondary).fixedSize(horizontal:false,vertical:true)
            actionFace(confirm,glyph:actionGlyph,palette:p,primary:true,danger:destructive,action:action)
            if let alternative,let alternativeAction{
                actionFace(alternative,glyph:"doc.text",palette:p,primary:false,danger:false,action:alternativeAction)
            }
            if let cancel{
                actionFace(cancel,glyph:"xmark",palette:p,primary:false,danger:false,action:dismiss)
            }
        }
        .padding(22).frame(maxWidth:420)
        .background(p.surface,in:RoundedRectangle(cornerRadius:24))
        .overlay(RoundedRectangle(cornerRadius:24).strokeBorder(p.border,lineWidth:0.8))
        .shadow(color:.black.opacity(0.22),radius:18,y:8)
        .accessibilityAddTraits(.isModal)
    }
    private func actionFace(_ label:String,glyph:String,palette p:NotesEditorPalette,primary:Bool,danger:Bool,action:@escaping ()->Void)->some View{
        Button(action:action){
            HStack(spacing:8){
                Image(systemName:glyph).font(.system(size:15,weight:.semibold)).accessibilityHidden(true)
                Text(label).font(.body.weight(.semibold)).fixedSize(horizontal:false,vertical:true)
            }.foregroundStyle(primary ? (p.dark ? Color.black:Color.white):p.ink)
                .padding(.horizontal,16).padding(.vertical,6)
                .frame(maxWidth:.infinity,minHeight:34)
                .background(primary ? (danger ? p.danger:p.accent):p.surface,in:Capsule())
                .overlay(Capsule().strokeBorder(primary ? Color.clear:p.border,lineWidth:0.8))
                .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(DecisionCardPress(reduceMotion:reduceMotion))
    }
}
private struct DecisionCardPress:ButtonStyle{
    let reduceMotion:Bool
    func makeBody(configuration:Configuration)->some View{
        configuration.label.opacity(configuration.isPressed ? 0.74:1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98:1)
            .animation(reduceMotion ? nil:.easeOut(duration:0.12),value:configuration.isPressed)
    }
}
