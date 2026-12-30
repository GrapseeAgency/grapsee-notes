package com.grapsee.notes

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import org.junit.Assert.*
import org.junit.Test

class PaperCompactWritingLayoutTest {
    @Test fun actualReferenceSafeWidthKeepsOriginalSingleHeaderAndWritingMeasures(){
        val referenceRoom=827.dp
        assertFalse(paperEditorCompactLayout(382.dp,1f))
        assertFalse(paperEditorCompactLayout(370.dp,1.2f))
        assertEquals((referenceRoom*.36f),paperEditorBodyMinimum(referenceRoom,false))
        assertEquals(72.dp,paperEditorMetaFooterGap(referenceRoom,false))
    }
    @Test fun measuredHeaderUsesSecondRowOnlyWhenRealTitleAndTargetsCannotFit(){
        assertFalse(paperEditorHeaderNeedsSplit(382.dp,83.dp,40.dp,true))
        assertTrue(paperEditorHeaderNeedsSplit(306.dp,138.dp,58.dp,false))
        assertTrue(paperEditorHeaderNeedsSplit(340.dp,125.dp,55.dp,false))
        // A genuinely wide device can keep one row with large measured text.
        assertFalse(paperEditorHeaderNeedsSplit(600.dp,170.dp,80.dp,false))
    }
    @Test fun compactAndLargeTextReserveSpaceForActualShortWriting(){
        val compactRoom=515.dp
        assertTrue(paperEditorCompactLayout(306.dp,1.8f))
        assertTrue(paperEditorCompactLayout(326.dp,1f))
        assertTrue(paperEditorCompactLayout(382.dp,1.5f))
        assertEquals(90.dp,paperEditorBodyMinimum(compactRoom,true))
        assertEquals(8.dp,paperEditorMetaFooterGap(compactRoom,true))
        assertTrue(paperEditorBodyMinimum(compactRoom,true)<paperEditorBodyMinimum(compactRoom,false))
        assertTrue(paperEditorMetaFooterGap(compactRoom,true)<paperEditorMetaFooterGap(compactRoom,false))
    }
    @Test fun regularMixedFormattingGapReservesExactlyTwoPhysicalPixelsWithoutShrinkingTargets(){
        listOf(1f,1.5f,2.25f,3f,3.5f).forEach{scale->
            val density=Density(scale)
            with(density){
                val original=paperMixedFormattingSectionGap(density,false)
                val reserved=paperMixedFormattingSectionGap(density,true)
                assertEquals(22.dp,original)
                assertEquals(2,original.roundToPx()-reserved.roundToPx())
                assertTrue(reserved>0.dp)
                // At the actual 360dpi reference this is 50→48px, which
                // leaves the original real 108px checkbox completely intact.
                if(scale==2.25f){
                    assertEquals(50,original.roundToPx())
                    assertEquals(48,reserved.roundToPx())
                    assertEquals(108,48.dp.roundToPx())
                }
            }
        }
    }
    @Test fun compactBodyNeverShrinksBelowAccessibleWritingHeightAndLegacyFormulaUnchanged(){
        assertEquals(90.dp,paperEditorBodyMinimum(140.dp,true))
        assertEquals(90.dp,paperEditorBodyMinimum(140.dp,false))
        assertEquals(14.dp,paperEditorMetaFooterGap(140.dp,false))
    }
}
