package com.grapsee.notes

import android.content.res.Configuration
import android.content.ContentValues
import android.graphics.Color
import android.os.Environment
import android.provider.MediaStore
import android.view.accessibility.AccessibilityNodeInfo
import java.io.ByteArrayOutputStream
import java.util.UUID
import org.junit.Assume.assumeTrue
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
import kotlin.math.abs

/** Normal Home -> unsaved drawing -> actual advanced landscape controls.
 * Never forces landscape or writes an artificial document through a model/test hook. */
@RunWith(AndroidJUnit4::class)
class AdvancedGeometryWorkspaceJourneyTest{
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun visible(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun closeIme(){
        var shown=false
        screen.activityRule.scenario.onActivity{a->if(android.os.Build.VERSION.SDK_INT>=30)shown=a.window.decorView.rootWindowInsets?.isVisible(WindowInsets.Type.ime())==true}
        if(shown)ParcelFileDescriptor.AutoCloseInputStream(InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
    }
    private fun tap(id:String){
        screen.waitUntil(20000){screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1}
        if(!visible(id)){closeIme();if(!visible(id))node(id).performScrollTo()}
        node(id).assertIsDisplayed().performTouchInput{click()}
    }
    private fun orientation():Int{var value=Configuration.ORIENTATION_UNDEFINED;runCatching{screen.activityRule.scenario.onActivity{value=it.resources.configuration.orientation}};return value}
    private fun orient(id:String,value:Int){screen.waitUntil(30000){orientation()==value&&visible(id)};assertEquals(value,orientation());node(id).assertIsDisplayed()}
    private fun description()=node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription).orEmpty()
    private fun count(n:Int){screen.waitUntil(15000){runCatching{description().startsWith("Objects $n;")}.getOrDefault(false)}}
    private fun selected(n:Int){screen.waitUntil(15000){runCatching{description().contains("Selected objects $n;")}.getOrDefault(false)}}
    private fun draw(x0:Float,y0:Float,x1:Float,y1:Float){
        node("drawing-canvas").assertIsDisplayed().performTouchInput{
            down(Offset(width*x0,height*y0));for(i in 1..20){advanceEventTime(10);moveTo(Offset(width*(x0+(x1-x0)*i/20),height*(y0+(y1-y0)*i/20)))};up()
        }
    }
    private data class Frame(val width:Int,val height:Int,val pixels:IntArray)
    private fun pixels():Frame{
        fun one():Frame{screen.waitForIdle();val image=node("drawing-canvas").captureToImage().asAndroidBitmap()
            val b=if(image.config==Bitmap.Config.HARDWARE)checkNotNull(image.copy(Bitmap.Config.ARGB_8888,false))else image
            val pixels=IntArray(b.width*b.height);try{b.getPixels(pixels,0,b.width,0,0,b.width,b.height);return Frame(b.width,b.height,pixels)}finally{if(b!==image)b.recycle()}}
        var before=one();repeat(12){SystemClock.sleep(160);val after=one();if(before.width==after.width&&before.height==after.height&&before.pixels.contentEquals(after.pixels))return after;before=after}
        fail("Actual drawing canvas did not settle");return before
    }
    private fun same(a:Frame,b:Frame){assertEquals(a.width,b.width);assertEquals(a.height,b.height);assertArrayEquals(a.pixels,b.pixels)}
    private fun open(id:String){tap("drawing-more");tap("drawing-open-advanced-$id");orient("advanced-drawing-$id",Configuration.ORIENTATION_LANDSCAPE)}
    private fun start():Pair<Frame,Frame>{
        orient("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(0)
        val blank=pixels();draw(.22f,.22f,.42f,.22f);count(1);val marked=pixels();assertFalse(blank.pixels.contentEquals(marked.pixels));return blank to marked
    }
    private fun number(id:String,value:String){
        if(!visible(id))node(id).performScrollTo();node(id).assertIsDisplayed().performClick()
        node(id).performTextReplacement(value);node(id).performImeAction();closeIme()
    }
    private fun vectors():List<String>{
        val matches=SemanticsMatcher("actual vector object list entry"){it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("advanced-vector-object-")==true}
        return screen.onAllNodes(matches,useUnmergedTree=true).fetchSemanticsNodes().mapNotNull{it.config.getOrNull(SemanticsProperties.TestTag)}.distinct()
    }
    @Test fun directPenBuildsThreeRealAnchorsAndNodeCommitUndoesAsOne(){
        start();open("vector-paths");tap("advanced-vector-new-path")
        draw(.37f,.42f,.37f,.42f);draw(.52f,.46f,.57f,.50f);draw(.61f,.58f,.61f,.58f)
        count(1);tap("advanced-pen-finish");count(2);selected(1)
        val before=pixels();draw(.52f,.46f,.46f,.55f);count(2)
        val moved=pixels();assertFalse(before.pixels.contentEquals(moved.pixels))
        tap("advanced-drawing-undo");count(2)
        tap("advanced-drawing-undo");count(1);tap("advanced-drawing-redo");count(2)
    }
    @Test fun actualEditableStickerShelfPlacesSelectionThenRemovesShelfEntryWithoutDeletingArtwork(){
        start();open("shapes");tap("advanced-shape-rectangle");tap("advanced-footer-add");count(2);selected(1)
        tap("advanced-drawing-more");tap("advanced-drawing-open-materials");tap("advanced-material-kind-stamps")
        tap("advanced-material-editable-stickers")
        node("advanced-sticker-name").performTextReplacement("Ink badge");closeIme();tap("advanced-sticker-capture")
        tap("advanced-sticker-insert");tap("advanced-sticker-remove");tap("advanced-sticker-confirm-remove");tap("advanced-sticker-shelf-close")
        count(3);tap("advanced-drawing-undo");count(2)
    }
    @Test fun realMangaToneInspectorChangesPersistAcrossWorkspaceNavigation(){
        start();open("effects");tap("advanced-effect-open-search");tap("advanced-effect-choice-manga-screentone")
        tap("advanced-tone-pattern-0-cross");tap("advanced-tone-cancel-0");node("advanced-tone-pattern-0-dots").performScrollTo().assertIsSelected()
        tap("advanced-tone-pattern-0-lines");tap("advanced-tone-preserve-0");tap("advanced-tone-apply-0")
        tap("advanced-drawing-more");tap("advanced-drawing-open-materials")
        tap("advanced-drawing-more");tap("advanced-drawing-open-effects");tap("advanced-effect-tab-effects")
        node("advanced-tone-pattern-0-lines").performScrollTo().assertIsSelected()
    }
    @Test fun actualLandscapeShapesVectorNodesBooleanUndoAndPortraitReturn(){
        val (_,marked)=start();open("shapes")
        tap("advanced-shape-rectangle");tap("advanced-footer-add");count(2)
        // Exact physical X via actual native editable geometry field (IME Done).
        number("advanced-shape-rect-x","128")
        node("advanced-shape-rect-x").assertTextEquals("128.0 px")
        tap("advanced-shape-ellipse");tap("advanced-footer-add");count(3)
        tap("advanced-footer-path");orient("advanced-drawing-vector-paths",Configuration.ORIENTATION_LANDSCAPE)
        screen.waitUntil(15000){vectors().size==2};val ids=vectors();tap(ids[0]);selected(1)
        screen.onNodeWithText("4 editable nodes").assertExists()
        tap("advanced-vector-node-add")
        screen.onNodeWithText("5 editable nodes").assertExists();count(3)
        tap("advanced-vector-multiple");tap(ids[1]);selected(2)
        tap("advanced-vector-boolean-union");count(2);screen.waitUntil(15000){vectors().size==1}
        tap("advanced-drawing-undo");count(3);screen.waitUntil(15000){vectors().size==2}
        // Return to the same normal portrait document; original ink still exists, actual added geometry is persisted in memory.
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(3)
        val beforeTransform=pixels();assertFalse("Actual vector artwork must be visible on original portrait canvas",marked.pixels.contentEquals(beforeTransform.pixels))
        open("transform");if(!description().contains("Selected objects 2;")){if(visible("advanced-transform-select-all"))tap("advanced-transform-select-all")else{tap("advanced-transform-tab-arrange");tap("advanced-transform-arrange-select-all");tap("advanced-transform-tab-transform")}}
        tap("advanced-transform-mode-scale");number("advanced-transform-scale-x","125");tap("advanced-transform-apply");count(3)
        screen.onNodeWithText("Transform applied to actual selected artwork.",substring=true).assertExists()
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(3)
        assertFalse("Actual transformed geometry must change original portrait pixels",beforeTransform.pixels.contentEquals(pixels().pixels))
    }
    private fun measured(unit:String):Double{
        val found=screen.onAllNodesWithText("Length:",substring=true,useUnmergedTree=true)
        screen.waitUntil(15000){runCatching{found.fetchSemanticsNodes().size==1}.getOrDefault(false)}
        val label=found.fetchSemanticsNodes().single().config.getOrNull(SemanticsProperties.Text)?.joinToString(" "){it.text}.orEmpty()
        val match=Regex("Length: ([0-9.]+) ${Regex.escape(unit)}").find(label)
        return checkNotNull(match){"Actual measurement receipt missing: $label"}.groupValues[1].toDouble()
    }
    @Test fun actualLandscapePerspectiveGridAndMeasuredPhysicalUnitsDoNotChangeInk(){
        val (_,marked)=start();open("guides")
        tap("advanced-guide-grid-square");tap("advanced-guide-tab-perspective");tap("advanced-guide-perspective-two")
        node("advanced-guide-perspective-two").assertIsSelected()
        node("advanced-guide-vp-0-x").assertExists();number("advanced-guide-vp-1-y","700")
        val vp=node("advanced-guide-vp-1-y").fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text.orEmpty();assertTrue(vp.startsWith("700"))
        tap("advanced-guide-tab-measure");tap("advanced-guide-measure-unit-px");tap("advanced-guide-measure-start")
        draw(.42f,.5f,.58f,.5f);val px=measured("px");assertTrue("Actual horizontal paper distance must be positive",px>5.0)
        tap("advanced-guide-measure-unit-cm");tap("advanced-guide-measure-start");draw(.42f,.5f,.58f,.5f);val cm=measured("cm")
        assertEquals("Calibrated 300 dpi default: same physical endpoints after changing units",px*2.54/300.0,cm,.025)
        count(1);tap("advanced-guide-measure-exit");tap("advanced-guide-clear");tap("advanced-drawing-back")
        orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1)
        same(marked,pixels())
    }

    private fun assertDiagramCounts(nodes:Int,edges:Int){
        tap("advanced-diagram-tab-data")
        screen.onNodeWithText("Real Nodes ($nodes)",useUnmergedTree=true).assertExists()
        screen.onNodeWithText("Connectors ($edges)",useUnmergedTree=true).assertExists()
    }
    private fun addDiagramNode(label:String){
        tap("advanced-diagram-add-node");node("advanced-diagram-node-title").assertIsDisplayed().performTextInput(label)
        closeIme();tap("advanced-diagram-node-apply")
    }
    private fun diagramNode(label:String):String{
        val matches=SemanticsMatcher("actual diagram node '$label'"){it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("advanced-diagram-node-")==true}
        val found=screen.onAllNodes(matches,useUnmergedTree=true).fetchSemanticsNodes().filter{actual->
            actual.config.getOrNull(SemanticsProperties.Text)?.any{it.text==label}==true||actual.children.any{child->child.config.getOrNull(SemanticsProperties.Text)?.any{it.text==label}==true}
        }.mapNotNull{it.config.getOrNull(SemanticsProperties.TestTag)}
        return found.distinct().single()
    }
    @Test fun actualDiagramNodesSmartConnectorMoveRemoveUndoRemainOnSamePortraitArtwork(){
        val (_,marked)=start();open("diagrams");tap("advanced-diagram-kind-flowchart")
        assertDiagramCounts(0,0)
        addDiagramNode("Native Start");assertDiagramCounts(1,0)
        addDiagramNode("Native Review");assertDiagramCounts(2,1)
        // The actual auto-connected edge is a graph-data record, not a fabricated preview.
        screen.onNodeWithText("Native Start → Native Review",useUnmergedTree=true).assertExists()
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
        val connected=pixels();assertFalse("Actual flowchart nodes and connected edge must render",marked.pixels.contentEquals(connected.pixels))
        open("diagrams");assertDiagramCounts(2,1);tap(diagramNode("Native Review"));tap("advanced-diagram-tab-layout")
        val tag="advanced-diagram-node-rect-x"
        fun physical(id:String)=node(id).fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text.orEmpty().substringBefore(' ').toDouble()
        val old=physical(tag);val y=physical("advanced-diagram-node-rect-y");val w=physical("advanced-diagram-node-rect-width");val h=physical("advanced-diagram-node-rect-height")
        val dx=if(old+w<950.0)90.0 else -90.0
        // Actual default document 1080×1536, real fit viewport (no force/hidden model mutation).
        node("drawing-canvas").assertIsDisplayed().performTouchInput{
            val scale=minOf(width/1080f,height/1536f);val x0=(width-1080f*scale)/2+(old+w/2).toFloat()*scale;val y0=(height-1536f*scale)/2+(y+h/2).toFloat()*scale
            down(Offset(x0,y0));for(i in 1..16){advanceEventTime(12);moveTo(Offset(x0+dx.toFloat()*scale*i/16,y0))};up()
        }
        screen.waitUntil(15000){runCatching{abs(physical(tag)-old-dx)<4.0}.getOrDefault(false)}
        tap("advanced-drawing-undo");screen.waitUntil(15000){runCatching{abs(physical(tag)-old)<.2}.getOrDefault(false)}
        val moved=if(old<350.0)640 else 128
        number(tag,moved.toString());node(tag).assertTextEquals("$moved.0 px")
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT)
        val after=pixels();assertFalse("Actual node and attached connector must follow the edit",after.pixels.contentEquals(connected.pixels))
        tap("drawing-undo");same(connected,pixels())
        open("diagrams");assertDiagramCounts(2,1);tap(diagramNode("Native Review"));tap("advanced-diagram-remove-node");tap("advanced-diagram-remove-confirm")
        assertDiagramCounts(1,0);tap("advanced-drawing-undo");assertDiagramCounts(2,1)
        screen.onNodeWithText("Native Start → Native Review",useUnmergedTree=true).assertExists()
        tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);same(connected,pixels())
    }

    @Test fun selectedDiagramPaintPreviewsWithoutEditingUntilApplyAndUndoRestoresExactArtwork(){
        start();open("diagrams");addDiagramNode("Ink");addDiagramNode("Paper");assertDiagramCounts(2,1)
        tap(diagramNode("Paper"));tap("advanced-diagram-tab-style");val baseline=pixels()
        fun stageColor(key:String,value:String){
            val id="advanced-diagram-local-$key";if(!visible(id))node(id).performScrollTo()
            node(id).performTextReplacement(value);closeIme();tap("$id-apply")
        }
        stageColor("fill","#0457A8");tap("advanced-diagram-local-bold")
        node("advanced-diagram-paint-apply").assertIsEnabled();same(baseline,pixels())
        tap("advanced-diagram-paint-cancel");node("advanced-diagram-paint-apply").assertIsNotEnabled();same(baseline,pixels())
        stageColor("fill","#0457A8");tap("advanced-diagram-local-bold");tap("advanced-diagram-paint-apply")
        val decorated=pixels();assertFalse(decorated.pixels.contentEquals(baseline.pixels))
        // Global diagram still shows its underlying colour, not the selected node's override.
        tap("advanced-diagram-paint-target-diagram")
        assertNotEquals("#0457A8",node("advanced-diagram-fill").fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text)
        tap("advanced-diagram-tab-data");tap(diagramNode("Ink"));tap("advanced-diagram-tab-style")
        assertNotEquals("#0457A8",node("advanced-diagram-local-fill").fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text)
        tap("advanced-drawing-undo");same(baseline,pixels());tap("advanced-drawing-redo");same(decorated,pixels())
        tap("advanced-diagram-tab-data")
        val edgeTag=screen.onAllNodes(SemanticsMatcher("actual connector record"){it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("advanced-diagram-edge-")==true},useUnmergedTree=true)
            .fetchSemanticsNodes().mapNotNull{it.config.getOrNull(SemanticsProperties.TestTag)}.single()
        tap(edgeTag);val edgeBefore=pixels();stageColor("edge-color","#EB217C");tap("advanced-diagram-paint-apply")
        val connectorInk=pixels();assertFalse(edgeBefore.pixels.contentEquals(connectorInk.pixels))
        tap("advanced-diagram-paint-inherit-all");same(connectorInk,pixels());tap("advanced-diagram-paint-apply");same(edgeBefore,pixels())
    }

    @Test fun tapActualLineBetweenNodesSelectsConnectorWithoutDrawingOrMovingIt(){
        start();open("diagrams");tap("advanced-diagram-kind-flowchart");addDiagramNode("Root");addDiagramNode("Branch")
        fun actualCenter(label:String):Pair<Double,Double>{
            tap("advanced-diagram-tab-data");tap(diagramNode(label));tap("advanced-diagram-tab-layout")
            fun valOf(key:String)=node("advanced-diagram-node-rect-$key").fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)!!.text.substringBefore(' ').toDouble()
            return (valOf("x")+valOf("width")/2) to (valOf("y")+valOf("height")/2)
        }
        val a=actualCenter("Root");val b=actualCenter("Branch")
        tap("advanced-diagram-tab-data")
        val tag=screen.onAllNodes(SemanticsMatcher("the actual connector"){it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("advanced-diagram-edge-")==true},useUnmergedTree=true)
            .fetchSemanticsNodes().mapNotNull{it.config.getOrNull(SemanticsProperties.TestTag)}.single()
        tap(tag);tap("advanced-diagram-connector-style-straight")
        tap("advanced-diagram-tab-data");tap(diagramNode("Root"));tap("advanced-diagram-tab-style")
        val before=pixels()
        node("drawing-canvas").performTouchInput{
            val scale=minOf(width/1080f,height/1536f)
            click(Offset((width-1080f*scale)/2+((a.first+b.first)/2).toFloat()*scale,
                (height-1536f*scale)/2+((a.second+b.second)/2).toFloat()*scale))
        }
        screen.waitUntil(10000){screen.onAllNodesWithTag("advanced-diagram-local-edge-color",useUnmergedTree=true).fetchSemanticsNodes().size==1}
        assertFalse("Selected route must have visible non-artwork selection chrome",before.pixels.contentEquals(pixels().pixels))
        tap("advanced-diagram-tab-data");tap(diagramNode("Root"));tap("advanced-diagram-tab-style")
        same(before,pixels())
    }

    private fun pickerClick(match:(String)->Boolean):Boolean{
        val root=InstrumentationRegistry.getInstrumentation().uiAutomation.rootInActiveWindow?:return false
        if(!root.packageName.toString().contains("documentsui",true))return false
        fun visit(n:AccessibilityNodeInfo):Boolean{
            if(n.isVisibleToUser&&listOfNotNull(n.text?.toString(),n.contentDescription?.toString()).any(match)){
                var parent:AccessibilityNodeInfo?=n
                repeat(5){val a=parent;if(a!=null){if(a.isClickable&&a.performAction(AccessibilityNodeInfo.ACTION_CLICK))return true;parent=a.parent}}
            }
            for(i in 0 until n.childCount)if(n.getChild(i)?.let(::visit)==true)return true
            return false
        }
        return visit(root)
    }
    private fun pickerWait(reason:String,action:()->Boolean){
        val deadline=SystemClock.uptimeMillis()+25000
        while(SystemClock.uptimeMillis()<deadline){if(action())return;SystemClock.sleep(250)}
        fail(reason)
    }
    private fun clearPortraitSelection(){
        if(!description().contains("Selected objects 0;")){
            tap("drawing-toolbar-select");tap("drawing-selection-clear")
        }
    }
    @Test fun actualUserSelectedMediaStoreImageWarpPreviewApplyUndo(){
        assumeTrue("Synthetic file fixture only runs on a disposable Android emulator",android.os.Build.FINGERPRINT.contains("generic")||android.os.Build.MODEL.contains("sdk_gphone"))
        assertTrue(android.os.Build.VERSION.SDK_INT>=29)
        val pixels=IntArray(64*64){i->Color.argb(255,(i%64)*4,(i/64)*4,if(i%64<32)40 else 180)}
        val synthetic=Bitmap.createBitmap(pixels,64,64,Bitmap.Config.ARGB_8888)
        val bytes=try{ByteArrayOutputStream().use{out->assertTrue(synthetic.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()}}finally{synthetic.recycle()}
        val resolver=InstrumentationRegistry.getInstrumentation().targetContext.contentResolver
        val name="NativeWarp-"+UUID.randomUUID().toString().take(8)+".png"
        val uri=checkNotNull(resolver.insert(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),ContentValues().apply{
            put(MediaStore.MediaColumns.DISPLAY_NAME,name);put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS+"/");put(MediaStore.MediaColumns.IS_PENDING,1)
        }))
        try{
            checkNotNull(resolver.openOutputStream(uri,"w")).use{it.write(bytes);it.flush()}
            assertEquals(1,resolver.update(uri,ContentValues().apply{put(MediaStore.MediaColumns.IS_PENDING,0)},null,null))
            checkNotNull(resolver.query(uri,arrayOf(MediaStore.MediaColumns.DISPLAY_NAME,MediaStore.MediaColumns.MIME_TYPE,MediaStore.MediaColumns.SIZE,MediaStore.MediaColumns.IS_PENDING),null,null,null)).use{c->
                assertTrue(c.moveToFirst());assertEquals(name,c.getString(0));assertEquals("image/png",c.getString(1));assertEquals(bytes.size.toLong(),c.getLong(2));assertEquals(0,c.getInt(3))
            }
            assertArrayEquals(bytes,checkNotNull(resolver.openInputStream(uri)).use{it.readBytes()})
            orient("home-draw",Configuration.ORIENTATION_PORTRAIT);tap("home-draw");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(0)
            tap("drawing-tools");tap("drawing-category-import-export");tap("drawing-tool-import.image")
            pickerWait("Actual DocumentsUI roots unavailable"){pickerClick{it.equals("Show roots",true)||it.equals("Open navigation drawer",true)}}
            pickerWait("Actual Downloads destination unavailable"){pickerClick{it.equals("Downloads",true)}}
            if(pickerClick{it.equals("List view",true)})SystemClock.sleep(300)
            fun match(value:String)=value.equals(name,true)||value.startsWith("$name, ",true)||value.startsWith("$name\n",true)
            var clicked=false
            val first=SystemClock.uptimeMillis()+5000
            while(SystemClock.uptimeMillis()<first&&!clicked){clicked=pickerClick(::match);if(!clicked)SystemClock.sleep(250)}
            if(!clicked&&pickerClick{it.equals("Search",true)}){
                pickerWait("Actual DocumentsUI search field unavailable"){
                    val root=InstrumentationRegistry.getInstrumentation().uiAutomation.rootInActiveWindow
                    fun enter(n:AccessibilityNodeInfo):Boolean{
                        if(n.isVisibleToUser&&n.isEditable){val args=android.os.Bundle().apply{putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,name)};if(n.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT,args))return true}
                        for(i in 0 until n.childCount)if(n.getChild(i)?.let(::enter)==true)return true;return false
                    }
                    root?.packageName?.toString()?.contains("documentsui",true)==true&&enter(root)
                }
            }
            if(!clicked)pickerWait("Actual published image was not selectable"){pickerClick(::match)}
            orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1);clearPortraitSelection();val before=pixels()
            open("transform");tap("advanced-transform-select-all");selected(1);tap("advanced-transform-mode-perspective")
            screen.waitUntil(20000){visible("advanced-warp-source")}
            // Actual control point 0, local source width 64. Change only X; creates a nonidentity convex perspective.
            number("advanced-warp-point-x","16");tap("advanced-warp-preview")
            screen.waitUntil(30000){runCatching{node("advanced-warp-apply").assertIsEnabled();true}.getOrDefault(false)}
            tap("advanced-warp-apply");count(1);screen.waitUntil(15000){!visible("advanced-warp-dialog-perspective")}
            tap("advanced-drawing-back");orient("drawing-canvas",Configuration.ORIENTATION_PORTRAIT);count(1);clearPortraitSelection()
            val after=pixels();assertEquals(before.width,after.width);assertEquals(before.height,after.height)
            assertTrue("Actual applied warp changes many image pixels",(before.pixels.indices.count{before.pixels[it]!=after.pixels[it]})>100)
            tap("drawing-undo");count(1);clearPortraitSelection();same(before,pixels())
        }finally{resolver.delete(uri,null,null)}
    }
}
