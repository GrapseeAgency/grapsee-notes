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
import java.security.MessageDigest
import org.json.JSONObject
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

/** Actual API35 external DocumentsUI Cancel and protected draft ownership.
 * No document is selected, no broad grants are requested, and no process
 * death is claimed. This runs only on the separately authorized disposable
 * guest, never a user's device or existing notebook. */
@OptIn(ExperimentalTestApi::class)
class PaperActiveRecoveryMediaNativeTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-active-recovery-media-native")
    private val notebook get()=File(ctx.filesDir,"notes-v1.json")
    private val explicit get()=File(ctx.filesDir,"saved-editor-draft.json")
    private val media get()=File(ctx.filesDir,"handoff-editor-draft.json")
    private val journal get()=File(ctx.filesDir,"editor-active-recovery.json")
    private val aTitle="Paper media recovery QA Earlier A"
    private val aBody="Earlier A current writing\nCafé বাংলা"
    private val bTitle="Paper media recovery QA Separate B"
    private val bBody="Separate B latest text before picker"
    private val documents=setOf("com.google.android.documentsui","com.android.documentsui")
    private fun stage(value:String){
        val line="${SystemClock.uptimeMillis()} actual $value"
        File(dir,"native-stages.txt").appendText(line+"\n")
        android.util.Log.i("PaperActiveRecoveryMediaNative",line)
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
    private fun actualBook()=Notebook(notebook.toPath()).snapshot()
    private fun actualJournal()=ActiveDraftRecoveryStore(journal.toPath()).load()
    private fun noOtherCheckpoint(){assertFalse(explicit.exists());assertFalse(media.exists())}
    private fun preflight():String{
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        val theme=requireNotNull(InstrumentationRegistry.getArguments().getString("paperTheme"))
        assertTrue(theme in listOf("Light","Dark"))
        assertTrue(Build.VERSION.SDK_INT==35&&Build.HARDWARE in setOf("ranchu","goldfish")&&
            (Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertTrue(dir.isDirectory||dir.mkdirs())
        assertFalse(notebook.exists());assertFalse(journal.exists());noOtherCheckpoint()
        assertFalse(File(dir,"media-result.json").exists());assertFalse(File(dir,"native-stages.txt").exists())
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        val ui=inst.uiAutomation;val info=ui.serviceInfo;info.flags=info.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;ui.setServiceInfo(info)
        return theme
    }
    private fun verifyTheme(s:ActivityScenario<NotesActivity>,wanted:String){
        idle(s);s.onActivity{a->
            assertEquals(wanted=="Dark",(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES)
            assertEquals(GrapseeAppearanceStyle.Paper,ViewModelProvider(a)[NotesModel::class.java].appearanceStyle)
        }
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
            File(dir,"$label-live-failure-windows.txt").writeText(liveWindowDump())
            val ax=runCatching{liveAxWindows()};File(dir,"$label-live-failure-ax-windows.json").writeText(JSONObject().put("actualAxEnumerationAvailable",ax.isSuccess).put("actualAccessibilityWindows",ax.getOrElse{JSONArray()}).toString())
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
    private fun actualMedia()=DraftFileStore(media.toPath()).loadHandoff()
    private fun newDraft(s:ActivityScenario<NotesActivity>,title:String,body:String):Draft{
        await("home-new-note");tap("home-new-note");await("editor-title")
        val id=requireNotNull(model(s){it.draft?.draftId})
        type(s,"editor-title",title,id);type(s,"editor-body",body,id);idle(s)
        return requireNotNull(model(s){it.draft}).also{d->
            assertEquals(id,d.draftId);assertNull(d.original);assertEquals(title,d.title);assertEquals(body,d.body)
            assertTrue(d.attachments.isEmpty());assertTrue(d.stickers.isEmpty())
        }
    }
    private fun foregroundPackage()=inst.uiAutomation.rootInActiveWindow?.packageName?.toString()
    private fun waitActual(timeout:Long=30000,predicate:()->Boolean){
        val deadline=SystemClock.uptimeMillis()+timeout
        while(SystemClock.uptimeMillis()<deadline){if(predicate())return;SystemClock.sleep(80)}
        assertTrue("Actual bounded external Activity/store condition did not occur",predicate())
    }
    private data class PickerFocusProof(val owner:String,val dump:String,val summary:JSONObject)
    private fun liveWindowDump():String=ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("dumpsys window")).use{it.readBytes().toString(Charsets.UTF_8)}
    private fun liveAxWindows():JSONArray=JSONArray().apply{
        inst.uiAutomation.windows.forEach{w->put(JSONObject().put("id",w.id).put("type",w.type).put("active",w.isActive).put("focused",w.isFocused).put("package",w.root?.packageName?.toString()?:JSONObject.NULL))}
    }
    private fun focusedPickerDump(dump:String,owner:String):Boolean{
        val lines=dump.lineSequence().map{it.trim()}.toList()
        val component=Regex.escape(owner+"/com.android.documentsui.picker.PickActivity")
        val focus=lines.filter{it.startsWith("mCurrentFocus=")};val app=lines.filter{it.startsWith("mFocusedApp=")};val displays=lines.filter{it.startsWith("mTopFocusedDisplayId=")}
        return focus.size==1&&Regex("mCurrentFocus=Window\\{[^\\r\\n]+ u0 $component\\}").matches(focus.single())&&
            app.size==1&&Regex("mFocusedApp=ActivityRecord\\{[^\\r\\n]+ u0 $component t[0-9]+\\}").matches(app.single())&&displays==listOf("mTopFocusedDisplayId=0")
    }
    private fun currentPickerFocus(s:ActivityScenario<NotesActivity>,draft:Draft,expected:String?=null):PickerFocusProof?{
        val root=inst.uiAutomation.rootInActiveWindow?:return null
        val owner=root.packageName?.toString()?:return null
        val bounds=Rect();root.getBoundsInScreen(bounds)
        if(owner !in documents||(expected!=null&&owner!=expected)||bounds!=Rect(0,0,891,1980)||!root.isVisibleToUser)return null
        val dump=liveWindowDump();if(!focusedPickerDump(dump,owner))return null
        var state:Lifecycle.State?=null;var focused=true;var current:Draft?=null
        s.onActivity{a->state=a.lifecycle.currentState;focused=a.hasWindowFocus();current=ViewModelProvider(a)[NotesModel::class.java].draft}
        // A genuine full-screen external DocumentsUI Activity may leave
        // its source STARTED (paused) or CREATED (stopped). Never accept a
        // focused/resumed or destroyed source; same draft/raw/WM/AX still bind.
        if(state !in setOf(Lifecycle.State.STARTED,Lifecycle.State.CREATED)||focused||current!=draft)return null
        val enumerated=runCatching{liveAxWindows()};val windows=enumerated.getOrElse{JSONArray()};val later=inst.uiAutomation.rootInActiveWindow?:return null
        val laterBounds=Rect();later.getBoundsInScreen(laterBounds)
        if(later.packageName?.toString()!=owner||later.windowId!=root.windowId||laterBounds!=bounds||!later.isVisibleToUser)return null
        val summary=JSONObject().put("actualOwner",owner).put("actualRootWindowId",root.windowId)
            .put("actualRootBounds",JSONArray(listOf(bounds.left,bounds.top,bounds.right,bounds.bottom)))
            .put("actualActivityState",state!!.name).put("actualActivityFocused",focused).put("actualDraftId",draft.draftId)
            .put("actualPid",Process.myPid()).put("actualUptimeMillis",SystemClock.uptimeMillis())
            .put("actualWindowDumpSHA256",sha(dump.toByteArray(Charsets.UTF_8))).put("actualAxEnumerationAvailable",enumerated.isSuccess).put("actualAccessibilityWindows",windows)
        return PickerFocusProof(owner,dump,summary)
    }
    private fun retainFocus(name:String,proof:PickerFocusProof){
        File(dir,"$name-focus.txt").writeText(proof.dump)
        File(dir,"$name-focus.json").writeText(proof.summary.toString())
    }
    private fun captureDocuments(s:ActivityScenario<NotesActivity>,draft:Draft,name:String):String{
        inst.uiAutomation.waitForIdle(100,3000)
        var proof:PickerFocusProof?=null
        waitActual{currentPickerFocus(s,draft).also{proof=it}!=null}
        val current=requireNotNull(proof);val owner=current.owner
        retainFocus("$name-capture",current)
        val root=requireNotNull(inst.uiAutomation.rootInActiveWindow);assertEquals(owner,root.packageName?.toString())
        val hierarchy=StringBuilder("actual foreground package=$owner\n")
        fun append(n:AccessibilityNodeInfo,depth:Int){if(depth>60)return;val b=Rect();n.getBoundsInScreen(b)
            hierarchy.append("  ".repeat(depth)).append(n.className).append(" ").append(n.viewIdResourceName)
                .append(" bounds=").append(b.toShortString()).append(" text=").append(n.text).append(" contentDescription=").append(n.contentDescription)
                .append(" enabled=").append(n.isEnabled).append('\n')
            for(i in 0 until n.childCount)n.getChild(i)?.let{append(it,depth+1)}}
        append(root,0);File(dir,"$name-hierarchy.txt").writeText(hierarchy.toString())
        val raw=requireNotNull(inst.uiAutomation.takeScreenshot());try{assertEquals(891,raw.width);assertEquals(1980,raw.height)
            File(dir,"$name.png").outputStream().use{assertTrue(raw.compress(Bitmap.CompressFormat.PNG,100,it))}}
        finally{raw.recycle()}
        assertNotNull("Same actual OS focused DocumentsUI after native capture",currentPickerFocus(s,draft,owner));return owner
    }
    private fun openNativePicker(s:ActivityScenario<NotesActivity>,d:Draft):MediaHandoffRecord{
        assertEquals(d,model(s){it.draft});assertFalse(nativeIme(s));tap("editor-attach")
        waitActual{foregroundPackage() in documents&&runCatching{actualMedia()?.draft==d}.getOrDefault(false)}
        val actual=requireNotNull(actualMedia());assertEquals(d,actual.draft)
        assertEquals("picker",actual.ticket.kind);assertEquals(d.draftId,actual.ticket.draftId)
        assertNull(actual.ticket.expectedSavedFingerprint);assertFalse(explicit.exists());assertFalse(notebook.exists())
        return actual
    }
    private fun waitStableNativePicker(s:ActivityScenario<NotesActivity>,draft:Draft,owner:String,name:String,journalRaw:ByteArray,mediaRaw:ByteArray){
        // Require actual WindowManager PickActivity and AX root together,
        // not the potentially unavailable/stale accessibility windows list.
        // Every sample independently verifies current source Activity and raw ownership.
        var stable=0L;var count=0;var finished=0L
        waitActual(30000){
            val exact=runCatching{currentPickerFocus(s,draft,owner)!=null&&
                journal.readBytes().contentEquals(journalRaw)&&media.readBytes().contentEquals(mediaRaw)&&
                !notebook.exists()&&!explicit.exists()}.getOrDefault(false)
            if(!exact){stable=0;count=0;false}else{val now=SystemClock.uptimeMillis();if(stable==0L)stable=now;count++;if(now-stable>=2500&&count>=2){finished=now;true}else false}
        }
        File(dir,"$name-focus-dwell.json").writeText(JSONObject().put("actualOwner",owner).put("actualPid",Process.myPid())
            .put("actualDraftId",draft.draftId).put("actualStartUptimeMillis",stable).put("actualEndUptimeMillis",finished)
            .put("actualSamples",count).put("actualJournalSHA256",sha(journalRaw)).put("actualMediaSHA256",sha(mediaRaw)).toString())
    }
    private fun cancelNativePicker(s:ActivityScenario<NotesActivity>,d:Draft,owner:String,name:String,journalRaw:ByteArray,mediaRaw:ByteArray){
        // Exactly one real system Back only while independently current OS
        // focus, AX foreground, paused source and both exact raw owners agree.
        val proof=requireNotNull(currentPickerFocus(s,d,owner));assertArrayEquals(journalRaw,journal.readBytes());assertArrayEquals(mediaRaw,media.readBytes());assertFalse(notebook.exists());assertFalse(explicit.exists())
        retainFocus("$name-back",proof)
        assertEquals(owner,foregroundPackage())
        stage("actual physical Back on native DocumentsUI $owner");physicalBack()
        waitActual{foregroundPackage()==ctx.packageName&&s.state==Lifecycle.State.RESUMED}
        await("editor-title");idle(s);assertEquals(d,model(s){it.draft});assertFalse(nativeIme(s))
    }
    private fun retain(name:String,file:File):ByteArray=file.readBytes().also{raw->assertTrue(raw.isNotEmpty());File(dir,name).writeBytes(raw)}
    @Test fun testActualExternalPickerCancelProtectsCurrentAndEarlierRecovery(){
        val theme=preflight();val pid=Process.myPid()
        lateinit var firstModel:NotesModel;lateinit var a:Draft;lateinit var aAfter:ActiveDraftRecovery
        lateinit var aBeforeRaw:ByteArray;lateinit var aPickerRaw:ByteArray;lateinit var aPickerMediaRaw:ByteArray;lateinit var aAfterRaw:ByteArray
        lateinit var aBefore:ActiveDraftRecovery;lateinit var aPicker:ActiveDraftRecovery
        lateinit var aProvider:String
        val first=ActivityScenario.launch(NotesActivity::class.java)
        first.use{s->try{
            verifyTheme(s,theme);firstModel=model(s){it};stage("actual disposable recovery media Paper $theme")
            a=newDraft(s,aTitle,aBody);aBefore=waitDurable(s,a)
            assertNull(aBefore.explicitBaseFingerprint);assertNull(aBefore.mediaBaseToken);assertNull(aBefore.mediaBaseFingerprint)
            assertFalse(notebook.exists());noOtherCheckpoint()
            aBeforeRaw=retain("a-before-picker-journal.json",journal)
            val aMedia=openNativePicker(s,a)
            waitActual{runCatching{actualJournal()?.let{j->j.draft==a&&j.mediaBaseToken==aMedia.ticket.token}==true}.getOrDefault(false)}
            aPicker=requireNotNull(actualJournal());assertNotEquals(aBefore.sessionId,aPicker.sessionId)
            assertEquals(a,aPicker.draft);assertNull(aPicker.explicitBaseFingerprint);assertEquals(aMedia.ticket.token,aPicker.mediaBaseToken)
            aPickerRaw=retain("a-picker-journal.json",journal);aPickerMediaRaw=retain("a-picker-media.json",media)
            assertEquals(sha(aPickerMediaRaw),aPicker.mediaBaseFingerprint)
            aProvider=captureDocuments(s,a,"a-picker-documents")
            waitStableNativePicker(s,a,aProvider,"a-picker-documents",aPickerRaw,aPickerMediaRaw)
            stage("actual A native picker owns exact durable media and journal bridge")
            cancelNativePicker(s,a,aProvider,"a-picker-documents",aPickerRaw,aPickerMediaRaw)
            screen.waitUntil(30000){!media.exists()&&runCatching{actualJournal()?.let{j->j.draft==a&&j.mediaBaseToken==null}==true}.getOrDefault(false)}
            aAfter=waitDurable(s,a);assertNotEquals(aPicker.sessionId,aAfter.sessionId)
            assertNull(aAfter.explicitBaseFingerprint);assertNull(aAfter.mediaBaseToken);assertNull(aAfter.mediaBaseFingerprint)
            assertEquals(a,aAfter.draft);noOtherCheckpoint();assertFalse(notebook.exists())
            aAfterRaw=retain("a-after-cancel-journal.json",journal)
            capture(s,"a-after-cancel-actual-editor")
            stage("actual A native Cancel left exact current journal durable and media absent")
        }catch(failure:Throwable){actualFailure(s,"a",failure);throw failure}}
        assertEquals(Lifecycle.State.DESTROYED,first.state);assertEquals(pid,Process.myPid())
        assertArrayEquals(aAfterRaw,journal.readBytes());assertFalse(notebook.exists());noOtherCheckpoint()
        stage("actual A Activity destroyed without Save or Discard, exact recovery bytes kept")
        ActivityScenario.launch(NotesActivity::class.java).use{s->try{
            verifyTheme(s,theme);assertNotSame(firstModel,model(s){it});assertEquals(pid,Process.myPid())
            screen.waitUntil(30000){model(s){m->m.draft==null&&(m.activeRecoveryPrompt?.shown as? ActiveRecoveryRead.Available)?.let{it.record==aAfter&&it.canResume}==true}}
            exactText("active-recovery-title",aTitle);tap("active-recovery-later");absent("active-recovery-later")
            assertArrayEquals(aAfterRaw,journal.readBytes());assertFalse(notebook.exists());noOtherCheckpoint()
            stage("actual new Activity Later kept exact A journal")
            val b=newDraft(s,bTitle,bBody);assertNotEquals(a.draftId,b.draftId)
            exactText("editor-active-recovery-warning","Earlier recovery copy kept. This editor is not protected yet.")
            assertArrayEquals(aAfterRaw,journal.readBytes());noOtherCheckpoint();assertFalse(notebook.exists())
            val bMedia=openNativePicker(s,b);assertEquals(b,bMedia.draft)
            assertArrayEquals(aAfterRaw,journal.readBytes());val bPickerMediaRaw=retain("b-picker-media.json",media)
            val bProvider=captureDocuments(s,b,"b-picker-documents")
            waitStableNativePicker(s,b,bProvider,"b-picker-documents",aAfterRaw,bPickerMediaRaw)
            stage("actual B native picker owns separate exact media while earlier A journal kept")
            cancelNativePicker(s,b,bProvider,"b-picker-documents",aAfterRaw,bPickerMediaRaw)
            // The exact retained actual B media warning must still be truthful
            // after the ordinary scheduled checkpoint settles, not only during
            // a transient frame immediately after the native Cancel callback.
            var stable=0L
            screen.waitUntil(30000){
                val exact=runCatching{actualMedia()==bMedia&&media.readBytes().contentEquals(bPickerMediaRaw)&&journal.readBytes().contentEquals(aAfterRaw)}.getOrDefault(false)
                val shown=model(s){m->m.draft==b&&!m.busy&&m.activeEditorRecoveryStatus==ActiveEditorRecoveryStatus.MediaKept}
                if(!exact||!shown){stable=0;false}else{val now=SystemClock.uptimeMillis();if(stable==0L)stable=now;now-stable>=2500}
            }
            exactText("editor-active-recovery-warning","The media recovery copy is kept. Later edits may need protection.")
            assertEquals(bMedia,actualMedia());assertArrayEquals(bPickerMediaRaw,media.readBytes());assertArrayEquals(aAfterRaw,journal.readBytes())
            assertFalse(notebook.exists());assertFalse(explicit.exists())
            val bAfterMediaRaw=retain("b-after-cancel-media.json",media)
            retain("b-after-cancel-earlier-A.json",journal)
            capture(s,"b-after-cancel-actual-warning")
            stage("actual B native Cancel retained exact own media and earlier A journal after checkpoint settled")
            tap("editor-save")
            screen.waitUntil(30000){model(s){m->m.readable&&!m.busy&&m.draft==null}&&actualBook().notes.any{committedDraftMatches(it,b)}&&journal.isFile&&!media.exists()&&!explicit.exists()}
            val final=actualBook();val saved=final.notes.single();assertTrue(committedDraftMatches(saved,b));assertEquals(b.draftId,saved.id)
            assertArrayEquals(aAfterRaw,journal.readBytes());assertEquals(aAfter,actualJournal());noOtherCheckpoint()
            val finalBookRaw=retain("b-final-notebook.json",notebook);retain("b-final-earlier-A.json",journal)
            await("home-new-note");tap("tab-more");tap("paper-more-draft-desk");await("paper-draft-desk")
            exactText("paper-draft-desk-active-title",aTitle);exactText("paper-draft-desk-preview-hidden","Body preview is hidden.")
            target("paper-draft-desk-active-review");capture(s,"b-final-actual-desk")
            assertArrayEquals(finalBookRaw,notebook.readBytes());assertArrayEquals(aAfterRaw,journal.readBytes());noOtherCheckpoint()
            File(dir,"media-result.json").writeText(JSONObject().put("actualPid",pid).put("actualNewActivityModel",true)
                .put("aDraftId",a.draftId).put("bDraftId",b.draftId).put("bNoteId",saved.id)
                .put("aBeforeSession",aBefore.sessionId).put("aPickerSession",aPicker.sessionId).put("aAfterSession",aAfter.sessionId)
                .put("aBeforeJournalSHA256",sha(aBeforeRaw)).put("aPickerJournalSHA256",sha(aPickerRaw)).put("aPickerMediaSHA256",sha(aPickerMediaRaw))
                .put("aAfterJournalSHA256",sha(aAfterRaw)).put("bPickerMediaSHA256",sha(bPickerMediaRaw)).put("bAfterMediaSHA256",sha(bAfterMediaRaw))
                .put("bFinalNotebookSHA256",sha(finalBookRaw)).put("actualAProvider",aProvider).put("actualBProvider",bProvider)
                .put("actualAJournalKept",true).put("actualBMediaRemovedAfterSave",!media.exists()).put("actualExplicitAbsent",!explicit.exists()).toString())
            stage("actual B Save kept exact A journal and genuine Draft Desk review with no media or explicit copy")
        }catch(failure:Throwable){actualFailure(s,"b",failure);throw failure}}
    }
}
