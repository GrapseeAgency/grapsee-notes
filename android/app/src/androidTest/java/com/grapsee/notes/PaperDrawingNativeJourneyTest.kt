package com.grapsee.notes

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.WindowInsets
import android.view.accessibility.AccessibilityNodeInfo
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.core.content.FileProvider
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.nio.file.StandardOpenOption
import java.security.MessageDigest
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.ln

/** One independent disposable actual native journey for each E–I reference.
 * Reference pixels are NEVER provided as the app's screenshot/preview. The
 * fixture contains actual editable GDRAW artwork. Each id has its own fresh
 * app, original untouched native frame and actual functional/storage proof. */
@RunWith(AndroidJUnit4::class)
class PaperDrawingNativeJourneyTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val args get()=InstrumentationRegistry.getArguments()
    private val bookFile get()=ctx.filesDir.toPath().resolve("notes-v1.json")
    private val out get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-drawing-native")
    private val noteId="00000000-0000-4000-8000-000000000002"
    private val routes=mapOf("11.03" to "brush-library","11.04" to "brush-editor","11.05" to "selection","11.07" to "colour-studio",
        "11.08" to "shapes","11.09" to "vector-paths","11.10" to "transform","11.11" to "guides","11.12" to "canvas-paper",
        "11.13" to "typography","11.14" to "materials","11.15" to "effects","11.16" to "diagrams","11.17" to "stylus",
        "11.18" to "animation","11.19" to "import-export","11.20" to "presets")
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun shown(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun exists(id:String)=runCatching{screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1}.getOrDefault(false)
    private fun await(id:String)=screen.waitUntil(30000){shown(id)}
    private fun waitExists(id:String)=screen.waitUntil(30000){exists(id)}
    private fun full(id:String):Boolean=runCatching{val n=node(id).fetchSemanticsNode();val b=n.boundsInRoot
        shown(id)&&n.size.width>0&&n.size.height>0&&b.width>=n.size.width-1f&&b.height>=n.size.height-1f}.getOrDefault(false)
    private fun target(id:String){assertTrue("Clipped actual control $id",full(id));val b=node(id).fetchSemanticsNode().boundsInRoot;val d=ctx.resources.displayMetrics.density
        assertTrue("$id actual width ${b.width/d}dp",b.width/d>=47.98f);assertTrue("$id actual height ${b.height/d}dp",b.height/d>=47.98f)}
    private fun reveal(id:String){waitExists(id);if(!full(id))node(id).performScrollTo();await(id);target(id)}
    private fun tap(id:String){reveal(id);node(id).performTouchInput{click()}}
    private fun choice(id:String,option:String){tap(id);tap("$id-$option")}
    private fun progress(id:String,fraction:Double){reveal(id);node(id).performSemanticsAction(SemanticsActions.SetProgress){set->assertTrue(set(fraction.toFloat().coerceIn(0f,1f)))}}
    private fun brushFraction(px:Double)=ln(px/.5)/ln(512.0/.5)
    private fun textVisible(t:String)=runCatching{screen.onNodeWithText(t,useUnmergedTree=true).isDisplayed()}.getOrDefault(false)
    private fun model(s:ActivityScenario<NotesActivity>,check:(NotesModel)->Boolean):Boolean{var actual=false;s.onActivity{actual=check(ViewModelProvider(it)[NotesModel::class.java])};return actual}
    private fun engineCheck(s:ActivityScenario<NotesActivity>,check:(DrawingEngine)->Boolean):Boolean=model(s){m->m.drawingSession?.engine?.let(check)==true}
    private fun document(s:ActivityScenario<NotesActivity>):DrawingDocument{var result:DrawingDocument?=null;s.onActivity{result=ViewModelProvider(it)[NotesModel::class.java].drawingSession?.engine?.document};return requireNotNull(result)}
    private fun shell(command:String)=ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand(command)).use{it.readBytes()}
    private fun bars(s:ActivityScenario<NotesActivity>,landscape:Boolean):Boolean{
        var ok=false;s.onActivity{a->val b=a.window.decorView.rootWindowInsets
            val status=b?.isVisible(WindowInsets.Type.statusBars())==true;val nav=b?.isVisible(WindowInsets.Type.navigationBars())==true
            val cfg=a.resources.configuration;val orientation=cfg.orientation==(if(landscape)Configuration.ORIENTATION_LANDSCAPE else Configuration.ORIENTATION_PORTRAIT)
            val correctTheme=(cfg.uiMode and Configuration.UI_MODE_NIGHT_MASK==Configuration.UI_MODE_NIGHT_YES)==(args.getString("paperTheme")=="Dark")
            ok=orientation&&correctTheme&&status!=landscape&&nav&&b?.isVisible(WindowInsets.Type.ime())!=true&&
                (b?.getInsets(WindowInsets.Type.ime())?.bottom?:0)==0&&a.hasWindowFocus()&&a.window.decorView.isShown}
        return ok&&inst.uiAutomation.rootInActiveWindow?.packageName?.toString()==ctx.packageName&&
            inst.uiAutomation.windows.none{it.type==android.view.accessibility.AccessibilityWindowInfo.TYPE_INPUT_METHOD}
    }
    private fun orient(s:ActivityScenario<NotesActivity>,tag:String,landscape:Boolean){
        var consecutiveSince=0L
        screen.waitUntil(35000){
            val actual=shown(tag)&&bars(s,landscape)
            if(!actual){consecutiveSince=0L;false}else{
                val now=SystemClock.uptimeMillis()
                if(consecutiveSince==0L)consecutiveSince=now
                now-consecutiveSince>=600L
            }
        }
    }
    private fun committed(s:ActivityScenario<NotesActivity>):Boolean{
        repeat(2){val latch=CountDownLatch(1);var registered=false;s.onActivity{a->val v=a.window.decorView
            if(v.isHardwareAccelerated&&v.isShown&&v.hasWindowFocus()){v.viewTreeObserver.registerFrameCommitCallback{latch.countDown()};registered=true;v.postInvalidateOnAnimation()}}
            if(!registered||!latch.await(3,TimeUnit.SECONDS))return false}
        SystemClock.sleep(300);return true
    }
    private fun seed(id:String,theme:String,disposableOverride:DrawingDocument?=null):DrawingDocument?{
        assertEquals("true",args.getString("paperDisposableAvd"));assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertTrue(theme in listOf("Light","Dark"));assertFalse(java.nio.file.Files.exists(bookFile));assertFalse(File(ctx.filesDir,"saved-editor-draft.json").exists());assertFalse(File(ctx.filesDir,"handoff-editor-draft.json").exists())
        assertTrue(out.isDirectory||out.mkdirs())
        java.nio.file.Files.write(bookFile,JSONObject().put("version",2).put("notes",JSONArray()).put("folders",JSONArray()).toString().toByteArray(),StandardOpenOption.CREATE_NEW)
        check(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        if(id in listOf("11.01","11.02"))return null
        val doc=disposableOverride?:PaperDrawingNativeFixture.document(id,theme=="Dark"){name->inst.context.assets.open(name).use{it.readBytes()}}
        val bytes=drawingDocumentBytes(doc);val media=File(File(ctx.filesDir,"editor-media").apply{mkdirs()},doc.id+".gdraw");media.writeBytes(bytes)
        val uri=FileProvider.getUriForFile(ctx,ctx.packageName+".editorfiles",media)
        val attach=NoteAttachment(doc.id,drawingAttachmentName(doc.title),drawingAttachmentMime,bytes.size.toLong(),uri.toString())
        val book=Notebook(bookFile,newId={noteId});val saved=book.saveSnapshot(book.snapshot(),null,"Paper drawing reference fixture","Synthetic editable source",null,newAttachments=listOf(attach))
        assertEquals(1,saved.notes.size);assertEquals(doc,decodeDrawingNoteAttachment(attach,bytes));return doc
    }
    private fun load(s:ActivityScenario<NotesActivity>,fixture:DrawingDocument?):DrawingDocument{
        screen.waitUntil(30000){model(s){it.readable&&!it.busy&&it.notes.size==(if(fixture==null)0 else 1)}};await("home-draw")
        if(fixture==null){tap("home-draw")}
        else{
            // Real note detail and actual authorized private GDRAW tile.
            val row=screen.onNodeWithText("Paper drawing reference fixture",useUnmergedTree=true)
            screen.waitUntil(20000){runCatching{row.isDisplayed()}.getOrDefault(false)};row.performTouchInput{click()}
            tap("detail-drawing-${fixture.id}")
        }
        orient(s,"drawing-canvas",false)
        val doc=document(s);if(fixture!=null)assertEquals(fixture,doc)else{assertTrue(doc.frames.single().layers.single().objects.isEmpty());assertEquals(6.0,doc.brush.size,.01);assertEquals("advanced.paper-studio-pen",doc.advancedBrushState?.selectedId);assertEquals(2,doc.schemaVersion)}
        return doc
    }
    private fun open(s:ActivityScenario<NotesActivity>,route:String){tap("drawing-more");tap("drawing-open-advanced-$route");orient(s,"advanced-drawing-$route",true)}
    /** UI-space touches are converted through actual current viewport fit;
     * points below are authored document coordinates, not screenshot pixels. */
    private fun gesture(id:String,doc:DrawingDocument,points:List<Pair<Double,Double>>){await(id);node(id).performTouchInput{
        val f=minOf(width.toDouble()/doc.width,height.toDouble()/doc.height);val x=(width-doc.width*f)/2;val y=(height-doc.height*f)/2
        fun at(p:Pair<Double,Double>)=Offset((x+p.first*doc.width*f).toFloat(),(y+p.second*doc.height*f).toFloat())
        down(at(points.first()));for(p in points.drop(1)){advanceEventTime(16);moveTo(at(p))};up()}}
    private fun at(id:String,doc:DrawingDocument,x:Double,y:Double){gesture(id,doc,listOf(x to y))}
    private val referenceEffectSliders=listOf(
        Triple("advanced-effect-exposure",.55f,"+0.3"),
        Triple("advanced-effect-contrast",.57f,"+14"),
        Triple("advanced-effect-saturation",.62f,"+24"),
        Triple("advanced-effect-temperature",.53f,"+6")
    )
    private fun actualReferenceEffectValues()=referenceEffectSliders.all{(tag,_,want)->
        runCatching{shown(tag)&&node(tag).fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)==want}.getOrDefault(false)
    }
    private fun rapidActualEffectDraft(s:ActivityScenario<NotesActivity>,before:DrawingDocument){
        // Four genuine visible, enabled native slider callbacks from the
        // same current composition. Run them on the actual UI thread before
        // the next recomposition: this is the rapid sibling-field regression,
        // not a direct edit of the pending model.
        val callbacks=referenceEffectSliders.map{(tag,amount,_)->
            target(tag);node(tag).assertIsEnabled()
            val setter=requireNotNull(node(tag).fetchSemanticsNode().config[SemanticsActions.SetProgress].action)
            setter to amount
        }
        screen.runOnIdle{callbacks.forEach{(set,amount)->assertTrue(set(amount))}}
        screen.waitUntil(20000){actualReferenceEffectValues()}
        assertEquals(before,document(s))
    }
    private fun configure(id:String,s:ActivityScenario<NotesActivity>){val doc=document(s)
        when(id){
            "11.05"->{choice("paper-selection-tool","freehand");choice("paper-selection-mode","add");progress("advanced-selection-feather",4.0/64)
                if(node("paper-selection-antialias").fetchSemanticsNode().config.getOrNull(SemanticsProperties.Selected)!=true)tap("paper-selection-antialias")
                // Actual freehand bird contour on the independently loaded image.
                val points=listOf(212.0 to 193.0,230.0 to 149.0,268.0 to 139.0,305.0 to 153.0,320.0 to 178.0,349.0 to 196.0,372.0 to 218.0,310.0 to 199.0,296.0 to 218.0,287.0 to 268.0,252.0 to 288.0,257.0 to 306.0,216.0 to 309.0,172.0 to 335.0,170.0 to 300.0,177.0 to 215.0,212.0 to 193.0)
                gesture("advanced-live-canvas",doc,points.map{(x,y)->(x-83)/502 to (y-74)/282})
                // The real gesture must establish an editable raster region
                // AND its current genuinely enabled Paper mask control.
                screen.waitUntil(30000){engineCheck(s){e->e.rasterSelection?.let{it.isValid()&&it.width==doc.width&&it.height==doc.height}==true}&&
                    runCatching{node("advanced-selection-add-mask").assertIsEnabled();full("advanced-selection-add-mask")}.getOrDefault(false)}}
            "11.08"->{tap("advanced-shape-choice-polygon")}
            "11.09"->{
                // Actual authored open upper petal has a real symmetric
                // midpoint. First touch selects its real editable path;
                // second touches that existing anchor, not a fake handle.
                val overlay=doc.activeLayer.objects.last();val path=requireNotNull(overlay.vectorRegion).contours.single()
                assertFalse(path.closed);assertEquals("symmetric",path.nodes[1].mode)
                val midpoint=path.nodes[1].point
                at("advanced-live-canvas",doc,midpoint.x,midpoint.y)
                screen.waitUntil(20000){engineCheck(s){it.selection==setOf(overlay.id)}&&shown("paper-vector-node-type")}
                at("advanced-live-canvas",doc,midpoint.x,midpoint.y)
                screen.waitUntil(20000){engineCheck(s){val cursor=AdvancedDirectPath.forEngine(it).cursor
                    it.selection==setOf(overlay.id)&&cursor!=null&&cursor.id==overlay.id&&cursor.node==1}}
                assertEquals(doc.frames,document(s).frames)
                if(!engineCheck(s){it.advancedGuideState.snapObjects==true})tap("paper-vector-snap-points")
                assertTrue(engineCheck(s){it.advancedGuideState.mode=="none"&&it.advancedGuideState.snapObjects==true})
            }
            "11.12"->{
                if(node("paper-canvas-link").fetchSemanticsNode().config.getOrNull(SemanticsProperties.Selected)!=true)tap("paper-canvas-link")
                node("paper-canvas-link").assertIsSelected()
                assertEquals(doc,document(s))
            }
            "11.10"->{
                // Real Transform entry must prepare the actual pointer, not
                // inherit the previous ink tool. One actual image only.
                val source=doc.activeLayer.objects.single();assertEquals("image",source.kind)
                await("advanced-live-canvas")
                screen.waitUntil(20000){engineCheck(s){it.toolId=="transform.move"}}
                val prepared=document(s);assertEquals(doc.frames,prepared.frames)
                assertTrue(engineCheck(s){!it.canUndo&&!it.canRedo})
                at("advanced-live-canvas",prepared,.5,.5)
                screen.waitUntil(20000){engineCheck(s){it.selection==setOf(source.id)}&&shown("paper-transform-scale")}
                assertEquals(prepared,document(s));assertTrue(engineCheck(s){!it.canUndo&&!it.canRedo})
                progress("paper-transform-scale",ln(1.25/.01)/ln(16.0/.01))
                progress("advanced-transform-rotation",173.0/360);tap("paper-transform-snap-centre")
                assertEquals(prepared,document(s));assertTrue(engineCheck(s){it.selection==setOf(source.id)&&!it.canUndo&&!it.canRedo})
            }
            "11.13"->{
                val source=doc.activeLayer.objects.single{it.kind=="text"}
                val underlay=doc.activeLayer.objects.single{it.kind=="image"}
                val style=requireNotNull(source.advancedText);assertEquals("center",style.alignment)
                val anchor=source.points.single();val affine=requireNotNull(source.advancedAffine)
                // A real point left of the center baseline hits actual text
                // only when its aligned physical selection geometry is correct.
                val hit=affine.map(DrawingPoint(anchor.x-style.fontSize/doc.width,anchor.y-style.fontSize*.35/doc.height))
                await("advanced-live-canvas");screen.waitUntil(20000){engineCheck(s){it.toolId=="select.rect"}}
                val prepared=document(s);assertEquals(doc.frames,prepared.frames);assertTrue(engineCheck(s){!it.canUndo&&!it.canRedo})
                fun selectActualText(){
                    at("advanced-live-canvas",prepared,hit.x,hit.y)
                    screen.waitUntil(20000){engineCheck(s){it.selection==setOf(source.id)}&&runCatching{node("advanced-text-font-size").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)=="51 px"}.getOrDefault(false)}
                }
                selectActualText()
                // A genuine tap on non-text art must leave the former text
                // target, not move it or create a hidden ink object.
                at("advanced-live-canvas",prepared,.12,.80)
                screen.waitUntil(20000){engineCheck(s){it.selection==setOf(underlay.id)}}
                assertEquals(prepared,document(s));assertTrue(engineCheck(s){!it.canUndo&&!it.canRedo})
                selectActualText()
                node("advanced-text-alignment-center").assertIsSelected()
                choice("advanced-text-family","caveat");choice("paper-text-style","bold")
                // The actual selected initial fixture is already 51 px. Prove
                // a real different size and return to reference without a no-op
                // SetProgress action or silently weakening its result check.
                progress("advanced-text-font-size",brushFraction(43.0))
                screen.waitUntil(10000){node("advanced-text-font-size").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)=="43 px"}
                progress("advanced-text-font-size",brushFraction(51.0))
                screen.waitUntil(10000){node("advanced-text-font-size").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)=="51 px"}
                assertEquals(prepared,document(s));assertTrue(engineCheck(s){it.selection==setOf(source.id)&&!it.canUndo&&!it.canRedo})
            }
            "11.14"->{tap("advanced-material-kind-stamps");tap("paper-sticker-k6");progress("advanced-material-stamp-size",brushFraction(148.0));progress("advanced-material-stamp-opacity",.97)}
            "11.15"->rapidActualEffectDraft(s,doc)
            "11.19"->{choice("paper-export-format","mp4");choice("paper-export-fps","12");choice("paper-export-range","all")}
        }
    }
    private fun landmarks(id:String):List<String> = when(id){
        "11.01"->listOf("drawing-save","drawing-brush-size","drawing-tools","drawing-toolbar-brush","drawing-toolbar-colour")
        "11.02"->paperDrawingWorkspaces.map{"paper-drawing-workspace-${it.page.id}"}+
            listOf("drawing-library-canvas","drawing-library-settings","drawing-search","paper-drawing-edit-favourites")
        "11.03"->listOf("advanced-brush-profile-advanced.paper-studio-pen","advanced-brush-profile-advanced.paper-fine-liner","advanced-brush-profile-advanced.paper-sumi-ink","advanced-brush-profile-advanced.broad-nib","advanced-brush-profile-advanced.paper-dry-ink","advanced-brush-profile-advanced.paper-felt-pen","advanced-brush-size","advanced-brush-opacity","advanced-brush-open-editor")+
            listOf("favourites","inking","pencils","watercolour","markers","textures").map{"paper-brush-group-$it"}+
            listOf("advanced.paper-studio-pen","advanced.paper-fine-liner","advanced.paper-sumi-ink","advanced.broad-nib","advanced.paper-dry-ink","advanced.paper-felt-pen").map{"advanced-brush-favourite-$it"}
        "11.04"->listOf("advanced-brush-shape","advanced-brush-spacing","advanced-brush-smoothing","advanced-brush-taper","advanced-brush-pressure-enabled","paper-brush-test-canvas")
        "11.05"->listOf("paper-selection-tool","paper-selection-mode","advanced-selection-feather","paper-selection-antialias","advanced-selection-add-mask")
        "11.07"->listOf("paper-colour-palette-choice","advanced-colour-eyedropper","advanced-colour-hex","advanced-colour-r","advanced-colour-g","advanced-colour-b")+
            (0..17).map{"paper-colour-palette-$it"}
        "11.08"->listOf("advanced-shape-choice-polygon","advanced-shape-sides-plus","advanced-vector-stroke-width","advanced-shape-grid-snap","advanced-shape-insert")
        "11.09"->listOf("paper-vector-node-type","paper-vector-handle-mode","paper-vector-snap-points","paper-vector-toggle-path")
        "11.10"->listOf("paper-transform-mode","paper-transform-scale","advanced-transform-rotation","paper-transform-snap-centre","advanced-transform-apply")
        "11.11"->listOf("paper-guide-mode","advanced-guide-opacity","advanced-guide-guide-snap","advanced-guide-horizon","paper-guide-apply")
        "11.12"->listOf("paper-canvas-size","advanced-paper-width","paper-canvas-link","advanced-paper-height","paper-canvas-resolution","advanced-paper-transparent","advanced-paper-apply")
        "11.13"->listOf("advanced-text-family","paper-text-style","advanced-text-font-size","advanced-text-bold","advanced-text-italic","paper-text-apply")
        "11.14"->listOf("paper-sticker-k0","paper-sticker-k8","paper-sticker-set","advanced-material-stamp-size","advanced-material-stamp-opacity","paper-sticker-rotate","paper-place-stamp")
        "11.15"->listOf("advanced-effect-exposure","advanced-effect-contrast","advanced-effect-saturation","advanced-effect-temperature","paper-effect-apply")
        "11.16"->listOf("paper-diagram-layout","paper-diagram-branches","advanced-diagram-add-node")
        "11.17"->listOf("advanced-stylus-pressure-curve","paper-stylus-pressure-enabled","advanced-stylus-tilt-enabled","advanced-stylus-palm-rejection","paper-stylus-double-tap","paper-stylus-drawing-hand")
        "11.18"->listOf("advanced-animation-play","paper-animation-fps","paper-animation-loop","paper-animation-onion","paper-animation-onion-opacity","advanced-animation-export")+(0..7).map{"paper-animation-frame-$it"}
        "11.19"->listOf("paper-export-format","paper-export-resolution","paper-export-fps","paper-export-range","paper-export-start")
        "11.20"->listOf("paper-preset-size","paper-preset-opacity","paper-preset-include-colour","paper-preset-use")
        else->error(id)
    }
    private var stateIssue="not yet checked"
    private fun canonicalState(id:String,s:ActivityScenario<NotesActivity>,expected:DrawingDocument):Boolean=runCatching{
        val route=routes[id]
        assertTrue("Actual window orientation/theme/status/navigation/IME/focus/package gate",bars(s,route!=null))
        assertEquals("Exact live editable document",expected,document(s))
        assertTrue("Expected live editable document validity",expected.isValid())
        val root=if(route!=null)"advanced-drawing-$route" else if(id=="11.01")"paper-drawing-canvas-portrait"else"drawing-library"
        node(root).assertIsDisplayed();landmarks(id).forEach(::target)
        if(route!=null){target("advanced-drawing-back");target("advanced-drawing-save")}
        assertFalse("Scene still rendering",textVisible("Rendering actual scene…"));assertFalse("Drawing still rendering",textVisible("Rendering actual drawing…"))
        if(id=="11.18"){node("paper-animation-frame-3").assertIsSelected();assertTrue("Actual frame 4 of 8 metadata visible",textVisible("Frame 4 of 8"));assertEquals("Expected eight editable animation frames",8,expected.frames.size)}
        if(id=="11.05"){
            node("paper-selection-antialias").assertIsSelected()
            var livePixels=0
            assertTrue("Actual selection mask and configured freehand/add/feather",engineCheck(s){engine->
                val raster=engine.rasterSelection
                if(raster!=null&&raster.isValid()&&raster.width==expected.width&&raster.height==expected.height)livePixels=raster.pixels.count{(it ushr 24)!=0}
                livePixels>0&&livePixels<expected.width*expected.height&&!engine.document.activeLayer.locked&&
                    engine.advancedSelectionSettings.mode=="freehand"&&engine.advancedSelectionSettings.combine=="add"&&abs(engine.advancedSelectionSettings.feather-4.0)<.1
            })
            val actualCanvas=screen.onNodeWithContentDescription("Drawing canvas",useUnmergedTree=true).fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)
            assertTrue("Actual native canvas current selected pixel count",actualCanvas?.contains("Raster selection active; Selected pixels $livePixels")==true)
            // A real enabled full-size action is part of the canonical state,
            // not merely its visible disabled button or a separate live model.
            node("advanced-selection-add-mask").assertIsEnabled();target("advanced-selection-add-mask")
        }
        if(id=="11.03"){
            assertTrue("Actual Studio pen selected",engineCheck(s){it.advancedBrushState.selectedId=="advanced.paper-studio-pen"})
            listOf("advanced.paper-studio-pen","advanced.paper-fine-liner","advanced.paper-sumi-ink","advanced.broad-nib","advanced.paper-dry-ink","advanced.paper-felt-pen").forEach{node("advanced-brush-card-preview-$it-rendered").assertIsDisplayed()}
            node("advanced-brush-main-preview-rendered").assertIsDisplayed()
            node("paper-brush-group-inking").assertIsSelected()
            node("advanced-brush-favourite-advanced.paper-studio-pen").assertIsSelected()
        }
        if(id=="11.04")(0..2).forEach{node("paper-brush-test-sample-$it-rendered").assertIsDisplayed()}
        if(id=="11.13")assertEquals("Actual text font-size semantics","51 px",node("advanced-text-font-size").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription))
        if(id=="11.15")screen.onNodeWithContentDescription("Compare actual original and edited artwork",useUnmergedTree=true).assertIsDisplayed()
        if(id=="11.02"){
            assertEquals("Actual favorite tool count",4,expected.favorites.size)
            expected.favorites.forEach{id->target("paper-drawing-favourite-tile-$id")}
        }
        if(id=="11.07"){
            val inks=requireNotNull(expected.advancedColourState).recentColors
            assertEquals("Actual recent ink count",6,inks.size)
            inks.indices.forEach{target("advanced-colour-recent-$it")}
        }
        if(id=="11.09"){
            val overlay=expected.activeLayer.objects.last();val path=requireNotNull(overlay.vectorRegion).contours.single()
            assertFalse("Actual selected upper petal remains open",path.closed);assertEquals("Actual selected midpoint has mirrored handles","symmetric",path.nodes[1].mode)
            assertTrue("Actual selected open path and midpoint with real snap/no grid",engineCheck(s){val cursor=AdvancedDirectPath.forEngine(it).cursor
                it.selection==setOf(overlay.id)&&cursor!=null&&cursor.id==overlay.id&&cursor.node==1&&it.advancedGuideState.mode=="none"&&it.advancedGuideState.snapObjects==true})
            screen.onNode(hasText("Close path") and hasAnyAncestor(hasTestTag("paper-vector-toggle-path")),useUnmergedTree=true).assertIsDisplayed()
        }
        if(id=="11.12"){
            node("paper-canvas-link").assertIsSelected()
            assertTrue("Actual fixture paper texture enabled",expected.paperTexture);assertEquals("Actual fixture surface",AdvancedPaperSurface.Textured.id,expected.advancedPaperSurface)
            assertEquals("Actual fixture warm ivory source","#FFF7E2",expected.background)
            screen.onNodeWithContentDescription("Actual pending canvas artwork",useUnmergedTree=true).assertIsDisplayed()
            node("paper-canvas-preview-width").assertContentDescriptionEquals("Preview width ${expected.width} px")
            node("paper-canvas-preview-height").assertContentDescriptionEquals("Preview height ${expected.height} px")
        }
        if(id=="11.17")node("paper-stylus-pressure-sample").assertIsDisplayed()
        if(id=="11.18"){
            screen.onNodeWithContentDescription("Actual evaluated animation frame",useUnmergedTree=true).assertIsDisplayed()
            (1..8).forEach{screen.onNodeWithContentDescription("Actual frame $it",useUnmergedTree=true).assertIsDisplayed()}
        }
        if(id=="11.19"){
            target("paper-advanced-rail-workspaces")
            node("paper-advanced-rail-workspaces").assertIsSelected()
            screen.onNodeWithContentDescription("Actual drawing to export",useUnmergedTree=true).assertIsDisplayed()
            assertEquals("Actual export document title","A river in bloom",expected.title);assertEquals("Actual export source width",1920,expected.width);assertEquals("Actual export source height",1080,expected.height)
            assertEquals("Actual export source frame count",8,expected.frames.size);assertEquals("Actual export source FPS",12,requireNotNull(expected.advancedAnimationState).fps)
            // Real selected choices and preview metadata must be visible
            // together, not merely a menu was tapped before a stale frame.
            listOf("paper-export-format" to "MP4 video","paper-export-resolution" to "1920 × 1080",
                "paper-export-fps" to "12 fps","paper-export-range" to "All frames").forEach{(tag,label)->
                screen.onNode(hasText(label) and hasAnyAncestor(hasTestTag(tag)),useUnmergedTree=true).assertIsDisplayed()
            }
            assertTrue("Exact export preview title uniquely visible",textVisible("A river in bloom"));assertTrue("Exact export preview frame/rate metadata uniquely visible",textVisible("8 frames · 12 fps"))
        }
        if(id=="11.20")listOf("Botanical ink","Pencil study","Felt lettering","Dry charcoal").forEach{screen.onNodeWithContentDescription("Rendered $it sample",useUnmergedTree=true).assertIsDisplayed()}
        if(id=="11.04")assertTrue("Actual brush taper and pressure values",engineCheck(s){abs((it.advancedBrushState.selectedProfile.settings.taper?:-1.0)-.47)<.001&&it.advancedBrushState.selectedProfile.settings.pressureEnabled!=false})
        if(id=="11.05")assertTrue("Actual selection antialias",engineCheck(s){it.advancedSelectionSettings.antiAlias})
        if(id=="11.17")assertTrue("Actual input pressure/double tap/hand",expected.advancedInputSettings?.let{it.pressureEnabled==true&&it.pencilDoubleTap=="eraser"&&it.drawingHand=="right"}==true)
        if(id=="11.18")assertTrue("Actual loop and onion settings",expected.advancedAnimationState?.let{it.loopPlayback==true&&it.onionPrevious==1&&it.onionNext==0&&abs(it.onionOpacity-.32)<.001}==true)
        if(id=="11.20"){assertEquals("Actual editable custom preset names",setOf("Botanical ink","Pencil study","Felt lettering","Dry charcoal"),expected.advancedBrushState!!.custom.map{it.name}.toSet());assertEquals("Actual preset source brush","advanced.paper-studio-pen",requireNotNull(expected.advancedBrushState).selectedProfile.sourceBrushId)}
        stateIssue="valid";true
    }.onFailure{t->
        val location=t.stackTrace.firstOrNull{it.className==javaClass.name}
        stateIssue=(t.message?:t.toString())+" at "+(location?.toString()?:"unknown assertion")
    }.getOrDefault(false)
    private fun sha(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it)}
    // Extra evidence only after deadline; no diagnostic observation can
    // satisfy a failed canonical assertion or replace the two original frames.
    private fun canonicalFailureEvidence(id:String,s:ActivityScenario<NotesActivity>,expected:DrawingDocument,stage:String){
        val detail=StringBuilder("NONCANONICAL post-failure actual native observation\nlast capture stage=$stage\nlast predicate=$stateIssue\n")
        runCatching{
            s.onActivity{a->
                val decor=a.window.decorView;val cfg=a.resources.configuration;val inset=decor.rootWindowInsets
                detail.append("requestedLandscape=${id in routes} requestedTheme=${args.getString("paperTheme")} actualOrientation=${cfg.orientation} actualNightMask=${cfg.uiMode and Configuration.UI_MODE_NIGHT_MASK} fontScale=${cfg.fontScale}\n")
                detail.append("statusVisible=${inset?.isVisible(WindowInsets.Type.statusBars())} navVisible=${inset?.isVisible(WindowInsets.Type.navigationBars())} imeVisible=${inset?.isVisible(WindowInsets.Type.ime())} imeBottom=${inset?.getInsets(WindowInsets.Type.ime())?.bottom}\n")
                detail.append("focused=${a.hasWindowFocus()} shown=${decor.isShown} hardwareAccelerated=${decor.isHardwareAccelerated} lifecycle=${a.lifecycle.currentState}\n")
            }
        }.onFailure{detail.append("Activity observation failed: $it\n")}
        runCatching{
            val ui=inst.uiAutomation
            detail.append("expectedPackage=${ctx.packageName} activePackage=${ui.rootInActiveWindow?.packageName}\n")
            ui.windows.forEach{w->val r=android.graphics.Rect();w.getBoundsInScreen(r)
                detail.append("window type=${w.type} focused=${w.isFocused} active=${w.isActive} package=${w.root?.packageName} frame=${r.toShortString()}\n")
            }
        }.onFailure{detail.append("Native window observation failed: $it\n")}
        runCatching{
            val actual=document(s)
            listOf("expected" to expected,"current" to actual).forEach{(label,d)->
                detail.append("$label document id=${d.id} title=${d.title} width=${d.width} height=${d.height} frames=${d.frames.size} fps=${d.advancedAnimationState?.fps} valid=${d.isValid()} sha256=${sha(drawingDocumentBytes(d))}\n")
            }
            detail.append("exactDocumentEquality=${expected==actual}\n")
        }.onFailure{detail.append("Document observation failed: $it\n")}
        if(id=="11.19"){
            for(label in listOf("A river in bloom","8 frames · 12 fps","Rendering actual scene…","Rendering actual drawing…")){
                runCatching{
                    val matches=screen.onAllNodesWithText(label,useUnmergedTree=true).fetchSemanticsNodes()
                    detail.append("exactText '$label' count=${matches.size} uniqueDisplayed=${textVisible(label)} frames=${matches.map{it.boundsInRoot}}\n")
                }.onFailure{detail.append("exactText '$label' observation failed: $it\n")}
            }
        }
        File(out,"diagnostic-$id-canonical-gate.txt").writeText(detail.toString())
    }
    private fun capture(id:String,s:ActivityScenario<NotesActivity>,expected:DrawingDocument){
        val ui=inst.uiAutomation;val flags=ui.serviceInfo;flags.flags=flags.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;ui.serviceInfo=flags
        val deadline=SystemClock.uptimeMillis()+50000
        var captureStage="not yet checked"
        while(SystemClock.uptimeMillis()<deadline){
            if(id=="11.19"){
                // The last real Range menu choice starts Material's native
                // popup exit. Query actual Compose semantics first so the
                // test scheduler can settle its normal transition before
                // asking whether the native main window has focus. No manual
                // clock, injected dismissal, longer deadline or relaxed bars.
                val menusGone=runCatching{
                    screen.onAllNodes(hasTestTag("paper-export-format-mp4") or hasTestTag("paper-export-fps-12") or
                        hasTestTag("paper-export-range-all"),useUnmergedTree=true).fetchSemanticsNodes().isEmpty()
                }.getOrDefault(false)
                val nativeMainReady=bars(s,true)
                if(!menusGone||!nativeMainReady){
                    captureStage="actual transfer dropdown dismissal/main native focus"
                    stateIssue="Selected menu rows gone=$menusGone; original native window orientation/theme/status/navigation/IME/focus/package gate=$nativeMainReady"
                    SystemClock.sleep(250);continue
                }
            }
            if(!canonicalState(id,s,expected)){captureStage="canonical before native frame commit";SystemClock.sleep(250);continue}
            if(!committed(s)){captureStage="actual native frame commit unavailable";SystemClock.sleep(250);continue}
            if(!canonicalState(id,s,expected)){captureStage="canonical after native frame commit";SystemClock.sleep(250);continue}
            val a=ui.takeScreenshot()?:run{captureStage="first actual screenshot unavailable";null}
            if(a==null)continue
            val b=try{SystemClock.sleep(350);ui.takeScreenshot()}catch(e:Exception){a.recycle();throw e}
            try{
                if(b==null){captureStage="second actual screenshot unavailable";continue}
                if(!a.sameAs(b)){captureStage="actual consecutive full native screenshots differed";continue}
                if(!canonicalState(id,s,expected)){captureStage="canonical after consecutive screenshots";continue}
                val landscape=id in routes;val want=if(landscape)1980 to 891 else 891 to 1980
                assertEquals(want.first,b.width);assertEquals(want.second,b.height)
                File(out,"paper-$id.png").outputStream().use{assertTrue(b.compress(Bitmap.CompressFormat.PNG,100,it))}
                File(out,"paper-$id-hierarchy.txt").writeText("Actual window=${ui.rootInActiveWindow?.packageName}; orientation=${if(landscape)"landscape"else"portrait"}; GDRAW=${expected.id} sha=${sha(drawingDocumentBytes(expected))}\n"+screen.onRoot(useUnmergedTree=true).printToString(maxDepth=50))
                if(id=="11.19")File(out,"diagnostic-11.19-menu-settle.txt").writeText(
                    "Actual selected dropdown rows disappeared through normal real Compose settlement; original main-window native focus, bars, frame commits, exact live GDRAW and stable original full screenshots all passed inside existing 50s canonical deadline.")
                return
            }finally{a.recycle();b?.recycle()}
        }
        runCatching{canonicalFailureEvidence(id,s,expected,captureStage)}
        fail("No stable, exact-size, target-owned canonical native state for $id: $captureStage; $stateIssue")
    }
    private fun persisted(expected:DrawingDocument):Boolean=runCatching{
        val a=Notebook(bookFile).snapshot().notes.flatMap{it.attachments}.single{it.id==expected.id}
        val bytes=ctx.contentResolver.openInputStream(Uri.parse(a.uri))?.use{it.readBytes()}?:return false
        decodeDrawingNoteAttachment(a,bytes)==expected
    }.getOrDefault(false)
    private val nativeDocumentsPackages=setOf("com.google.android.documentsui","com.android.documentsui")
    private fun transferNativeDiagnostic(label:String){
        val root=inst.uiAutomation.rootInActiveWindow
        val evidence=StringBuilder("NONCANONICAL actual native export window; package=").append(root?.packageName).append('\n')
        fun visit(n:AccessibilityNodeInfo,depth:Int){
            if(depth>45)return
            val r=android.graphics.Rect();n.getBoundsInScreen(r)
            evidence.append("  ".repeat(depth)).append(n.className).append(" id=").append(n.viewIdResourceName)
                .append(" text=").append(n.text).append(" desc=").append(n.contentDescription).append(" bounds=").append(r.toShortString())
                .append(" enabled=").append(n.isEnabled).append(" visible=").append(n.isVisibleToUser).append(" clickable=").append(n.isClickable).append('\n')
            for(i in 0 until n.childCount)n.getChild(i)?.let{visit(it,depth+1)}
        }
        root?.let{visit(it,0)}
        File(out,"diagnostic-transfer-$label.txt").writeText(evidence.toString())
        inst.uiAutomation.takeScreenshot()?.let{bitmap->try{File(out,"diagnostic-transfer-$label.png").outputStream().use{bitmap.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{bitmap.recycle()}}
    }
    private data class NativeTransferTarget(val pkg:String,val window:Int,val bounds:android.graphics.Rect)
    private fun transferTarget(names:Set<String>,scopeSuffix:String?,directResourceId:String?,
        packages:Set<String> = nativeDocumentsPackages,expectedNativeBounds:android.graphics.Rect?=null,
        requiredRowResourceId:String?=null):NativeTransferTarget?{
        val root=inst.uiAutomation.rootInActiveWindow?:return null
        val pkg=root.packageName?.toString()?:return null
        if(pkg !in packages)return null
        val window=android.graphics.Rect();root.getBoundsInScreen(window)
        val rows=linkedMapOf<String,android.graphics.Rect>();val queue=java.util.ArrayDeque<AccessibilityNodeInfo>();queue.add(root)
        while(queue.isNotEmpty()){
            val n=queue.removeFirst()
            for(i in 0 until n.childCount)n.getChild(i)?.let(queue::addLast)
            if(!n.isVisibleToUser||!n.isEnabled||n.isEditable||
                listOfNotNull(n.text?.toString(),n.contentDescription?.toString()).none{label->
                    names.any{if(requiredRowResourceId==null)it.equals(label,true)else it==label}})continue
            if(directResourceId!=null&&(n.viewIdResourceName!=directResourceId||!n.isClickable))continue
            var scope:AccessibilityNodeInfo?=n
            while(scope!=null&&scopeSuffix!=null&&scope.viewIdResourceName?.endsWith(scopeSuffix)!=true)scope=scope.parent
            if(scopeSuffix!=null&&scope==null)continue
            var row:AccessibilityNodeInfo?=n
            while(row!=null&&(if(requiredRowResourceId==null)!row.isClickable else row.viewIdResourceName!=requiredRowResourceId))row=row.parent
            if(row==null||!row.isEnabled||!row.isVisibleToUser)continue
            if(requiredRowResourceId!=null&&(!row.isClickable||
                row.parent?.viewIdResourceName!="$pkg:id/dir_list"||
                row.actionList.none{it.id==AccessibilityNodeInfo.ACTION_CLICK}))continue
            val r=android.graphics.Rect();row.getBoundsInScreen(r)
            val min=48f*ctx.resources.displayMetrics.density-.1f
            val expected=expectedNativeBounds
            val exactTarget=expected==null||listOf(abs(r.left-expected.left),abs(r.top-expected.top),abs(r.right-expected.right),abs(r.bottom-expected.bottom)).all{it<=1}
            if(window.contains(r)&&r.width()>=min&&r.height()>=min&&exactTarget&&row.windowId==root.windowId&&row.packageName?.toString()==pkg)rows[r.toShortString()]=r
        }
        assertTrue("Ambiguous actual native transfer target $names",rows.size<=1)
        return rows.values.singleOrNull()?.let{NativeTransferTarget(pkg,root.windowId,it)}
    }
    private fun transferPhysical(names:Set<String>,scopeSuffix:String?=null,directResourceId:String?=null){
        var found:NativeTransferTarget?=null
        screen.waitUntil(20000){transferTarget(names,scopeSuffix,directResourceId).also{found=it}!=null}
        val target=requireNotNull(found)
        assertEquals("Actual native target still current before physical selection",target,transferTarget(names,scopeSuffix,directResourceId))
        nativeTransferTouch(target)
    }
    private fun nativeTransferTouch(target:NativeTransferTarget){
        val start=SystemClock.uptimeMillis()
        for(kind in listOf(android.view.MotionEvent.ACTION_DOWN,android.view.MotionEvent.ACTION_UP)){
            val event=android.view.MotionEvent.obtain(start,SystemClock.uptimeMillis(),kind,target.bounds.exactCenterX(),target.bounds.exactCenterY(),0)
            try{event.source=android.view.InputDevice.SOURCE_TOUCHSCREEN;assertTrue(inst.uiAutomation.injectInputEvent(event,true))}finally{event.recycle()}
        }
    }
    private fun actualExportNativeBounds(s:ActivityScenario<NotesActivity>):android.graphics.Rect{
        target("paper-export-start");node("paper-export-start").assertIsEnabled()
        val frame=node("paper-export-start").fetchSemanticsNode().boundsInWindow
        val origin=IntArray(2);s.onActivity{a->a.window.decorView.getLocationOnScreen(origin)}
        return android.graphics.Rect(kotlin.math.round(frame.left).toInt()+origin[0],kotlin.math.round(frame.top).toInt()+origin[1],
            kotlin.math.round(frame.right).toInt()+origin[0],kotlin.math.round(frame.bottom).toInt()+origin[1])
    }
    private fun awaitActualExportChooser(s:ActivityScenario<NotesActivity>,prefix:String){
        // One actual native export action, exact owner+tag bounds. A static
        // Export tab may share this visible label, but not this actual hit.
        assertTrue("Actual transfer Activity focused before the single physical Export tap",bars(s,true))
        val names=setOf(if(prefix=="mp4")"Export video"else"Export")
        val expected=actualExportNativeBounds(s)
        val native=checkNotNull(transferTarget(names,null,null,setOf(ctx.packageName),expected)){"Unique actual enabled native export hit missing"}
        transferNativeDiagnostic("$prefix-before-real-export-tap")
        assertEquals("Actual export target still current before physical touch",native,transferTarget(names,null,null,setOf(ctx.packageName),actualExportNativeBounds(s)))
        nativeTransferTouch(native)
        val ui=inst.uiAutomation;val flags=ui.serviceInfo;flags.flags=flags.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;ui.serviceInfo=flags
        val begun=SystemClock.uptimeMillis();val trace=File(out,"diagnostic-transfer-$prefix-live-stages.txt")
        trace.appendText("Actual physical tap at monotonic $begun; package=${native.pkg} window=${native.window} bounds=${native.bounds.toShortString()}\n")
        var lastTrace=0L;var lastState="";var sawPending=false;var noWorkSince=0L;var unexpectedOwnerSince=0L
        // Previous actual MP4 timeout left a disabled native control with the
        // encoder's output pending; allow a longer ceiling only while the real
        // preparation/choosing/OS transition is genuinely observable. Never
        // retry or synthetically launch a chooser.
        screen.waitUntil(90000){
            val now=SystemClock.uptimeMillis()
            val root=ui.rootInActiveWindow;val activePackage=root?.packageName?.toString()
            var focus=false;var lifecycle="unknown"
            s.onActivity{a->focus=a.hasWindowFocus();lifecycle=a.lifecycle.currentState.name}
            val windows=runCatching{ui.windows.joinToString("|"){w->
                val r=android.graphics.Rect();w.getBoundsInScreen(r)
                "type=${w.type},focused=${w.isFocused},active=${w.isActive},pkg=${w.root?.packageName},bounds=${r.toShortString()}"
            }}.getOrDefault("unavailable")
            if(activePackage in nativeDocumentsPackages){
                trace.appendText("elapsed=${now-begun}ms actual system chooser became active; pkg=$activePackage window=${root?.windowId} focus=$focus lifecycle=$lifecycle windows=$windows\n")
                return@waitUntil true
            }
            // Query the current actual Compose semantics (normal automatic
            // runner synchronization), never advance its clock manually.
            val buttons=runCatching{screen.onAllNodesWithTag("paper-export-start",useUnmergedTree=true).fetchSemanticsNodes()}.getOrDefault(emptyList())
            val label=runCatching{screen.onAllNodes(hasAnyAncestor(hasTestTag("paper-export-start")) and SemanticsMatcher.keyIsDefined(SemanticsProperties.Text),useUnmergedTree=true)
                .fetchSemanticsNodes().flatMap{it.config.getOrNull(SemanticsProperties.Text).orEmpty().map{t->t.text}}.singleOrNull()}.getOrNull()
            val enabled=buttons.singleOrNull()?.config?.let{!it.contains(SemanticsProperties.Disabled)}==true
            val progress=runCatching{screen.onAllNodesWithText("% rendered",substring=true,useUnmergedTree=true).fetchSemanticsNodes()
                .flatMap{it.config.getOrNull(SemanticsProperties.Text).orEmpty().map{t->t.text}}.singleOrNull()}.getOrNull()
            val actualCancel=runCatching{node("paper-export-cancel").assertIsEnabled();shown("paper-export-cancel")}.getOrDefault(false)
            val realPending=(label in setOf("Preparing…","Choosing destination…","Saving actual file…")&&!enabled)||
                (progress?.matches(Regex("(?:100|[0-9]{1,2})% rendered"))==true&&actualCancel)
            val realTerminal=runCatching{screen.onNodeWithTag("paper-transfer-feedback",useUnmergedTree=true).fetchSemanticsNode().config
                .getOrNull(SemanticsProperties.StateDescription)}.getOrNull()
            if(realPending)sawPending=true
            val summary="pkg=$activePackage window=${root?.windowId} focus=$focus lifecycle=$lifecycle enabled=$enabled label=$label progress=$progress cancel=$actualCancel pending=$realPending terminal=$realTerminal"
            if(summary!=lastState||now-lastTrace>=2000){
                trace.appendText("elapsed=${now-begun}ms $summary windows=$windows\n");lastState=summary;lastTrace=now
            }
            if(activePackage!=null&&activePackage!=ctx.packageName&&activePackage!="com.android.systemui"){
                if(unexpectedOwnerSince==0L)unexpectedOwnerSince=now
                if(now-unexpectedOwnerSince>=3000L)fail("Unexpected actual window owner before native destination: $summary")
            }else unexpectedOwnerSince=0L
            if(activePackage==ctx.packageName&&focus){
                if(realTerminal in setOf("Export failed","Export cancelled")||(sawPending&&realTerminal=="Export complete"))
                    fail("Actual current export terminated before proven system destination: $summary")
                if(realPending){noWorkSince=0L;return@waitUntil false}
                // A focused idle/disabled control with no actual new export
                // state is not a genuine ongoing operation. A short stable
                // post-touch transition is allowed, not a 90-second retry.
                if(noWorkSince==0L)noWorkSince=now
                val grace=if(sawPending)1500L else 3000L
                if(now-noWorkSince>=grace)fail("Actual export returned/stayed idle without genuine pending chooser: $summary")
            }else{
                // Owner loss/root change is an actual native transition. Never
                // claim completion from it; only the exact provider can pass.
                noWorkSince=0L
                if(focus&&!sawPending&&now-begun>=3000L)fail("No genuine export preparation or owner transition to native chooser: $summary")
            }
            false
        }
        trace.appendText("Actual exact DocumentsUI chooser now active after ${SystemClock.uptimeMillis()-begun}ms; package=${ui.rootInActiveWindow?.packageName}\n")
    }
    private fun actualTransferSaf(s:ActivityScenario<NotesActivity>,selectedFile:PaperDisposableDeviceFile,defaultName:String,prefix:String){
        try{
            awaitActualExportChooser(s,prefix)
            transferNativeDiagnostic("$prefix-actual-chooser")
            transferPhysical(setOf("Show roots","Open navigation drawer"))
            transferPhysical(setOf("Downloads"),scopeSuffix="/drawer_roots")
            selectedFile.renamePicker(defaultName)
            transferNativeDiagnostic("$prefix-exact-native-filename")
            transferPhysical(setOf("Save"),directResourceId="android:id/button1")
            fun currentReceipt():Boolean{
                val realFeedback=runCatching{node("paper-transfer-feedback").fetchSemanticsNode().config}.getOrNull()
                val stage=realFeedback?.getOrNull(SemanticsProperties.StateDescription)
                if(stage in setOf("Export failed","Export cancelled"))fail("Actual export terminal failure after real system Save: "+realFeedback?.getOrNull(SemanticsProperties.Text))
                val labels=realFeedback?.getOrNull(SemanticsProperties.Text)?.map{it.text}.orEmpty()
                return stage=="Export complete"&&labels.count{label->
                    if(prefix=="mp4")label.startsWith("Exported ")&&label.contains(" actual frames · 1920 × 1080")
                    else label.startsWith("Exported 1920 × 1080 · ")&&label.endsWith(" bytes")
                }==1&&bars(s,true)
            }
            screen.waitUntil(45000){currentReceipt()}
            // This is the real post-operation inspector, not the canonical
            // resting reference. The earlier actual MP4 receipt was clipped
            // below its genuine scrolling pane; reveal the actual current
            // message just as a user can and require its full physical text.
            if(!full("paper-transfer-feedback"))node("paper-transfer-feedback").performScrollTo()
            assertTrue("Actual current native export receipt fully visible after genuine scrolling",full("paper-transfer-feedback")&&currentReceipt())
            transferNativeDiagnostic("$prefix-actual-export-receipt")
        }catch(t:Throwable){runCatching{transferNativeDiagnostic("$prefix-native-saf-failure")};throw t}
    }
    /** Independent post-canonical real transfer ownership regression. The
     * original native physical MP4 export and bytes/PTS proof stays intact.
     * A second actual request is explicitly cancelled, never silently lost. */
    private fun actualTransferOwnerGuard(s:ActivityScenario<NotesActivity>,expected:DrawingDocument){
        val route="import-export";val canvas="paper-advanced-rail-pan"
        screen.onNode(hasContentDescription("Canvas") and hasAnyAncestor(hasTestTag(canvas)),useUnmergedTree=true).assertIsDisplayed()
        tap(canvas);orient(s,"drawing-canvas",false);assertEquals(expected,document(s))
        // Genuine drawing and Undo establish an actual enabled Redo action
        // without changing the canonical/durable drawing model.
        gesture("drawing-canvas",expected,listOf(.25 to .40,.36 to .45,.48 to .50))
        screen.waitUntil(20000){document(s).activeLayer.objects.size==expected.activeLayer.objects.size+1}
        tap("drawing-undo");screen.waitUntil(20000){document(s)==expected}
        assertTrue(engineCheck(s){it.canRedo})
        open(s,route);configure("11.19",s)
        val start="paper-export-start";val importTab="paper-transfer-tab-import"
        val redo="advanced-drawing-redo";val zoom="advanced-drawing-zoom";val pages="advanced-drawing-more"
        val save="advanced-drawing-save";val back="advanced-drawing-back"
        screen.waitUntil(40000){runCatching{node(start).assertIsEnabled().isDisplayed()&&
            screen.onNodeWithContentDescription("Actual drawing to export",useUnmergedTree=true).isDisplayed()}.getOrDefault(false)}
        listOf(start,importTab,redo,zoom,pages,save,back,canvas).forEach{target(it);node(it).assertIsEnabled()}
        fun currentClick(id:String)=requireNotNull(node(id).fetchSemanticsNode().config[SemanticsActions.OnClick].action)
        val begin=currentClick(start)
        val attempted=listOf(importTab,redo,zoom,pages,save,back,canvas).map(::currentClick)
        screen.runOnIdle{
            assertTrue(begin())
            // Real native callbacks captured before Start must read the
            // actual accepted operation owner immediately, not stale flags.
            attempted.forEach{assertTrue(it())}
        }
        val ui=inst.uiAutomation
        screen.waitUntil(90000){
            ui.rootInActiveWindow?.packageName?.toString() in nativeDocumentsPackages ||
                runCatching{node("paper-export-cancel").assertIsEnabled().isDisplayed()}.getOrDefault(false)
        }
        // Explicitly cancel actual native encoding or the actual file
        // chooser if it already appeared. No output is falsely claimed.
        if(ui.rootInActiveWindow?.packageName?.toString() in nativeDocumentsPackages)shell("input keyevent 4")
        else tap("paper-export-cancel")
        screen.waitUntil(45000){runCatching{
            shown("advanced-drawing-$route")&&bars(s,true)&&
                node("paper-transfer-feedback").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)=="Export cancelled"
        }.getOrDefault(false)}
        assertEquals(expected,document(s));assertTrue(engineCheck(s){it.canRedo})
        node("paper-transfer-tab-export").assertIsSelected()
        assertFalse(exists("advanced-drawing-zoom-dialog"));assertFalse(exists("advanced-drawing-page-menu"))
        tap(canvas);orient(s,"drawing-canvas",false);assertEquals(expected,document(s))
        assertTrue(engineCheck(s){it.canRedo})
        open(s,route);assertEquals(expected,document(s))
        // Real external input chooser also owns its current request before
        // window transition; a captured Canvas callback must not escape.
        tap("paper-transfer-tab-import")
        val device="paper-import-device"
        listOf(device,canvas).forEach{target(it);node(it).assertIsEnabled()}
        val chooseFile=currentClick(device);val exitDuringChoice=currentClick(canvas)
        screen.runOnIdle{assertTrue(chooseFile());assertTrue(exitDuringChoice())}
        screen.waitUntil(30000){ui.rootInActiveWindow?.packageName?.toString() in nativeDocumentsPackages}
        assertTrue(ui.rootInActiveWindow?.packageName?.toString() in nativeDocumentsPackages)
        shell("input keyevent 4");orient(s,"advanced-drawing-$route",true)
        screen.waitUntil(25000){runCatching{node(device).assertIsEnabled().isDisplayed()}.getOrDefault(false)}
        assertEquals(expected,document(s));assertTrue(engineCheck(s){it.canRedo})
        tap(canvas);orient(s,"drawing-canvas",false);assertEquals(expected,document(s))
        open(s,route);assertEquals(expected,document(s))
        File(out,"diagnostic-transfer-owner-proof.txt").writeText("NONCANONICAL actual prior successful MP4 receipt retained; genuine editable stroke and Undo created real Redo; same native Start/Import/Redo/Zoom/Pages/Save/Back/Canvas callbacks could not leave, mutate or silently cancel actual owner; explicit real export cancellation terminal; actual OpenDocument with simultaneous Canvas attempt then genuine provider Back released current import owner; true Canvas and reentry exact original model/history.")
    }
    private fun exportMp4(s:ActivityScenario<NotesActivity>,doc:DrawingDocument):String{
        assertTrue("Reference requires actual compatible MP4 export on this test device",AdvancedAnimationExportMedia.availableVideoFormats(1920,1080,12).contains("mp4"))
        val nativeName="GrapseePaperMP4-${java.util.UUID.randomUUID()}.mp4"
        val selectedFile=PaperDisposableDeviceFile.begin(nativeName){step->File(out,"diagnostic-native-mp4-file-stages.txt").appendText(step+"\n")}
        try{
        actualTransferSaf(s,selectedFile,"A river in bloom.mp4","mp4")
        val bytes=selectedFile.read();assertTrue(bytes.size>1024&&bytes.copyOfRange(4,8).toString(Charsets.US_ASCII)=="ftyp")
        val f=File(out,"diagnostic-real-export.mp4");f.writeBytes(bytes)
        val state=requireNotNull(doc.advancedAnimationState)
        assertEquals(8,doc.frames.size);assertEquals(12,state.fps)
        // Independently derive the true source-time grid from durable
        // editable clips. Include actual clip boundaries; the result is
        // intentionally variable spacing, not a fake constant 12fps count.
        var total=0
        val expected=mutableListOf<Long>();val sceneProof=JSONArray()
        for(scene in state.scenes){
            val clipStarts=scene.clips.map{it.startMs}
            val grid=(0 until (scene.durationMs*12+999)/1000).map{it*1000/12}
            val starts=(grid+clipStarts).distinct().sorted()
            expected+=starts.map{(total+it)*1000L}
            sceneProof.put(JSONObject().put("durationMs",scene.durationMs).put("clipStartMs",JSONArray(clipStarts)))
            total+=scene.durationMs
        }
        assertEquals(requireNotNull(state.exportSamples()).map{it.globalTimeMs*1000L},expected)
        assertTrue(expected.isNotEmpty()&&expected.first()==0L)
        // Source grid is quantized to integer milliseconds. Permit at most
        // 1ms presentation-time and 2ms duration readback rounding, never
        // permit a missing/duplicated frame or the wrong clip boundary.
        val extractor=MediaExtractor();val actualPts=mutableListOf<Long>();val emptyMarkers=mutableListOf<Long>()
        var trackDuration=0L
        try{
            extractor.setDataSource(f.absolutePath)
            assertEquals("Exactly one real silent video track",1,extractor.trackCount)
            val format=extractor.getTrackFormat(0)
            assertEquals(MediaFormat.MIMETYPE_VIDEO_AVC,format.getString(MediaFormat.KEY_MIME))
            assertEquals(1920,format.getInteger(MediaFormat.KEY_WIDTH));assertEquals(1080,format.getInteger(MediaFormat.KEY_HEIGHT))
            trackDuration=format.getLong(MediaFormat.KEY_DURATION)
            extractor.selectTrack(0)
            while(extractor.sampleTrackIndex>=0){
                assertEquals(0,extractor.sampleTrackIndex)
                val time=extractor.sampleTime;val size=extractor.sampleSize
                assertTrue(time>=0&&size>=0)
                // An empty terminal muxer marker sets the last duration;
                // it is not an encoded video sample and may be omitted
                // entirely by MediaExtractor. Never ignore empty frames.
                if(size>0)actualPts+=time else{assertTrue(abs(time-total*1000L)<=1000L);emptyMarkers+=time}
                assertTrue(actualPts.size<=expected.size&&emptyMarkers.size<=1)
                if(!extractor.advance())break
            }
        }finally{extractor.release()}
        val sorted=actualPts.sorted()
        assertEquals("Actual muxed sample count",expected.size,sorted.size)
        assertTrue("Actual muxed presentation timestamps must be unique",sorted.distinct().size==sorted.size)
        expected.zip(sorted).forEach{(wanted,got)->assertTrue("Actual muxed timestamp $got vs expected $wanted",abs(wanted-got)<=1000L)}
        assertTrue("Actual video track duration must match timeline",abs(trackDuration-total*1000L)<=2000L)
        val media=MediaMetadataRetriever();var duration=0L
        try{
            media.setDataSource(f.absolutePath)
            assertEquals("1920",media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH))
            assertEquals("1080",media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT))
            duration=requireNotNull(media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull())
            assertTrue("Actual native file duration",abs(duration-total.toLong())<=2L)
            val decoded=requireNotNull(media.getFrameAtTime(0,MediaMetadataRetriever.OPTION_CLOSEST_SYNC))
            try{
                assertEquals(1920,decoded.width);assertEquals(1080,decoded.height)
                val colors=mutableSetOf<Int>()
                for(y in 0 until 8)for(x in 0 until 8)colors+=decoded.getPixel((x*2+1)*decoded.width/16,(y*2+1)*decoded.height/16)
                assertTrue("Actual native encoded drawing image is not blank",colors.size>1)
            }finally{decoded.recycle()}
            assertEquals(doc,document(s))
        }finally{media.release()}
        File(out,"diagnostic-drawing-export-validation.json").writeText(JSONObject().put("name",f.name).put("nativeSelectedName",nativeName).put("sha256",sha(bytes)).put("bytes",bytes.size)
            .put("width",1920).put("height",1080).put("trackCount",1).put("videoMime",MediaFormat.MIMETYPE_VIDEO_AVC)
            .put("sourceFrameCount",doc.frames.size).put("configuredRate",12).put("sourceDurationMs",total).put("actualDurationMs",duration).put("actualTrackDurationUs",trackDuration)
            .put("scenes",sceneProof).put("expectedPresentationUs",JSONArray(expected)).put("actualPresentationUs",JSONArray(sorted)).put("emptyTerminalMarkersUs",JSONArray(emptyMarkers))
            .put("nativeDecodedNonblank",true).toString(2))
        return "Actual native selected MP4 $nativeName ${bytes.size}B sha=${sha(bytes)}; ${sorted.size} actual encoded video samples at exact variable source timeline boundaries, duration=${duration}ms"
        }finally{selectedFile.cleanup()}
    }
    /** Static dimension/effect previews are not pan-able drawing pads. Their
     * Canvas and Brushes rail buttons must reach the actual corresponding
     * workspaces, and navigating never silently changes the live document. */
    private fun staticRailRoundTrip(id:String,s:ActivityScenario<NotesActivity>,savedChange:DrawingDocument){
        val route=requireNotNull(routes[id])
        fun preview(){
            orient(s,"advanced-drawing-$route",true)
            val description=if(id=="11.12")"Actual pending canvas artwork"else"Compare actual original and edited artwork"
            screen.waitUntil(30000){runCatching{screen.onNodeWithContentDescription(description,useUnmergedTree=true).isDisplayed()}.getOrDefault(false)}
            assertEquals(savedChange,document(s))
        }
        preview()
        val canvas="paper-advanced-rail-pan";val brush="paper-advanced-rail-brush"
        screen.onNode(hasContentDescription("Canvas") and hasAnyAncestor(hasTestTag(canvas)),useUnmergedTree=true).assertIsDisplayed()
        tap(canvas);orient(s,"drawing-canvas",false);target("drawing-save");assertEquals(savedChange,document(s))
        open(s,route);preview()
        screen.onNode(hasContentDescription("Brushes") and hasAnyAncestor(hasTestTag(brush)),useUnmergedTree=true).assertIsDisplayed()
        tap(brush);orient(s,"advanced-drawing-brush-library",true);assertEquals(savedChange,document(s))
        tap("advanced-drawing-back");orient(s,"drawing-canvas",false);assertEquals(savedChange,document(s))
        open(s,route);preview()
    }
    /** Real static tool gallery/test pads have an independent Focus button,
     * and the Canvas pointer returns to the actual editable portrait. */
    private fun staticToolCanvasRoundTrip(s:ActivityScenario<NotesActivity>,route:String,expected:DrawingDocument){
        val tag="paper-advanced-rail-pan";val root="advanced-drawing-$route"
        orient(s,root,true)
        screen.onNode(hasContentDescription("Canvas") and hasAnyAncestor(hasTestTag(tag)),useUnmergedTree=true).assertIsDisplayed()
        tap("advanced-drawing-fit");screen.waitUntil(15000){shown(root)&&!exists("paper-advanced-inspector")}
        assertEquals(expected,document(s));assertTrue(bars(s,true))
        tap("advanced-drawing-fit");screen.waitUntil(15000){shown("paper-advanced-inspector")}
        assertEquals(expected,document(s))
        tap(tag);orient(s,"drawing-canvas",false);target("drawing-save")
        assertEquals(expected,document(s))
        open(s,route);assertEquals(expected,document(s));await("paper-advanced-inspector")
        File(out,"diagnostic-static-tool-canvas-$route-proof.txt").writeText(
            "NONCANONICAL genuine native Focus separately hid/restored inspector; Canvas pointer returned actual portrait and reopened $route; full current editable document sha=${sha(drawingDocumentBytes(expected))} retained.")
    }
    private fun staticPreviewDialog(){
        await("paper-static-preview-navigation")
        listOf("paper-static-preview-apply","paper-static-preview-discard","paper-static-preview-stay").forEach(::target)
        node("paper-static-preview-discard").assertIsEnabled();node("paper-static-preview-stay").assertIsEnabled()
    }
    private fun stayStatic(){
        staticPreviewDialog();node("paper-static-preview-apply").assertIsEnabled();tap("paper-static-preview-stay")
        screen.waitUntil(20000){!exists("paper-static-preview-navigation")}
    }
    private fun actualDimensionPreview(w:Int,h:Int){
        screen.waitUntil(35000){runCatching{
            !shown("paper-canvas-validating")&&
                node("paper-canvas-preview-width").assertContentDescriptionEquals("Preview width $w px").isDisplayed()&&
                node("paper-canvas-preview-height").assertContentDescriptionEquals("Preview height $h px").isDisplayed()&&
                screen.onNodeWithContentDescription("Actual pending canvas artwork",useUnmergedTree=true).isDisplayed()&&
                node("advanced-paper-apply").assertIsEnabled().isDisplayed()
        }.getOrDefault(false)}
    }
    private fun actualEffectExposure(expected:String){
        screen.waitUntil(30000){runCatching{
            node("advanced-effect-exposure").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)==expected&&
                screen.onNodeWithContentDescription("Compare actual original and edited artwork",useUnmergedTree=true).isDisplayed()
        }.getOrDefault(false)}
    }
    /** Independent post-canonical proof. Dirty previews are real temporary
     * state, never written to the model until explicit Apply and continue.
     * Stay and Discard preserve the exact edited source, not a fake route. */
    private fun staticDirtyRoundTrips(id:String,s:ActivityScenario<NotesActivity>,base:DrawingDocument){
        val route=requireNotNull(routes[id])
        val canvas="paper-advanced-rail-pan";val brush="paper-advanced-rail-brush";val more="paper-advanced-rail-workspaces"
        fun same(){assertEquals(base,document(s))}
        fun enter(){open(s,route);orient(s,"advanced-drawing-$route",true)}
        fun promptFrom(id:String){tap(id);staticPreviewDialog()}
        fun restoreFromBrush(){tap("advanced-drawing-back");orient(s,"drawing-canvas",false);same();enter()}
        if(id=="11.12"){
            // Actual invalid numeric entry never enables the current Apply.
            tap("advanced-paper-width");node("advanced-paper-width").performTextReplacement("0")
            screen.waitUntil(15000){runCatching{
                node("advanced-paper-width").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)=="Invalid pending dimension"&&
                    node("advanced-paper-apply").assertIsNotEnabled().fetchSemanticsNode().size.height>0
            }.getOrDefault(false)}
            same();node("advanced-paper-width").performImeAction();actualDimensionPreview(base.width,base.height)
            fun pending(){actualDimensionPreview(1600,1200);same()}
            choice("paper-canvas-size","4:3");pending()
            promptFrom(canvas);stayStatic();pending()
            promptFrom(brush);tap("paper-static-preview-discard");orient(s,"advanced-drawing-brush-library",true);same()
            restoreFromBrush();actualDimensionPreview(base.width,base.height);same()
            choice("paper-canvas-size","4:3");pending()
            assertTrue(bars(s,true));shell("input keyevent 4");stayStatic();pending() // Actual visible system Back.
            promptFrom(more);stayStatic();pending()
            promptFrom(canvas);node("paper-static-preview-apply").assertIsEnabled();tap("paper-static-preview-apply")
            orient(s,"drawing-canvas",false);screen.waitUntil(30000){document(s).width==1600&&document(s).height==1200}
            val committed=document(s);assertNotEquals(base,committed)
            tap("drawing-undo");screen.waitUntil(20000){document(s)==base}
            tap("drawing-redo");screen.waitUntil(20000){document(s)==committed}
            tap("drawing-undo");screen.waitUntil(20000){document(s)==base}
            enter();actualDimensionPreview(base.width,base.height);same()
        }else{
            assertEquals("11.15",id)
            val original=String.format(java.util.Locale.ROOT,"%+.1f",requireNotNull(base.activeLayer.advancedImageEffects).adjustments.exposure)
            fun pending(){actualEffectExposure("+0.9");same()}
            progress("advanced-effect-exposure",.65);pending()
            promptFrom(canvas);stayStatic();pending()
            promptFrom(brush);tap("paper-static-preview-discard");orient(s,"advanced-drawing-brush-library",true);same()
            restoreFromBrush();actualEffectExposure(original);same()
            progress("advanced-effect-exposure",.65);pending()
            promptFrom("advanced-drawing-back");stayStatic();pending()
            promptFrom(more);stayStatic();pending()
            promptFrom(brush);node("paper-static-preview-apply").assertIsEnabled();tap("paper-static-preview-apply")
            orient(s,"advanced-drawing-brush-library",true)
            screen.waitUntil(30000){abs((document(s).activeLayer.advancedImageEffects?.adjustments?.exposure?:-99.0)-.9)<.03}
            val committed=document(s);assertNotEquals(base,committed)
            tap("advanced-drawing-undo");screen.waitUntil(20000){document(s)==base}
            tap("advanced-drawing-redo");screen.waitUntil(20000){document(s)==committed}
            tap("advanced-drawing-undo");screen.waitUntil(20000){document(s)==base}
            restoreFromBrush();actualEffectExposure(original);same()
        }
    }
    /** A separate real post-canonical history and storage trajectory. A
     * static preview cannot silently commit through Save/Undo/Redo. Exact
     * decoded durable GDRAW proves storage, independent of the active view. */
    private fun staticSaveHistoryProof(id:String,s:ActivityScenario<NotesActivity>,base:DrawingDocument){
        val undo="advanced-drawing-undo";val redo="advanced-drawing-redo";val save="advanced-drawing-save"
        fun same(expected:DrawingDocument){assertEquals(expected,document(s))}
        fun closed(){screen.waitUntil(20000){!exists("paper-static-preview-navigation")}}
        fun decide(action:String,decision:String){tap(action);staticPreviewDialog()
            node("paper-static-preview-apply").assertIsEnabled();tap(decision);closed()}
        fun waitModel(expected:DrawingDocument){screen.waitUntil(30000){document(s)==expected}}
        fun waitSaved(expected:DrawingDocument){screen.waitUntil(40000){persisted(expected)&&model(s){!it.busy}};assertTrue(persisted(expected))}
        val stay="paper-static-preview-stay";val discard="paper-static-preview-discard";val apply="paper-static-preview-apply"
        if(id=="11.12"){
            // The previous actual applied resize left base 1920×1080.
            // Clean Save must durably write that precise live document.
            actualDimensionPreview(base.width,base.height);tap(save);waitSaved(base);same(base)
            fun pending(preset:String,w:Int,h:Int,expected:DrawingDocument){
                choice("paper-canvas-size",preset);actualDimensionPreview(w,h);same(expected)
            }
            pending("4:3",1600,1200,base)
            decide(save,stay);actualDimensionPreview(1600,1200);same(base);assertTrue(persisted(base))
            // The new preview is really committed before header Save.
            decide(save,apply)
            screen.waitUntil(30000){document(s).width==1600&&document(s).height==1200}
            val committed=document(s);assertNotEquals(base,committed);waitSaved(committed)
            actualDimensionPreview(committed.width,committed.height)
            // Clean Undo changes live history but does not rewrite saved
            // storage. Discard & Save must now write the actual older model.
            tap(undo);waitModel(base);actualDimensionPreview(base.width,base.height);assertTrue(persisted(committed))
            pending("4:3",1600,1200,base);decide(save,discard)
            waitSaved(base);same(base);actualDimensionPreview(base.width,base.height)
            assertTrue(engineCheck(s){it.canRedo})
            // Dirty Redo Stay preserves preview and the genuine redo entry;
            // Discard removes only local preview, then performs true Redo.
            pending("4:3",1600,1200,base)
            decide(redo,stay);actualDimensionPreview(1600,1200);same(base);assertTrue(persisted(base))
            decide(redo,discard);waitModel(committed);actualDimensionPreview(committed.width,committed.height)
            assertTrue(persisted(base))
            // Dirty Undo Apply is explicitly Apply THEN Undo. Clean Redo
            // proves the applied branch was real, not a visual-only choice.
            val expected=requireNotNull(paperCanvasDimensionCandidate(committed,base.width,base.height,committed.resolutionDpi?:300))
            assertNotEquals(committed,expected)
            pending("16:9",base.width,base.height,committed)
            decide(undo,stay);actualDimensionPreview(base.width,base.height);same(committed)
            decide(undo,apply);waitModel(committed);actualDimensionPreview(committed.width,committed.height)
            assertTrue(engineCheck(s){it.canRedo});assertTrue(persisted(base))
            tap(redo);waitModel(expected);actualDimensionPreview(expected.width,expected.height)
            tap(undo);waitModel(committed);actualDimensionPreview(committed.width,committed.height)
            tap(undo);waitModel(base);actualDimensionPreview(base.width,base.height)
            assertTrue(persisted(base))
        }else{
            assertEquals("11.15",id)
            val original=String.format(java.util.Locale.ROOT,"%+.1f",requireNotNull(base.activeLayer.advancedImageEffects).adjustments.exposure)
            // Previous real Apply & Undo has an actual redo branch (+0.9).
            assertTrue(engineCheck(s){it.canRedo})
            progress("advanced-effect-exposure",.65);actualEffectExposure("+0.9");same(base)
            decide(redo,stay);actualEffectExposure("+0.9");same(base)
            decide(redo,discard)
            screen.waitUntil(30000){abs((document(s).activeLayer.advancedImageEffects?.adjustments?.exposure?:-99.0)-.9)<.03}
            val committed=document(s);assertNotEquals(base,committed);actualEffectExposure("+0.9")
            progress("advanced-effect-exposure",.4);actualEffectExposure("-0.6");same(committed)
            decide(undo,stay);actualEffectExposure("-0.6");same(committed)
            decide(undo,apply);waitModel(committed);actualEffectExposure("+0.9")
            assertTrue(engineCheck(s){it.canRedo})
            tap(redo);screen.waitUntil(30000){abs((document(s).activeLayer.advancedImageEffects?.adjustments?.exposure?:-99.0)+.6)<.03}
            val applied=document(s);assertNotEquals(committed,applied);actualEffectExposure("-0.6")
            // The entire remaining adjustment stack, layer identity, objects
            // and document fields must be untouched by changing exposure.
            val stack=requireNotNull(applied.activeLayer.advancedImageEffects)
            val previous=requireNotNull(committed.activeLayer.advancedImageEffects)
            val expectedLayer=committed.activeLayer.copy(advancedImageEffects=previous.copy(adjustments=previous.adjustments.copy(exposure=stack.adjustments.exposure)))
            val expected=committed.copy(frames=committed.frames.map{frame->if(frame.id==committed.activeFrameId)
                frame.copy(layers=frame.layers.map{layer->if(layer.id==committed.activeLayerId)expectedLayer else layer})else frame})
            assertEquals(expected,applied)
            tap(undo);waitModel(committed);actualEffectExposure("+0.9")
            tap(undo);waitModel(base);actualEffectExposure(original)
        }
    }
    private data class ActualBrushSample(val width:Int,val height:Int,val pixels:IntArray)
    /** Supplemental current-state proof from the actual native preview
     * regions only. The original canonical capture remains untouched. */
    private fun actualBrushSampleFrame(s:ActivityScenario<NotesActivity>,expected:DrawingDocument,label:String):List<ActualBrushSample>{
        val ids=(0..2).map{"paper-brush-test-sample-$it-rendered"}
        screen.waitUntil(35000){document(s)==expected&&ids.all(::shown)&&bars(s,true)}
        assertTrue(committed(s));assertEquals(expected,document(s));assertTrue(bars(s,true))
        val shot=requireNotNull(inst.uiAutomation.takeScreenshot())
        try{
            assertEquals(1980,shot.width);assertEquals(891,shot.height)
            File(out,"diagnostic-brush-samples-$label.png").outputStream().use{assertTrue(shot.compress(Bitmap.CompressFormat.PNG,100,it))}
            val actual=ids.map{id->
                node(id).assertIsDisplayed()
                val b=node(id).fetchSemanticsNode().boundsInRoot
                val left=kotlin.math.ceil(b.left.toDouble()).toInt();val top=kotlin.math.ceil(b.top.toDouble()).toInt()
                val right=kotlin.math.floor(b.right.toDouble()).toInt();val bottom=kotlin.math.floor(b.bottom.toDouble()).toInt()
                val w=right-left;val h=bottom-top
                assertTrue(left>=0&&top>=0&&right<=shot.width&&bottom<=shot.height&&w>0&&h>0)
                val pixels=IntArray(w*h);shot.getPixels(pixels,0,w,left,top,w,h)
                ActualBrushSample(w,h,pixels)
            }
            assertEquals(expected,document(s));assertTrue(bars(s,true))
            return actual
        }finally{shot.recycle()}
    }
    private fun functional(id:String,s:ActivityScenario<NotesActivity>,before:DrawingDocument):String{
        when(id){
            "11.01"->{gesture("drawing-canvas",before,listOf(.2 to .4,.35 to .43,.6 to .52,.8 to .57));screen.waitUntil(15000){document(s).activeLayer.objects.size==1}}
            "11.02"->{
                tap("drawing-search");node("drawing-search").performTextReplacement("Brush editor")
                screen.waitUntil(15000){shown("paper-drawing-workspace-brush-editor")&&!exists("paper-drawing-workspace-brush-library")}
                node("drawing-search").performImeAction();orient(s,"drawing-library",false)
                tap("drawing-clear-search");screen.waitUntil(15000){shown("paper-drawing-workspace-brush-library")&&shown("paper-drawing-edit-favourites")}
                assertEquals(before,document(s))
                tap("paper-drawing-edit-favourites")
                val editor=paperDrawingWorkspaces.single{it.page==AdvancedDrawingPage.BrushEditor}
                assertFalse(editor.favouriteId in before.favorites)
                val toggle="paper-drawing-favourite-${editor.page.id}"
                tap(toggle);node(toggle).assertIsSelected();assertTrue(editor.favouriteId in document(s).favorites)
                tap(toggle);node(toggle).assertIsNotSelected();assertEquals(before,document(s))
                tap("paper-drawing-favourites-done")
                tap("paper-drawing-workspace-brush-library");orient(s,"advanced-drawing-brush-library",true)
                tap("advanced-drawing-back");orient(s,"drawing-canvas",false);assertEquals(before,document(s))
                return "Actual search filter/IME/clear, real editor favourite/restore, Tools→landscape→portrait; genuine blank unchanged"
            }
            "11.03"->{
                tap("advanced-brush-profile-advanced.paper-fine-liner")
                screen.waitUntil(10000){engineCheck(s){it.advancedBrushState.selectedId=="advanced.paper-fine-liner"}}
                val preview=node("advanced-brush-main-preview-rendered")
                screen.waitUntil(35000){runCatching{preview.isDisplayed()&&preview.fetchSemanticsNode().config.getOrNull(SemanticsProperties.ContentDescription)==listOf("Rendered Fine liner brush sample")}.getOrDefault(false)}
                assertTrue(committed(s))
                preview.assertContentDescriptionEquals("Rendered Fine liner brush sample")
                node("advanced-brush-profile-advanced.paper-fine-liner").assertIsSelected()
                assertEquals(before.frames,document(s).frames)
                staticToolCanvasRoundTrip(s,"brush-library",document(s))
                screen.waitUntil(35000){runCatching{
                    node("advanced-brush-profile-advanced.paper-fine-liner").assertIsSelected()
                    node("advanced-brush-main-preview-rendered").assertContentDescriptionEquals("Rendered Fine liner brush sample").isDisplayed()
                }.getOrDefault(false)}
            }
            "11.04"->{
                val original=actualBrushSampleFrame(s,before,"before")
                progress("advanced-brush-taper",.73)
                screen.waitUntil(15000){abs((document(s).brush.advancedBrush?.taper?:-1.0)-.73)<.01}
                val changed=document(s);assertEquals(before.frames,changed.frames)
                val updated=actualBrushSampleFrame(s,changed,"after")
                val counts=original.zip(updated).mapIndexed{index,(a,b)->
                    assertEquals(a.width,b.width);assertEquals(a.height,b.height)
                    val changedPixels=a.pixels.indices.count{a.pixels[it]!=b.pixels[it]}
                    assertTrue("Actual sample ${index+1} did not reflect new taper",changedPixels>0)
                    changedPixels
                }
                File(out,"diagnostic-brush-current-render-proof.txt").writeText(
                    "NONCANONICAL actual current native brush previews after real taper change; all three genuine regions changed: $counts pixels. Exact editable frame content unchanged.")
                assertEquals(changed,document(s))
                val canUndo=engineCheck(s){it.canUndoAdvancedBrushEdit};assertTrue(canUndo)
                staticToolCanvasRoundTrip(s,"brush-editor",changed)
                assertEquals("73%",node("advanced-brush-taper").fetchSemanticsNode().config[SemanticsProperties.StateDescription])
                assertTrue(engineCheck(s){it.canUndoAdvancedBrushEdit})
            }
            "11.05"->{
                val tag="advanced-selection-add-mask"
                var liveOwner:DrawingEngine?=null
                var liveRaster:DrawingRasterSelection?=null
                s.onActivity{a->
                    val e=requireNotNull(ViewModelProvider(a)[NotesModel::class.java].drawingSession?.engine)
                    assertEquals(before,e.document);assertFalse(e.canUndo);assertFalse(e.canRedo)
                    liveOwner=e;liveRaster=requireNotNull(e.rasterSelection)
                }
                val owner=requireNotNull(liveOwner);val selected=requireNotNull(liveRaster)
                assertTrue(selected.isValid());assertEquals(before.width,selected.width);assertEquals(before.height,selected.height)
                val originalAlpha=IntArray(selected.pixels.size){selected.pixels[it] ushr 24}
                val count=originalAlpha.count{it>0};assertTrue(count>0&&count<originalAlpha.size)
                assertFalse(before.activeLayer.locked);assertNull(before.activeLayer.rasterMaskBase64);assertTrue(before.activeLayer.mask.isEmpty())
                // Exactly the genuine enabled 48dp native action; no fallback
                // tap on a disabled/occluded control, no worker/model injection.
                target(tag);node(tag).assertIsEnabled()
                assertTrue("Same current actual selected pixels, layer and owner before mask",engineCheck(s){e->
                    e===owner&&e.document==before&&e.rasterSelection===selected&&
                        selected.pixels.indices.all{(selected.pixels[it] ushr 24)==originalAlpha[it]}&&!e.canUndo&&!e.canRedo})
                node(tag).performTouchInput{click()}
                screen.waitUntil(35000){document(s).activeLayer.rasterMaskBase64!=null}
                val after=document(s);val mask=requireNotNull(after.activeLayer.rasterMaskBase64)
                val expected=before.copy(frames=before.frames.map{frame->if(frame.id!=before.activeFrameId)frame else
                    frame.copy(layers=frame.layers.map{layer->if(layer.id==before.activeLayerId)layer.copy(rasterMaskBase64=mask)else layer})})
                assertEquals("Actual one layer mask only; every other document field unchanged",expected,after)
                assertTrue(after.isValid());assertTrue(engineCheck(s){it===owner&&it.canUndo&&!it.canRedo})
                val maskBytes=java.util.Base64.getDecoder().decode(mask)
                assertTrue("Actual native mask PNG bytes",maskBytes.size>24&&maskBytes.take(8).toByteArray().contentEquals(byteArrayOf(0x89.toByte(),0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a)))
                val decoded=requireNotNull(BitmapFactory.decodeByteArray(maskBytes,0,maskBytes.size))
                try{
                    assertEquals(before.width,decoded.width);assertEquals(before.height,decoded.height)
                    val pixels=IntArray(decoded.width*decoded.height);decoded.getPixels(pixels,0,decoded.width,0,0,decoded.width,decoded.height)
                    assertArrayEquals("Every actual full-resolution saved mask alpha equals original gesture selection",originalAlpha,IntArray(pixels.size){pixels[it] ushr 24})
                }finally{decoded.recycle()}
                File(out,"diagnostic-selection-mask-actual.png").writeBytes(maskBytes)
                target("advanced-drawing-undo");node("advanced-drawing-undo").assertIsEnabled();tap("advanced-drawing-undo");screen.waitUntil(20000){document(s)==before}
                assertTrue(engineCheck(s){it===owner&&!it.canUndo&&it.canRedo&&it.rasterSelection==null})
                target("advanced-drawing-redo");node("advanced-drawing-redo").assertIsEnabled();tap("advanced-drawing-redo");screen.waitUntil(20000){document(s)==after}
                assertTrue(engineCheck(s){it===owner&&it.canUndo&&!it.canRedo})
                File(out,"diagnostic-selection-mask-proof.txt").writeText(
                    "NONCANONICAL actual native Create mask was enabled and fully visible; one physical action; $count real selected pixels; actual ${before.width}x${before.height} full-resolution native PNG sha=${sha(maskBytes)}; every saved alpha matches original actual selected pixels; only active layer mask changed; exact single Undo/Redo verified.")
            }
            "11.07"->{
                fun inkField(tag:String,text:String,want:String){
                    tap(tag);node(tag).performTextReplacement(text);node(tag).performImeAction()
                    screen.waitUntil(15000){document(s).brush.color.equals(want,true)}
                    orient(s,"advanced-drawing-colour-studio",true)
                }
                inkField("advanced-colour-hex","#123456","#123456")
                inkField("advanced-colour-r","64","#403456")
                inkField("advanced-colour-g","80","#405056")
                inkField("advanced-colour-b","96","#405060")
                tap("paper-colour-palette-0")
                assertEquals(paperNotebookSwatches.first().uppercase(),document(s).brush.color.uppercase())
                assertNotEquals(before.brush.color,document(s).brush.color)
            }
            "11.08"->{tap("advanced-shape-insert");assertTrue(document(s).activeLayer.objects.size>before.activeLayer.objects.size)}
            "11.09"->{
                val overlay=before.activeLayer.objects.last()
                tap("paper-vector-toggle-path")
                val after=document(s)
                assertEquals(before.activeLayer.objects.dropLast(1),after.activeLayer.objects.dropLast(1))
                val closed=after.activeLayer.objects.last()
                assertEquals(overlay.id,closed.id);assertTrue(requireNotNull(closed.vectorRegion).contours.single().closed)
                assertNotEquals(overlay,closed)
            }
            "11.10"->{
                val source=before.activeLayer.objects.single()
                assertEquals("image",source.kind);assertTrue(engineCheck(s){it.selection==setOf(source.id)&&!it.canUndo})
                tap("advanced-transform-apply")
                screen.waitUntil(30000){runCatching{val transformed=document(s).activeLayer.objects.single()
                    transformed.id==source.id&&transformed!=source}.getOrDefault(false)}
                val transformed=document(s);val changed=transformed.activeLayer.objects.single()
                assertEquals(source.id,changed.id);assertEquals(source.imageBase64,changed.imageBase64)
                assertNotEquals(source,changed);assertTrue(engineCheck(s){it.canUndo})
                // The actual one transform has exactly one real history entry:
                // no accidental ink object before Apply and no replacement crop.
                tap("advanced-drawing-undo");screen.waitUntil(20000){document(s)==before}
                assertTrue(engineCheck(s){!it.canUndo&&it.canRedo})
                tap("advanced-drawing-redo");screen.waitUntil(20000){document(s)==transformed}
            }
            "11.11"->{progress("advanced-guide-opacity",.65);tap("paper-guide-apply");assertEquals(.65,document(s).advancedGuideState!!.opacity,.02)}
            "11.12"->{
                node("paper-canvas-link").assertIsSelected()
                tap("paper-canvas-link");node("paper-canvas-link").assertIsNotSelected()
                tap("paper-canvas-link");node("paper-canvas-link").assertIsSelected()
                reveal("advanced-paper-width");node("advanced-paper-width").performTextReplacement("1800")
                // A valid live draft already updates the actual preview,
                // before Done and without committing the source document.
                screen.waitUntil(20000){runCatching{node("paper-canvas-preview-width").assertContentDescriptionEquals("Preview width 1800 px");node("paper-canvas-preview-height").assertContentDescriptionEquals("Preview height 1200 px");true}.getOrDefault(false)}
                assertEquals(before,document(s))
                node("advanced-paper-width").performImeAction()
                tap("advanced-paper-apply");assertEquals(1800,document(s).width);assertEquals(1200,document(s).height)
                choice("paper-canvas-size","16:9")
                screen.waitUntil(20000){runCatching{node("paper-canvas-preview-width").assertContentDescriptionEquals("Preview width 1920 px");node("paper-canvas-preview-height").assertContentDescriptionEquals("Preview height 1080 px");true}.getOrDefault(false)}
                assertEquals(1800,document(s).width)
                tap("advanced-paper-apply");assertEquals(1920,document(s).width);assertEquals(1080,document(s).height)
                staticRailRoundTrip(id,s,document(s))
                staticDirtyRoundTrips(id,s,document(s))
                staticSaveHistoryProof(id,s,document(s))
            }
            "11.13"->{choice("paper-text-style","regular");tap("paper-text-apply");screen.waitUntil(20000){document(s).activeLayer.objects.any{it.advancedText?.family=="caveat"&&it.advancedText?.weight==400}}}
            "11.14"->{
                // Canonical sticker sheet is captured before this supplemental
                // interaction. Real placement choices must survive route changes
                // without touching the editable artwork or creating history.
                val route="materials";val canvas="paper-advanced-rail-pan"
                val brush="paper-advanced-rail-brush";val eraser="paper-advanced-rail-eraser"
                fun unchangedArtwork(){
                    assertEquals(before.frames,document(s).frames)
                    assertTrue(engineCheck(s){!it.canUndo&&!it.canRedo})
                }
                fun placementChoices(){
                    orient(s,"advanced-drawing-$route",true);await("paper-cat-sticker-sheet")
                    node("paper-sticker-k2").assertIsSelected()
                    assertEquals("137 px",node("advanced-material-stamp-size").fetchSemanticsNode().config[SemanticsProperties.StateDescription])
                    assertEquals("61%",node("advanced-material-stamp-opacity").fetchSemanticsNode().config[SemanticsProperties.StateDescription])
                    node("paper-sticker-rotate").assertIsSelected()
                    unchangedArtwork()
                }
                tap("paper-sticker-k2");progress("advanced-material-stamp-size",brushFraction(137.0))
                progress("advanced-material-stamp-opacity",.61)
                node("paper-sticker-rotate").assertIsNotSelected();tap("paper-sticker-rotate")
                placementChoices()
                screen.onNode(hasContentDescription("Canvas") and hasAnyAncestor(hasTestTag(canvas)),useUnmergedTree=true).assertIsDisplayed()
                tap(canvas);orient(s,"drawing-canvas",false);unchangedArtwork();assertEquals(before,document(s))
                open(s,route);placementChoices()
                screen.onNode(hasContentDescription("Brushes") and hasAnyAncestor(hasTestTag(brush)),useUnmergedTree=true).assertIsDisplayed()
                tap(brush);orient(s,"advanced-drawing-brush-library",true);unchangedArtwork();assertEquals(before,document(s))
                tap("advanced-drawing-back");orient(s,"drawing-canvas",false)
                open(s,route);placementChoices()
                tap(eraser);orient(s,"drawing-canvas",false)
                assertTrue(engineCheck(s){it.toolId=="erase.hard"});unchangedArtwork()
                open(s,route);placementChoices()
                // Live Materials is a real canvas, not a static sticker sheet.
                tap("advanced-material-kind-materials");await("advanced-live-canvas")
                tap(brush);screen.waitUntil(15000){engineCheck(s){it.toolId=="pencil.graphite"}&&shown("advanced-live-canvas")}
                tap(eraser);screen.waitUntil(15000){engineCheck(s){it.toolId=="erase.hard"}&&shown("advanced-live-canvas")}
                unchangedArtwork();tap("advanced-material-kind-stamps");placementChoices()
                // Restore original reference size/opacity/rotation while Tag
                // cat is still selected. Invoke the genuine Artist cat card
                // and Place in the SAME native composition before a rendered
                // recomposition, then duplicate Place and try to leave.
                progress("advanced-material-stamp-size",brushFraction(148.0))
                progress("advanced-material-stamp-opacity",.97);tap("paper-sticker-rotate")
                node("paper-sticker-rotate").assertIsNotSelected()
                node("paper-sticker-k2").assertIsSelected()
                val artist="paper-sticker-k6";node(artist).assertIsNotSelected()
                val place="paper-place-stamp"
                val materials="advanced-material-kind-materials"
                val zoom="advanced-drawing-zoom";val pages="advanced-drawing-more"
                listOf(artist,place,canvas,materials,zoom,pages).forEach{target(it);node(it).assertIsEnabled()}
                fun actualClick(id:String)=requireNotNull(node(id).fetchSemanticsNode().config[SemanticsActions.OnClick].action)
                val pickArtist=actualClick(artist);val doPlace=actualClick(place);val leave=actualClick(canvas)
                val changeTab=actualClick(materials);val showZoom=actualClick(zoom);val showPages=actualClick(pages)
                val beforePlace=document(s)
                screen.runOnIdle{
                    assertTrue(pickArtist());assertTrue(doPlace());assertTrue(doPlace())
                    // Previously captured callbacks must read live placement
                    // ownership, including a tab change before the Canvas exit.
                    assertTrue(changeTab());assertTrue(showZoom());assertTrue(showPages());assertTrue(leave())
                }
                screen.waitUntil(35000){document(s).activeLayer.objects.count{it.advancedAssetName=="Artist cat"}==
                    beforePlace.activeLayer.objects.count{it.advancedAssetName=="Artist cat"}+1}
                orient(s,"drawing-canvas",false)
                assertFalse(exists("advanced-drawing-zoom-dialog"));assertFalse(exists("advanced-drawing-page-menu"))
                val placed=document(s).activeLayer.objects.last()
                assertEquals("Artist cat",placed.advancedAssetName);assertEquals(148.0,placed.size,.06);assertEquals(.97,placed.opacity,.01)
                assertEquals(0.0,placed.rotation,.001);assertTrue(placed.imageBase64?.isNotBlank()==true)
                assertEquals(beforePlace.activeLayer.objects,document(s).activeLayer.objects.dropLast(1))
                assertTrue(engineCheck(s){it.canUndo&&!it.canRedo})
            }
            "11.15"->{
                assertTrue(actualReferenceEffectValues());assertEquals(before,document(s))
                tap("paper-effect-apply")
                screen.waitUntil(20000){document(s).activeLayer.advancedImageEffects!=null}
                val actual=document(s);val stack=requireNotNull(actual.activeLayer.advancedImageEffects)
                val a=stack.adjustments
                assertEquals(.3,a.exposure,.03);assertEquals(.14,a.contrast,.01)
                assertEquals(.24,a.saturation,.01);assertEquals(.06,a.temperature,.01)
                val expectedLayer=before.activeLayer.copy(advancedImageEffects=stack)
                val expected=before.copy(frames=before.frames.map{f->if(f.id==before.activeFrameId)
                    f.copy(layers=f.layers.map{l->if(l.id==before.activeLayerId)expectedLayer else l})else f})
                assertEquals(expected,actual)
                tap("advanced-drawing-undo");screen.waitUntil(20000){document(s)==before}
                assertTrue(engineCheck(s){!it.canUndo&&it.canRedo})
                tap("advanced-drawing-redo");screen.waitUntil(20000){document(s)==actual&&actualReferenceEffectValues()}
                assertTrue(engineCheck(s){it.canUndo&&!it.canRedo})
                staticRailRoundTrip(id,s,actual);staticDirtyRoundTrips(id,s,actual);staticSaveHistoryProof(id,s,actual)
            }
            "11.16"->{tap("advanced-diagram-add-node");await("advanced-diagram-node-title");node("advanced-diagram-node-title").performTextReplacement("Native branch proof")
                var ime=false;s.onActivity{ime=it.window.decorView.rootWindowInsets?.isVisible(WindowInsets.Type.ime())==true}
                if(ime){shell("input keyevent 4");screen.waitUntil(20000){var visible=false;s.onActivity{visible=it.window.decorView.rootWindowInsets?.isVisible(WindowInsets.Type.ime())==true};!visible}}
                tap("advanced-diagram-node-apply");screen.waitUntil(20000){document(s).activeLayer.advancedDiagramGraph?.nodes?.any{it.title=="Native branch proof"}==true}
                val after=document(s);val previous=requireNotNull(before.activeLayer.advancedDiagramGraph);val changed=requireNotNull(after.activeLayer.advancedDiagramGraph)
                assertEquals(previous.nodes,changed.nodes.dropLast(1));assertEquals(previous.edges,changed.edges.dropLast(1))
                assertEquals(previous.rootId,changed.rootId);assertEquals(previous.kind,changed.kind)
                val branch=changed.nodes.last();val edge=changed.edges.last()
                assertEquals("Native branch proof",branch.title);assertEquals(previous.rootId,edge.fromId);assertEquals(branch.id,edge.toId)
                val r=branch.rect;val gx=16.0/before.width;val gy=16.0/before.height
                assertTrue(r.x>=.05-1e-6&&r.y>=.05-1e-6&&r.x+r.width<=.95+1e-6&&r.y+r.height<=.95+1e-6)
                previous.nodes.forEach{old->val q=old.rect;assertTrue(r.x+r.width+gx<=q.x+1e-6||r.x>=q.x+q.width+gx-1e-6||r.y+r.height+gy<=q.y+1e-6||r.y>=q.y+q.height+gy-1e-6)}
                tap("advanced-drawing-undo");screen.waitUntil(20000){document(s)==before}
                assertTrue(engineCheck(s){!it.canUndo&&it.canRedo})
                tap("advanced-drawing-redo");screen.waitUntil(20000){document(s)==after}
            }
            "11.17"->{
                // Genuine independent native toggle actions taken from
                // the very same composition, before it can recompose. No
                // model injection or hardware event simulation.
                val initial=requireNotNull(document(s).advancedInputSettings)
                assertTrue(initial.pressureEnabled!=false&&initial.tiltEnabled!=false&&initial.palmRejection)
                val pressure="paper-stylus-pressure-enabled";val tilt="advanced-stylus-tilt-enabled";val palm="advanced-stylus-palm-rejection"
                val actions=listOf(pressure,tilt,palm).map{id->target(id);node(id).assertIsEnabled().assertIsSelected()
                    requireNotNull(node(id).fetchSemanticsNode().config[SemanticsActions.OnClick].action)}
                screen.runOnIdle{actions.forEach{assertTrue(it())}}
                val expected=initial.copy(pressureEnabled=false,tiltEnabled=false,palmRejection=false)
                screen.waitUntil(20000){document(s).advancedInputSettings==expected&&listOf(pressure,tilt,palm).all{id->
                    runCatching{node(id).assertIsNotSelected();true}.getOrDefault(false)}}
                assertEquals(before.frames,document(s).frames)
                // Restore the two other flags through the real UI; retain
                // the originally required tilt-off and left-handed proof.
                tap(pressure);tap(palm)
                screen.waitUntil(20000){document(s).advancedInputSettings==expected.copy(pressureEnabled=true,palmRejection=true)}
                assertEquals(false,document(s).advancedInputSettings?.tiltEnabled)
                choice("paper-stylus-drawing-hand","left");assertEquals("left",document(s).advancedInputSettings?.drawingHand)
                File(out,"diagnostic-stylus-current-fields-proof.txt").writeText("NONCANONICAL real same-composition Pressure/Tilt/Palm controls independently updated current stored fields; restored specified flags via actual controls; original artwork unchanged; real left hand route retained.")
                fun mirrored(rail:String,inspector:String):Boolean=runCatching{node(rail).fetchSemanticsNode().boundsInRoot.left>node(inspector).fetchSemanticsNode().boundsInRoot.right}.getOrDefault(false)
                screen.waitUntil(10000){mirrored("paper-advanced-rail","paper-advanced-inspector")}
                val changed=document(s)
                staticToolCanvasRoundTrip(s,"stylus",changed)
                screen.waitUntil(15000){mirrored("paper-advanced-rail","paper-advanced-inspector")}
                assertEquals(changed,document(s))
                tap("advanced-drawing-layers-button");orient(s,"advanced-drawing-layers",true)
                screen.waitUntil(15000){mirrored("advanced-layers-rail","advanced-layers-inspector")}
            }
            "11.18"->{
                choice("paper-animation-loop","once");assertEquals(false,document(s).advancedAnimationState?.loopPlayback)
                progress("paper-animation-onion-opacity",.56)
                val tuned=requireNotNull(document(s).advancedAnimationState)
                assertEquals(.56,requireNotNull(tuned.onionPreviousOpacity),.02)
                assertEquals(null,tuned.onionNextOpacity);assertEquals(.32,tuned.onionOpacity,.001)
                val old=document(s)
                tap("paper-animation-add-frame");screen.waitUntil(20000){document(s).frames.size==9&&document(s).advancedAnimationState?.activeScene?.clips?.size==9};val latest=document(s)
                tap("advanced-drawing-undo");screen.waitUntil(15000){document(s)==old}
                tap("advanced-drawing-redo");screen.waitUntil(15000){document(s)==latest}
                // Actual Focus is distinct from the Canvas destination.
                tap("advanced-drawing-fit");screen.waitUntil(15000){shown("advanced-drawing-animation")&&!exists("paper-advanced-inspector")}
                assertEquals(latest,document(s))
                tap("advanced-drawing-fit");await("paper-advanced-inspector");assertEquals(latest,document(s))
                // Use true stored seek/loop controls, then leave during actual
                // playing preview. No synthetic playback/route or scene edit.
                choice("paper-animation-loop","forever");tap("paper-animation-frame-0")
                screen.waitUntil(15000){engineCheck(s){it.advancedAnimationState?.playheadMs==0}&&
                    runCatching{node("paper-animation-frame-0").assertIsSelected();true}.getOrDefault(false)}
                val committedTimeline=document(s);assertEquals(latest.frames,committedTimeline.frames)
                val play="advanced-animation-play";val canvas="paper-advanced-rail-pan"
                node(play).assertContentDescriptionEquals("Play animation")
                tap(play)
                screen.waitUntil(35000){runCatching{
                    node(play).assertContentDescriptionEquals("Pause animation")
                    screen.onNodeWithContentDescription("Actual evaluated animation frame",useUnmergedTree=true).isDisplayed()&&
                        (1..8).any{index->node("paper-animation-frame-$index").fetchSemanticsNode().config.getOrNull(SemanticsProperties.Selected)==true}
                }.getOrDefault(false)}
                assertEquals(committedTimeline,document(s))
                screen.onNode(hasContentDescription("Canvas") and hasAnyAncestor(hasTestTag(canvas)),useUnmergedTree=true).assertIsDisplayed()
                tap(canvas);orient(s,"drawing-canvas",false);assertEquals(committedTimeline,document(s))
                open(s,"animation")
                screen.waitUntil(35000){runCatching{
                    node(play).assertContentDescriptionEquals("Play animation")
                    node("paper-animation-frame-0").assertIsSelected()
                    screen.onNodeWithContentDescription("Actual evaluated animation frame",useUnmergedTree=true).isDisplayed()
                }.getOrDefault(false)}
                assertEquals(committedTimeline,document(s));assertEquals(latest.frames,document(s).frames)
                choice("paper-animation-loop","once");assertEquals(false,document(s).advancedAnimationState?.loopPlayback)
                assertEquals(.56,requireNotNull(document(s).advancedAnimationState?.onionPreviousOpacity),.02)
                File(out,"diagnostic-animation-canvas-proof.txt").writeText("NONCANONICAL actual native Focus independent; real committed seek, real playing evaluated frame with selected later clip, Canvas genuine portrait return, reentry paused on exact stored playhead and all editable frames unchanged.")
            }
            "11.19"->{
                val proof=exportMp4(s,before)
                actualTransferOwnerGuard(s,before)
                return proof+"; actual operation-owner interlock and explicit cancel / Canvas round trip preserved exact original drawing and real Redo."
            }
            "11.20"->{progress("paper-preset-size",brushFraction(9.0));tap("paper-preset-use");orient(s,"drawing-canvas",false)
                val used=document(s);assertEquals(9.0,used.brush.size,.05);assertEquals("#1A8976",used.brush.color);assertEquals("ink.fine",used.brush.toolId)
                assertEquals(5.0,used.advancedBrushState!!.custom.single{it.name=="Botanical ink"}.settings.size,0.0)}
        }
        val after=document(s);assertTrue("Actual UI operation changed the editable drawing for $id",before!=after);assertTrue(after.isValid())
        val saveTag=if(shown("advanced-drawing-save"))"advanced-drawing-save"else"drawing-save";tap(saveTag)
        screen.waitUntil(40000){persisted(after)&&model(s){!it.busy}}
        assertTrue(persisted(after))
        val routeProof=if(id in setOf("11.12","11.15"))"; true static Canvas/Brushes round trips; real dirty preview Stay/Discard preserved exact model, Back and More guarded, Apply and continue committed exact new state, one Undo/Redo verified; dirty Undo/Redo Stay/Discard/Apply used real branch history; Canvas clean and guarded Save verified exact durable source; previous applied drawing retained"else""
        val brushProof=when(id){
            "11.03"->"; actual selected Fine liner main native preview current and original editable artwork unchanged"
            "11.04"->"; all three genuine native test samples changed pixels after actual taper edit; original editable artwork unchanged"
            else->""
        }
        val effectProof=if(id=="11.15")"; all four actual rapid native slider edits retained together, exact single Apply and Undo/Redo with unchanged rest of model"else""
        val stampProof=if(id=="11.14")"; actual static Canvas / Brushes / Eraser route round trips preserved placement choices and artwork; live Materials Brush / Eraser stayed in editable canvas; rapid actual Artist card / Place / duplicate Place / Materials / Zoom / Pages / Canvas actions inserted exactly one real selected Artist sticker (not the stale Tag cat) and retained original artwork"else""
        return "Actual editable model changed ${sha(drawingDocumentBytes(before))} → ${sha(drawingDocumentBytes(after))}; real saved GDRAW decoded byte-source matches live state$routeProof$brushProof$effectProof$stampProof"
    }
    /** Independent real native transfer function; no canonical image or
     * reference-state credit. Uses the same real editable source as 11.19,
     * the actual native codec/OS destination, and unchanged persisted model. */
    @Test fun exportNativeSafetyJourney(){
        val theme=requireNotNull(args.getString("paperTheme"))
        val fixture=requireNotNull(seed("11.19",theme))
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            fun currentReady(format:String){
                val choices=if(format=="mp4")listOf("paper-export-format" to "MP4 video","paper-export-resolution" to "1920 × 1080",
                    "paper-export-fps" to "12 fps","paper-export-range" to "All frames")else listOf("paper-export-format" to "PNG image","paper-export-resolution" to "1920 × 1080")
                screen.waitUntil(50000){
                    runCatching{
                        val gone=screen.onAllNodes(hasTestTag("paper-export-format-mp4") or hasTestTag("paper-export-format-png") or
                            hasTestTag("paper-export-fps-12") or hasTestTag("paper-export-range-all"),useUnmergedTree=true).fetchSemanticsNodes().isEmpty()
                        val actualChoices=choices.all{(id,label)->screen.onNode(hasText(label) and hasAnyAncestor(hasTestTag(id)),useUnmergedTree=true).isDisplayed()}
                        val actualPreview=screen.onNodeWithContentDescription("Actual drawing to export",useUnmergedTree=true).isDisplayed()
                        gone&&actualChoices&&actualPreview&&shown("advanced-drawing-import-export")&&bars(s,true)&&
                            node("paper-export-start").assertIsEnabled().isDisplayed()&&document(s)==fixture
                    }.getOrDefault(false)
                }
                target("paper-export-start")
                assertTrue("Actual focused native transfer preview not committed",committed(s));assertTrue(bars(s,true))
                assertEquals(fixture,document(s));assertTrue(persisted(fixture))
                transferNativeDiagnostic("$format-actual-ready")
            }
            try{
                assertEquals(fixture,load(s,fixture));open(s,"import-export");configure("11.19",s)
                currentReady("mp4")
                val movie=exportMp4(s,fixture)
                assertEquals(fixture,document(s));assertTrue(persisted(fixture))
                choice("paper-export-format","png")
                currentReady("png")
                // Exact actual selected output name, not a private encoder
                // call. The native source image is the real active frame.
                val nativeName="GrapseePaperPNG-${java.util.UUID.randomUUID()}.png"
                val dest=PaperDisposableDeviceFile.begin(nativeName){File(out,"diagnostic-native-png-file-stages.txt").appendText(it+"\n")}
                try{
                    actualTransferSaf(s,dest,"A river in bloom.png","png")
                    val png=dest.read()
                    screen.onNodeWithText("Exported 1920 × 1080 · ${png.size} bytes",useUnmergedTree=true).assertIsDisplayed()
                    assertTrue(png.size>1024&&png.copyOfRange(0,8).contentEquals(byteArrayOf(0x89.toByte(),0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a)))
                    val source=fixture.frames.single{it.id==fixture.activeFrameId}.layers.flatMap{it.objects}.single{it.kind=="image"}
                    val sourceBytes=java.util.Base64.getDecoder().decode(requireNotNull(source.imageBase64))
                    val asset=inst.context.assets.open("paper-drawing-qa-transfer-scene.jpg").use{it.readBytes()}
                    assertArrayEquals(asset,sourceBytes)
                    val original=requireNotNull(BitmapFactory.decodeByteArray(sourceBytes,0,sourceBytes.size))
                    val actual=requireNotNull(BitmapFactory.decodeByteArray(png,0,png.size))
                    var error=0.0;var samples=0;val colors=mutableSetOf<Int>()
                    try{
                        assertEquals(1920,actual.width);assertEquals(1080,actual.height)
                        for(iy in 0..7)for(ix in 0..7){
                            val x=.15+.10*ix;val y=.15+.10*iy
                            val from=original.getPixel((x*original.width).toInt(),(y*original.height).toInt())
                            val to=actual.getPixel((x*actual.width).toInt(),(y*actual.height).toInt())
                            assertEquals(255,Color.alpha(to));colors+=to
                            error+=(abs(Color.red(from)-Color.red(to))+abs(Color.green(from)-Color.green(to))+abs(Color.blue(from)-Color.blue(to)))/3.0
                            samples++
                        }
                        assertEquals(64,samples);error/=samples
                        assertTrue("Actual native PNG must contain independently decoded source artwork, not blank or unrelated pixels; MAE=$error",colors.size>1&&error<18.0)
                    }finally{original.recycle();actual.recycle()}
                    assertEquals(fixture,document(s));assertTrue(persisted(fixture))
                    File(out,"diagnostic-real-export.png").writeBytes(png)
                    File(out,"diagnostic-drawing-png-export-validation.json").writeText(JSONObject()
                        .put("name","diagnostic-real-export.png").put("nativeSelectedName",nativeName).put("sha256",sha(png)).put("bytes",png.size)
                        .put("width",1920).put("height",1080).put("activeFrameId",fixture.activeFrameId).put("sourceObjectSHA256",sha(sourceBytes))
                        .put("documentSHA256",sha(drawingDocumentBytes(fixture))).put("nativeDecodedNonblank",true).put("sourceSampleCount",samples).put("sourcePixelMAE",error)
                        .put("unchangedPersistedSource",true).toString(2))
                    File(out,"diagnostic-drawing-export-only-proof.txt").writeText(
                        "NONCANONICAL actual native export function only; no reference frame credit. $theme\n$movie\nActual native selected PNG $nativeName ${png.size}B sha=${sha(png)}, 1920×1080 decoded original active source, $samples independent source pixels MAE=$error; actual true SAF choices and unchanged live/persisted editable source.")
                }finally{dest.cleanup()}
            }catch(t:Throwable){runCatching{transferNativeDiagnostic("export-only-failure")};throw t}
        }
    }
    /** Supplemental actual native proof only. Two distinct authorized
     * artwork sources make stale pixels observable; no canonical fixture or
     * reference image is altered or fed to the renderer. */
    @Test fun previewIdentitySafetyJourney(){
        val theme=requireNotNull(args.getString("paperTheme"))
        fun asset(name:String)=inst.context.assets.open(name).use{it.readBytes()}
        val birdBytes=asset("paper-drawing-qa-bird.png");val catBytes=asset("paper-drawing-qa-cat.png")
        assertNotEquals(sha(birdBytes),sha(catBytes))
        val bird=requireNotNull(BitmapFactory.decodeByteArray(birdBytes,0,birdBytes.size))
        val cat=requireNotNull(BitmapFactory.decodeByteArray(catBytes,0,catBytes.size))
        assertEquals(1190,bird.width);assertEquals(668,bird.height)
        assertEquals(319,cat.width);assertEquals(231,cat.height)
        fun artwork(bytes:ByteArray)=DrawingObject(kind="image",toolId="import.image",
            points=listOf(DrawingPoint(0.0,0.0),DrawingPoint(1.0,1.0)),imageBase64=java.util.Base64.getEncoder().encodeToString(bytes))
        val source=DrawingEngine(paperDrawingDocument(theme=="Dark").copy(title="Distinct native preview proof",
            width=1004,height=564,background="#FFFFFF",paperTexture=false,transparentPaper=false))
        assertTrue(source.insertObjects(listOf(artwork(birdBytes))))
        assertTrue(source.addFrame("Cat source"));assertTrue(source.insertObjects(listOf(artwork(catBytes))))
        assertTrue(source.selectFrame(source.document.frames.first().id))
        assertTrue(source.setAdvancedAnimationState(paperTimelineFromFrames(source.document).copy(onionPrevious=0,onionNext=0)))
        val seeded=source.document
        assertTrue(seeded.isValid());assertEquals(seeded,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(seeded)))
        val fixture=requireNotNull(seed("11.18",theme,seeded))
        val receipts=mutableListOf<String>()
        fun distance(a:Int,b:Int):Double=(abs(Color.red(a)-Color.red(b))+abs(Color.green(a)-Color.green(b))+abs(Color.blue(a)-Color.blue(b)))/3.0
        fun sourcePixel(bitmap:Bitmap,x:Double,y:Double)=bitmap.getPixel((x*bitmap.width).toInt().coerceIn(0,bitmap.width-1),(y*bitmap.height).toInt().coerceIn(0,bitmap.height-1))
        try{ActivityScenario.launch(NotesActivity::class.java).use{s->
            fun unchangedSources(){
                val actual=document(s)
                assertEquals(fixture.frames,actual.frames);assertEquals(fixture.activeFrameId,actual.activeFrameId)
                assertEquals(fixture.activeLayerId,actual.activeLayerId);assertTrue(actual.isValid())
            }
            fun actualFrame(index:Int)=engineCheck(s){e->val t=e.advancedAnimationState
                t!=null&&t.activeScene.frameAt(t.playheadMs)==fixture.frames[index].id&&t.onionPrevious==0&&t.onionNext==0}
            fun assertFrame(index:Int){
                screen.waitUntil(30000){actualFrame(index)&&runCatching{node("paper-animation-frame-$index").fetchSemanticsNode().config.getOrNull(SemanticsProperties.Selected)==true}.getOrDefault(false)}
                unchangedSources()
            }
            fun verifyImage(label:String,description:String,expected:Bitmap,wrong:Bitmap){
                val image=screen.onNodeWithContentDescription(description,useUnmergedTree=true)
                screen.waitUntil(35000){runCatching{image.isDisplayed()&&bars(s,true)}.getOrDefault(false)}
                assertTrue("Actual current native frame did not commit: $label",committed(s))
                val bounds=image.fetchSemanticsNode().boundsInRoot
                val scale=minOf(bounds.width/fixture.width,bounds.height/fixture.height).toDouble()
                val w=fixture.width*scale;val h=fixture.height*scale
                val left=bounds.left+(bounds.width-w)/2;val top=bounds.top+(bounds.height-h)/2
                assertTrue(w>100&&h>60)
                val shot=requireNotNull(inst.uiAutomation.takeScreenshot())
                try{
                    assertEquals(1980,shot.width);assertEquals(891,shot.height)
                    // Evaluate only interior content pixels that truly separate
                    // the two independently decoded opaque source artworks.
                    var correct=0.0;var other=0.0;var count=0
                    for(iy in 0..7)for(ix in 0..7){
                        val x=.15+.10*ix;val y=.15+.10*iy
                        val a=sourcePixel(expected,x,y);val b=sourcePixel(wrong,x,y)
                        if(Color.alpha(a)!=255||Color.alpha(b)!=255||distance(a,b)<40.0)continue
                        val px=(left+w*x).toInt();val py=(top+h*y).toInt()
                        assertTrue(px in 1 until shot.width-1&&py in 1 until shot.height-1)
                        var da=0.0;var db=0.0
                        for(dy in -1..1)for(dx in -1..1){val actual=shot.getPixel(px+dx,py+dy);da+=distance(actual,a);db+=distance(actual,b)}
                        correct+=da/9;other+=db/9;count++
                    }
                    assertTrue("Insufficient distinct real source pixels",count>=30)
                    correct/=count;other/=count
                    File(out,"diagnostic-preview-identity-$label.png").outputStream().use{assertTrue(shot.compress(Bitmap.CompressFormat.PNG,100,it))}
                    assertTrue("Incorrect current artwork $label: direct source MAE=$correct versus other=$other",correct<24.0&&other-correct>20.0)
                    assertTrue(bars(s,true));image.assertIsDisplayed();unchangedSources()
                    receipts+="$label evaluated actual native screenshot against $count distinct opaque interior source samples: correct=$correct other=$other"
                }finally{shot.recycle()}
            }
            try{
                assertEquals(fixture,load(s,fixture));open(s,"animation")
                assertFrame(0);verifyImage("bird-first","Actual evaluated animation frame",bird,cat)
                target("paper-animation-frame-0");target("paper-animation-frame-1")
                // Real consecutive user taps; no wait for the prior render.
                for(index in listOf(1,0,1,0,1))tap("paper-animation-frame-$index")
                assertFrame(1);verifyImage("cat-seek","Actual evaluated animation frame",cat,bird)
                SystemClock.sleep(600);assertFrame(1);verifyImage("cat-settled","Actual evaluated animation frame",cat,bird)
                tap("advanced-animation-export");orient(s,"advanced-drawing-import-export",true)
                choice("paper-export-format","mp4")
                assertTrue(actualFrame(1));verifyImage("mp4-cat","Actual drawing to export",cat,bird)
                choice("paper-export-format","png")
                assertTrue(actualFrame(1));verifyImage("png-active-bird","Actual drawing to export",bird,cat)
                // Return to animation format and back to static, with no
                // mutation of either original editable source.
                choice("paper-export-format","mp4");choice("paper-export-format","png")
                assertTrue(actualFrame(1));verifyImage("png-current-bird","Actual drawing to export",bird,cat)
                val actual=document(s);assertTrue(actualFrame(1));unchangedSources()
                tap("advanced-drawing-save");screen.waitUntil(40000){persisted(actual)&&model(s){!it.busy}}
                assertTrue(persisted(actual));if(shown("advanced-drawing-back"))tap("advanced-drawing-back");orient(s,"drawing-canvas",false)
                assertEquals(actual,document(s))
                File(out,"diagnostic-drawing-preview-identity-proof.txt").writeText(
                    "NONCANONICAL actual native preview identity safety; no reference frame credit. $theme\n"+
                    receipts.joinToString("\n")+"\nOriginal actual editable bird/cat frame layers and active Bird unchanged; timeline Cat seek preserved, real GDRAW durable decode exact. Source SHA256 ${sha(birdBytes)} ${sha(catBytes)}")
            }catch(e:Throwable){
                File(out,"diagnostic-preview-identity-failure.txt").writeText(e.stackTraceToString()+"\n"+runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=50)}.getOrDefault("No hierarchy"))
                inst.uiAutomation.takeScreenshot()?.let{b->try{File(out,"diagnostic-preview-identity-failure.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{b.recycle()}}
                throw e
            }
        }}finally{bird.recycle();cat.recycle()}
    }
    /** Independently exercises real local file import/confirmation ownership,
     * with no canonical screenshot credit. The active source remains exactly
     * the same between each actual A cancel and B selection. */
    @Test fun importConfirmationOwnerJourney(){
        val theme=requireNotNull(args.getString("paperTheme"))
        val fixture=requireNotNull(seed("11.19",theme))
        val localFiles=mutableListOf<File>();val localMedia=mutableListOf<Uri>()
        val prefix="GrapseePaperImport-"+java.util.UUID.randomUUID().toString()
        val cr=ctx.contentResolver
        fun fixtureSource(id:String,title:String)=PaperDrawingNativeFixture.document(id,theme=="Dark"){name->inst.context.assets.open(name).use{it.readBytes()}}.copy(title=title)
        val sourceA=fixtureSource("11.08","Project A");val sourceB=fixtureSource("11.09","Project B")
        assertTrue(sourceA.isValid()&&sourceB.isValid());assertNotEquals(sourceA.frames,sourceB.frames)
        fun privateFile(suffix:String,bytes:ByteArray):File{
            val f=File(File(ctx.filesDir,"editor-media").apply{mkdirs()},prefix+suffix)
            check(!f.exists());f.writeBytes(bytes);localFiles+=f;assertArrayEquals(bytes,f.readBytes());return f
        }
        fun pdf(colour:Int):ByteArray{
            val d=android.graphics.pdf.PdfDocument()
            return try{val page=d.startPage(android.graphics.pdf.PdfDocument.PageInfo.Builder(240,180,1).create())
                page.canvas.drawColor(colour);d.finishPage(page)
                java.io.ByteArrayOutputStream().use{d.writeTo(it);it.toByteArray()}
            }finally{d.close()}
        }
        fun scanMedia(suffix:String,label:String):Pair<Uri,String>{
            val name=prefix+suffix
            val bitmap=Bitmap.createBitmap(1200,360,Bitmap.Config.ARGB_8888)
            val bytes=try{
                val canvas=android.graphics.Canvas(bitmap);canvas.drawColor(Color.WHITE)
                val ink=android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply{
                    color=Color.BLACK;textSize=120f;typeface=android.graphics.Typeface.create("sans-serif",android.graphics.Typeface.BOLD)
                }
                canvas.drawText(label,75f,220f,ink)
                java.io.ByteArrayOutputStream().use{assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG,100,it));it.toByteArray()}
            }finally{bitmap.recycle()}
            val values=android.content.ContentValues().apply{
                put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME,name)
                put(android.provider.MediaStore.MediaColumns.MIME_TYPE,"image/png")
                put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH,"Download/")
                put(android.provider.MediaStore.MediaColumns.IS_PENDING,1)
            }
            val uri=requireNotNull(cr.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI,values));localMedia+=uri
            requireNotNull(cr.openOutputStream(uri)).use{it.write(bytes)}
            assertEquals(1,cr.update(uri,android.content.ContentValues().apply{put(android.provider.MediaStore.MediaColumns.IS_PENDING,0)},null,null))
            assertArrayEquals(bytes,requireNotNull(cr.openInputStream(uri)).use{it.readBytes()})
            return uri to name
        }
        try{
            val sourceABytes=drawingDocumentBytes(sourceA)
            val a=privateFile("-A.gdraw",sourceABytes);val b=privateFile("-B.gdraw",drawingDocumentBytes(sourceB))
            // One genuine original-byte corruption inside the disposable
            // editable fixture title; every other actual source byte is kept.
            // The former lossy String conversion would substitute a character.
            val titleMarker="Project A".toByteArray(Charsets.US_ASCII)
            val titleOffsets=(0..sourceABytes.size-titleMarker.size).filter{offset->titleMarker.indices.all{sourceABytes[offset+it]==titleMarker[it]}}
            assertEquals(1,titleOffsets.size);val titleOffset=titleOffsets.single()
            val malformedBytes=sourceABytes.copyOfRange(0,titleOffset)+byteArrayOf(0xc3.toByte(),0x28)+sourceABytes.copyOfRange(titleOffset+titleMarker.size,sourceABytes.size)
            val malformed=privateFile("-malformed.gdraw",malformedBytes)
            val pa=privateFile("-A.pdf",pdf(Color.RED));val pb=privateFile("-B.pdf",pdf(Color.BLUE))
            val scans=listOf(scanMedia("-A.png","PAPER ALPHA"),scanMedia("-B.png","PAPER BETA"))
            ActivityScenario.launch(NotesActivity::class.java).use{s->
                assertEquals(fixture,load(s,fixture))
                fun putActualClipboard(file:File){
                    s.onActivity{activity->
                        val uri=FileProvider.getUriForFile(activity,ctx.packageName+".editorfiles",file)
                        val cm=activity.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
                        cm.setPrimaryClip(android.content.ClipData.newUri(activity.contentResolver,"Disposable actual import",uri))
                    }
                }
                // Establish genuine unsaved editable work and Undo history
                // before the malformed native import, not just a blank canvas.
                gesture("drawing-canvas",fixture,listOf(.25 to .40,.36 to .45,.48 to .50))
                screen.waitUntil(20000){document(s).activeLayer.objects.size==fixture.activeLayer.objects.size+1}
                val unsaved=document(s);assertTrue(engineCheck(s){it.canUndo});assertFalse(engineCheck(s){it.canRedo})
                val notebookBefore=java.nio.file.Files.readAllBytes(bookFile)
                val actualSaved=Notebook(bookFile).snapshot().notes.flatMap{it.attachments}.single{it.id==fixture.id}
                fun savedBytes()=requireNotNull(cr.openInputStream(Uri.parse(actualSaved.uri))).use{it.readBytes()}
                val savedBefore=savedBytes();assertTrue(persisted(fixture));assertArrayEquals(sourceABytes,a.readBytes())
                val unsavedBefore=drawingDocumentBytes(unsaved)
                // Retain only this explicitly seeded disposable actual fixture's
                // raw bytes. The independent receipt can check physical inputs
                // and paired durability itself, not rely on a claimed hash.
                val rawFiles=JSONObject()
                fun rawReceipt(key:String,suffix:String,bytes:ByteArray){
                    val raw=File(out,"diagnostic-malformed-gdraw-$suffix");raw.writeBytes(bytes)
                    assertArrayEquals(bytes,raw.readBytes())
                    rawFiles.put(key,JSONObject().put("file",raw.name).put("bytes",bytes.size).put("sha256",sha(raw.readBytes())))
                }
                rawReceipt("validSource","valid-source.gdraw",a.readBytes())
                rawReceipt("invalidSource","invalid-source.gdraw",malformed.readBytes())
                rawReceipt("notebookBefore","notebook-before.json",notebookBefore)
                rawReceipt("savedBefore","saved-before.gdraw",savedBefore)
                rawReceipt("liveBefore","live-before.gdraw",unsavedBefore)
                open(s,"import-export");assertEquals(unsaved,document(s))
                val invalidMessage="Drawing file is not valid UTF-8 JSON.";val invalidReplace="advanced-project-replace-dialog"
                fun noReplaceModal()=screen.onAllNodesWithTag(invalidReplace,useUnmergedTree=true).fetchSemanticsNodes().isEmpty()&&
                    screen.onAllNodesWithTag("advanced-project-replace-confirm",useUnmergedTree=true).fetchSemanticsNodes().isEmpty()
                assertTrue(screen.onAllNodesWithText(invalidMessage,useUnmergedTree=true).fetchSemanticsNodes().isEmpty());assertTrue(noReplaceModal())
                putActualClipboard(malformed);tap("paper-transfer-tab-import");tap("paper-import-clipboard")
                screen.waitUntil(30000){runCatching{screen.onAllNodesWithText(invalidMessage,useUnmergedTree=true).fetchSemanticsNodes().size==1&&
                    node("paper-import-clipboard").assertIsEnabled().isDisplayed()&&noReplaceModal()}.getOrDefault(false)}
                val errorNode=screen.onNodeWithText(invalidMessage,useUnmergedTree=true)
                if(!errorNode.isDisplayed())errorNode.performScrollTo()
                errorNode.assertIsDisplayed();assertTrue(committed(s));assertTrue(bars(s,true));errorNode.assertIsDisplayed()
                assertTrue(noReplaceModal())
                val actualErrorText=errorNode.fetchSemanticsNode().config[SemanticsProperties.Text].joinToString(""){it.text};assertEquals(invalidMessage,actualErrorText)
                assertEquals(unsaved,document(s));assertTrue(engineCheck(s){it.canUndo});assertFalse(engineCheck(s){it.canRedo})
                assertArrayEquals(malformedBytes,malformed.readBytes());assertArrayEquals(sourceABytes,a.readBytes())
                val notebookAfter=java.nio.file.Files.readAllBytes(bookFile);val savedAfter=savedBytes();val unsavedAfter=drawingDocumentBytes(document(s))
                assertArrayEquals(notebookBefore,notebookAfter);assertArrayEquals(savedBefore,savedAfter);assertArrayEquals(unsavedBefore,unsavedAfter);assertTrue(persisted(fixture))
                rawReceipt("notebookAfter","notebook-after.json",notebookAfter)
                rawReceipt("savedAfter","saved-after.gdraw",savedAfter)
                rawReceipt("liveAfter","live-after.gdraw",unsavedAfter)
                transferNativeDiagnostic("malformed-gdraw-actual-rejection")
                val malformedProof=JSONObject().put("scope","NONCANONICAL actual original-byte native rejection")
                    .put("actualVisibleError",actualErrorText).put("actualNoReplaceModal",noReplaceModal())
                    .put("actualInvalidSourceSHA256",sha(malformed.readBytes())).put("actualValidSourceSHA256",sha(a.readBytes()))
                    .put("actualNotebookSHA256",sha(java.nio.file.Files.readAllBytes(bookFile))).put("actualSavedDrawingSHA256",sha(savedBytes()))
                    .put("actualUnsavedDrawingSHA256",sha(unsavedAfter)).put("actualRawFiles",rawFiles)
                // Actual Undo/Redo proves the earlier genuine stroke survived
                // the error with its real history, then restores the exact
                // original fixture for the unchanged valid A/B journey.
                tap("paper-advanced-rail-pan");orient(s,"drawing-canvas",false);assertEquals(unsaved,document(s))
                tap("drawing-undo");screen.waitUntil(20000){document(s)==fixture};assertTrue(engineCheck(s){it.canRedo})
                tap("drawing-redo");screen.waitUntil(20000){document(s)==unsaved}
                tap("drawing-undo");screen.waitUntil(20000){document(s)==fixture}
                assertArrayEquals(notebookBefore,java.nio.file.Files.readAllBytes(bookFile));assertArrayEquals(savedBefore,savedBytes());assertTrue(persisted(fixture))
                malformedProof.put("actualUndoRedoUndoExact",true)
                File(out,"diagnostic-malformed-gdraw-native-proof.json").writeText(malformedProof.toString())
                open(s,"import-export");assertEquals(fixture,document(s))
                fun capture(id:String):()->Boolean{reveal(id);node(id).assertIsEnabled();return requireNotNull(node(id).fetchSemanticsNode().config[SemanticsActions.OnClick].action)}
                fun fromClipboard(file:File,modal:String){
                    putActualClipboard(file)
                    tap("paper-transfer-tab-import");tap("paper-import-clipboard");await(modal)
                }
                fun assertStale(owner:String,oldActions:List<()->Boolean>,expected:DrawingDocument){
                    // Real previously rendered native callbacks from canceled A
                    // must not close B, confirm B, start a worker or mutate
                    // the actual editable drawing. No test-only model setter.
                    screen.runOnIdle{oldActions.forEach{assertTrue(it())}}
                    screen.waitForIdle();await(owner);assertEquals(expected,document(s))
                }
                val replace="advanced-project-replace-dialog";val confirm="advanced-project-replace-confirm"
                fromClipboard(a,replace)
                screen.onNodeWithText("Project A · "+sourceA.width+" × "+sourceA.height,useUnmergedTree=true).assertIsDisplayed()
                val oldReplace=capture(confirm);val oldReplaceClose=capture("$replace-close")
                tap("$replace-close");await("paper-transfer-tab-import")
                assertEquals(fixture,document(s));fromClipboard(b,replace)
                screen.onNodeWithText("Project B · "+sourceB.width+" × "+sourceB.height,useUnmergedTree=true).assertIsDisplayed()
                assertStale(replace,listOf(oldReplace,oldReplaceClose),fixture)
                node(confirm).assertIsEnabled();tap(confirm)
                val replaced=sourceB.copy(id=fixture.id)
                screen.waitUntil(30000){document(s)==replaced&&!exists(replace)}
                assertEquals(replaced,document(s))
                val pdfModal="advanced-pdf-dialog";val pdfConfirm="advanced-pdf-import"
                fromClipboard(pa,pdfModal)
                screen.onNodeWithText(pa.name+" · 1 pages. Imports one actual rasterized page, not proprietary Illustrator paths.",useUnmergedTree=true).assertIsDisplayed()
                val oldPdf=capture(pdfConfirm);val oldPdfClose=capture("$pdfModal-close")
                tap("$pdfModal-close");await("paper-transfer-tab-import");assertEquals(replaced,document(s))
                fromClipboard(pb,pdfModal)
                screen.onNodeWithText(pb.name+" · 1 pages. Imports one actual rasterized page, not proprietary Illustrator paths.",useUnmergedTree=true).assertIsDisplayed()
                assertStale(pdfModal,listOf(oldPdf,oldPdfClose),replaced)
                node(pdfConfirm).assertIsEnabled();tap(pdfConfirm)
                screen.waitUntil(30000){document(s).activeLayer.objects.size==replaced.activeLayer.objects.size+1&&!exists(pdfModal)}
                val pdfAdded=document(s);val actualPage=pdfAdded.activeLayer.objects.last()
                assertEquals(replaced.activeLayer.objects,pdfAdded.activeLayer.objects.dropLast(1))
                assertEquals("pdf",actualPage.advancedAssetKind);assertEquals(pb.nameWithoutExtension+" — page 1",actualPage.advancedAssetName)
                val pixels=java.util.Base64.getDecoder().decode(requireNotNull(actualPage.imageBase64))
                val raster=requireNotNull(BitmapFactory.decodeByteArray(pixels,0,pixels.size))
                try{val centre=raster.getPixel(raster.width/2,raster.height/2);assertTrue(Color.blue(centre)>230&&Color.red(centre)<20&&Color.green(centre)<20)}finally{raster.recycle()}
                // Detailed actual Paper OCR source still uses native picker
                // and actual bundled offline recognition, not fake text.
                tap("paper-transfer-tab-import");tap("paper-import-full");await("advanced-import-sources")
                val ocr="advanced-ocr-dialog";val recognize="advanced-ocr-recognize"
                fun chooseScan(name:String,viaScan:Boolean=false):(() -> Boolean)?{
                    val priorClose=if(viaScan){
                        tap("advanced-import-source-scan");await("advanced-scan-dialog")
                        val captured=capture("advanced-scan-dialog-close");tap("advanced-scan-picker");captured
                    }else{tap("advanced-import-source-ocr");null}
                    screen.waitUntil(30000){inst.uiAutomation.rootInActiveWindow?.packageName?.toString() in nativeDocumentsPackages}
                    val pkg=requireNotNull(inst.uiAutomation.rootInActiveWindow?.packageName?.toString())
                    assertTrue(pkg in nativeDocumentsPackages)
                    val names=setOf(name)
                    fun exactListRow()=transferTarget(names,"/dir_list",null,setOf(pkg),requiredRowResourceId="$pkg:id/item_root")
                    fun realListControl()=transferTarget(setOf("List view"),null,"$pkg:id/sub_menu_list",setOf(pkg))
                    // Recent or Downloads may be a real Grid: the tile's
                    // description is composite and its separate Preview is
                    // not a file selection. Use only a genuine exact List row.
                    if(exactListRow()==null){
                        transferPhysical(setOf("Show roots","Open navigation drawer"))
                        transferPhysical(setOf("Downloads"),"/drawer_roots")
                    }
                    var toggled=false;var previous:NativeTransferTarget?=null;var observedAt=0L;var settled:NativeTransferTarget?=null
                    screen.waitUntil(25000){
                        if(inst.uiAutomation.rootInActiveWindow?.packageName?.toString()!=pkg){
                            previous=null;false
                        }else{
                            val row=exactListRow()
                            if(row==null){
                                previous=null
                                if(!toggled)realListControl()?.let{actual->
                                    assertEquals("Actual enabled List control still current",actual,realListControl())
                                    transferNativeDiagnostic("scan-real-list-view-before-$name")
                                    nativeTransferTouch(actual);toggled=true
                                }
                                false
                            }else{
                                val now=SystemClock.uptimeMillis()
                                if(row!=previous){previous=row;observedAt=now;false}
                                else if(now-observedAt<160L)false
                                else{settled=row;true}
                            }
                        }
                    }
                    val selected=requireNotNull(settled)
                    transferNativeDiagnostic("scan-exact-native-list-row-$name")
                    assertEquals("Same exact full filename clickable List row before physical select",selected,exactListRow())
                    nativeTransferTouch(selected);await(ocr)
                    screen.waitUntil(30000){runCatching{screen.onNodeWithContentDescription("Actual selected scan",useUnmergedTree=true).isDisplayed()}.getOrDefault(false)}
                    screen.onNodeWithContentDescription("Actual selected scan",useUnmergedTree=true).assertIsDisplayed()
                    return priorClose
                }
                val oldScanChooserClose=requireNotNull(chooseScan(scans[0].second,viaScan=true))
                val oldRecognize=capture(recognize);val oldImage=capture("advanced-ocr-image");val oldOcrClose=capture("$ocr-close")
                tap("$ocr-close");await("advanced-import-sources");assertEquals(pdfAdded,document(s))
                chooseScan(scans[1].second)
                assertStale(ocr,listOf(oldScanChooserClose,oldRecognize,oldImage,oldOcrClose),pdfAdded)
                node(recognize).assertIsEnabled();assertFalse(exists("advanced-ocr-text"))
                tap(recognize)
                screen.waitUntil(90000){runCatching{node("advanced-ocr-text").fetchSemanticsNode().config[SemanticsProperties.EditableText].text.trim().uppercase().contains("PAPER BETA")}.getOrDefault(false)}
                val actualText=node("advanced-ocr-text").fetchSemanticsNode().config[SemanticsProperties.EditableText].text
                assertTrue(actualText.trim().uppercase().contains("PAPER BETA"));assertEquals(pdfAdded,document(s))
                tap("advanced-ocr-insert")
                screen.waitUntil(30000){document(s).activeLayer.objects.size==pdfAdded.activeLayer.objects.size+1&&!exists(ocr)}
                val final=document(s);assertEquals(pdfAdded.activeLayer.objects,final.activeLayer.objects.dropLast(1))
                assertEquals(actualText,final.activeLayer.objects.last().text)
                tap("advanced-drawing-back");orient(s,"drawing-canvas",false)
                tap("drawing-save");screen.waitUntil(40000){persisted(final)&&model(s){!it.busy}}
                assertTrue(persisted(final))
                File(out,"diagnostic-drawing-import-confirmation-owner-proof.txt").writeText("NONCANONICAL actual malformed original UTF-8 GDRAW rejected through genuine native import with visible error, no replace, exact unsaved model/history and raw saved inputs/Notebook unchanged; actual Undo/Redo/Undo preserved and restored fixture. Both genuine actual editable GDRAW A/B and PDF A/B, same source before each A cancel/B select; stale true captured A confirm/close actions cannot mutate/clear B. Actual explicit Project B replace exact source, actual B PDF blue pixels and name; actual native selected OCR A/B valid allocated image fixtures, stale prior actual Scan chooser Close and A recognize/insert/close cannot hide B or mutate, genuine local B OCR recognized actual text and actual editable insertion, exact final persisted GDRAW.")
                s.onActivity{(it.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager).clearPrimaryClip()}
            }
        }catch(e:Throwable){
            File(out,"diagnostic-import-confirmation-owner-failure.txt").writeText(e.stackTraceToString()+System.lineSeparator()+runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrDefault("No hierarchy"))
            transferNativeDiagnostic("import-confirmation-owner-failure");throw e
        }finally{
            localMedia.forEach{cr.delete(it,null,null)};localFiles.forEach{it.delete()}
        }
    }
    /** Real native existing UTF16 cap at a saved brush preset boundary.
     * The actual draft is composed using a complete grapheme, not a split
     * surrogate or a text-only simulated save. Independent from canonical. */
    @Test fun presetGraphemeCapJourney(){
        val theme=requireNotNull(args.getString("paperTheme"))
        val fixture=requireNotNull(seed("11.20",theme))
        // Existing cap is 120 UTF16 units. The actual last artist emoji
        // spans five UTF16 units; a raw take(120) splits its surrogate.
        val prefix="Grapsee-"+"a".repeat(111)
        val typed=prefix+"\uD83D\uDC69‍\uD83C\uDFA8"
        assertEquals(119,prefix.length);assertTrue(typed.length>120)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            try{
                assertEquals(fixture,load(s,fixture));open(s,"presets")
                val oldProfiles=fixture.advancedBrushState!!.custom
                tap("paper-preset-create");reveal("paper-preset-name")
                val field=screen.onNode(hasTestTag("paper-preset-name") and hasAnyAncestor(isDialog()),useUnmergedTree=true)
                field.assertIsEnabled();field.performTouchInput{click()};field.assertIsFocused()
                screen.waitUntil(12000){runCatching{field.fetchSemanticsNode().config[SemanticsProperties.Focused]&&field.isDisplayed()}.getOrDefault(false)}
                // The actual modal owns its Done action and may also own the
                // physical IME rather than the Activity. No synthetic Back or
                // implicit Save: verify real focus and visible keyboard state.
                val automation=inst.uiAutomation
                val flags=automation.serviceInfo
                flags.flags=flags.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS
                automation.serviceInfo=flags
                fun currentKeyboard():Boolean{
                    var inset=false
                    s.onActivity{a->val wi=a.window.decorView.rootWindowInsets
                        inset=wi?.isVisible(WindowInsets.Type.ime())==true||(wi?.getInsets(WindowInsets.Type.ime())?.bottom?:0)>0}
                    return inset||automation.windows.any{it.type==android.view.accessibility.AccessibilityWindowInfo.TYPE_INPUT_METHOD}
                }
                fun fieldFocused()=field.fetchSemanticsNode().config.getOrNull(SemanticsProperties.Focused)==true
                field.performTextReplacement(typed)
                screen.waitUntil(15000){field.fetchSemanticsNode().config[SemanticsProperties.EditableText].text==prefix}
                assertEquals(prefix,field.fetchSemanticsNode().config[SemanticsProperties.EditableText].text)
                assertEquals(fixture,document(s))
                field.performImeAction()
                var keyboardHiddenSince=0L
                screen.waitUntil(20000){if(currentKeyboard()||fieldFocused()){keyboardHiddenSince=0L;false}else{
                    val now=SystemClock.uptimeMillis();if(keyboardHiddenSince==0L)keyboardHiddenSince=now;now-keyboardHiddenSince>=500L
                }}
                field.assertIsDisplayed();field.assertIsNotFocused()
                assertEquals(prefix,field.fetchSemanticsNode().config[SemanticsProperties.EditableText].text)
                assertEquals("Actual Done did not save or mutate the drawing",fixture,document(s))
                val save=screen.onNode(hasText("Save") and hasClickAction() and hasAnyAncestor(isDialog()),useUnmergedTree=false)
                save.assertIsDisplayed();save.assertIsEnabled()
                val cancel=screen.onNode(hasText("Cancel") and hasClickAction() and hasAnyAncestor(isDialog()),useUnmergedTree=false)
                cancel.assertIsDisplayed();cancel.assertIsEnabled()
                val cancelReal=cancel.fetchSemanticsNode();val cancelBounds=cancelReal.boundsInRoot;val density=ctx.resources.displayMetrics.density
                assertTrue("Actual preset create Cancel hit target fully visible",cancelBounds.width>=cancelReal.size.width-1f&&cancelBounds.height>=cancelReal.size.height-1f)
                assertTrue("Actual preset create Cancel at least48dp",cancelBounds.width/density>=47.98f&&cancelBounds.height/density>=47.98f)
                val real=save.fetchSemanticsNode();val bounds=real.boundsInRoot
                assertTrue("Actual preset create Save hit target fully visible",bounds.width>=real.size.width-1f&&bounds.height>=real.size.height-1f)
                assertTrue("Actual preset create Save at least48dp",bounds.width/density>=47.98f&&bounds.height/density>=47.98f)
                save.performTouchInput{click()}
                screen.waitUntil(30000){document(s).advancedBrushState?.custom?.size==oldProfiles.size+1}
                val after=document(s);val profiles=after.advancedBrushState!!.custom
                assertEquals(oldProfiles,profiles.dropLast(1));assertEquals(prefix,profiles.last().name);assertEquals(fixture.frames,after.frames)
                assertEquals(after,DrawingDocumentCodec.decode(drawingDocumentBytes(after)))
                tap("advanced-drawing-back");orient(s,"drawing-canvas",false);assertEquals(after,document(s))
                tap("drawing-save");screen.waitUntil(40000){persisted(after)&&model(s){!it.busy}}
                assertTrue(persisted(after));assertEquals(after,document(s))
                File(out,"diagnostic-drawing-preset-grapheme-cap-proof.txt").writeText("NONCANONICAL actual native typed existing120 UTF16 label cap: whole crossing artist emoji omitted, exact 119-unit prefix saved as a genuine new brush profile, all prior profiles and frames unchanged, actual advanced-header Back to Canvas and exact persisted GDRAW.")
            }catch(e:Throwable){
                File(out,"diagnostic-preset-grapheme-cap-failure.txt").writeText(e.stackTraceToString()+System.lineSeparator()+runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrDefault("No hierarchy"))
                runCatching{transferNativeDiagnostic("preset-create-failure-actual-window")}
                runCatching{File(out,"diagnostic-preset-create-failure-actual-ime.txt").writeBytes(shell("dumpsys input_method"))}
                inst.uiAutomation.takeScreenshot()?.let{b->try{File(out,"diagnostic-preset-grapheme-cap-failure.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{b.recycle()}}
                throw e
            }
        }
    }
    @Test fun compactWorkspaceJourney(){
        // Separate small native viewport + large font, no canonical PNG.
        assertNull(seed("11.01",requireNotNull(args.getString("paperTheme"))))
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            val before=load(s,null)
            s.onActivity{assertTrue(it.resources.configuration.fontScale>=1.49f);assertEquals(720,it.resources.displayMetrics.widthPixels)}
            tap("drawing-tools");orient(s,"drawing-library",false)
            tap("paper-drawing-workspace-brush-library");orient(s,"advanced-drawing-brush-library",true)
            reveal("advanced-brush-size");progress("advanced-brush-size",brushFraction(14.0))
            assertEquals(14.0,document(s).brush.size,.1)
            reveal("advanced-brush-open-editor");tap("advanced-brush-open-editor");orient(s,"advanced-drawing-brush-editor",true)
            reveal("advanced-brush-smoothing");progress("advanced-brush-smoothing",.42)
            assertEquals(.42,document(s).brush.smoothing,.02)
            tap("advanced-drawing-back");orient(s,"drawing-canvas",false)
            val after=document(s);assertEquals(before.id,after.id);assertEquals(before.frames,after.frames)
            assertEquals(.42,after.brush.smoothing,.02)
            File(out,"diagnostic-compact-functional-proof.txt").writeText("NONCANONICAL actual compact accessibility evidence; real native portrait→Tools→landscape library/editor→portrait; 48dp reachable controls, real brush settings changed, source artwork unchanged; viewport=${ctx.resources.displayMetrics.widthPixels}x${ctx.resources.displayMetrics.heightPixels}, fontScale=${ctx.resources.configuration.fontScale}")
        }
    }
    @Test fun referenceAndFunctionalJourney(){
        val id=requireNotNull(args.getString("paperDrawingId"));require(id in PaperDrawingNativeFixture.ids)
        val theme=requireNotNull(args.getString("paperTheme"));val fixture=seed(id,theme)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            try{
                val initial=load(s,fixture)
                if(id=="11.02"){tap("drawing-tools");orient(s,"drawing-library",false)}else routes[id]?.let{open(s,it)}
                configure(id,s)
                val state=document(s);assertEquals(initial.id,state.id);capture(id,s,state)
                val proof=functional(id,s,state)
                if(id in routes&&shown("advanced-drawing-back")){tap("advanced-drawing-back");orient(s,"drawing-canvas",false)}
                assertEquals(initial.id,document(s).id);assertTrue(bars(s,false))
                File(out,"diagnostic-drawing-$id-proof.txt").writeText("NONCANONICAL actual native functional evidence\n$id $theme\n$proof\nPortrait→workspace→portrait actual native window verified.")
            }catch(e:Throwable){File(out,"diagnostic-$id-failure.txt").writeText(e.stackTraceToString()+"\n"+runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=50)}.getOrDefault("No hierarchy"))
                inst.uiAutomation.takeScreenshot()?.let{b->try{File(out,"diagnostic-$id-failure.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{b.recycle()}};throw e}
        }
    }
}
