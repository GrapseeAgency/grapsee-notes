package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.UUID
import kotlin.math.abs

/**
 * The two supplied studio pages are exercised through normal Home → Draw.
 * No launch bypass, demo artwork, fabricated canvas contents, or fake Save.
 * Run these journeys on a disposable emulator (synthetic titles and strokes).
 */
@RunWith(AndroidJUnit4::class)
class DrawingStudioJourneyTest {
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private val instrumentation get()=InstrumentationRegistry.getInstrumentation()

    private fun node(tag:String)=screen.onNodeWithTag(tag,useUnmergedTree=true)
    private fun waitTag(tag:String) {
        screen.waitUntil(15_000){screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().size==1}
    }
    private fun tap(tag:String,scroll:Boolean=false) {
        waitTag(tag)
        if(scroll) node(tag).performScrollTo()
        node(tag).assertIsDisplayed().performTouchInput{click()}
    }
    private fun open() {
        tap("home-draw")
        waitTag("drawing-canvas")
        node("drawing-canvas").assertIsDisplayed()
        screen.onNodeWithText("Untitled Drawing").assertExists()
    }
    private fun rename(title:String) {
        tap("drawing-title")
        node("drawing-title-input").performTextReplacement(title)
        tap("drawing-title-apply")
        screen.onNodeWithText(title).assertExists()
    }
    private fun ink(y:Float) {
        node("drawing-canvas").performTouchInput {
            val start=Offset(width*0.24f,height*y)
            down(start)
            for(i in 1..24){
                advanceEventTime(12)
                moveTo(Offset(width*(0.24f+0.5f*i/24f),height*y))
            }
            up()
        }
        screen.waitForIdle()
    }
    private data class Pixels(val width:Int,val height:Int,val rgb:IntArray) {
        fun difference(other:Pixels):Int {
            assertEquals("Canvas dimensions must remain stable",width,other.width)
            assertEquals(height,other.height)
            var changed=0
            for(y in height/10 until height-height/10)for(x in width/10 until width-width/10){
                val a=rgb[y*width+x];val b=other.rgb[y*width+x]
                if(maxOf(abs((a shr 16 and 255)-(b shr 16 and 255)),
                         abs((a shr 8 and 255)-(b shr 8 and 255)),abs((a and 255)-(b and 255)))>14) changed++
            }
            return changed
        }
    }
    private fun pixels():Pixels {
        screen.waitForIdle()
        val bitmap=node("drawing-canvas").captureToImage().asAndroidBitmap()
        val colors=IntArray(bitmap.width*bitmap.height)
        bitmap.getPixels(colors,0,bitmap.width,0,0,bitmap.width,bitmap.height)
        return Pixels(bitmap.width,bitmap.height,colors)
    }
    private fun capture(name:String) {
        screen.waitForIdle()
        instrumentation.uiAutomation.waitForIdle(250,4000)
        val folder=File(requireNotNull(instrumentation.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(folder.exists()||folder.mkdirs())
        val bitmap=requireNotNull(instrumentation.uiAutomation.takeScreenshot())
        try { File(folder,"drawing-"+name+".png").outputStream().use{check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it))} }
        finally {bitmap.recycle()}
    }
    private fun awaitSaved(title:String) {
        screen.waitUntil(15_000){screen.onAllNodesWithText("Saved",substring=false,useUnmergedTree=true).fetchSemanticsNodes().isNotEmpty()}
        screen.onNodeWithText(title).assertExists()
    }
    private fun reopen(title:String) {
        tap("drawing-back")
        waitTag("home-draw")
        // A genuine local note row created by Save, not a debug route or
        // a source-document injection. Search if current Home is scrolled.
        screen.onNodeWithContentDescription("Search notes").performClick()
        waitTag("search-input")
        node("search-input").performTextInput(title)
        val record=hasText(title) and hasClickAction() and !hasSetTextAction()
        screen.waitUntil(15_000){screen.onAllNodes(record).fetchSemanticsNodes().size==1}
        screen.onNode(record).performClick()
        val attachment=SemanticsMatcher("editable drawing attachment") {
            it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("detail-drawing-")==true
        }
        screen.waitUntil(15_000){screen.onAllNodes(attachment,useUnmergedTree=true).fetchSemanticsNodes().size==1}
        screen.onNode(attachment,useUnmergedTree=true).performScrollTo().performTouchInput{click()}
        waitTag("drawing-canvas")
        screen.onNodeWithText(title).assertExists()
    }

