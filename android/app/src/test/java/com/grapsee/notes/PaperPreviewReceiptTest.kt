package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperPreviewReceiptTest {
    private fun source():Pair<DrawingDocument,AdvancedAnimationState>{
        val d=paperDrawingDocument(false)
        val state=paperTimelineFromFrames(d)
        return d to state
    }
    @Test fun sameCurrentOwnerAndExactSampleOnly(){
        val (d,state)=source()
        val a=PaperPreviewOwner(d,state,state.activeSceneId)
        val request=PaperPreviewRequest(a,0,true)
        val receipt=PaperPreviewReceipt(request,2,"actual pixels")
        assertEquals("actual pixels",receipt.currentFor(PaperPreviewRequest(PaperPreviewOwner(d,state,state.activeSceneId),0,true),2))
        assertNull(receipt.currentFor(request.copy(timeMs=1),2))
        assertNull(receipt.currentFor(request.copy(onion=false),2))
        assertNull(receipt.currentFor(request.copy(owner=PaperPreviewOwner(d,state,"different-scene")),2))
        assertNull(receipt.currentFor(request,3))
    }
    @Test fun samePersistedIdsAndEqualReplacementCannotReuseOldReceipt(){
        val (d,state)=source()
        val old=PaperPreviewRequest(PaperPreviewOwner(d,state,state.activeSceneId),0,false)
        val receipt=PaperPreviewReceipt(old,0,"old")
        val replacement=d.copy()
        val changed=d.copy(title="Edited drawing")
        assertEquals(d,replacement);assertNotSame(d,replacement);assertEquals(d.id,changed.id)
        assertNull(receipt.currentFor(old.copy(owner=PaperPreviewOwner(replacement,state,state.activeSceneId)),0))
        assertNull(receipt.currentFor(old.copy(owner=PaperPreviewOwner(changed,state,state.activeSceneId)),0))
        val stateReplacement=state.copy()
        assertEquals(state,stateReplacement);assertNotSame(state,stateReplacement)
        assertNull(receipt.currentFor(old.copy(owner=PaperPreviewOwner(d,stateReplacement,state.activeSceneId)),0))
        val changedOnion=checkNotNull(state.settingOnion(0,0,state.onionOpacity))
        assertNull(receipt.currentFor(old.copy(owner=PaperPreviewOwner(d,changedOnion,state.activeSceneId)),0))
        assertTrue(d.isValid());assertTrue(state.isValid());assertNull(d.advancedAnimationState)
    }
    @Test fun thumbnailFrameAndSameIdEditedSourceAreExact(){
        val (d,_)=source()
        val request=PaperThumbnailRequest(d,d.activeFrameId)
        val receipt=PaperCurrentReceipt(request,0,"actual thumbnail")
        assertEquals("actual thumbnail",receipt.currentFor(PaperThumbnailRequest(d,d.activeFrameId),0))
        assertNull(receipt.currentFor(PaperThumbnailRequest(d,"another-frame"),0))
        val replacement=d.copy()
        assertEquals(d,replacement)
        assertNull(receipt.currentFor(PaperThumbnailRequest(replacement,d.activeFrameId),0))
        assertNull(receipt.currentFor(PaperThumbnailRequest(d.copy(title="Edited"),d.activeFrameId),0))
    }
    @Test fun codecRequiresExactResolvedSizeRateAndRetry(){
        val selected=PaperCodecRequest(1920,1080,12)
        val receipt=PaperCurrentReceipt(selected,1,PaperCodecCheck(listOf("mp4")))
        assertEquals(listOf("mp4"),receipt.currentFor(PaperCodecRequest(1920,1080,12),1)?.formats)
        assertNull(receipt.currentFor(selected.copy(width=1280,height=720),1))
        assertNull(receipt.currentFor(selected.copy(fps=24),1))
        assertNull(receipt.currentFor(selected,2))
        val failed=PaperCurrentReceipt(selected,1,PaperCodecCheck(null))
        val unsupported=PaperCurrentReceipt(selected,1,PaperCodecCheck(emptyList()))
        assertNotNull(failed.currentFor(selected,1));assertNull(failed.currentFor(selected,1)?.formats)
        assertEquals(emptyList<String>(),unsupported.currentFor(selected,1)?.formats)
        assertNotEquals(PaperTransferSelection("mp4",1920,12,"all"),PaperTransferSelection("mp4",1920,24,"all"))
        assertNotEquals(PaperTransferSelection("mp4",1920,12,"all"),PaperTransferSelection("mp4",1920,12,"frame"))
    }
    @Test fun transferStillUsesRealActiveFrameAndAnimationUsesTimelineSample(){
        val engine=DrawingEngine(paperDrawingDocument(false))
        val original=engine.document.activeFrameId
        assertTrue(engine.addFrame("Second frame"))
        val second=engine.document.activeFrameId
        assertTrue(engine.selectFrame(original))
        val doc=engine.document
        val originalTimeline=paperTimelineFromFrames(doc)
        val later=originalTimeline.activeScene.clips.single{it.frameId==second}.startMs
        val timeline=checkNotNull(originalTimeline.seeking(later))
        assertTrue(doc.isValid());assertTrue(timeline.isValid())
        val movie=paperTransferPreviewRequest(doc,timeline,"mp4",doc,false)
        val still=paperTransferPreviewRequest(doc,timeline,"png",doc,false)
        assertEquals(later,movie.timeMs);assertNull(movie.staticExport)
        assertEquals(original,still.staticExport?.frameId);assertSame(doc,still.staticExport?.document);assertEquals(0,still.timeMs)
        assertNull(PaperPreviewReceipt(movie,0,"animated pixels").currentFor(still,0))
        assertNull(PaperPreviewReceipt(still,0,"still pixels").currentFor(movie,0))
        assertEquals(movie,paperTransferPreviewRequest(doc,timeline,"mp4",doc,false))
        assertNotEquals(movie,paperTransferPreviewRequest(doc,timeline,"gif",doc,false))
        assertEquals(original,doc.activeFrameId);assertEquals(later,timeline.playheadMs)
    }
    @Test fun stillExactSelectedExportSourceFormatAndTransparencyArePartOfReceipt(){
        val (doc,timeline)=source()
        // A real distinct immutable selected-only projection can retain the
        // same persisted document/frame IDs; that is not the same source.
        val selected=doc.copy(title="Selected asset",transparentPaper=true)
        assertTrue(selected.isValid());assertEquals(doc.id,selected.id)
        val whole=paperTransferPreviewRequest(doc,timeline,"png",doc,true)
        val subset=paperTransferPreviewRequest(doc,timeline,"png",selected,true)
        assertSame(selected,subset.staticExport?.document)
        assertEquals(true,subset.staticExport?.transparent)
        val receipt=PaperPreviewReceipt(subset,0,"selected pixels")
        assertNull(receipt.currentFor(whole,0))
        assertNull(receipt.currentFor(paperTransferPreviewRequest(doc,timeline,"png",selected.copy(),true),0))
        assertNull(receipt.currentFor(paperTransferPreviewRequest(doc,timeline,"png",selected,false),0))
        assertNull(receipt.currentFor(paperTransferPreviewRequest(doc,timeline,"jpg",selected,true),0))
        assertEquals(false,paperTransferPreviewRequest(doc,timeline,"jpg",selected,true).staticExport?.transparent)
        assertEquals(true,paperTransferPreviewRequest(doc,timeline,"gdraw",selected,false).staticExport?.transparent)
        assertEquals("selected pixels",receipt.currentFor(paperTransferPreviewRequest(doc,timeline,"png",selected,true),0))
    }
}
