import Foundation
import SwiftUI
import UniformTypeIdentifiers
import QuickLook

@main
struct GrapseeNotesApp: App {
    var body: some Scene {
        WindowGroup { NotesList() }
    }
}

@MainActor
private final class NotesState: ObservableObject {
    @Published private(set) var book: NotesBook?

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
    func save(id: UUID?, title: String, body: String, folderId: String?, initialCollectionID: String? = nil) throws -> Note {
        guard var current = book else { throw NotesError.unreadable }
        defer { book = current }
        return try current.save(id: id, title: title, body: body, folderId: folderId, assignFolder: true, initialCollectionID: initialCollectionID)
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

    func delete(id: UUID) throws {
        guard var current = book else { throw NotesError.unreadable }
        defer { book = current }
        try current.delete(id: id)
    }
}

enum ExpandedDestination: Hashable {
    case createFolder, search, tags, collection(String), favorites, detail(UUID)
}

private enum AppRoute: Hashable {
    case expanded(ExpandedDestination)
    case folder(String)
}

private struct EditRoute: Identifiable {
    let id = UUID()
    let note: Note?
    var folderId: String? = nil
    var initialCollectionID: String? = nil
}

@MainActor
private struct NotesList: View {
    @StateObject private var state = NotesState()
    @State private var route: EditRoute?
    @State private var started = false
    @State private var showFolders = false
    @State private var activeFolder: String?
    @State private var path: [AppRoute] = []
    @State private var attachmentTarget: UUID?
    @State private var importingAttachment = false
    @State private var previewURL: URL?
    @State private var previewDirectory: URL?
    @State private var attachmentError = false
    @State private var metadataError = false
    @State private var deleteTarget: Note?
    @State private var showDeleteError = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !started {
                    ProgressView("Loading notes")
                } else if let book = state.book, book.isReadable {
                    if showFolders {
                        folderPage(book, active: $activeFolder, goHome: { showFolders = false })
                    } else {
                        NotesHome(notes: book.visible(""), newNote: {
                            route = EditRoute(note: nil)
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
                            folderPage(book, active: binding, goHome: pop)
                        }.navigationBarHidden(true)
                    }
                } else { unavailable }
            }
        }
        .task {
            guard !started else { return }
            state.reload()
            started = true
        }
        .sheet(item: $route) { route in
            NoteEditor(note: route.note, folders: state.book?.folders ?? [], folderId: route.folderId, save: { id, title, body, folderID in
                let note = try state.save(id: id, title: title, body: body, folderId: folderID, initialCollectionID: route.initialCollectionID)
                if id == nil, let origin = route.initialCollectionID,
                   state.book?.collections.first(where: { $0.id == origin })?.requireAttachment == true {
                    navigate(.detail(note.id))
                }
            }, delete: { id in
                try state.delete(id: id)
                if path.last == .expanded(.detail(id)) { pop() }
            })
        }
        .fileImporter(isPresented: $importingAttachment, allowedContentTypes: [.data], allowsMultipleSelection: false, onCompletion: importAttachment)
        .quickLookPreview($previewURL)
        .onChange(of: previewURL) { value in
            if value == nil, let directory = previewDirectory {
                try? FileManager.default.removeItem(at: directory)
                previewDirectory = nil
            }
        }
        .alert("Couldn’t update notebook", isPresented: $metadataError) {
            Button("OK", role: .cancel) {}
        } message: { Text("Reload the notebook and try again. No change was confirmed.") }
        .alert("Attachment unavailable", isPresented: $attachmentError) {
            Button("OK", role: .cancel) {}
        } message: { Text("Choose a readable file up to 10 MB.") }
        .confirmationDialog("Delete this note?", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        ), titleVisibility: .visible, presenting: deleteTarget) { note in
            Button("Delete note", role: .destructive) {
                do { try state.delete(id: note.id) }
                catch { showDeleteError = true }
                deleteTarget = nil
            }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        }
        .alert("Couldn’t delete note", isPresented: $showDeleteError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Reload the notebook before trying again. No deletion has been confirmed.")
        }
    }

    private func navigate(_ page: ExpandedDestination) {
        let next = AppRoute.expanded(page)
        guard path.last != next else { return }
        if case .detail(let id) = page {
            do { try state.mutate { try $0.markViewed(id: id) } }
            catch { metadataError = true; return }
        }
        path.append(next)
    }
    private func pop() {
        if !path.isEmpty { path.removeLast() }
    }
    private func goRoot(_ root: String) {
        path.removeAll()
        activeFolder = nil
        showFolders = root.lowercased() == "folders"
        switch root.lowercased() {
        case "tags": navigate(.tags)
        case "more": navigate(.favorites)
        default: break
        }
    }

    private func folderPage(_ book: NotesBook, active: Binding<String?>, goHome: @escaping () -> Void) -> some View {
        NotesFoldersView(folders: book.folders, notes: book.visible(""),
            goHome: goHome, open: { navigate(.detail($0.id)) },
            newNote: { route = EditRoute(note: nil, folderId: $0) },
            createFolder: { navigate(.createFolder) },
            tags: { goRoot("tags") }, more: { goRoot("more") }, active: active)
    }

    private func expandedPage(_ book: NotesBook, _ page: ExpandedDestination) -> some View {
        ExpandedNotesPage(book: book, destination: page, onBack: pop,
            onNavigate: navigate, onRoot: goRoot,
            onOpen: { route = EditRoute(note: $0, folderId: $0.folderId) },
            onNew: { folderID in
                let origin: String?
                switch page {
                case .collection(let id): origin = id
                case .favorites: origin = "favorites"
                default: origin = nil
                }
                route = EditRoute(note: nil, folderId: folderID, initialCollectionID: origin)
            },
            onCreateFolder: { name, color, icon, description, cover in
                try state.mutate { try $0.createFolder(name: name, color: color, icon: icon, description: description, cover: cover) }
            },
            onCreateTag: { name, color in try state.mutate { _ = try $0.createTag(name: name, color: color) } },
            onEditTag: { id, name, color in try state.mutate { try $0.editTag(id: id, name: name, color: color) } },
            onDeleteTag: { id in try state.mutate { try $0.deleteTag(id: id) } },
            onCreateCollection: { name, tags, all, attachment, description in
                try state.mutate { _ = try $0.createCollection(name: name, tagIDs: tags, matchAll: all, requireAttachment: attachment, description: description) }
            },
            onEditCollection: { id, name, tags, all, attachment, description in
                try state.mutate { try $0.updateCollection(id: id, name: name, tagIDs: tags, matchAll: all, requireAttachment: attachment, description: description) }
            },
            onDeleteCollection: { id in try state.mutate { try $0.deleteCollection(id: id) } },
            onToggleChecklist: { id, line in try state.mutate { try $0.toggleChecklist(id: id, line: line) } },
            onRemoveAttachment: { id, attachmentID in try state.mutate { try $0.removeAttachment(id: id, attachmentID: attachmentID) } },
            onMetadata: { id, pinned, favorite, archived, tags in
                try state.mutate { try $0.setNoteMetadata(id: id, pinned: pinned, favorite: favorite, archived: archived, tags: tags) }
            },
            onRememberSearch: { query in try state.mutate { try $0.rememberSearch(query) } },
            onClearSearch: { try state.mutate { try $0.clearRecentSearches() } },
            onPickAttachment: { attachmentTarget = $0; importingAttachment = true },
            onViewAttachment: previewAttachment,
            onOpenFolder: { path.append(.folder($0)) })
    }

    private func importAttachment(_ selection: Result<[URL], Error>) {
        defer { attachmentTarget = nil }
        guard let target = attachmentTarget else { return }
        do {
            guard let url = try selection.get().first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let resource = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            let bound = 10 * 1024 * 1024
            guard resource.isRegularFile == true, let size = resource.fileSize, size > 0, size <= bound else {
                throw NotesError.invalidMetadata
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var bytes = Data()
            while bytes.count <= bound {
                let remaining = min(64 * 1024, bound + 1 - bytes.count)
                guard let chunk = try handle.read(upToCount: remaining), !chunk.isEmpty else { break }
                bytes.append(chunk)
            }
            guard !bytes.isEmpty, bytes.count <= bound, bytes.count == size else { throw NotesError.invalidMetadata }
            try state.mutate { try $0.addAttachment(id: target, name: url.lastPathComponent, data: bytes) }
        } catch let error as CocoaError where error.code == .userCancelled { }
        catch { attachmentError = true }
    }

    private func previewAttachment(_ attachment: NoteAttachment) {
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            previewDirectory = directory
            let safeName = attachment.name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
            guard !safeName.isEmpty, safeName != ".", safeName != ".." else { throw NotesError.invalidMetadata }
            let url = directory.appendingPathComponent(safeName)
            try attachment.data.write(to: url, options: [.atomic, .completeFileProtection])
            previewURL = url
        } catch {
            if let directory = previewDirectory { try? FileManager.default.removeItem(at: directory) }
            previewDirectory = nil
            attachmentError = true
        }
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Notes unavailable").font(.headline)
            Text("The notes file couldn’t be opened. No notes were replaced.")
            Button("Retry loading notes") { state.reload() }
        }
        .padding()
    }

}

