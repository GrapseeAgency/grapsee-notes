package com.grapsee.notes

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.text.TextRange
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import android.graphics.Bitmap
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Actual command tiles, real selection and durable in-memory draft effects.
 * Runs only when the native instrumentation suite is explicitly invoked. */
@RunWith(AndroidJUnit4::class)
class WriterPaletteJourneyTest {
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private fun waitTag(tag:String){
        screen.waitUntil(20_000){screen.onAllNodesWithTag(tag).fetchSemanticsNodes().size==1}
    }
    private fun tap(tag:String){
        waitTag(tag)
        screen.onNodeWithTag(tag).performTouchInput{click()}
    }
    private fun awaitDraft(predicate:(Draft)->Boolean){
        screen.waitUntil(15_000){
            var passed=false
            screen.activityRule.scenario.onActivity{a->passed=ViewModelProvider(a)[NotesModel::class.java].draft?.let(predicate)==true}
            passed
        }
    }
    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeCategorizedPreviewsApplyActualSelectedText(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        val body=screen.onNodeWithTag("editor-body")
        body.performTextInput("Alpha beta")
        body.performTextInputSelection(TextRange(0,5))
        tap("editor-insert")
        waitTag("editor-command-grid")
        screen.onNodeWithTag("editor-command-section-Basic blocks").assertIsDisplayed()
        screen.onNodeWithTag("editor-command-heading-1").assertIsDisplayed()
        screen.onNodeWithTag("editor-command-preview-heading-1",useUnmergedTree=true).assertIsDisplayed()
        // Preserve a real native screen and native accessibility hierarchy of
        // actual categorized previews sitting alongside the writing viewport.
        screen.waitForIdle()
        val instr=InstrumentationRegistry.getInstrumentation()
        val dir=File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(dir.exists()||dir.mkdirs())
        val raw=requireNotNull(instr.uiAutomation.takeScreenshot())
        val bitmap=if(raw.config==Bitmap.Config.HARDWARE)requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false))else raw
        try{File(dir,"native-writer-palette.png").outputStream().use{check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it))}}
        finally{if(raw!==bitmap)bitmap.recycle();raw.recycle()}
        File(dir,"native-writer-palette.txt").writeText(screen.onRoot().printToString())
        screen.onNodeWithTag("editor-command-query").performTextInput("strong emphasis")
        waitTag("editor-command-bold")
        screen.onNodeWithTag("editor-command-preview-bold",useUnmergedTree=true).assertIsDisplayed()
        tap("editor-command-bold")
        awaitDraft{d->d.body=="Alpha beta"&&d.runs.any{it.key=="bold"&&it.start==0&&it.end==5}}
        body.performTextInputSelection(TextRange(6,10))
        tap("editor-insert")
        screen.onNodeWithTag("editor-command-query").performTextInput("highlight-2563eb")
        waitTag("editor-command-highlight-2563eb")
        screen.onNodeWithTag("editor-command-preview-highlight-2563eb",useUnmergedTree=true).assertIsDisplayed()
        tap("editor-command-highlight-2563eb")
        awaitDraft{d->d.body=="Alpha beta"&&d.runs.any{it.key=="highlight"&&it.value=="#2563EB"&&it.start==6&&it.end==10}}
    }
}
