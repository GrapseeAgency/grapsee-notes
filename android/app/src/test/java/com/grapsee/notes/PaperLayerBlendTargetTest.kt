package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperLayerBlendTargetTest {
    private fun current(e:DrawingEngine)=LayerOpacityTarget(e.document.activeFrameId,e.document.activeLayerId,false)

    @Test fun aRealChoiceCommitsOneHistoryEntryWithoutReusingThePopup(){
        val e=DrawingEngine()
        assertTrue(e.setTitle("Earlier edit"))
        val before=e.document
        val target=current(e)
        val picker=requireNotNull(e.captureLayerBlendEdit(target))
        assertTrue(e.applyLayerBlendEdit(picker,target,"multiply"))
        assertEquals("multiply",e.document.activeLayer.blendMode)
        assertFalse(e.applyLayerBlendEdit(picker,target,"screen"))
        assertTrue(e.undo());assertEquals(before,e.document)
        assertTrue(e.undo());assertFalse(e.canUndo)
        assertTrue(e.redo());assertEquals(before,e.document)
        assertTrue(e.redo());assertEquals("multiply",e.document.activeLayer.blendMode)
    }

    @Test fun selectingAnotherLayerOrFrameNeverRetargetsAnOldChoice(){
        val e=DrawingEngine()
        val first=e.document.activeLayerId
        assertTrue(e.addLayer("Other"))
        val target=current(e)
        val picker=requireNotNull(e.captureLayerBlendEdit(target))
        assertTrue(e.selectLayer(first))
        val selected=e.document
        assertFalse(e.applyLayerBlendEdit(picker,current(e),"multiply"))
        assertFalse(e.applyLayerBlendEdit(picker,target,"multiply"))
        assertSame(selected,e.document)
        assertTrue(e.document.activeFrame.layers.all{it.blendMode=="normal"})
        val secondPicker=requireNotNull(e.captureLayerBlendEdit(current(e)))
        assertTrue(e.addFrame("Other frame"))
        val frame=e.document
        assertFalse(e.applyLayerBlendEdit(secondPicker,current(e),"screen"))
        assertSame(frame,e.document)
    }

    @Test fun exactGroupChoiceIsBoundToGroupSelectionAndDocumentOwner(){
        val e=DrawingEngine()
        assertTrue(e.createLayerFolder("First",moveActiveLayer=false))
        assertTrue(e.createLayerFolder("Second",moveActiveLayer=false))
        val doc=e.document
        val (first,second)=doc.activeFrame.layerFolders.orEmpty()
        val firstTarget=LayerOpacityTarget(doc.activeFrameId,first.id,true)
        val secondTarget=LayerOpacityTarget(doc.activeFrameId,second.id,true)
        val stale=requireNotNull(e.captureLayerBlendEdit(firstTarget))
        assertFalse(e.applyLayerBlendEdit(stale,secondTarget,"multiply"))
        assertFalse("A rejected popup is also single-use",e.applyLayerBlendEdit(stale,firstTarget,"multiply"))
        assertSame(doc,e.document)
        val foreign=DrawingEngine(doc)
        val ownerBound=requireNotNull(e.captureLayerBlendEdit(firstTarget))
        assertFalse(foreign.applyLayerBlendEdit(ownerBound,firstTarget,"multiply"))
        assertSame(doc,foreign.document)
        val correct=requireNotNull(e.captureLayerBlendEdit(secondTarget))
        assertTrue(e.applyLayerBlendEdit(correct,secondTarget,"screen"))
        assertEquals("normal",e.document.activeFrame.layerFolders.orEmpty().first{it.id==first.id}.blendMode)
        assertEquals("screen",e.document.activeFrame.layerFolders.orEmpty().first{it.id==second.id}.blendMode)
        assertEquals("normal",e.document.activeLayer.blendMode)
        assertTrue(e.undo());assertEquals(doc,e.document)
    }

    @Test fun documentChangesAndLocksRejectOldPopupWithoutLosingNewEdit(){
        val e=DrawingEngine()
        val target=current(e)
        val picker=requireNotNull(e.captureLayerBlendEdit(target))
        assertTrue(e.setTitle("New edit"))
        val newEdit=e.document
        assertFalse(e.applyLayerBlendEdit(picker,target,"overlay"))
        assertSame(newEdit,e.document)
        val beforeLock=requireNotNull(e.captureLayerBlendEdit(target))
        assertTrue(e.setLayer(target.id,locked=true))
        val locked=e.document
        assertFalse(e.applyLayerBlendEdit(beforeLock,target,"multiply"))
        assertNull(e.captureLayerBlendEdit(target))
        assertSame(locked,e.document)
    }
}
