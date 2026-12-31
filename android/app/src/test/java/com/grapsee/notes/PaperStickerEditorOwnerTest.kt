package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.util.Base64

class PaperStickerEditorOwnerTest {
    private val png=Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg==")
    private val art=NoteStickerArt.fromPng("fixture:rgba","实际 sticker",png,2,3)
    @Test fun literalSlashAndActualArtFormOnePreparedSnapshotOnlyAfterAcceptance(){
        val body="Hello /stick";val runs=listOf(RichRun(0,5,"bold","true"))
        val draft=Draft(null,"Title",body,runs=runs)
        val owner=Any();val req=PaperStickerInsertRequest(owner,draft,6,12,"/stick")
        assertTrue(req.validSlash);assertTrue(req.matches(req,owner,draft,true))
        val actual=req.prepare(art) as PaperStickerInsertPrepared.Ready
        assertEquals("Hello ",actual.next.body);assertEquals(runs,actual.next.runs)
        assertEquals(6,actual.caret);assertEquals(art,actual.next.stickers.single().art)
        assertEquals(actual.placement,actual.next.stickers.single());assertEquals(draft.draftId,actual.next.draftId)
        assertEquals(body,draft.body);assertEquals(runs,draft.runs);assertTrue(draft.stickers.isEmpty())
        assertArrayEquals(png,actual.placement.art.bytes())
    }
    @Test fun staleOwnerAndInvalidLiteralNeverPrepareDestructiveWriting(){
        val d=Draft(null,"Title","Words /stick");val owner=Any()
        val r=PaperStickerInsertRequest(owner,d,6,12,"/stick")
        assertFalse(r.matches(r,Any(),d,true));assertFalse(r.matches(r,owner,d.copy(),true))
        assertFalse(r.matches(PaperStickerInsertRequest(owner,d,6,12,"/stick"),owner,d,true));assertFalse(r.matches(r,owner,d,false))
        assertTrue(PaperStickerInsertRequest(owner,d,6,12,"/stale").prepare(art) is PaperStickerInsertPrepared.Failed)
        assertTrue(r.prepare(art.copy(sha256="0".repeat(64))) is PaperStickerInsertPrepared.Failed)
        assertEquals("Words /stick",d.body);assertTrue(d.stickers.isEmpty())
    }
    @Test fun actualHitAndRegionUseRotatedBoundsAndPreserveArtOnOneMove(){
        val d=Draft(null,"Title","Body").addSticker(art)!!;val old=d.stickers.single()
        val moved=old.moved(.52,.9,.32,37.0)!!
        assertTrue(moved.isValid);assertEquals(moved,paperStickerHitAt(listOf(moved),moved.centerX,moved.centerY))
        assertNull(paperStickerHitAt(listOf(moved),moved.centerX+moved.halfExtentX,moved.centerY+moved.halfExtentY))
        assertEquals((moved.bottom+.025).coerceAtMost(16.0),paperStickerRegionHeight(listOf(moved)),.0000001)
        val owner=Any();val r=PaperStickerEditRequest(owner,d.draftId)
        assertTrue(r.matches(r,owner,d,d,true));assertFalse(r.matches(PaperStickerEditRequest(owner,d.draftId),owner,d,d,true))
        val actual=d.replaceSticker(old,moved)!!;assertEquals(old.id,actual.stickers.single().id);assertEquals(d.body,actual.body)
        assertNull(actual.replaceSticker(old,moved));assertFalse(r.matches(r,owner,actual,d,true))
        assertEquals(0.0,paperStickerRegionHeight(emptyList()),0.0)
    }
    @Test fun coverChooserIncarnationAndActualPendingCandidateAreNeverRetargeted(){
        val draft=Draft(null,"Title","Body");val owner=Any();val old=PaperCoverChooserOwner(owner,draft.draftId);val next=PaperCoverChooserOwner(owner,draft.draftId)
        val image=CustomNoteCover.fromPng(png,2,3)
        assertTrue(old.matches(old,owner,draft,draft,1,1,image,image))
        assertFalse(old.matches(next,owner,draft,draft,1,1,image,image))
        assertFalse(old.matches(old,owner,draft,draft,1,2,image,image))
        assertFalse(old.matches(old,owner,draft,draft,1,1,image,null))
        assertFalse(old.matches(old,owner,draft.copy(),draft,1,1,image,image))
        assertFalse(old.matches(old,Any(),draft,draft,1,1,image,image))
        assertTrue(next.matches(next,owner,draft,draft,2,2,image,image))
    }
    @Test fun textDisclosureUsesOnlyRealPlacedNamesAndNeverPretendsImagesEmbedded(){
        val empty=Note("note","Title","Body",10L);assertEquals("",paperStickerTextDisclosure(empty))
        val decorated=empty.copy(stickers=Draft(null,"","Body").addSticker(art)!!.stickers)
        assertTrue(paperStickerTextDisclosure(decorated).contains(art.title));assertTrue(paperStickerTextDisclosure(decorated).contains("not embedded"));assertEquals("Body",decorated.body)
    }
}
