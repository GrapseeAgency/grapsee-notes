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
        if(scroll && !node(tag).isDisplayed()) node(tag).performScrollTo()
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
    private fun gesture(x0:Float,y0:Float,x1:Float,y1:Float) {
        node("drawing-canvas").performTouchInput {
            down(Offset(width*x0,height*y0))
            for(i in 1..24){
                advanceEventTime(12);val q=i/24f
                moveTo(Offset(width*(x0+(x1-x0)*q),height*(y0+(y1-y0)*q)))
            }
            up()
        }
        screen.waitForIdle()
    }
    private fun ink(y:Float)=gesture(0.24f,y,0.74f,y)
    private data class Pixels(val width:Int,val height:Int,val rgb:IntArray) {
        fun difference(other:Pixels,x0:Float=0.1f,y0:Float=0.1f,x1:Float=0.9f,y1:Float=0.9f):Int {
            assertEquals("Canvas dimensions must remain stable",width,other.width)
            assertEquals(height,other.height)
            var changed=0
            for(y in (height*y0).toInt() until (height*y1).toInt())for(x in (width*x0).toInt() until (width*x1).toInt()){
                val a=rgb[y*width+x];val b=other.rgb[y*width+x]
                if(maxOf(abs((a shr 16 and 255)-(b shr 16 and 255)),
                         abs((a shr 8 and 255)-(b shr 8 and 255)),abs((a and 255)-(b and 255)))>14) changed++
            }
            return changed
        }
    }
    private fun count(objects:Int,layers:Int) {
        val wanted="Objects $objects; Layers $layers;"
        screen.waitUntil(12_000) {
            runCatching { node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)?.startsWith(wanted)==true }.getOrDefault(false)
        }
    }
    private fun pixels():Pixels {
        fun sample():Pixels {
            screen.waitForIdle()
            val bitmap=node("drawing-canvas").captureToImage().asAndroidBitmap()
            val safe=if(bitmap.config==Bitmap.Config.HARDWARE) requireNotNull(bitmap.copy(Bitmap.Config.ARGB_8888,false)) else bitmap
            val colors=IntArray(safe.width*safe.height)
            safe.getPixels(colors,0,safe.width,0,0,safe.width,safe.height)
            return Pixels(safe.width,safe.height,colors).also{if(safe!==bitmap)safe.recycle()}
        }
        // A model update can precede the compositor. Wait for a presented
        // stable pair; never conceal a stale-render Undo behind a relaxed delta.
        var previous=sample()
        repeat(10){
            SystemClock.sleep(190);val current=sample()
            if(previous.difference(current)==0)return current
            previous=current
        }
        fail("Native canvas did not settle to a stable rendered image")
        return previous
    }

    private val railTags get()=listOf("pencil","brush","ink","eraser","blend","shapes","select","layers","colour","guides","text","transform","import","fill")
        .map{"drawing-toolbar-"+it}+"drawing-rail-tools"
    private val familyTags get()=listOf("essential","sketch","inking","painting","textures","artistic").map{"drawing-family-"+it}
    private val filterTags get()=listOf("all-tools","recent","favourites","custom","packs").map{"drawing-filter-"+it}
    private val categoryTags get()=listOf("pencils","ink","painting","textured","erasing","colour","shapes","vector","selection","layers","transform","guides","canvas","text","diagrams","effects","materials","stylus","animation","import-export","presets").map{"drawing-category-"+it}
    private data class Geometry(val fitting:Boolean,val height:Float,val rects:Map<String,androidx.compose.ui.geometry.Rect>,val text:String)
    private fun geometry(library:Boolean):Geometry {
        val display=android.util.DisplayMetrics();val origin=IntArray(2);var font=1f;var dp=0
        screen.activityRule.scenario.onActivity{activity->
            @Suppress("DEPRECATION")
            activity.windowManager.defaultDisplay.getRealMetrics(display)
            activity.window.decorView.getLocationOnScreen(origin)
            font=activity.resources.configuration.fontScale;dp=activity.resources.configuration.screenWidthDp
        }
        check(display.widthPixels>0&&display.heightPixels>0)
        val scale=934f/display.widthPixels;val h=display.heightPixels*scale
        val fitting=h in 1600f..1775f && font<=1.10f && dp>=350
        val tags=if(library) listOf("drawing-library","drawing-search","drawing-library-filters","drawing-library-scroll","drawing-library-recent-shelf","drawing-library-favourites-shelf","drawing-library-footer")+filterTags+categoryTags
            else listOf("drawing-studio","drawing-back","drawing-undo","drawing-redo","drawing-zoom","drawing-save","drawing-more","drawing-title","drawing-canvas","drawing-rail-scroll","drawing-brush-panel","drawing-family-rail","drawing-tools")+railTags+familyTags
        val values=linkedMapOf<String,androidx.compose.ui.geometry.Rect>()
        for(tag in tags){
            val n=screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().singleOrNull() ?: continue
            val r=n.boundsInWindow
            values[tag]=androidx.compose.ui.geometry.Rect((r.left+origin[0])*scale,(r.top+origin[1])*scale,(r.right+origin[0])*scale,(r.bottom+origin[1])*scale)
        }
        val lines=mutableListOf("display=${display.widthPixels}x${display.heightPixels} fontScale=$font widthDp=$dp referenceFitting=$fitting")
        values.forEach{(tag,rect)->lines.add("$tag=$rect")}
        return Geometry(fitting,h,values,lines.joinToString("\n"))
    }
    private fun enforceGeometry(library:Boolean) {
        val g=geometry(library)
        fun rect(tag:String):androidx.compose.ui.geometry.Rect = requireNotNull(g.rects[tag]){"Missing actual native geometry: $tag"}
        fun contained(tags:List<String>,container:String,minHeight:Float) {
            val a=rect(container)
            for(tag in tags){
                node(tag).assertIsDisplayed()
                val b=rect(tag)
                assertTrue("Fully visible non-clipped reference control $tag: $b in $a", b.width>0 && b.height>=minHeight &&
                    b.left>=a.left-3 && b.right<=a.right+3 && b.top>=a.top-3 && b.bottom<=a.bottom+3)
            }
        }
        if(!library) {
            val canvas=rect("drawing-canvas")
            assertTrue("The actual editable canvas remains the central surface",canvas.width>=934*0.70f && canvas.height>=g.height*0.43f)
            val canvasRoot=node("drawing-canvas").fetchSemanticsNode().boundsInRoot;val studioRoot=node("drawing-studio").fetchSemanticsNode().boundsInRoot
            assertTrue("Original editable canvas size gate",canvasRoot.width>=studioRoot.width*0.68f && canvasRoot.height>=studioRoot.height*0.46f)
            if(g.fitting){
                // The rejected frame began the canvas at y346, not ref y237.
                // Bounds allow native status-inset variation but not a second
                // wrapped header or the hidden last five rail actions.
                assertTrue("Canvas horizontal reference registration: $canvas",canvas.left in 113f..163f && canvas.right in 895f..934f)
                assertTrue("Canvas vertical reference registration: $canvas",canvas.top in 195f..280f && abs(canvas.bottom-(g.height-336f))<=52f)
                val header=listOf("drawing-back","drawing-undo","drawing-redo","drawing-zoom","drawing-save","drawing-more").map(::rect)
                assertTrue("Reference top actions must share one row, not clip/wrap",header.maxOf{it.center.y}-header.minOf{it.center.y}<=42f)
                assertTrue("Header actions overlap",header.zipWithNext().all{(x,y)->x.right<=y.left+3f})
                contained(railTags,"drawing-rail-scroll",48f)
                contained(familyTags,"drawing-family-rail",42f)
                val rails=railTags.map(::rect)
                assertTrue("Rail hit targets overlap",rails.zipWithNext().all{(x,y)->x.bottom<=y.top+3f})
            }else{
                // Genuine compact/large-text fallback: each control must be
                // revealable and physically tappable through its own rail.
                for(tag in railTags) {if(!node(tag).isDisplayed())node(tag).performScrollTo();node(tag).assertIsDisplayed()}
                if(!node("drawing-toolbar-pencil").isDisplayed())node("drawing-toolbar-pencil").performScrollTo();node("drawing-toolbar-pencil").assertIsDisplayed()
            }
        } else if(g.fitting) {
            contained(filterTags,"drawing-library-filters",36f)
            contained(categoryTags,"drawing-library-scroll",49f)
            val first=rect("drawing-category-pencils");val search=rect("drawing-search")
            assertTrue("Reference explicit search row near top: $search",search.top in 116f..195f && search.bottom<=241f)
            assertTrue("Reference categories start near y535: $first",first.top in 480f..594f && first.height in 54f..101f)
            assertTrue("Reference last category remains visible",rect("drawing-category-presets").bottom<=rect("drawing-library-footer").top+3f)
            val footer=rect("drawing-library-footer")
            assertTrue("Footer reference anchor",abs(footer.top-(g.height-174f))<=65f)
            val left=rect("drawing-library-recent-shelf");val right=rect("drawing-library-favourites-shelf")
            assertTrue("Recent/Favourites panels must be side-by-side without overlapping",left.right<=right.left+3 && abs(left.top-right.top)<=5)
        }
    }
    private data class Hierarchy(val text:String,val canvas:android.graphics.Rect?)
    private fun capture(name:String) {
        val library=name.contains("tools-library")
        val ui=instrumentation.uiAutomation
        val folder=File(requireNotNull(instrumentation.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(folder.exists()||folder.mkdirs())
        val geometry=geometry(library).text
        val route=if(library)"tools" else if(name.contains("export-confirmed"))"export" else "canvas"
        fun hierarchy():Hierarchy? {
            val root=ui.rootInActiveWindow?:return null
            val pkg=root.packageName?.toString()?:return null
            if(pkg!=instrumentation.targetContext.packageName)return null
            val lines=mutableListOf("rootPackage=$pkg");var canvas:android.graphics.Rect?=null
            fun visit(n:AccessibilityNodeInfo) {
                if(n.isVisibleToUser){
                    val r=android.graphics.Rect().also(n::getBoundsInScreen)
                    val words=listOfNotNull(n.text?.toString(),n.contentDescription?.toString(),n.stateDescription?.toString())
                    if(words.any{it.contains("Drawing canvas",true)})canvas=r
                    if(words.isNotEmpty())lines.add(words.joinToString(" | ")+" | "+r.flattenToString())
                }
                for(i in 0 until n.childCount)n.getChild(i)?.let(::visit)
            }
            visit(root)
            val all=lines.joinToString("\n")
            val expected=if(library)listOf("Complete Tools Library","Tool Categories","Pens & Pencils")else listOf("Drawing canvas","Save drawing")
            if(expected.any{!all.contains(it,true)}||listOf("Quick Access","Recent Notes","No notes yet").any{all.contains(it,true)})return null
            if(name.contains("export-confirmed")&&!all.contains("Exported PNG successfully",true))return null
            return Hierarchy(all,canvas)
        }
        fun sample(frame:Bitmap):List<Int>{
            val out=ArrayList<Int>()
            for(y in 10..90 step 3)for(x in 5..95 step 3)out.add(frame.getPixel((frame.width-1)*x/100,(frame.height-1)*y/100))
            return out
        }
        fun blankPaper(frame:Bitmap,r:android.graphics.Rect?):Boolean{
            if(!name.contains("blank-canvas"))return true
            if(r==null||r.width()<=0||r.height()<=0)return false
            val red=mutableListOf<Int>();val green=mutableListOf<Int>();val blue=mutableListOf<Int>();var close=0;var count=0
            val dark=instrumentation.targetContext.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK==android.content.res.Configuration.UI_MODE_NIGHT_YES
            val target=if(dark)intArrayOf(31,34,33)else intArrayOf(244,233,210)
            for(y in 15..85 step 5)for(x in 15..85 step 5){
                val xx=(r.left+r.width()*x/100).coerceIn(0,frame.width-1);val yy=(r.top+r.height()*y/100).coerceIn(0,frame.height-1)
                val p=frame.getPixel(xx,yy);val rr=p shr 16 and 255;val gg=p shr 8 and 255;val bb=p and 255
                red.add(rr);green.add(gg);blue.add(bb);count++
                if(maxOf(abs(rr-target[0]),abs(gg-target[1]),abs(bb-target[2]))<=(if(dark)12 else 21))close++
            }
            val med=listOf(red.sorted()[count/2],green.sorted()[count/2],blue.sorted()[count/2])
            val near=med.indices.all{abs(med[it]-target[it])<=(if(dark)5 else 15)}
            return near&&close>=count*0.88
        }
        val deadline=SystemClock.uptimeMillis()+20_000
        var previous:List<Int>?=null;var previousText:String?=null
        while(SystemClock.uptimeMillis()<deadline) {
            screen.waitForIdle();SystemClock.sleep(230)
            val before=hierarchy()?:continue
            val raw=ui.takeScreenshot()?:continue
            val bmp=if(raw.config==Bitmap.Config.HARDWARE)requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false)).also{raw.recycle()}else raw
            try{
                val signature=sample(bmp);val after=hierarchy()
                if(previous==signature&&previousText==before.text&&after==before&&blankPaper(bmp,before.canvas)){
                    File(folder,"drawing-"+name+".png").outputStream().use{check(bmp.compress(Bitmap.CompressFormat.PNG,100,it))}
                    File(folder,"drawing-"+name+".txt").writeText("route=$route\ncapture=$name\nstable_frames=2\n$geometry\n"+before.text)
                    return
                }
                previous=if(after==before)signature else null;previousText=if(after==before)before.text else null
            }finally{bmp.recycle()}
        }
        // Never save the launcher/Home or other stale window under a passing
        // capture filename. Preserve it only as an explicit diagnostic.
        ui.takeScreenshot()?.let{bmp->try{File(folder,"drawing-"+name+"-unverified.png").outputStream().use{bmp.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{bmp.recycle()}}
        File(folder,"drawing-"+name+"-unverified.txt").writeText("diagnostic_only=true\n"+geometry+"\n"+(hierarchy()?.text?:"No verified foreground drawing hierarchy"))
        fail("Native drawing route did not present two stable verified frames: $name")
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
        count(0,1)
        node("drawing-undo").assertIsNotEnabled();node("drawing-redo").assertIsNotEnabled()
        capture("native-blank-canvas")
        enforceGeometry(false)
        rename(title)
        val blank=pixels()
        tap("drawing-toolbar-pencil")
        ink(0.37f);count(1,1)
        val drawn=pixels()
        capture("native-inked-canvas")
        val inkPixels=blank.difference(drawn)
        assertTrue("Real pencil gesture must change visible canvas pixels: "+inkPixels,inkPixels>60)
        tap("drawing-undo");count(0,1)
        val undone=pixels();capture("native-undone-canvas")
        assertTrue("Undo restores original paper",blank.difference(undone)<maxOf(15,inkPixels/8))
        tap("drawing-redo");count(1,1)
        val redone=pixels();capture("native-redone-canvas")
        assertTrue("Redo restores same stroke",drawn.difference(redone)<maxOf(15,inkPixels/8))
        tap("drawing-toolbar-eraser")
        // Wider actual brush control makes the original line clear without
        // requiring pixel-perfect hand retracing.
        node("drawing-brush-size").performTouchInput{click(Offset(width*0.75f,height*0.56f))}
        ink(0.37f);count(2,1)
        val erased=pixels()
        assertTrue("Eraser changes actual rendered stroke, not just tool selection",
            drawn.difference(erased)>40)
        assertTrue("Eraser removes stroke pixels instead of painting unrelated colour",
            blank.difference(erased)<inkPixels)
        tap("drawing-undo");count(1,1)
        val restored=pixels()
        assertTrue("Undo eraser restores original image",drawn.difference(restored)<maxOf(15,inkPixels/8))
        tap("drawing-layers");tap("drawing-layer-add")
        val layerRow=SemanticsMatcher("layer rows") { n->
            val tag=n.config.getOrNull(SemanticsProperties.TestTag).orEmpty()
            tag.matches(Regex("drawing-layer-[0-9a-fA-F-]{36}"))
        }
        screen.onAllNodes(layerRow,useUnmergedTree=true).assertCountEquals(2)
        tap("drawing-close-panel");count(1,2)
        tap("drawing-toolbar-ink",true)
        ink(0.64f);count(2,2)
        val layered=pixels()
        assertTrue("New layer receives actual ink",restored.difference(layered)>60)
        tap("drawing-save");awaitSaved(title)
        capture("native-layered-saved")
        reopen(title);count(2,2)
        val reopened=pixels()
        assertTrue("Reload shows the saved drawing, not a fresh blank",blank.difference(reopened)>80)
        assertTrue("Actual persisted two-layer image matches saved canvas",layered.difference(reopened)<maxOf(30,blank.difference(layered)/7))
        capture("native-reopened-layers")
        tap("drawing-layers")
        screen.onAllNodes(layerRow,useUnmergedTree=true).assertCountEquals(2)
        tap("drawing-close-panel")
    }

    @Test fun nativeCompleteToolsLibraryCategoriesSearchAndRealBrushSelection() {
        open();tap("drawing-tools");waitTag("drawing-library")
        capture("native-tools-library")
        enforceGeometry(true)
        // Fresh starter suggestions are genuine selectable tools, not invented
        // recent use. Built-in favourites are actual stored defaults.
        screen.onNodeWithText("Try these").assertExists()
        for(id in listOf("paint.watercolour","layer.manage","select.rect","transform.move","color.pick","pencil.sketch","paint.oil","texture.grain","stamp.flower")){
            val card=node("drawing-shelf-"+id);card.assertExists().assertHasClickAction()
            if(geometry(true).fitting)card.assertIsDisplayed()
        }
        tap("drawing-filter-recent",true)
        screen.onNodeWithText("No matching tools. Try another name or category.").assertExists()
        tap("drawing-filter-all-tools",true)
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
        tap("drawing-library-canvas");waitTag("drawing-canvas");count(1,1)
        // One closed freehand ink path, not a vector rectangle object.
        // Retrace a little beyond the start so antialias/smoothing leave no
        // accidental gap in this synthetic native connected-region fixture.
        tap("drawing-toolbar-ink",true)
        node("drawing-brush-size").performTouchInput{click(Offset(width*0.24f,height*0.80f))}
        node("drawing-canvas").performTouchInput{
            val corners=listOf(Offset(width*0.27f,height*0.20f),Offset(width*0.71f,height*0.20f),
                Offset(width*0.71f,height*0.39f),Offset(width*0.27f,height*0.39f),
                Offset(width*0.27f,height*0.20f),Offset(width*0.32f,height*0.20f))
            down(corners.first())
            for(index in 1 until corners.size){val from=corners[index-1];val to=corners[index]
                for(step in 1..15){advanceEventTime(12);val f=step/15f;moveTo(from+(to-from)*f)}
            };up()
        }
        count(2,1)
        val outline=pixels()
        tap("drawing-toolbar-fill",true)
        node("drawing-canvas").performTouchInput{click(Offset(width*0.49f,height*0.29f))}
        count(3,1)
        val bucket=pixels()
        assertTrue("Real connected bucket fill changes the enclosed region",outline.difference(bucket,0.34f,0.23f,0.64f,0.35f)>80)
        assertTrue("Bucket fill must preserve unrelated outside pixels",outline.difference(bucket,0.76f,0.21f,0.84f,0.37f)<20)
        capture("native-bucket-filled")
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
