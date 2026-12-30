package com.grapsee.notes

import androidx.compose.ui.unit.dp
import org.junit.Assert.*
import org.junit.Test

class PaperTypographyInspectorTest{
    @Test fun exactRegularMeasuredViewportCanFitFiveIndependentControls(){
        val metrics=paperSplitMeasure(880.dp,true)
        val inset=paperTypographyInspectorPadding(metrics,true,true)
        assertEquals(15.dp,inset)
        assertTrue(metrics.inspectorWidth-inset*2>=240.dp)
    }
    @Test fun neverSqueezesCompactLargeTypeOrAnotherWorkspace(){
        val narrow=paperSplitMeasure(800.dp,true)
        assertEquals(narrow.horizontalPadding,paperTypographyInspectorPadding(narrow,true,true))
        val compact=paperSplitMeasure(500.dp,false)
        assertEquals(compact.horizontalPadding,paperTypographyInspectorPadding(compact,false,true))
        val regular=paperSplitMeasure(880.dp,true)
        assertEquals(regular.horizontalPadding,paperTypographyInspectorPadding(regular,true,false))
    }
}
