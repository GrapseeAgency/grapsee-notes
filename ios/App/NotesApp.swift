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
    func save(id: UUID?, title: String, body: String, folderId: String?, initialCollectionID: String? = nil, expected: Note? = nil) throws -> Note {
        guard var current = book, current.isReadable else { throw NotesError.unreadable }
        defer { book = current }
        return try current.save(id: id, title: title, body: body, folderId: folderId, assignFolder: true, initialCollectionID: initialCollectionID, expectedNote: expected)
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

private struct EditRoute: Identifiable {
    let id = UUID()
    let note: Note?
    var folderId: String? = nil
    var initialCollectionID: String? = nil
    var initialText: String = ""
}

@MainActor
private struct NotesList: View {
    @StateObject private var state = NotesState()
    @State private var route: EditRoute?
    @State private var started = false
    @State private var navigation = NotesNavigationState()
    @State private var searchQuery = ""
    @State private var attachmentTarget: UUID?
    @State private var importingAttachment = false
    @State private var previewURL: URL?
    @State private var previewDirectory: URL?
    @State private var attachmentError = false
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
                        NotesHome(notes: book.visible(""), newNote: {
                            route = EditRoute(note: nil)
                        }, checklist: {
                            route = EditRoute(note: nil, initialText: "- [ ] ")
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
            NoteEditor(note: route.note, folders: state.book?.folders ?? [], folderId: route.folderId, initialText: route.initialText,
                reload: state.reload, save: { id, title, body, folderID in
                let note = try state.save(id: id, title: title, body: body, folderId: folderID, initialCollectionID: route.initialCollectionID,
                                          expected: id == nil ? nil : route.note)
                if id == nil, let origin = route.initialCollectionID,
                   state.book?.collections.first(where: { $0.id == origin })?.requireAttachment == true {
                    navigate(.detail(note.id))
                }
            }, delete: { id in
                try state.delete(id: id, expected: route.note)
                if navigation.path.last == .expanded(.detail(id)) { pop() }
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
        .overlay {
            if let note = deleteTarget {
                NotesDecisionCard(title: "Delete this note?", message: "Only this local note and its attached copies will be removed.",
                    confirm: "Delete note", cancel: "Cancel", destructive: true,
                    action: {
                        do { try state.delete(id: note.id, expected: note) }
                        catch { showDeleteError = true }
                        deleteTarget = nil
                    }, dismiss: { deleteTarget = nil })
            } else if showDeleteError {
                NotesDecisionCard(title: "Couldn’t delete note", message: "The notebook changed or could not be written. No deletion was confirmed.",
                    confirm: "Reload notebook", cancel: "Close", action: { state.reload(); showDeleteError=false },
                    dismiss: { showDeleteError=false })
            } else if metadataError {
                NotesDecisionCard(title: "Couldn’t update notebook", message: "Reload the notebook before trying again.",
                    confirm: "Reload notebook", cancel: "Close", action: { state.reload(); metadataError=false },
                    dismiss: { metadataError=false })
            } else if attachmentError {
                NotesDecisionCard(title: "Attachment unavailable", message: "Choose a readable file up to 10 MB.",
                    confirm: "OK", action: { attachmentError=false }, dismiss: { attachmentError=false })
            }
        }
    }

    private func navigate(_ page: ExpandedDestination) {
        let next = AppRoute.expanded(page)
        guard navigation.path.last != next else { return }
        // New Search from Home or any other surface starts blank. Back to the
        // existing Search route retains the same typed query and results.
        if page == .search {searchQuery=""}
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
            newNote: { route = EditRoute(note: nil, folderId: $0) },
            createFolder: { navigate(.createFolder) },
            tags: { goRoot("tags") }, more: { goRoot("more") }, active: active)
    }

    private func expandedPage(_ book: NotesBook, _ page: ExpandedDestination) -> some View {
        ExpandedNotesPage(book: book, destination: page, query: $searchQuery, onBack: pop,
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
            onNewFavoriteContext: { origin in
                guard page == .favorites, origin == "pinned" || origin == "favorites" else { return }
                route = EditRoute(note: nil, initialCollectionID: origin)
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
            onOpenFolder: { navigation.push(.folder($0)) })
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

private struct NotesEditorPalette {
    let dark: Bool
    var background: Color { dark ? Color(red: 0.05, green: 0.09, blue: 0.14) : Color(red: 0.97, green: 0.94, blue: 0.89) }
    var surface: Color { dark ? Color(red: 0.09, green: 0.14, blue: 0.20) : Color(red: 1, green: 0.98, blue: 0.95) }
    var ink: Color { dark ? Color(red: 0.96, green: 0.91, blue: 0.82) : Color(red: 0.18, green: 0.17, blue: 0.12) }
    var secondary: Color { dark ? Color(red: 0.76, green: 0.74, blue: 0.70) : Color(red: 0.37, green: 0.34, blue: 0.27) }
    var accent: Color { dark ? Color(red: 0.93, green: 0.76, blue: 0.48) : Color(red: 0.29, green: 0.34, blue: 0.13) }
    var border: Color { dark ? Color(red: 0.46, green: 0.37, blue: 0.25) : Color(red: 0.75, green: 0.64, blue: 0.45) }
    var danger: Color { dark ? Color(red: 1, green: 0.62, blue: 0.58) : Color(red: 0.63, green: 0.15, blue: 0.13) }
}

private struct NotesDecisionCard: View {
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

@MainActor
private struct NoteEditor: View {
    private enum Confirmation: Equatable { case discard, delete, error }
    let note: Note?
    let folders: [NoteFolder]
    let initialFolderId: String?
    let initialBody: String
    let reload: () -> Void
    let save: (UUID?, String, String, String?) throws -> Void
    let delete: (UUID) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focus: Field?
    private enum Field: Hashable { case title, body }
    @State private var title: String
    @State private var text: String
    @State private var folderId: String?
    @State private var confirmation: Confirmation?

    init(note: Note?, folders: [NoteFolder], folderId: String?, initialText: String = "", reload: @escaping () -> Void,
         save: @escaping (UUID?, String, String, String?) throws -> Void,
         delete: @escaping (UUID) throws -> Void) {
        self.note = note; self.folders = folders; self.initialFolderId = folderId
        self.initialBody = note?.body ?? initialText; self.reload = reload
        self.save = save; self.delete = delete
        _folderId = State(initialValue: folderId)
        _title = State(initialValue: note?.title ?? "")
        _text = State(initialValue: note?.body ?? initialText)
    }

    private var changed: Bool { title != (note?.title ?? "") || text != initialBody || folderId != initialFolderId }
    private var valid: Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let emptyChecklistDraft = note == nil && initialBody == "- [ ] " && body == "- [ ]"
        return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!body.isEmpty && !emptyChecklistDraft)
    }
    private var p: NotesEditorPalette { NotesEditorPalette(dark: scheme == .dark) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(note == nil ? (initialBody == "- [ ] " ? "New checklist" : "New note") : "Edit note")
                        .font(.system(.largeTitle, design: .serif)).foregroundStyle(p.ink).accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Title").font(.subheadline.weight(.semibold)).foregroundStyle(p.secondary)
                        TextField("Note title", text: $title)
                            .font(.title3).foregroundStyle(p.ink).focused($focus, equals: .title)
                            .accessibilityLabel("Note title").accessibilityIdentifier("note-title")
                            .padding(14).background(p.surface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(p.border.opacity(0.7), lineWidth: 0.7))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Body").font(.subheadline.weight(.semibold)).foregroundStyle(p.secondary)
                        TextEditor(text: $text).font(.body).foregroundStyle(p.ink)
                            .scrollContentBackground(.hidden).frame(minHeight: 200)
                            .focused($focus, equals: .body).accessibilityLabel("Note body").accessibilityIdentifier("note-body")
                            .padding(8).background(p.surface, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(p.border.opacity(0.7), lineWidth: 0.7))
                        Button {
                            if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
                            text += "- [ ] "; focus = .body
                        } label: {
                            Label("Add checklist item", systemImage: "checkmark.square").font(.subheadline.weight(.medium))
                        }.foregroundStyle(p.accent).frame(minHeight: 44).accessibilityIdentifier("editor-add-checklist")
                    }
                    HStack {
                        Label("Folder", systemImage: "folder").foregroundStyle(p.ink)
                        Spacer()
                        Picker("Folder", selection: $folderId) {
                            Text("Unfiled").tag(String?.none)
                            ForEach(folders) { folder in Text(folder.name).tag(Optional(folder.id)) }
                        }.pickerStyle(.menu).tint(p.accent).accessibilityIdentifier("editor-folder")
                    }.padding(12).background(p.surface, in: RoundedRectangle(cornerRadius: 14))
                    if note != nil {
                        Button(role: .destructive) { focus=nil; confirmation = .delete } label: {
                            Label("Delete note", systemImage: "trash").foregroundStyle(p.danger)
                        }.frame(minHeight: 44)
                    }
                }.padding(22)
            }
            .background(p.background.ignoresSafeArea())
            .navigationTitle("Grapsee Notes").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(p.background, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        focus=nil
                        if changed { confirmation = .discard } else { dismiss() }
                    }.foregroundStyle(p.secondary).accessibilityIdentifier("editor-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { focus=nil; finish { try save(note?.id, title, text, folderId) } }
                        .foregroundStyle(p.accent).disabled(!valid || !changed).accessibilityIdentifier("editor-save")
                }
            }
            .accessibilityHidden(confirmation != nil)
            .overlay {
                switch confirmation {
                case .discard:
                    NotesDecisionCard(title: "Discard changes?", message: "Your unsaved changes will be lost.", confirm: "Discard changes", cancel: "Keep editing", destructive: true,
                        action: { dismiss() }, dismiss: { confirmation=nil })
                case .delete:
                    NotesDecisionCard(title: "Delete this note?", message: "The note and its app-private attachment copies will be permanently removed.", confirm: "Delete note", cancel: "Keep editing", destructive: true,
                        action: { if let note { finish { try delete(note.id) } } }, dismiss: { confirmation=nil })
                case .error:
                    NotesDecisionCard(title: "Couldn’t update notes", message: "Your draft is still here. Reload before retrying. If the original changed, save the text as a separate note rather than replacing it.", confirm: "Reload notebook", cancel: "Keep editing",
                        alternative: note != nil && valid ? "Save text as new note" : nil,
                        alternativeAction: { reload(); finish { try save(nil, title, text, folderId) } },
                        action: { reload(); confirmation=nil }, dismiss: { confirmation=nil })
                case nil: EmptyView()
                }
            }
        }
        .interactiveDismissDisabled(changed || confirmation != nil)
    }

    private func finish(_ action: () throws -> Void) {
        do { try action(); confirmation=nil; dismiss() }
        catch { confirmation = .error }
    }
}
