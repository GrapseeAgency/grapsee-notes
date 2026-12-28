package com.grapsee.notes

import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Color
import android.os.SystemClock
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.compose.ui.unit.dp
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.abs

/** Native actual Home→drawing→animation→physics controls. No direct model hooks. */
@RunWith(AndroidJUnit4::class)
class AdvancedPhysicsMotionJourneyTest{
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun visible(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun tap(id:String){screen.waitUntil(15000){screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1};if(!visible(id))node(id).performScrollTo();node(id).assertIsDisplayed().performTouchInput{click()}}
    private fun orient(id:String,wanted:Int){screen.waitUntil(30000){var o=Configuration.ORIENTATION_UNDEFINED;screen.activityRule.scenario.onActivity{o=it.resources.configuration.orientation};o==wanted&&visible(id)}}
    private fun count(n:Int){screen.waitUntil(15000){runCatching{node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)?.startsWith("Objects $n;")==true}.getOrDefault(false)}}
    private data class Pixels(val w:Int,val h:Int,val data:IntArray)
    private fun pixels(id:String):Pixels{screen.waitForIdle();val raw=node(id).captureToImage().asAndroidBitmap();val bitmap=if(raw.config==Bitmap.Config.HARDWARE)checkNotNull(raw.copy(Bitmap.Config.ARGB_8888,false))else raw
        val p=IntArray(bitmap.width*bitmap.height);try{bitmap.getPixels(p,0,bitmap.width,0,0,bitmap.width,bitmap.height);return Pixels(bitmap.width,bitmap.height,p)}finally{if(bitmap!==raw)bitmap.recycle()}}
    private fun same(a:Pixels,b:Pixels)=a.w==b.w&&a.h==b.h&&a.data.contentEquals(b.data)
    private fun stable(id:String):Pixels{var a=pixels(id);repeat(16){SystemClock.sleep(180);val b=pixels(id);if(same(a,b))return b;a=b};fail("Actual preview did not settle");return a}
    private fun matchingTags(prefix:String,excluding:String?=null):List<String>{val matcher=SemanticsMatcher("actual native $prefix entry"){
        val tag=it.config.getOrNull(SemanticsProperties.TestTag);tag?.startsWith(prefix)==true&&(excluding==null||!tag.startsWith(excluding))};return screen.onAllNodes(matcher,useUnmergedTree=true).fetchSemanticsNodes().mapNotNull{it.config.getOrNull(SemanticsProperties.TestTag)}}
    private fun expectTracks(expected:Int){screen.waitUntil(15000){matchingTags("advanced-animation-track-","advanced-animation-track-lane-").size==expected}}
    private fun assertDownwardMotion(initial:Pixels,after:Pixels){
        assertEquals(initial.w,after.w);assertEquals(initial.h,after.h)
        var pos=0;var neg=0;var px=0.0;var py=0.0;var nx=0.0;var ny=0.0
        fun light(c:Int)=Color.red(c)+Color.green(c)+Color.blue(c)
        initial.data.indices.forEach{i->val d=light(after.data[i])-light(initial.data[i]);if(d>24){pos++;px+=i%initial.w;py+=i/initial.w}else if(d< -24){neg++;nx+=i%initial.w;ny+=i/initial.w}}
        assertTrue("Actual preview must show displaced source/replaced ink",pos>=5&&neg>=5)
        val paperHeight=minOf(initial.w/1080.0,initial.h/1536.0)*1536.0
        // g=.8 document-heights/s², v0=0; at 0.5s displacement .1 document-height.
        assertEquals("Physics moves ink by actual .1 document-height",paperHeight*.1,abs(py/pos-ny/neg),maxOf(4.0,paperHeight*.025))
        assertEquals("Vertical axis must not translate horizontally",0.0,abs(px/pos-nx/neg),maxOf(4.0,initial.w*.02))
    }
    @Test fun actualPhysicsBakeSeekRenderedDisplacementAndSingleUndoPreservesPortrait(){
        orient("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(0)
        val blank=stable("drawing-canvas")
        node("drawing-canvas").performTouchInput{down(Offset(width*.24f,height*.25f));for(i in 1..22){advanceEventTime(12);moveTo(Offset(width*(.24f+.37f*i/22),height*.25f))};up()};count(1)
        val marked=stable("drawing-canvas");assertFalse(same(blank,marked))
        tap("drawing-more");tap("drawing-open-advanced-animation");orient("advanced-drawing-animation",Configuration.ORIENTATION_LANDSCAPE)
        if(node("advanced-animation-onion").fetchSemanticsNode().config.getOrNull(SemanticsProperties.Selected)==true)tap("advanced-animation-onion")
        node("advanced-animation-onion").assertIsNotSelected();tap("advanced-animation-start")
        screen.waitUntil(20000){screen.onAllNodesWithContentDescription("Actual evaluated animation frame",useUnmergedTree=true).fetchSemanticsNodes().isNotEmpty()}
        expectTracks(0);val before=stable("advanced-animation-preview")
        screen.waitUntil(15000){matchingTags("advanced-animation-object-").size==1};tap(matchingTags("advanced-animation-object-").single())
        tap("advanced-animation-physics");tap("advanced-animation-physics-kind-gravity-bounce");tap("advanced-animation-physics-axis-translation-y")
        tap("advanced-animation-physics-preview");screen.onNodeWithText("actual editable keyframes",substring=true,useUnmergedTree=true).assertExists()
        assertTrue(node("advanced-animation-physics-curve").fetchSemanticsNode().size.width>0)
        tap("advanced-animation-physics-apply");expectTracks(1)
        val playhead=node("advanced-animation-playhead");playhead.performSemanticsAction(SemanticsActions.SetProgress){change->assertTrue(change(500f))}
        assertEquals(500f,checkNotNull(playhead.fetchSemanticsNode().config.getOrNull(SemanticsProperties.ProgressBarRangeInfo)).current,.001f)
        val deadline=SystemClock.uptimeMillis()+25000;var rendered=before
        while(SystemClock.uptimeMillis()<deadline&&same(rendered,before)){SystemClock.sleep(250);rendered=stable("advanced-animation-preview")}
        assertFalse("Actual rendered animation frame must change at 500 ms",same(rendered,before));assertDownwardMotion(before,rendered)
        tap("advanced-drawing-undo");expectTracks(0)
        val undoDeadline=SystemClock.uptimeMillis()+25000;var restored=stable("advanced-animation-preview")
        while(SystemClock.uptimeMillis()<undoDeadline&&!same(restored,before)){SystemClock.sleep(250);restored=stable("advanced-animation-preview")}
        assertTrue("One actual Undo restores original animated frame",same(restored,before))
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1);assertTrue("Animation must never replace original editable artwork",same(marked,stable("drawing-canvas")))
    }

