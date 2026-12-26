import Foundation
import SwiftUI
import UniformTypeIdentifiers
import QuickLook
import UIKit

@main
struct GrapseeNotesApp: App {
    var body: some Scene {
        WindowGroup { NotesList() }
    }
}

@MainActor
private final class NotesState: ObservableObject {
    @Published private(set) var book: NotesBook? {didSet{bookRevision &+= 1}}
    private var bookRevision:UInt64=0

    func reload() {
        if book == nil, let folder = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first {
            let file = folder.appendingPathComponent("GrapseeNotes", isDirectory: true)
                .appendingPathComponent("notes-v1.json")
            book = NotesBook(store: FileNotesStore(url: file))
        }
        guard var current = book else { return }
        // reload() clears the snapshot and marks it unavailable before a failed read.
        try? current.reload()
        book = current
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
                try current.reload()
                let result=try operation(&current)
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
    func deleteEditor(_ original:Note) async throws {
        try await editorWrite {try $0.delete(id:original.id,expectedNote:original)}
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
private struct AttachmentPreview: Identifiable {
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

private struct EditRoute: Identifiable {
    let id = UUID()
    let note: Note?
    var folderId: String? = nil
    var initialCollectionID: String? = nil
    var initialText: String = ""
    var draft: EditorDraft? = nil
    var previousSavedDraft: EditorDraft? = nil
    var previousMediaCheckpoint: EditorMediaCheckpoint? = nil
}

@MainActor
private struct NotesList: View {
    @StateObject private var state = NotesState()
    @State private var route: EditRoute?
    @State private var requestedEditor: EditRoute?
    @State private var recoveredDraft: EditorDraft?
    @State private var recoveredMediaCheckpoint:EditorMediaCheckpoint?
    @State private var editorCleanupNotice:String?
    @State private var draftRecoveryError: String?
    @State private var pendingEditorExit: EditorExit?
    @State private var started = false
    @State private var navigation = NotesNavigationState()
    @State private var attachmentRequest: AttachmentPickerRequest?
    @State private var activeAttachmentRequest: AttachmentPickerRequest?
    @State private var readingAttachment: AttachmentPickerRequest?
    @State private var preview: AttachmentPreview?
    @State private var attachmentError: String?
    @State private var metadataError = false
    @State private var deleteTarget: Note?
    @State private var showDeleteError = false

    var body: some View {
        NavigationStack(path: $navigation.path) {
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
                        NotesHome(notes: book.recentHomeNotes(), newNote: {
                            openEditor(EditRoute(note: nil))
                        }, checklist: {
                            openEditor(EditRoute(note: nil, initialText: "- [ ] "))
                        }, open: { navigate(.detail($0.id)) }, search: {
                            navigate(.search)
                        }, viewAll: {
                            navigate(.search)
                        }, delete: { deleteTarget = $0 },
                        folders: { goRoot("folders") }, folderCount: book.folders.count,
                        tagCount: book.tags.count, collectionCount: book.allCollections.count,
                        archiveCount: book.collectionNotes(id: "archived").count,
                        tags: { goRoot("tags") }, collections: { goRoot("tags") },
                        archive: { navigate(.collection("archived")) }, more: { goRoot("more") })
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
        .task {
            guard !started else { return }
            reloadNotebook()
            started = true
            if let store=state.mediaCheckpointStore {
                do { recoveredMediaCheckpoint=try store.read() }
                catch { draftRecoveryError="An interrupted media recovery copy could not be read. It has not been replaced." }
            }
        }
        .sheet(item: $route, onDismiss: finishEditorExit) { route in
            if let draft = route.draft {
                EditorHost(initial: draft, previousSavedDraft: route.previousSavedDraft,previousMediaCheckpoint:route.previousMediaCheckpoint,
                    folders: state.book?.folders ?? [], tags: state.book?.tags ?? [],
                    onReload: reloadNotebook,
                    onCommit: { edited in
                        let note = try await state.saveEditor(edited)
                        if edited.original == nil, let origin = edited.origin,
                           state.book?.collections.first(where: { $0.id == origin })?.requireAttachment == true,
                           edited.attachments.isEmpty {
                            pendingEditorExit = .openDetail(note.id)
                        }
                    },
                    onSaveDraft: { edited, expected in
                        guard let store = state.draftStore else { throw NotesError.unreadable }
                        try await Task.detached(priority:.userInitiated){try store.save(edited,expected:expected)}.value
                    },
                    onDiscardDraft: { expected in
                        guard let store = state.draftStore else { throw NotesError.unreadable }
                        try await Task.detached(priority:.userInitiated){try store.discard(expected:expected)}.value
                    },
                    onCheckpoint: { checkpoint,expected in
                        guard let store=state.mediaCheckpointStore else{throw NotesError.unreadable}
                        try store.save(checkpoint,expected:expected)
                    },
                    onClearCheckpoint: { expected in
                        guard let store=state.mediaCheckpointStore else{throw NotesError.unreadable}
                        try store.discard(expected:expected)
                    },
                    onClearCheckpointAsync: { expected in
                        guard let store=state.mediaCheckpointStore else{throw NotesError.unreadable}
                        try await Task.detached(priority:.userInitiated){try store.discard(expected:expected)}.value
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
            if let checkpoint=recoveredMediaCheckpoint {
                NotesDecisionCard(title:"Recover unsaved note",
                    message:"An external file, cover selection or document scan was interrupted. Your note, previously applied cover and staged files were preserved. The interrupted item must be selected again.",
                    confirm:"Resume",cancel:"Later",alternative:"Discard recovery copy",
                    alternativeAction:{
                        let requested=requestedEditor
                        do {
                            guard let store=state.mediaCheckpointStore else{throw NotesError.unreadable}
                            try store.discard(expected:checkpoint)
                            recoveredMediaCheckpoint=nil;requestedEditor=nil
                            if let requested {openEditor(requested)}
                        } catch {
                            recoveredMediaCheckpoint=nil;requestedEditor=nil
                            draftRecoveryError="The interrupted media recovery copy could not be discarded safely."
                        }
                    },
                    action:{
                        recoveredMediaCheckpoint=nil;requestedEditor=nil
                        let draft=checkpoint.draft
                        route=EditRoute(note:draft.original,folderId:draft.folderId,initialCollectionID:draft.origin,
                                        draft:draft,previousSavedDraft:checkpoint.previousSavedDraft,
                                        previousMediaCheckpoint:checkpoint)
                    },dismiss:{recoveredMediaCheckpoint=nil;requestedEditor=nil})
            } else if let editorCleanupNotice {
                NotesDecisionCard(title:"Saved with recovery copy",message:editorCleanupNotice,confirm:"OK",
                    action:{self.editorCleanupNotice=nil},dismiss:{self.editorCleanupNotice=nil})
            } else if let draft = recoveredDraft, let requested = requestedEditor {
                NotesDecisionCard(title: "Saved draft", message: "A private draft is waiting. Resume it, or discard it and open your requested editor.",
                    confirm: "Resume draft", cancel: "Cancel", alternative: "Discard draft and continue",
                    alternativeAction: {
                        do {
                            guard let store = state.draftStore else { throw NotesError.unreadable }
                            try store.discard(expected: draft)
                            recoveredDraft=nil; requestedEditor=nil; beginEditor(requested)
                        } catch { recoveredDraft=nil; requestedEditor=nil; draftRecoveryError="The saved draft could not be discarded safely." }
                    },
                    action: {
                        recoveredDraft=nil; requestedEditor=nil
                        route = EditRoute(note: draft.original, folderId: draft.folderId,
                                          initialCollectionID: draft.origin, draft: draft, previousSavedDraft: draft)
                    }, dismiss: { recoveredDraft=nil; requestedEditor=nil })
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
                NotesDecisionCard(title: "Delete this note?", message: "Only this local note and its attached copies will be removed.",
                    confirm: "Delete note", cancel: "Cancel", destructive: true,
                    action: {
                        do { try state.delete(id: note.id, expected: note) }
                        catch { showDeleteError = true }
                        deleteTarget = nil
                    }, dismiss: { deleteTarget = nil })
            } else if showDeleteError {
                NotesDecisionCard(title: "Couldn’t delete note", message: "The notebook changed or could not be written. No deletion was confirmed.",
                    confirm: "Reload notebook", cancel: "Close", action: { reloadNotebook(); showDeleteError=false },
                    dismiss: { showDeleteError=false })
            } else if metadataError {
                NotesDecisionCard(title: "Couldn’t update notebook", message: "Reload the notebook before trying again.",
                    confirm: "Reload notebook", cancel: "Close", action: { reloadNotebook(); metadataError=false },
                    dismiss: { metadataError=false })
            } else if let attachmentError {
                NotesDecisionCard(title: "Attachment unavailable", message: attachmentError,
                    confirm: "OK", action: { self.attachmentError=nil }, dismiss: { self.attachmentError=nil })
            } else if readingAttachment != nil {
                VStack {
                    ProgressView("Importing attachment…").padding(14)
                        .background(.regularMaterial, in: Capsule())
                        .accessibilityIdentifier("attachment-import-progress")
                    Spacer()
                }.padding(.top, 16).allowsHitTesting(false)
            }
        }
    }

    private func openEditor(_ request: EditRoute) {
        guard route==nil,recoveredDraft==nil,recoveredMediaCheckpoint==nil else{return}
        do {
            guard let mediaStore=state.mediaCheckpointStore,let store=state.draftStore,
                  let book=state.book,book.isReadable else{throw NotesError.unreadable}
            if let checkpoint=try mediaStore.read() {
                requestedEditor=request;recoveredMediaCheckpoint=checkpoint;return
            }
            if let saved=try store.read() {
                if let committed=book.notes.first(where: { $0.id == saved.id }), saved.matchesCommitted(committed) {
                    try store.discard(expected: saved)
                    beginEditor(request)
                } else {
                    requestedEditor=request; recoveredDraft=saved
                }
            } else { beginEditor(request) }
        } catch { requestedEditor=request;draftRecoveryError="The saved draft or interrupted-media recovery copy could not be read. It has not been replaced. You can open an editor without recovering it; saving a note will not replace the damaged copy." }
    }

    private func beginEditor(_ request: EditRoute) {
        do {
            guard let book=state.book else { throw NotesError.unreadable }
            var next=request
            next.draft=try book.makeEditorDraft(note: request.note, folderId: request.folderId,
                initialCollectionID: request.initialCollectionID, kind: request.initialText.isEmpty ? .note : .checklist)
            route=next
        } catch { draftRecoveryError="The requested note or collection is no longer available." }
    }

    private func finishEditorExit() {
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
    }

    private func reloadNotebook() {
        state.reload()
        if let book=state.book,book.isReadable {
            navigation.reconcile(notes: book.notes, folders: book.folders, tags: book.tags, collections: book.collections)
        }
    }

    private func navigate(_ page: ExpandedDestination) {
        let next = AppRoute.expanded(page)
        guard navigation.path.last != next else { return }
        // Each pushed Search owns its native query state, so an independently
        // opened Search cannot overwrite an earlier Search when returning.
        if case .detail(let id) = page {
            do { try state.mutate { try $0.markViewed(id: id) } }
            catch { metadataError = true; return }
        }
        navigation.push(next)
    }
    private func pop() {
        navigation.back()
    }
    private func goRoot(_ root: String) {
        guard let destination = NotesRootDestination(rawValue: root.lowercased()) else { return }
        navigation.select(destination)
    }

    private func folderPage(_ book: NotesBook, active: Binding<String?>, goHome: @escaping () -> Void, detailBackToCaller: Bool = false) -> some View {
        NotesFoldersView(folders: book.folders, notes: book.visible(""),
            goHome: goHome, goNotesRoot: {goRoot("notes")}, goFoldersRoot: {goRoot("folders")},
            detailBackToCaller: detailBackToCaller, open: { navigate(.detail($0.id)) },
            newNote: { openEditor(EditRoute(note: nil, folderId: $0)) },
            createFolder: { navigate(.createFolder) },
            tags: { goRoot("tags") }, more: { goRoot("more") }, active: active)
    }

    private func expandedPage(_ book: NotesBook, _ page: ExpandedDestination) -> some View {
        ExpandedNotesPage(book: book, destination: page, onBack: pop,
            onNavigate: navigate, onRoot: goRoot,
            onOpen: { openEditor(EditRoute(note: $0, folderId: $0.folderId)) },
            onNew: { folderID in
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
                try await state.mutateAsync { try $0.createFolder(name: name, color: color, icon: icon, description: description, cover: cover) }
            },
            onCreateTag: { name, color in try await state.mutateAsync { _ = try $0.createTag(name: name, color: color) } },
            onEditTag: { id, name, color in
                let expected=book.tags.first{$0.id==id}
                try await state.mutateAsync{current in
                    guard let expected,current.tags.first(where:{$0.id==id})==expected else{throw NotesError.changedOnDisk}
                    try current.editTag(id:id,name:name,color:color)
                }
            },
            onDeleteTag: { id in try state.mutate { try $0.deleteTag(id: id) } },
            onCreateCollection: { name, tags, all, attachment, description in
                try await state.mutateAsync { _ = try $0.createCollection(name: name, tagIDs: tags, matchAll: all, requireAttachment: attachment, description: description) }
            },
            onEditCollection: { id, name, tags, all, attachment, description in
                let expected=book.collections.first{$0.id==id}
                try await state.mutateAsync{current in
                    guard let expected,current.collections.first(where:{$0.id==id})==expected else{throw NotesError.changedOnDisk}
                    try current.updateCollection(id:id,name:name,tagIDs:tags,matchAll:all,requireAttachment:attachment,description:description)
                }
            },
            onSaveNoteTags:{id,tags in
                let expected=book.notes.first{$0.id==id}.map{Set($0.tags)}
                try await state.mutateAsync{current in
                    guard let expected,let note=current.notes.first(where:{$0.id==id}),Set(note.tags)==expected else{throw NotesError.changedOnDisk}
                    try current.setNoteMetadata(id:id,tags:tags)
                }
            },
            onDeleteCollection: { id in try state.mutate { try $0.deleteCollection(id: id) } },
            onToggleChecklist: { id, line in try state.mutate { try $0.toggleChecklist(id: id, line: line) } },
            onRemoveAttachment: { id, attachmentID in try state.mutate { try $0.removeAttachment(id: id, attachmentID: attachmentID) } },
            onDeleteNote: { id in
                guard let expected = book.notes.first(where: { $0.id == id }) else { throw NotesError.missingNote }
                try state.delete(id: id, expected: expected)
            },
            onMetadata: { id, pinned, favorite, archived, tags in
                try state.mutate { try $0.setNoteMetadata(id: id, pinned: pinned, favorite: favorite, archived: archived, tags: tags) }
            },
            onRememberSearch: { query in try state.mutate { try $0.rememberSearch(query) } },
            onClearSearch: { try state.mutate { try $0.clearRecentSearches() } },
            onPickAttachment: pickAttachment,
            onViewAttachment: previewAttachment,
            onOpenFolder: { navigation.push(.folder($0)) },
            onOpenFolderLibrary: { navigation.push(.folderLibrary) })
    }

    private func pickAttachment(_ noteID: UUID) {
        guard attachmentRequest == nil, activeAttachmentRequest == nil, route == nil, preview == nil else { return }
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
                    try state.mutate { try $0.addAttachment(id: request.noteID, name: picked.name, data: picked.data) }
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

    private func previewAttachment(_ attachment: NoteAttachment) {
        guard preview == nil, route == nil, attachmentRequest == nil else { return }
        guard state.book?.notes.contains(where: { $0.attachments.contains(attachment) }) == true else {
            attachmentError = "This attachment was removed."
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let safeName = attachment.name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
            guard !safeName.isEmpty, safeName != ".", safeName != "..",
                  !safeName.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                throw NotesError.invalidMetadata
            }
            let url = directory.appendingPathComponent(safeName)
            try attachment.data.write(to: url, options: [.atomic, .completeFileProtection])
            preview = AttachmentPreview(directory: directory, url: url)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            attachmentError = "This local attachment could not be previewed."
        }
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Notes unavailable").font(.headline)
            Text("The notes file couldn’t be opened. No notes were replaced.")
            Button("Retry loading notes") { reloadNotebook() }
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

struct NotesDecisionCard: View {
    let title: String
    let message: String
    let confirm: String
    var cancel: String? = nil
    var destructive = false
    var alternative: String? = nil
    var alternativeAction: (() -> Void)? = nil
    let action: () -> Void
    let dismiss: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let p = NotesEditorPalette(dark: scheme == .dark)
        ZStack {
            Color.black.opacity(0.43).ignoresSafeArea().onTapGesture(perform: dismiss).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.system(.title2, design: .serif)).foregroundStyle(p.ink).accessibilityAddTraits(.isHeader)
                Text(message).font(.body).foregroundStyle(p.secondary).fixedSize(horizontal: false, vertical: true)
                Button(action: action) {
                    Text(confirm).font(.body.weight(.semibold)).foregroundStyle(p.dark ? Color.black : Color.white).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).tint(destructive ? p.danger : p.accent)
                if let alternative, let alternativeAction {
                    Button(alternative, action: alternativeAction).font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(p.accent)
                }
                if let cancel {
                    Button(cancel, action: dismiss).frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(p.ink)
                }
            }
            .padding(22).frame(maxWidth: 420)
            .background(p.surface, in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(p.border, lineWidth: 0.7))
            .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
