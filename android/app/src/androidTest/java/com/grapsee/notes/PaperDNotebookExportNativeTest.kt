package com.grapsee.notes

import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.security.MessageDigest

/** Real explicit local notebook file export. Only the disposable native AVD's
 * synthetic notebook is used; no system permission grant, upload or backup
 * restore is attempted. Both real UI themes run independently. */
@RunWith(AndroidJUnit4::class)
class PaperDNotebookExportNativeTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-d-local-export")
    private val book get()=File(ctx.filesDir,"notes-v1.json")
    private val docs=setOf("com.google.android.documentsui","com.android.documentsui")
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun shown(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun await(id:String)=screen.waitUntil(30000){shown(id)}
    private fun revealText(id:String){
        val n=node(id);screen.waitUntil(25000){runCatching{n.fetchSemanticsNode();true}.getOrDefault(false)}
        if(!shown(id))n.performScrollTo();await(id)
    }
    private fun checkpoint(name:String){
        // A plain flushed file records the last real action even if the
        // ActivityScenario, UIAutomation or Compose blocks indefinitely.
        File(dir,"diagnostic-native-stages.txt").appendText("${SystemClock.uptimeMillis()} actual stage=$name\n")
        println("Paper local export: $name")
    }
    private fun action(id:String,container:String?=null){
        checkpoint("await actual action $id")
        if(container!=null&&screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().isEmpty()){
            await(container);screen.onNode((hasTestTag(container) or hasAnyAncestor(hasTestTag(container))) and
                SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange),useUnmergedTree=true).performScrollToNode(hasTestTag(id))
        }
        val n=node(id)
        screen.waitUntil(25000){runCatching{n.fetchSemanticsNode();true}.getOrDefault(false)}
        if(!shown(id))n.performScrollTo()
        val before=n.fetchSemanticsNode();val b=before.boundsInRoot
        val density=ctx.resources.displayMetrics.density
        if(b.width<before.size.width-1||b.height<before.size.height-1)n.performScrollTo()
        await(id);val real=n.fetchSemanticsNode();val r=real.boundsInRoot
        assertTrue("Actual fully visible 48dp control $id",r.width>=real.size.width-1&&r.height>=real.size.height-1&&r.width/density>=47.98f&&r.height/density>=47.98f)
        n.assertIsEnabled();checkpoint("before actual touch $id");n.performTouchInput{click()};checkpoint("after actual touch $id")
    }
    private fun root():AccessibilityNodeInfo?=inst.uiAutomation.rootInActiveWindow?.takeIf{it.packageName?.toString() in docs}
    private fun nativeNodes(r:AccessibilityNodeInfo):List<AccessibilityNodeInfo>{
        val q=java.util.ArrayDeque<AccessibilityNodeInfo>();q.add(r);val list=mutableListOf<AccessibilityNodeInfo>()
        while(q.isNotEmpty()){val n=q.removeFirst();list+=n;for(i in 0 until n.childCount)n.getChild(i)?.let(q::addLast)}
        return list
    }
    private fun exportPhase(s:ActivityScenario<NotesActivity>,label:String){
        s.onActivity{a->
            val m=ViewModelProvider(a)[NotesModel::class.java]
            checkpoint("$label actual phase=${m.paperNotebookExport.state.phase} canStart=${m.paperNotebookExportCanStart} route=${m.expandedDestination} focus=${a.hasWindowFocus()} busy=${m.busy}")
        }
    }
    private fun exportTouch(s:ActivityScenario<NotesActivity>){
        await("paper-backup-export");val control=node("paper-backup-export")
        control.assertIsEnabled();val semantic=control.fetchSemanticsNode();val size=semantic.boundsInRoot
        val minimum=48f*ctx.resources.displayMetrics.density-.1f
        assertTrue("Actual Compose target fully visible",size.width>=minimum&&size.height>=minimum&&size.width>=semantic.size.width-1&&size.height>=semantic.size.height-1)
        exportPhase(s,"before actual export touch")
        val end=SystemClock.uptimeMillis()+15000
        var hit:android.graphics.Rect?=null
        while(SystemClock.uptimeMillis()<end&&hit==null){
            val r=inst.uiAutomation.rootInActiveWindow
            if(r!=null&&r.packageName?.toString()==ctx.packageName){
                val rows=linkedMapOf<String,android.graphics.Rect>()
                val window=android.graphics.Rect();r.getBoundsInScreen(window)
                for(n in nativeNodes(r).filter{it.text?.toString()=="Export notebook file"&&it.isVisibleToUser&&it.isEnabled}){
                    var candidate:AccessibilityNodeInfo?=n
                    while(candidate!=null&&!candidate.isClickable)candidate=candidate.parent
                    if(candidate!=null&&candidate.isEnabled&&candidate.isVisibleToUser){
                        val b=android.graphics.Rect();candidate.getBoundsInScreen(b)
                        if(window.contains(b)&&b.width()>=minimum&&b.height()>=minimum)rows[b.toShortString()]=b
                    }
                }
                assertTrue("Ambiguous actual active export button",rows.size<=1)
                hit=rows.values.singleOrNull()
            }
            if(hit==null)SystemClock.sleep(150)
        }
        val b=checkNotNull(hit){"Actual full native export button unavailable"}
        assertEquals(ctx.packageName,inst.uiAutomation.rootInActiveWindow?.packageName?.toString())
        checkpoint("actual physical export target "+b.toShortString())
        val at=SystemClock.uptimeMillis()
        for(kind in listOf(android.view.MotionEvent.ACTION_DOWN,android.view.MotionEvent.ACTION_UP)){
            val event=android.view.MotionEvent.obtain(at,SystemClock.uptimeMillis(),kind,b.exactCenterX(),b.exactCenterY(),0)
            try{event.source=android.view.InputDevice.SOURCE_TOUCHSCREEN;assertTrue(inst.uiAutomation.injectInputEvent(event,true))}finally{event.recycle()}
        }
        exportPhase(s,"after actual export touch")
    }
    private fun waitDocs():AccessibilityNodeInfo{
        checkpoint("await actual DocumentsUI owner")
        // Normal native Compose test synchronization lets actual
        // asynchronously prepared UI/launch state settle. Do not manually
        // advance the test clock or force the Activity result.
        screen.waitUntil(30000){root()!=null}
        val actual=requireNotNull(root()){"Actual Android DocumentsUI did not remain active"}
        checkpoint("actual DocumentsUI owner="+actual.packageName);return actual
    }
    private fun live(name:String){
        checkpoint("capture actual window $name before UIAutomation")
        val r=inst.uiAutomation.rootInActiveWindow;val info=StringBuilder("NONCANONICAL actual native window package=${r?.packageName}\n")
        if(r!=null)for(n in nativeNodes(r)){
            val b=android.graphics.Rect();n.getBoundsInScreen(b)
            info.append(n.className).append(" id=").append(n.viewIdResourceName).append(" text=").append(n.text).append(" desc=").append(n.contentDescription)
                .append(" frame=").append(b.toShortString()).append(" visible=").append(n.isVisibleToUser).append(" clickable=").append(n.isClickable).append('\n')
        }
        File(dir,"diagnostic-$name.txt").writeText(info.toString())
        checkpoint("captured actual hierarchy $name; before screenshot")
        inst.uiAutomation.takeScreenshot()?.let{b->try{File(dir,"diagnostic-$name.png").outputStream().use{assertTrue(b.compress(Bitmap.CompressFormat.PNG,100,it))}}finally{b.recycle()}}
        checkpoint("actual screenshot attempt complete $name")
    }
    private fun systemClick(label:Set<String>,scopeSuffix:String?=null,directResourceId:String?=null,ignoreCase:Boolean=false){
        checkpoint("await actual unique DocumentsUI action $label resource=$directResourceId scope=$scopeSuffix")
        val end=SystemClock.uptimeMillis()+20000
        while(SystemClock.uptimeMillis()<end){
            val r=root()
            if(r!=null){
                val matches=linkedMapOf<String,android.graphics.Rect>()
                val window=android.graphics.Rect();r.getBoundsInScreen(window)
                val min=48f*ctx.resources.displayMetrics.density-.1f
                for(n in nativeNodes(r).filter{
                    it.isVisibleToUser&&it.isEnabled&&!it.isEditable&&listOfNotNull(it.text?.toString(),it.contentDescription?.toString()).any{v->label.any{it.equals(v,ignoreCase)}}
                }){
                    if(directResourceId!=null&&(n.viewIdResourceName!=directResourceId||!n.isClickable))continue
                    var ancestor:AccessibilityNodeInfo?=n
                    while(ancestor!=null&&scopeSuffix!=null&&ancestor.viewIdResourceName?.endsWith(scopeSuffix)!=true)ancestor=ancestor.parent
                    if(scopeSuffix!=null&&ancestor==null)continue
                    var action:AccessibilityNodeInfo?=n
                    repeat(4){
                        val a=action
                        if(a!=null&&a.packageName==r.packageName){
                            if(a.isClickable&&a.isEnabled&&a.isVisibleToUser){
                                val b=android.graphics.Rect();a.getBoundsInScreen(b)
                                if(window.contains(b)&&b.width()>=min&&b.height()>=min)matches[a.viewIdResourceName.orEmpty()+"|"+b.toShortString()]=b
                                action=null
                            }else action=a.parent
                        }else action=null
                    }
                }
                assertTrue("Ambiguous actual native DocumentsUI action: $label",matches.size<=1)
                val b=matches.values.singleOrNull()
                if(b!=null){
                    val live=root();assertTrue("Exact native DocumentsUI window remains active",live?.windowId==r.windowId&&live.packageName==r.packageName)
                    checkpoint("actual full native DocumentsUI action $label target=${b.toShortString()}")
                    val start=SystemClock.uptimeMillis()
                    for(kind in listOf(android.view.MotionEvent.ACTION_DOWN,android.view.MotionEvent.ACTION_UP)){
                        val event=android.view.MotionEvent.obtain(start,SystemClock.uptimeMillis(),kind,b.exactCenterX(),b.exactCenterY(),0)
                        try{event.source=android.view.InputDevice.SOURCE_TOUCHSCREEN;assertTrue("Actual native DocumentsUI physical touch",inst.uiAutomation.injectInputEvent(event,true))}finally{event.recycle()}
                    }
                    return
                }
            }
            SystemClock.sleep(150)
        }
        runCatching{live("picker-unreachable-action")}
        fail("Actual unique full 48dp native DocumentsUI action not reachable: $label")
    }
    private fun shellBytes(command:String)=ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand(command)).use{it.readBytes()}
    private fun sha(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it)}
    private fun inventory():Map<String,String>{
        val entries=linkedMapOf<String,String>()
        ctx.filesDir.walkTopDown().filter{it.isFile&&!java.nio.file.Files.isSymbolicLink(it.toPath())}.forEach{f->
            entries["files/"+f.relativeTo(ctx.filesDir).invariantSeparatorsPath]=sha(f.readBytes())
        }
        for(name in listOf("grapsee.appearance","paper-profile")){
            val preferences=ctx.getSharedPreferences(name,Context.MODE_PRIVATE).all.toSortedMap().toString().toByteArray()
            entries["preferences/"+name]=sha(preferences)
        }
        return entries.toSortedMap()
    }
    @Test fun testNativeLocalNotebookExportCancelAndSave(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertTrue(dir.isDirectory||dir.mkdirs());checkpoint("disposable flag and API35 verified; before real fixture seed");assertFalse(book.exists())
        PaperBatchDFixture.seed(ctx);checkpoint("actual local fixture seed complete")
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        assertTrue(ctx.getSharedPreferences("paper-profile",Context.MODE_PRIVATE).edit().putString("display-name","Arafat").commit())
        checkpoint("actual theme and profile prefs set; before UIAutomation serviceInfo")
        val service=inst.uiAutomation.serviceInfo
        service.flags=service.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or android.accessibilityservice.AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS
        inst.uiAutomation.serviceInfo=service;checkpoint("actual UIAutomation service configured")
        val name="Grapsee-notebook-qa-${java.util.UUID.randomUUID()}.json"
        checkpoint("before checking unique local synthetic destination absent")
        val selectedFile=PaperDisposableDeviceFile.begin(name,::checkpoint)
        checkpoint("actual exact unique local destination absent")
        try{
            checkpoint("before actual ActivityScenario launch")
            ActivityScenario.launch(NotesActivity::class.java).use{s->
                checkpoint("actual ActivityScenario launched")
                try{
                screen.waitUntil(30000){var ready=false;s.onActivity{a->
                    val m=ViewModelProvider(a)[NotesModel::class.java]
                    val actualDark=(a.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK)==android.content.res.Configuration.UI_MODE_NIGHT_YES
                    val theme=InstrumentationRegistry.getArguments().getString("paperTheme")
                    assertTrue(theme in setOf("Light","Dark"));ready=m.readable&&!m.busy&&m.notes.size==30&&actualDark==(theme=="Dark")
                };ready}
                checkpoint("actual readable model with exact 30 notes and requested real theme")
                action("tab-more");await("expanded-more");action("paper-more-settings","expanded-more");await("paper-settings")
                action("paper-settings-sync","paper-settings");screen.waitUntil(25000){screen.onAllNodesWithTag("paper-backup-export",useUnmergedTree=true).fetchSemanticsNodes().size==1}
                checkpoint("actual local export sheet and unique export action available")
                val actual=Notebook(book.toPath()).snapshot()
                assertEquals(30,actual.notes.size);assertEquals(4,actual.deletedNotes.size);assertEquals(4,actual.revisions.size)
                assertTrue((actual.notes+actual.deletedNotes.map{it.note}+actual.revisions.map{it.note}).any{it.attachments.isNotEmpty()})
                // Actual saved notebook includes the synthetic entire archive/
                // Bin/version graph. Confirm the truthful UI scope before any copy.
                val disclosure=screen.onNodeWithText("This is not a full restorable backup.",substring=true,useUnmergedTree=true)
                disclosure.assertExists();screen.onNodeWithText("Separate attachment and drawing files, unsaved drafts, local reminders, templates and preferences are not included.",substring=true,useUnmergedTree=true).assertExists()
                screen.onNodeWithText("Grapsee does not upload or synchronize it.",substring=true,useUnmergedTree=true).assertExists()
                checkpoint("actual disclosure and synthetic notebook verified; before inventory")
                val before=book.readBytes();val original=inventory();File(dir,"diagnostic-export-notebook-before.json").writeBytes(before)
                live("native-before-export-cancel")
                exportTouch(s);waitDocs();live("native-cancel-picker")
                // Actual device Back on the disposable external picker: no destination.
                assertNotNull(root());checkpoint("before actual external Back, cancel no destination");shellBytes("input keyevent 4");checkpoint("after actual external Back")
                revealText("paper-backup-result");node("paper-backup-result").assertTextContains("Export canceled. No copy was written.")
                node("paper-backup-verified").assertDoesNotExist();val canceled=inventory();assertEquals(original,canceled);assertArrayEquals(before,book.readBytes())
                selectedFile.assertAbsent() // Actual canceled native picker wrote no selected copy.
                live("native-cancel-return")
                exportTouch(s);waitDocs();live("native-save-picker")
                systemClick(setOf("Show roots","Open navigation drawer"))
                // Only the actual native drawer root, not the background
                // folder title with the same visible text.
                systemClick(setOf("Downloads"),scopeSuffix="/drawer_roots")
                checkpoint("before actual unique native filename edit");selectedFile.renamePicker("Grapsee-notebook.json");live("native-exact-filename")
                // Actual API35 DocumentsUI confirmation is uppercase SAVE.
                systemClick(setOf("Save"),directResourceId="android:id/button1",ignoreCase=true)
                revealText("paper-backup-verified");node("paper-backup-verified").assertTextContains("${before.size} bytes verified")
                node("paper-backup-result").assertTextContains("Notebook copy saved and verified.")
                checkpoint("actual app reports verified copy; before independently reading selected destination")
                val copied=selectedFile.read()
                assertArrayEquals("Real native selected destination must contain exact notebook bytes",before,copied)
                val after=inventory();assertEquals(original,after);assertArrayEquals(before,book.readBytes())
                File(dir,"diagnostic-export-actual.json").writeBytes(copied)
                val report=JSONObject().put("explicitCancel",true).put("nativeDestination",name).put("actualVerified",true).put("bytes",copied.size)
                    .put("expectedSHA256",sha(before)).put("actualSHA256",sha(copied)).put("privateBefore",JSONObject(original))
                    .put("privateAfterCancel",JSONObject(canceled)).put("privateAfterSave",JSONObject(after))
                    .put("scope","Exact saved notebook JSON only; separate attachment/drawing bytes, drafts, reminders, templates and preferences not included; not a full restorable backup")
                File(dir,"diagnostic-export-integrity.json").writeText(report.toString(2));live("native-verified-save")
                }catch(t:Throwable){
                    // Capture the still-active real UI before closing the Activity.
                    checkpoint("actual in-Activity failure: "+t.javaClass.simpleName+": "+t.message)
                    runCatching{exportPhase(s,"actual export failure")};runCatching{live("native-export-failure-before-disposal")};throw t
                }
            }
        }catch(t:Throwable){checkpoint("actual outer failure: "+t.javaClass.simpleName+": "+t.message);throw t}
        finally{selectedFile.cleanup()}
    }
}
