package com.grapsee.notes

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FolderFormImeBackTest {
    @Test fun focusedFolderEditorConsumesActualNativeKeyboardBack(){
        assertTrue(folderFormBackDismissesIme(true,true,0,0,0))
        assertTrue(folderFormBackDismissesIme(true,false,673,0,0))
    }
    @Test fun inFlightInsetsDoNotDiscardTheFocusedForm(){
        assertTrue(folderFormBackDismissesIme(true,false,0,673,0))
        assertTrue(folderFormBackDismissesIme(true,false,0,0,673))
    }
    @Test fun unrelatedKeyboardCannotInterceptNormalFormBack(){
        assertFalse(folderFormBackDismissesIme(false,true,673,673,673))
    }
    @Test fun cleanBackAndHardwareKeyboardRetainNavigation(){
        assertFalse(folderFormBackDismissesIme(true,false,0,0,0))
        assertFalse(folderFormBackDismissesIme(false,false,0,0,0))
    }
}
