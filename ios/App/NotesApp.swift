import Foundation
import SwiftUI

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

    func save(id: UUID?, title: String, body: String, folderId: String?) throws {
        guard var current = book else { throw NotesError.unreadable }
        defer { book = current }
        try current.save(id: id, title: title, body: body, folderId: folderId, assignFolder: true)
    }

    func createFolder(name: String) throws {
        guard var current = book else { throw NotesError.unreadable }
        defer { book = current }
        try current.createFolder(name: name)
    }

    func delete(id: UUID) throws {
        guard var current = book else { throw NotesError.unreadable }
        defer { book = current }
        try current.delete(id: id)
    }
}

private struct EditRoute: Identifiable {
    let id = UUID()
    let note: Note?
    var folderId: String? = nil
}

@MainActor
private struct NotesList: View {
    @StateObject private var state = NotesState()
    @State private var query = ""
    @State private var route: EditRoute?
    @State private var started = false
    @State private var showAll = false
    @State private var showFolders = false
    @State private var deleteTarget: Note?
    @State private var showDeleteError = false

    var body: some View {
        NavigationStack {
            Group {
                if !started {
                    ProgressView("Loading notes")
                } else if let book = state.book, book.isReadable {
                    if showFolders {
                        NotesFoldersView(folders: book.folders, notes: book.notes,
                            goHome: { showFolders = false },
                            open: { note in route = EditRoute(note: note, folderId: note.folderId) },
                            newNote: { folder in route = EditRoute(note: nil, folderId: folder) },
                            createFolder: state.createFolder)
                    } else {
                    NotesHome(notes: book.visible(""), newNote: {
                        route = EditRoute(note: nil)
                    }, open: { note in
                        route = EditRoute(note: note, folderId: note.folderId)
                    }, search: {
                        showAll = true
                    }, viewAll: {
                        query = ""
                        showAll = true
                    }, delete: { note in
                        deleteTarget = note
                    }, folders: { showFolders = true }, folderCount: book.folders.count)
                    }
                } else {
                    unavailable
                }
            }
            .navigationBarHidden(true)
            .navigationDestination(isPresented: $showAll) {
                allNotes
                    .navigationTitle("All Notes")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarHidden(false)
                    .toolbar {
                        if state.book?.isReadable == true {
                            ToolbarItem(placement: .primaryAction) {
                                Button { route = EditRoute(note: nil) } label: {
                                    Label("New note", systemImage: "square.and.pencil")
                                }
                                .accessibilityIdentifier("list-new-note")
                            }
                        }
                    }
            }
        }
        .task {
            guard !started else { return }
            state.reload()
            started = true
        }
        .sheet(item: $route) { route in
            NoteEditor(note: route.note, folders: state.book?.folders ?? [], folderId: route.folderId, save: state.save, delete: state.delete)
        }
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

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Notes unavailable").font(.headline)
            Text("The notes file couldn’t be opened. No notes were replaced.")
            Button("Retry loading notes") { state.reload() }
        }
        .padding()
    }

    private var allNotes: some View {
        Group {
            if let book = state.book, book.isReadable {
                let visible = book.visible(query)
                List {
                    if visible.isEmpty {
                        Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             ? "No notes yet." : "No matching notes.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visible) { note in
                        Button {
                            route = EditRoute(note: note, folderId: note.folderId)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(note.displayTitle).font(.headline)
                                if !note.body.isEmpty {
                                    Text(note.body).lineLimit(2).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("list-note-" + note.id.uuidString)
                    }
                }
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search notes")
            } else {
                unavailable
            }
        }
    }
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
