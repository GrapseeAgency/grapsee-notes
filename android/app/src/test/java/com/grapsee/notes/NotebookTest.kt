package com.grapsee.notes

import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NotebookTest {
    @get:Rule val tmp = TemporaryFolder()
    private val path get() = tmp.root.toPath().resolve("store").resolve("notes-v1.json")
    private val one = "00000000-0000-4000-8000-000000000001"
    private val two = "00000000-0000-4000-8000-000000000002"
    private fun book(id: String = one, clock: Long = 1234) = Notebook(path, { id }, { clock })

    @Test fun foldersPersistAndRealCountsFollowAssignment() {
        val initial = book().snapshot()
        assertEquals(starterFolders, initial.folders)
        assertTrue(initial.notes.isEmpty())
        val withFolder = book().createFolder(initial, "Research")
        val folder = withFolder.folders.last()
        val saved = book().save(emptyList(), null, "Field notes", "Synthetic", folder.id)
        assertEquals(1, book().snapshot().notes.count { it.folderId == folder.id })
        assertEquals(saved, book().read())
        val moved = book().save(saved, one, "Field notes", "Synthetic", "work")
        assertEquals("work", moved.single().folderId)
        assertThrows(NotebookChanged::class.java) { book().createFolder(initial, "Stale") }
        assertEquals(withFolder.folders, book().snapshot().folders)
    }
    @Test fun legacyVersionOneNoteIsPreservedWhenAddingFolder() {
        Files.createDirectories(path.parent)
        Files.write(path, """{"version":1,"notes":[{"id":"$one","title":"Legacy","body":"Keep me","updatedAt":12}]}""".toByteArray(Charsets.UTF_8))
        val initial = book().snapshot()
        assertEquals(null, initial.notes.single().folderId)
        val updated = book().createFolder(initial, "Research")
        assertEquals(initial.notes, updated.notes)
        assertEquals(updated, book().snapshot())
    }
    @Test fun missingBookDoesNotCreateFile() {
        assertEquals(emptyList<Note>(), book().read())
        assertFalse(Files.exists(path))
    }
    @Test fun multilineUnicodeRoundTripsAndCanBeEdited() {
        val a = book().save(emptyList(), null, "  পাঠ  ", "One\nবাংলা 🪴")
        assertEquals(a, book().read()); assertEquals("পাঠ", a.single().displayTitle)
        val next = book(clock = 2000).save(a, one, "", "Updated\ntext")
        assertEquals(one, next.single().id); assertEquals("Untitled note", next.single().displayTitle)
        assertEquals(2000L, next.single().updated); assertEquals(next, book().read())
    }
    @Test fun unicodeAndCaseInsensitiveSearchCoversTitleAndBody() {
        val a = book().save(emptyList(), null, "  Seed ", "পাঠ")
        val b = book(two, 2000).save(a, null, "List", "Paper Seed")
        assertEquals(listOf(two, one), searchNotes(b, " SEeD ").map { it.id })
        assertEquals(listOf(one), searchNotes(b, "পাঠ").map { it.id })
        assertTrue(searchNotes(b, "missing").isEmpty())
    }
    @Test fun canonicalEquivalentsMatchDuringSearchWithoutNormalisingStoredText() {
        val value = "Cafe\u0301"
        val a = book().save(emptyList(), null, value, "")
        assertEquals(listOf(one), searchNotes(a, "CAFÉ").map { it.id })
        assertEquals(value, book().read().single().title)
    }
    @Test fun brokenSymbolicLinkIsNotReplacedByANewBook() {
        Files.createDirectories(path.parent)
        Files.createSymbolicLink(path, path.resolveSibling("absent"))
        assertThrows(InvalidNotebook::class.java) { book().save(emptyList(), null, "No", "") }
        assertTrue(Files.isSymbolicLink(path))
    }
    @Test fun equalTimestampsHaveStableOrder() {
        val a = book(two).save(emptyList(), null, "Second", "")
        val b = book().save(a, null, "First", "")
        assertEquals(listOf(one,two), searchNotes(b, "").map { it.id })
    }
    @Test fun blankIsNotANote() {
        assertThrows(IllegalArgumentException::class.java) { book().save(emptyList(), null, "  ", "\n") }
        assertFalse(Files.exists(path))
    }
    @Test fun deleteUsesIdentityNotTitle() {
        val a = book().save(emptyList(), null, "Same", "Keep")
        val b = book(two).save(a, null, "Same", "Remove")
        assertEquals(a, book().remove(b, two)); assertEquals(a, book().read())
    }
    @Test fun staleEditsAndStaleDeletesCannotOverwriteOtherWriter() {
        val a = book().save(emptyList(), null, "Original", "")
        val b = book().save(a, one, "Newer", "")
        assertThrows(NotebookChanged::class.java) { book().save(a, one, "Stale", "") }
        assertThrows(NotebookChanged::class.java) { book().remove(a, one) }
        assertEquals(b, book().read())
    }
    @Test fun unknownIdCannotBecomeNewNote() {
        assertThrows(NotebookChanged::class.java) { book().save(emptyList(), one, "Unknown", "") }
        assertThrows(NotebookChanged::class.java) { book().remove(emptyList(), one) }
        assertFalse(Files.exists(path))
    }
    @Test fun existingIdCannotBeDuplicated() {
        val a = book().save(emptyList(), null, "First", "")
        assertThrows(IllegalArgumentException::class.java) { book().save(a, null, "Second", "") }
        assertEquals(a, book().read())
    }
    @Test fun corruptOrUnsupportedStoreIsNeverReplaced() {
        Files.createDirectories(path.parent)
        val good = """{"id":"$one","title":"Test","body":"","updatedAt":12}"""
        val invalid = listOf("", "oops", """{"version":2,"notes":[]}""", """{"version":"1","notes":[]}""",
            """{"version":1.0,"notes":[]}""", """{"version":1,"notes":{}}""",
            """{"version":1,"notes":[$good,$good]}""", """{"version":1,"notes":[]} trailing""",
            """{"version":1,"notes":[{"id":"$one","title":false,"body":"","updatedAt":12}]}""",
            """{"version":1,"notes":[{"id":"$one","title":"x","body":"","updatedAt":"12"}]}""")
        for (value in invalid) {
            Files.write(path, value.toByteArray())
            assertThrows(Exception::class.java) { book().read() }
            assertThrows(Exception::class.java) { book().save(emptyList(), null, "Do not overwrite", "") }
            assertEquals(value, String(Files.readAllBytes(path)))
        }
    }
    @Test fun directoryInPlaceOfDataFileIsNotAnEmptyNotebook() {
        Files.createDirectories(path)
        assertThrows(Exception::class.java) { book().read() }
        assertThrows(Exception::class.java) { book().save(emptyList(), null, "Do not overwrite", "") }
        assertTrue(Files.isDirectory(path))
    }
    @Test fun invalidUTF8IsNotSilentlyDecodedAndSaved() {
        Files.createDirectories(path.parent)
        val input = byteArrayOf(0xc3.toByte(), 0x28)
        Files.write(path, input)
        assertThrows(Exception::class.java) { book().save(emptyList(), null, "No", "") }
        assertArrayEquals(input, Files.readAllBytes(path))
    }
    @Test fun twoSameSnapshotWritersCannotSilentlyLoseTheWinner() {
        val ready = CountDownLatch(2); val go = CountDownLatch(1)
        val won = AtomicInteger(0); val rejected = AtomicInteger(0)
        val pool = Executors.newFixedThreadPool(2)
        try {
            val futures = listOf(one, two).map { id -> pool.submit {
                ready.countDown(); go.await()
                try { book(id).save(emptyList(), null, "Note $id", ""); won.incrementAndGet() }
                catch (_: NotebookChanged) { rejected.incrementAndGet() }
            } }
            assertTrue(ready.await(5, TimeUnit.SECONDS)); go.countDown()
            futures.forEach { it.get(5, TimeUnit.SECONDS) }
            assertEquals(1, won.get()); assertEquals(1, rejected.get()); assertEquals(1, book().read().size)
        } finally { go.countDown(); pool.shutdownNow() }
    }
    @Test fun bengaliPrefixResolvesSameTitleByIdentityAcrossNewReader() {
        val original = book().save(emptyList(), null, "Same", "বসন্তের মেঘ ☁️")
        val paired = book(two, 2000).save(original, null, "Same", "Different")
        val match = searchNotes(book().read(), "বসন্ত").single()
        assertEquals(one, match.id)
        val edited = book(clock = 3000).save(paired, match.id, match.title, "Edited")
        assertTrue(searchNotes(book().read(), "বসন্ত").isEmpty())
        assertEquals(edited, book().read())
        assertEquals("Different", book().read().single { it.id == two }.body)
        assertEquals("Edited", book().read().single { it.id == one }.body)
    }
}
