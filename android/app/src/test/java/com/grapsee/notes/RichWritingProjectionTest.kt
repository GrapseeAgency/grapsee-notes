package com.grapsee.notes

import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.sp
import org.junit.Assert.*
import org.junit.Test

class RichWritingProjectionTest {
    @Test fun actualChecklistActionTargetCannotRetargetAfterARealStructuralEdit(){
        val original="- [ ] First\n- [ ] Second"
        val target=ChecklistActionTarget(original,1)
        assertTrue(target.stillMatches(original))
        assertFalse(target.stillMatches("- [ ] First\n- [ ] New task\n- [ ] Second"))
        assertFalse(target.stillMatches("- [ ] First\n- [ ] Changed"))
        assertFalse(ChecklistActionTarget("- [ ] ",0).stillMatches("- [ ] "))
    }
    @Test fun adaptiveSaveFaceKeepsWideShortArtAndAnIndependentRealHitArea(){
        val normal=editorSaveGeometry(411f,34f,18f)
        assertEquals(411f*232f/934f,normal.width,.01f)
        assertEquals(411f*68f/934f,normal.height,.01f)
        assertTrue(normal.showLabel)
        assertTrue(normal.hitHeight>=48f&&normal.hitHeight>normal.height)
        val enlarged=editorSaveGeometry(330f,70f,35f)
        assertTrue(enlarged.showLabel)
        assertTrue(enlarged.width>=70f+18f+5f+14f)
        assertTrue(enlarged.width/enlarged.height>=2.199f)
        val giant=editorSaveGeometry(250f,180f,65f)
        assertFalse(giant.showLabel)
        assertTrue(giant.hitHeight>=48f)
        assertTrue(giant.width/giant.height>=2.2f)
    }
    @Test fun selectionMarkCoverageDistinguishesRealAppliedMixedAndUnstyledRanges(){
        val marks=listOf(RichRun(0,3,"bold","true"),RichRun(3,5,"bold","true"),RichRun(7,9,"bold","true"),RichRun(0,9,"italic","true"))
        assertEquals(WriterMarkCoverage.All,writerMarkCoverage(marks,5,0,"bold"))
        assertEquals(WriterMarkCoverage.Mixed,writerMarkCoverage(marks,0,9,"bold"))
        assertEquals(WriterMarkCoverage.None,writerMarkCoverage(marks,5,7,"bold"))
        assertEquals(WriterMarkCoverage.All,writerMarkCoverage(marks,0,9,"italic"))
        assertEquals(WriterMarkCoverage.None,writerMarkCoverage(marks,4,4,"bold"))
        assertEquals(WriterMarkCoverage.None,writerMarkCoverage(marks,0,9,"underline"))
    }

    @Test fun structuralNativeTurnAcceptsOneReturnAndRejectsOldFieldReplays(){
        val first=NativeStructuralInputGate()
        assertFalse(first.claim(false)) // closed input connection
        val body="- [ ] First task"
        assertTrue(first.claim(true))
        val next=checkNotNull(enterRichChecklistTask(body,emptyList(),0,body.length,body.length,"First task"))
        assertEquals("- [ ] First task\n- [ ] ",next.text)
        assertTrue(first.awaitingTransfer)
        assertFalse(first.claim(true)) // duplicated old-field onValueChange
        assertFalse(first.claim(false)) // late delivery after focus left
        assertEquals(2,draftChecklistLines(next.text).size)
        val second=NativeStructuralInputGate()
        assertTrue(second.claim(true)) // real next focused task
        val plain=checkNotNull(enterRichChecklistTask(next.text,next.runs,1,next.text.length,next.text.length,""))
        assertEquals("- [ ] First task\n",plain.text)
        assertFalse(second.claim(true))
        first.newFocus() // actual deliberate later refocus allows another edit
        assertTrue(first.claim(true))
        first.rejected() // model rejected/stale, retry remains possible
        assertTrue(first.claim(true))
    }

