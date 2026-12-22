package com.grapsee.notes

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class NotesJourneyTest {
    @get:Rule val screen = createAndroidComposeRule<NotesActivity>()

    @Test fun createFindEditDiscardAndDeleteSyntheticNote() {
        val title = "Garden list ${UUID.randomUUID()}"
        fun waitText(text: String) = screen.waitUntil(10_000) {
            screen.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
        }
        waitText("New note")
        screen.onNodeWithText("New note").performClick()
        screen.onNodeWithText("Title").performTextInput(title)
        screen.onNodeWithText("Body").performTextInput("Fictional seed packet")
        screen.onNodeWithText("Save").performClick()
        waitText(title)
        screen.onNodeWithText("Search notes").performTextInput(title)
        screen.onNode(hasText(title) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText("Body").performTextReplacement("Discard this change")
        screen.onNodeWithText("Cancel").performScrollTo().performClick()
        screen.onNodeWithText("Discard").performClick()
        screen.onNode(hasText(title) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText("Fictional seed packet").assertExists()
        screen.onNodeWithText("Delete note").performScrollTo().performClick()
        screen.onNodeWithText("Keep editing").performClick()
        screen.onNodeWithText("Delete note").performScrollTo().performClick()
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching notes.")
    }
}