    @Test fun directDiamondMoveCancelUndoAndRealClipboardNeverOverwriteSilently(){
        orient("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
        tap("drawing-more");tap("drawing-open-advanced-animation");orient("advanced-drawing-animation",Configuration.ORIENTATION_LANDSCAPE)
        screen.waitUntil(15000){matchingTags("advanced-animation-layer-").isNotEmpty()};tap(matchingTags("advanced-animation-layer-").first())
        fun seek(ms:Int){node("advanced-animation-playhead").performSemanticsAction(SemanticsActions.SetProgress){set->assertTrue(set(ms.toFloat()))}}
        fun track()=node(matchingTags("advanced-animation-track-lane-").single())
        fun times(vararg expected:Int){val suffix=expected.joinToString{ "$it ms" };screen.waitUntil(15000){
            runCatching{track().fetchSemanticsNode().config[SemanticsProperties.StateDescription].endsWith(" · $suffix")}.getOrDefault(false)}}
        seek(1000);tap("advanced-animation-key-add");seek(3000);tap("advanced-animation-key-add");expectTracks(1);times(1000,3000)
        // Disable frame snapping only for this precise fixture. Drag in physical pixels, not a model hook.
        tap("advanced-animation-key-edit");tap("advanced-animation-key-snap");tap("advanced-animation-dialog-keys-close")
        track().performTouchInput{down(Offset(width*.2f,height*.5f));moveTo(Offset(width*.39f,height*.5f));cancel()};times(1000,3000)
        track().performTouchInput{down(Offset(width*.2f,height*.5f));for(i in 1..8){advanceEventTime(24);moveTo(Offset(width*(.2f+.2f*i/8),height*.5f))};up()}
        times(2000,3000);tap("advanced-drawing-undo");times(1000,3000);tap("advanced-drawing-redo");times(2000,3000)
        tap("advanced-animation-key-edit");tap("advanced-animation-key-range");tap("advanced-animation-dialog-keys-close")
        tap("advanced-animation-key-copy");seek(2000);tap("advanced-animation-key-paste");times(2000,3000)
        seek(0);tap("advanced-animation-key-paste");times(0,1000,2000,3000)
        tap("advanced-animation-key-cut");times(2000,3000);tap("advanced-drawing-undo");times(0,1000,2000,3000)
        // One Cancel, rejected collision, or clipboard copy is not an artwork history edit.
        tap("advanced-drawing-undo");times(2000,3000);tap("advanced-drawing-undo");times(1000,3000)
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
    }
    @Test fun directTimingHandlesAreDraftOnlyUntilApplyAndNumericUpdateKeepsCurves(){
        orient("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
        tap("drawing-more");tap("drawing-open-advanced-animation");orient("advanced-drawing-animation",Configuration.ORIENTATION_LANDSCAPE)
        screen.waitUntil(15000){matchingTags("advanced-animation-layer-").isNotEmpty()};tap(matchingTags("advanced-animation-layer-").first())
        fun set(id:String,v:Float){node(id).performSemanticsAction(SemanticsActions.SetProgress){it(v)}}
        fun read(id:String)=node(id).fetchSemanticsNode().config[SemanticsProperties.StateDescription]
        fun custom(){tap("advanced-animation-edit-timing");tap("advanced-timing-mode-custom")}
        fun dragFirst():String{
            val graph=node("advanced-timing-graph");if(!visible("advanced-timing-graph"))graph.performScrollTo()
            val before=read("advanced-timing-graph")
            graph.performTouchInput{
                val inset=minOf(13.dp.toPx(),minOf(width,height)*.24f);val x=inset+.42f*(width-2*inset);val y=height-inset
                down(Offset(x,y));for(i in 1..7){advanceEventTime(22);moveTo(Offset(x-width*.18f*i/7,y-height*.42f*i/7))};up()
            }
            screen.waitUntil(5000){read("advanced-timing-graph")!=before};return read("advanced-timing-graph")
        }
        set("advanced-animation-playhead",0f);tap("advanced-animation-key-add")
        set("advanced-animation-playhead",1000f);set("advanced-animation-key-value",1f);tap("advanced-animation-key-add")
        set("advanced-animation-playhead",0f);custom()
        val original=read("advanced-timing-graph");dragFirst();tap("advanced-timing-cancel")
        assertEquals("Linear",read("advanced-animation-edit-timing"));custom();assertEquals(original,read("advanced-timing-graph"))
        val chosen=dragFirst();tap("advanced-timing-apply");screen.waitUntil(6000){read("advanced-animation-edit-timing")=="Custom: $chosen"}
        set("advanced-animation-key-value",.25f);tap("advanced-animation-key-apply");assertEquals("Custom: $chosen",read("advanced-animation-edit-timing"))
        tap("advanced-drawing-undo");assertEquals("Custom: $chosen",read("advanced-animation-edit-timing"))
        tap("advanced-drawing-undo");screen.waitUntil(6000){read("advanced-animation-edit-timing")=="Linear"}
    }

    @Test fun motionPathTimingHasItsOwnEditableCurveCancelPersistAndUndo(){
        orient("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
        tap("drawing-more");tap("drawing-open-advanced-animation");orient("advanced-drawing-animation",Configuration.ORIENTATION_LANDSCAPE)
        screen.waitUntil(15000){matchingTags("advanced-animation-layer-").isNotEmpty()};tap(matchingTags("advanced-animation-layer-").first())
        fun graph()=node("advanced-motion-timing-graph").fetchSemanticsNode().config[SemanticsProperties.StateDescription]
        fun changeStart(){
            val x=node("advanced-motion-timing-x");if(!visible("advanced-motion-timing-x"))x.performScrollTo()
            x.performTextReplacement("0.200");x.performImeAction();screen.waitUntil(6000){graph().startsWith("0.200,")}
        }
        fun begin(){tap("advanced-animation-motion");tap("advanced-animation-motion-easing-custom")}
        begin();val original=graph();changeStart();tap("advanced-animation-dialog-motion-close")
        begin();assertEquals(original,graph());changeStart();val changed=graph()
        tap("advanced-animation-motion-apply");tap("advanced-animation-motion")
        screen.waitUntil(6000){runCatching{graph()==changed}.getOrDefault(false)}
        tap("advanced-animation-dialog-motion-close");tap("advanced-drawing-undo");tap("advanced-animation-motion")
        node("advanced-animation-motion-remove").assertDoesNotExist()
        tap("advanced-animation-motion-easing-custom");assertEquals(original,graph())
    }

}
