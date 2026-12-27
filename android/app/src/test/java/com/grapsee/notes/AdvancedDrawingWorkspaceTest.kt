package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject

class AdvancedDrawingWorkspaceTest {
    @Test fun allEighteenExactLandscapeWorkspaceRoutesAreUniqueAndBounded() {
        val ids=listOf("brush-library","brush-editor","colour-studio","layers","selection","shapes","vector-paths","transform",
            "guides","canvas-paper","typography","materials","effects","diagrams","stylus","animation","import-export","presets")
        assertEquals(ids,AdvancedDrawingPage.entries.map{it.id})
        for(p in AdvancedDrawingPage.entries)assertEquals(p,AdvancedDrawingPage.fromId(p.id))
        assertNull(AdvancedDrawingPage.fromId("invented"))
        assertEquals(AdvancedDrawingPage.Materials,AdvancedDrawingPage.forCategory("materials"))
        assertEquals(AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.forCategory("pencils"))
        assertEquals(ids.takeLast(4),AdvancedDrawingPage.entries.filter{it.modern}.map{it.id})
        assertEquals(AdvancedDrawingPage.entries.flatMap{it.categoryIds}.size,AdvancedDrawingPage.entries.flatMap{it.categoryIds}.distinct().size)
    }
    @Test fun exactSrgbAndHsbConversionsWithInvalidInputRejection() {
        assertEquals("#FF0000",AdvancedColourMath.fromHSB(0.0,1.0,1.0))
        assertEquals("#00FF00",AdvancedColourMath.fromHSB(120.0,1.0,1.0))
        assertEquals("#0000FF",AdvancedColourMath.fromHSB(240.0,1.0,1.0))
        assertEquals("#FF0000",AdvancedColourMath.fromHSB(360.0,1.0,1.0))
        assertEquals("#808080",AdvancedColourMath.fromHSB(120.0,0.0,.5))
        assertEquals(AdvancedRgb(226,156,58),AdvancedColourMath.fromHex("e29c3a"))
        assertNull(AdvancedColourMath.fromRGB(256,0,0));assertNull(AdvancedColourMath.fromHex("#GG0000"))
        assertNull(AdvancedColourMath.fromHSB(Double.NaN,1.0,1.0));assertNull(AdvancedColourMath.fromHSB(361.0,1.0,1.0))
        for(r in 0..255 step 17)for(g in 0..255 step 51)for(b in 0..255 step 85){
            val s=requireNotNull(AdvancedColourMath.fromRGB(r,g,b));val h=requireNotNull(AdvancedColourMath.toHSB(s))
            assertEquals(s,AdvancedColourMath.fromHSB(h.hue,h.saturation,h.brightness))
        }
    }
    @Test fun genuineHarmoniesAndDeterministicDistinctStyleVariants() {
        val seed="#E29C3A"
        val modes=AdvancedColourMath.harmonyModes.map{mode->AdvancedColourMath.harmony(seed,mode,2)}
        assertTrue(modes.all{it.size==5&&it.contains(seed)&&it.distinct().size==5})
        assertEquals(5,modes.distinct().size)
        assertTrue(AdvancedColourMath.harmony(seed,"no-such-mode").isEmpty())
        val styles=AdvancedColourMath.generatorStyles.map{style->AdvancedColourMath.generatedPalette(seed,style,2)}
        assertTrue(styles.all{it.size==5&&it.distinct().size==5})
        assertEquals(6,styles.distinct().size)
        for(style in AdvancedColourMath.generatorStyles){
            val a=AdvancedColourMath.generatedPalette(seed,style,1)
            assertEquals(a,AdvancedColourMath.generatedPalette(seed,style,1));assertNotEquals(a,AdvancedColourMath.generatedPalette(seed,style,3))
        }
        assertTrue(AdvancedColourMath.libraryPalettes.all{it.isValid()})
    }
    @Test fun actualSavedPaletteAndRecentStateRoundTripAndBounds() {
        val empty=AdvancedColourState()
        assertTrue(empty.savedPalettes.isEmpty()&&empty.recentColors.isEmpty())
        val state=requireNotNull(empty.adding("নিজস্ব রঙ",listOf("e29c3a","#657D5A"),"local-bengali"))
            .recording("#E29C3A").recording("#657D5A").recording("e29c3a")
        assertEquals(listOf("#E29C3A","#657D5A"),state.recentColors)
        assertEquals("local-bengali",state.activePaletteId)
        assertTrue(state.isValid())
        val decoded=AdvancedColourCodec.decode(JSONObject(AdvancedColourCodec.encode(state).toString()))
        assertEquals(state,decoded)
        assertNull(state.adding("duplicate colors",listOf("#123456","#123456")))
        assertNull(state.adding("bad",listOf("#123456","not color")))
        val removed=requireNotNull(decoded.removing("local-bengali"))
        assertEquals(empty.savedPalettes,removed.savedPalettes);assertNull(removed.activePaletteId)
        var recents=empty
        for(i in 0..30)recents=recents.recording(requireNotNull(AdvancedColourMath.fromRGB(i,50,100)))
        assertEquals(24,recents.recentColors.size);assertEquals("#1E3264",recents.recentColors.first())
        assertTrue(recents.isValid())
    }
    @Test fun actualPrintDimensionsRejectUnsupportedLargeCanvasWithoutResampling() {
        assertEquals(AdvancedPaperDimensions(3508,2480),AdvancedPaperPresets.fromId("a4",300))
        assertNull(AdvancedPaperPresets.fromId("a3",300))
        assertEquals(AdvancedPaperDimensions(2480,1754),AdvancedPaperPresets.fromId("a3",150))
        assertEquals(AdvancedPaperDimensions(1920,1080),AdvancedPaperPresets.fromId("16:9",300))
        assertNull(AdvancedPaperPresets.fromId("custom",300))
        assertNull(AdvancedPaperPresets.fromMillimetres(Double.POSITIVE_INFINITY,210.0,300))
        assertNull(AdvancedPaperPresets.fromMillimetres(297.0,210.0,0))
    }
    @Test fun eightDistinctActualMaterialsAreRepeatableOpaqueAndBounded() {
        val tiles=AdvancedPaperSurface.entries.map{surface->
            val a=requireNotNull(AdvancedPaperTexture.tileArgb(surface.id,"#D6C3A0",64))
            val b=requireNotNull(AdvancedPaperTexture.tileArgb(surface.id,"#D6C3A0",64))
            assertArrayEquals(a,b);assertEquals(4096,a.size);assertTrue(a.all{it ushr 24==255})
            a
        }
        assertTrue(tiles[0].all{it==0xFFD6C3A0.toInt()})
        assertTrue(tiles.drop(1).all{it.distinct().size>5})
        assertEquals(8,tiles.map{it.contentHashCode()}.distinct().size)
        assertNull(AdvancedPaperTexture.tileArgb("fake","#D6C3A0"))
        assertNull(AdvancedPaperTexture.tileArgb("linen","invalid"))
        assertNull(AdvancedPaperTexture.tileArgb("linen","#D6C3A0",1024))
    }
}
