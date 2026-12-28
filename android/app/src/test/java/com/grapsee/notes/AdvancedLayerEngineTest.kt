package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedLayerEngineTest{
    private val png="iVBORw0KGgoAAAANSUhEUgAAAIAAAACAAQMAAAD58POIAAAABlBMVEUAAADqMxGfyal7AAAAAnRSTlMA/1uRIrUAAAAaSURBVHjaY2AYBaNgFIyCUTAKRsEooCtgBAAIgQACKtUgXgAAAABJRU5ErkJggg=="
    @Test fun actualNestedFoldersPersistAndGuardEdits(){
        val e=DrawingEngine();val layer=e.document.activeLayerId;assertTrue(e.createLayerFolder("Main Artwork"));val parent=e.document.activeLayer.folderId!!;assertTrue(e.createLayerFolder("Foreground",parent));val child=e.document.activeLayer.folderId!!
        assertTrue(e.setLayerFolder(parent,opacity=.48,blendMode="multiply"));assertEquals("Main Artwork / Foreground",e.document.activeLayer.group);assertEquals(layer,AdvancedLayerTree.nodes(e.document.activeFrame).single().children.single().children.single().layerId)
        assertTrue(e.setLayerFolder(parent,locked=true));assertFalse(e.begin(DrawingPoint(.2,.2)));assertTrue(e.lastError!!.contains("Unlock"));assertFalse(e.removeLayerFolder(child));assertTrue(e.setLayerFolder(parent,locked=false,visible=false));assertFalse(e.begin(DrawingPoint(.2,.2)))
        assertTrue(e.setLayerFolder(parent,visible=true));assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)));assertTrue(e.removeLayerFolder(child));assertEquals(parent,e.document.activeLayer.folderId);assertEquals(layer,e.document.activeLayerId);assertTrue(e.undo());assertEquals(child,e.document.activeLayer.folderId)
        val fs=e.document.activeFrame.layerFolders!!;assertFalse(AdvancedLayerTree.valid(fs.map{if(it.id==parent)it.copy(parentId=child)else it},e.document.activeFrame.layers))
    }
    @Test fun clipAndAlphaLockAreRealHistoryAndSnapshotProperties(){
        val e=DrawingEngine();val base=e.document.activeLayerId;assertFalse(e.setLayerClipping(base,true));assertTrue(e.addLayer("Pigment"));val top=e.document.activeLayerId;assertTrue(e.setLayerClipping(top,true));assertTrue(e.setLayerAlphaLock(top,true));assertTrue(e.selectTool("ink.fine"));assertTrue(e.begin(DrawingPoint(.1,.1)));e.append(DrawingPoint(.8,.8));assertTrue(e.end());assertEquals(true,e.document.activeLayer.objects.single().alphaLocked);assertTrue(e.selectTool("erase.hard"));assertFalse(e.begin(DrawingPoint(.3,.3)));assertTrue(e.lastError!!.contains("Alpha Lock"));assertTrue(e.setLayerAlphaLock(top,false));assertNull(e.document.activeLayer.alphaLock);assertEquals(true,e.document.activeLayer.objects.single().alphaLocked);assertTrue(e.undo());assertEquals(true,e.document.activeLayer.alphaLock)
    }
    @Test fun exactMergePlanAndUndoKeepOtherFramePaper(){
        val e=DrawingEngine(DrawingDocument(width=128,height=128));val original=e.document;assertTrue(e.addFrame("Other"));assertTrue(e.addLayer("Upper"));val before=e.document;val plan=AdvancedLayerTree.mergePlan(before,"down");assertEquals(2,plan.layerIds.size);assertFalse(e.mergeLayers("down",plan.layerIds.reversed(),png));assertEquals(before,e.document);assertTrue(e.mergeLayers("down",plan.layerIds,png));assertEquals(1,e.document.activeFrame.layers.size);assertTrue(e.undo());assertEquals(before,e.document);assertTrue(e.setLayer(e.document.activeLayerId,blendMode="multiply"));assertTrue(runCatching{AdvancedLayerTree.mergePlan(e.document,"visible")}.isFailure);val flatten=AdvancedLayerTree.mergePlan(e.document,"flatten");val previous=e.document;assertTrue(e.mergeLayers("flatten",flatten.layerIds,png));assertEquals(original.frames.first(),e.document.frames.first());assertEquals(previous.transparentPaper,e.document.transparentPaper);assertTrue(e.undo());assertEquals(previous,e.document)
    }
    @Test fun mergeRenderSubsetNeverRetainsStaleTimelineReferences(){
        val e=DrawingEngine(DrawingDocument(width=128,height=128));val retained=e.document.activeLayerId
        assertTrue(e.addLayer("Middle"));assertTrue(e.addLayer("Upper"))
        val initial=AdvancedAnimationState.fromFrame(e.document.activeFrameId)!!
        val state=initial.upsertingKeyframe(initial.activeSceneId,retained,"layer","translation-x",0,.2,"linear")!!
        assertTrue(e.setAdvancedAnimationState(state));val before=e.document
        val plan=AdvancedLayerTree.mergePlan(before,"down");assertFalse(retained in plan.layerIds)
        val subset=AdvancedLayerTree.mergeDocument(before,plan);assertTrue(subset.isValid());assertNull(subset.advancedAnimationState)
        assertEquals(plan.layerIds,subset.activeFrame.layers.map{it.id});assertEquals(before,e.document)
        assertTrue(e.mergeLayers("down",plan.layerIds,png));assertEquals(state,e.document.advancedAnimationState)
        assertTrue(e.undo());assertEquals(before,e.document)
    }
}
