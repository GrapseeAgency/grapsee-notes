package com.grapsee.notes

import java.util.Base64
import org.junit.Assert.*
import org.junit.Test

class PaperStickerHistoryFocusTest {
    @Test fun onlyExactStickerHistoryPreservesExistingWriterFocus() {
        val art=NoteStickerArt.fromPng("fixture:rgba","Synthetic two by three",
            Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg=="),2,3)
        val original=Draft(null,"Actual title","Written body")
        val inserted=requireNotNull(original.addSticker(art)).copy(modified=original.modified+1L)
        val placement=inserted.stickers.single()
        val moved=requireNotNull(inserted.replaceSticker(placement,requireNotNull(placement.moved(.6,.7,.3,30.0))))
            .copy(modified=inserted.modified+1L)
        val removed=requireNotNull(moved.removeSticker(moved.stickers.single())).copy(modified=moved.modified+1L)
        assertTrue(isStickerOnlyHistoryTransition(original,inserted))
        assertTrue(isStickerOnlyHistoryTransition(inserted,original))
        assertTrue(isStickerOnlyHistoryTransition(inserted,moved))
        assertTrue(isStickerOnlyHistoryTransition(moved,inserted))
        assertTrue(isStickerOnlyHistoryTransition(moved,removed))
        assertTrue(isStickerOnlyHistoryTransition(removed,moved))
        assertFalse(isStickerOnlyHistoryTransition(original,original.copy(modified=original.modified+1L)))
        assertFalse(isStickerOnlyHistoryTransition(original,inserted.copy(body="Actual slash token consumed")))
        assertFalse(isStickerOnlyHistoryTransition(original,inserted.copy(title="Changed title")))
        assertFalse(isStickerOnlyHistoryTransition(original,inserted.copy(pinned=true)))
        assertFalse(isStickerOnlyHistoryTransition(original,inserted.copy(draftId=java.util.UUID.randomUUID().toString())))
        assertFalse(isStickerOnlyHistoryTransition(original,original.copy(body="Actual text undo")))
    }
}