    @Test fun repeatedTextNativeInsertionUsesActualCaretRatherThanLastEqualCharacter(){
        val old=TextFieldValue("aaaa",TextRange(1))
        val new=TextFieldValue("aaaaa",TextRange(2))
        assertEquals(NativeWriterEdit(1,1),nativeWriterEdit(old,new))
        val deleting=TextFieldValue("aaa",TextRange(0))
        assertEquals(NativeWriterEdit(0,1),nativeWriterEdit(old,deleting))
        assertEquals(NativeWriterEdit(1,2),nativeWriterEdit(old,deleting.copy(selection=TextRange(1))))
    }
    @Test fun actualSelectionAndImeMarkedRangeArePreservedWhenStringsAreAmbiguous(){
        val replacing=TextFieldValue("aaaa",TextRange(1,3))
        assertEquals(NativeWriterEdit(1,3),nativeWriterEdit(replacing,TextFieldValue("aaa",TextRange(2))))
        val marked=TextFieldValue("aaaa",TextRange(3),composition=TextRange(1,3))
        assertEquals(NativeWriterEdit(1,3),nativeWriterEdit(marked,TextFieldValue("aaaaa",TextRange(4),composition=TextRange(1,4))))
        val unrelated=TextFieldValue("other",TextRange(2))
        assertNull(nativeWriterEdit(TextFieldValue("word",TextRange(0)),unrelated))
    }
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
    @Test fun paperDefaultHeadingsFollowStationeryScaleAndPreserveExplicitSizesAndLegacyProjection(){
        val text="January release\nBefore we ship"
        val split=text.indexOf('\n')+1
        val runs=listOf(RichRun(0,split-1,"heading","1"),RichRun(split,text.length,"heading","2"))
        val paper=styledWriting(text,0,runs,15.3.sp,paperHeadings=true)
        assertEquals(text,paper.value.text)
        assertEquals(19f,paper.value.spanStyles.first().item.fontSize.value,.001f)
        assertEquals(18f,paper.value.spanStyles.last().item.fontSize.value,.001f)
        assertTrue(paper.value.spanStyles.all{it.item.fontWeight==FontWeight.Bold})
        val legacy=styledWriting(text,0,runs,15.3.sp)
        assertEquals(27.54f,legacy.value.spanStyles.first().item.fontSize.value,.001f)
        assertTrue(paper.value.paragraphStyles.first().item.lineHeight.value<legacy.value.paragraphStyles.first().item.lineHeight.value)
        val explicit=styledWriting(text,0,runs+RichRun(0,7,"size","42"),15.3.sp,paperHeadings=true)
        assertEquals(42.sp,explicit.value.spanStyles.first().item.fontSize)
        assertEquals(19f,explicit.value.spanStyles[1].item.fontSize.value,.001f)
        assertTrue(explicit.value.paragraphStyles.first().item.lineHeight.value>=42f)
    }
    @Test fun inlineCodeIsVisiblyDifferentFromMonospaceAndHonorsExplicitHighlight(){
        fun background(marks:List<RichRun>)=styledWriting("word",0,marks,16.sp).value.spanStyles.single().item.background
        val code=RichRun(0,4,"code","true")
        assertNotEquals(background(listOf(code)),background(listOf(RichRun(0,4,"font","mono"))))
        assertEquals(writerSpanColor("#FDE68A"),background(listOf(code,RichRun(0,4,"highlight","#FDE68A"))))
    }
    @Test fun linksAreRealStyledRangesButOnlyReadOnlyDetailMakesThemInteractive(){
        val body="Read this"
        val marks=listOf(RichRun(5,9,"link","https://example.com/docs"))
        val edit=styledWriting(body,0,marks,16.sp)
        assertEquals(body,edit.value.text)
        assertTrue(edit.value.spanStyles.single().item.textDecoration!!.contains(androidx.compose.ui.text.style.TextDecoration.Underline))
        assertTrue(edit.value.getLinkAnnotations(0,body.length).isEmpty())
        val links=styledWriting(body,0,marks,16.sp,interactiveLinks=true).value.getLinkAnnotations(0,body.length)
        assertEquals("https://example.com/docs",(links.single().item as androidx.compose.ui.text.LinkAnnotation.Url).url)
        assertEquals(5,links.single().start);assertEquals(9,links.single().end)
        assertTrue(styledWriting(body,0,listOf(RichRun(0,4,"link","javascript:alert(1)")),16.sp,interactiveLinks=true).value.getLinkAnnotations(0,body.length).isEmpty())
    }
    @Test fun trueCodeBlocksGroupWrappedParagraphsAndIndentBothFirstAndRestLines(){
        val body="first\nsecond\nthird"
        val runs=listOf(RichRun(0,13,"code-block","true"),RichRun(0,13,"indent","2"))
        val styled=styledWriting(body,0,runs,16.sp)
        assertEquals(body,styled.value.text)
        assertEquals(listOf(WriterBlock(0,13,2)),styled.blocks)
        assertEquals(androidx.compose.ui.text.font.FontFamily.Monospace,styled.value.spanStyles.single().item.fontFamily)
        assertTrue(styled.value.paragraphStyles.all{p->p.item.textIndent?.firstLine==46.sp&&p.item.textIndent?.restLine==46.sp})
        assertTrue(styledWriting(body,0,listOf(RichRun(0,5,"code","true")),16.sp).blocks.isEmpty())
    }
    @Test fun quoteAndNestedNumberingBothRemainVisibleAndFitCompactLargeText(){
        val body="First\nNested\nThird"
        val marks=listOf(RichRun(0,body.length,"list","numbered"),RichRun(0,body.length,"quote","true"),
            RichRun(6,13,"indent","4"),RichRun(6,13,"code-block","true"))
        val styled=styledWriting(body,0,marks,24.sp,availableWidthSp=120f)
        assertEquals(6,styled.gutters.size)
        assertEquals(listOf(1,1,2),styled.gutters.filter{it.kind=="numbered"}.map{it.ordinal})
        assertTrue(styled.gutters.filter{it.kind=="quote"}.all{it.slot==0})
        assertTrue(styled.gutters.filter{it.kind=="numbered"}.all{it.slot==1})
        assertTrue(styled.value.paragraphStyles.all{it.item.textIndent!!.firstLine.value<=120f*.52f+.01f})
        assertTrue(styled.blocks.single().indentSp<72f)
    }
    @Test fun numberedListRestoresParentCounterAfterNestedRowsAndResetsAfterProse(){
        val counter=WriterListCounter()
        assertEquals(listOf(1,1,2,1,2,1,0,1),listOf(0,1,1,2,0,1,-1,0).map{level->counter.next(if(level<0)null else "numbered",level)})
    }
    @Test fun introductoryFieldKeepsItsIdentityAcrossFirstCharacterAndDeletion(){
        val before=checklistWriterEntries("- [ ] ",true)
        val after=checklistWriterEntries("A\n- [ ] ",true)
        val cleared=checklistWriterEntries("\n- [ ] ",true)
        assertEquals("checklist-intro",before.first().id)
        assertEquals(before.first(),after.first())
        assertEquals(after.first(),cleared.first())
        assertEquals(listOf("checklist-intro","checklist-task-1"),after.map{it.id})
    }
    @Test fun realBlankAndCheckedTasksNeverBecomeUnremovableAdderRows(){
        val body="- [ ] first\n- [ ] \n- [x] \nPlain paragraph"
        val rows=taskAnchors(body)
        assertTrue(rows.last().virtual)
        assertTrue(checklistAdder(rows.last(),rows))
        assertEquals(listOf(0,1,2),checklistRealRows(rows).map{it.line})
        assertTrue(rows[2].task.checked)
        val trailing=taskAnchors("- [x] ")
        assertEquals(listOf(0),checklistRealRows(trailing).map{it.line})
        assertTrue(trailing.last().virtual)
        val safeBlank=taskAnchors("- [ ] real\n- [ ] ")
        assertFalse(safeBlank.last().virtual)
        assertTrue(checklistAdder(safeBlank.last(),safeBlank))
        assertEquals(listOf(0),checklistRealRows(safeBlank).map{it.line})
    }
    @Test fun unlinkAppearsOnlyForActualOverlappingOrSurvivingLink(){
        val links=listOf(RichRun(0,4,"link","https://example.com"))
        assertTrue(canRemoveWriterLink(links,2,2))
        assertTrue(canRemoveWriterLink(links,4,4))
        assertFalse(canRemoveWriterLink(links,5,5))
        assertFalse(canRemoveWriterLink(links,4,6))
        assertTrue(canRemoveWriterLink(links,3,7))
        assertTrue(canRemoveWriterLink(links,12,12,4,12))
        val tokenOnly=listOf(RichRun(4,12,"link","https://example.com"))
        assertFalse(canRemoveWriterLink(tokenOnly,12,12,4,12))
    }
    @Test fun calloutIsRealContinuousMaterialAndDoesNotSuppressCodeQuoteOrNestedList(){
        val body="First\nNested\nThird"
        val marks=listOf(RichRun(0,body.length,"callout","true"),RichRun(0,body.length,"list","numbered"),RichRun(0,body.length,"quote","true"),
            RichRun(6,13,"indent","4"),RichRun(6,13,"code-block","true"))
        val style=styledWriting(body,0,marks,24.sp,availableWidthSp=120f)
        assertEquals(body,style.value.text)
        assertEquals(9,style.gutters.size)
        assertEquals(listOf(1,1,2),style.gutters.filter{it.kind=="numbered"}.map{it.ordinal})
        assertTrue(style.gutters.filter{it.kind=="callout"}.all{it.slot==0})
        assertTrue(style.gutters.filter{it.kind=="quote"}.all{it.slot==1})
        assertTrue(style.gutters.filter{it.kind=="numbered"}.all{it.slot==2})
        assertTrue(style.blocks.any{it.kind=="callout"&&it.start==0})
        assertTrue(style.blocks.any{it.kind=="code"&&it.start==6&&it.end==13})
        assertTrue(style.value.spanStyles.any{it.start==6&&it.end==13&&it.item.fontFamily==androidx.compose.ui.text.font.FontFamily.Monospace})
        assertTrue(style.value.paragraphStyles.all{it.item.textIndent!!.firstLine.value<=120f*.52f+.01f})
    }
    @Test fun sparseStylesAcrossLongPlainGapsRetainExactParagraphAndListSemantics(){
        val gap=(0 until 600).joinToString("\n"){"Plain text row "+it}
        val body="Heading\n"+gap+"\nOne\nTwo\n"+gap+"\nThree\n"+gap
        val one=body.indexOf("\nOne\n")+1
        val three=body.indexOf("\nThree\n")+1
        val headingEnd=body.indexOf('\n')+1
        val marks=listOf(RichRun(0,headingEnd,"heading","2"),RichRun(one,one+"One\nTwo\n".length,"list","numbered"),
            RichRun(three,three+"Three\n".length,"list","numbered"))
        val result=styledWriting(body,0,marks,16.sp)
        assertEquals(body,result.value.text)
        assertEquals(listOf(one,one+4,three),result.gutters.map{it.start})
        assertEquals(listOf(1,2,1),result.gutters.map{it.ordinal})
        assertEquals(listOf(0,one,one+4,three),result.value.paragraphStyles.map{it.start})
        assertTrue(result.blocks.isEmpty())
        val onlyInline=styledWriting(body,0,listOf(RichRun(0,7,"bold","true")),16.sp)
        assertEquals(body,onlyInline.value.text)
        assertTrue(onlyInline.value.paragraphStyles.isEmpty())
        assertTrue(onlyInline.gutters.isEmpty())
        assertEquals(7,onlyInline.value.spanStyles.single().end)
    }
    @Test fun slashIsLocalAndNeverRewritesTypedText(){
        val good="আগে /heading 2"
        assertEquals("heading 2",writingSlash(good,TextRange(good.length),true)?.query)
        for(s in listOf("https://example.org/a","a/b","one / next","one /path?","12/24"))
            assertNull(s,writingSlash(s,TextRange(s.length),false))
        assertNull(writingSlash("/bold",TextRange(1,4),false))
    }
}