private struct StackedFolderPage<Content: View>: View {
    @State private var active: String?
    let content: (Binding<String?>) -> Content
    init(folderID: String, content: @escaping (Binding<String?>) -> Content) {
        _active = State(initialValue: folderID)
        self.content = content
    }
    var body: some View { content($active) }
}

@MainActor
private struct NoteEditor: View {
    private enum Confirmation: Equatable {
        case discard
        case delete
    }

    let note: Note?
    let folders: [NoteFolder]
    let initialFolderId: String?
    let save: (UUID?, String, String, String?) throws -> Void
    let delete: (UUID) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var text: String
    @State private var folderId: String?
    @State private var confirmation: Confirmation?
    @State private var showError = false

    init(note: Note?, folders: [NoteFolder], folderId: String?, save: @escaping (UUID?, String, String, String?) throws -> Void,
         delete: @escaping (UUID) throws -> Void) {
        self.note = note
        self.folders = folders
        self.initialFolderId = folderId
        _folderId = State(initialValue: folderId)
        self.save = save
        self.delete = delete
        _title = State(initialValue: note?.title ?? "")
        _text = State(initialValue: note?.body ?? "")
    }

    private var changed: Bool { title != (note?.title ?? "") || text != (note?.body ?? "") || folderId != initialFolderId }
    private var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Note title", text: $title)
                        .accessibilityLabel("Note title")
                        .accessibilityIdentifier("note-title")
                }
                Section("Body") {
                    TextEditor(text: $text)
                        .frame(minHeight: 160)
                        .accessibilityLabel("Note body")
                        .accessibilityIdentifier("note-body")
                }
                Section("Folder") {
                    Picker("Folder", selection: $folderId) {
                        Text("Unfiled").tag(String?.none)
                        ForEach(folders) { folder in Text(folder.name).tag(Optional(folder.id)) }
                    }
                }
                if note != nil {
                    Section {
                        Button("Delete note", role: .destructive) { confirmation = .delete }
                    }
                }
            }
            .navigationTitle(note == nil ? "New note" : "Edit note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if changed { confirmation = .discard } else { dismiss() }
                    }
                    .accessibilityIdentifier("editor-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        finish { try save(note?.id, title, text, folderId) }
                    }
                    .disabled(!valid || !changed)
                    .accessibilityIdentifier("editor-save")
                }
            }
            .confirmationDialog(
                confirmation == .delete ? "Delete this note?" : "Discard changes?",
                isPresented: Binding(get: { confirmation != nil },
                                     set: { if !$0 { confirmation = nil } }),
                titleVisibility: .visible, presenting: confirmation
            ) { choice in
                if choice == .delete, let note {
                    Button("Delete note", role: .destructive) {
                        finish { try delete(note.id) }
                    }
                } else {
                    Button("Discard changes", role: .destructive) { dismiss() }
                }
                Button("Keep editing", role: .cancel) {}
            }
            .alert("Couldn’t update notes", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your draft is still here. Copy any changes you want to keep before closing this editor and retrying.")
            }
        }
        .interactiveDismissDisabled(changed)
    }

    private func finish(_ action: () throws -> Void) {
        do {
            try action()
            dismiss()
        } catch {
            showError = true
        }
    }
}
