package com.grapsee.notes

import androidx.compose.ui.unit.dp
import org.junit.Assert.*
import org.junit.Test

class PaperColourInspectorLayoutTest {
    @Test fun roomyColourFitsAllRealNonOverlappingTargetsWithoutShrinkingOtherPages(){
        val normal=paperSplitMeasure(880.dp,true)
        val palette=paperSplitMeasure(880.dp,true,true)
        assertEquals(880*.307f,normal.inspectorWidth.value,.001f)
        assertEquals(19.dp,normal.horizontalPadding);assertEquals(11.dp,normal.verticalPadding)
        assertEquals(296.dp,palette.inspectorWidth)
        assertEquals(288.dp,palette.inspectorWidth-palette.horizontalPadding*2)
        assertEquals(4.dp,palette.verticalPadding)
        assertTrue(880.dp-58.dp-palette.inspectorWidth>=300.dp)
        val small=paperSplitMeasure(620.dp,false,true)
        assertEquals(paperSplitMeasure(620.dp,false),small)
        assertTrue(small.inspectorWidth-small.horizontalPadding*2<288.dp)
    }
}
