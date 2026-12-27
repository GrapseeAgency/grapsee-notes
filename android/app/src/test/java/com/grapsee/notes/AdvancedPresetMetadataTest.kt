package com.grapsee.notes
import org.json.JSONObject
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test
class AdvancedPresetMetadataTest{
    @Test fun userTagsFavoritesSearchDuplicateDeleteRoundtrip(){
        val e=DrawingEngine();assertTrue(e.saveAdvancedToolSet("Sketch kit",listOf("ink.fine","pencil.graphite")));val id=e.advancedToolPresetState.toolSets.single().id
        assertFalse(e.setAdvancedToolPresetTags("unknown",listOf("Ink")));assertFalse(e.toggleAdvancedToolPresetFavorite("unknown"))
        assertTrue(e.setAdvancedToolPresetTags(id,listOf(" Ink ","বাংলা")));assertEquals(listOf("Ink","বাংলা"),e.advancedToolPresetTags(id));assertEquals(setOf(id),e.advancedToolPresetIdsMatchingTag("iNK"));assertTrue(id in e.advancedToolPresetIdsMatchingTag(""))
        val before=e.document;assertFalse(e.setAdvancedToolPresetTags(id,listOf("INK","ink")));assertFalse(e.setAdvancedToolPresetTags(id,listOf("x".repeat(49))));assertEquals(before,e.document)
        assertTrue(e.toggleAdvancedToolPresetFavorite(id));assertTrue(e.isAdvancedToolPresetFavorite(id));assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)))
        val imported=DrawingEngine();assertTrue(imported.importAdvancedToolPresets(e.exportAdvancedToolPresets()));assertEquals(e.advancedToolPresetState,imported.advancedToolPresetState)
        assertTrue(imported.duplicateAdvancedToolPreset(id,"Sketch spare"));val copy=imported.advancedToolPresetState.toolSets.last().id
        assertEquals(imported.advancedToolPresetTags(id),imported.advancedToolPresetTags(copy));assertFalse(imported.isAdvancedToolPresetFavorite(copy));assertTrue(imported.deleteAdvancedToolPreset(id));assertTrue(imported.advancedToolPresetTags(id).isEmpty());assertFalse(imported.isAdvancedToolPresetFavorite(id));assertEquals(setOf(copy),imported.advancedToolPresetIdsMatchingTag("ink"))
        val brush="advanced.studio-pencil";assertTrue(imported.setAdvancedToolPresetTags(brush,listOf("Graphite")));val was=imported.isAdvancedToolPresetFavorite(brush);assertTrue(imported.toggleAdvancedToolPresetFavorite(brush));assertEquals(!was,imported.isAdvancedToolPresetFavorite(brush))
    }
    @Test fun strictPortableMetadataAndSafeUnion(){
        val e=DrawingEngine();assertTrue(e.saveAdvancedToolSet("Tools",listOf("ink.fine")));val id=e.advancedToolPresetState.toolSets.single().id
        assertTrue(e.setAdvancedToolPresetTags(id,listOf("Ink")));val exported=e.exportAdvancedToolPresets();val other=DrawingEngine();assertTrue(other.importAdvancedToolPresets(exported));assertTrue(other.setAdvancedToolPresetTags(id,listOf("Other")));assertTrue(other.importAdvancedToolPresets(exported));assertEquals(listOf("Other","Ink"),other.advancedToolPresetTags(id))
        fun malformed(field:String,value:Any):ByteArray{val root=JSONObject(String(exported,Charsets.UTF_8));root.getJSONObject("state").put(field,value);return root.toString().toByteArray(Charsets.UTF_8)}
        assertTrue(runCatching{AdvancedToolPresetCodec.importPack(malformed("tags",JSONObject().put(id,JSONArray().put(7))))}.isFailure)
        assertTrue(runCatching{AdvancedToolPresetCodec.importPack(malformed("tags",JSONObject().put(id,JSONArray().put("Ink").put("INK"))))}.isFailure)
        assertTrue(runCatching{AdvancedToolPresetCodec.importPack(malformed("favorites",JSONArray().put("missing")))}.isFailure)
        val before=other.document;assertFalse(other.importAdvancedToolPresets(malformed("tags",JSONObject().put("missing",JSONArray().put("Ink")))));assertEquals(before,other.document)
    }
}
