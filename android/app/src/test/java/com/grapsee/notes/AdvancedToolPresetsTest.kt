package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedToolPresetsTest{
    private fun id(n:Int)="00000000-0000-4000-8000-%012d".format(java.util.Locale.ROOT,n)
    private fun fixture():AdvancedToolPresetState{
        val path=DrawingGeometry.shape("rectangle",GeometryRect(.1,.2,.3,.4))
        val vector=AdvancedVectorPreset(id(1),"Editable shape",GeometryRegion(listOf(path)),AdvancedVectorStyle(fillColor="#E8E1C9",strokeColor="#6B794D",dash=listOf(4.0,2.0),fillOpacity=.6))
        val effect=AdvancedEffectPreset(id(2),"Warm grade",AdvancedEffectStack(AdvancedImageAdjustments(exposure=.5),listOf(AdvancedImageEffect("warm",.4),AdvancedImageEffect("grain",.2))))
        val tools=AdvancedToolSet(id(3),"Actual ink tools",listOf("pencil.graphite","ink.fine","erase.hard"))
        val layout=AdvancedLayoutPreset(id(4),"Focus vector",AdvancedWorkspaceLayout("vector-paths",showLeftPanel=false,showGuides=false))
        return AdvancedToolPresetState(listOf(vector),listOf(effect),listOf(tools),listOf(layout),layout.id,tools.id,mapOf("v" to vector.id,"b" to "advanced.studio-pencil"))
    }
    @Test fun actualPortableRecordsAndShortcutsRoundTripWithNoCloudOrToolMutation(){
        val s=fixture();assertTrue(s.isValid());assertEquals(s,AdvancedToolPresetCodec.decode(AdvancedToolPresetCodec.encode(s)))
        val bytes=AdvancedToolPresetCodec.export(s);assertTrue(bytes.size<AdvancedToolPresetCodec.MAX_BYTES);assertEquals(s,AdvancedToolPresetCodec.importPack(bytes))
        val empty=AdvancedToolPresetState();assertNull(AdvancedToolPresetCodec.importPack(AdvancedToolPresetCodec.export(empty)).shortcuts)
        val restored=AdvancedToolPresetCodec.importPack(bytes);assertEquals(s.vectorPresets[0].region,restored.vectorPresets[0].region);assertEquals(s.effectPresets[0].stack,restored.effectPresets[0].stack);assertEquals("vector-paths",restored.layoutPresets[0].layout.routeId)
    }
    @Test fun invalidKnownRouteToolGeometryAndRecordBoundsAreRejected(){
        val s=fixture();assertFalse(s.copy(toolSets=listOf(s.toolSets[0].copy(toolIds=listOf("imaginary.tool")))).isValid())
        assertFalse(s.copy(layoutPresets=listOf(s.layoutPresets[0].copy(layout=AdvancedWorkspaceLayout("not-a-workspace")))).isValid())
        assertFalse(s.copy(activeLayoutId=id(99)).isValid());assertFalse(s.copy(shortcuts=mapOf("Ctrl+Shift+X" to id(1))).isValid());assertFalse(s.copy(shortcuts=mapOf("x" to "bad target\n")).isValid())
        assertFalse(s.copy(vectorPresets=listOf(s.vectorPresets[0].copy(id=s.effectPresets[0].id))).isValid())
        assertFalse(s.copy(vectorPresets=List(33){i->s.vectorPresets[0].copy(id=id(100+i))}).isValid())
        val invalid=s.vectorPresets[0].copy(region=GeometryRegion(listOf(DrawingGeometry.shape("rectangle",GeometryRect(4.0,4.0,.5,.5)))))
        assertFalse(invalid.isValid());assertThrows(IllegalArgumentException::class.java){AdvancedToolPresetCodec.export(s.copy(vectorPresets=listOf(invalid)))}
    }
    @Test fun invalidFormatVersionTrailingAndOversizeRejectedAndIndependentWireFixtureAccepted(){
        val s=fixture();val bytes=AdvancedToolPresetCodec.export(s)
        assertThrows(Exception::class.java){AdvancedToolPresetCodec.importPack((bytes.toString(Charsets.UTF_8)+"junk").toByteArray())}
        assertThrows(Exception::class.java){AdvancedToolPresetCodec.importPack(bytes.toString(Charsets.UTF_8).replace("\"schemaVersion\":1","\"schemaVersion\":2").toByteArray())}
        assertThrows(Exception::class.java){AdvancedToolPresetCodec.importPack(ByteArray(AdvancedToolPresetCodec.MAX_BYTES+1))}
        assertThrows(Exception::class.java){AdvancedToolPresetCodec.importPack(byteArrayOf(0xc3.toByte(),0x28))}
        val canonical="""{"format":"grapsee.gtoolpack","schemaVersion":1,"state":{"vectorPresets":[],"effectPresets":[],"toolSets":[{"id":"00000000-0000-4000-8000-000000000003","name":"Ink","toolIds":["ink.fine","erase.hard"]}],"layoutPresets":[{"id":"00000000-0000-4000-8000-000000000004","name":"Focus","layout":{"routeId":"guides","showLeftPanel":true,"showRightPanel":false,"showBottomBar":true,"showGuides":true}}],"activeLayoutId":"00000000-0000-4000-8000-000000000004","activeToolSetId":"00000000-0000-4000-8000-000000000003","shortcuts":{"i":"00000000-0000-4000-8000-000000000003"}}}"""
        val wire=AdvancedToolPresetCodec.importPack(canonical.toByteArray());assertEquals(listOf("ink.fine","erase.hard"),wire.toolSets.single().toolIds);assertFalse(wire.layoutPresets.single().layout.showRightPanel);assertEquals(id(3),wire.shortcuts?.get("i"))
    }
    @Test fun strictPortableWireGrammarAndExactTypesRejectMalformedOrAmbiguousPacks(){
        val canonical="""{"format":"grapsee.gtoolpack","schemaVersion":1,"state":{"vectorPresets":[{"id":"00000000-0000-4000-8000-000000000001","name":"Curve ✦","region":{"contours":[{"closed":true,"nodes":[{"point":{"x":0.1,"y":0.2},"mode":"corner"},{"point":{"x":0.6,"y":0.2},"incoming":{"x":0.4,"y":0.1},"mode":"smooth"},{"point":{"x":0.6,"y":0.7},"mode":"corner"}]}]},"style":{"fillColor":"#E8E1C9","strokeColor":null,"strokeWidth":2,"opacity":1,"lineCap":"round","lineJoin":"round","dash":[],"shapeLabel":"Path","fillOpacity":0.8,"strokeOpacity":1}}],"effectPresets":[{"id":"00000000-0000-4000-8000-000000000002","name":"Tone","stack":{"adjustments":{"exposure":0.5,"contrast":0,"highlights":0,"shadows":0,"saturation":0,"temperature":0,"tint":0,"clarity":0,"detail":0},"effects":[{"effectId":"grain","amount":0.25}]}}],"toolSets":[{"id":"00000000-0000-4000-8000-000000000003","name":"Ink","toolIds":["ink.fine","erase.hard"]}],"layoutPresets":[{"id":"00000000-0000-4000-8000-000000000004","name":"Focus","layout":{"routeId":"guides","showLeftPanel":true,"showRightPanel":false,"showBottomBar":true,"showGuides":true}}],"shortcuts":{"v":"00000000-0000-4000-8000-000000000001"}}}"""
        fun read(s:String)=AdvancedToolPresetCodec.importPack(s.toByteArray(Charsets.UTF_8))
        val valid=read(canonical);assertEquals("Curve ✦",valid.vectorPresets.single().name);assertEquals(GeometryPoint(.4,.1),valid.vectorPresets.single().region.contours.single().nodes[1].incoming);assertNull(valid.vectorPresets.single().style.strokeColor)
        assertEquals(.25,valid.effectPresets.single().stack.effects.single().amount,1e-9);assertFalse(valid.layoutPresets.single().layout.showRightPanel)
        // Both platforms accept Unicode and an explicit or omitted nil style field.
        assertEquals(valid,read(canonical.replace("\"strokeColor\":null,","")));assertEquals(valid,read(canonical.replace("Curve ✦","Curve \\u2726")))
        val invalid=listOf(
            canonical.replace("\"schemaVersion\":1","\"schemaVersion\":1,\"schemaVersion\":1"),
            canonical.replace("\"schemaVersion\":1","\"schemaVersion\":1,\"schemaVersi\\u006fn\":1"),
            canonical.replace("\"schemaVersion\":1","\"schemaVersion\":01"),
            canonical.replace("\"schemaVersion\":1","\"schemaVersion\":\"1\""),
            canonical.replace("\"schemaVersion\":1","\"schemaVersion\":1/*comment*/"),
            canonical.replace("\"format\"","'format'"),
            canonical.replace("\"strokeWidth\":2","\"strokeWidth\":\"2\""),
            canonical.replace("\"x\":0.1","\"x\":\"0.1\""),
            canonical.replace("\"showRightPanel\":false","\"showRightPanel\":\"false\""),
            canonical.replace("\"name\":\"Ink\"","\"name\":73"),
            canonical.replace("\"incoming\":{\"x\":0.4,\"y\":0.1}","\"incoming\":\"invalid\""),
            canonical.replace("Curve ✦","Curve \\uD800"),
            canonical.dropLast(1)+",\"extension\":"+"[".repeat(42)+"0"+"]".repeat(42)+"}",
            canonical.dropLast(1)+",}",canonical.replace("\"exposure\":0.5","\"exposure\":1e9999")
        )
        invalid.forEachIndexed{i,bad->assertThrows("Malformed/ambiguous fixture $i",Exception::class.java){read(bad)}}
    }

}
