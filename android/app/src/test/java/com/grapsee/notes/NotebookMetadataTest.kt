package com.grapsee.notes

import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NotebookMetadataTest {
    @get:Rule val tmp = TemporaryFolder()
    private val path get()=tmp.root.toPath().resolve("notes.json")
    private val id="00000000-0000-4000-8000-000000000001"
    private fun book()=Notebook(path,{id},{1234L})

    @Test fun metadataSurvivesReloadEditAndDelete() {
        val b=book()
        val customized=b.createFolder(b.snapshot(),"Desk",2,5,"Reference materials",3)
        val folder=customized.folders.last()
        assertEquals(2,folder.color);assertEquals(5,folder.icon)
        assertEquals("Reference materials",folder.description);assertEquals(3,folder.cover)
        val tagged=b.createTag(customized,"Research",1)
        val tag=tagged.tags.single()
        b.save(tagged.notes,null,"Actual note","Contents",folder.id)
        val attachment=NoteAttachment("a1","notes.txt","text/plain",7L,"content://example/document/notes")
        val updated=b.updateNoteMetadata(b.snapshot(),id,pinned=true,favorite=true,tags=listOf(tag.id),attachments=listOf(attachment))
        val collection=b.saveCollection(updated,name="Research Desk",tagIds=listOf(tag.id))
        assertEquals(collection,book().snapshot())
        assertEquals(listOf(id),collectionNotes(collection,collection.collections.single().id).map{it.id})
        assertEquals(listOf(id),collectionNotes(collection,"favorites").map{it.id})
        val edit=b.save(collection.notes,id,"Changed","New body")
        val actual=b.snapshot()
        assertEquals(updated.notes.single().copy(title="Changed",body="New body"),edit.single())
        assertEquals(collection.collections,actual.collections)
        assertEquals(collection.tags,actual.tags)
        b.remove(actual.notes,id)
        assertEquals(collection.collections,b.snapshot().collections)
        assertTrue(collectionNotes(b.snapshot(),"favorites").isEmpty())
    }

    @Test fun archiveAndSearchReflectRealNotes() {
        val b=book()
        val a=b.createTag(b.snapshot(),"Café",0)
        b.save(a.notes,null,"Idea","Draft")
        val tagged=b.updateNoteMetadata(b.snapshot(),id,tags=listOf(a.tags.single().id))
        assertEquals(listOf(id),searchNotebook(tagged,"CAFE\u0301").notes.map{it.id})
        val archive=b.updateNoteMetadata(tagged,id,archived=true)
        assertTrue(collectionNotes(archive,"recent").isEmpty())
        assertEquals(listOf(id),collectionNotes(archive,"archived").map{it.id})
    }

    @Test fun searchHistoryIsDurableAndDeduplicated() {
        val b=book()
        var s=b.recordSearch(b.snapshot(),"First")
        s=b.recordSearch(s,"Second")
        s=b.recordSearch(s,"FIRST")
        assertEquals(listOf("FIRST","Second"),book().snapshot().recentSearches)
        assertEquals(emptyList<String>(),b.clearSearches(s).recentSearches)
    }

    @Test fun invalidTagReferencesAndStaleUpdatesDoNotWrite() {
        val b=book()
        val notes=b.save(emptyList(),null,"Keep","")
        val old=b.snapshot()
        val bytes=Files.readAllBytes(path)
        assertThrows(IllegalArgumentException::class.java) {b.updateNoteMetadata(old,id,tags=listOf("absent"))}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        b.createTag(old,"New")
        assertThrows(NotebookChanged::class.java) {b.clearSearches(old)}
        assertEquals(notes,b.snapshot().notes)
    }

    @Test fun versionTwoMigrationMaintainsOriginalFolderAndNote() {
        Files.write(path,"""{"version":2,"folders":[{"id":"personal","name":"Personal","art":0}],"notes":[{"id":"$id","title":"Legacy","body":"Keep me","updatedAt":12,"folderId":"personal"}]}""".toByteArray())
        val old=book().snapshot()
        assertEquals("personal",old.notes.single().folderId)
        assertFalse(old.notes.single().pinned)
        assertTrue(old.tags.isEmpty())
        val next=book().updateNoteMetadata(old,id,pinned=true)
        assertEquals(next,book().snapshot())
        assertEquals("Keep me",next.notes.single().body)
    }
}
