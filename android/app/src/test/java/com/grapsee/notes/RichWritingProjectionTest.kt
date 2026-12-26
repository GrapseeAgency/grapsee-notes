package com.grapsee.notes

import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.sp
import org.junit.Assert.*
import org.junit.Test

class RichWritingProjectionTest {
    @Test fun literalPunctuationAndComposedCharactersRemainEditable(){
        val body="**literal** · বাংলা 👋🏽"
        val a=body.indexOf("বাংলা");val b=body.length
        val marks=listOf(RichRun(a,b,"bold","true"),RichRun(a,b,"color","#2563EB"),RichRun(a,b,"underline","true"))
        val projected=styledWriting(body,0,marks,16.sp)
        assertEquals(body,projected.value.text)
        val span=projected.value.spanStyles.single()
        assertEquals(a,span.start);assertEquals(b,span.end);assertEquals(FontWeight.Bold,span.item.fontWeight)
        assertEquals(writerSpanColor("#2563EB"),span.item.color)
    }
    @Test fun checklistFieldProjectsAbsoluteRunsIntoVisibleTextWithoutHiddenMarkers(){
        val body="- [ ] One\n- [x] Two";val start=body.indexOf("Two")
        val r=RichRun(start,start+3,"bold","true")
        val view=styledWriting("Two",start,listOf(r),18.sp)
        assertEquals("Two",view.value.text);assertEquals(0,view.value.spanStyles.single().start)
        assertEquals(3,view.value.spanStyles.single().end)
    }
    @Test fun paragraphsKeepDistinctStylesAndNumberedGuttersWithoutTypingPrefixes(){
        val body="One\nTwo\nThree"
        val rs=listOf(RichRun(0,8,"list","numbered"),RichRun(0,8,"align","right"),RichRun(8,13,"quote","true"),RichRun(8,13,"size","40"))
        val view=styledWriting(body,0,rs,16.sp)
        assertEquals(body,view.value.text)
        assertEquals(listOf("numbered","numbered","quote"),view.gutters.map{it.kind})
        assertEquals(listOf(1,2,0),view.gutters.map{it.ordinal})
        assertEquals(TextAlign.Right,view.value.paragraphStyles.first().item.textAlign)
        assertTrue(view.value.paragraphStyles.last().item.lineHeight.value>=40f)
    }
    @Test fun explicitSmallerSizeOverridesOnlySelectedHeadingCharacters(){
        val writing=styledWriting("Heading",0,listOf(RichRun(0,7,"heading","1"),RichRun(0,2,"size","12")),16.sp).value
        assertEquals("Heading",writing.text)
        val segments=writing.spanStyles
        assertEquals(12.sp,segments.single{it.start==0&&it.end==2}.item.fontSize)
        assertTrue(segments.single{it.start==2&&it.end==7}.item.fontSize.value>16f)
        assertTrue(segments.all{it.item.fontWeight==FontWeight.Bold})
    }
    @Test fun inlineCodeIsVisiblyDifferentFromMonospaceAndHonorsExplicitHighlight(){
        fun background(marks:List<RichRun>)=styledWriting("word",0,marks,16.sp).value.spanStyles.single().item.background
        val code=RichRun(0,4,"code","true")
        assertNotEquals(background(listOf(code)),background(listOf(RichRun(0,4,"font","mono"))))
        assertEquals(writerSpanColor("#FDE68A"),background(listOf(code,RichRun(0,4,"highlight","#FDE68A"))))
    }
    @Test fun slashIsLocalAndNeverRewritesTypedText(){
        val good="আগে /heading 2"
        assertEquals("heading 2",writingSlash(good,TextRange(good.length),true)?.query)
        for(s in listOf("https://example.org/a","a/b","one / next","one /path?","12/24"))
            assertNull(s,writingSlash(s,TextRange(s.length),false))
        assertNull(writingSlash("/bold",TextRange(1,4),false))
    }
}
