import Foundation

/// A drawing is an ordinary, actual local Notes record with one editable
/// portable document attachment. No rendered preview or separate placeholder
/// is used as the source of truth. The stable drawing UUID locates its own
/// attachment; an unrelated note's writing and attachments are preserved.
enum DrawingNotesBridgeError: LocalizedError {
    case invalidDrawing, mismatchedAttachment, drawingTooLarge, destinationFolderUnavailable
    var errorDescription: String? {
        switch self {
        case .invalidDrawing: return "This drawing could not be read. Its existing contents were kept."
        case .mismatchedAttachment: return "This drawing no longer matches its saved note. Reopen it before saving."
        case .drawingTooLarge: return "This editable drawing is too large to save. Keep your drawing open and reduce imported image or layer size."
        case .destinationFolderUnavailable: return "The folder where this drawing was started no longer exists. Your artwork is still open and unchanged. Export a copy to keep it."
        }
    }
}

private let drawingNoteMaxBytes = 8 * 1024 * 1024
let drawingAttachmentExtension = "gdraw"

func isDrawingNoteAttachment(_ attachment: NoteAttachment) -> Bool {
    (attachment.name as NSString).pathExtension.lowercased() == drawingAttachmentExtension
}

private func safeDrawingAttachmentName(_ raw: String) -> String {
    let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))
    var title = raw.components(separatedBy: invalid).joined(separator: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if title.isEmpty { title = "Untitled Drawing" }
    while title.utf16.count > 110 && !title.isEmpty { title.removeLast() }
    return title + "." + drawingAttachmentExtension
}

func decodeDrawingNoteAttachment(_ attachment: NoteAttachment) throws -> DrawingDocument? {
    guard isDrawingNoteAttachment(attachment) else { return nil }
    guard !attachment.data.isEmpty, attachment.data.count <= drawingNoteMaxBytes else {
        throw DrawingNotesBridgeError.drawingTooLarge
    }
    let document = try DrawingDocumentCodec.decode(attachment.data)
    guard document.isValid, document.id == attachment.id,
          UUID(uuidString: document.id) != nil else {
        throw DrawingNotesBridgeError.mismatchedAttachment
    }
    return document
}

func makeDrawingNoteDraft(document: DrawingDocument, original: Note?, newFolderID:String?=nil) throws -> EditorDraft {
    guard document.isValid, let id = UUID(uuidString: document.id) else {
        throw DrawingNotesBridgeError.invalidDrawing
    }
    let data = try DrawingDocumentCodec.encode(document)
    guard !data.isEmpty, data.count <= drawingNoteMaxBytes else {
        throw DrawingNotesBridgeError.drawingTooLarge
    }
    var priorDrawingTitle:String?
    if let original {
        // Opening a different attachment may never update this note by
        // coincidence. The real source attachment must still belong to it.
        guard let existing = original.attachments.first(where: {$0.id == document.id}),
              isDrawingNoteAttachment(existing),
              let prior=try decodeDrawingNoteAttachment(existing),prior.id == document.id else {
            throw DrawingNotesBridgeError.mismatchedAttachment
        }
        priorDrawingTitle=prior.title.trimmingCharacters(in:.whitespacesAndNewlines)
        if priorDrawingTitle?.isEmpty==true {priorDrawingTitle="Untitled Drawing"}
    }
    // A context folder belongs exclusively to a new drawing. In particular
    // do not refile an existing unfiled drawing using a caller's folder.
    let folderID=original==nil ? newFolderID:original?.folderId
    var draft = EditorDraft(note: original, folderId: folderID, kind: original?.kind ?? .note, id: id)
    let title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
    let drawingTitle=title.isEmpty ? "Untitled Drawing" : title
    // Preserve a separately edited surrounding Note title; an untouched
    // standalone drawing note mirrors the canvas rename.
    if let original, original.title != priorDrawingTitle {draft.title=original.title}
    else {draft.title=drawingTitle}
    if let original {
        // EditorDraft normally promotes old prose on editor entry. This
        // separate attachment edit must not alter the original storage syntax,
        // rich runs, checklist, appearance, folder, tags, or other files.
        draft.body = original.body
        draft.richVersion = original.richVersion
        draft.richRuns = original.richRuns
        draft.legacyTextSource = original.legacyTextSource
        draft.typingStyles = [:]
    }
    if let index = draft.attachments.firstIndex(where: {$0.id == document.id}) {
        let old=draft.attachments[index]
        draft.attachments[index]=NoteAttachment(id:document.id,name:safeDrawingAttachmentName(drawingTitle),data:data,
                                                addedAt:old.addedAt,sourceKind:old.sourceKind)
    } else {
        draft.attachments.append(NoteAttachment(id:document.id,name:safeDrawingAttachmentName(drawingTitle),data:data,
                                               addedAt:Date(),sourceKind:.drawing))
    }
    return draft
}

/// Production callers must run this inside their serialized reload/CAS write.
/// A removed destination never silently becomes an unfiled new drawing.
extension NotesBook{
    @discardableResult
    mutating func saveDrawingEditorDraft(_ draft:EditorDraft,now:Date=Date())throws->Note{
        guard isReadable else{throw NotesError.unreadable}
        if draft.original==nil,let folderID=draft.folderId,!folders.contains(where:{$0.id==folderID}){
            throw DrawingNotesBridgeError.destinationFolderUnavailable
        }
        return try saveEditorDraft(draft,now:now)
    }
}
