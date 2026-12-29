package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class GrapseeAppearancePreferenceTest {
    @Test fun paperIsDefaultButExplicitLegacyIsRetained() {
        assertEquals(GrapseeAppearanceStyle.Paper, GrapseeAppearanceStyle.fromStored(null))
        assertEquals(GrapseeAppearanceStyle.Paper, GrapseeAppearanceStyle.fromStored("unknown"))
        assertEquals(GrapseeAppearanceStyle.Legacy, GrapseeAppearanceStyle.fromStored("legacy"))
        for (style in GrapseeAppearanceStyle.entries) {
            assertEquals(style, GrapseeAppearanceStyle.fromStored(style.storedValue))
        }
    }
    @Test fun manualModeTakesPrecedenceAndSystemFollowsBothStates() {
        assertEquals(GrapseeAppearanceMode.System, GrapseeAppearanceMode.fromStored(null))
        assertEquals(GrapseeAppearanceMode.System, GrapseeAppearanceMode.fromStored("unknown"))
        assertTrue(GrapseeAppearanceMode.System.resolveDark(true))
        assertFalse(GrapseeAppearanceMode.System.resolveDark(false))
        assertTrue(GrapseeAppearanceMode.Dark.resolveDark(false))
        assertTrue(GrapseeAppearanceMode.Dark.resolveDark(true))
        assertFalse(GrapseeAppearanceMode.Light.resolveDark(true))
        assertFalse(GrapseeAppearanceMode.Light.resolveDark(false))
        for (mode in GrapseeAppearanceMode.entries) {
            assertEquals(mode, GrapseeAppearanceMode.fromStored(mode.storedValue))
        }
    }
}
