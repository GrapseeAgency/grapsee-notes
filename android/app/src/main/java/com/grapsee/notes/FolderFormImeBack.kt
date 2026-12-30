package com.grapsee.notes

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

/** Only an actual focused editor on this specific folder form can consume an
 * app-delivered Back as an IME dismissal. A focused hardware-keyboard field,
 * or a clean second Back after the IME is gone, retains normal navigation. */
internal fun folderFormBackDismissesIme(
    editorFocused:Boolean, nativeImeVisible:Boolean, nativeImeBottom:Int,
    composeImeBottom:Int, renderedImeBottom:Int
):Boolean=editorFocused&&(nativeImeVisible||nativeImeBottom>0||composeImeBottom>0||renderedImeBottom>0)

@Composable internal fun folderFormImeBackAction(editorFocused:()->Boolean,hideIme:()->Unit):()->Boolean{
    val view=LocalView.current
    val density=LocalDensity.current
    val ime=WindowInsets.ime
    val renderedImeBottom=ime.getBottom(density)
    return {
        // Query the live native root at dispatch; the most recently composed
        // inset remains evidence of a keyboard in the same rendered form
        // while Android changes the native insets during this Back event.
        val root=ViewCompat.getRootWindowInsets(view)
        val type=WindowInsetsCompat.Type.ime()
        val dismiss=folderFormBackDismissesIme(editorFocused(),root?.isVisible(type)==true,
            root?.getInsets(type)?.bottom?:0,ime.getBottom(density),renderedImeBottom)
        if(dismiss)hideIme()
        dismiss
    }
}
