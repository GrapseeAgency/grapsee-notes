package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PageDestructiveRequestTest{
    private val attachment=NoteAttachment("same-id","Original.png","image/png",456L,"content://synthetic/file")
    private val note=Note("note-a","A","Exact original",10L,attachments=listOf(attachment))
    private val other=Note("note-b","B","Unrelated",11L)
    private val owner=Any()
    private val snapshot=NotebookSnapshot(notes=listOf(note,other),folders=emptyList())
    @Test fun cancellationAndSameNoteReopenRequireExactCurrentRequest(){
        val original=PageNoteDeleteRequest(note,owner)
        val fresh=PageNoteDeleteRequest(note,owner)
        assertTrue(original.matches(original,owner,true,note))
        assertFalse(original.matches(null,owner,true,note))
        assertFalse(original.matches(fresh,owner,true,note))
        assertTrue(fresh.matches(fresh,owner,true,note.copy()))
    }
    @Test fun routeOrChangedRecordCannotBeDeletedByEarlierReaderAction(){
        val request=PageNoteDeleteRequest(note,owner)
        assertFalse(request.matches(request,Any(),true,note))
        assertFalse(request.matches(request,owner,false,note))
        assertFalse(request.matches(request,owner,true,note.copy(body="New body")))
        assertFalse(request.matches(request,owner,true,other))
        assertFalse(request.matches(request,owner,true,null))
    }
    @Test fun actualSearchProjectionContextCannotBeReusedAfterQueryOrSnapshotChange(){
        val search=PageNoteDeleteRequest(note,owner,SearchPageDeleteContext("actual query",snapshot,1,"CHECKLIST"))
        assertTrue(search.matchesSearch("actual query",snapshot))
        assertTrue(search.matchesSearchProjection(1,"CHECKLIST",true))
        assertFalse(search.matchesSearchProjection(2,"CHECKLIST",true))
        assertFalse(search.matchesSearchProjection(1,null,true))
        assertFalse(search.matchesSearchProjection(1,"CHECKLIST",false))
        assertFalse(PageNoteDeleteRequest(note,owner).matchesSearchProjection(1,"CHECKLIST",true))
        assertFalse(search.matchesSearch("different query",snapshot))
        assertFalse(search.matchesSearch("actual query",snapshot.copy(recentSearches=listOf("newer real search"))))
        assertTrue(PageNoteDeleteRequest(note,owner).matchesSearch("unrelated query",snapshot.copy(notes=listOf(other))))
    }
    @Test fun sameFileNewModalRequiresExactRequestEvenForIdenticalSnapshot(){
        val target=PaperReaderAttachmentRemoval(snapshot,note.id,attachment)
        for(paper in listOf(true,false)){
            val first=ReaderAttachmentRemovalRequest(target,owner,paper)
            val again=ReaderAttachmentRemovalRequest(target.copy(),owner,paper)
            assertTrue(first.matches(first,owner,true,snapshot))
            assertFalse(first.matches(null,owner,true,snapshot))
            assertFalse(first.matches(again,owner,true,snapshot))
            assertTrue(again.matches(again,owner,true,snapshot))
            assertFalse(first.matches(first,Any(),true,snapshot))
            assertFalse(first.matches(first,owner,false,snapshot))
        }
    }
    @Test fun differentBytesMetadataSameIdOrChangedNotebookCannotBeUnlinkedByOldRequest(){
        val target=ReaderAttachmentRemovalRequest(PaperReaderAttachmentRemoval(snapshot,note.id,attachment),owner,true)
        for(file in listOf(attachment.copy(uri="content://synthetic/replacement"),attachment.copy(size=999L),attachment.copy(name="Renamed.png"))){
            val modified=snapshot.copy(notes=listOf(note.copy(attachments=listOf(file)),other))
            assertFalse(target.matches(target,owner,true,modified))
        }
        assertFalse(target.matches(target,owner,true,snapshot.copy(notes=listOf(note,other.copy(body="Unrelated changed")))))
    }
}
