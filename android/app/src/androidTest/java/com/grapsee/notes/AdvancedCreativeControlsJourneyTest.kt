package com.grapsee.notes

import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.SystemClock
import android.os.ParcelFileDescriptor
import android.view.WindowInsets
import androidx.test.platform.app.InstrumentationRegistry
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Actual advanced user entry and real native controls, with existing portrait art preserved. */
@RunWith(AndroidJUnit4::class)
class AdvancedCreativeControlsJourneyTest{
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun visible(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun orient(id:String,value:Int){screen.waitUntil(30000){var orientation=Configuration.ORIENTATION_UNDEFINED;screen.activityRule.scenario.onActivity{orientation=it.resources.configuration.orientation};orientation==value&&visible(id)};node(id).assertIsDisplayed()}
    private fun tap(id:String){screen.waitUntil(15000){screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1};if(!visible(id))node(id).performScrollTo();node(id).assertIsDisplayed().performTouchInput{click()}}
    private fun count(n:Int){screen.waitUntil(15000){runCatching{node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)?.startsWith("Objects $n;")==true}.getOrDefault(false)}}
    private fun draw(y:Float){node("drawing-canvas").assertIsDisplayed().performTouchInput{down(Offset(width*.22f,height*y));for(i in 1..24){advanceEventTime(10);moveTo(Offset(width*(.22f+.38f*i/24),height*y))};up()}}
    private data class Frame(val width:Int,val height:Int,val pixels:IntArray)
    private fun pixels():Frame{
        fun one():Frame{screen.waitForIdle();val raw=node("drawing-canvas").captureToImage().asAndroidBitmap();val image=if(raw.config==Bitmap.Config.HARDWARE)checkNotNull(raw.copy(Bitmap.Config.ARGB_8888,false))else raw
            val p=IntArray(image.width*image.height);try{image.getPixels(p,0,image.width,0,0,image.width,image.height);return Frame(image.width,image.height,p)}finally{if(raw!==image)image.recycle()}}
        var a=one();repeat(16){SystemClock.sleep(200);val b=one();if(a.width==b.width&&a.height==b.height&&a.pixels.contentEquals(b.pixels))return b;a=b};fail("Actual canvas did not settle");return a
    }
    private fun same(a:Frame,b:Frame){assertEquals(a.width,b.width);assertEquals(a.height,b.height);assertArrayEquals(a.pixels,b.pixels)}
    private fun changed(a:Frame,b:Frame){assertEquals(a.width,b.width);assertEquals(a.height,b.height);assertTrue("Actual rendered artwork must change",a.pixels.indices.count{a.pixels[it]!=b.pixels[it]}>30)}
    private fun awaitRenderedChange(original:Frame){
        val deadline=SystemClock.uptimeMillis()+30000
        while(SystemClock.uptimeMillis()<deadline){
            val failure=screen.onAllNodesWithText("Effect preview failed",substring=true,useUnmergedTree=true).fetchSemanticsNodes()
            assertTrue("Actual effect preview must not report failure",failure.isEmpty())
            val pending=screen.onAllNodesWithText("Rendering effects…",useUnmergedTree=true).fetchSemanticsNodes().isNotEmpty()
            if(!pending){val next=pixels();if(original.width==next.width&&original.height==next.height&&original.pixels.indices.count{original.pixels[it]!=next.pixels[it]}>30){changed(original,next);return}}
            SystemClock.sleep(250)
        }
        fail("Actual material/effect renderer did not produce changed pixels")
    }
    private fun start():Frame{orient("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(0);val empty=pixels();draw(.28f);count(1);val marked=pixels();changed(empty,marked);return marked}
    private fun open(id:String){tap("drawing-more");tap("drawing-open-advanced-$id");orient("advanced-drawing-$id",Configuration.ORIENTATION_LANDSCAPE)}
    private fun portrait(){tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)}
    @Test fun realMaterialLayerTextureChangesPixelsAndUndoPreservesOriginalInk(){
        val marked=start();open("materials");tap("advanced-material-featured-watercolour-paper")
        screen.onNodeWithText("Active layer · Actual texture",useUnmergedTree=true).assertExists()
        portrait();count(1);awaitRenderedChange(marked);tap("drawing-undo");count(1);same(marked,pixels())
    }
    @Test fun realLayerExposureAdjustmentRespondsToNativeSliderAndUndo(){
        val marked=start();open("effects");tap("advanced-effect-tab-adjust")
        val slider=node("advanced-effect-exposure");if(!visible("advanced-effect-exposure"))slider.performScrollTo();slider.assertIsDisplayed()
        slider.performSemanticsAction(SemanticsActions.SetProgress){change->assertTrue(change(1.5f))}
        val actual=slider.fetchSemanticsNode().config.getOrNull(SemanticsProperties.ProgressBarRangeInfo)
        assertEquals(1.5f,checkNotNull(actual).current,0.001f)
        portrait();count(1);awaitRenderedChange(marked);tap("drawing-undo");count(1);same(marked,pixels())
    }
    @Test fun realFingerDrawingTogglePreventsActualTouchInkAndPersistsAcrossRoute(){
        val marked=start();open("stylus");tap("advanced-stylus-tab-palm")
        val finger="advanced-stylus-finger-drawing";node(finger).assertIsSelected();tap(finger);node(finger).assertIsNotSelected()
        portrait();draw(.55f);SystemClock.sleep(500);count(1);same(marked,pixels())
        open("stylus");tap("advanced-stylus-tab-palm");node(finger).assertIsNotSelected();tap(finger);node(finger).assertIsSelected()
        portrait();draw(.55f);count(2);changed(marked,pixels())
        // This is a real finger-touch gate. No simulated physical stylus pressure/tilt/battery claim.
    }
    private fun closeIme(){
        var visible=false;screen.activityRule.scenario.onActivity{a->if(android.os.Build.VERSION.SDK_INT>=30)visible=a.window.decorView.rootWindowInsets?.isVisible(WindowInsets.Type.ime())==true}
        if(visible)ParcelFileDescriptor.AutoCloseInputStream(InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
    }
    @OptIn(ExperimentalTestApi::class)
    @Test fun realVectorPresetSurvivesArtworkUndoAndActualFocusedCanvasKeyboardCommand(){
        val marked=start();open("shapes");tap("advanced-shape-rectangle");tap("advanced-footer-add");count(2);portrait();count(2)
        open("presets");tap("advanced-presets-tab-vector");tap("advanced-preset-create")
        screen.onNodeWithText("Source: Selected editable vector",useUnmergedTree=true).assertExists()
        node("advanced-preset-name").assertIsDisplayed().performTextInput("Native Geometry Preset");closeIme();tap("advanced-preset-confirm")
        val cards=SemanticsMatcher("actual native saved preset entry"){it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("advanced-preset-card-")==true}
        screen.waitUntil(15000){screen.onAllNodes(cards,useUnmergedTree=true).fetchSemanticsNodes().size==1}
        val card=checkNotNull(screen.onAllNodes(cards,useUnmergedTree=true).fetchSemanticsNodes().single().config.getOrNull(SemanticsProperties.TestTag))
        screen.onNodeWithText("Native Geometry Preset",useUnmergedTree=true).assertExists();tap(card)
        tap("advanced-preset-shortcut");node("advanced-preset-shortcut-key").assertIsDisplayed().performTextReplacement("v");closeIme();tap("advanced-preset-shortcut-confirm")
        portrait();tap("drawing-undo");count(1);same(marked,pixels())
        // Undo the source artwork, not the persisted named preset.
        open("presets");tap("advanced-presets-tab-vector");tap(card);tap("advanced-preset-apply");portrait();count(2);changed(marked,pixels())
        tap("drawing-undo");count(1);same(marked,pixels())
        // The canvas has real native focus and receives an actual key event. No direct engine hook.
        val canvas=node("drawing-canvas")
        canvas.performSemanticsAction(SemanticsActions.RequestFocus){request->assertTrue(request())};canvas.assertIsFocused()
        canvas.performKeyInput{pressKey(Key.V)};count(2);changed(marked,pixels())
        tap("drawing-undo");count(1);same(marked,pixels())
    }

}
