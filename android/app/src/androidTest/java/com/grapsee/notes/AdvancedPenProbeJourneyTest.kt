package com.grapsee.notes

import android.content.res.Configuration
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Synthetic Android MotionEvents are dispatched to the real Compose input pad.
 * This checks native event handling, not the behavior of a physical stylus driver. */
@RunWith(AndroidJUnit4::class)
class AdvancedPenProbeJourneyTest{
    @get:Rule val rule=createAndroidComposeRule<NotesActivity>()
    private fun node(id:String)=rule.onNodeWithTag(id,useUnmergedTree=true)
    private fun visible(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun tap(id:String){rule.waitUntil(20000){rule.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1};if(!visible(id))node(id).performScrollTo();node(id).assertIsDisplayed().performTouchInput{click()}}
    private fun orient(tag:String,expected:Int){rule.waitUntil(30000){var v=0;rule.activityRule.scenario.onActivity{v=it.resources.configuration.orientation};v==expected&&visible(tag)}}
    private fun props()=arrayOf(MotionEvent.PointerProperties().apply{id=7;toolType=MotionEvent.TOOL_TYPE_STYLUS})
    private fun coords(x:Float,y:Float,p:Float,tilt:Float)=arrayOf(MotionEvent.PointerCoords().apply{this.x=x;this.y=y;pressure=p;size=.15f;setAxisValue(MotionEvent.AXIS_TILT,tilt)})
    private fun event(down:Long,time:Long,action:Int,points:Array<MotionEvent.PointerCoords>)=
        MotionEvent.obtain(down,time,action,1,props(),points,0,0,1f,1f,0,0,InputDevice.SOURCE_STYLUS,0)
    @Test fun coalescedSamplesKeepIndependentForceTiltAndTime(){
        val t=100L;val e=event(t,t,MotionEvent.ACTION_MOVE,coords(20f,30f,.2f,.1f))
        try{e.addBatch(t+10,coords(30f,40f,.42f,.3f),0);e.addBatch(t+20,coords(40f,50f,1.18f,.7f),0)
            val result=AdvancedPenEvents.samples(e,0);assertEquals(3,result.size);assertEquals(listOf(true,true,false),result.map{it.historical})
            assertEquals(listOf(t,t+10,t+20),result.map{it.timeMs});assertEquals(.42,result[1].pressure,.0001)
            assertEquals(1.18,result[2].pressure,.0001);assertEquals(.7/(Math.PI/2),result[2].tilt,.0001);assertEquals(20f,result[0].x,.001f)
        }finally{e.recycle()}
    }
    @Test fun realWorkspaceRequiresThreeStylusContactsAndShowsHistoricalResponse(){
        orient("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
        tap("drawing-more");tap("drawing-open-advanced-stylus");orient("advanced-drawing-stylus",Configuration.ORIENTATION_LANDSCAPE)
        val pad="advanced-stylus-calibration-target";tap("advanced-stylus-calibrate");if(!visible(pad))node(pad).performScrollTo()
        node(pad).performTouchInput{click()};node(pad).assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription,"Target 1 of 3"))
        fun stroke(nx:Double,ny:Double,batch:Boolean=false){
            node(pad).performScrollTo();val rect=node(pad).fetchSemanticsNode().boundsInWindow
            val view=PenPadViewport(rect.width.toDouble(),rect.height.toDouble(),1080,1536);val q=view.onPad(GeometryPoint(nx,ny))
            val x=rect.left+q.x.toFloat();val y=rect.top+q.y.toFloat()
            rule.activityRule.scenario.onActivity{activity->
                val t=SystemClock.uptimeMillis()
                fun send(e:MotionEvent){try{activity.dispatchTouchEvent(e)}finally{e.recycle()}}
                send(event(t,t,MotionEvent.ACTION_DOWN,coords(x,y,.2f,.15f)))
                if(batch){val m=event(t,t+5,MotionEvent.ACTION_MOVE,coords(x+1,y,.3f,.2f));m.addBatch(t+12,coords(x+2,y,.5f,.4f),0);m.addBatch(t+19,coords(x+3,y,.7f,.7f),0);send(m)}
                send(event(t,t+25,MotionEvent.ACTION_UP,coords(x,y,.6f,.6f)))
            };rule.waitForIdle()
        }
        for((i,target) in AdvancedPenCalibration.targets.withIndex()){
            stroke(target.x-4.0/1080,target.y+3.0/1536)
            if(i<2)node(pad).assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription,"Target ${i+2} of 3"))
        }
        node("advanced-stylus-probe-status").assertTextContains("Three-point application offset saved",substring=true)
        val text=node("advanced-stylus-offset").fetchSemanticsNode().config[SemanticsProperties.Text].single().text
        val nums=Regex("-?[0-9]+(?:\\.[0-9]+)?").findAll(text).map{it.value.toDouble()}.toList()
        assertEquals(4.0,nums[0],.02);assertEquals(-3.0,nums[1],.02)
        stroke(.5,.5,true);node("advanced-stylus-probe-readout").assertTextContains("2 historical",substring=true)
        tap("advanced-stylus-calibration-reset");node("advanced-stylus-offset").assertTextContains("0.000, 0.000",substring=true)
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
    }
}
