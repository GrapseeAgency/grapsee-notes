package com.grapsee.notes

import java.util.Locale

/** The same ordered, contextual projection drives visible tiles and hardware selection. */
internal data class WriterItem(val id:String,val label:String,val group:String,val key:String="",val value:String="")
internal data class WriterPaletteSection(val title:String,val items:List<WriterItem>)

internal fun writerPaletteGroup(item:WriterItem):String=when {
    item.id in setOf("note-cover","note-theme")->"Personalize"
    item.id=="insert-template"->"Templates"
    item.id.startsWith("insert-") && item.id !in setOf("insert-checklist","insert-paragraph") -> "Media"
    item.key in setOf("heading","list","quote","callout","code-block") ||
        item.id in setOf("insert-checklist","insert-paragraph") -> "Basic blocks"
    item.key in setOf("align","indent") -> "Paragraph layout"
    item.key=="font" -> "Fonts"
    item.key=="size" -> "Text size"
    item.key=="color" -> "Text color"
    item.key=="highlight" -> "Highlight"
    else -> "Text style"
}

private val writerPaletteOrder=listOf("Personalize","Basic blocks","Templates","Text style","Paragraph layout","Fonts","Text size","Text color","Highlight","Media")
private val wordsPattern=Regex("[^\\p{L}\\p{N}]+")
private fun normalizeWriterQuery(value:String)=value.lowercase(Locale.ROOT).replace(wordsPattern," ").trim()
private fun writerAliases(item:WriterItem):String=when(item.key){
    "lead-word"->"opening lead first word enlarged drop cap"
    "bold"->"strong emphasis"
    "italic"->"italics emphasis slanted"
    "underline"->"underlined"
    "strike"->"strikethrough crossed out strike through"
    "code"->"inline code monospace"
    "heading"->"h${item.value} title heading level ${item.value}"
    "list"->if(item.value=="bullet")"unordered bulleted bullet list" else "ordered numbered number list"
    "quote"->"blockquote quotation"
    "callout"->"notice tip info highlighted block"
    "code-block"->"pre code block monospace block programming"
    "indent"->"nest indentation left margin"
    "align"->"alignment justify text alignment"
    "font"->"typeface font family"
    "size"->"${item.value}pt ${item.value}sp font size text size"
    "color"->"colour foreground text color"
    "highlight"->"background marker highlight colour"
    "link"->if(item.id=="remove-link")"unlink remove hyperlink" else "hyperlink url web address"
    "clear"->"plain text reset remove formatting normal"
    else->when(item.id){
        "note-cover"->"custom cover artwork personal illustration gallery"
        "note-theme"->"paper background pen color palette appearance personalize theme"
        "insert-template"->"template layout ready to edit meeting planner journal"
        "insert-checklist"->"check box checkbox todo to do list task"
        "insert-paragraph"->"text paragraph after task"
        "insert-attachment"->"document file paperclip attachment"
        "insert-image"->"photo picture image"
        "insert-sticker"->"sticker decorative stationery art illustration cat marine"
        "insert-scan"->"camera document scanner"
        "insert-voice"->"audio microphone sound voice recording"
        else->""
    }
}

/** Exact id/label first, then prefixes, then all words. Stable registry order breaks ties.
 * Sections are ordered by their best result in search; blank browse is thematic order.
 * Do not manufacture commands or drop the 208 actual color variants. */
internal fun writerPaletteSections(items:List<WriterItem>,query:String):List<WriterPaletteSection>{
    val q=normalizeWriterQuery(query)
    val tokens=q.split(' ').filter(String::isNotEmpty)
    val ranked=items.mapIndexedNotNull{index,item->
        val id=normalizeWriterQuery(item.id)
        val label=normalizeWriterQuery(item.label)
        val group=writerPaletteGroup(item)
        val aliases=normalizeWriterQuery(writerAliases(item))
        val source=normalizeWriterQuery("${item.id} ${item.label} ${item.group} $group $aliases")
        val sourceWords=source.split(' ')
        if(tokens.isNotEmpty()&&!tokens.all{token->sourceWords.any{it.startsWith(token)}})null
        else Triple(item,index,when{
            q.isEmpty()->0
            id==q || label==q -> 0
            id.startsWith(q) || label.startsWith(q)->1
            aliases.contains(q) || sourceWords.any{it==q}->2
            else->3
        })
    }.sortedWith(compareBy<Triple<WriterItem,Int,Int>>{it.third}.thenBy{it.second})
    val grouped=ranked.groupBy{writerPaletteGroup(it.first)}
    val order=if(q.isEmpty())writerPaletteOrder else grouped.keys.toList()
    return order.mapNotNull{group->grouped[group]?.let{WriterPaletteSection(group,it.map{entry->entry.first})}}
}

internal enum class WriterPreview { Bold, Italic, Underline, Strike, InlineCode, Font, Size, Heading, Align, Bullet, Numbered, Quote, Indent, CodeBlock, Callout, Color, Highlight, Link, Reset, Checklist, Paragraph, File, Image, Scan, Voice, LeadWord, Template, Cover, Theme }

internal fun writerPreview(item:WriterItem):WriterPreview=when(item.key){
    "lead-word"->WriterPreview.LeadWord
    "bold"->WriterPreview.Bold;"italic"->WriterPreview.Italic;"underline"->WriterPreview.Underline;"strike"->WriterPreview.Strike
    "code"->WriterPreview.InlineCode;"font"->WriterPreview.Font;"size"->WriterPreview.Size;"heading"->WriterPreview.Heading
    "align"->WriterPreview.Align;"list"->if(item.value=="numbered")WriterPreview.Numbered else WriterPreview.Bullet
    "quote"->WriterPreview.Quote;"indent"->if(item.value.isEmpty())WriterPreview.Reset else WriterPreview.Indent
    "code-block"->WriterPreview.CodeBlock;"callout"->WriterPreview.Callout;"color"->WriterPreview.Color;"highlight"->WriterPreview.Highlight
    "link"->WriterPreview.Link;"clear"->WriterPreview.Reset
    else->when(item.id){
        "note-cover"->WriterPreview.Cover
        "note-theme"->WriterPreview.Theme
        "insert-template"->WriterPreview.Template
        "insert-checklist"->WriterPreview.Checklist;"insert-paragraph"->WriterPreview.Paragraph
        "insert-attachment"->WriterPreview.File;"insert-image","insert-sticker"->WriterPreview.Image;"insert-scan"->WriterPreview.Scan
        "insert-voice"->WriterPreview.Voice;else->error("No genuine preview mapping for ${item.id}")
    }
}

internal fun writerPaletteColumns(widthDp:Float,fontScale:Float)=if(widthDp>=300f&&fontScale<=1.25f)2 else 1
