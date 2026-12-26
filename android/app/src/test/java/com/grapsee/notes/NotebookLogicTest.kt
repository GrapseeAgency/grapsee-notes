package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.nio.file.Files

class NotebookLogicTest {
    @get:Rule val tmp=TemporaryFolder()
    private val path get()=tmp.root.toPath().resolve("notes.json")
    private val a="00000000-0000-4000-8000-000000000001"
    private val b="00000000-0000-4000-8000-000000000002"
    private fun book(id:String=a,clock:Long=100L)=Notebook(path,{id},{clock})

    @Test fun tagUpdateAndDeleteOperateByIdAndRemoveMembershipOnly(){
        val n=book()
        val t=n.createTag(n.snapshot(),"Research",1)
        val tag=t.tags.single().id
        n.save(t.notes,null,"Note","Keep")
        val metadata=n.updateNoteMetadata(n.snapshot(),a,tags=listOf(tag))
        val collections=n.saveCollection(metadata,name="Desk",tagIds=listOf(tag),requireAll=true)
        val renamed=n.updateTag(collections,tag,"Renamed",4)
        assertEquals(tag,renamed.tags.single().id)
        assertEquals("Renamed",renamed.tags.single().name)
        assertEquals(listOf(tag),renamed.notes.single().tags)
        val removed=n.deleteTag(renamed,tag)
        assertTrue(removed.tags.isEmpty())
        assertTrue(removed.notes.single().tags.isEmpty())
        assertTrue(removed.collections.single().tagIds.isEmpty())
        assertEquals("Keep",removed.notes.single().body)
        val noCollection=n.deleteCollection(removed,removed.collections.single().id)
        assertTrue(noCollection.collections.isEmpty())
        assertEquals(removed.notes,noCollection.notes)
        assertEquals(noCollection,n.snapshot())
    }

    @Test fun smartAndCustomCollectionsUseRealTagsAttachmentsAndViewedOrder(){
        val n=book()
        val firstTag=n.createTag(n.snapshot(),"One")
        val secondTag=n.createTag(firstTag,"Two")
        val tags=secondTag.tags.map{it.id}
        n.save(secondTag.notes,null,"First","Body",newTags=tags)
        book(b,200).save(n.snapshot().notes,null,"Second","Body",newTags=listOf(tags.first()))
        val pinned=n.updateNoteMetadata(n.snapshot(),a,pinned=true)
        val favorite=n.updateNoteMetadata(pinned,b,favorite=true)
        assertEquals(setOf(a,b),collectionNotes(favorite,"favorites").map{it.id}.toSet())
        val attach=NoteAttachment("one","text.txt","text/plain",2,"content://provider/text")
        val attached=n.updateNoteMetadata(favorite,a,attachments=listOf(attach))
        val rule=n.saveCollection(attached,name="Both",tagIds=tags,requireAll=true,hasAttachments=true)
        val c=rule.collections.single()
        assertTrue(c.hasAttachments)
        assertEquals(listOf(a),collectionNotes(rule,c.id).map{it.id})
        val visited=book(clock=300).markViewed(rule,a)
        assertEquals(100L,visited.notes.first{it.id==a}.updated)
        assertEquals(300L,visited.notes.first{it.id==a}.viewed!!)
        assertEquals(listOf(a,b),collectionNotes(visited,"recent",now=300L).map{it.id})
        val later=300L+8L*24L*60L*60L*1000L
        assertTrue(collectionNotes(visited,"recent",now=later).isEmpty())
        val revisited=book(clock=later).markViewed(visited,a)
        assertEquals(listOf(a),collectionNotes(revisited,"recent",now=later).map{it.id})
        val removed=n.removeAttachment(revisited,a,attach.id)
        assertTrue(collectionNotes(removed,c.id).isEmpty())
        assertEquals(2,removed.notes.size)
        assertEquals(removed,n.snapshot())
    }

