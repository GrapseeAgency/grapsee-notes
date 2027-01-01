package com.grapsee.notes

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.SystemClock
import android.view.WindowInsets
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.security.MessageDigest
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

/** Test-only pre-action snapshot of the actual displayed authorization.
 * Called inside ActivityScenario.onActivity, never mutates model or storage.
 * The external diagnostic is retained even when a current owner assertion
 * fails; only the original genuine physical UI action can mutate the app. */
internal fun actualRecoveryPreActionReadProof(model:NotesModel,expected:ActiveDraftRecovery,
    disk:ActiveDraftRecovery?,action:String,raw:Map<String,ByteArray?>,output:File){
    require(action in setOf("resume","discard"))
    val shown=model.activeRecoveryPrompt?.shown as? ActiveRecoveryRead.Available
    val current=model.activeRecoveryRead as? ActiveRecoveryRead.Available
    val snapshot=JSONObject().put("schemaVersion",1).put("action",action).put("pid",Process.myPid())
        .put("actualPromptAvailable",shown!=null).put("actualReadAvailable",current!=null)
        .put("actualSameReferentialRead",shown!=null&&shown===model.activeRecoveryRead)
        .put("actualCurrentDeskRoute",model.expandedDestination==ExpandedDestination.DraftDesk)
        .put("actualReadyForAction",model.readable&&!model.busy&&model.draft==null&&!model.showRecoveryPrompt&&model.drawingSession==null)
        .put("actualPromptRecordMatchesExpected",shown?.record==expected)
        .put("actualCurrentRecordMatchesExpected",current?.record==expected)
        .put("actualDiskRecordMatchesExpected",disk==expected)
        .put("actualNotebookStatus",shown?.notebookStatus?.name?:JSONObject.NULL)
        .put("actualCanResume",shown?.canResume?:JSONObject.NULL)
        .put("actualExactCheckpointBase",shown?.exactCheckpointBase?:JSONObject.NULL)
        .put("actualSameEditorCheckpointOwners",shown?.sameEditorCheckpointOwners?:JSONObject.NULL)
        .put("sessionId",shown?.record?.sessionId?:JSONObject.NULL)
        .put("sequence",shown?.record?.sequence?:JSONObject.NULL)
        .put("draftId",shown?.record?.draft?.draftId?:JSONObject.NULL)
        .put("privateSHA256",JSONObject().also{hashes->
            for(key in listOf("notebook","journal","explicit","media")){
                val bytes=raw[key]
                hashes.put(key,bytes?.let{MessageDigest.getInstance("SHA-256").digest(it).joinToString(""){b->"%02x".format(b.toInt() and 255)}}?:JSONObject.NULL)
            }
        })
    output.writeText(snapshot.toString())
    assertTrue("Actual current displayed Available must be the exact live referential read; inspect "+output.name,
        shown!=null&&current!=null&&shown===current)
    assertTrue(snapshot.getBoolean("actualCurrentDeskRoute"));assertTrue(snapshot.getBoolean("actualReadyForAction"))
    assertEquals(expected,shown?.record);assertEquals(expected,current?.record);assertEquals(expected,disk)
    assertEquals(if(action=="resume")ActiveDraftRecoveryBaseStatus.EDITABLE else ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED,shown?.notebookStatus)
    assertEquals(action=="resume",shown?.canResume)
    assertEquals(true,shown?.exactCheckpointBase);assertEquals(true,shown?.sameEditorCheckpointOwners)
}

/** Actual disposable API35 two-process recovery journey. Phase one is
 * intentionally killed by the host while the actual Activity is stopped and
 * the latest durable private checkpoint is independently observable. A normal
 * phase-one JUnit return cannot be considered success. */
