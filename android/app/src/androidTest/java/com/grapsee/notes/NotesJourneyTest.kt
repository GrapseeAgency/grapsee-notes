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
        waitText("New Note")
        screen.onNodeWithContentDescription("New Note").performClick()
        screen.onNodeWithText("Title").performTextInput(title)
        screen.onNodeWithText("Body").performTextInput("Fictional seed packet")
        screen.onNodeWithText("Save").performClick()
        waitText(title)
        screen.onNodeWithContentDescription("Search notes").performClick()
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
    @Test fun duplicateTitleSearchKeepsQueryAndProtectsMatchingDraft() {
        val same = "Duplicate title ${UUID.randomUUID()}"
        val bengali = "বসন্তের মেঘ ☁️"
        val other = "Different fictional body ${UUID.randomUUID()}"
        fun waitText(value:String) = screen.waitUntil(10_000) {
            screen.onAllNodesWithText(value).fetchSemanticsNodes().isNotEmpty()
        }
        fun add(body:String) {
            waitText("New Note")
            screen.onNodeWithContentDescription("New Note").performClick()
            screen.onNodeWithText("Title").performTextInput(same)
            screen.onNodeWithText("Body").performTextInput(body)
            screen.onNodeWithText("Save").performClick()
            waitText(same)
        }
        add(bengali)
        add(other)
        screen.onNodeWithContentDescription("Search notes").performClick()
        screen.onNodeWithText("Search notes").performTextInput("বসন্ত")
        screen.onNode(hasText(same) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText(bengali).assertExists()
        screen.activityRule.scenario.onActivity{it.onBackPressedDispatcher.onBackPressed()}
        screen.onNodeWithText("বসন্ত").assertExists()
        screen.onNode(hasText(same) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText("Body").performTextReplacement("Updated fictional content")
        screen.activityRule.scenario.onActivity{it.onBackPressedDispatcher.onBackPressed()}
        screen.onNodeWithText("Keep editing").performClick()
        screen.onNodeWithText("Updated fictional content").assertExists()
        screen.onNodeWithText("Save").performClick()
        waitText("No matching notes.")
        screen.onNodeWithText("বসন্ত").assertExists()
        screen.onNodeWithText("Search notes").performTextReplacement(other)
        screen.onNode(hasText(same) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText(other).assertExists()
        screen.onNodeWithText("Delete note").performScrollTo().performClick()
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching notes.")
        screen.onNodeWithText("Search notes").performTextReplacement("Updated fictional content")
        screen.onNode(hasText(same) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText("Delete note").performScrollTo().performClick()
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching notes.")
    }
    /** Screenshot only on a fresh disposable emulator. No seeded production mode. */
    @Test fun testHomeReferenceLayout() {
        org.junit.Assume.assumeTrue(android.os.Build.FINGERPRINT.contains("generic") ||
            android.os.Build.MODEL.contains("sdk_gphone"))
        val runner=androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
        val folder=java.io.File(requireNotNull(runner.targetContext.getExternalFilesDir(null)), "notes-evidence")
        check(folder.exists() || folder.mkdirs())
        fun capture(name:String) {
            screen.waitForIdle()
            val bitmap=requireNotNull(runner.uiAutomation.takeScreenshot())
            java.io.File(folder,name+".png").outputStream().use {
                check(bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it))
            }
            bitmap.recycle()
        }
        screen.waitUntil(10_000){screen.onAllNodesWithText("No notes yet").fetchSemanticsNodes().isNotEmpty()}
        screen.onNodeWithText("Product Roadmap").assertDoesNotExist()
        screen.onNodeWithText("Meeting Notes").assertDoesNotExist()
        screen.onNodeWithText("Ideas & Experiments").assertDoesNotExist()
        // The compact empty row is an actual create operation, not a decorative fake note.
        screen.onNodeWithContentDescription("Create your first note").performClick()
        screen.onNodeWithText("Title").assertExists()
        screen.onNodeWithText("Cancel").performScrollTo().performClick()
        screen.waitUntil(10_000){screen.onAllNodesWithText("No notes yet").fetchSemanticsNodes().isNotEmpty()}
        capture("notes-home-empty")
        fun add(title:String,body:String) {
            screen.onNodeWithContentDescription("New Note").performClick()
            screen.onNodeWithText("Title").performTextInput(title)
            screen.onNodeWithText("Body").performTextInput(body)
            screen.onNodeWithText("Save").performClick()
            screen.waitUntil(10_000){screen.onAllNodesWithText(title).fetchSemanticsNodes().isNotEmpty()}
        }
        add("Ideas & Experiments","A space for raw ideas and early concepts.")
        add("Meeting Notes","Key takeaways and action items.")
        add("Product Roadmap","Next milestones, priorities and key tasks.")
        capture("notes-home-populated")
    }
}
