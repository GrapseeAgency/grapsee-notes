package com.grapsee.notes

import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.nio.file.Path
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.file.StandardOpenOption.WRITE
import java.text.Normalizer
import java.util.Locale
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

data class Note(val id: String, val title: String, val body: String, val updated: Long, val folderId: String? = null) {
    val displayTitle get() = title.trim().ifEmpty { "Untitled note" }
}

data class NoteFolder(val id: String, val name: String, val art: Int)
data class NotebookSnapshot(val notes: List<Note>, val folders: List<NoteFolder>)
val starterFolders = listOf("Personal", "Work", "Study", "Projects", "Ideas", "Reading")
    .mapIndexed { index, name -> NoteFolder(name.lowercase(Locale.ROOT), name, index) }

fun searchNotes(notes: List<Note>, query: String): List<Note> {
    fun key(s: String) = Normalizer.normalize(s, Normalizer.Form.NFC).lowercase(Locale.ROOT)
    val term = key(query.trim())
    return notes.filter { term.isEmpty() || key(it.title).contains(term) || key(it.body).contains(term) }
        .sortedWith(compareByDescending<Note> { it.updated }.thenBy { it.id })
}

class NotebookChanged : IOException("Notebook changed on disk")
class InvalidNotebook : IOException("Unreadable notebook")

/** One app-private book; callers show a new snapshot only after an atomic write succeeds. */
class Notebook(
    private val file: Path,
    private val newId: () -> String = { UUID.randomUUID().toString() },
    private val now: () -> Long = System::currentTimeMillis
) {
    private companion object { val writerLock = Any() }

    fun read(): List<Note> = snapshot().notes
    fun snapshot(): NotebookSnapshot = synchronized(writerLock) { readLocked() }

    private fun readLocked(): NotebookSnapshot {
        if (Files.isSymbolicLink(file)) throw InvalidNotebook()
        val bytes = try { Files.readAllBytes(file) } catch (_: NoSuchFileException) { return NotebookSnapshot(emptyList(), starterFolders) }
        val json = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
        // Android's JSONObject getters coerce strings; reject malformed known fields instead.
        val reader = org.json.JSONTokener(json)
        val root = reader.nextValue() as? JSONObject ?: throw InvalidNotebook()
        val version = root.get("version")
        if (reader.nextClean() != '\u0000' || (version != 1 && version != 2)) throw InvalidNotebook()
        val folders = if (version == 1) starterFolders else {
            val entries = root.get("folders") as? JSONArray ?: throw InvalidNotebook()
            List(entries.length()) { index ->
                val row = entries.get(index) as? JSONObject ?: throw InvalidNotebook()
                val id = row.get("id") as? String ?: throw InvalidNotebook()
                val name = row.get("name") as? String ?: throw InvalidNotebook()
                val art = row.get("art") as? Int ?: throw InvalidNotebook()
                if (id.isBlank() || name.isBlank() || name.length > 120 || art !in 0..5) throw InvalidNotebook()
                NoteFolder(id, name, art)
            }.also { list ->
                if (list.map { it.id }.toSet().size != list.size ||
                    list.map { it.name.lowercase(Locale.ROOT) }.toSet().size != list.size) throw InvalidNotebook()
            }
        }
        val rows = root.get("notes") as? JSONArray ?: throw InvalidNotebook()
        val seen = hashSetOf<String>()
        val notes = List(rows.length()) { index ->
            val row = rows.get(index) as? JSONObject ?: throw InvalidNotebook()
            val id = row.get("id") as? String ?: throw InvalidNotebook()
            val title = row.get("title") as? String ?: throw InvalidNotebook()
            val body = row.get("body") as? String ?: throw InvalidNotebook()
            val stamp = row.get("updatedAt")
            val time = when (stamp) { is Long -> stamp; is Int -> stamp.toLong(); else -> throw InvalidNotebook() }
            if (UUID.fromString(id).toString() != id || !seen.add(id) ||
                (title.isBlank() && body.isBlank())) throw InvalidNotebook()
            val folder = if (version == 1 || row.isNull("folderId")) null else
                row.get("folderId") as? String ?: throw InvalidNotebook()
            if (folder != null && folders.none { it.id == folder }) throw InvalidNotebook()
            Note(id, title, body, time, folder)
        }
        return NotebookSnapshot(notes, folders)
    }

    fun save(expected: List<Note>, id: String?, title: String, body: String,
             folderId: String? = expected.firstOrNull { it.id == id }?.folderId): List<Note> =
        synchronized(writerLock) {
            require(title.isNotBlank() || body.isNotBlank()) { "Empty note" }
            val document = readLocked()
            val before = document.notes
            require(folderId == null || document.folders.any { it.id == folderId })
            if (before != expected) throw NotebookChanged()
            val next: List<Note>
            if (id == null) {
                val key = newId()
                require(UUID.fromString(key).toString() == key && before.none { it.id == key })
                next = before + Note(key, title, body, now(), folderId)
            } else {
                if (before.none { it.id == id }) throw NotebookChanged()
                next = before.map { if (it.id == id) Note(id, title, body, now(), folderId) else it }
            }
            writeLocked(next, document.folders)
            next
        }

    fun remove(expected: List<Note>, id: String): List<Note> = synchronized(writerLock) {
        val document = readLocked()
        val before = document.notes
        if (before != expected || before.none { it.id == id }) throw NotebookChanged()
        before.filterNot { it.id == id }.also { writeLocked(it, document.folders) }
    }

    fun createFolder(expected: NotebookSnapshot, name: String): NotebookSnapshot = synchronized(writerLock) {
        val current = readLocked()
        if (current != expected) throw NotebookChanged()
        val clean = name.trim()
        require(clean.isNotEmpty() && clean.length <= 120 &&
            current.folders.none { it.name.equals(clean, ignoreCase = true) })
        val folder = NoteFolder(UUID.randomUUID().toString(), clean, current.folders.size % 6)
        val next = current.copy(folders = current.folders + folder)
        writeLocked(next.notes, next.folders)
        next
    }

    private fun writeLocked(notes: List<Note>, folders: List<NoteFolder>) {
        val array = JSONArray()
        notes.forEach { n -> array.put(JSONObject().put("id", n.id).put("title", n.title)
            .put("body", n.body).put("updatedAt", n.updated).put("folderId", n.folderId ?: JSONObject.NULL)) }
        val folderRows = JSONArray()
        folders.forEach { f -> folderRows.put(JSONObject().put("id", f.id).put("name", f.name).put("art", f.art)) }
        val data = JSONObject().put("version", 2).put("notes", array).put("folders", folderRows).toString().toByteArray(Charsets.UTF_8)
        val dir = file.toAbsolutePath().parent
        Files.createDirectories(dir)
        val tmp = Files.createTempFile(dir, ".notes-", ".tmp")
        try {
            FileChannel.open(tmp, WRITE).use {
                val buffer = ByteBuffer.wrap(data)
                while (buffer.hasRemaining()) it.write(buffer)
                it.force(true)
            }
            Files.move(tmp, file, ATOMIC_MOVE, REPLACE_EXISTING)
        } finally { Files.deleteIfExists(tmp) }
    }
}
