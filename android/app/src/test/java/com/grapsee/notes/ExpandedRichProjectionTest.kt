package com.grapsee.notes

import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.LinkAnnotation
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
}