    @Test fun nativeCanvasDrawEraseUndoRedoLayersAndSaveReopen() {
        val title="Drawing fixture "+UUID.randomUUID().toString().take(8)
        open()
        // Real portrait composition: rail/controls and large editable surface.
        for(id in listOf("pencil","brush","ink","eraser","blend","shapes","select","layers","colour","guides","text","transform","import","fill"))
            node("drawing-toolbar-"+id).assertExists()
        val canvasBounds=node("drawing-canvas").fetchSemanticsNode().boundsInRoot
        val studioBounds=node("drawing-studio").fetchSemanticsNode().boundsInRoot
        assertTrue("Portrait canvas should retain the majority of editable space",
            canvasBounds.width>=studioBounds.width*0.68f && canvasBounds.height>=studioBounds.height*0.46f)
        node("drawing-undo").assertIsNotEnabled();node("drawing-redo").assertIsNotEnabled()
        capture("native-blank-canvas")
        rename(title)
        val blank=pixels()
        tap("drawing-toolbar-pencil")
        ink(0.37f)
        val drawn=pixels()
        val inkPixels=blank.difference(drawn)
        assertTrue("Real pencil gesture must change visible canvas pixels: "+inkPixels,inkPixels>60)
        tap("drawing-undo")
        val undone=pixels()
        assertTrue("Undo restores original paper",blank.difference(undone)<maxOf(15,inkPixels/8))
        tap("drawing-redo")
        val redone=pixels()
        assertTrue("Redo restores same stroke",drawn.difference(redone)<maxOf(15,inkPixels/8))
        tap("drawing-toolbar-eraser")
        // Wider actual brush control makes the original line clear without
        // requiring pixel-perfect hand retracing.
        node("drawing-brush-size").performTouchInput{click(Offset(width*0.75f,height*0.56f))}
        ink(0.37f)
        val erased=pixels()
        assertTrue("Eraser changes actual rendered stroke, not just tool selection",
            drawn.difference(erased)>40)
        assertTrue("Eraser removes stroke pixels instead of painting unrelated colour",
            blank.difference(erased)<inkPixels)
        tap("drawing-undo")
        val restored=pixels()
        assertTrue("Undo eraser restores original image",drawn.difference(restored)<maxOf(15,inkPixels/8))
        tap("drawing-layers");tap("drawing-layer-add")
        val layerRow=SemanticsMatcher("layer rows") { n->
            val tag=n.config.getOrNull(SemanticsProperties.TestTag).orEmpty()
            tag.matches(Regex("drawing-layer-[0-9a-fA-F-]{36}"))
        }
        screen.onAllNodes(layerRow,useUnmergedTree=true).assertCountEquals(2)
        tap("drawing-close-panel")
        tap("drawing-toolbar-ink")
        ink(0.64f)
        val layered=pixels()
        assertTrue("New layer receives actual ink",restored.difference(layered)>60)
        tap("drawing-save");awaitSaved(title)
        capture("native-layered-saved")
        reopen(title)
        val reopened=pixels()
        assertTrue("Reload shows the saved drawing, not a fresh blank",blank.difference(reopened)>80)
        assertTrue("Actual persisted two-layer image matches saved canvas",layered.difference(reopened)<maxOf(30,blank.difference(layered)/7))
        tap("drawing-layers")
        screen.onAllNodes(layerRow,useUnmergedTree=true).assertCountEquals(2)
        tap("drawing-close-panel")
    }

    @Test fun nativeCompleteToolsLibraryCategoriesSearchAndRealBrushSelection() {
        open();tap("drawing-tools");waitTag("drawing-library")
        capture("native-tools-library")
        // Independent inventory of all visible reference categories and one
        // genuine actionable tool in each. This fails if a row is ornamental.
        val expected=linkedMapOf("pencils" to "pencil.graphite","ink" to "ink.fine","painting" to "paint.watercolour",
            "textured" to "texture.grain","erasing" to "erase.hard","colour" to "color.pick",
            "shapes" to "shape.rectangle","vector" to "path.pen","selection" to "select.rect",
            "layers" to "layer.manage","transform" to "transform.move","guides" to "guide.grid",
            "canvas" to "paper.size","text" to "text.insert","diagrams" to "diagram.connector",
            "effects" to "effect.grayscale","materials" to "stamp.leaf","stylus" to "stylus.pressure",
            "animation" to "frame.manage","import-export" to "export.png","presets" to "preset.save")
        for((category,tool) in expected) {
            tap("drawing-category-"+category,true)
            waitTag("drawing-tool-"+tool)
            node("drawing-tool-"+tool).performScrollTo().assertIsDisplayed().assertHasClickAction()
            tap("drawing-close-panel")
        }
        node("drawing-search").performTextInput("Watercolour")
        waitTag("drawing-tool-paint.watercolour")
        node("drawing-tool-paint.watercolour").performScrollTo().assertIsDisplayed()
        tap("drawing-favourite-paint.watercolour",true)
        tap("drawing-filter-favourites",true)
        node("drawing-tool-paint.watercolour").assertIsDisplayed()
        tap("drawing-tool-paint.watercolour",true)
        waitTag("drawing-canvas")
        val paper=pixels();ink(0.50f);val coloured=pixels()
        assertTrue("Library-selected real brush draws on canvas",paper.difference(coloured)>40)
        tap("drawing-tools")
        tap("drawing-filter-recent",true)
        node("drawing-tool-paint.watercolour").performScrollTo().assertIsDisplayed()
        tap("drawing-filter-custom",true);node("drawing-custom-create").assertIsDisplayed()
        tap("drawing-filter-packs",true)
        node("drawing-pack-painting").performScrollTo().assertIsDisplayed()
    }

