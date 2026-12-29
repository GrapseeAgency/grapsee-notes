package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperLayerOpacityGestureTest {
    private fun target(engine:DrawingEngine)=LayerOpacityTarget(engine.document.activeFrameId,engine.document.activeLayerId,false)

    @Test fun manyPreviewTicksCommitExactlyOneUndoAndPreservePriorHistory(){
        val e=DrawingEngine()
        val initial=e.document
        assertTrue(e.setTitle("Previous actual edit"))
        val baseline=e.document
        val t=target(e)
        val edit=requireNotNull(e.beginLayerOpacityEdit(t))
        for(i in 0..100){
            val opacity=i/100.0
            assertTrue(e.previewLayerOpacity(edit,opacity))
            assertSame("Preview must not become persisted content",baseline,e.document)
            assertEquals(opacity,e.displayDocument.activeLayer.opacity,0.0)
            assertEquals(opacity,e.layerOpacityPreviewValue(t)!!,0.0)
        }
        assertTrue(e.previewLayerOpacity(edit,.37))
        assertTrue(e.finishLayerOpacityEdit(edit))
        assertEquals(.37,e.document.activeLayer.opacity,0.0)
        assertNull(e.layerOpacityPreviewValue(t))
        assertTrue(e.undo());assertEquals(baseline,e.document)
        assertTrue("Earlier history must remain",e.undo());assertEquals(initial,e.document)
        assertFalse(e.canUndo)
        assertTrue(e.redo());assertEquals(baseline,e.document)
        assertTrue(e.redo());assertEquals(.37,e.document.activeLayer.opacity,0.0)
    }

    @Test fun noChangeCancellationAndStaleSelectionNeverRetarget(){
        val e=DrawingEngine()
        val source=e.document.activeLayerId
        assertTrue(e.addLayer("Other"))
        val other=e.document.activeLayerId
        val prior=e.document
        val t=target(e)
        var edit=requireNotNull(e.beginLayerOpacityEdit(t))
        assertTrue(e.previewLayerOpacity(edit,1.0));assertTrue(e.finishLayerOpacityEdit(edit))
        assertEquals(prior,e.document)
        edit=requireNotNull(e.beginLayerOpacityEdit(t))
        assertTrue(e.previewLayerOpacity(edit,.24));e.cancelLayerOpacityEdit(edit)
        assertSame(prior,e.document);assertEquals(prior,e.displayDocument)
        edit=requireNotNull(e.beginLayerOpacityEdit(t))
        assertTrue(e.previewLayerOpacity(edit,.73));assertTrue(e.selectLayer(source))
        assertFalse(e.previewLayerOpacity(edit,.2));assertFalse(e.finishLayerOpacityEdit(edit))
        assertEquals(source,e.document.activeLayerId)
        assertEquals(1.0,e.document.activeFrame.layers.first{it.id==other}.opacity,0.0)
        assertEquals(1.0,e.document.activeLayer.opacity,0.0)
        assertTrue(e.undo());assertEquals(1,e.document.activeFrame.layers.size)
        assertFalse(e.canUndo)
    }

    @Test fun groupOpacityPreviewIsEditableWithoutChangingChildAndInheritedLockRejects(){
        val e=DrawingEngine()
        assertTrue(e.createLayerFolder("Parent",moveActiveLayer=false))
        val parent=e.document.activeFrame.layerFolders.orEmpty().single().id
        assertTrue(e.createLayerFolder("Child",parentId=parent,moveActiveLayer=true))
        val child=e.document.activeFrame.layerFolders.orEmpty().first{it.name=="Child"}.id
        val before=e.document
        val t=LayerOpacityTarget(before.activeFrameId,child,true)
        val edit=requireNotNull(e.beginLayerOpacityEdit(t))
        assertTrue(e.previewLayerOpacity(edit,.65));assertTrue(e.previewLayerOpacity(edit,.28))
        assertEquals(1.0,e.document.activeFrame.layerFolders.orEmpty().first{it.id==child}.opacity,0.0)
        assertEquals(.28,e.displayDocument.activeFrame.layerFolders.orEmpty().first{it.id==child}.opacity,0.0)
        assertEquals(1.0,e.displayDocument.activeLayer.opacity,0.0)
        assertTrue(e.finishLayerOpacityEdit(edit))
        assertTrue(e.undo());assertEquals(before,e.document)
        assertTrue(e.redo());assertEquals(.28,e.document.activeFrame.layerFolders.orEmpty().first{it.id==child}.opacity,0.0)
        assertTrue(e.setLayerFolder(parent,locked=true))
        assertNull(e.beginLayerOpacityEdit(t))
        assertNull(e.beginLayerOpacityEdit(target(e)))
    }

    @Test fun floatNetZeroRetainsExactDoubleAndExistingRedo(){
        val e=DrawingEngine()
        assertTrue(e.setLayer(e.document.activeLayerId,opacity=.91))
        assertTrue(e.setTitle("Redoable edit"));assertTrue(e.undo())
        val baseline=e.document
        assertTrue(e.canRedo)
        val edit=requireNotNull(e.beginLayerOpacityEdit(target(e)))
        assertTrue(e.previewLayerOpacity(edit,.37));assertTrue(e.previewLayerOpacity(edit,.91f.toDouble()))
        assertSame(baseline,e.displayDocument)
        assertTrue(e.finishLayerOpacityEdit(edit))
        assertSame(baseline,e.document);assertTrue(e.canRedo)
        assertTrue(e.redo());assertEquals("Redoable edit",e.document.title)
    }

    @Test fun staleDocumentMutationRejectsCommitWithoutOverwritingNewArtwork(){
        val e=DrawingEngine()
        val edit=requireNotNull(e.beginLayerOpacityEdit(target(e)))
        assertTrue(e.previewLayerOpacity(edit,.62))
        assertTrue(e.setTitle("Changed during drag"))
        assertFalse(e.finishLayerOpacityEdit(edit));assertEquals(1.0,e.document.activeLayer.opacity,0.0)
        assertEquals("Changed during drag",e.document.title)
        assertTrue(e.undo());assertFalse(e.canUndo)
    }
}
