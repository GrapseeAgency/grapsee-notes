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

data class Note(val id: String, val title: String, val body: String, val updated: Long) {
    val displayTitle get() = title.trim().ifEmpty { "Untitled note" }
}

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

    fun read(): List<Note> = synchronized(writerLock) { readLocked() }

    private fun readLocked(): List<Note> {
        if (Files.isSymbolicLink(file)) throw InvalidNotebook()
        val bytes = try { Files.readAllBytes(file) } catch (_: NoSuchFileException) { return emptyList() }
        val json = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
        // Android's JSONObject getters coerce strings; reject malformed known fields instead.
        val reader = org.json.JSONTokener(json)
        val root = reader.nextValue() as? JSONObject ?: throw InvalidNotebook()
        if (reader.nextClean() != '\u0000' || root.get("version") != 1) throw InvalidNotebook()
        val rows = root.get("notes") as? JSONArray ?: throw InvalidNotebook()
        val seen = hashSetOf<String>()
        return List(rows.length()) { index ->
            val row = rows.get(index) as? JSONObject ?: throw InvalidNotebook()
            val id = row.get("id") as? String ?: throw InvalidNotebook()
            val title = row.get("title") as? String ?: throw InvalidNotebook()
            val body = row.get("body") as? String ?: throw InvalidNotebook()
            val stamp = row.get("updatedAt")
            val time = when (stamp) { is Long -> stamp; is Int -> stamp.toLong(); else -> throw InvalidNotebook() }
            if (UUID.fromString(id).toString() != id || !seen.add(id) ||
                (title.isBlank() && body.isBlank())) throw InvalidNotebook()
            Note(id, title, body, time)
        }
    }

    fun save(expected: List<Note>, id: String?, title: String, body: String): List<Note> =
        synchronized(writerLock) {
            require(title.isNotBlank() || body.isNotBlank()) { "Empty note" }
            val before = readLocked()
            if (before != expected) throw NotebookChanged()
            val next: List<Note>
            if (id == null) {
                val key = newId()
                require(UUID.fromString(key).toString() == key && before.none { it.id == key })
                next = before + Note(key, title, body, now())
            } else {
                if (before.none { it.id == id }) throw NotebookChanged()
                next = before.map { if (it.id == id) Note(id, title, body, now()) else it }
            }
            writeLocked(next)
            next
        }

    fun remove(expected: List<Note>, id: String): List<Note> = synchronized(writerLock) {
        val before = readLocked()
        if (before != expected || before.none { it.id == id }) throw NotebookChanged()
        before.filterNot { it.id == id }.also { writeLocked(it) }
    }

    private fun writeLocked(notes: List<Note>) {
        val array = JSONArray()
        notes.forEach { n -> array.put(JSONObject().put("id", n.id).put("title", n.title)
            .put("body", n.body).put("updatedAt", n.updated)) }
        val data = JSONObject().put("version", 1).put("notes", array).toString().toByteArray(Charsets.UTF_8)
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