    // The normal system Documents UI is required; mocked activity result or
    // testing only an export-dialog label would never establish actual output.
    private fun externalClick(match:(String)->Boolean):Boolean {
        val root=instrumentation.uiAutomation.rootInActiveWindow?:return false
        if(root.packageName?.toString()?.contains("documentsui",ignoreCase=true)!=true)return false
        fun visit(n:AccessibilityNodeInfo):Boolean {
            if(n.isVisibleToUser&&listOfNotNull(n.text?.toString(),n.contentDescription?.toString()).any(match)){
                var current:AccessibilityNodeInfo?=n
                repeat(5){
                    val a=current
                    if(a!=null){if(a.isClickable&&a.performAction(AccessibilityNodeInfo.ACTION_CLICK))return true;current=a.parent}
                }
            }
            for(i in 0 until n.childCount)if(n.getChild(i)?.let(::visit)==true)return true
            return false
        }
        return visit(root)
    }
    private fun untilExternal(reason:String,action:()->Boolean) {
        val deadline=SystemClock.uptimeMillis()+20_000
        while(SystemClock.uptimeMillis()<deadline){if(action())return;SystemClock.sleep(300)}
        fail(reason)
    }

    @Test fun nativePngExportWritesDecodableArtworkThroughSystemPicker() {
        org.junit.Assume.assumeTrue(android.os.Build.FINGERPRINT.contains("generic") ||
            android.os.Build.MODEL.contains("sdk_gphone"))
        val title="FixtureDraw-"+UUID.randomUUID().toString().take(8)
        open();rename(title);tap("drawing-toolbar-pencil");ink(0.50f)
        tap("drawing-more");tap("drawing-export");tap("drawing-export-png")
        untilExternal("Actual DocumentsUI destination picker did not open"){
            instrumentation.uiAutomation.rootInActiveWindow?.packageName?.toString()?.contains("documentsui",true)==true
        }
        // Use the real Download root explicitly on the disposable emulator.
        untilExternal("Could not open system destination roots"){
            externalClick{it.equals("Show roots",true)||it.equals("Open navigation drawer",true)}
        }
        untilExternal("Downloads is not reachable in actual Files picker"){externalClick{it.equals("Downloads",true)}}
        untilExternal("Save button is unavailable in actual Files picker"){externalClick{it.equals("Save",true)}}
        screen.waitUntil(25_000){screen.onAllNodesWithText("Exported PNG successfully").fetchSemanticsNodes().isNotEmpty()}
        // This reads only the uniquely named synthetic artifact in the test
        // emulator, never a real user's storage or an unrelated file.
        val shell=instrumentation.uiAutomation.executeShellCommand("cat /sdcard/Download/"+title+".png")
        val bytes=ParcelFileDescriptor.AutoCloseInputStream(shell).use{it.readBytes()}
        assertTrue("A real PNG must be written to the selected location",bytes.size>200)
        assertArrayEquals(byteArrayOf(137.toByte(),80,78,71,13,10,26,10),bytes.copyOfRange(0,8))
        val bitmap=requireNotNull(BitmapFactory.decodeByteArray(bytes,0,bytes.size))
        try{
            assertTrue("PNG has actual document dimensions",bitmap.width>=64&&bitmap.height>=64)
            val centre=bitmap.getPixel(bitmap.width/2,bitmap.height/2)
            val background=bitmap.getPixel(bitmap.width/2,bitmap.height/4)
            assertTrue("Exported PNG contains the real drawn line",maxOf(abs(android.graphics.Color.red(centre)-android.graphics.Color.red(background)),
                abs(android.graphics.Color.green(centre)-android.graphics.Color.green(background)),abs(android.graphics.Color.blue(centre)-android.graphics.Color.blue(background)))>15)
        }finally{bitmap.recycle()}
        capture("native-png-export-confirmed")
    }
}
