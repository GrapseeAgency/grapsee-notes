package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class WriterPaletteModelTest {
    private val presets=richCommands.map{WriterItem(it.id,it.label,it.category,it.key,it.value)}
    private val actions=listOf(
        WriterItem("link","Add or edit link","Text style","link"),
        WriterItem("remove-link","Remove link","Text style","link"),
        WriterItem("insert-checklist","Checklist","Insert"),
        WriterItem("insert-paragraph","Paragraph after task","Insert"),
        WriterItem("note-cover","Cover artwork","Personalize"),
        WriterItem("note-theme","Note theme & pen","Personalize"),
        WriterItem("insert-template","Templates","Insert"),
        WriterItem("insert-attachment","Attach file","Insert"),
        WriterItem("insert-image","Image","Insert"),
        WriterItem("insert-scan","Scan with camera","Insert"),
        WriterItem("insert-voice","Record voice","Insert")
    )
    private fun flattened(query:String)=writerPaletteSections(presets+actions,query).flatMap{it.items}
    @Test fun everyRealPresetHasOneCategorizedVisiblePreview(){
        assertEquals(268,presets.size)
        val sections=writerPaletteSections(presets+actions,"")
        assertEquals(listOf("Personalize","Basic blocks","Templates","Text style","Paragraph layout","Fonts","Text size","Text color","Highlight","Media"),sections.map{it.title})
        val all=sections.flatMap{it.items}
        assertEquals(presets.size+actions.size,all.size)
        assertEquals((presets+actions).map{it.id}.toSet(),all.map{it.id}.toSet())
        assertEquals(all.size,all.map{it.id}.distinct().size)
        assertEquals(104,all.count{writerPreview(it)==WriterPreview.Color})
        assertEquals(104,all.count{writerPreview(it)==WriterPreview.Highlight})
        assertEquals(WriterPreview.Callout,writerPreview(all.single{it.id=="callout"}))
        assertEquals(WriterPreview.CodeBlock,writerPreview(all.single{it.id=="code-block"}))
        assertEquals(WriterPreview.InlineCode,writerPreview(all.single{it.id=="code"}))
        assertEquals(WriterPreview.LeadWord,writerPreview(all.single{it.id=="lead-word"}))
        assertEquals(WriterPreview.Template,writerPreview(all.single{it.id=="insert-template"}))
        assertEquals(WriterPreview.Cover,writerPreview(all.single{it.id=="note-cover"}))
        assertEquals(WriterPreview.Theme,writerPreview(all.single{it.id=="note-theme"}))
        assertEquals("note-cover",flattened("custom cover").first().id)
        assertEquals("note-theme",flattened("paper background").first().id)
    }
    @Test fun exactIdsLeadSearchAndAliasesAreUseful(){
        for(item in presets+actions)assertEquals(item.id,flattened(item.id).first().id)
        assertEquals("heading-2",flattened("h2").first().id)
        assertEquals("bold",flattened("strong emphasis").first().id)
        assertEquals("numbered",flattened("ordered list").first().id)
        assertEquals("link",flattened("web address").first().id)
        assertEquals("remove-link",flattened("unlink").first().id)
        assertEquals("insert-image",flattened("photo").first().id)
        assertEquals("callout",flattened("notice").first().id)
        assertTrue(flattened("synced block from external workspace").isEmpty())
    }
    @Test fun exactColorValuesAndFrozenContextRemainUnchanged(){
        val result=flattened("color-2563eb").first()
        assertEquals("color",result.key);assertEquals("#2563EB",result.value)
        val highlight=flattened("highlight-2563eb").first()
        assertEquals("#2563EB",highlight.value);assertNotEquals(result.key,highlight.key)
        assertTrue(writerPaletteSections(presets,"unlink").isEmpty())
        val a=flattened(" BLUE ");val b=flattened("blue")
        assertEquals(a,b)
        assertTrue(a.any{it.key=="color"});assertTrue(a.any{it.key=="highlight"})
    }
    @Test fun adaptiveTilesPreserveLargeTextAndCompactWidths(){
        assertEquals(2,writerPaletteColumns(340f,1f))
        assertEquals(1,writerPaletteColumns(280f,1f))
        assertEquals(1,writerPaletteColumns(420f,1.5f))
    }
}