    @Test fun checklistTogglesExactlyOneLineWithoutDiscardingMetadata(){
        val n=book()
        val t=n.createTag(n.snapshot(),"Task")
        val original="Title\r\n- [ ] First\r\n- [x] Second\r\nPlain"
        n.save(t.notes,null,"Tasks",original,newTags=listOf(t.tags.single().id),newFavorite=true)
        val before=n.snapshot()
        val toggled=book(clock=300).toggleChecklist(before,a,1)
        assertEquals(original.replace("- [ ] First","- [x] First"),toggled.notes.single().body)
        assertEquals(before.notes.single().tags,toggled.notes.single().tags)
        assertTrue(toggled.notes.single().favorite)
        assertEquals(300L,toggled.notes.single().updated)
        val toggledBack=book(clock=400).toggleChecklist(toggled,a,1)
        assertEquals(original,toggledBack.notes.single().body)
        val bytes=Files.readAllBytes(path)
        assertThrows(IllegalArgumentException::class.java){n.toggleChecklist(toggledBack,a,3)}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        assertThrows(NotebookChanged::class.java){n.toggleChecklist(before,a,1)}
    }

    @Test fun contextualPinnedCreationIsPersistedWithoutForcingFavorite() {
        val n=book()
        val created=n.save(emptyList(),null,"Pinned","Real note",newPinned=true).single()
        assertTrue(created.pinned)
        assertFalse(created.favorite)
        assertEquals(created,n.snapshot().notes.single())
        assertEquals(listOf(created),collectionNotes(n.snapshot(),"favorites"))
    }

    @Test fun regularSearchHidesArchivedButArchiveRetainsActualNote() {
        val n=book()
        n.save(emptyList(),null,"Archived query","Keep")
        val archive=n.updateNoteMetadata(n.snapshot(),a,archived=true)
        assertTrue(searchNotebook(archive,"Archived query").notes.isEmpty())
        assertEquals(listOf(a),collectionNotes(archive,"archived").map{it.id})
        val restored=n.updateNoteMetadata(archive,a,archived=false)
        assertEquals(listOf(a),searchNotebook(restored,"Archived query").notes.map {it.id})
    }

    @Test fun permissionCleanupReleasesOnlyFinalReference() {
        val shared=NoteAttachment("a1","Shared","text/plain",1,"content://provider/shared")
        val lone=NoteAttachment("a2","Only","text/plain",1,"content://provider/only")
        val first=Note(a,"First","Keep",100,attachments=listOf(shared,lone))
        val second=Note(b,"Second","Keep too",100,attachments=listOf(shared.copy(id="b1")))
        assertEquals(setOf(lone.uri),unreferencedAttachmentUris(listOf(first,second),listOf(second)))
        assertEquals(setOf(shared.uri,lone.uri),unreferencedAttachmentUris(listOf(first,second),emptyList()))
        assertTrue(unreferencedAttachmentUris(listOf(first,second),listOf(first,second)).isEmpty())
    }

    @Test fun starterChecklistDoesNotSaveOrDiscardAnUntouchedPlaceholder() {
        val draft=Draft(null,"","- [ ] ",null,checklist=true)
        assertFalse(draft.changed)
        assertFalse(draft.valid)
        val edited=draft.copy(body="- [ ] Buy milk")
        assertTrue(edited.changed)
        assertTrue(edited.valid)
    }

    @Test fun editorRejectsStaleCatalogEvenWhenNotesHaveNotChanged() {
        val n=book()
        n.save(emptyList(),null,"Before","Keep")
        val original=n.snapshot()
        val changed=n.createTag(original,"External tag")
        // The note-list-only equality check cannot detect a stale catalog.
        assertEquals(original.notes,changed.notes)
        val bytes=Files.readAllBytes(path)
        assertThrows(NotebookChanged::class.java){n.saveSnapshot(original,a,"Edited","Text")}
        assertThrows(NotebookChanged::class.java){n.removeSnapshot(original,a)}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        val recovered=n.saveSnapshot(n.snapshot(),a,"Edited","Text")
        assertEquals("Edited",recovered.notes.single().title)
        assertEquals(changed.tags,recovered.tags)
        assertEquals(recovered,n.snapshot())
    }

