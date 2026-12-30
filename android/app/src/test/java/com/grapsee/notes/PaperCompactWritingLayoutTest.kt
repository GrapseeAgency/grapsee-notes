package com.grapsee.notes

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
    @Test fun compactBodyNeverShrinksBelowAccessibleWritingHeightAndLegacyFormulaUnchanged(){
        assertEquals(90.dp,paperEditorBodyMinimum(140.dp,true))
        assertEquals(90.dp,paperEditorBodyMinimum(140.dp,false))
        assertEquals(14.dp,paperEditorMetaFooterGap(140.dp,false))
    }
}
