package com.grapsee.notes

import android.content.res.Configuration
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class AdvancedPresetDeviceJourneyTest{
    @get:Rule val rule=createAndroidComposeRule<NotesActivity>()
    private fun node(tag:String)=rule.onNodeWithTag(tag,useUnmergedTree=true)
    private fun tap(tag:String){rule.waitUntil(20000){rule.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().size==1};if(!node(tag).isDisplayed())node(tag).performScrollTo();node(tag).assertIsDisplayed().performTouchInput{click()}}
    private fun orientation(tag:String,expected:Int){rule.waitUntil(30000){var actual=0;rule.activityRule.scenario.onActivity{actual=it.resources.configuration.orientation};actual==expected&&runCatching{node(tag).isDisplayed()}.getOrDefault(false)}}
    @Test fun saveBrushToDeviceThenRecoverItAfterRemovingItFromTheDrawing(){
        val file=File(InstrumentationRegistry.getInstrumentation().targetContext.noBackupFilesDir,"advanced-presets/device.gslibrary")
        assertFalse("Run in a fresh test sandbox, never overwrite an existing device library",file.exists())
        orientation("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orientation("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
        tap("drawing-more");tap("drawing-open-advanced-presets");orientation("advanced-drawing-presets",Configuration.ORIENTATION_LANDSCAPE)
        tap("advanced-preset-create");tap("advanced-preset-create-kind-brush")
        node("advanced-preset-name").performTextReplacement("Studio fixture pen");node("advanced-preset-name").performImeAction();tap("advanced-preset-confirm")
        tap("advanced-preset-device-library");tap("advanced-device-presets-save");rule.waitUntil(15000){file.isFile}
        val saved=file.readBytes();val decoded=AdvancedStudioPresetLibrary.decode(saved)
        val brush=(decoded.brushes.custom+decoded.brushes.imported).single{it.name=="Studio fixture pen"}
        tap("advanced-device-presets-clear");tap("advanced-device-presets-cancel");assertArrayEquals(saved,file.readBytes())
        tap("advanced-device-presets-close")
        val search=node("advanced-preset-search");search.performTextReplacement("Studio fixture pen");search.performImeAction()
        val entries=rule.onAllNodesWithTag("advanced-preset-card-"+brush.id,useUnmergedTree=true)
        tap("advanced-preset-card-"+brush.id);tap("advanced-preset-delete");tap("advanced-preset-delete-confirm")
        tap("advanced-preset-device-library");tap("advanced-device-presets-load");tap("advanced-device-presets-close")
        rule.waitUntil(15000){entries.fetchSemanticsNodes().isNotEmpty()}
        tap("advanced-preset-device-library");tap("advanced-device-presets-clear");tap("advanced-device-presets-confirm")
        rule.waitUntil(15000){!file.exists()};tap("advanced-device-presets-close")
        assertTrue("Clearing the separate device file must preserve the drawing's recovered brush",entries.fetchSemanticsNodes().isNotEmpty())
    }
}