    @Test fun conflictCopyCanRetainLiveMetadataAndOriginalNote() {
        val n=book()
        val t=n.createTag(n.snapshot(),"Tag")
        val attachment=NoteAttachment("ref","file.txt","text/plain",4,"content://provider/file")
        val first=n.saveSnapshot(t,null,"Original","Keep",newTags=listOf(t.tags.single().id),
            newPinned=true,newAttachments=listOf(attachment))
        val copied=book(b,200).saveSnapshot(first,null,"Recovered","Draft",
            newTags=first.notes.single().tags,newPinned=true,newAttachments=listOf(attachment))
        assertEquals(listOf(a,b),copied.notes.map{it.id})
        assertEquals(first.notes.single(),copied.notes.first())
        assertTrue(copied.notes.last().pinned)
        assertEquals(listOf(attachment),copied.notes.last().attachments)
        assertEquals(copied,n.snapshot())
    }

    @Test fun unopenedContextualFolderDraftIsNotDirty() {
        val blank=Draft(null,"","",folderId="personal")
        assertFalse(blank.changed)
        assertFalse(blank.valid)
        assertTrue(blank.copy(folderId="work").changed)
        assertTrue(blank.copy(title="New note").valid)
    }

    @Test fun viewedOrderUsesActualObservedTimestampNotDelayedWriteClock() {
        val n=book()
        n.save(emptyList(),null,"A","Body")
        book(b,110).save(n.snapshot().notes,null,"B","Body")
        val delayed=book(clock=999)
        val first=delayed.markViewed(n.snapshot(),a,500)
        val second=delayed.markViewed(first,b,400)
        // The test's entire timeline is synthetic epoch milliseconds. Evaluate
        // the seven-day Recent window at its own delayed write clock, not 2026.
        assertEquals(500L,second.notes.first{it.id==a}.viewed!!)
        assertEquals(400L,second.notes.first{it.id==b}.viewed!!)
        assertEquals(listOf(a,b),collectionNotes(second,"recent",now=999L).map{it.id})
        val delayedReplay=delayed.markViewed(second,a,300)
        assertEquals(500L,delayedReplay.notes.first{it.id==a}.viewed!!)
        assertEquals(100L,delayedReplay.notes.first{it.id==a}.updated)
        assertEquals(listOf(a,b),collectionNotes(delayedReplay,"recent",now=999L).map{it.id})
    }

    @Test fun savedPickerQueueRoundTripsMetadataWithoutCopyingFiles() {
        val item=a to NoteAttachment("id","বই / sample.txt","text/plain",123,"content://provider/doc%3A1")
        val encoded=encodePendingAttachments(listOf(item))
        assertEquals(listOf(item),decodePendingAttachments(encoded))
        assertEquals(listOf(item),decodePendingAttachments(encoded+encoded))
        assertTrue(decodePendingAttachments(listOf(a,"bad","file","text/plain","-1","content://provider/x")).isEmpty())
        assertTrue(decodePendingAttachments(listOf(a,"bad","file","text/plain","1","file:///private")).isEmpty())
    }

    @Test fun existingV3WithoutNewOptionalFieldsLoadsAndUpgrades(){
        val n=book()
        n.save(emptyList(),null,"Original","Body")
        val stored=n.snapshot()
        val rules=n.saveCollection(stored,name="Original Rule")
        val document=org.json.JSONObject(String(Files.readAllBytes(path)))
        document.getJSONArray("notes").getJSONObject(0).remove("viewedAt")
        document.getJSONArray("collections").getJSONObject(0).remove("hasAttachments")
        Files.write(path,document.toString().toByteArray())
        val loaded=n.snapshot()
        assertNull(loaded.notes.single().viewed)
        assertFalse(loaded.collections.single().hasAttachments)
        assertEquals(rules,loaded)
    }
}
