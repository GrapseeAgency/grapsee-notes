package com.grapsee.notes

import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.WindowInsets
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** First shared normal-entry integration: no orientation forced by the test. */
@RunWith(AndroidJUnit4::class)
class AdvancedLandscapeWorkspaceJourneyTest {
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun visible(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun await(id:String){screen.waitUntil(30000){visible(id)}}
    private fun orientation():Int{
        var result=Configuration.ORIENTATION_UNDEFINED
        runCatching{screen.activityRule.scenario.onActivity{result=it.resources.configuration.orientation}}
        return result
    }
    private fun orient(id:String,expected:Int){
        screen.waitUntil(30000){orientation()==expected&&visible(id)}
        assertEquals("Observed actual Activity configuration",expected,orientation())
        node(id).assertIsDisplayed()
    }
    private fun closeImeIfShown(){
        var shown=false
        screen.activityRule.scenario.onActivity{ activity->
            if(android.os.Build.VERSION.SDK_INT>=30)shown=activity.window.decorView.rootWindowInsets?.isVisible(WindowInsets.Type.ime())==true
        }
        if(shown)ParcelFileDescriptor.AutoCloseInputStream(InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
    }
    private fun tap(id:String){
        screen.waitUntil(20000){screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1}
        if(!visible(id)) {
            closeImeIfShown()
            if(!visible(id))node(id).performScrollTo()
        }
        node(id).assertIsDisplayed().performTouchInput{click()}
    }
    private fun text(id:String,value:String){
        if(!visible(id))node(id).performScrollTo()
        node(id).assertIsDisplayed().performTextReplacement(value)
    }
    private fun count(n:Int,layers:Int=1){
        screen.waitUntil(15000){
            runCatching{node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)
                ?.startsWith("Objects $n; Layers $layers;")==true}.getOrDefault(false)
        }
    }
    private data class Frame(val w:Int,val h:Int,val rgba:IntArray)
    private fun pixels():Frame{
        fun one():Frame{
            screen.waitForIdle()
            val b=node("drawing-canvas").captureToImage().asAndroidBitmap()
            val actual=if(b.config==Bitmap.Config.HARDWARE)requireNotNull(b.copy(Bitmap.Config.ARGB_8888,false)) else b
            val p=IntArray(actual.width*actual.height)
            try{actual.getPixels(p,0,actual.width,0,0,actual.width,actual.height);return Frame(actual.width,actual.height,p)}
            finally{if(actual!==b)actual.recycle()}
        }
        var previous=one()
        repeat(12){
            SystemClock.sleep(160);val current=one()
            if(previous.w==current.w&&previous.h==current.h&&previous.rgba.contentEquals(current.rgba))return current
            previous=current
        }
        fail("Actual portrait canvas never became stable");return previous
    }
    private fun same(a:Frame,b:Frame){
        assertEquals(a.w,b.w);assertEquals(a.h,b.h)
        assertArrayEquals("Changing workspace and brush/colour preferences must not flatten or modify prior editable art",a.rgba,b.rgba)
    }
    private fun openAdvanced(id:String){
        tap("drawing-more");tap("drawing-open-advanced-$id")
        orient("advanced-drawing-$id",Configuration.ORIENTATION_LANDSCAPE)
    }
    @Test fun nativePortraitToLandscapeBrushAndColourPreservesUnsavedDrawing(){
        orient("home-draw",Configuration.ORIENTATION_PORTRAIT)
        tap("home-draw");await("drawing-canvas");count(0)
        val blank=pixels()
        node("drawing-canvas").performTouchInput{
            down(Offset(width*.20f,height*.44f))
            for(i in 1..20){advanceEventTime(10);moveTo(Offset(width*(.20f+.58f*i/20),height*.44f))}
            up()
        }
        count(1);val stroke=pixels();assertFalse("A real portrait stroke must change pixels",blank.rgba.contentEquals(stroke.rgba))
        openAdvanced("brush-library")
        tap("advanced-brush-profile-advanced.studio-pencil")
        node("advanced-brush-profile-advanced.studio-pencil").assertIsSelected()
        node("advanced-brush-main-preview").assertIsDisplayed()
        tap("advanced-brush-editor-tab")
        orient("advanced-drawing-brush-editor",Configuration.ORIENTATION_LANDSCAPE)
        node("advanced-brush-size").assertIsDisplayed()
        tap("advanced-drawing-back")
        orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1);same(stroke,pixels())
        openAdvanced("colour-studio")
        tap("advanced-colour-number-mode-hex")
        text("advanced-colour-hex","#B35D45")
        closeImeIfShown();tap("advanced-colour-hex-apply")
        tap("advanced-colour-swap")
        node("advanced-colour-hex").assertTextEquals("#FFFFFF")
        tap("advanced-colour-swap")
        node("advanced-colour-hex").assertTextEquals("#B35D45")
        tap("advanced-colour-generate")
        tap("advanced-generated-palette-a-save")
        text("advanced-colour-palette-name","Landscape proof")
        closeImeIfShown();tap("advanced-colour-palette-confirm")
        tap("advanced-colour-tab-saved")
        screen.onNodeWithText("Landscape proof").assertExists()
        // Actual Activity recreation, not a reconstructed demo document.
        screen.activityRule.scenario.recreate()
        orient("advanced-drawing-colour-studio",Configuration.ORIENTATION_LANDSCAPE)
        tap("advanced-colour-tab-saved")
        screen.onNodeWithText("Landscape proof").assertExists()
        tap("advanced-drawing-back")
        orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1);same(stroke,pixels())
        tap("drawing-undo");count(0);same(blank,pixels())
    }
    @Test fun nativeLayerSelectionMaskAndPaperEditSameUnsavedDrawing(){
        orient("home-draw",Configuration.ORIENTATION_PORTRAIT)
        tap("home-draw");await("drawing-canvas");count(0)
        val blank=pixels()
        node("drawing-canvas").performTouchInput{
            val fit=minOf(width/1080f,height/1536f)
            val pw=1080*fit;val ph=1536*fit
            fun at(x:Float,y:Float)=Offset((width-pw)/2+pw*x,(height-ph)/2+ph*y)
            down(at(.20f,.44f));for(i in 1..20){advanceEventTime(10);moveTo(at(.20f+.58f*i/20,.44f))};up()
        }
        count(1);val stroke=pixels();assertFalse(blank.rgba.contentEquals(stroke.rgba))
        openAdvanced("layers")
        tap("advanced-layer-create");count(1,2)
        tap("advanced-drawing-undo");count(1,1)
        tap("advanced-layer-create-group")
        text("advanced-layer-name-input","Landscape proof group")
        closeImeIfShown();tap("advanced-layer-name-apply")
        screen.onNodeWithText("Landscape proof group").assertExists()
        tap("advanced-drawing-undo")
        screen.waitUntil(10000){screen.onAllNodesWithText("Landscape proof group").fetchSemanticsNodes().isEmpty()}
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1);same(stroke,pixels())
        openAdvanced("selection")
        tap("advanced-selection-rectangle")
        node("drawing-canvas").performTouchInput{
            val fit=minOf(width/1080f,height/1536f)
            val pw=1080*fit;val ph=1536*fit
            fun at(x:Float,y:Float)=Offset((width-pw)/2+pw*x,(height-ph)/2+ph*y)
            down(at(.12f,.28f));for(i in 1..16){advanceEventTime(10);moveTo(at(.12f+.32f*i/16,.28f+.32f*i/16))};up()
        }
        screen.waitUntil(30000){node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)?.contains("Raster selection active")==true}
        tap("advanced-selection-add-mask");screen.waitUntil(30000){screen.onAllNodesWithTag("advanced-selection-clear-mask",useUnmergedTree=true).fetchSemanticsNodes().isNotEmpty()}
        tap("advanced-selection-clear")
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1)
        val masked=pixels();assertFalse("Actual mask must remove a portion of visible stroke pixels",masked.rgba.contentEquals(stroke.rgba))
        assertFalse("Mask must not erase the entire stroke",masked.rgba.contentEquals(blank.rgba))
        tap("drawing-undo");count(1);same(stroke,pixels())
        openAdvanced("canvas-paper")
        tap("advanced-paper-tab-paper")
        tap("advanced-paper-surface-linen");node("advanced-paper-surface-linen").assertIsSelected()
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1)
        assertFalse("Actual linen paper must render a different surface",pixels().rgba.contentEquals(stroke.rgba))
        tap("drawing-undo");count(1);same(stroke,pixels())
        tap("drawing-undo");count(0);same(blank,pixels())
    }

}
