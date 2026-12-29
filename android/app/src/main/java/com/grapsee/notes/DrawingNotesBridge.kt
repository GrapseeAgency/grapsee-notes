package com.grapsee.notes

import java.nio.charset.StandardCharsets
import java.util.UUID

internal const val drawingAttachmentMime = "application/vnd.grapsee.drawing+json"
internal const val drawingAttachmentExtension = "gdraw"
internal const val drawingAttachmentMaxBytes = 8 * 1024 * 1024
internal const val missingDrawingOriginFolderMessage="The folder this drawing was created in no longer exists. Your canvas is kept open. Export the editable drawing before closing."
internal fun drawingOriginFolderAvailable(initialFolderId:String?,folders:List<NoteFolder>):Boolean=
    initialFolderId==null||folders.any{it.id==initialFolderId}

internal fun isDrawingNoteAttachment(attachment: NoteAttachment): Boolean =
    attachment.mime == drawingAttachmentMime && attachment.name.endsWith(".$drawingAttachmentExtension", ignoreCase = true)

internal fun drawingAttachmentName(title: String): String {
    var clean = title.map { when { it.isISOControl() || it in "/\\:" -> ' '; else -> it } }.joinToString("").trim()
    if (clean.isEmpty()) clean = "Untitled Drawing"
    while (clean.length > 110) {
        val end = clean.offsetByCodePoints(clean.length, -1)
        clean = clean.substring(0, end)
    }
    return "$clean.$drawingAttachmentExtension"
}

internal fun drawingDocumentBytes(document: DrawingDocument): ByteArray {
    require(document.isValid()) { "Drawing is not valid." }
    require(UUID.fromString(document.id).toString() == document.id) { "Drawing identity is not valid." }
    val bytes=DrawingDocumentCodec.encode(document).toByteArray(StandardCharsets.UTF_8)
    require(bytes.isNotEmpty() && bytes.size <= drawingAttachmentMaxBytes) { "Drawing exceeds the editable attachment limit." }
    return bytes
}

internal fun decodeDrawingNoteAttachment(attachment: NoteAttachment, bytes: ByteArray): DrawingDocument? {
    if (!isDrawingNoteAttachment(attachment)) return null
    require(bytes.isNotEmpty() && bytes.size <= drawingAttachmentMaxBytes && bytes.size.toLong() == attachment.size)
    val document=DrawingDocumentCodec.decode(StandardCharsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString())
    require(document.isValid() && document.id == attachment.id && UUID.fromString(document.id).toString() == document.id) {
        "Saved drawing does not match its attachment."
    }
    return document
}

/** Real editable engine creation is part of the saved drawing IO worker, not
 * the UI presentation branch. Both decode and constructor keep full validation. */
internal fun decodeDrawingNoteEngine(attachment:NoteAttachment,bytes:ByteArray):DrawingEngine?=
    decodeDrawingNoteAttachment(attachment,bytes)?.let(::DrawingEngine)

/** One ordinary actual note and one portable editable document attachment.
 * Updating a drawing never reconstructs or discards an existing note's writing,
 * rich formatting, tags, folder, covers, or unrelated attachments. */
internal fun makeDrawingNoteDraft(document: DrawingDocument, source: NoteAttachment, original: Note?,
    originalDrawingTitle:String?=null,initialFolderId:String?=null): Draft {
    require(document.isValid() && source.id == document.id && isDrawingNoteAttachment(source))
    require(source.uri.startsWith("content://") && source.size in 1L..drawingAttachmentMaxBytes.toLong())
    if (original != null) require(original.attachments.any { it.id == document.id && isDrawingNoteAttachment(it) }) {
        "The saved drawing no longer belongs to this note."
    }
    val drawingTitle=document.title.trim().ifBlank { "Untitled Drawing" }
    // A standalone drawing note follows its canvas title. If the user
    // separately renamed that Note, rendering or renaming its attachment
    // may not overwrite the independently edited title.
    val priorTitle=originalDrawingTitle?.trim()?.ifBlank{"Untitled Drawing"}
    val title=if(original==null||original.title==priorTitle)drawingTitle else original.title
    val attachments=original?.attachments.orEmpty().toMutableList()
    val index=attachments.indexOfFirst { it.id == document.id }
    if(index>=0){
        val existing=attachments[index]
        attachments[index]=source.copy(addedAt=existing.addedAt,sourceKind=existing.sourceKind)
    }else attachments.add(source)
    // An existing drawing always keeps its real persisted location, including
    // Unfiled; only a genuinely new drawing owns its captured creation folder.
    val location=if(original==null)initialFolderId else original.folderId
    return Draft(original,title,original?.body.orEmpty(),location,attachments=attachments,
        draftId=if(original==null)document.id else UUID.randomUUID().toString())
}
