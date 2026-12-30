package com.grapsee.notes

import androidx.compose.ui.unit.dp
import org.junit.Assert.*
import org.junit.Test

class PaperTransferRailMeasureTest {
    @Test fun exactTransferViewportKeepsTrueSelectedTargetAndRealScrollLane(){
        // Actual d5c body y124..837 at density2.25, i.e. 316.9dp.
        val height=(713f/2.25f).dp
        assertTrue(paperPinTransferWorkspaces(true,"workspaces",height))
        assertTrue(height-48.dp>=48.dp)
        assertTrue(height-48.dp<288.dp)
        assertFalse(paperPinTransferWorkspaces(true,"workspaces",336.dp))
        assertFalse(paperPinTransferWorkspaces(true,"typography",height))
        assertFalse(paperPinTransferWorkspaces(false,"workspaces",height))
        assertFalse(paperPinTransferWorkspaces(true,"workspaces",95.dp))
    }
}
