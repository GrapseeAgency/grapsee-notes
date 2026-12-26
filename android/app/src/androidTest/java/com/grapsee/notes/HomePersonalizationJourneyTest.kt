package com.grapsee.notes

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import android.graphics.Bitmap
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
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
    private fun hierarchy():String?{
        val instr=InstrumentationRegistry.getInstrumentation()
        val root=instr.uiAutomation.rootInActiveWindow?:return null
        if(root.packageName?.toString()!=instr.targetContext.packageName)return null
        val lines=mutableListOf<String>()
        fun visit(node:AccessibilityNodeInfo){
            if(node.isVisibleToUser){
                val bounds=android.graphics.Rect().also(node::getBoundsInScreen)
                lines.add("${node.text?.toString().orEmpty()} | ${node.contentDescription?.toString().orEmpty()} | $bounds")
            }
            for(i in 0 until node.childCount)node.getChild(i)?.let(::visit)
        }
        visit(root);return lines.joinToString("\n")
    }
    private fun actualFrame(name:String,distinctive:List<String>,requireStable:Boolean=true){
        val instr=InstrumentationRegistry.getInstrumentation()
        val ui=instr.uiAutomation
        val dir=File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(dir.exists()||dir.mkdirs())
        var previous:List<Int>?=null
        val deadline=SystemClock.uptimeMillis()+if(requireStable)18_000 else 2_000
        do{
            screen.waitForIdle();SystemClock.sleep(240)
            val before=hierarchy()
            if(requireStable&&(before==null||distinctive.any{!before.contains(it)})){previous=null;continue}
            val raw=ui.takeScreenshot()?:continue
            val bmp=if(raw.config==Bitmap.Config.HARDWARE)requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false)).also{raw.recycle()}else raw
            try{
                val pixels=ArrayList<Int>()
                for(y in 12..88 step 2)for(x in 6..94 step 3)pixels.add(bmp.getPixel((bmp.width-1)*x/100,(bmp.height-1)*y/100))
                val after=hierarchy()
                if(!requireStable||(before==after&&previous==pixels)){
                    File(dir,"$name.png").outputStream().use{check(bmp.compress(Bitmap.CompressFormat.PNG,100,it))}
                    File(dir,"$name.txt").writeText("stable_actual_frames="+(if(requireStable)2 else 0)+"\n"+after.orEmpty())
                    return
                }
                previous=if(before==after)pixels else null
            }finally{bmp.recycle()}
        }while(SystemClock.uptimeMillis()<deadline)
        error("No stable actual Home screenshot for $name with $distinctive")
    }
    private fun capture(name:String,vararg labels:String)=actualFrame(name,labels.toList())
    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeEightRecentNotesAndActualHorizontalReturn(){
      try {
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
        // This is the ordinary Home immediately after the ninth actual
        // Save, not a screen reached via Show all. All eight rows MUST
        // already belong to the vertical Home. A native swipe, not a
        // hidden mode button or model query, reveals and opens later rows.
        val all=screen.onNodeWithTag("home-recent-all")
        all.assertExists()
        screen.onNodeWithTag("home-recent-strip").assertDoesNotExist()
        waitVisible("All 8 recent notes")
        capture("native-recent-default-expanded","All 8 recent notes","Recent audit 8","Swipe view")
        fun openDefaultRecent(index:Int){
            val row=screen.onNodeWithText("Recent audit $index")
            repeat(10){
                if(runCatching{row.isDisplayed()}.getOrDefault(false))return@repeat
                screen.onNodeWithTag("home-scroll").performTouchInput{swipeUp(startY=height*.77f,endY=height*.25f,durationMillis=500)}
            }
            row.assertIsDisplayed().performTouchInput{click()}
            screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("expanded-detail").isDisplayed()}.getOrDefault(false)}
            screen.onNodeWithText("Recent audit $index").assertIsDisplayed()
            screen.onNodeWithTag("expanded-back").assertIsDisplayed().performTouchInput{click()}
            screen.waitUntil(20_000){runCatching{all.assertExists();true}.getOrDefault(false)}
        }
        for(index in listOf(4,3,1))openDefaultRecent(index)
        screen.onNodeWithTag("home-recent-collapse-bottom").performScrollTo().assertIsDisplayed()
        capture("native-recent-default-bottom","Recent audit 1","Swipe view")
        screen.onNodeWithTag("home-recent-collapse-bottom").performTouchInput{click()}
        val strip=screen.onNodeWithTag("home-recent-strip")
        screen.waitUntil(20_000){runCatching{strip.isDisplayed()}.getOrDefault(false)}
        strip.assertIsDisplayed()
        val range=screen.onNodeWithTag("home-recent-range")
        val quick=screen.onNodeWithText("Quick Access")
        fun relativeQuickY()=quick.fetchSemanticsNode().boundsInRoot.top-strip.fetchSemanticsNode().boundsInRoot.top
        val before=relativeQuickY()
        fun expectRange(text:String){
            screen.waitUntil(20_000){runCatching{range.assertTextEquals(text);true}.getOrDefault(false)}
        }
        fun visibleNotes(vararg indexes:Int){
            indexes.forEach{waitVisible("Recent audit $it");screen.onNodeWithText("Recent audit $it").assertIsDisplayed()}
        }
        fun touchArrow(tag:String){
            val button=screen.onNodeWithTag(tag)
            button.performScrollTo().assertIsDisplayed().assertIsEnabled().performTouchInput{click()}
        }
        expectRange("1–3 of 8")
        visibleNotes(8,7,6)
        screen.onNodeWithTag("home-recent-previous").assertIsNotEnabled()
        screen.onNodeWithTag("home-recent-next").assertIsEnabled()
        capture("native-recent-first-three","Recent Notes","1–3 of 8","Recent audit 8","Recent audit 7","Recent audit 6")
        // Native drag, not performScrollToIndex/programmatic pager selection.
        strip.performTouchInput{swipeLeft(startX=width*.92f,endX=width*.09f,durationMillis=750)}
        expectRange("4–6 of 8");visibleNotes(5,4,3)
        capture("native-recent-next-three","Recent Notes","4–6 of 8","Recent audit 5","Recent audit 4","Recent audit 3")
        touchArrow("home-recent-next")
        expectRange("7–8 of 8");visibleNotes(2,1)
        screen.onNodeWithTag("home-recent-next").assertIsNotEnabled()
        check(!runCatching{screen.onNodeWithText("Recent audit 0").isDisplayed()}.getOrDefault(false)){"Home displayed more than eight recent notes"}
        check(abs(relativeQuickY()-before)<=2f){"Horizontal recent navigation displaced the approved Quick Access heading"}
        capture("native-recent-final-two","Recent Notes","7–8 of 8","Recent audit 2","Recent audit 1")
        touchArrow("home-recent-previous");expectRange("4–6 of 8");visibleNotes(5,4)
        strip.performScrollTo().performTouchInput{swipeRight(startX=width*.09f,endX=width*.92f,durationMillis=750)}
        expectRange("1–3 of 8");visibleNotes(8,7,6)
        screen.onNodeWithTag("home-recent-previous").assertIsNotEnabled()
        // Explicit expanded alternative: the actual fifth, sixth and eighth
        // notes are touchable in the original vertical Home scroll, never
        // duplicate or painted placeholders. Mode survives return from detail.
        screen.onNodeWithTag("home-recent-show-all").performScrollTo().assertIsDisplayed().performTouchInput{click()}
        screen.onNodeWithTag("home-recent-all").assertExists()
        screen.onNodeWithText("All 8 recent notes").assertIsDisplayed()
        capture("native-recent-all-expanded","All 8 recent notes","Recent audit 8","Swipe view")
        for(index in listOf(4,3,1)){
            val row=screen.onNodeWithText("Recent audit $index")
            row.performScrollTo().assertIsDisplayed().performTouchInput{click()}
            screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("expanded-detail").isDisplayed()}.getOrDefault(false)}
            screen.onNodeWithText("Recent audit $index").assertIsDisplayed()
            screen.onNodeWithTag("expanded-back").assertIsDisplayed().performTouchInput{click()}
            screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("home-recent-all").assertExists();true}.getOrDefault(false)}
        }
        val collapse=screen.onNodeWithTag("home-recent-collapse-bottom")
        collapse.performScrollTo().assertIsDisplayed()
        capture("native-recent-all-bottom","Recent audit 1","Swipe view")
        collapse.performTouchInput{click()}
        screen.waitUntil(20_000){runCatching{strip.isDisplayed()}.getOrDefault(false)}
        expectRange("1–3 of 8");visibleNotes(8,7,6)
        screen.onNodeWithTag("home-recent-all").assertDoesNotExist()
        screen.onNodeWithText("View All").performScrollTo().assertIsDisplayed().performTouchInput{click()}
        screen.onNodeWithTag("search-input").performTextInput("Recent audit 0")
        screen.onNodeWithTag("search-submit").performTouchInput{click()}
        screen.waitUntil(20_000){
            runCatching{screen.onNodeWithTag("search-results-ready").isDisplayed()}.getOrDefault(false)
        }
        // Search results are real native rows; reveal the actual ninth
        // record even if a long Recent Searches header precedes it.
        val ninth=hasContentDescription("Note Recent audit 0") and hasClickAction()
        screen.onNodeWithTag("expanded-search").performScrollToNode(ninth)
        screen.onNode(ninth).assertIsDisplayed().performTouchInput{click()}
        screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("expanded-detail").isDisplayed()}.getOrDefault(false)}
        screen.onNodeWithText("Recent audit 0").assertIsDisplayed()
        actualFrame("native-recent-ninth-detail",listOf("Recent audit 0","Actual locally saved note 0"))
      }catch(failure:Throwable){
        // Capture the live failure before the ActivityRule tears down to
        // Android Launcher. Diagnostic names are not passing receipts.
        runCatching{actualFrame("native-recent-live-failure",emptyList(),requireStable=false)}
        throw failure
      }
    }
    @Test fun nativeHomeScanStartsExistingScannerAndCancelKeepsDraft(){
        lateinit var model:NotesModel
        screen.activityRule.scenario.onActivity{model=androidx.lifecycle.ViewModelProvider(it)[NotesModel::class.java]}
        val instr=InstrumentationRegistry.getInstrumentation()
        val automation=instr.uiAutomation
        val pkg=instr.targetContext.packageName
        val before=model.notes.size
        screen.onNodeWithTag("home-scan").assertIsDisplayed().assertIsEnabled().performTouchInput{click()}
        var external=false
        var unavailable=false
        screen.waitUntil(20_000){
            val window=automation.rootInActiveWindow?.packageName?.toString()
            instr.runOnMainSync{
                external=model.pendingScanDraftId!=null&&window!=null&&window!=pkg
                unavailable=model.draft!=null&&model.error?.contains("No camera is available")==true
            }
            external||unavailable
        }
        if(external){
            // User cancellation of the real native camera handoff, not
            // injected attachment bytes or an artificial scanner result.
            repeat(3){
                if(automation.rootInActiveWindow?.packageName?.toString()==pkg)return@repeat
                automation.performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK)
                SystemClock.sleep(350)
            }
        }
        screen.waitUntil(20_000){
            var ready=false
            instr.runOnMainSync{
                ready=!model.busy&&model.pendingScanDraftId==null&&model.draft?.original==null&&model.draft!=null
            }
            ready&&runCatching{screen.onNodeWithTag("note-editor").isDisplayed()}.getOrDefault(false)
        }
        instr.runOnMainSync{
            check(model.notes.size==before&&requireNotNull(model.draft).attachments.isEmpty()){"Canceled scanner must not fabricate or save a note"}
        }
        if(unavailable)screen.onNodeWithText("No camera is available",substring=true).assertIsDisplayed()
        capture("native-home-scan-return","Grapsee Notes","Save")
        screen.onNodeWithTag("editor-back").assertIsDisplayed().performTouchInput{click()}
        screen.waitUntil(20_000){runCatching{screen.onNodeWithContentDescription("New Note").isDisplayed()}.getOrDefault(false)}
    }

}
