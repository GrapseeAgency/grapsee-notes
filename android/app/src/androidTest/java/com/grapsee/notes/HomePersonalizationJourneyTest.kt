package com.grapsee.notes

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import android.graphics.Bitmap
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.abs

/** Actual launcher/input/Save and native horizontal gestures. No seeded
 * notebook, false notes or programmatic model writes participate. */
@RunWith(AndroidJUnit4::class)
class HomePersonalizationJourneyTest {
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private fun waitVisible(text:String){
        screen.waitUntil(20_000){runCatching{screen.onNodeWithText(text).isDisplayed()}.getOrDefault(false)}
    }
    private fun capture(name:String){
        screen.waitForIdle()
        val instr=InstrumentationRegistry.getInstrumentation()
        val dir=File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(dir.exists()||dir.mkdirs())
        val raw=requireNotNull(instr.uiAutomation.takeScreenshot())
        val bmp=if(raw.config==Bitmap.Config.HARDWARE)requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false))else raw
        try{File(dir,"$name.png").outputStream().use{check(bmp.compress(Bitmap.CompressFormat.PNG,100,it))}}
        finally{if(raw!==bmp)bmp.recycle();raw.recycle()}
        File(dir,"$name.txt").writeText(screen.onRoot(useUnmergedTree=true).printToString())
    }
    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeEightRecentNotesAndActualHorizontalReturn(){
        repeat(9){index->
            screen.waitUntil(20_000){screen.onAllNodes(hasContentDescription("New Note") and hasClickAction() and isEnabled()).fetchSemanticsNodes().size==1}
            screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
            screen.onNodeWithTag("editor-title").performTextInput("Recent audit $index")
            screen.onNodeWithTag("editor-body").performTextInput("Actual locally saved note $index")
            // Save during real body editing must commit once and return to the
            // normal Home, not remain silent while the IME is still visible.
            screen.onNodeWithTag("editor-save").performTouchInput{click()}
            screen.waitUntil(20_000){
                var ready=false
                screen.activityRule.scenario.onActivity{activity->
                    val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                    ready=!m.busy&&m.draft==null&&m.notes.count{it.title=="Recent audit $index"}==1
                }
                ready
            }
            waitVisible("Recent audit $index")
        }
        val pager=screen.onNodeWithTag("home-recent-pager")
        pager.assertIsDisplayed()
        val quick=screen.onNodeWithText("Quick Access")
        val before=quick.fetchSemanticsNode().boundsInRoot.top
        listOf(8,7,6).forEach{screen.onNodeWithText("Recent audit $it").assertIsDisplayed()}
        capture("native-recent-first-three")
        pager.performTouchInput{swipeLeft()}
        waitVisible("Recent audit 5");listOf(5,4,3).forEach{screen.onNodeWithText("Recent audit $it").assertIsDisplayed()}
        capture("native-recent-next-three")
        pager.performTouchInput{swipeLeft()}
        waitVisible("Recent audit 2");screen.onNodeWithText("Recent audit 1").assertIsDisplayed()
        check(!runCatching{screen.onNodeWithText("Recent audit 0").isDisplayed()}.getOrDefault(false)){"Home displayed more than eight recent notes"}
        check(abs(quick.fetchSemanticsNode().boundsInRoot.top-before)<=2f){"Horizontal recent navigation displaced the approved Quick Access heading"}
        capture("native-recent-final-two")
        pager.performTouchInput{swipeRight()};waitVisible("Recent audit 5")
        pager.performTouchInput{swipeRight()};waitVisible("Recent audit 8")
        screen.onNodeWithText("View All").performTouchInput{click()}
        screen.onNodeWithTag("search-input").performTextInput("Recent audit 0")
        screen.onNodeWithTag("search-submit").performTouchInput{click()}
        waitVisible("Recent audit 0")
        screen.onNodeWithText("Recent audit 0").assertIsDisplayed()
    }
}
