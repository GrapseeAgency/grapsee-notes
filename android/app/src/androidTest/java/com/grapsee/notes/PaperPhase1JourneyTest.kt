package com.grapsee.notes

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import androidx.compose.ui.test.*
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.core.content.FileProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Full device screenshots from actual app windows, on a fresh test app only.
 * No normal-launch seed, fake UI, reference bitmap, resized capture or mask. */
@RunWith(AndroidJUnit4::class)
class PaperPhase1JourneyTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val file get()=ctx.filesDir.toPath().resolve("notes-v1.json")
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-phase1")
    private fun uuid(n:Int)=String.format(java.util.Locale.ROOT,"00000000-0000-4000-8000-%012x",n)
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun visible(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun await(id:String)=screen.waitUntil(25000){visible(id)}
    private fun awaitExists(id:String)=screen.waitUntil(25000){
        screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1
    }
    private fun tap(id:String){await(id);node(id).performTouchInput{click()}}
    private fun tapText(text:String){
        val target=screen.onNodeWithText(text)
        screen.waitUntil(20000){runCatching{target.isDisplayed()}.getOrDefault(false)}
        target.performTouchInput{click()}
    }
    private data class NativeImeState(val visible:Boolean,val bottom:Int,val inputWindow:Boolean,val availableHeight:Int){
        val shown get()=visible||bottom>0||inputWindow
    }
    private fun nativeImeState(scenario:ActivityScenario<NotesActivity>):NativeImeState{
        var visible=false;var bottom=0;var available=0
        scenario.onActivity{activity->
            val ime=android.view.WindowInsets.Type.ime()
            val root=activity.window.decorView.rootWindowInsets
            visible=root?.isVisible(ime)==true
            bottom=root?.getInsets(ime)?.bottom?:0
            val metrics=activity.windowManager.currentWindowMetrics
            val bars=metrics.windowInsets.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.systemBars())
            available=metrics.bounds.height()-bars.top-bars.bottom
        }
        val imeWindow=inst.uiAutomation.windows.any{it.type==android.view.accessibility.AccessibilityWindowInfo.TYPE_INPUT_METHOD}
        return NativeImeState(visible,bottom,imeWindow,available)
    }
    private fun fullBlankEditorViewport(scenario:ActivityScenario<NotesActivity>):Boolean{
        val ime=nativeImeState(scenario)
        val height=node("note-editor").fetchSemanticsNode().boundsInRoot.height
        // Actual current native display/insets, not a reference pixel guess.
        // The blank editor must occupy its entire usable height, not the
        // temporary keyboard-resized composition observed in run 52465674854.
        return !ime.shown&&ime.availableHeight>0&&height>=ime.availableHeight-1f
    }
    private fun closeIme(scenario:ActivityScenario<NotesActivity>){
        try{
            node("editor-title").assertIsFocused()
            // Title focus can be visible before the OS keyboard transition.
            // Wait for the genuine IME instead of a one-shot inset check.
            screen.waitUntil(12000){nativeImeState(scenario).shown}
            val command=inst.uiAutomation.executeShellCommand("input keyevent 4")
            ParcelFileDescriptor.AutoCloseInputStream(command).use{it.readBytes()}
            var hiddenSince=0L
            // Keyboard window and native inset must be absent continuously
            // while the full writing viewport returns. Keep focus/caret;
            // never hide by tapping a different control or freezing frames.
            screen.waitUntil(15000){
                val ready=runCatching{fullBlankEditorViewport(scenario)}.getOrDefault(false)
                val now=SystemClock.uptimeMillis()
                if(!ready){hiddenSince=0L;false}else{
                    if(hiddenSince==0L)hiddenSince=now
                    now-hiddenSince>=500L
                }
            }
            screen.waitForIdle()
            node("editor-title").assertIsFocused()
        }catch(failure:Throwable){
            diagnostic("09-ime-settle",scenario,failure.toString())
            throw failure
        }
    }
    private fun target(id:String,minDp:Float=48f){
        await(id)
        val b=node(id).fetchSemanticsNode().boundsInRoot
        val density=ctx.resources.displayMetrics.density
        assertTrue("$id width ${b.width/density}dp below $minDp",b.width/density>=minDp-.02f)
        assertTrue("$id height ${b.height/density}dp below $minDp",b.height/density>=minDp-.02f)
    }
    private data class NativeBars(val statusVisible:Boolean,val statusTop:Int,val navigationVisible:Boolean,val navigationExtent:Int)
    private fun nativeBars(scenario:ActivityScenario<NotesActivity>):NativeBars{
        var result:NativeBars?=null
        scenario.onActivity{activity->
            val insets=requireNotNull(activity.window.decorView.rootWindowInsets)
            val status=android.view.WindowInsets.Type.statusBars()
            val navigation=android.view.WindowInsets.Type.navigationBars()
            val nav=insets.getInsets(navigation)
            result=NativeBars(insets.isVisible(status),insets.getInsets(status).top,insets.isVisible(navigation),
                nav.left+nav.top+nav.right+nav.bottom)
        }
        return requireNotNull(result)
    }
    /** A scroll-clipped label/control is not fully visible. Compare the actual
     * measured layout size against its clipped native Compose bounds; never
     * scroll the inspector/rail to satisfy simultaneous reference visibility. */
    private fun fullyVisible(control:SemanticsNodeInteraction,description:String):androidx.compose.ui.semantics.SemanticsNode{
        control.assertIsDisplayed()
        val actual=control.fetchSemanticsNode()
        val b=actual.boundsInRoot
        assertTrue("$description is clipped: measured ${actual.size.width}×${actual.size.height}, visible ${b.width}×${b.height}",
            actual.size.width>0&&actual.size.height>0&&b.width>=actual.size.width-1f&&b.height>=actual.size.height-1f)
        return actual
    }
    private fun actualLayersReferenceViewport(scenario:ActivityScenario<NotesActivity>){
        val bars=nativeBars(scenario)
        assertTrue("Paper Layers must hide only the real status bar while retaining real navigation: $bars",
            !bars.statusVisible&&bars.statusTop==0&&bars.navigationVisible&&bars.navigationExtent>0)
        val expected=listOf(204 to "Red sail",203 to "Boat",202 to "Riverbank",201 to "Sky")
        for((n,label) in expected){
            fullyVisible(node("advanced-layer-"+uuid(n)),label+" row")
            fullyVisible(screen.onNodeWithText(label,useUnmergedTree=true),label+" label")
        }
        val rail=node("advanced-layers-rail-layers")
        rail.assertIsSelected()
        val tool=fullyVisible(rail,"Selected Layers tool")
        val slider=node("advanced-layer-opacity")
        slider.assert(SemanticsMatcher.keyIsDefined(SemanticsActions.SetProgress))
        val opacity=fullyVisible(slider,"Opacity slider")
        val density=ctx.resources.displayMetrics.density
        for((description,bounds) in listOf("Layers tool" to tool.boundsInRoot,"Opacity slider" to opacity.boundsInRoot)){
            assertTrue("$description width ${bounds.width/density}dp below 48",bounds.width/density>=47.98f)
            assertTrue("$description height ${bounds.height/density}dp below 48",bounds.height/density>=47.98f)
        }
        val progress=opacity.config[SemanticsProperties.ProgressBarRangeInfo]
        assertEquals("Actual normalized opacity range start",0f,progress.range.start,.0001f)
        assertEquals("Actual normalized opacity range end",1f,progress.range.endInclusive,.0001f)
        assertEquals("Actual fixture opacity",.91f,progress.current,.0001f)
        node("advanced-drawing-undo").assertIsEnabled()
        node("advanced-drawing-redo").assertIsNotEnabled()
    }
    private fun awaitActualSelectedOpacity(scenario:ActivityScenario<NotesActivity>,value:Float){
        screen.waitUntil(10000){
            var changed=false
            scenario.onActivity{activity->
                val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                val document=m.drawingSession?.engine?.document
                val layer=document?.activeFrame?.layers?.single{it.id==uuid(204)}
                changed=document?.activeLayerId==uuid(204)&&layer!=null&&kotlin.math.abs(layer.opacity-value.toDouble())<.0001
            }
            changed&&runCatching{
                kotlin.math.abs(node("advanced-layer-opacity").fetchSemanticsNode().config[SemanticsProperties.ProgressBarRangeInfo].current-value)<.0001f
            }.getOrDefault(false)
        }
    }
    private fun setActualSelectedOpacity(scenario:ActivityScenario<NotesActivity>,value:Float){
        target("advanced-layer-opacity")
        node("advanced-layer-opacity").performSemanticsAction(SemanticsActions.SetProgress){set->
            assertTrue("Opacity accessibility action must change selected layer",set(value))
        }
        awaitActualSelectedOpacity(scenario,value)
    }
    private fun switchMode(scenario:ActivityScenario<NotesActivity>,mode:GrapseeAppearanceMode){
        scenario.onActivity { activity->
            val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
            model.setAppearanceMode(mode)
            assertEquals(mode,model.appearanceMode)
        }
        screen.waitForIdle()
    }
    private fun orientation(expected:Int,scenario:ActivityScenario<NotesActivity>){
        screen.waitUntil(30000){
            var matched=false
            runCatching{scenario.onActivity{matched=it.resources.configuration.orientation==expected}}
            matched
        }
    }
    private data class WindowOwnership(val owned:Boolean,val detail:String)
    /** Activity focus + real target-owned active/focused application window.
     * The accessibility root can be null or the status bar until the
     * UiAutomation connection receives its first window state event.
     * Never accept another application's foreground or an unfocused activity. */
    private fun windowOwnership(scenario:ActivityScenario<NotesActivity>):WindowOwnership {
        var actualPackage="<no activity>";var focus=false;var shown=false
        scenario.onActivity{activity->
            actualPackage=activity.packageName
            focus=activity.hasWindowFocus()
            shown=activity.window.decorView.isShown
        }
        val ui=inst.uiAutomation
        val rootOwner=runCatching{ui.rootInActiveWindow?.packageName?.toString()}.getOrNull()
        val windows=runCatching{ui.windows.orEmpty()}.getOrDefault(emptyList())
        val states=windows.map{win->
            val pkg=runCatching{win.root?.packageName?.toString()}.getOrNull()
            val isApplication=win.type==android.view.accessibility.AccessibilityWindowInfo.TYPE_APPLICATION
            val correct=pkg==ctx.packageName && isApplication && (win.isActive||win.isFocused)
            correct to "id=${win.id},type=${win.type},package=${pkg ?: "<null>"},active=${win.isActive},focused=${win.isFocused}"
        }
        val appOwnsWindow=actualPackage==ctx.packageName && focus && shown &&
            (rootOwner==ctx.packageName || states.any{it.first})
        return WindowOwnership(appOwnsWindow,"expected=${ctx.packageName},activity=$actualPackage,activityFocus=$focus,viewShown=$shown,activeRoot=${rootOwner ?: "<null>"},windows=[${states.joinToString("; "){it.second}}]")
    }
    /** Hosted run 52459658322 exposed an OS-owned Pixel Launcher ANR,
     * not a Grapsee Notes ANR. Only this exact foreign system dialog may
     * be dismissed, once per fresh disposable AVD. Preserve the raw
     * blocking overlay separately, and still require real activity focus. */
    private fun recoverConfirmedLauncherAnr(id:String):Boolean {
        val ui=inst.uiAutomation
        // Only the explicitly provisioned disposable CI AVD, never a
        // physical/local test phone, may use this infrastructure recovery.
        if(InstrumentationRegistry.getArguments().getString("paperDisposableAvd")!="true")return false
        val emulator=ParcelFileDescriptor.AutoCloseInputStream(
            ui.executeShellCommand("getprop ro.kernel.qemu")
        ).use{it.bufferedReader().readText().trim()}=="1"
        if(!emulator)return false
        val root=ui.rootInActiveWindow ?: return false
        if(root.packageName?.toString()!="android")return false
        val title="Pixel Launcher isn't responding"
        if(root.findAccessibilityNodeInfosByText(title).none{it.text?.toString()==title})return false
        val close=root.findAccessibilityNodeInfosByText("Close app").firstOrNull{it.text?.toString()=="Close app"} ?: return false
        var actionable:android.view.accessibility.AccessibilityNodeInfo?=close
        repeat(4){
            val candidate=actionable ?: return false
            if(candidate.packageName?.toString()!="android")return false
            if(candidate.isClickable){
                // Marker is in shell-owned space on the wiped runner AVD.
                // A later theme/test process must not hide a second ANR.
                val acquired=ParcelFileDescriptor.AutoCloseInputStream(
                    ui.executeShellCommand("mkdir /data/local/tmp/grapsee-paper-launcher-anr-recovered 2>/dev/null && echo recovered-once")
                ).use{it.bufferedReader().readText().trim()}=="recovered-once"
                if(!acquired)return false
                ui.takeScreenshot()?.let{diagnostic->
                    try{File(dir,"diagnostic-$id-pixel-launcher-anr.png").outputStream().use{
                        diagnostic.compress(Bitmap.CompressFormat.PNG,100,it)
                    }}finally{diagnostic.recycle()}
                }
                val clicked=candidate.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK)
                android.util.Log.w("PaperPhase1Capture","Exact foreign Pixel Launcher ANR; once-only OS Close app action=$clicked")
                return clicked
            }
            actionable=candidate.parent
        }
        return false
    }
    /** Validate unique route + expected fixture from the live model and
     * actual Compose semantics immediately surrounding each native capture.
     * Earlier assertions are insufficient: hosted run 52461331234 revealed
     * Dark captures of a stale prior compositor buffer. */
    private fun expectedScreen(id:String,scenario:ActivityScenario<NotesActivity>):WindowOwnership {
        return try{
            scenario.onActivity{activity->
                val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                assertTrue("Notebook must be readable and settled",m.readable&&!m.busy)
                val requested=InstrumentationRegistry.getArguments().getString("paperTheme")
                val night=(activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES
                assertEquals("Actual OS appearance",requested=="Dark",night)
                when(id){
                    "01"->{
                        assertTrue(!m.foldersOpen&&m.expandedDestination==null&&m.draft==null&&m.drawingSession==null)
                        assertEquals(24,m.notes.size)
                        assertTrue(m.notes.single{it.id==uuid(2)}.pinned&&m.notes.single{it.id==uuid(3)}.pinned)
                    }
                    "02"->{
                        assertTrue(m.foldersOpen&&m.activeFolder==null&&m.draft==null&&m.drawingSession==null)
                        assertEquals(24,m.notes.size);assertEquals(6,m.folders.size)
                    }
                    "09"->{
                        val d=requireNotNull(m.draft)
                        assertTrue(d.original==null&&!d.checklist&&d.title.isEmpty()&&d.body.isEmpty()&&m.drawingSession==null)
                    }
                    "11.06"->{
                        val engine=requireNotNull(m.drawingSession).engine
                        val d=engine.document
                        assertTrue("Real Undo must be enabled and Redo disabled in reference state",engine.canUndo&&!engine.canRedo)
                        assertEquals(uuid(200),d.id)
                        assertEquals(uuid(204),d.activeLayerId)
                        assertEquals(listOf(201,202,203,204).map(::uuid).toSet(),d.activeFrame.layers.map{it.id}.toSet())
                        val selected=d.activeFrame.layers.single{it.id==uuid(204)}
                        assertEquals(.91,selected.opacity,.0001)
                        assertEquals("normal",selected.blendMode);assertTrue(selected.visible)
                        assertTrue(d.activeFrame.layers.single{it.id==uuid(201)}.locked)
                    }
                    else->error("Unknown Phase 1 capture route")
                }
            }
            val keys=listOf("home-new-note","folders-heading","note-editor","advanced-drawing-save")
            val marker=when(id){"01"->keys[0];"02"->keys[1];"09"->keys[2];else->keys[3]}
            node(marker).assertExists()
            keys.filter{it!=marker}.forEach{node(it).assertDoesNotExist()}
            when(id){
                "01"->{
                    node("tab-notes").assertIsSelected()
                    for(number in listOf(2,3,4,5))node("home-note-"+uuid(number)).assertExists()
                    screen.onNodeWithText("Opening notebook…",useUnmergedTree=true).assertDoesNotExist()
                }
                "02"->{
                    node("tab-folders").assertIsSelected()
                    for(name in listOf("work","personal","journal","ideas","study","travel"))node("paper-folder-"+name).assertExists()
                    screen.onNodeWithText("6 folders · 24 notes").assertExists()
                    screen.onNodeWithText("Opening notebook…",useUnmergedTree=true).assertDoesNotExist()
                }
                "09"->{
                    node("editor-title").assertExists();node("editor-title").assertIsFocused()
                    node("editor-body").assertExists();node("editor-save").assertExists()
                    val ime=nativeImeState(scenario)
                    assertTrue("Native IME must be absent with full blank editor viewport: $ime",fullBlankEditorViewport(scenario))
                }
                "11.06"->{
                    for(number in listOf(201,202,203,204))node("advanced-layer-"+uuid(number)).assertExists()
                    node("advanced-layer-"+uuid(204)).assertIsSelected()
                    actualLayersReferenceViewport(scenario)
                }
            }
            WindowOwnership(true,"route/fixture/appearance confirmed: $id")
        }catch(failure:Throwable){
            WindowOwnership(false,"route/fixture/appearance mismatch: $id, ${failure.message}")
        }
    }
    /** Await two actual hardware-rendered frame submissions after semantics
     * are settled. Frame-commit callbacks are available on this API35 AVD.
     * They are not screenshots; the following capture remains UiAutomation's
     * real entire display. Never use a recreated/offscreen renderer. */
    private fun settleDisplayedFrame(scenario:ActivityScenario<NotesActivity>):Boolean{
        if(android.os.Build.VERSION.SDK_INT<29)return false
        repeat(2){
            val commit=java.util.concurrent.CountDownLatch(1)
            var registered=false
            scenario.onActivity{activity->
                val view=activity.window.decorView
                if(view.isHardwareAccelerated&&view.isShown&&view.hasWindowFocus()){
                    view.viewTreeObserver.registerFrameCommitCallback{commit.countDown()}
                    registered=true
                    view.postInvalidateOnAnimation()
                }
            }
            if(!registered||!commit.await(3,java.util.concurrent.TimeUnit.SECONDS))return false
        }
        // Submitted is not yet displayed. Allow the genuine compositor to
        // present the committed frame before taking a full-screen capture.
        SystemClock.sleep(250)
        return true
    }
    private fun diagnostic(id:String,scenario:ActivityScenario<NotesActivity>,reason:String){
        assertTrue(dir.isDirectory||dir.mkdirs())
        var detail=""
        runCatching{scenario.onActivity{activity->
            val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
            detail="page=${m.visiblePageStateKey},readable=${m.readable},busy=${m.busy},notes=${m.notes.size},draft=${m.draft?.draftId},drawing=${m.drawingSession?.engine?.document?.id},error=${m.error},activity=${System.identityHashCode(activity)},model=${System.identityHashCode(m)},lifecycle=${activity.lifecycle.currentState},focus=${activity.hasWindowFocus()},orientation=${activity.resources.configuration.orientation},clockAutoAdvance=${screen.mainClock.autoAdvance}"
        }}
        val ime=runCatching{nativeImeState(scenario).toString()}.getOrDefault("native IME state unavailable")
        File(dir,"diagnostic-$id.txt").writeText("DIAGNOSTIC ONLY; NO CANONICAL CAPTURE\n"+reason+"\n"+detail+"\nIME=$ime\n"+
            runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=50)}.getOrDefault("Compose hierarchy unavailable"))
        inst.uiAutomation.takeScreenshot()?.let{picture->
            try{File(dir,"diagnostic-$id.png").outputStream().use{picture.compress(Bitmap.CompressFormat.PNG,100,it)}}
            finally{picture.recycle()}
        }
    }
    private fun fixtureDrawingFromDisk():DrawingDocument{
        val attachment=Notebook(file).snapshot().notes.single{it.id==uuid(2)}.attachments.single{it.id==uuid(200)}
        val data=requireNotNull(ctx.contentResolver.openInputStream(android.net.Uri.parse(attachment.uri))).use{it.readBytes()}
        assertEquals(attachment.size,data.size.toLong())
        val drawing=requireNotNull(decodeDrawingNoteAttachment(attachment,data))
        assertEquals(uuid(200),drawing.id)
        assertEquals(listOf(201,202,203,204).map(::uuid).toSet(),drawing.activeFrame.layers.map{it.id}.toSet())
        return drawing
    }
    private fun recordDrawingRoute(scenario:ActivityScenario<NotesActivity>,event:String):NotesModel{
        var live:NotesModel?=null;var trace=""
        scenario.onActivity{activity->
            val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
            live=m
            trace="$event activity=${System.identityHashCode(activity)} model=${System.identityHashCode(m)} lifecycle=${activity.lifecycle.currentState} focus=${activity.hasWindowFocus()} orientation=${activity.resources.configuration.orientation} page=${m.visiblePageStateKey} drawing=${m.drawingSession?.engine?.document?.id} error=${m.error}"
        }
        assertTrue(dir.isDirectory||dir.mkdirs())
        File(dir,"diagnostic-drawing-route-trace.txt").appendText(trace+"\n")
        android.util.Log.i("PaperPhase1DrawingRoute",trace)
        return requireNotNull(live)
    }
    private fun returnSavedReaderToHome(scenario:ActivityScenario<NotesActivity>,saved:Note){
        try{
            screen.waitUntil(25000){
                var settled=false
                scenario.onActivity{activity->
                    val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                    settled=m.readable&&!m.busy&&m.draft==null&&m.drawingSession==null
                }
                settled&&(visible("home-new-note")||visible("expanded-detail"))
            }
            if(visible("expanded-detail")){
                scenario.onActivity{activity->
                    val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                    assertEquals(ExpandedDestination.Detail(saved.id),m.expandedDestination)
                }
                screen.onNode(hasText(saved.title) and hasAnyAncestor(hasTestTag("expanded-detail")),useUnmergedTree=true).assertIsDisplayed()
                target("paper-page-back");screen.onNodeWithTag("paper-page-back",useUnmergedTree=false).assertContentDescriptionEquals("Back")
                tap("paper-page-back")
            }
            await("home-new-note")
            node("tab-notes").assertIsSelected()
            node("expanded-detail").assertDoesNotExist()
        }catch(failure:Throwable){
            diagnostic("saved-reader-back",scenario,failure.toString())
            throw failure
        }
    }
    private fun returnedToFixtureDetail(scenario:ActivityScenario<NotesActivity>){
        await("expanded-detail")
        awaitExists("detail-drawing-"+uuid(200))
        scenario.onActivity{activity->
            val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
            assertTrue(m.readable&&m.draft==null&&m.drawingSession==null)
            assertEquals(ExpandedDestination.Detail(uuid(2)),m.expandedDestination)
        }
        node("drawing-canvas").assertDoesNotExist()
        recordDrawingRoute(scenario,"Returned to original Note Details")
    }
    private fun openFixtureDrawing(scenario:ActivityScenario<NotesActivity>){
        try{
            assertTrue("Compose clock must be active and auto-advancing",screen.mainClock.autoAdvance)
            returnedToFixtureDetail(scenario)
            val originalModel=recordDrawingRoute(scenario,"Before actual GDRAW tile tap")
            val drawing=fixtureDrawingFromDisk()
            // Baseline native DrawingStudioJourneyTest.reopen scrolls the
            // actual attachment tile into view before its real touch input.
            val tileId="detail-drawing-"+uuid(200)
            awaitExists(tileId)
            val tile=node(tileId)
            tile.performScrollTo();await(tileId)
            tile.performTouchInput{click()}
            // Distinguish actual async document load from UI presentation.
            // Never set the model or route directly in the native test.
            screen.waitUntil(25000){
                var loaded=false
                scenario.onActivity{activity->
                    val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                    assertSame("The same live Activity-scoped model must own the open",originalModel,m)
                    loaded=m.drawingSession?.engine?.document?.id==drawing.id&&!m.busy
                }
                loaded
            }
            assertSame(originalModel,recordDrawingRoute(scenario,"Actual document loaded"))
            assertTrue("Compose clock must remain active",screen.mainClock.autoAdvance)
            screen.waitForIdle()
            assertTrue("The actual focused drawing route must submit frames",settleDisplayedFrame(scenario))
            await("drawing-canvas")
            node("expanded-detail").assertDoesNotExist()
            scenario.onActivity{activity->
                val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                assertSame(originalModel,m)
                assertTrue(activity.lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.RESUMED))
                val live=requireNotNull(m.drawingSession).engine.document
                assertEquals(drawing.id,live.id)
                assertEquals(drawing.activeFrame.layers,live.activeFrame.layers)
            }
            recordDrawingRoute(scenario,"Actual drawing canvas presented")
        }catch(failure:Throwable){
            diagnostic("drawing-open",scenario,failure.toString())
            throw failure
        }
    }
    private fun capture(id:String,scenario:ActivityScenario<NotesActivity>){
        screen.waitForIdle()
        val ui=inst.uiAutomation
        // Enable access to the actual interactive window list, not a fake
        // screenshot overlay or a synthetic app root. Do not change app UI.
        val info=ui.serviceInfo
        info.flags=info.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS
        ui.setServiceInfo(info)
        assertTrue(dir.isDirectory||dir.mkdirs())
        val history=mutableListOf<String>()
        var previousDiagnostic:String?=null
        val deadline=SystemClock.uptimeMillis()+20000
        fun record(phase:String,state:WindowOwnership){
            val detail="$phase: owned=${state.owned} ${state.detail}"
            if(detail!=previousDiagnostic){
                history.add(detail);previousDiagnostic=detail
                android.util.Log.i("PaperPhase1Capture","$id $detail")
            }
        }
        while(SystemClock.uptimeMillis()<deadline){
            val before=windowOwnership(scenario);record("before",before)
            if(!before.owned&&recoverConfirmedLauncherAnr(id)){
                history.add("Recovered exact Android-owned Pixel Launcher ANR; diagnostic only")
                SystemClock.sleep(350)
                continue
            }
            if(before.owned){
                val routeBefore=expectedScreen(id,scenario);record("route-before",routeBefore)
                if(!routeBefore.owned||!settleDisplayedFrame(scenario)){
                    history.add("Route or genuine display frame not yet settled")
                    SystemClock.sleep(180);continue
                }
                val finalBefore=windowOwnership(scenario);record("display-before",finalBefore)
                val finalRoute=expectedScreen(id,scenario);record("display-route-before",finalRoute)
                if(!finalBefore.owned||!finalRoute.owned)continue
                var candidate=ui.takeScreenshot()
                // Static portrait screens must also produce two identical
                // entire real display frames. No status-bar mask or crop.
                // The editor's approved animated caret is not frozen.
                if(candidate!=null&&id in listOf("01","02")){
                    SystemClock.sleep(250)
                    val next=ui.takeScreenshot()
                    val stable=next!=null&&candidate.sameAs(next)
                    candidate.recycle();candidate=next
                    if(!stable){candidate?.recycle();history.add("Static route actual frames still changing");continue}
                    history.add("Two full native static-route screenshots matched")
                }
                val after=windowOwnership(scenario);record("after",after)
                val routeAfter=expectedScreen(id,scenario);record("route-after",routeAfter)
                val frame=candidate
                if(frame!=null){
                    try {
                        val orientationOK=(frame.width>frame.height)==(id=="11.06")
                        val layersViewportOK=id!="11.06"||(frame.width==1980&&frame.height==891)
                        if(after.owned&&routeAfter.owned&&orientationOK&&layersViewportOK){
                            val hierarchy=screen.onRoot(useUnmergedTree=true).printToString(maxDepth=50)
                            val output=File(dir,"paper-$id.png")
                            assertFalse(output.exists())
                            output.outputStream().use{assertTrue(frame.compress(Bitmap.CompressFormat.PNG,100,it))}
                            File(dir,"paper-$id-hierarchy.txt").writeText("screen=$id\n"+history.joinToString("\n")+"\n"+hierarchy)
                            return
                        }
                        if(!orientationOK||!layersViewportOK)history.add("Wrong native rotation/reference viewport: ${frame.width}×${frame.height}")
                    }finally{frame.recycle()}
                }
            }
            SystemClock.sleep(180)
        }
        // Diagnostic only. It is deliberately named outside the canonical
        // paper-<id>.png matrix, so it can never be counted as an accepted
        // reference capture. It may show an unexpected Android system window.
        val failure=windowOwnership(scenario);record("deadline",failure)
        File(dir,"diagnostic-$id-window.txt").writeText("NO CANONICAL CAPTURE\n"+history.joinToString("\n")+"\n"+
            runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=50)}.getOrDefault("Compose hierarchy unavailable"))
        ui.takeScreenshot()?.let{diagnostic->
            try{File(dir,"diagnostic-$id-window.png").outputStream().use{diagnostic.compress(Bitmap.CompressFormat.PNG,100,it)}}
            finally{diagnostic.recycle()}
        }
        fail("Application must own active window both before and after the real screenshot; bounded capture did not meet ownership/route/fixture/display/orientation: ${failure.detail}")
    }

    private fun scene():DrawingDocument {
        val bytes=inst.context.assets.open("paper-phase1-scene.jpg").use{it.readBytes()}
        val opts=android.graphics.BitmapFactory.Options().apply{inJustDecodeBounds=true}
        android.graphics.BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts)
        val art=DrawingObject(id=uuid(211),kind="image",toolId="import.image",
            points=listOf(DrawingPoint(0.0,0.0),DrawingPoint(1.0,1.0)),
            imageBase64=android.util.Base64.encodeToString(bytes,android.util.Base64.NO_WRAP),
            advancedAssetName="Imported flattened sample",advancedAssetKind="jpeg")
        fun mark(id:Int,color:String,a:DrawingPoint,b:DrawingPoint)=
            DrawingObject(id=uuid(id),kind="stroke",toolId="pencil.graphite",points=listOf(a,b),color=color,size=10.0)
        // Actual art-only imported raster, NOT the original layered artwork.
        // Three independent editable overlays are intentional non-match pixels.
        val layers=listOf(
            DrawingLayer(id=uuid(201),name="Sky",locked=true,objects=listOf(art)),
            DrawingLayer(id=uuid(202),name="Riverbank",objects=listOf(mark(212,"#A5C170",DrawingPoint(.11,.57),DrawingPoint(.19,.56)))),
            DrawingLayer(id=uuid(203),name="Boat",objects=listOf(mark(213,"#D8A44B",DrawingPoint(.44,.77),DrawingPoint(.58,.77)))),
            DrawingLayer(id=uuid(204),name="Red sail",opacity=.91,objects=listOf(mark(214,"#D94F27",DrawingPoint(.45,.43),DrawingPoint(.53,.49))))
        )
        val frame=DrawingFrame(id=uuid(220),layers=layers)
        return DrawingDocument(id=uuid(200),title="Paper Phase 1 riverboat",width=opts.outWidth,height=opts.outHeight,background="#FFFFFF",
            frames=listOf(frame),activeLayerId=layers.last().id,paperTexture=false).also{assertTrue(it.isValid())}
    }
    private fun seed(theme:String):NotebookSnapshot {
        // Fail closed rather than touching an existing notebook on any device.
        assertTrue("Explicit synthetic fixture required",theme in listOf("Light","Dark"))
        assertFalse("Fixture only accepts a fresh disposable app",java.nio.file.Files.exists(file))
        assertFalse("No saved user draft may exist",File(ctx.filesDir,"saved-editor-draft.json").exists())
        assertFalse("No pending user handoff may exist",File(ctx.filesDir,"handoff-editor-draft.json").exists())
        val specs=listOf("Work" to 6,"Personal" to 5,"Journal" to 3,"Ideas" to 4,"Study" to 4,"Travel" to 2)
        val folders=JSONArray()
        specs.forEachIndexed{i,(name,_)->folders.put(JSONObject().put("id",name.lowercase()).put("name",name).put("art",i))}
        // Supported v2 empty container, followed by the real atomic notebook writer.
        java.nio.file.Files.write(file,JSONObject().put("version",2).put("notes",JSONArray()).put("folders",folders).toString().toByteArray(),
            java.nio.file.StandardOpenOption.CREATE_NEW)
        val appearance=ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE)
        check(appearance.edit().putString("style","paper").putString("mode","system").commit())
        check(ctx.getSharedPreferences("paper-profile",Context.MODE_PRIVATE).edit().putString("display-name","Arafat").commit())
        var nextId=2
        var stamp=0L
        val book=Notebook(file,newId={uuid(nextId)},now={stamp})
        var current=book.snapshot()
        val today=LocalDate.now()
        fun timestamp(daysBack:Long,hour:Int,min:Int)=today.minusDays(daysBack).atTime(hour,min).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        val doc=scene()
        val bytes=drawingDocumentBytes(doc)
        val media=File(File(ctx.filesDir,"editor-media").apply{mkdirs()},uuid(200)+".gdraw")
        media.writeBytes(bytes)
        val uri=FileProvider.getUriForFile(ctx,ctx.packageName+".editorfiles",media)
        val attach=NoteAttachment(doc.id,drawingAttachmentName(doc.title),drawingAttachmentMime,bytes.size.toLong(),uri.toString())
        fun add(id:Int,title:String,body:String,folder:String,time:Long,pinned:Boolean=false,attachments:List<NoteAttachment> = emptyList()){
            nextId=id;stamp=time
            current=book.saveSnapshot(current,null,title,body,folder,newPinned=pinned,newAttachments=attachments)
        }
        add(2,"Product Roadmap","Milestones","work",timestamp(0,20,24),true,listOf(attach))
        add(3,"Meeting Notes","Follow-up","work",timestamp(0,15,10),true)
        add(4,"Ideas & Experiments","New ideas","ideas",timestamp(1,23,46))
        add(5,"Weekend Plans","Plans","personal",timestamp(1,18,30))
        var i=100
        specs.forEach{(name,n)->
            val key=name.lowercase()
            for (index in current.notes.count{it.folderId==key} until n) {
                add(i++, "$name notebook ${index+1}","Synthetic comparison content",key,timestamp(8,12,index))
            }
        }
        assertEquals(24,current.notes.size)
        assertEquals(6,current.folders.size)
        return current
    }
    /** Actual un-cropped Popup component raster from the native app window.
     * It is a separate color/action assertion, never a reference-frame image.
     * Both active appearance modes must display their real Paper palette. */
    private fun verifyActualPaperMenu(scenario:ActivityScenario<NotesActivity>,theme:String,id:String,labels:List<String>){
        try{
            val menu=node("paper-popup-menu")
            await("paper-popup-menu")
            fullyVisible(menu,id+" native Popup surface")
            for(label in labels){
                val actual=screen.onNode(hasText(label) and hasAnyAncestor(hasTestTag("paper-popup-menu")),useUnmergedTree=true)
                fullyVisible(actual,id+" actual menu label "+label)
            }
            screen.waitForIdle()
            val raw=menu.captureToImage().asAndroidBitmap()
            val image=if(raw.config==Bitmap.Config.HARDWARE)requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false)) else raw
            try{
                val surface=if(theme=="Dark")0xff1c1b30.toInt() else 0xffffffff.toInt()
                val foreground=if(theme=="Dark")0xfff9f7ff.toInt() else 0xff181434.toInt()
                fun near(a:Int,b:Int)=
                    kotlin.math.abs((a shr 16 and 255)-(b shr 16 and 255))<=4&&
                    kotlin.math.abs((a shr 8 and 255)-(b shr 8 and 255))<=4&&
                    kotlin.math.abs((a and 255)-(b and 255))<=4
                fun luminance(rgb:Int):Double{
                    fun linear(v:Int):Double{
                        val n=v/255.0
                        return if(n<=.04045)n/12.92 else Math.pow((n+.055)/1.055,2.4)
                    }
                    return .2126*linear(rgb shr 16 and 255)+.7152*linear(rgb shr 8 and 255)+.0722*linear(rgb and 255)
                }
                val pixels=IntArray(image.width*image.height)
                image.getPixels(pixels,0,image.width,0,0,image.width,image.height)
                val surfaceCount=pixels.count{near(it,surface)}
                val foregroundCount=pixels.count{near(it,foreground)}
                val contrast=(maxOf(luminance(surface),luminance(foreground))+.05)/(minOf(luminance(surface),luminance(foreground))+.05)
                assertTrue("Actual $theme $id popup surface did not render active Paper color: $surfaceCount/${pixels.size}",surfaceCount>pixels.size*.25)
                assertTrue("Actual $theme $id popup text did not render active Paper foreground: $foregroundCount pixels",foregroundCount>15)
                assertTrue("Actual expected visible native popup pigments must meet text contrast",contrast>=4.5)
                assertTrue(dir.isDirectory||dir.mkdirs())
                File(dir,"diagnostic-popup-"+id+"-palette.txt").writeText(
                    "NONCANONICAL actual native Popup raster: theme="+theme+", labels="+labels+
                        ", surface="+surfaceCount+"/"+pixels.size+", foreground="+foregroundCount+
                        ", WCAG contrast of the visible matched pigments="+contrast+"\n")
            }finally{if(image!==raw)image.recycle()}
            diagnostic("popup-"+id,scenario,"Passing actual Paper native popup color/visibility; not a canonical reference capture.")
        }catch(failure:Throwable){
            diagnostic("popup-"+id,scenario,failure.toString());throw failure
        }
    }
    private fun verifyActualPaperCreatePage(scenario:ActivityScenario<NotesActivity>,theme:String){
        try{
            await("paper-create");scenario.onActivity{a->
                val m=androidx.lifecycle.ViewModelProvider(a)[NotesModel::class.java]
                assertEquals(ExpandedDestination.Create,m.expandedDestination)
                assertNull(m.draft);assertNull(m.drawingSession)
            }
            val tiles=listOf("paper-create-note","paper-create-checklist","paper-create-scan","paper-create-draw",
                "paper-create-template","paper-create-folder","paper-create-tag","paper-create-close")
            tiles.forEach{target(it);fullyVisible(node(it),"Actual Create native target "+it)}
            val root=node("paper-create");fullyVisible(root,"Actual dedicated Create viewport")
            screen.waitForIdle();val raw=root.captureToImage().asAndroidBitmap()
            val image=if(raw.config==Bitmap.Config.HARDWARE)requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false))else raw
            try{
                val background=if(theme=="Dark")0xff121121.toInt()else 0xfffefaf7.toInt()
                val foreground=if(theme=="Dark")0xfff9f7ff.toInt()else 0xff181434.toInt()
                fun near(a:Int,b:Int)=listOf(16,8,0).all{shift->kotlin.math.abs((a shr shift and 255)-(b shr shift and 255))<=4}
                val pixels=IntArray(image.width*image.height);image.getPixels(pixels,0,image.width,0,0,image.width,image.height)
                val bg=pixels.count{near(it,background)};val fg=pixels.count{near(it,foreground)}
                assertTrue("Actual $theme Create uses active Paper background",bg>pixels.size*.25)
                assertTrue("Actual $theme Create text uses active Paper foreground",fg>15)
                File(dir,"diagnostic-create-page-palette.txt").writeText("Actual dedicated Create native pixels, not a reference capture; background=$bg, foreground=$fg, all 7 real actions and close.")
            }finally{if(image!==raw)image.recycle()}
            diagnostic("create-page",scenario,"Actual app-owned Create destination and visible actions/palette")
            tap("paper-create-close");await("home-new-note");node("tab-notes").assertIsSelected()
        }catch(t:Throwable){diagnostic("create-page",scenario,t.toString());throw t}
    }
    private fun dismissActualPopup(){
        ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
        screen.waitUntil(10000){screen.onAllNodesWithTag("paper-popup-menu",useUnmergedTree=true).fetchSemanticsNodes().isEmpty()}
    }
    @Test fun testNativePaperReferenceJourney(){
        val theme=requireNotNull(InstrumentationRegistry.getArguments().getString("paperTheme"))
        val before=seed(theme)
        ActivityScenario.launch(NotesActivity::class.java).use{scenario->
            await("home-new-note")
            // Quick actions and greeting appear before the model's actual
            // Dispatchers.IO notebook reload. Wait for the exact persisted
            // synthetic IDs; never reseed or skip the real UI assertions.
            try{
                screen.waitUntil(25000){
                    var ready=false
                    scenario.onActivity{activity->
                        val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                        ready=model.readable&&!model.busy&&model.notes.map{it.id}.toSet()==before.notes.map{it.id}.toSet()
                    }
                    ready
                }
                for(number in listOf(2,3,4,5))await("home-note-"+uuid(number))
            }catch(failure:Throwable){
                assertTrue(dir.isDirectory||dir.mkdirs())
                var status=""
                scenario.onActivity{activity->
                    val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                    status="readable=${model.readable},busy=${model.busy},notes=${model.notes.size},error=${model.error}"
                }
                File(dir,"diagnostic-01-fixture-load.txt").writeText(status+"\n"+
                    runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=50)}.getOrDefault("Compose hierarchy unavailable"))
                inst.uiAutomation.takeScreenshot()?.let{diagnostic->
                    try{File(dir,"diagnostic-01-fixture-load.png").outputStream().use{diagnostic.compress(Bitmap.CompressFormat.PNG,100,it)}}
                    finally{diagnostic.recycle()}
                }
                throw failure
            }
            screen.onNodeWithText("Hello, Arafat").assertExists()
            screen.onNodeWithText("Product Roadmap").assertExists()
            screen.onNodeWithText("Meeting Notes").assertExists()
            screen.onNodeWithText("Ideas & Experiments").assertExists()
            screen.onNodeWithText("Weekend Plans").assertExists()
            assertEquals(1,screen.onAllNodesWithTag("nav-create",useUnmergedTree=true).fetchSemanticsNodes().size)
            capture("01",scenario)
            tap("nav-create")
            verifyActualPaperCreatePage(scenario,theme)
            await("home-new-note");node("tab-notes").assertIsSelected()
            target("home-new-note");target("home-checklist");target("home-scan");target("home-draw")
            target("nav-create");target("tab-folders")
            tap("tab-folders");await("folders-heading")
            screen.onNodeWithTag("tab-folders",useUnmergedTree=true).assertIsSelected()
            screen.onNodeWithText("6 folders · 24 notes").assertExists()
            capture("02",scenario)
            // Genuine new global Search/local filter route renamed the
            // existing Folder options button. Use the full actual 48dp
            // native owner, with the real merged image accessibility label.
            val sort=node("paper-folders-sort")
            target("paper-folders-sort");fullyVisible(sort,"Actual Folder sort/find control")
            screen.onNodeWithTag("paper-folders-sort",useUnmergedTree=false).assertContentDescriptionEquals("Sort or find folders")
            sort.performTouchInput{click()}
            val folderOptions=listOf("Original order","Name","Find folders")
            verifyActualPaperMenu(scenario,theme,"folder-sort",folderOptions)
            fun actualFolderOption(label:String)=screen.onNode(hasClickAction() and hasAnyDescendant(hasText(label)) and
                hasAnyAncestor(hasTestTag("paper-popup-menu")),useUnmergedTree=true)
            for(label in folderOptions){
                val real=fullyVisible(actualFolderOption(label),"Actual clickable Folder option "+label).boundsInRoot
                val density=ctx.resources.displayMetrics.density
                assertTrue("Actual Folder option width "+label,real.width/density>=47.98f)
                assertTrue("Actual Folder option height "+label,real.height/density>=47.98f)
            }
            actualFolderOption("Original order").performTouchInput{click()}
            screen.waitUntil(10000){screen.onAllNodesWithTag("paper-popup-menu",useUnmergedTree=true).fetchSemanticsNodes().isEmpty()}
            await("folders-heading");node("tab-folders").assertIsSelected()
            target("paper-create-folder")
            switchMode(scenario,if(theme=="Light")GrapseeAppearanceMode.Dark else GrapseeAppearanceMode.Light)
            await("folders-heading");node("tab-folders").assertIsSelected()
            switchMode(scenario,GrapseeAppearanceMode.System)
            await("folders-heading");node("tab-folders").assertIsSelected()
            // Regression: folder tab remains selected after Activity recreation.
            scenario.recreate();await("folders-heading");node("tab-folders").assertIsSelected()
            tapText("Work")
            screen.waitUntil(20000){runCatching{screen.onAllNodesWithText("Product Roadmap").fetchSemanticsNodes().isNotEmpty()}.getOrDefault(false)}
            // Actual Back restores caller from legacy-styled Folder Details.
            ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
            await("paper-create-folder");node("tab-folders").assertIsSelected()
            tap("tab-notes");await("home-new-note")
            tap("home-new-note");await("editor-title");await("editor-save")
            tap("editor-title");closeIme(scenario);await("editor-title")
            capture("09",scenario)
            target("editor-save")
            // Exercise actual Save with native editing and persistence.
            node("editor-title").performTextReplacement("Paper Phase 1 persistence")
            node("editor-body").performTextReplacement("Synthetic note — বাংলা")
            switchMode(scenario,if(theme=="Light")GrapseeAppearanceMode.Dark else GrapseeAppearanceMode.Light)
            node("editor-title").assertTextContains("Paper Phase 1 persistence")
            node("editor-body").assertTextContains("Synthetic note — বাংলা")
            switchMode(scenario,GrapseeAppearanceMode.System)
            node("editor-body").assertTextContains("Synthetic note — বাংলা")
            tap("editor-save")
            screen.waitUntil(20000){runCatching{Notebook(file).snapshot().notes.any{it.title=="Paper Phase 1 persistence"&&it.body=="Synthetic note — বাংলা"}}.getOrDefault(false)}
            val saved=Notebook(file).snapshot().notes.single{it.title=="Paper Phase 1 persistence"}
            // Restart Activity, validate prior data retained and saved record opens.
            scenario.recreate()
            returnSavedReaderToHome(scenario,saved)
            tapText("Paper Phase 1 persistence")
            // Actual reader marks viewed metadata asynchronously. A visible
            // but disabled Edit control is not an actual editor transition.
            try{
                fun currentReaderReady():Boolean{
                    var ready=false
                    scenario.onActivity{a->val m=androidx.lifecycle.ViewModelProvider(a)[NotesModel::class.java]
                        ready=m.readable&&!m.busy&&m.expandedDestination==ExpandedDestination.Detail(saved.id)&&m.draft==null}
                    return ready
                }
                screen.waitUntil(25000){currentReaderReady()&&runCatching{node("detail-edit").assertIsEnabled();visible("detail-edit")}.getOrDefault(false)}
                diagnostic("saved-reader-real-edit-before",scenario,"Actual exact current saved note and real enabled Edit before one physical action.")
                screen.waitUntil(25000){currentReaderReady()&&runCatching{node("detail-edit").assertIsEnabled();visible("detail-edit")}.getOrDefault(false)}
                target("detail-edit");node("detail-edit").assertIsEnabled();tap("detail-edit")
                diagnostic("saved-reader-real-edit-tapped",scenario,"Actual physical Edit action, no synthetic editor route.")
                await("editor-title");await("editor-body")
                screen.waitUntil(25000){
                    var same=false
                    scenario.onActivity{a->val m=androidx.lifecycle.ViewModelProvider(a)[NotesModel::class.java]
                        same=m.draft?.original?.id==saved.id}
                    same
                }
                diagnostic("saved-reader-real-edit-open",scenario,"Actual exact saved note reopened in real editor.")
            }catch(failure:Throwable){diagnostic("saved-reader-real-edit-failure",scenario,failure.toString());throw failure}
            node("editor-title").assertTextContains("Paper Phase 1 persistence")
            node("editor-body").assertTextContains("Synthetic note — বাংলা")
            tap("editor-back")
            returnSavedReaderToHome(scenario,saved)
            tapText("Product Roadmap")
            openFixtureDrawing(scenario)
            val originalBars=nativeBars(scenario)
            assertTrue("Actual portrait drawing must have visible status and navigation before entering Layers: $originalBars",
                originalBars.statusVisible&&originalBars.statusTop>0&&originalBars.navigationVisible&&originalBars.navigationExtent>0)
            // Paper E has a genuine dedicated Tools library. Use the
            // visible native Layers workspace route, not the retired old More
            // menu selector. Keep the actual prior editable attachment.
            target("drawing-tools");tap("drawing-tools");await("drawing-library")
            val layersWorkspace="paper-drawing-workspace-layers"
            if(!visible(layersWorkspace)){
                val scroller=screen.onNode((hasTestTag("drawing-library-scroll") or hasAnyAncestor(hasTestTag("drawing-library"))) and SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange),useUnmergedTree=true)
                if(!runCatching{node(layersWorkspace).fetchSemanticsNode();true}.getOrDefault(false))scroller.performScrollToNode(hasTestTag(layersWorkspace))
                else node(layersWorkspace).performScrollTo()
            }
            target(layersWorkspace);tap(layersWorkspace)
            orientation(Configuration.ORIENTATION_LANDSCAPE,scenario)
            await("advanced-layer-"+uuid(204))
            screen.onNodeWithText("Red sail").assertExists()
            screen.onNodeWithText("Boat").assertExists()
            screen.onNodeWithText("Riverbank").assertExists()
            screen.onNodeWithText("Sky").assertExists()
            // Reference state has active Undo, inactive Redo and 91% opacity.
            // Create that history through the real accessible slider; the
            // persisted fixture itself is unchanged, with no injected history.
            try{
                node("advanced-drawing-undo").assertIsNotEnabled()
                node("advanced-drawing-redo").assertIsNotEnabled()
                setActualSelectedOpacity(scenario,.60f)
                setActualSelectedOpacity(scenario,.91f)
                node("advanced-drawing-undo").assertIsEnabled()
                node("advanced-drawing-redo").assertIsNotEnabled()
            }catch(failure:Throwable){
                diagnostic("layers-reference-history",scenario,failure.toString());throw failure
            }
            // Let genuine layer thumbnail rendering settle before capture.
            SystemClock.sleep(600)
            capture("11.06",scenario)
            target("advanced-drawing-save")
            switchMode(scenario,if(theme=="Light")GrapseeAppearanceMode.Dark else GrapseeAppearanceMode.Light)
            orientation(Configuration.ORIENTATION_LANDSCAPE,scenario)
            node("advanced-layer-"+uuid(204)).assertIsSelected()
            switchMode(scenario,GrapseeAppearanceMode.System)
            node("advanced-layer-"+uuid(204)).assertIsSelected()
            // A real sustained pointer drag must remain one Undo entry even
            // after many Material Slider samples. Preserve earlier genuine
            // accessible edits; do not fake the gesture via SetProgress.
            try{
                fun liveDrawing():DrawingDocument{
                    var doc:DrawingDocument?=null
                    scenario.onActivity{activity->
                        val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                        doc=requireNotNull(m.drawingSession).engine.document
                    }
                    return requireNotNull(doc)
                }
                val prior=liveDrawing()
                assertEquals(uuid(204),prior.activeLayerId)
                assertEquals(.91,prior.activeLayer.opacity,.0001)
                val slider=node("advanced-layer-opacity")
                target("advanced-layer-opacity")
                slider.performTouchInput{
                    swipe(
                        start=androidx.compose.ui.geometry.Offset(width*.89f,height*.50f),
                        end=androidx.compose.ui.geometry.Offset(width*.36f,height*.50f),
                        durationMillis=1250L
                    )
                }
                var dragged=Double.NaN
                screen.waitUntil(15000){runCatching{
                    dragged=liveDrawing().activeLayer.opacity
                    val actual=slider.fetchSemanticsNode().config[SemanticsProperties.ProgressBarRangeInfo].current
                    dragged in 0.20..0.58&&kotlin.math.abs(actual-dragged)<.0001
                }.getOrDefault(false)}
                val changed=liveDrawing()
                assertEquals(prior.activeLayer.copy(opacity=dragged),changed.activeLayer)
                assertEquals(prior.activeFrame.layers.filter{it.id!=uuid(204)},changed.activeFrame.layers.filter{it.id!=uuid(204)})
                tap("advanced-drawing-undo");awaitActualSelectedOpacity(scenario,.91f)
                // If a drag added one entry per tick, this second Undo would
                // return an intermediate sample, not the previous .60 edit.
                tap("advanced-drawing-undo");awaitActualSelectedOpacity(scenario,.60f)
                tap("advanced-drawing-redo");awaitActualSelectedOpacity(scenario,.91f)
                tap("advanced-drawing-redo");awaitActualSelectedOpacity(scenario,dragged.toFloat())
                node("advanced-drawing-redo").assertIsNotEnabled()
                tap("advanced-drawing-undo");awaitActualSelectedOpacity(scenario,.91f)
                assertTrue(dir.isDirectory||dir.mkdirs())
                File(dir,"diagnostic-layer-opacity-native-gesture.txt").writeText(
                    "Actual Slider touch drag duration 1250ms, final "+dragged+
                        "; one Undo restored .91; second Undo restored previous .60 edit; both Redos verified; original layer IDs/other layers unchanged.\n")
            }catch(failure:Throwable){
                diagnostic("layers-real-opacity-drag",scenario,failure.toString());throw failure
            }
            // Exercise actual opacity, Undo and Redo controls. Each step
            // must update both the real selected layer and native slider.
            setActualSelectedOpacity(scenario,.60f)
            tap("advanced-drawing-undo");awaitActualSelectedOpacity(scenario,.91f)
            node("advanced-drawing-redo").assertIsEnabled()
            tap("advanced-drawing-redo");awaitActualSelectedOpacity(scenario,.60f)
            node("advanced-drawing-redo").assertIsNotEnabled()
            tap("advanced-layer-visibility-"+uuid(204))
            tap("advanced-layer-blend")
            verifyActualPaperMenu(scenario,theme,"layer-blend",listOf("Normal","Multiply","Screen","Overlay","Darken","Lighten"))
            tap("advanced-layer-blend-multiply")
            tap("advanced-drawing-save")
            // Check the actual new GDRAW bytes, not an already-existing seeded
            // attachment or animation. Both edits must survive the atomic save.
            fun savedDocument():DrawingDocument{
                val attachment=Notebook(file).snapshot().notes.first{it.id==uuid(2)}.attachments.single{it.id==uuid(200)}
                val data=requireNotNull(ctx.contentResolver.openInputStream(android.net.Uri.parse(attachment.uri))).use{it.readBytes()}
                return requireNotNull(decodeDrawingNoteAttachment(attachment,data))
            }
            screen.waitUntil(20000){runCatching{
                val layer=savedDocument().activeFrame.layers.single{it.id==uuid(204)}
                !layer.visible&&layer.blendMode=="multiply"&&kotlin.math.abs(layer.opacity-.60)<.0001
            }.getOrDefault(false)}
            assertTrue(savedDocument().activeFrame.layers.single{it.id==uuid(201)}.locked)
            assertEquals(4,savedDocument().activeFrame.layers.size)
            val final=Notebook(file).snapshot()
            assertEquals(25,final.notes.size)
            assertEquals(saved.id,final.notes.single{it.title==saved.title}.id)
            assertEquals(before.folders,final.folders)
            assertTrue(before.notes.all{old->final.notes.any{n->n.id==old.id&&n.title==old.title&&n.body==old.body&&n.pinned==old.pinned&&n.folderId==old.folderId}})
            tap("advanced-drawing-back")
            orientation(Configuration.ORIENTATION_PORTRAIT,scenario)
            await("drawing-canvas")
            // Leaving the real Layers route must restore the prior status bar
            // without relying on a fixture-side change to the window flags.
            try{
                screen.waitUntil(10000){runCatching{
                    val restored=nativeBars(scenario)
                    restored.statusVisible==originalBars.statusVisible&&restored.statusTop==originalBars.statusTop&&
                        restored.navigationVisible==originalBars.navigationVisible&&restored.navigationExtent==originalBars.navigationExtent
                }.getOrDefault(false)}
            }catch(failure:Throwable){
                diagnostic("layers-status-restore",scenario,failure.toString());throw failure
            }
            tap("drawing-back")
            returnedToFixtureDetail(scenario)
            scenario.recreate()
            returnedToFixtureDetail(scenario)
            openFixtureDrawing(scenario)
            scenario.onActivity{activity->
                val m=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                val layer=requireNotNull(m.drawingSession).engine.document.activeFrame.layers.single{it.id==uuid(204)}
                assertTrue(!layer.visible&&layer.blendMode=="multiply")
                assertEquals(.60,layer.opacity,.0001)
            }
            tap("drawing-back")
            returnedToFixtureDetail(scenario)
        }
    }

    /** Separate device/large-text run; never substitutes for an exact frame.
     * CI clears only the disposable app before changing wm viewport. */
    @Test fun testNativePaperCompactAccessibility(){
        val theme=requireNotNull(InstrumentationRegistry.getArguments().getString("paperTheme"))
        seed(theme)
        val longName="Arafat Hossen With A Deliberately Long Notebook Name"
        check(ctx.getSharedPreferences("paper-profile",Context.MODE_PRIVATE).edit().putString("display-name",longName).commit())
        ActivityScenario.launch(NotesActivity::class.java).use{scenario->
            scenario.onActivity{activity->
                assertTrue("Compact test requires large native text",activity.resources.configuration.fontScale>=1.45f)
                assertTrue("Compact test requires narrow native viewport",activity.resources.configuration.screenWidthDp<=360)
            }
            // A measured touch target is its full reachable native control,
            // not the clipped first fragment of a vertically scrollable view.
            // Scroll it genuinely into view, then retain the exact 48dp gate.
            try{
                awaitExists("home-new-note");node("home-new-note").performScrollTo();await("home-new-note")
                target("home-new-note");target("tab-folders")
            }catch(failure:Throwable){
                diagnostic("compact-home-target",scenario,failure.toString())
                throw failure
            }
            tap("tab-folders");await("folders-heading")
            // Every folder stays reachable through the actual vertically
            // scrolling library, not by changing/dropping reference entries.
            node("paper-folder-travel").performScrollTo()
            await("paper-folder-travel")
            node("paper-folder-work").performScrollTo()
            await("paper-folder-work")
            switchMode(scenario,GrapseeAppearanceMode.Dark)
            await("paper-folder-work");node("tab-folders").assertIsSelected()
            switchMode(scenario,GrapseeAppearanceMode.Light)
            tap("tab-notes");awaitExists("home-new-note");node("home-new-note").performScrollTo();await("home-new-note");tap("home-new-note")
            target("editor-save")
            node("editor-title").performTextReplacement("Long responsive title for a genuinely small phone")
            node("editor-body").performTextReplacement("Keyboard, larger text, বাংলা, and a saved note.")
            switchMode(scenario,GrapseeAppearanceMode.Dark)
            node("editor-title").assertTextContains("Long responsive title for a genuinely small phone")
            node("editor-body").assertTextContains("Keyboard, larger text, বাংলা, and a saved note.")
            target("editor-save")
            tap("editor-save")
            screen.waitUntil(20000){runCatching{Notebook(file).snapshot().notes.any{it.title=="Long responsive title for a genuinely small phone"&&it.body=="Keyboard, larger text, বাংলা, and a saved note."}}.getOrDefault(false)}
            switchMode(scenario,GrapseeAppearanceMode.System)
            assertEquals(25,Notebook(file).snapshot().notes.size)
        }
    }

    /** Separate noncanonical journey: existing user appearance survives the
     * Paper default without replacing a custom colour/icon/cover with starter
     * artwork. All writes go through the real form and notebook writer, except
     * the bounded synthetic preexisting v3 migration fixture. */
    @Test fun testNativePaperCustomFolderAppearance(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        assertFalse("Migration fixture requires a fresh disposable app",java.nio.file.Files.exists(file))
        assertFalse(File(ctx.filesDir,"saved-editor-draft.json").exists())
        assertFalse(File(ctx.filesDir,"handoff-editor-draft.json").exists())
        val oldWork=NoteFolder("work","Work",1,4,1,"A previously customized built-in folder",2)
        val starter=NoteFolder("personal","Personal",0)
        fun oldRecord(f:NoteFolder)=JSONObject().put("id",f.id).put("name",f.name).put("art",f.art)
            .put("color",f.color).put("icon",f.icon).put("description",f.description).put("cover",f.cover)
        val oldNotebook=JSONObject().put("version",3).put("notes",JSONArray())
            .put("folders",JSONArray().put(oldRecord(oldWork)).put(oldRecord(starter)))
            .put("tags",JSONArray()).put("collections",JSONArray()).put("recentSearches",JSONArray())
        java.nio.file.Files.write(file,oldNotebook.toString().toByteArray(),java.nio.file.StandardOpenOption.CREATE_NEW)
        val initial=Notebook(file).snapshot()
        assertEquals(listOf(oldWork,starter),initial.folders)
        val pref=ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE)
        assertTrue(pref.edit().putString("style","legacy").putString("mode","light").commit())
        val proofs=mutableListOf<String>()
        fun model(s:ActivityScenario<NotesActivity>,predicate:(NotesModel)->Boolean):Boolean{
            var matched=false
            s.onActivity{a->matched=predicate(androidx.lifecycle.ViewModelProvider(a)[NotesModel::class.java])}
            return matched
        }
        fun ready(s:ActivityScenario<NotesActivity>,expected:NotebookSnapshot){
            screen.waitUntil(25000){model(s){it.readable&&!it.busy&&it.snapshot()==expected}}
        }
        fun style(s:ActivityScenario<NotesActivity>,style:GrapseeAppearanceStyle){
            s.onActivity{a->androidx.lifecycle.ViewModelProvider(a)[NotesModel::class.java].setAppearanceStyle(style)}
            screen.waitUntil(15000){model(s){it.appearanceStyle==style}}
        }
        fun library(s:ActivityScenario<NotesActivity>,expected:NotebookSnapshot){
            ready(s,expected)
            screen.waitUntil(15000){model(s){it.foldersOpen&&it.activeFolder==null&&it.expandedDestination==null&&it.draft==null}}
            await("folders-heading");node("tab-folders").assertIsSelected()
        }
        fun reveal(id:String){
            awaitExists(id);node(id).performScrollTo();await(id)
        }
        fun clickChoice(id:String,paper:Boolean){
            // Legacy remains the original reachable choice path. New Paper
            // 02b has actual 48dp controls and preserves the same metadata.
            reveal(id);fullyVisible(node(id),id)
            if(paper)target(id)
            tap(id);node(id).assertIsSelected()
        }
        fun create(s:ActivityScenario<NotesActivity>,before:NotebookSnapshot,paper:Boolean,
                   name:String,color:Int,icon:Int,cover:Int,description:String):NoteFolder{
            library(s,before)
            if(paper){target("paper-create-folder");tap("paper-create-folder")}
            else{
                val action=screen.onNodeWithContentDescription("Create folder",useUnmergedTree=true)
                screen.waitUntil(20000){runCatching{action.isDisplayed()}.getOrDefault(false)}
                action.performTouchInput{click()}
            }
            await("expanded-create-folder")
            // Semantics text replacement alone can acquire virtual focus
            // without showing the actual platform keyboard. Require genuine
            // one-touch input on the full underlying native editable field.
            reveal("create-folder-name");target("create-folder-name")
            node("create-folder-name").assertIsEnabled()
            diagnostic("custom-folder-name-${if(paper)"paper" else "legacy"}-before-tap",s,"Real full native folder name field before one physical tap.")
            tap("create-folder-name")
            screen.waitUntil(12000){runCatching{node("create-folder-name").fetchSemanticsNode().config[SemanticsProperties.Focused]&&nativeImeState(s).shown}.getOrDefault(false)}
            node("create-folder-name").performTextReplacement(name)
            node("create-folder-name").assertTextContains(name)
            if(paper){
                // The genuine new covers browser owns the existing custom
                // choices. Enter it through its real visible View all button,
                // after the actual input window has settled and dismissed.
                screen.waitUntil(12000){nativeImeState(s).shown}
                node("create-folder-name").performImeAction()
                var hiddenSince=0L
                screen.waitUntil(15000){
                    if(nativeImeState(s).shown){hiddenSince=0L;false}else{
                        val now=SystemClock.uptimeMillis()
                        if(hiddenSince==0L)hiddenSince=now
                        now-hiddenSince>=500L
                    }
                }
                reveal("paper-folder-view-all");target("paper-folder-view-all");tap("paper-folder-view-all")
                await("paper-folder-covers")
                reveal("paper-folder-cover-category-1");target("paper-folder-cover-category-1");tap("paper-folder-cover-category-1")
                node("paper-folder-cover-category-1").assertIsSelected()
            }
            clickChoice("folder-color-"+color,paper)
            clickChoice("folder-icon-"+icon,paper)
            reveal("create-folder-description");target("create-folder-description")
            node("create-folder-description").assertIsEnabled()
            diagnostic("custom-folder-description-${if(paper)"paper" else "legacy"}-before-tap",s,"Real full native folder description field before one physical tap.")
            tap("create-folder-description")
            // Actual native IME must be opened by this real field action,
            // not inferred from the subsequent semantics text replacement.
            screen.waitUntil(12000){runCatching{node("create-folder-description").fetchSemanticsNode().config[SemanticsProperties.Focused]&&nativeImeState(s).shown}.getOrDefault(false)}
            node("create-folder-description").performTextReplacement(description)
            node("create-folder-description").assertTextContains(description)
            // Actual cf1d native failure showed the keyboard and the fixed
            // Save footer covering the cover choice despite its semantics
            // node being reported displayed. Dismiss the real keyboard as
            // a user would, then require a stable restored input viewport.
            // The e067 run demonstrated a second genuine race: the native
            // keyboard can appear AFTER text replacement has returned. Wait
            // for the actual OS window/inset before sending the first real
            // Back (as the already verified note-title keyboard test does).
            // Log the before/after native states so a further failure can
            // distinguish an input dispatch defect from test timing.
            assertTrue(dir.isDirectory||dir.mkdirs())
            val imeTrace=File(dir,"diagnostic-custom-folder-ime-"+(if(paper)"paper" else "legacy")+".txt")
            fun trace(label:String){
                imeTrace.appendText(label+" "+nativeImeState(s)+" createRoute="+
                    model(s){it.expandedDestination==ExpandedDestination.CreateFolder}+"\n")
            }
            try{
                node("create-folder-description").assertIsFocused()
                trace("After native description input")
                var shownSince=0L
                fun exactFocusedIme()=runCatching{
                    nativeImeState(s).shown&&model(s){it.expandedDestination==ExpandedDestination.CreateFolder}&&
                        (!paper||visible("paper-folder-covers"))&&node("create-folder-description").fetchSemanticsNode().config[SemanticsProperties.Focused]
                }.getOrDefault(false)
                screen.waitUntil(12000){
                    if(!exactFocusedIme()){shownSince=0L;false}else{
                        val now=SystemClock.uptimeMillis()
                        if(shownSince==0L)shownSince=now
                        now-shownSince>=600L
                    }
                }
                val family=if(paper)"paper" else "legacy"
                diagnostic("custom-folder-ime-$family-before-back",s,"Actual native focused folder description and stable visible IME before one physical Back; not a canonical capture.")
                assertTrue("Actual folder editor and IME must still be present before Back",exactFocusedIme())
                trace("Immediately before real Back (IME continuously visible and actual field focused)")
                ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
                trace("Immediately after real Back")
                diagnostic("custom-folder-ime-$family-after-back",s,"Actual native state immediately after the same single physical Back; not a canonical capture.")
                var hiddenSince=0L
                screen.waitUntil(15000){
                    val hidden=runCatching{!nativeImeState(s).shown&&model(s){it.expandedDestination==ExpandedDestination.CreateFolder}&&(!paper||visible("paper-folder-covers"))}.getOrDefault(false)
                    val now=SystemClock.uptimeMillis()
                    if(!hidden){hiddenSince=0L;false}else{
                        if(hiddenSince==0L)hiddenSince=now
                        now-hiddenSince>=500L
                    }
                }
                trace("Continuously hidden for 500ms; real route retained")
            }catch(failure:Throwable){
                runCatching{trace("Failure: "+failure.toString())}
                throw failure
            }
            await(if(paper)"paper-folder-covers"else"expanded-create-folder")
            if(!paper)node("create-folder-name").assertTextContains(name)
            else screen.onNodeWithText(name,useUnmergedTree=true).assertExists()
            node("create-folder-description").assertTextContains(description)
            node("folder-color-"+color).assertIsSelected()
            node("folder-icon-"+icon).assertIsSelected()
            val choiceID="folder-cover-"+cover
            reveal(choiceID)
            fun unobstructedCover():Boolean=runCatching{
                val item=node(choiceID).fetchSemanticsNode()
                val b=item.boundsInRoot
                val form=node(if(paper)"paper-folder-covers"else"expanded-create-folder").fetchSemanticsNode().boundsInRoot
                val entry=if(paper)node("paper-folder-cover-apply").fetchSemanticsNode().boundsInRoot
                    else node("save-folder").fetchSemanticsNode().boundsInRoot
                node(choiceID).isDisplayed()&&item.size.height>0&&
                    b.height>=item.size.height-1f&&b.width>=item.size.width-1f&&
                    b.top>=form.top&&b.bottom<=form.bottom&&
                    (if(paper)b.top>=entry.bottom+1f else b.bottom<=entry.top-1f)&&
                    !nativeImeState(s).shown
            }.getOrDefault(false)
            // Genuine scroll in the existing form, only if its real footer
            // still covers the requested component; do not retry an arbitrary
            // covered click, adjust model choice, or bypass native touch.
            for(attempt in 0..3){
                if(unobstructedCover())break
                val scrolling=screen.onNode(
                    SemanticsMatcher.keyIsDefined(SemanticsActions.ScrollBy) and hasAnyDescendant(hasTestTag(choiceID)),
                    useUnmergedTree=true)
                scrolling.performTouchInput{swipeUp()}
                screen.waitForIdle()
            }
            assertTrue("Actual cover choice must be unobstructed by fixed native header/footer with IME absent: "+choiceID,unobstructedCover())
            fullyVisible(node(choiceID),choiceID+" fully visible after genuine IME dismissal")
            if(paper)target(choiceID)
            tap(choiceID);node(choiceID).assertIsSelected()
            if(paper){
                target("paper-folder-cover-apply");tap("paper-folder-cover-apply")
                await("expanded-create-folder")
                node("create-folder-name").assertTextContains(name)
                reveal("paper-folder-view-all");target("paper-folder-view-all");tap("paper-folder-view-all")
                await("paper-folder-covers")
                reveal("paper-folder-cover-category-1");target("paper-folder-cover-category-1");tap("paper-folder-cover-category-1")
                node("folder-color-"+color).assertIsSelected()
                node("folder-icon-"+icon).assertIsSelected()
                node(choiceID).assertIsSelected()
                node("create-folder-description").assertTextContains(description)
                target("paper-folder-cover-apply");tap("paper-folder-cover-apply")
                await("expanded-create-folder")
                node("create-folder-name").assertTextContains(name)
            }
            target("save-folder");tap("save-folder")
            screen.waitUntil(25000){runCatching{
                Notebook(file).snapshot().folders.any{it.name==name&&it.color==color&&it.icon==icon&&it.cover==cover&&it.description==description}
            }.getOrDefault(false)}
            val after=Notebook(file).snapshot()
            val actual=after.folders.single{it.name==name}
            assertTrue("Real new folder ID must differ from every original",before.folders.none{it.id==actual.id})
            assertEquals(before.copy(folders=before.folders+actual),after)
            library(s,after)
            proofs+="Created via ${if(paper) "Paper" else "Legacy"} native form: $actual"
            return actual
        }
        fun pixels(id:String):Bitmap{
            fullyVisible(node(id),id)
            screen.waitForIdle()
            // Actual UI window component capture, used only for this raster
            // assertion; never exported as a canonical reference screenshot.
            val raw=node(id).captureToImage().asAndroidBitmap()
            return if(raw.config==Bitmap.Config.HARDWARE)requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false)) else raw
        }
        val swatches=listOf(0xff777844,0xff9eaa91,0xff8ca5ac,0xffc28e72,0xffd4aa6a,0xffa49aaf,0xffd7a59b).map{it.toInt()}
        fun channelDistance(a:Int,b:Int):Int=
            kotlin.math.abs((a shr 16 and 255)-(b shr 16 and 255))+
                kotlin.math.abs((a shr 8 and 255)-(b shr 8 and 255))+kotlin.math.abs((a and 255)-(b and 255))
        fun expectedCoverPixelError(image:Bitmap,theme:String,cover:Int):Double{
            val resource=ctx.resources.getIdentifier(theme+"_expand_cover_"+cover,"drawable",ctx.packageName)
            assertTrue("Missing actual supported cover resource",resource!=0)
            val src=requireNotNull(android.graphics.BitmapFactory.decodeResource(ctx.resources,resource))
            try{
                val scale=maxOf(image.width.toDouble()/src.width,image.height.toDouble()/src.height)
                var error=0;var n=0
                // Central interior samples avoid rounded corners and the
                // intentionally overlaid folder icon at bottom-right. Map
                // through the real Image's documented contentScale Crop.
                for(j in 0..4)for(i in 0..6){
                    val x=(image.width*(.16+i*.095)).toInt().coerceIn(0,image.width-1)
                    val y=(image.height*(.19+j*.112)).toInt().coerceIn(0,image.height-1)
                    val sx=((x+.5+(src.width*scale-image.width)/2)/scale).toInt().coerceIn(0,src.width-1)
                    val sy=((y+.5+(src.height*scale-image.height)/2)/scale).toInt().coerceIn(0,src.height-1)
                    error+=channelDistance(image.getPixel(x,y),src.getPixel(sx,sy));n+=3
                }
                return error.toDouble()/n
            }finally{src.recycle()}
        }
        fun checkAppearance(folder:NoteFolder,theme:String){
            reveal("paper-folder-"+folder.id)
            val custom="paper-folder-custom-"+folder.id
            fullyVisible(node(custom),folder.name+" custom artwork")
            val color="paper-folder-color-"+folder.id+"-"+folder.color
            val bitmap=pixels(color)
            try{
                val all=IntArray(bitmap.width*bitmap.height)
                bitmap.getPixels(all,0,bitmap.width,0,0,bitmap.width,bitmap.height)
                val correct=all.count{channelDistance(it,swatches[folder.color])<=3}
                // Actual solid chosen material occupies a meaningful area,
                // even with the genuine cover and icon over it.
                assertTrue("Chosen swatch not rendered for ${folder.name}: $correct/${all.size}",correct>=all.size*.08)
                proofs+="$theme ${folder.name}: actual swatch matches $correct/${all.size}"
            }finally{bitmap.recycle()}
            fullyVisible(node("paper-folder-icon-"+folder.id+"-"+folder.icon),folder.name+" chosen rendered icon")
            for(other in 0..6)if(other!=folder.color)node("paper-folder-color-"+folder.id+"-"+other).assertDoesNotExist()
            if(folder.cover>=0){
                val nativeCover=pixels("paper-folder-cover-"+folder.id+"-"+folder.cover)
                try{
                    val errors=(0..3).map{expectedCoverPixelError(nativeCover,theme,it)}
                    val expected=errors[folder.cover]
                    val next=errors.filterIndexed{i,_->i!=folder.cover}.minOrNull()!!
                    assertTrue("Wrong actual selected cover for ${folder.name}: $errors",expected<19.0&&expected+3.0<next)
                    proofs+="$theme ${folder.name}: actual cover resource ${folder.cover}, sample errors $errors"
                }finally{nativeCover.recycle()}
                for(other in 0..3)if(other!=folder.cover)node("paper-folder-cover-"+folder.id+"-"+other).assertDoesNotExist()
            }else for(other in 0..3)node("paper-folder-cover-"+folder.id+"-"+other).assertDoesNotExist()
        }
        fun openRealFolder(s:ActivityScenario<NotesActivity>,folder:NoteFolder,expected:NotebookSnapshot){
            reveal("paper-folder-"+folder.id)
            val card=screen.onNodeWithContentDescription("Folder "+folder.name+", 0 notes",useUnmergedTree=true)
            fullyVisible(card,folder.name+" actual clickable artwork")
            card.performTouchInput{click()}
            screen.waitUntil(20000){model(s){it.foldersOpen&&it.activeFolder==folder.id&&it.draft==null}}
            screen.waitForIdle();node("folders-heading").assertTextEquals(folder.name)
            assertEquals(expected,Notebook(file).snapshot())
            ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
            library(s,expected)
        }
        var final:NotebookSnapshot?=null
        var customPlain:NoteFolder?=null
        var customCovered:NoteFolder?=null
        var firstModel:NotesModel?=null
        try{
            ActivityScenario.launch(NotesActivity::class.java).use{s->
                try{
                    ready(s,initial);s.onActivity{a->firstModel=androidx.lifecycle.ViewModelProvider(a)[NotesModel::class.java]}
                    tap("tab-folders");library(s,initial)
                    customPlain=create(s,initial,false,"Copper research",3,2,-1,"Legacy selection without cover")
                    val migrated=Notebook(file).snapshot()
                    val bytesBefore=java.nio.file.Files.readAllBytes(file)
                    style(s,GrapseeAppearanceStyle.Paper)
                    library(s,migrated)
                    assertArrayEquals("Theme switch must not rewrite notebook bytes",bytesBefore,java.nio.file.Files.readAllBytes(file))
                    checkAppearance(oldWork,"light");checkAppearance(requireNotNull(customPlain),"light")
                    reveal("paper-folder-"+starter.id)
                    node("paper-folder-custom-"+starter.id).assertDoesNotExist()
                    customCovered=create(s,migrated,true,"Rose design",6,5,1,"Paper selection with cover")
                    val saved=Notebook(file).snapshot()
                    checkAppearance(requireNotNull(customCovered),"light")
                    openRealFolder(s,requireNotNull(customCovered),saved)
                    switchMode(s,GrapseeAppearanceMode.Dark)
                    library(s,saved)
                    for(folder in listOf(oldWork,requireNotNull(customPlain),requireNotNull(customCovered)))checkAppearance(folder,"dark")
                    final=saved
                    val savedBytes=java.nio.file.Files.readAllBytes(file)
                    style(s,GrapseeAppearanceStyle.Legacy);library(s,saved)
                    val legacyCard=screen.onNodeWithContentDescription("Folder Rose design, 0 notes",useUnmergedTree=true)
                    legacyCard.performScrollTo();legacyCard.assertIsDisplayed()
                    style(s,GrapseeAppearanceStyle.Paper);library(s,saved)
                    assertArrayEquals("Both theme families preserve saved bytes",savedBytes,java.nio.file.Files.readAllBytes(file))
                }catch(failure:Throwable){
                    diagnostic("custom-folder-live",s,failure.toString());throw failure
                }
            }
            // A destroyed and newly launched Activity creates a new model and
            // reads the actual disk notebook. No re-seed or synthetic route.
            val persisted=requireNotNull(final)
            ActivityScenario.launch(NotesActivity::class.java).use{s->
                try{
                    ready(s,persisted)
                    s.onActivity{a->assertNotSame(firstModel,androidx.lifecycle.ViewModelProvider(a)[NotesModel::class.java])}
                    if(!model(s){it.foldersOpen})tap("tab-folders")
                    library(s,persisted)
                    assertTrue(model(s){it.appearanceStyle==GrapseeAppearanceStyle.Paper&&it.appearanceMode==GrapseeAppearanceMode.Dark})
                    for(folder in listOf(oldWork,requireNotNull(customPlain),requireNotNull(customCovered)))checkAppearance(folder,"dark")
                    openRealFolder(s,requireNotNull(customPlain),persisted)
                    assertEquals(persisted,Notebook(file).snapshot())
                    assertTrue(dir.isDirectory||dir.mkdirs())
                    File(dir,"diagnostic-custom-folder-proof.txt").writeText(
                        "NONCANONICAL native functional evidence\n"+proofs.joinToString("\n")+
                            "\nOriginal built-in customization and both real saved custom records preserved after fresh model reload.\n")
                    diagnostic("custom-folder-reloaded",s,"Passing noncanonical persisted custom-folder journey; not a reference screenshot.")
                }catch(failure:Throwable){
                    diagnostic("custom-folder-reload",s,failure.toString());throw failure
                }
            }
        }finally{firstModel=null}
    }

}
