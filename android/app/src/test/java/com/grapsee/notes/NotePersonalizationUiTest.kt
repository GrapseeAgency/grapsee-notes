package com.grapsee.notes

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.sp
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.DataInputStream
import java.io.File

class NotePersonalizationUiTest {
    private fun source()=File("src/main/assets/note-personalization.json").readText()
    @Test fun actualSharedCatalogContainsTwentyDistinctCoversThemesAndEditableTemplates(){
        val catalog=parseNotePersonalizationCatalog(source())
        assertEquals((0..19).toList(),catalog.covers.map{it.index})
        assertEquals((0..19).toList(),catalog.themes.map{it.index})
        assertEquals(20,catalog.templates.size)
        assertEquals(20,catalog.templates.map{it.id}.distinct().size)
        assertTrue(catalog.templates.all(::validNoteTemplate))
        assertTrue(catalog.templates.any{it.checklist})
        assertTrue(catalog.templates.any{!it.checklist})
        assertTrue(catalog.templates.any{it.runs.any{r->r.key=="heading"}})
        for(theme in catalog.themes)for(dark in listOf(false,true)){
            val p=if(dark)theme.dark else theme.light
            val actual=noteWritingColors(theme,dark,false,null,null)
            assertEquals(writerSpanColor(p.background),actual.background)
            assertTrue(noteContrast(actual.ink,actual.background)>=4.5f)
            assertTrue(noteContrast(actual.muted,actual.background)>=4.5f)
            assertTrue(noteContrast(actual.accent,actual.background)>=4.5f)
            assertTrue(actual.customBackground)
        }
    }
    @Test fun defaultArtworkAndIndependentPaperPenSelectionsAreRealColors(){
        assertEquals(Color(0xfffdf1df),noteWritingColors(null,false,false,null,null).background)
        assertEquals(Color(0xff17221d),noteWritingColors(null,true,false,null,null).background)
        assertEquals(Color(0xff141315),noteWritingColors(null,true,true,null,null).background)
        val theme=parseNotePersonalizationCatalog(source()).themes[17]
        val chosen=noteWritingColors(theme,false,false,"#261C11","#ECCB87")
        assertEquals(Color(0xff261c11),chosen.background)
        assertEquals(Color(0xffeccb87),chosen.pen)
        assertTrue(noteContrast(chosen.ink,chosen.background)>=4.5f)
        val midtone=noteWritingColors(null,false,false,"#777777",null)
        assertTrue(noteContrast(midtone.ink,midtone.background)>=4.5f)
        assertTrue(noteContrast(midtone.muted,midtone.background)>=4.5f)
        assertTrue(noteContrast(midtone.accent,midtone.background)>=4.5f)
        val penOnly=noteWritingColors(null,false,false,null,"#234567")
        assertFalse(penOnly.customBackground)
        assertEquals(Color(0xfffdf1df),penOnly.background)
        assertEquals(Color(0xff234567),penOnly.pen)
        val text="Arafat writes"
        val rich=styledWriting(text,0,listOf(RichRun(0,6,"lead-word","true")),16.sp).value
        assertEquals(text,rich.text)
        assertTrue(rich.spanStyles.single().item.fontSize.value>16f)
        assertEquals(6,rich.spanStyles.single().end)
    }
    @Test fun largeCoverDecodingUsesStablePixelBucketsWithoutUndersizingCrop(){
        assertEquals(4,coverDecodeSample(768,450,176,104))
        assertEquals(2,coverDecodeSample(768,450,380,220))
        assertEquals(1,coverDecodeSample(768,450,512,300))
        assertEquals(1,coverDecodeSample(768,450,1000,900))
        assertEquals(8,coverDecodeSample(768,450,1,1))
        assertEquals(2,coverDecodeSample(768,450,176,150))
    }
    @Test fun everyActualAdditionalCoverResourceHasTheSourceDimensionsUsedForSampling(){
        val folder=File("src/main/res/drawable-nodpi")
        for(index in 10..19)for(mode in listOf("light","dark")){
            val file=folder.resolve(mode+"_expand_thumb_"+index+".png")
            assertTrue("Missing actual cover: "+file.name,file.isFile)
            DataInputStream(file.inputStream().buffered()).use{input->
                val signature=ByteArray(8)
                input.readFully(signature)
                assertArrayEquals(file.name,byteArrayOf(0x89.toByte(),0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a),signature)
                assertEquals(file.name,13,input.readInt()) // IHDR data length
                assertEquals(file.name,0x49484452,input.readInt()) // IHDR chunk
                assertEquals(file.name,newCoverSourceWidth,input.readInt())
                assertEquals(file.name,newCoverSourceHeight,input.readInt())
            }
        }
    }
    @Test fun malformedCatalogFailsClosedRatherThanManufacturingChoices(){
        val root=JSONObject(source())
        root.getJSONArray("themes").getJSONObject(0).getJSONObject("dark").put("background","not a color")
        assertThrows(IllegalArgumentException::class.java){parseNotePersonalizationCatalog(root.toString())}
    }
}
