package com.grapsee.notes

import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.unit.sp
import org.junit.Assert.*
import org.junit.Test

class ExpandedRichProjectionTest {
    private fun note(body:String,checklist:Boolean=false,runs:List<RichRun> = emptyList()) =
        Note("synthetic-fixture","Test",body,1,checklist=checklist,richVersion=1,runs=runs)

    @Test fun completedTaskKeepsVisiblePlainTextAndCombinedNativeDecorations() {
        val body="- [x] Done"
        val marked=note(body,true,listOf(RichRun(6,10,"underline","true")))
        val checked=expandedRichLineContent(marked,body,0)
        assertTrue(checked.task!!.checked)
        assertEquals("Done",checked.text.text)
        assertEquals(TextDecoration.LineThrough,checked.baseDecoration)
        val marks=checked.text.spanStyles.single().item.textDecoration!!
        assertTrue(marks.contains(TextDecoration.LineThrough))
        assertTrue(marks.contains(TextDecoration.Underline))
        assertEquals(TextDecoration.LineThrough,expandedRichLineContent(note(body,true),body,0).baseDecoration)
        val open="- [ ] Done"
        assertNull(expandedRichLineContent(note(open,true),open,0).baseDecoration)
    }

    @Test fun literalTaskLookingNoteAndEscapedChecklistProseAreNotFalseCheckboxes() {
        val body="- [ ] literal **text**"
        val literal=expandedRichLineContent(note(body),body,0)
        assertNull(literal.task);assertEquals(body,literal.text.text)
        val escaped="\\"+body
        val prose=expandedRichLineContent(note(escaped,true),escaped,0)
        assertNull(prose.task);assertEquals(body,prose.text.text)
    }
    @Test fun onlyExplicitValidatedReadOnlyLinkIsInteractive(){
        val body="Read more";val url="https://example.org/article"
        val linked=note(body,runs=listOf(RichRun(0,body.length,"link",url)))
        val nonInteractive=expandedRichLineContent(linked,body,0)
        assertTrue(nonInteractive.text.getLinkAnnotations(0,body.length).isEmpty())
        val nativeLink=expandedRichLineContent(linked,body,0,openLink={})
        assertEquals(body,nativeLink.text.text)
        assertEquals(url,(nativeLink.text.getLinkAnnotations(0,body.length).single().item as LinkAnnotation.Url).url)
        assertFalse(validRichLink("javascript:alert(1)"))
    }
    @Test fun actualCalloutProjectsLiteralUserContentAndPreservesIndependentMarks(){
        val body="Tip **not markup**"
        val marked=note(body,runs=listOf(RichRun(0,body.length,"callout","true"),
            RichRun(0,body.length,"code-block","true"),RichRun(0,3,"bold","true")))
        val projected=expandedRichLineContent(marked,body,0)
        assertTrue(projected.callout)
        assertEquals(body,projected.text.text)
        assertTrue(projected.text.spanStyles.any{it.item.fontFamily==androidx.compose.ui.text.font.FontFamily.Monospace})
        assertTrue(projected.text.spanStyles.any{it.item.fontWeight==androidx.compose.ui.text.font.FontWeight.Bold})
        assertFalse(expandedRichLineContent(note(body),body,0).callout)
        val empty="\nNext"
        assertTrue(expandedRichLineContent(note(empty,runs=listOf(RichRun(0,1,"callout","true"))),"",0).callout)
    }
    @Test fun referenceDefaultFontScaleDoesNotOverrideExplicitUserSize(){
        val body="Heading"
        val small=10.222222f
        val heading=expandedRichLineContent(note(body,runs=listOf(RichRun(0,body.length,"heading","2"))),body,0,baseSize=small.sp)
        val real=heading.text.spanStyles.single().item.fontSize.value
        assertEquals(small*1.58f,real,0.01f)
        val explicit=expandedRichLineContent(note(body,runs=listOf(RichRun(0,body.length,"heading","2"),RichRun(0,body.length,"size","29"))),body,0,baseSize=small.sp)
        assertEquals(29f,explicit.text.spanStyles.single().item.fontSize.value,0.01f)
    }

    @Test fun readOnlyRichLinesSweepRetainsExactRangesAcrossUnicodeAndLongDocuments(){
        val body=(0 until 180).joinToString("\n"){"Paragraph "+it+" 🪶 — বাংলা author text"}
        var offset=0
        val runs=body.split('\n').flatMapIndexed{index,line->
            val start=offset;val end=start+line.length;offset=end+1
            listOf(RichRun(start,end,"bold","true"),RichRun(start,minOf(end+1,body.length),"list",if(index%2==0)"bullet" else "numbered"))
        }
        val projected=projectReadOnlyRichLines(body,runs)
        assertEquals(180,projected.size)
        for(line in projected){
            assertEquals(body.substring(line.start,line.start+line.text.length),line.text)
            val exact=runs.filter{it.start<line.end&&it.end>line.start}
            assertEquals(exact.toSet(),line.runs.toSet())
        }
        val blank=projectReadOnlyRichLines("a\n\nb\n",listOf(RichRun(2,3,"callout","true")))
        assertEquals(listOf("a","","b",""),blank.map{it.text})
        assertEquals("callout",blank[1].runs.single().key)
        assertTrue(blank.last().runs.isEmpty())
    }
}
