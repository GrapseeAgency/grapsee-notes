package com.grapsee.notes

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf

/** Design family and OS appearance mode are independent preferences. Unknown
 * or absent values fall back safely; notebook contents and per-note themes
 * never participate in app appearance decisions. */
internal enum class GrapseeAppearanceStyle(val storedValue: String) {
    Paper("paper"), Legacy("legacy");

    companion object {
        fun fromStored(value: String?): GrapseeAppearanceStyle =
            entries.firstOrNull { it.storedValue == value } ?: Paper
    }
}

internal enum class GrapseeAppearanceMode(val storedValue: String) {
    System("system"), Light("light"), Dark("dark");

    fun resolveDark(systemDark: Boolean): Boolean = when (this) {
        System -> systemDark
        Light -> false
        Dark -> true
    }

    companion object {
        fun fromStored(value: String?): GrapseeAppearanceMode =
            entries.firstOrNull { it.storedValue == value } ?: System
    }
}

/** Root sets this only once per composition; previews and isolated existing
 * controls fall back to the system preference rather than assuming light. */
internal val LocalNotesDark = staticCompositionLocalOf<Boolean?> { null }

@Composable
internal fun notesDarkTheme(): Boolean = LocalNotesDark.current ?: isSystemInDarkTheme()
