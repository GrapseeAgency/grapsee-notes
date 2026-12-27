package com.grapsee.notes

import android.graphics.Bitmap
import android.os.SystemClock
import android.os.ParcelFileDescriptor
import android.accessibilityservice.AccessibilityServiceInfo
import android.view.WindowInsets
import android.view.accessibility.AccessibilityWindowInfo
import androidx.test.platform.app.InstrumentationRegistry
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.abs

/**
 * Complete-catalog native acceptance journeys. The explicit inventories are
 * deliberately not generated from the production catalogue: deleting a tool
 * cannot silently remove its verification. All marks originate in actual user
 * navigation / touch actions, not direct engine injection. Each exercised
 * tool must produce real output, state, selection or persistence.
 *
 * These are additional gates, not replacements for the already passing
 * route/screenshot, eraser, Undo/Redo, save/reopen and native PNG journeys.
 */
@RunWith(AndroidJUnit4::class)
class DrawingStudioCompleteCatalogTest {
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun exists(id:String)=screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1
    private fun waitTag(id:String)=screen.waitUntil(15000){exists(id)}
    private fun tap(id:String) {
        waitTag(id)
        if(!node(id).isDisplayed())node(id).performScrollTo()
        node(id).assertIsDisplayed().performTouchInput{click()}
    }
    private fun tapText(value:String) {
        val matcher=hasText(value) and hasClickAction()
        screen.waitUntil(15000){screen.onAllNodes(matcher).fetchSemanticsNodes().size==1}
        val n=screen.onNode(matcher)
        if(!n.isDisplayed())n.performScrollTo()
        n.assertIsDisplayed().performClick()
    }
    private fun keyboardVisible():Boolean {
        val ui=InstrumentationRegistry.getInstrumentation().uiAutomation
        val info=ui.serviceInfo
        if(info.flags and AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS==0) {
            info.flags=info.flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS
            ui.serviceInfo=info
        }
        var shown=false
        screen.activityRule.scenario.onActivity{activity->
            if(android.os.Build.VERSION.SDK_INT>=30)
                shown=activity.window.decorView.rootWindowInsets?.isVisible(WindowInsets.Type.ime())==true
        }
        return shown || ui.windows.any{w->
            w.type==AccessibilityWindowInfo.TYPE_INPUT_METHOD && w.root?.isVisibleToUser==true
        }
    }
    private fun close() {
        val id="drawing-close-panel"
        if(!exists(id))return
        // Header is intentionally outside the dialog's scrolling body. In the
        // recorded timeline failures Gboard was actually shown at this point.
        // Dismiss the real keyboard with system Back only if it is visible,
        // then wait for the unchanged real close button and physically tap it.
        if(!node(id).isDisplayed()){
            if(keyboardVisible()){
                val ui=InstrumentationRegistry.getInstrumentation().uiAutomation
                ParcelFileDescriptor.AutoCloseInputStream(ui.executeShellCommand("input keyevent 4")).use{it.readBytes()}
                screen.waitUntil(12000){exists(id)&&node(id).isDisplayed()}
            }
            node(id).assertIsDisplayed()
        }
        node(id).performTouchInput{click()}
    }
    private fun open() {
        tap("home-draw");waitTag("drawing-canvas")
        screen.onNodeWithText("Untitled Drawing").assertExists()
        count(0)
    }
    private fun canvas() {
        close()
        if(exists("drawing-library-canvas"))tap("drawing-library-canvas")
        waitTag("drawing-canvas");node("drawing-canvas").assertIsDisplayed()
    }
    private fun tool(category:String,id:String) {
        close()
        if(!exists("drawing-library")) {waitTag("drawing-canvas");tap("drawing-tools")}
        waitTag("drawing-library");tap("drawing-category-$category");tap("drawing-tool-$id")
    }
    private fun count(objects:Int,layers:Int?=null) {
        screen.waitUntil(12000){
            runCatching{
                val state=node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription).orEmpty()
                state.startsWith("Objects $objects;")&&(layers==null || state.contains("; Layers $layers;"))
            }.getOrDefault(false)
        }
    }
    private fun state():String=node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription).orEmpty()
    private fun checkSelection(objects:Int) {
        screen.waitUntil(12000){runCatching{state().contains("Selected objects $objects;")}.getOrDefault(false)}
    }
    private fun rasterSelectionCount():Int = Regex("Selected pixels (\\d+)").find(state())?.groupValues?.get(1)?.toInt() ?: 0
    private fun gesture(vararg pairs:Pair<Float,Float>) {
        require(pairs.isNotEmpty())
        node("drawing-canvas").performTouchInput {
            val points=pairs.map{Offset(width*it.first,height*it.second)}
            down(points.first())
            for(i in 1 until points.size) for(step in 1..16) {
                advanceEventTime(11);val t=step/16f
                moveTo(points[i-1]+(points[i]-points[i-1])*t)
            }
            up()
        }
        screen.waitForIdle()
    }
    private fun canvasTap(x:Float,y:Float)=node("drawing-canvas").performTouchInput{click(Offset(width*x,height*y))}
    private fun stroke()=gesture(.23f to .37f,.40f to .49f,.72f to .56f)
    private fun slider(id:String,position:Float) {
        waitTag(id);if(!node(id).isDisplayed())node(id).performScrollTo()
        node(id).performTouchInput{click(Offset(width*position,height*.55f))}
    }
    private fun field(id:String,value:String) {
        waitTag(id);if(!node(id).isDisplayed())node(id).performScrollTo()
        node(id).performTextReplacement(value)
    }
    private fun colour(hex:String) {
        canvas();tap("drawing-toolbar-colour");tap("drawing-colour-"+hex.lowercase().removePrefix("#"));close()
    }
    private data class Pixels(val width:Int,val height:Int,val colors:IntArray) {
        fun diff(other:Pixels,threshold:Int=14):Int {
            assertEquals(width,other.width);assertEquals(height,other.height)
            var changed=0
            for(y in height/12 until height-height/12)for(x in width/12 until width-width/12) {
                val a=colors[y*width+x];val b=other.colors[y*width+x]
                if(maxOf(abs((a shr 16 and 255)-(b shr 16 and 255)),abs((a shr 8 and 255)-(b shr 8 and 255)),abs((a and 255)-(b and 255)))>threshold)changed++
            }
            return changed
        }
    }
    private fun pixels():Pixels {
        fun one():Pixels {
            screen.waitForIdle()
            val b=node("drawing-canvas").captureToImage().asAndroidBitmap()
            val safe=if(b.config==Bitmap.Config.HARDWARE) requireNotNull(b.copy(Bitmap.Config.ARGB_8888,false)) else b
            try {
                val result=IntArray(safe.width*safe.height)
                safe.getPixels(result,0,safe.width,0,0,safe.width,safe.height)
                return Pixels(safe.width,safe.height,result)
            }finally{if(safe!==b)safe.recycle()}
        }
        var last=one()
        repeat(12){SystemClock.sleep(160);val next=one();if(last.diff(next,0)==0)return next;last=next}
        fail("Actual native canvas did not present stable output");return last
    }
    private fun effectProgress():Float {
        val tag="drawing-effect-amount"
        val matcher=(hasTestTag(tag) or hasAnyAncestor(hasTestTag(tag))) and
            SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo)
        val observed=screen.onAllNodes(matcher,useUnmergedTree=true).fetchSemanticsNodes()
            .mapNotNull{it.config.getOrNull(SemanticsProperties.ProgressBarRangeInfo)?.current}
        assertTrue("Effect strength exposes actual native progress",observed.isNotEmpty())
        assertTrue("Effect strength semantics must agree",observed.all{abs(it-observed.first())<.001f})
        return observed.first()
    }

    /**
     * The real brightness filter is +25 per interior RGB channel at 100%.
     * Forty percent therefore means +10, below the generic >14 screenshot
     * delta threshold. Test this exact intended signal, not an easier count
     * of arbitrary small pixel changes. Measure independently from actual
     * three known solid-color ink interiors and the untouched real paper.
     */
    private fun verifyPartialBrightness(blank:Pixels,original:Pixels,full:Pixels,partial:Pixels) {
        for(frame in listOf(blank,full,partial)){
            assertEquals(original.width,frame.width);assertEquals(original.height,frame.height)
        }
        val inks=intArrayOf(0xB35D45,0x4C9DAD,0x536724)
        val samples=IntArray(inks.size);val good=IntArray(inks.size)
        var paper=0;var badPaper=0;var wrongMaximum=0
        fun channels(pixel:Int)=intArrayOf(pixel shr 16 and 255,pixel shr 8 and 255,pixel and 255)
        for(y in original.height/12 until original.height-original.height/12)for(x in original.width/12 until original.width-original.width/12){
            val at=y*original.width+x;val src=original.colors[at];val bg=blank.colors[at]
            val a=channels(src);val b=channels(partial.colors[at]);val f=channels(full.colors[at])
            val delta=IntArray(3){b[it]-a[it]}
            // The maximum mathematical lift is 10. Allow one RGB level of
            // compositor quantization, but reject a full-strength or wrong-mode edit.
            if(delta.any{it < -1 || it>11})wrongMaximum++
            if(src==bg){
                paper++
                if((0..2).any{abs(delta[it])>1 || abs(f[it]-a[it])>1})badPaper++
                continue
            }
            for(i in inks.indices){
                val known=channels(inks[i])
                if((0..2).all{abs(a[it]-known[it])<=1}){
                    samples[i]++
                    if((0..2).all{abs(delta[it]-10)<=1 && abs((f[it]-a[it])-25)<=1 &&
                              b[it] < f[it]})good[i]++
                }
            }
        }
        println("Native 40% brightness samples="+samples.contentToString()+" exact="+good.contentToString()+
            " unrelated paper=$paper changed=$badPaper excessive delta=$wrongMaximum")
        for(i in inks.indices){
            assertTrue("Actual known solid ink interior $i must be present",samples[i]>50)
            assertTrue("Actual partial +10 and full +25 per-channel brightness on ink $i: "+good[i]+"/"+samples[i],
                good[i]*100>=samples[i]*98)
        }
        assertTrue("Substantial unrelated original paper is measured",paper>20_000)
        assertEquals("Untouched paper must not acquire a brightness effect",0,badPaper)
        assertEquals("A true 40% brightening must never produce full-strength or unrelated negative deltas",0,wrongMaximum)
    }

    private fun assertChanged(label:String,before:Pixels,minimum:Int=30):Pixels {
        val result=pixels();assertTrue("$label must actually change rendered pixels",before.diff(result)>minimum);return result
    }
    private fun undoTo(blank:Pixels,objects:Int,label:String) {
        tap("drawing-undo");count(objects)
        val restored=pixels()
        assertTrue("$label undo restores prior pixels",blank.diff(restored)<20)
    }
    private val brushIds=linkedMapOf(
        "pencils" to listOf("pencil.graphite","pencil.mechanical","pencil.sketch","pencil.charcoal"),
        "ink" to listOf("ink.fine","ink.dip","ink.calligraphy","ink.brush"),
        "painting" to listOf("paint.watercolour","paint.oil","paint.gouache","paint.acrylic"),
        "textured" to listOf("texture.grain","texture.canvas","texture.chalk","texture.paper","texture.fabric"))
    private fun runMarkTools(groups:Map<String,List<String>>) {
        open();colour("#B35D45");slider("drawing-brush-size",.55f)
        val blank=pixels()
        for((category,ids) in groups) for(id in ids) {
            tool(category,id);canvas();count(0)
            stroke();count(1);assertChanged(id,blank,20)
            undoTo(blank,0,id)
        }
    }
    @Test fun allPencilAndInkVariantsActuallyDraw()=runMarkTools(brushIds.filterKeys{it in setOf("pencils","ink")})
    @Test fun allPaintAndTextureVariantsActuallyDraw()=runMarkTools(brushIds.filterKeys{it in setOf("painting","textured")})
    @Test fun everyShapeVectorDiagramAndMaterialMarkActuallyDraws()=runMarkTools(linkedMapOf(
        "shapes" to listOf("shape.line","shape.rectangle","shape.ellipse","shape.triangle","shape.polygon","shape.arrow"),
        "vector" to listOf("path.pen","path.polyline","path.curve"),
        "diagrams" to listOf("diagram.connector","diagram.box","diagram.ellipse"),
        "materials" to listOf("stamp.leaf","stamp.flower","stamp.star","stamp.dots","material.sticker","stamp.pattern")
    ))

    @Test fun everyEraserAndBlendChangesRealLayerPixelsWithoutPaintingBrushColour() {
        open();tool("ink","ink.fine");canvas()
        colour("#B35D45");slider("drawing-brush-size",.76f)
        gesture(.21f to .43f,.78f to .43f);count(1)
        colour("#4C9DAD");gesture(.21f to .51f,.78f to .51f);count(2)
        val base=pixels()
        for(id in listOf("erase.hard","erase.soft","blend.smudge","blend.soften","blend.mix","blend.blur")) {
            tool("erasing",id);canvas()
            // Cross two bounded colored edges; never assert a change merely
            // because the action picked a brush or committed an empty mark.
            gesture(.41f to .36f,.45f to .59f);count(3)
            assertChanged(id,base,8)
            undoTo(base,2,id)
        }
    }

    @Test fun paletteHarmonyRealColourPickAndGradientProduceMeaningfulResult() {
        open();tool("colour","color.palette")
        tap("drawing-colour-b35d45");close();canvas()
        tool("ink","ink.fine");canvas();slider("drawing-brush-size",.81f)
        gesture(.22f to .48f,.76f to .48f);count(1)
        val red=pixels()
        tool("colour","color.swatches")
        tap("drawing-swatch-add");tap("drawing-colour-4c9dad");tap("drawing-swatch-b35d45")
        node("drawing-colour-b35d45").assertIsSelected()
        tap("drawing-swatch-remove-b35d45")
        node("drawing-swatch-b35d45").assertDoesNotExist()
        canvas()
        tool("colour","color.harmony")
        screen.onAllNodes(hasContentDescription("Complement",substring=true) and hasClickAction()).onFirst().performScrollTo().performTouchInput{click()}
        close();canvas()
        tool("colour","color.pick");canvas();canvasTap(.50f,.48f)
        screen.waitUntil(15000){screen.onAllNodesWithContentDescription("Current colour #B35D45",ignoreCase=true).fetchSemanticsNodes().isNotEmpty()}
        // Native picker samples the merged rendered pixels. It must not add
        // a new mark or alter current artwork.
        count(1);assertEquals(0,red.diff(pixels(),0))
        tool("colour","color.gradient")
        tap("drawing-gradient-secondary-73a6b9")
        tap("drawing-gradient");canvas();gesture(.20f to .25f,.76f to .74f);count(2)
        assertChanged("Two-colour gradient",red,1000)
        undoTo(red,1,"Gradient")
    }

    @Test fun realSelectionModesRefineAndLayerMasksHaveObservableResults() {
        open();tool("ink","ink.fine");canvas();colour("#B35D45");slider("drawing-brush-size",.70f)
        gesture(.17f to .26f,.40f to .26f);count(1)
        gesture(.58f to .67f,.79f to .67f);count(2)
        val two=pixels()
        tool("selection","select.rect");canvas();gesture(.12f to .19f,.45f to .33f);checkSelection(1)
        tool("selection","select.delete");canvas();count(1);assertChanged("Rectangle delete",two)
        undoTo(two,2,"Rectangle deletion")
        tool("selection","select.lasso");canvas();gesture(.52f to .57f,.85f to .57f,.85f to .75f,.52f to .75f,.52f to .57f);checkSelection(1)
        tool("selection","select.clear");canvas();checkSelection(0)
        tool("selection","select.all");canvas();checkSelection(2)
        tool("selection","select.clear");canvas();checkSelection(0)
        tool("selection","select.magic");canvas();canvasTap(.28f,.26f)
        screen.waitUntil(15000){runCatching{rasterSelectionCount()>0}.getOrDefault(false)}
        val selected=rasterSelectionCount()
        assertTrue("Magic wand must select a bounded region, not every pixel",selected<1_000_000)
        val highlighted=pixels();assertTrue("Native selection overlay must actually be visible",two.diff(highlighted)>20)
        tool("selection","select.refine")
        // This panel exposes an actual radius and explicit apply; growing
        // must increase the number of selected connected raster pixels.
        slider("drawing-selection-refine-radius",.90f)
        tap("drawing-selection-refine-grow")
        screen.waitUntil(15000){screen.onAllNodesWithText("Selection refined").fetchSemanticsNodes().isNotEmpty()}
        canvas();screen.waitUntil(15000){rasterSelectionCount()>selected}
        tool("selection","select.mask");canvas()
        count(2);checkSelection(0)
        val masked=assertChanged("Raster selection mask",two)
        tool("selection","select.unmask");canvas();count(2)
        assertTrue("Clear mask restores the original pixels",pixels().diff(two)<20)
        assertTrue(masked.diff(two)>30)
    }

    @Test fun actualVectorAnchorsAndEveryTransformChangeEditableImage() {
        open();tool("vector","path.pen");canvas();colour("#B35D45");slider("drawing-brush-size",.65f)
        gesture(.22f to .24f,.38f to .38f,.52f to .29f);count(1)
        val original=pixels()
        tool("vector","path.anchor");slider("drawing-anchor-x",.60f);canvas()
        val anchored=assertChanged("Edit real vector anchor",original)
        tool("selection","select.all");canvas();checkSelection(1)
        tool("transform","transform.move");canvas();gesture(.38f to .31f,.48f to .41f)
        var prior=assertChanged("Transient and committed selection move",anchored)
        tool("transform","transform.scale");slider("drawing-transform-scale",.31f);tap("drawing-transform-apply");canvas();count(1)
        prior=assertChanged("Scale",prior)
        tool("transform","transform.rotate");slider("drawing-transform-rotation",.60f);tap("drawing-transform-apply");canvas();count(1)
        prior=assertChanged("Rotate",prior)
        tool("transform","transform.flip");tap("drawing-transform-flip-x");tap("drawing-transform-apply");canvas();count(1)
        prior=assertChanged("Flip",prior)
        tool("transform","transform.warp");slider("drawing-transform-shear-x",.67f);tap("drawing-transform-warp-apply");canvas();count(1)
        prior=assertChanged("Warp",prior)
        tool("transform","transform.warp");tap("drawing-transform-bend-axis-horizontal");slider("drawing-transform-bend-amount",.72f)
        tap("drawing-transform-bend-apply");canvas();count(1)
        prior=assertChanged("Nonlinear vector bend",prior)
        tool("transform","transform.align");canvas();count(1)
        assertChanged("Align actual object geometry",prior)
    }

    @Test fun allGuideKindsAndPaperSettingsAffectActualCanvas() {
        open()
        val paper=pixels()
        for(id in listOf("guide.grid","guide.ruler","guide.perspective","guide.isometric")) {
            tool("guides",id);canvas();count(0);assertChanged(id,paper,30)
            tool("guides","guide.none");canvas();count(0)
            assertTrue("Hiding $id restores paper",paper.diff(pixels())<20)
        }
        tool("canvas","paper.texture");tap("drawing-paper-texture");canvas();count(0)
        assertTrue("Paper texture toggle changes actual material even if subtle",paper.diff(pixels(),0)>100)
        tool("canvas","paper.background");tap("drawing-paper-colour-385e85");canvas()
        val blue=assertChanged("Paper background",paper,1000)
        tool("canvas","paper.size");field("drawing-paper-width","256");field("drawing-paper-height","384");tap("drawing-paper-apply")
        screen.onNodeWithText("256").assertExists();screen.onNodeWithText("384").assertExists()
        close();canvas()
        tool("canvas","paper.resolution");field("drawing-paper-dpi","144");tap("drawing-paper-dpi-apply")
        screen.onNodeWithText("Effective 144 DPI; changing DPI does not resample your artwork.").assertExists()
        close();canvas()
        count(0)
        // Resolution is persisted through the genuine file export gate; it
        // must not add artwork. Internal pixel-size changes are read back in
        // editor controls above instead of testing misleading zoom labels.
        assertTrue(blue.diff(paper)>1000)
    }

    @Test fun everyTextStyleAndDiagramNoteActuallyRenderEditableText() {
        open();colour("#B35D45")
        val blank=pixels()
        for(id in listOf("text.insert","text.serif","text.sans","text.bold","text.italic","text.curve","text.mono","diagram.note")) {
            tool(if(id=="diagram.note")"diagrams" else "text",id)
            field("drawing-text-input","Grapsee "+id.substringAfter('.'))
            slider("drawing-text-size",.10f)
            tap("drawing-text-apply");canvas();count(1);assertChanged(id,blank,6)
            undoTo(blank,0,id)
        }
        tool("text","text.mono");field("drawing-text-input","Editable original");slider("drawing-text-size",.10f)
        tap("drawing-text-apply");canvas();count(1);val written=pixels()
        tool("text","text.insert")
        val edits=screen.onAllNodes(SemanticsMatcher("actual editable text row"){
            it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("drawing-text-edit-")==true
        },useUnmergedTree=true)
        edits.assertCountEquals(1);edits.onFirst().performScrollTo().performTouchInput{click()}
        field("drawing-text-input","Edited text stays editable");slider("drawing-text-y",.63f);tap("drawing-text-update");canvas();count(1)
        assertChanged("Update existing editable text",written,10)
    }

    private fun frames(value:Int) {
        screen.waitUntil(12000){runCatching{state().contains("Frames $value;")}.getOrDefault(false)}
    }
    private fun visibleLayers(value:Int){screen.waitUntil(12000){runCatching{state().contains("Visible layers $value;")}.getOrDefault(false)}}
    @Test fun layersDuplicateDeleteGroupVisibilityLockAndOpacityUseActualObjects() {
        open();tool("ink","ink.fine");canvas();colour("#B35D45");slider("drawing-brush-size",.64f)
        gesture(.20f to .27f,.76f to .27f);count(1,1)
        val base=pixels()
        tool("layers","layer.manage");node("drawing-layer-add").assertHasClickAction();canvas()
        tool("layers","layer.add");canvas();count(1,2)
        colour("#4C9DAD");gesture(.22f to .68f,.75f to .68f);count(2,2)
        val layered=assertChanged("Layer receives a different ink stroke",base)
        tool("layers","layer.group")
        field("drawing-layer-group","Artwork");tap("drawing-layer-group-apply");tapText("Hide group");canvas();visibleLayers(1)
        assertTrue("Hiding real group hides only its layer",base.diff(pixels())<20)
        tool("layers","layer.group");tapText("Show group");canvas();visibleLayers(2)
        assertTrue("Showing group restores its ink",layered.diff(pixels())<20)
        tool("layers","layer.manage");slider("drawing-layer-opacity",.35f);canvas()
        assertChanged("Layer opacity",layered)
        tool("layers","layer.manage");slider("drawing-layer-opacity",.99f);canvas()
        tool("layers","layer.duplicate");canvas();count(3,3)
        tool("layers","layer.delete");tap("drawing-layer-delete-confirm");canvas();count(2,2)
        tool("layers","layer.manage")
        val rows=screen.onAllNodes(SemanticsMatcher("actual layer lock controls") {
            it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("drawing-layer-lock-")==true
        },useUnmergedTree=true)
        rows.assertCountEquals(2)
        rows.onFirst().performScrollTo().performTouchInput{click()}
        canvas();stroke();count(2,2)
        tool("layers","layer.manage");rows.onFirst().performScrollTo().performTouchInput{click()};canvas()
        stroke();count(3,2)
    }
    @Test fun allImageEffectsIncludingOfflineAutoToneChangeActualLayerAndReset() {
        open();tool("ink","ink.fine");canvas();slider("drawing-brush-size",.72f)
        val blank=pixels()
        colour("#B35D45");gesture(.16f to .28f,.80f to .28f)
        colour("#4C9DAD");gesture(.16f to .48f,.80f to .48f)
        colour("#536724");gesture(.16f to .68f,.80f to .68f);count(3)
        val original=pixels()
        var fullBrightness:Pixels?=null
        for(id in listOf("effect.grayscale","effect.sepia","effect.brightness","effect.contrast","effect.autoTone")) {
            tool("effects",id);slider("drawing-effect-amount",.99f)
            assertTrue("Full-strength filter selection is actual native input",effectProgress()>=.98f)
            tap("drawing-effect-apply");canvas();count(3)
            val applied=assertChanged(id,original,10)
            if(id=="effect.brightness")fullBrightness=applied
            tool("effects","effect.reset");tap("drawing-effect-apply");canvas()
            assertTrue("Clear $id must restore original layer pixels",original.diff(pixels())<20)
        }
        tool("layers","layer.effect");tap("drawing-effect-choice-brightness")
        slider("drawing-effect-amount",.40f)
        assertEquals("Actual touch must select 40% effect strength",.40f,effectProgress(),.006f)
        tap("drawing-effect-apply")
        screen.onNodeWithText("Applied: brightness · 40%").assertExists()
        canvas();count(3)
        val partial=pixels()
        verifyPartialBrightness(blank,original,requireNotNull(fullBrightness),partial)
        // Generic >14 is deliberately not used for a 10-code-value effect:
        // even a stale partial preview must fail this exact restoration gate.
        tap("drawing-undo");count(3)
        assertEquals("Undo restores every measured original RGB pixel",0,original.diff(pixels(),0))
    }
    @Test fun stylusPreferencesAndActualTwoFingerUndoDoNotCreateStrayArtwork() {
        open();tool("stylus","stylus.pressure");node("drawing-pressure").assertIsNotSelected();canvas()
        tool("stylus","stylus.tilt");node("drawing-tilt").assertIsNotSelected();canvas()
        tool("stylus","stylus.shortcuts");tap("drawing-gesture-finger");node("drawing-gesture-finger").assertIsNotSelected();canvas()
        stroke();count(0)
        tool("stylus","stylus.shortcuts");tap("drawing-gesture-finger");tap("drawing-gesture-two-finger-undo");canvas()
        tool("ink","ink.fine");canvas();stroke();count(1)
        node("drawing-canvas").performTouchInput{
            down(pointerId=0,position=Offset(width*.34f,height*.35f))
            down(pointerId=1,position=Offset(width*.66f,height*.65f))
            advanceEventTime(100);up(pointerId=1);up(pointerId=0)
        }
        count(0)
    }
    @Test fun realFrameTimelineOnionSkinDuplicateAndPlayback() {
        open();tool("ink","ink.fine");canvas();colour("#B35D45");slider("drawing-brush-size",.64f)
        gesture(.21f to .27f,.78f to .27f);count(1);frames(1)
        tool("animation","frame.manage");field("drawing-frame-name","Scene A");tapText("Rename frame")
        field("drawing-frame-duration-input","320");tap("drawing-frame-duration-apply");close();canvas()
        tool("animation","frame.add");canvas();count(0);frames(2)
        val empty=pixels()
        tool("animation","frame.onion");canvas();count(0);frames(2);assertChanged("Actual prior-frame onion skin",empty,10)
        tool("animation","frame.onion");canvas();assertTrue("Onion skin off restores current empty frame",empty.diff(pixels())<20)
        colour("#4C9DAD");gesture(.20f to .70f,.76f to .70f);count(1)
        tool("animation","frame.duplicate");canvas();count(1);frames(3)
        tool("animation","frame.play")
        screen.onNodeWithTag("drawing-panel-animation-preview").assertExists()
        waitTag("drawing-playback-frame");waitTag("drawing-playback-state")
        tap("drawing-playback-play-pause")
        fun actualFrame():IntArray {
            screen.waitForIdle();SystemClock.sleep(300)
            val b=node("drawing-playback-frame").captureToImage().asAndroidBitmap()
            val x=if(b.config==Bitmap.Config.HARDWARE)requireNotNull(b.copy(Bitmap.Config.ARGB_8888,false))else b
            try {return IntArray(x.width*x.height).also{x.getPixels(it,0,x.width,0,0,x.width,x.height)}}finally{if(x!==b)x.recycle()}
        }
        val a=actualFrame();tap("drawing-playback-next");val b=actualFrame();tap("drawing-playback-next");val c=actualFrame()
        assertTrue("Playback must actually present different frame pixels",!a.contentEquals(b)||!b.contentEquals(c))
        close();canvas();frames(3)
    }
    @Test fun brushAndWorkspacePresetsRestoreActualSavedConfiguration() {
        open();tool("painting","paint.watercolour");canvas();colour("#B35D45");slider("drawing-brush-size",.61f)
        tool("presets","preset.save");field("drawing-preset-name","Native wash");tap("drawing-preset-save")
        screen.onNodeWithText("Native wash").assertExists();canvas()
        tool("ink","ink.fine");canvas();colour("#4C9DAD")
        tool("presets","preset.manage");tapText("Native wash");canvas()
        screen.onNodeWithContentDescription("Current colour #B35D45",ignoreCase=true).assertExists()
        val blank=pixels();stroke();count(1);assertChanged("Applied brush preset renders actual mark",blank,10)
        tool("presets","preset.workspace")
        field("drawing-workspace-name","Native workspace");tap("drawing-workspace-save")
        screen.onNodeWithText("Native workspace").assertExists();canvas()
        colour("#4C9DAD");tool("presets","preset.workspace")
        val applies=screen.onAllNodes(SemanticsMatcher("saved workspace apply") {
            it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("drawing-workspace-apply-")==true
        },useUnmergedTree=true)
        applies.assertCountEquals(1);applies.onFirst().performScrollTo().performTouchInput{click()}
        canvas();screen.onNodeWithContentDescription("Current colour #B35D45",ignoreCase=true).assertExists()
    }

    @Test fun magicWandSelectedPixelsLiftMoveScaleAndUndoWithoutFlattening() {
        open();tool("ink","ink.fine");canvas();colour("#B35D45");slider("drawing-brush-size",.76f)
        val blank=pixels()
        gesture(.22f to .26f,.59f to .26f);count(1)
        val original=pixels()
        tool("selection","select.magic");canvas();canvasTap(.39f,.26f)
        screen.waitUntil(15000){rasterSelectionCount()>0}
        tool("selection","select.refine");tap("drawing-selection-lift");canvas();count(3);checkSelection(1)
        // The lift is still at its source and editable; real drag then moves
        // this lifted content, not the separate cut or original objects.
        gesture(.39f to .26f,.48f to .52f);count(3)
        tool("transform","transform.scale");slider("drawing-transform-scale",.32f);tap("drawing-transform-apply");canvas();count(3)
        tool("selection","select.clear");canvas();checkSelection(0)
        val moved=assertChanged("Lifted pixels actually relocated and scaled",original,60)
        assertTrue("The selected raster remains visible after lift",blank.diff(moved)>60)
        tap("drawing-undo");count(3)
        tap("drawing-undo");count(3)
        tap("drawing-undo");count(1)
        assertTrue("Undoing scale, move, lift restores original actual pixels",original.diff(pixels())<20)
    }
}
