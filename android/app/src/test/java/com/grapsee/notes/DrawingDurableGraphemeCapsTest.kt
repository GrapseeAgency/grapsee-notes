package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class DrawingDurableGraphemeCapsTest {
    // Existing actual red-pixel fixture from DrawingEngineTest.
    private val redPixel="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
    private fun reopen(engine:DrawingEngine)=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document).toByteArray(Charsets.UTF_8))

    @Test fun actualTitleLayerFrameAndGroupExistingCapsNeverPersistBrokenUnicode(){
        val e=DrawingEngine();val original=e.document
        val titlePrefix="t".repeat(239)
        assertTrue(e.setTitle(titlePrefix+"🌊 tail"));assertEquals(titlePrefix,e.document.title)
        val layerPrefix="l".repeat(119)
        assertTrue(e.addLayer(layerPrefix+"🇧🇩 tail"));assertEquals(layerPrefix,e.document.activeLayer.name)
        assertTrue(e.setLayer(e.document.activeLayerId,name=layerPrefix+"e\u0301 tail"));assertEquals(layerPrefix,e.document.activeLayer.name)
        assertTrue(e.setLayerGroup(e.document.activeLayerId,layerPrefix+"ক্\u09b7 tail"));assertEquals(layerPrefix,e.document.activeLayer.group)
        assertTrue(e.addFrame(layerPrefix+"👩‍👧‍👦 tail"));assertEquals(layerPrefix,e.document.activeFrame.name)
        val exact="f".repeat(118)+"🌊"
        assertTrue(e.setFrameName(exact+" tail"));assertEquals(exact,e.document.activeFrame.name)
        assertEquals(e.document,reopen(e));assertTrue(e.undo());assertEquals(layerPrefix,e.document.activeFrame.name)
        assertTrue(e.redo());assertEquals(exact,e.document.activeFrame.name);assertEquals(e.document,reopen(e))
        assertEquals(original.frames.first().layers.first(),e.document.frames.first().layers.first())
    }

    @Test fun newlyDerivedFolderPathKeepsCompleteClusterAndOldValidStoredGroupIsNotRewritten(){
        val parent=AdvancedLayerFolder(name="p".repeat(116));val child=AdvancedLayerFolder(name="e\u0301 child",parentId=parent.id)
        val folders=listOf(parent,child);val pathPrefix=parent.name+" / "
        // A previously valid text file may have ended after the base letter,
        // without a dangling surrogate. It must still load exactly as saved.
        val oldGroup=pathPrefix+"e"
        val layer=DrawingLayer(name="Old layer",folderId=child.id,group=oldGroup)
        val frame=DrawingFrame(layers=listOf(layer),layerFolders=folders)
        val original=DrawingDocument(frames=listOf(frame));assertTrue(original.isValid())
        val raw=DrawingDocumentCodec.encode(original)
        assertEquals(original,DrawingDocumentCodec.decode(raw));assertEquals(raw,DrawingDocumentCodec.encode(DrawingDocumentCodec.decode(raw)))
        val engine=DrawingEngine(original)
        assertTrue(engine.addAdvancedLayer("New layer",child.id))
        assertEquals(pathPrefix,engine.document.activeLayer.group)
        assertEquals(oldGroup,engine.document.activeFrame.layers.single{it.id==layer.id}.group)
        assertEquals(engine.document,reopen(engine));assertTrue(engine.undo());assertEquals(original,engine.document)
    }

    @Test fun actualAssetMetadataAndIsolatedExportKeepExactImageBytesWithWholeLabels(){
        val e=DrawingEngine();val prefix="i".repeat(179)
        assertTrue(e.insertAdvancedImage(redPixel,prefix+"🌊 tail","png"))
        val first=e.document.activeLayer.objects.single();assertEquals(prefix,first.advancedAssetName);assertEquals(redPixel,first.imageBase64)
        val short="s".repeat(119)
        assertTrue(e.insertAdvancedImage(redPixel,short+"🌊 tail","png"))
        val before=e.document;val asset=AdvancedImportExportMedia.assets(before).single{it.objectId==before.activeLayer.objects.last().id}
        val isolated=AdvancedImportExportMedia.isolate(before,asset)
        assertEquals(short,isolated.title);assertEquals(redPixel,isolated.activeLayer.objects.single().imageBase64)
        assertEquals(before,e.document);assertEquals(before,reopen(e));assertEquals(isolated,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(isolated)))
    }
}
