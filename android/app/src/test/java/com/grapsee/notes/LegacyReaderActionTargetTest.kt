package com.grapsee.notes

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LegacyReaderActionTargetTest {
    @Test fun retainedReaderParentCannotCompressNativeActionTarget(){
        // The actual 891px / 2.25dp reference viewport has 396dp width.
        // Its previous retained header measured 28.88889dp in both guests.
        val referenceHeight=396.dp*(68f/934f)
        assertTrue(referenceHeight<48.dp)
        assertEquals(48.dp,legacyReaderActionRowMinimumHeight(referenceHeight))
        assertEquals(48.dp,legacyReaderActionRowMinimumHeight(24.dp))
        assertEquals(60.dp,legacyReaderActionRowMinimumHeight(60.dp))
    }
}
