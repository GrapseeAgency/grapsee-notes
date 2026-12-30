package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class HomeNoteDeleteRequestTest{
    private val note=Note("a","Original Note","Exact body",10L)
    private val owner=Any()
    private val request=HomeNoteDeleteRequest(note,owner)
    @Test fun canceledOrReopenedModalCannotRetargetTheSameNote(){
        assertTrue(request.canConfirm(request,owner,true,note,true,false,false))
        assertFalse(request.canConfirm(null,owner,true,note,true,false,false))
        val again=HomeNoteDeleteRequest(note,owner)
        assertFalse(request.canConfirm(again,owner,true,note,true,false,false))
        assertTrue(again.canConfirm(again,owner,true,note,true,false,false))
    }
    @Test fun actualRouteIncarnationAndExactNoteContentRequired(){
        assertFalse(request.canConfirm(request,Any(),true,note,true,false,false))
        assertFalse(request.canConfirm(request,owner,false,note,true,false,false))
        assertFalse(request.canConfirm(request,owner,true,note.copy(body="Newer real editing"),true,false,false))
        assertFalse(request.canConfirm(request,owner,true,note.copy(id="b"),true,false,false))
        assertFalse(request.canConfirm(request,owner,true,null,true,false,false))
        // A value-identical current record remains the same displayed note.
        assertTrue(request.canConfirm(request,owner,true,note.copy(),true,false,false))
    }
    @Test fun pendingBusyAndUnreadableBlockDuplicateButRetryUsesExactCurrent(){
        assertFalse(request.canConfirm(request,owner,true,note,true,false,true))
        assertFalse(request.canConfirm(request,owner,true,note,true,true,false))
        assertFalse(request.canConfirm(request,owner,true,note,false,false,false))
        assertTrue(request.canConfirm(request,owner,true,note,true,false,false))
    }
}
