package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject

class AdvancedStudioPresetLibraryTest{
    private fun source():Pair<DrawingEngine,String>{
        val source=DrawingEngine(DrawingDocument(width=1024,height=640))
        assertTrue(source.selectAdvancedBrush("advanced.studio-pencil"))
        val brush=source.advancedBrushState.selectedProfile.settings
        assertTrue(source.updateAdvancedBrushSettings(brush.copy(size=31.0)))
        assertTrue(source.saveAdvancedBrush("বসন্তের কালি"))
        val id=source.advancedBrushState.selectedId
        assertTrue(source.createAdvancedBrushCollection("Ink shelf",listOf(id,"advanced.studio-pencil")))
        assertTrue(source.toggleAdvancedToolPresetFavorite(id));assertTrue(source.setAdvancedToolPresetTags(id,listOf("বাংলা","Ink")))
        assertTrue(source.setAdvancedToolPresetShortcut(id,"k"))
        assertTrue(source.saveAdvancedToolSet("Geometry",listOf("shape.rectangle","shape.ellipse")))
        val saved=source.advancedBrushState.selectedProfile.settings
        assertTrue(source.updateAdvancedBrushSettings(saved.copy(size=50.0)))
        return source to id
    }
    @Test fun actualNamedDefinitionsTransferAcrossDrawingsWithStableLinksAndNoArtworkHistoryMutation(){
        val (source,id)=source();val library=source.captureAdvancedStudioPresetLibrary()
        assertEquals(null,library.brushes.draftSettings);assertTrue(library.brushes.recent.isEmpty())
        assertEquals(31.0,library.brushes.custom.single().settings.size,0.0)
        val recovered=AdvancedStudioPresetLibrary.decode(library.encoded());assertEquals(library,recovered)
        val target=DrawingEngine(DrawingDocument(width=2560,height=1600))
        assertTrue(target.selectAdvancedBrush("advanced.studio-pencil"));val current=target.advancedBrushState
        val beforeArtwork=target.document.frames;assertFalse(target.canUndo)
        assertTrue(target.installAdvancedStudioPresetLibrary(recovered));assertEquals(beforeArtwork,target.document.frames);assertFalse(target.canUndo)
        assertEquals(current.selectedId,target.advancedBrushState.selectedId);assertEquals(current.draftSettings,target.advancedBrushState.draftSettings)
        assertEquals(id,target.advancedBrushState.custom.single().id);assertEquals(listOf("বাংলা","Ink"),target.advancedToolPresetTags(id))
        assertTrue(target.isAdvancedToolPresetFavorite(id));assertEquals(id,target.advancedToolPresetState.shortcuts?.get("k"))
        assertTrue(target.advancedBrushState.collections.single().brushIds.contains(id))
        assertTrue(target.applyAdvancedShortcut("k"));assertEquals(31.0,target.advancedBrushState.selectedProfile.settings.size,0.0)
        assertTrue(target.installAdvancedStudioPresetLibrary(recovered));assertEquals(1,target.advancedBrushState.custom.size)
    }
    @Test fun conflictingSavedRecordOrShortcutLeavesBothLibrariesAndDestinationUnchanged(){
        val (source,id)=source();val library=source.captureAdvancedStudioPresetLibrary()
        val conflicting=library.copy(brushes=library.brushes.copy(custom=listOf(library.brushes.custom.single().copy(name="Different"))))
        assertThrows(IllegalArgumentException::class.java){library.merging(conflicting)}
        val target=DrawingEngine();assertTrue(target.setAdvancedToolPresetShortcut("advanced.studio-pencil","k"));val before=target.document
        assertFalse(target.installAdvancedStudioPresetLibrary(library));assertEquals(before,target.document)
        assertTrue(target.setAdvancedToolPresetShortcut("advanced.studio-pencil",null));assertTrue(target.installAdvancedStudioPresetLibrary(library))
        assertEquals(id,target.advancedBrushState.custom.single().id)
        val installed=target.document;assertFalse(target.installAdvancedStudioPresetLibrary(conflicting));assertEquals(installed,target.document)
    }
    @Test fun malformedNestedValuesMissingTargetAndOversizedPackRejected(){
        val (source,id)=source();val library=source.captureAdvancedStudioPresetLibrary()
        val wire=JSONObject(String(library.encoded(),Charsets.UTF_8))
        wire.getJSONObject("brushes").getJSONArray("custom").getJSONObject(0).getJSONObject("settings").put("size","31")
        assertThrows(IllegalArgumentException::class.java){AdvancedStudioPresetLibrary.decode(wire.toString().toByteArray())}
        val missing=library.copy(brushes=library.brushes.copy(custom=emptyList(),favorites=emptyList(),collections=emptyList()))
        assertFalse(missing.isValid());assertThrows(IllegalArgumentException::class.java){missing.encoded()}
        assertThrows(IllegalArgumentException::class.java){AdvancedStudioPresetLibrary.decode(ByteArray(AdvancedStudioPresetLibrary.MAX_BYTES+1))}
        assertFalse(library.copy(tools=library.tools.copy(tags=mapOf(id to listOf("same","SAME")))).isValid())
    }
    @Test fun preparedLibraryRejectsStaleSourceAndCommitsWithoutOrphaningArtworkUndo(){
        val (source,id)=source();val library=source.captureAdvancedStudioPresetLibrary()
        val target=DrawingEngine();val stale=AdvancedStudioPresetInstall.prepare(target.document,library)
        assertTrue(target.addLayer("Artist change"));val art=target.document
        assertFalse(target.applyAdvancedStudioPresetInstall(stale));assertEquals(art,target.document)
        val current=AdvancedStudioPresetInstall.prepare(target.document,library);assertTrue(target.applyAdvancedStudioPresetInstall(current))
        assertEquals(id,target.advancedBrushState.custom.single().id);assertFalse(target.applyAdvancedStudioPresetInstall(current))
        assertTrue(target.undo());assertEquals(1,target.document.activeFrame.layers.size);assertEquals(id,target.advancedBrushState.custom.single().id)
    }
}
