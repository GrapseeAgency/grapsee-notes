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
}