@OptIn(ExperimentalTestApi::class,ExperimentalCoroutinesApi::class)
class PaperActiveRecoveryNativeTest {
    // Compose 1.7.6's default UnconfinedTestDispatcher can run the real
    // asynchronous Draft Desk metric continuation on its worker, recursively
    // invoking measureAndLayoutForTest during a native traversal. Queue it in
    // this test environment; MainTestClock drives the scheduler on the UI
    // thread. No production dispatcher, app state, touch or assertion changes.
    @get:Rule val screen=createEmptyComposeRule(effectContext=StandardTestDispatcher())
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-active-recovery-native")
    private val notebook get()=File(ctx.filesDir,"notes-v1.json")
    private val explicit get()=File(ctx.filesDir,"saved-editor-draft.json")
    private val media get()=File(ctx.filesDir,"handoff-editor-draft.json")
    private val journal get()=File(ctx.filesDir,"editor-active-recovery.json")
    // Test-owned handshake only. The host observes this exact regular
    // file using the same private run-as scope as the real journal. External
    // artifacts remain independent evidence, not a second host input path.
    private val privateReady get()=File(ctx.filesDir,"paper-active-recovery-native-ready.json")
    private val privateReadyTemp get()=File(ctx.filesDir,".paper-active-recovery-native-ready.tmp")
    private val originalTitle="Paper recovery QA Original A"
    private val originalBody="Published writing before interruption"
    private val interruptedTitle="Paper recovery QA Interrupted A"
    private val earlierBody="Interrupted writing before latest"
    private val latestBody="Interrupted A latest\nCafé বাংলা"
    private val bTitle="Paper recovery QA Separate B"
    private val bBody="A separate real saved note"
    private fun stage(value:String){
        val line="${SystemClock.uptimeMillis()} actual $value"
        File(dir,"native-stages.txt").appendText(line+"\n")
        android.util.Log.i("PaperActiveRecoveryNative",line)
    }
    private fun sha(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it.toInt() and 255)}
    private fun node(tag:String)=screen.onNodeWithTag(tag,useUnmergedTree=true)
    private fun exists(tag:String)=runCatching{screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().size==1}.getOrDefault(false)
    private fun shown(tag:String)=runCatching{exists(tag)&&node(tag).isDisplayed()}.getOrDefault(false)
    private fun await(tag:String)=screen.waitUntil(30000){shown(tag)}
    private fun absent(tag:String)=screen.waitUntil(25000){screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().isEmpty()}
    private fun full(tag:String):Boolean{
        val n=node(tag).fetchSemanticsNode();val b=n.boundsInRoot
        return b.width>0&&b.height>0&&b.width>=n.size.width-1f&&b.height>=n.size.height-1f
    }
    private fun target(tag:String){
        screen.waitUntil(30000){exists(tag)}
        if(!shown(tag)||!full(tag))node(tag).performScrollTo()
        await(tag);node(tag).assertIsEnabled();assertTrue("Actual complete native target $tag",full(tag))
        val b=node(tag).fetchSemanticsNode().boundsInRoot;val density=ctx.resources.displayMetrics.density
        assertTrue("Actual full48 $tag ${b.width/density}x${b.height/density}",b.width/density>=47.98f&&b.height/density>=47.98f)
    }
    private fun tap(tag:String){target(tag);stage("touch $tag");node(tag).performTouchInput{click()}}
    private fun <T> model(s:ActivityScenario<NotesActivity>,read:(NotesModel)->T):T{
        var value:Any?=null
        s.onActivity{a->value=read(ViewModelProvider(a)[NotesModel::class.java])}
        @Suppress("UNCHECKED_CAST") return value as T
    }
    private fun idle(s:ActivityScenario<NotesActivity>)=screen.waitUntil(30000){model(s){it.readable&&!it.busy&&!it.saveRequested}}
    private fun actualImeInsets(s:ActivityScenario<NotesActivity>):Boolean{
        var visible=false;s.onActivity{a->val i=a.window.decorView.rootWindowInsets;val type=WindowInsets.Type.ime()
            visible=i?.isVisible(type)==true||(i?.getInsets(type)?.bottom?:0)>0}
        return visible
    }
    private fun nativeIme(s:ActivityScenario<NotesActivity>)=actualImeInsets(s)||
        inst.uiAutomation.windows.any{it.type==AccessibilityWindowInfo.TYPE_INPUT_METHOD}
    private fun physicalBack(){ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}}
    private fun hideIme(s:ActivityScenario<NotesActivity>,id:String){
        if(actualImeInsets(s))physicalBack()
        var stable=0L
        screen.waitUntil(20000){if(nativeIme(s)){stable=0;false}else{
            val now=SystemClock.uptimeMillis();if(stable==0L)stable=now;now-stable>=500}}
        assertEquals(id,model(s){it.draft?.draftId})
    }
    private fun type(s:ActivityScenario<NotesActivity>,tag:String,value:String,id:String,hide:Boolean=true){
        await(tag);if(!full(tag))node(tag).performScrollTo()
        node(tag).assertIsEnabled();node(tag).performTouchInput{click()}
        screen.waitUntil(15000){actualImeInsets(s)}
        node(tag).performTextReplacement(value)
        node(tag).assertTextContains(value)
        assertEquals(id,model(s){it.draft?.draftId})
        if(hide)hideIme(s,id)
    }
    private fun exactText(tag:String,value:String){
        screen.waitUntil(30000){runCatching{node(tag).assertTextEquals(value);true}.getOrDefault(false)}
        if(!shown(tag)||!full(tag))node(tag).performScrollTo()
        await(tag);node(tag).assertTextEquals(value);assertTrue(full(tag))
    }
    /** Before examining the Desk semantics, wait for its actual current
     * immutable read and active recovery owner, the focused live native
     * foreground, and unchanged independent private bytes. No model method is
     * invoked and no extra UI action or retry is performed. */
    private fun awaitCurrentDesk(s:ActivityScenario<NotesActivity>,wanted:ActiveDraftRecovery?,expectedBook:ByteArray,
        expectedJournal:ByteArray?,name:String){
        data class Desk(val owner:Any,val read:DraftDeskRead.Ready,val active:ActiveRecoveryRead)
        var previous:Desk?=null;var rootWindow:Int?=null;var stableSince=0L;var samples=0
        fun live():Desk?=model(s){m->
            val owner=m.homeDeleteRouteOwner
            val ready=m.paperDraftDeskReadFor(owner) as? DraftDeskRead.Ready
            val active=m.activeRecoveryRead
            val recoveryMatches=if(wanted==null)active==ActiveRecoveryRead.Missing else
                (active as? ActiveRecoveryRead.Available)?.let{it.record==wanted&&it.canResume}==true
            if(m.expandedDestination==ExpandedDestination.DraftDesk&&m.readable&&!m.busy&&!m.saveRequested&&
                m.draft==null&&!m.showRecoveryPrompt&&m.activeRecoveryPrompt==null&&ready!=null&&
                ready.observation.canStartNew&&m.paperDraftDeskActionsEnabled(owner)&&recoveryMatches)Desk(owner,ready,active) else null
        }
        fun exactRaw():Boolean=notebook.isFile&&notebook.readBytes().contentEquals(expectedBook)&&
            (if(expectedJournal==null)!journal.exists() else journal.isFile&&journal.readBytes().contentEquals(expectedJournal))&&
            !explicit.exists()&&!media.exists()
        fun same(a:Desk?,b:Desk?):Boolean=a!=null&&b!=null&&a.owner===b.owner&&a.read===b.read&&a.active===b.active
        screen.waitUntil(30000){
            val shown=live()
            var focused=false;s.onActivity{a->focused=a.lifecycle.currentState==Lifecycle.State.RESUMED&&a.hasWindowFocus()}
            val root=inst.uiAutomation.rootInActiveWindow;val bounds=Rect();root?.getBoundsInScreen(bounds)
            val foreground=focused&&root!=null&&root.packageName?.toString()==ctx.packageName&&root.isVisibleToUser&&
                bounds==Rect(0,0,891,1980)&&!actualImeInsets(s)
            val now=SystemClock.uptimeMillis()
            if(shown==null||!foreground||!exactRaw()){
                previous=null;rootWindow=null;stableSince=0L;samples=0;false
            }else{
                val windowId=requireNotNull(root).windowId
                if(!same(previous,shown)||rootWindow!=windowId){
                    previous=shown;rootWindow=windowId;stableSince=now;samples=1
                }else samples++
                now-stableSince>=500&&samples>=2
            }
        }
        val ready=requireNotNull(previous);assertTrue(same(ready,live()));assertTrue(exactRaw())
        val root=requireNotNull(inst.uiAutomation.rootInActiveWindow);assertEquals(rootWindow,root.windowId)
        val bounds=Rect();root.getBoundsInScreen(bounds);assertEquals(Rect(0,0,891,1980),bounds)
        assertEquals(ctx.packageName,root.packageName?.toString());assertTrue(root.isVisibleToUser)
        var focused=false;s.onActivity{a->focused=a.lifecycle.currentState==Lifecycle.State.RESUMED&&a.hasWindowFocus()}
        assertTrue(focused&&!actualImeInsets(s));assertTrue(same(ready,live()));assertTrue(exactRaw())
        // Read-only readiness diagnostic; existing exact semantic targets,
        // actual frame-commit captures and full persistence proof still follow.
        File(dir,"$name.json").writeText(JSONObject().put("actualRoute","DraftDesk")
            .put("actualCurrentOwnerAndRead",true).put("actualActivityResumedAndFocused",focused)
            .put("actualRootWindowId",root.windowId).put("actualRootPackage",root.packageName?.toString())
            .put("actualRootBounds",org.json.JSONArray(listOf(bounds.left,bounds.top,bounds.right,bounds.bottom)))
            .put("actualSamples",samples).put("actualStableMillis",SystemClock.uptimeMillis()-stableSince)
            .put("actualJournalSHA256",expectedJournal?.let(::sha)?:JSONObject.NULL)
            .put("actualNotebookSHA256",sha(expectedBook)).put("actualNoOtherCheckpoint",true).toString())
    }
    private fun actualBook()=Notebook(notebook.toPath()).snapshot()
    private fun actualJournal()=ActiveDraftRecoveryStore(journal.toPath()).load()
    private fun noOtherCheckpoint(){assertFalse(explicit.exists());assertFalse(media.exists())}
    private fun preflight(first:Boolean):String{
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        val theme=requireNotNull(InstrumentationRegistry.getArguments().getString("paperTheme"))
        assertTrue(theme in listOf("Light","Dark"))
        assertTrue(Build.VERSION.SDK_INT==35&&Build.HARDWARE in setOf("ranchu","goldfish")&&
            (Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertTrue(dir.isDirectory||dir.mkdirs())
        if(first){
            assertFalse(notebook.exists());assertFalse(journal.exists());noOtherCheckpoint()
            assertFalse(File(dir,"phase1-ready.json").exists());assertFalse(File(dir,"native-stages.txt").exists())
            assertFalse(privateReady.exists());assertFalse(privateReadyTemp.exists())
            assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        }
        val ui=inst.uiAutomation;val info=ui.serviceInfo;info.flags=info.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;ui.setServiceInfo(info)
        return theme
    }
    private fun verifyTheme(s:ActivityScenario<NotesActivity>,wanted:String){
        idle(s);s.onActivity{a->
            assertEquals(wanted=="Dark",(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES)
            assertEquals(GrapseeAppearanceStyle.Paper,ViewModelProvider(a)[NotesModel::class.java].appearanceStyle)
        }
    }
    private fun saveNew(s:ActivityScenario<NotesActivity>,title:String,body:String):Note{
        await("home-new-note");tap("home-new-note");await("editor-title")
        val id=requireNotNull(model(s){it.draft?.draftId})
        type(s,"editor-title",title,id);type(s,"editor-body",body,id)
        val shown=requireNotNull(model(s){it.draft});assertEquals(title,shown.title);assertEquals(body,shown.body);assertNull(shown.original)
        tap("editor-save")
        screen.waitUntil(30000){model(s){it.readable&&!it.busy&&it.draft==null}&&actualBook().notes.any{it.id==id&&committedDraftMatches(it,shown)}}
        val saved=actualBook().notes.single{it.id==id};assertTrue(committedDraftMatches(saved,shown))
        noOtherCheckpoint();return saved
    }
    private fun openOriginal(s:ActivityScenario<NotesActivity>,note:Note):Draft{
        tap("home-note-${note.id}")
        screen.waitUntil(30000){model(s){it.expandedDestination==ExpandedDestination.Detail(note.id)&&it.readable&&!it.busy&&it.draft==null}}
        tap("detail-edit");await("editor-title");idle(s)
        val draft=requireNotNull(model(s){it.draft});assertEquals(note.id,draft.original?.id)
        assertEquals(note.title,draft.title);assertEquals(note.body,draft.body)
        return draft
    }
    private fun waitDurable(s:ActivityScenario<NotesActivity>,wanted:Draft):ActiveDraftRecovery{
        screen.waitUntil(30000){model(s){m->
            (m.activeEditorRecoveryStatus as? ActiveEditorRecoveryStatus.Durable)?.record?.draft==wanted&&
                m.activeRecoveryLastDurable?.draft==wanted&&m.draft==wanted
        }&&runCatching{actualJournal()?.draft==wanted}.getOrDefault(false)}
        return requireNotNull(actualJournal()).also{assertEquals(wanted,it.draft)}
    }
    private fun capture(s:ActivityScenario<NotesActivity>,name:String,dialog:Boolean=false){
        screen.waitForIdle()
        screen.waitUntil(25000){val pkg=inst.uiAutomation.rootInActiveWindow?.packageName?.toString()
            val window=if(dialog)inst.uiAutomation.windows.any{it.type==AccessibilityWindowInfo.TYPE_APPLICATION&&(it.isActive||it.isFocused)&&it.root?.packageName?.toString()==ctx.packageName}
                else {var focus=false;s.onActivity{focus=it.hasWindowFocus()};focus}
            pkg==ctx.packageName&&window&&!nativeIme(s)
        }
        if(!dialog)repeat(2){
            val committed=java.util.concurrent.CountDownLatch(1);var registered=false
            s.onActivity{a->val view=a.window.decorView
                if(view.isHardwareAccelerated&&view.isShown&&view.hasWindowFocus()){
                    view.viewTreeObserver.registerFrameCommitCallback{committed.countDown()};registered=true;view.postInvalidateOnAnimation()
                }}
            assertTrue(registered&&committed.await(3,java.util.concurrent.TimeUnit.SECONDS))
        }
        inst.uiAutomation.waitForIdle(100,3000)
        val root=requireNotNull(inst.uiAutomation.rootInActiveWindow);assertEquals(ctx.packageName,root.packageName?.toString())
        val hierarchy=StringBuilder("actual foreground package=${root.packageName}\n")
        fun append(n:AccessibilityNodeInfo,depth:Int){if(depth>60)return;val b=Rect();n.getBoundsInScreen(b)
            hierarchy.append("  ".repeat(depth)).append(n.className).append(" ").append(n.viewIdResourceName)
                .append(" bounds=").append(b.toShortString()).append(" text=").append(n.text).append(" contentDescription=").append(n.contentDescription)
                .append(" enabled=").append(n.isEnabled).append('\n')
            for(i in 0 until n.childCount)n.getChild(i)?.let{append(it,depth+1)}}
        append(root,0);File(dir,"$name-hierarchy.txt").writeText(hierarchy.toString())
        val raw=requireNotNull(inst.uiAutomation.takeScreenshot());try{assertEquals(891,raw.width);assertEquals(1980,raw.height)
            File(dir,"$name.png").outputStream().use{assertTrue(raw.compress(Bitmap.CompressFormat.PNG,100,it))}}
        finally{raw.recycle()}
    }
    private fun actualFailure(s:ActivityScenario<NotesActivity>,label:String,original:Throwable){
        runCatching{
            val info=JSONObject().put("actualPhase",label).put("actualRootPackage",
                inst.uiAutomation.rootInActiveWindow?.packageName?.toString()?:JSONObject.NULL)
            s.onActivity{a->val m=ViewModelProvider(a)[NotesModel::class.java]
                info.put("actualLifecycle",a.lifecycle.currentState.name).put("actualActivityFocus",a.hasWindowFocus())
                    .put("actualRoute",m.expandedDestination.toString()).put("actualDraftId",m.draft?.draftId?:JSONObject.NULL)
                    .put("actualPrompt",m.activeRecoveryPrompt!=null).put("actualBusy",m.busy)
                    .put("actualRecoveryStatus",m.activeEditorRecoveryStatus.javaClass.simpleName)
            }
            info.put("actualJournalPresent",journal.isFile).put("actualExplicitPresent",explicit.isFile)
                .put("actualMediaPresent",media.isFile)
            File(dir,"$label-live-failure-state.json").writeText(info.toString())
            val root=inst.uiAutomation.rootInActiveWindow
            val lines=StringBuilder("actual failure foreground package=${root?.packageName}\n")
            fun append(n:AccessibilityNodeInfo,depth:Int){if(depth>60)return;val b=Rect();n.getBoundsInScreen(b)
                lines.append("  ".repeat(depth)).append(n.className).append(" ").append(n.viewIdResourceName)
                    .append(" bounds=").append(b.toShortString()).append(" text=").append(n.text)
                    .append(" contentDescription=").append(n.contentDescription).append(" enabled=").append(n.isEnabled).append('\n')
                for(i in 0 until n.childCount)n.getChild(i)?.let{append(it,depth+1)}}
            root?.let{append(it,0)};File(dir,"$label-live-failure-hierarchy.txt").writeText(lines.toString())
            val raw=requireNotNull(inst.uiAutomation.takeScreenshot())
            try{File(dir,"$label-live-failure.png").outputStream().use{assertTrue(raw.compress(Bitmap.CompressFormat.PNG,100,it))}}
            finally{raw.recycle()}
        }.exceptionOrNull()?.let(original::addSuppressed)
    }
    private fun writeReady(info:JSONObject){
        val bytes=info.toString().toByteArray(Charsets.UTF_8)
        fun writeAtomic(temp:File,ready:File){
            assertFalse(temp.exists());assertFalse(ready.exists())
            FileOutputStream(temp).use{it.write(bytes);it.fd.sync()}
            assertTrue(temp.renameTo(ready));assertTrue(ready.isFile);assertFalse(temp.exists())
            assertArrayEquals(bytes,ready.readBytes())
        }
        val external=File(dir,"phase1-ready.json")
        // Complete the real native external artifact first. Only then
        // publish the exact same bytes as the one authoritative private
        // host readiness marker, after the actual STOPPED checkpoint.
        writeAtomic(File(dir,"phase1-ready.tmp"),external)
        writeAtomic(privateReadyTemp,privateReady)
        assertArrayEquals(external.readBytes(),privateReady.readBytes())
    }

    @Test fun testActualPhase1CheckpointBeforeProcessStop(){
        val theme=preflight(true);val actualPid=Process.myPid()
        ActivityScenario.launch(NotesActivity::class.java).use{s->try{
            verifyTheme(s,theme);assertTrue(actualBook().notes.isEmpty())
            stage("actual phase1 fresh native Paper $theme")
            val initial=saveNew(s,originalTitle,originalBody)
            assertEquals(1,actualBook().notes.size);assertFalse(journal.exists())
            val edit=openOriginal(s,initial)
            val before=actualBook();val original=before.notes.single{it.id==initial.id}
            assertEquals(original,edit.original)
            val oldRaw=notebook.readBytes();File(dir,"phase1-notebook-before-interruption.json").writeBytes(oldRaw)
            assertEquals(1,before.notes.size);noOtherCheckpoint()
            type(s,"editor-title",interruptedTitle,edit.draftId);type(s,"editor-body",earlierBody,edit.draftId)
            val earlier=requireNotNull(model(s){it.draft});assertEquals(earlierBody,earlier.body)
            val protectedEarlier=waitDurable(s,earlier)
            tap("editor-more");tap("editor-recovery-status")
            exactText("editor-active-recovery-status","Current draft recovery copy saved.")
            await("editor-active-recovery-last-protected")
            capture(s,"phase1-actual-recovery-status",dialog=true)
            assertEquals(earlier,model(s){it.draft})
            physicalBack();screen.waitUntil(25000){exists("editor-recovery-status")}
            physicalBack();absent("editor-recovery-status")
            assertEquals(earlier,model(s){it.draft})
            // Last native editing event immediately precedes the real
            // lifecycle stop; no manual "Save Draft" or test store write.
            type(s,"editor-body",latestBody,edit.draftId,hide=false)
            val latest=requireNotNull(model(s){it.draft})
            assertEquals(edit.draftId,latest.draftId);assertEquals(interruptedTitle,latest.title);assertEquals(latestBody,latest.body)
            s.moveToState(Lifecycle.State.CREATED)
            assertEquals(Lifecycle.State.CREATED,s.state)
            val until=SystemClock.uptimeMillis()+30000L
            var stopped:ActiveDraftRecovery?=null
            while(SystemClock.uptimeMillis()<until&&stopped==null){
                var actualStopped=false;var live:Draft?=null;var durable:ActiveDraftRecovery?=null
                s.onActivity{a->val m=ViewModelProvider(a)[NotesModel::class.java]
                    actualStopped=a.lifecycle.currentState==Lifecycle.State.CREATED&&!a.hasWindowFocus()
                    live=m.draft;durable=(m.activeEditorRecoveryStatus as? ActiveEditorRecoveryStatus.Durable)?.record}
                val onDisk=runCatching{actualJournal()}.getOrNull()
                if(actualStopped&&live==latest&&durable==onDisk&&onDisk?.draft==latest)stopped=onDisk else SystemClock.sleep(100)
            }
            val record=requireNotNull(stopped){"Actual STOPPED latest durable journal never established"}
            assertEquals(protectedEarlier.sessionId,record.sessionId);assertTrue(record.sequence>protectedEarlier.sequence)
            assertNull(record.explicitBaseFingerprint);assertNull(record.mediaBaseToken);assertNull(record.mediaBaseFingerprint)
            assertEquals(original,record.draft.original);assertArrayEquals(oldRaw,notebook.readBytes());assertEquals(before,actualBook())
            noOtherCheckpoint()
            val journalRaw=journal.readBytes();File(dir,"phase1-journal-stopped.json").writeBytes(journalRaw)
            stage("actual phase1 stopped latest durable journal ready for host process stop")
            writeReady(JSONObject().put("pid",actualPid).put("actualLifecycle","CREATED").put("actualStopped",true)
                .put("noteId",original.id).put("draftId",latest.draftId).put("sessionId",record.sessionId).put("sequence",record.sequence)
                .put("earlierSequence",protectedEarlier.sequence).put("originalNotebookSHA256",sha(oldRaw)).put("journalSHA256",sha(journalRaw)))
            // Must be killed while this exact live process is still blocked.
            // A normal test exit or timeout is always a failure.
            val stopDeadline=SystemClock.uptimeMillis()+180000L
            while(SystemClock.uptimeMillis()<stopDeadline){assertEquals(actualPid,Process.myPid());SystemClock.sleep(250)}
            fail("Actual host force-stop was not observed before bounded timeout")
        }catch(failure:Throwable){actualFailure(s,"phase1",failure);throw failure}}
    }

    @Test fun testActualPhase2ResumeAfterProcessStop(){
        val theme=preflight(false);val external=File(dir,"phase1-ready.json").readBytes()
        assertTrue(privateReady.isFile);assertFalse(privateReadyTemp.exists())
        assertArrayEquals(external,privateReady.readBytes())
        val prior=JSONObject(String(external,Charsets.UTF_8))
        val pid=Process.myPid();assertNotEquals(prior.getInt("pid"),pid)
        assertTrue(prior.getBoolean("actualStopped"));assertEquals("CREATED",prior.getString("actualLifecycle"))
        val oldRaw=File(dir,"phase1-notebook-before-interruption.json").readBytes()
        val originalJournal=File(dir,"phase1-journal-stopped.json").readBytes()
        assertEquals(prior.getString("originalNotebookSHA256"),sha(oldRaw));assertEquals(prior.getString("journalSHA256"),sha(originalJournal))
        assertArrayEquals(oldRaw,notebook.readBytes());assertArrayEquals(originalJournal,journal.readBytes());noOtherCheckpoint()
        val interrupted=requireNotNull(actualJournal())
        assertEquals(prior.getString("draftId"),interrupted.draft.draftId);assertEquals(prior.getString("sessionId"),interrupted.sessionId)
        assertEquals(prior.getLong("sequence"),interrupted.sequence)
        assertEquals(interruptedTitle,interrupted.draft.title);assertEquals(latestBody,interrupted.draft.body)
        val originalBook=actualBook();val original=originalBook.notes.single()
        assertEquals(prior.getString("noteId"),original.id);assertEquals(original,interrupted.draft.original)
        assertEquals(originalTitle,original.title);assertEquals(originalBody,original.body)
        ActivityScenario.launch(NotesActivity::class.java).use{s->try{
            verifyTheme(s,theme)
            screen.waitUntil(30000){model(s){m->
                m.draft==null&&!m.showRecoveryPrompt&&(m.activeRecoveryPrompt?.shown as? ActiveRecoveryRead.Available)?.let{it.record==interrupted&&it.canResume}==true
            }}
            exactText("active-recovery-title",interruptedTitle);target("active-recovery-resume")
            capture(s,"phase2-actual-initial-recovery",dialog=true)
            stage("actual phase2 different native process exact interrupted original recovery prompt")
            tap("active-recovery-later");absent("active-recovery-later")
            assertNull(model(s){it.draft});assertArrayEquals(originalJournal,journal.readBytes());assertArrayEquals(oldRaw,notebook.readBytes())
            stage("actual Later kept exact prior journal and original notebook")
            await("home-new-note");tap("home-new-note");await("editor-title")
            val bId=requireNotNull(model(s){it.draft?.draftId})
            assertNotEquals(interrupted.draft.draftId,bId)
            type(s,"editor-title",bTitle,bId);type(s,"editor-body",bBody,bId)
            val bDraft=requireNotNull(model(s){it.draft});assertEquals(bTitle,bDraft.title);assertEquals(bBody,bDraft.body)
            exactText("editor-active-recovery-warning","Earlier recovery copy kept. This editor is not protected yet.")
            assertArrayEquals(originalJournal,journal.readBytes());assertArrayEquals(oldRaw,notebook.readBytes())
            capture(s,"phase2-actual-earlier-copy-warning")
            tap("editor-save")
            screen.waitUntil(30000){model(s){it.readable&&!it.busy&&it.draft==null}&&actualBook().notes.size==2}
            val afterB=actualBook();val b=afterB.notes.single{it.id==bId};assertTrue(committedDraftMatches(b,bDraft))
            assertEquals(original,afterB.notes.single{it.id==original.id})
            assertEquals(originalBook,afterB.copy(notes=afterB.notes.filterNot{it.id==bId}))
            assertArrayEquals(originalJournal,journal.readBytes());assertEquals(interrupted,actualJournal());noOtherCheckpoint()
            val bRaw=notebook.readBytes();File(dir,"phase2-notebook-after-B.json").writeBytes(bRaw)
            File(dir,"phase2-journal-after-B.json").writeBytes(journal.readBytes())
            stage("actual B separately saved while exact earlier A journal and original note unchanged")
            await("home-new-note");tap("tab-more");tap("paper-more-draft-desk");await("paper-draft-desk")
            awaitCurrentDesk(s,interrupted,bRaw,originalJournal,"phase2-desk-recovery-ready")
            exactText("paper-draft-desk-active-title",interruptedTitle)
            val metrics=draftDeskMetrics(interrupted.draft)
            exactText("paper-draft-desk-active-words","${metrics.words} words")
            exactText("paper-draft-desk-active-characters","${metrics.characters} characters")
            exactText("paper-draft-desk-preview-hidden","Body preview is hidden.")
            capture(s,"phase2-actual-desk-recovery")
            target("paper-draft-desk-active-review");tap("paper-draft-desk-active-review")
            exactText("active-recovery-title",interruptedTitle);target("active-recovery-resume")
            screen.waitUntil(30000){model(s){m->(m.activeRecoveryPrompt?.shown as? ActiveRecoveryRead.Available)?.let{it.record==interrupted&&it.canResume}==true}}
            // Only the current Desk Review incarnation may authorize the
            // existing genuine native Resume touch. Capture actual identity
            // rather than confusing a structurally equal older read for it.
            target("active-recovery-resume")
            assertArrayEquals(bRaw,notebook.readBytes());assertArrayEquals(originalJournal,journal.readBytes());noOtherCheckpoint()
            val preResumeRaw=mapOf("notebook" to notebook.readBytes(),"journal" to journal.readBytes(),
                "explicit" to explicit.takeIf(File::isFile)?.readBytes(),"media" to media.takeIf(File::isFile)?.readBytes())
            val onDisk=actualJournal()
            model(s){m->actualRecoveryPreActionReadProof(m,interrupted,onDisk,"resume",preResumeRaw,File(dir,"phase2-pre-resume-read-identity.json"))}
            assertArrayEquals(bRaw,notebook.readBytes());assertArrayEquals(originalJournal,journal.readBytes());noOtherCheckpoint()
            stage("touch active-recovery-resume");node("active-recovery-resume").performTouchInput{click()}
            await("editor-title");idle(s)
            val resumed=requireNotNull(model(s){it.draft});assertEquals(interrupted.draft,resumed)
            node("editor-title").assertTextContains(interruptedTitle);node("editor-body").assertTextContains(latestBody)
            val claimed=requireNotNull(actualJournal());assertNotEquals(interrupted.sessionId,claimed.sessionId)
            assertEquals(interrupted.sequence,claimed.sequence);assertEquals(interrupted.draft,claimed.draft)
            assertArrayEquals(bRaw,notebook.readBytes());noOtherCheckpoint()
            val claimedRaw=journal.readBytes();File(dir,"phase2-journal-claimed.json").writeBytes(claimedRaw)
            capture(s,"phase2-actual-resumed-original")
            stage("actual Desk review and Resume claimed exact A draft without touching B notebook")
            tap("editor-save")
            screen.waitUntil(30000){model(s){it.readable&&!it.busy&&it.draft==null}&&!journal.exists()}
            val final=actualBook();val saved=final.notes.single{it.id==original.id}
            assertTrue(committedDraftMatches(saved,resumed));assertEquals(2,final.notes.size)
            assertEquals(b,final.notes.single{it.id==b.id})
            assertEquals(afterB.folders,final.folders);assertEquals(afterB.tags,final.tags);assertEquals(afterB.collections,final.collections)
            assertEquals(afterB.deletedNotes,final.deletedNotes)
            assertEquals(afterB.revisions.size+1,final.revisions.size)
            assertTrue(final.revisions.any{it.note==original})
            assertFalse(journal.exists());noOtherCheckpoint()
            val finalRaw=notebook.readBytes()
            await("paper-draft-desk");awaitCurrentDesk(s,null,finalRaw,null,"phase2-desk-empty-ready")
            target("paper-draft-desk-new");absent("paper-draft-desk-active-title");absent("paper-draft-desk-active-review")
            capture(s,"phase2-actual-saved-empty-desk");assertArrayEquals(finalRaw,notebook.readBytes())
            File(dir,"phase2-notebook-final.json").writeBytes(finalRaw)
            File(dir,"phase2-result.json").writeText(JSONObject().put("priorPid",prior.getInt("pid")).put("pid",pid)
                .put("noteId",saved.id).put("draftId",resumed.draftId).put("bNoteId",b.id).put("bDraftId",bDraft.draftId)
                .put("originalSessionId",interrupted.sessionId).put("claimedSessionId",claimed.sessionId).put("sequence",claimed.sequence)
                .put("originalNotebookSHA256",sha(oldRaw)).put("originalJournalSHA256",sha(originalJournal)).put("afterBNotebookSHA256",sha(bRaw))
                .put("claimedJournalSHA256",sha(claimedRaw)).put("finalNotebookSHA256",sha(finalRaw))
                .put("actualJournalAbsent",!journal.exists()).put("actualExplicitAbsent",!explicit.exists()).put("actualMediaAbsent",!media.exists())
                .put("actualOriginalRevisionRetained",true).put("actualSeparateBUnchanged",true).toString())
            stage("actual final Save published exact A once and retained exact B, recovery files absent")
        }catch(failure:Throwable){actualFailure(s,"phase2",failure);throw failure}}
    }
}
