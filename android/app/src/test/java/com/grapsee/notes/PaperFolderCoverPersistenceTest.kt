package com.grapsee.notes

import java.nio.file.Files
import java.util.Base64
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperFolderCoverPersistenceTest {
    @get:Rule val tmp=TemporaryFolder()
    private val path get()=tmp.root.toPath().resolve("book.json")
    private fun book()=Notebook(path,now={1234L})
    private fun version()=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getInt("version")
    private val photo=CustomNoteCover.fromPng(Base64.getDecoder().decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4IKLxH4QBE0sEV4QcGWEAAAAASUVORK5CYII="),2,1)
    private fun update(b:Notebook,s:NotebookSnapshot,f:NoteFolder,parentId:String?=f.parentId,
        illustration:Int?=f.paperIllustration,pinned:Boolean=f.pinned,custom:CustomNoteCover?=f.customCover)=
        b.updateFolder(s,f.id,f.name,f.color,f.icon,f.description,f.cover,illustration,pinned,parentId,custom)

    @Test fun genuineFolderMetadataRoundTripsWithoutChangingLegacyFieldsOrChildren(){
        val b=book()
        var s=b.createFolder(b.snapshot(),"Archive desk",color=3,icon=4,description="Keep original",cover=2)
        assertEquals(6,version())
        val original=s.folders.last()
        s=b.saveSnapshot(s,null,"Real note","Bengali বসন্ত",original.id)
        val note=s.notes.single()
        s=update(b,s,original,illustration=8,pinned=true)
        val decorated=s.folders.last()
        assertEquals(7,version())
        assertEquals(original.copy(paperIllustration=8,pinned=true),decorated)
        s=b.createFolder(s,"Child",color=2,icon=5,description="Private local photo",parentId=original.id,customCover=photo)
        val child=s.folders.last()
        assertEquals(photo,child.customCover)
        assertEquals(listOf(decorated),orderedChildFolders(s.folders).filter{it.id==decorated.id})
        assertEquals(decorated.id,orderedChildFolders(s.folders).first().id)
        assertEquals(listOf(child),orderedChildFolders(s.folders,original.id))
        assertEquals(setOf(child.id),folderDescendantIds(s.folders,original.id))
        assertEquals(s,book().snapshot());assertEquals(note,book().read().single())
        val moved=update(b,s,child,parentId=null,illustration=1,custom=null)
        assertEquals(note,moved.notes.single());assertNull(moved.folders.last().parentId)
        assertEquals(1,moved.folders.last().paperIllustration)
        // Only explicit removal of all Paper metadata permits a downgrade.
        val resetChild=update(b,moved,moved.folders.last(),illustration=null)
        val resetAll=update(b,resetChild,decorated,illustration=null,pinned=false)
        assertEquals(6,version());assertEquals(original,resetAll.folders.first{it.id==original.id})
        assertEquals(note,book().read().single())
    }

    @Test fun invalidParentCycleMixedCoverOrNonemptyDeleteIsAtomic(){
        val b=book()
        var s=b.createFolder(b.snapshot(),"Parent",paperIllustration=0)
        val p=s.folders.last()
        s=b.createFolder(s,"Child",parentId=p.id)
        val c=s.folders.last()
        val bytes=Files.readAllBytes(path)
        assertThrows(IllegalArgumentException::class.java){update(b,s,p,parentId=c.id)}
        assertThrows(IllegalArgumentException::class.java){update(b,s,p,parentId=p.id)}
        assertThrows(IllegalArgumentException::class.java){update(b,s,c,parentId="missing")}
        assertThrows(IllegalArgumentException::class.java){update(b,s,c,illustration=9)}
        assertThrows(IllegalArgumentException::class.java){update(b,s,c,illustration=0,custom=photo)}
        assertThrows(IllegalArgumentException::class.java){b.deleteEmptyFolder(s,p.id)}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        assertEquals(s,book().snapshot())
        val old=s
        s=b.saveSnapshot(s,null,"Keep archived or active notes","Keep body",c.id)
        s=b.updateNoteMetadata(s,s.notes.single().id,archived=true)
        val savedBytes=Files.readAllBytes(path)
        assertThrows(IllegalArgumentException::class.java){b.deleteEmptyFolder(s,c.id)}
        assertThrows(NotebookChanged::class.java){update(b,old,c,parentId=null)}
        assertArrayEquals(savedBytes,Files.readAllBytes(path))
        s=b.createFolder(s,"Empty leaf")
        val leaf=s.folders.last()
        val next=b.deleteEmptyFolder(s,leaf.id)
        assertFalse(next.folders.any{it.id==leaf.id});assertEquals(s.notes,next.notes)
    }

    @Test fun allOldNotebookVersionsReadWithoutRewritingAndNormalEditRemainsV6(){
        val b=book()
        var s=b.saveSnapshot(b.snapshot(),null,"Keep old title","Exact old body")
        s=b.updateNoteMetadata(s,s.notes.single().id,pinned=true)
        val full=String(Files.readAllBytes(path),Charsets.UTF_8)
        for(v in 1..6){
            val root=JSONObject(full).put("version",v)
            val n=root.getJSONArray("notes").getJSONObject(0)
            if(v<6)n.remove("customCover")
            if(v<5)listOf("themeIndex","paperColor","penColor").forEach{n.remove(it)}
            if(v<4)listOf("richVersion","runs","legacyTextSource").forEach{n.remove(it)}
            if(v<3){
                listOf("tags","collections","recentSearches").forEach{root.remove(it)}
                listOf("pinned","favorite","archived","tags","attachments","viewedAt","artIndex","createdAt","checklist","committedDraftId").forEach{n.remove(it)}
                val fs=root.getJSONArray("folders")
                for(i in 0 until fs.length()){
                    val f=fs.getJSONObject(i)
                    listOf("color","icon","description","cover").forEach{f.remove(it)}
                }
            }
            if(v==1){root.remove("folders");n.remove("folderId")}
            val raw=root.toString().toByteArray(Charsets.UTF_8)
            Files.write(path,raw)
            val old=b.snapshot()
            assertEquals("Exact old body",old.notes.single().body)
            assertEquals(s.notes.single().id,old.notes.single().id)
            assertEquals(starterFolders,old.folders)
            assertTrue(old.folders.none{it.hasPaperMetadata})
            assertNull(old.notes.single().paperCoverIndex)
            assertArrayEquals(raw,Files.readAllBytes(path))
            val next=b.createFolder(old,"Normal folder")
            assertEquals(6,version())
            assertEquals(old.notes,next.notes)
        }
    }

    @Test fun protectiveVersionAndMalformedGraphFailClosed(){
        val b=book()
        val s=b.createFolder(b.snapshot(),"Paper",paperIllustration=8,pinned=true)
        val raw=String(Files.readAllBytes(path),Charsets.UTF_8)
        for(change in listOf<(JSONObject)->Unit>(
            {it.put("version",6)},
            {it.getJSONArray("folders").getJSONObject(s.folders.lastIndex).put("parentId","missing")},
            {it.getJSONArray("folders").getJSONObject(s.folders.lastIndex).put("pinned","true")},
            {it.getJSONArray("folders").getJSONObject(s.folders.lastIndex).put("paperIllustration",9)}
        )){
            val root=JSONObject(raw);change(root)
            val bytes=root.toString().toByteArray(Charsets.UTF_8);Files.write(path,bytes)
            assertThrows(Exception::class.java){b.snapshot()}
            assertThrows(Exception::class.java){b.createFolder(s,"Should not replace unreadable book")}
            assertArrayEquals(bytes,Files.readAllBytes(path))
        }
    }

    @Test fun explicitPaperCoverDraftAndHandoffAreProtectiveAndPreserveOtherNoteData(){
        val b=book()
        var draft=Draft(null,"Cover","Keep exact content").withCover(19,null)!!
        val checkpointPath=tmp.root.toPath().resolve("draft.json")
        val handoffPath=tmp.root.toPath().resolve("handoff.json")
        val drafts=DraftFileStore(checkpointPath);val handoffs=DraftFileStore(handoffPath)
        drafts.writeExpected(null,draft)
        assertEquals(4,JSONObject(String(Files.readAllBytes(checkpointPath),Charsets.UTF_8)).getInt("version"))
        val selected=draft.withPaperCover(2)!!
        assertNull(selected.artIndex);assertNull(selected.customCover);assertEquals(2,selected.paperCoverIndex)
        assertNull(selected.withPaperCover(paperNoteCoverCount));assertTrue(selected.changed)
        drafts.writeExpected(draft,selected)
        assertEquals(5,JSONObject(String(Files.readAllBytes(checkpointPath),Charsets.UTF_8)).getInt("version"))
        assertEquals(selected,drafts.load())
        val ticket=MediaHandoffTicket("00000000-0000-4000-8000-000000000002",draft.draftId,"cover")
        val record=MediaHandoffRecord(selected,ticket)
        handoffs.writeHandoffExpected(null,record);assertEquals(record,handoffs.loadHandoff())
        val saved=b.commitDraft(b.snapshot(),selected)
        val note=saved.notes.single()
        assertEquals(2,note.paperCoverIndex);assertEquals(7,version())
        assertEquals(saved,b.commitDraft(saved,selected));assertEquals(saved,book().snapshot())
        assertThrows(NotebookChanged::class.java){b.commitDraft(saved,selected.withPaperCover(1)!!)}
        draft=Draft(note,note.title,note.body)
        assertEquals(2,draft.paperCoverIndex);assertFalse(draft.changed)
        val photoEdit=draft.withCover(null,photo)!!
        assertNull(photoEdit.paperCoverIndex)
        // The original record still carries the new cover, hence a recovery
        // checkpoint must remain protected even when its pending choice differs.
        drafts.writeExpected(selected,photoEdit)
        assertEquals(5,JSONObject(String(Files.readAllBytes(checkpointPath),Charsets.UTF_8)).getInt("version"))
        val raw=Files.readAllBytes(checkpointPath)
        Files.write(checkpointPath,JSONObject(String(raw,Charsets.UTF_8)).put("version",4).toString().toByteArray())
        assertThrows(Exception::class.java){drafts.load()}
        Files.write(checkpointPath,raw)
        val reset=b.commitDraft(saved,photoEdit)
        assertEquals(photo,reset.notes.single().customCover)
        assertNull(reset.notes.single().paperCoverIndex);assertEquals(10,version())
        assertEquals(note,reset.revisions.single().note)
        assertEquals(note.body,reset.notes.single().body)
        assertEquals(note.id,reset.notes.single().id)
    }
}
