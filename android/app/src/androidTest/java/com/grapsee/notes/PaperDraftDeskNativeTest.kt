package com.grapsee.notes

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.WindowInsets
import android.view.accessibility.AccessibilityWindowInfo
import android.view.accessibility.AccessibilityNodeInfo
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.security.MessageDigest
import org.json.JSONObject
import java.text.DateFormat
import java.util.Date

/** Real in-app Draft desk. Fresh disposable guest, genuine native writer,
 * actual explicit private draft, live desk/config/owner, and durable Save.
 * No system widget, fake draft/sample data, process-kill or media claim. */
@RunWith(AndroidJUnit4::class)
class PaperDraftDeskNativeTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-draft-desk-native")
    private val disk get()=File(ctx.filesDir,"notes-v1.json")
    private val explicit get()=File(ctx.filesDir,"saved-editor-draft.json")
    private val media get()=File(ctx.filesDir,"handoff-editor-draft.json")
    private val prefs get()=ctx.getSharedPreferences("paper-draft-desk",Context.MODE_PRIVATE)
    private val title="Paper Desk QA Café"
    private val body="Blue paper\nCafé garden"
    private fun stage(value:String){
        val line="${SystemClock.uptimeMillis()} actual $value"
        File(dir,"native-stages.txt").appendText("$line\n");android.util.Log.i("PaperDraftDeskNative",line)
    }
    private fun node(tag:String)=screen.onNodeWithTag(tag,useUnmergedTree=true)
    private fun exists(tag:String)=screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().size==1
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
        await(tag);node(tag).assertIsEnabled();assertTrue("Actual complete target $tag",full(tag))
        val b=node(tag).fetchSemanticsNode().boundsInRoot;val d=ctx.resources.displayMetrics.density
        assertTrue("Actual full48 $tag ${b.width/d}x${b.height/d}",b.width/d>=47.98f&&b.height/d>=47.98f)
    }
    private fun tap(tag:String){target(tag);stage("touch $tag");node(tag).performTouchInput{click()}}
    private data class ActualRenderedAction(val nodeId:Int,val invoke:()->Boolean)
    private fun renderedAction(tag:String):ActualRenderedAction{
        target(tag);val actual=node(tag).fetchSemanticsNode();assertTrue(actual.id>0)
        return ActualRenderedAction(actual.id,requireNotNull(actual.config[SemanticsActions.OnClick].action))
    }
    private fun callback(tag:String):()->Boolean=renderedAction(tag).invoke
    private fun <T> model(s:ActivityScenario<NotesActivity>,read:(NotesModel)->T):T{
        var value:Any?=null
        s.onActivity{value=read(ViewModelProvider(it)[NotesModel::class.java])}
        @Suppress("UNCHECKED_CAST") return value as T
    }
    private fun idle(s:ActivityScenario<NotesActivity>)=screen.waitUntil(30000){model(s){it.readable&&!it.busy&&!it.saveRequested}}
    private fun ready(s:ActivityScenario<NotesActivity>):DraftDeskRead.Ready{
        screen.waitUntil(30000){model(s){m->!m.busy&&m.expandedDestination==ExpandedDestination.DraftDesk&&m.draft==null&&!m.showRecoveryPrompt&&m.paperDraftDeskReadFor(m.homeDeleteRouteOwner) is DraftDeskRead.Ready}}
        await("paper-draft-desk")
        return model(s){m->m.paperDraftDeskReadFor(m.homeDeleteRouteOwner) as DraftDeskRead.Ready}
    }
    private fun nativeIme(s:ActivityScenario<NotesActivity>):Boolean{
        var visible=false;s.onActivity{a->val i=a.window.decorView.rootWindowInsets;val t=WindowInsets.Type.ime()
            visible=i?.isVisible(t)==true||(i?.getInsets(t)?.bottom?:0)>0}
        return visible||inst.uiAutomation.windows.any{it.type==AccessibilityWindowInfo.TYPE_INPUT_METHOD}
    }
    private fun hideIme(s:ActivityScenario<NotesActivity>){
        if(nativeIme(s))ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
        var stable=0L;screen.waitUntil(20000){if(nativeIme(s)){stable=0;false}else{
            val time=SystemClock.uptimeMillis();if(stable==0L)stable=time;time-stable>=500}}
    }
    private fun type(s:ActivityScenario<NotesActivity>,tag:String,value:String,id:String){
        await(tag);if(!full(tag))node(tag).performScrollTo()
        node(tag).assertIsEnabled();node(tag).performTouchInput{click()}
        screen.waitUntil(15000){nativeIme(s)};node(tag).performTextReplacement(value)
        node(tag).assertTextContains(value);hideIme(s)
        assertEquals(id,model(s){it.draft?.draftId})
    }
    private fun exactText(tag:String,value:String){
        screen.waitUntil(30000){runCatching{node(tag).assertTextEquals(value);true}.getOrDefault(false)}
        if(!shown(tag)||!full(tag))node(tag).performScrollTo()
        await(tag);node(tag).assertTextEquals(value);assertTrue("Actual complete visible text $tag",full(tag))
    }
    private fun digest(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it.toInt() and 255)}
    private fun capture(s:ActivityScenario<NotesActivity>,name:String){
        screen.waitForIdle()
        screen.waitUntil(30000){
            var focus=false;s.onActivity{focus=it.hasWindowFocus()}
            focus&&!nativeIme(s)&&inst.uiAutomation.rootInActiveWindow?.packageName?.toString()==ctx.packageName
        }
        val root=requireNotNull(inst.uiAutomation.rootInActiveWindow)
        assertEquals(ctx.packageName,root.packageName?.toString())
        val hierarchy=StringBuilder("actual foreground package=${root.packageName}\n")
        fun append(n:AccessibilityNodeInfo,depth:Int){
            val b=Rect();n.getBoundsInScreen(b)
            hierarchy.append("  ".repeat(depth)).append(n.className).append(" ").append(n.viewIdResourceName)
                .append(" bounds=").append(b.toShortString()).append(" text=").append(n.text)
                .append(" contentDescription=").append(n.contentDescription).append(" enabled=").append(n.isEnabled).append('\n')
            for(i in 0 until n.childCount)n.getChild(i)?.let{append(it,depth+1)}
        }
        append(root,0)
        File(dir,"diagnostic-draft-desk-$name-hierarchy.txt").writeText(hierarchy.toString())
        val raw=requireNotNull(inst.uiAutomation.takeScreenshot())
        try{
            assertEquals(891,raw.width);assertEquals(1980,raw.height)
            File(dir,"diagnostic-draft-desk-$name.png").outputStream().use{assertTrue(raw.compress(Bitmap.CompressFormat.PNG,100,it))}
        }finally{raw.recycle()}
    }
    private fun exactSaved(d:Draft,bytes:ByteArray,oldBook:NotebookSnapshot,oldDisk:ByteArray?){
        assertArrayEquals(bytes,explicit.readBytes())
        assertEquals(d,DraftFileStore(explicit.toPath()).load())
        assertFalse(media.exists())
        assertEquals(oldBook,Notebook(disk.toPath()).snapshot())
        if(oldDisk==null)assertFalse(disk.exists())else assertArrayEquals(oldDisk,disk.readBytes())
    }
    private fun openDeskFromHome(s:ActivityScenario<NotesActivity>){
        idle(s)
        if(model(s){it.showRecoveryPrompt}){
            // Genuine existing recovery prompt -- Later preserves exact bytes.
            tap("editor-recovery-later");absent("editor-recovery-later")
        }
        if(model(s){it.expandedDestination}!=ExpandedDestination.DraftDesk){
            await("home-new-note");tap("tab-more");tap("paper-more-draft-desk")
        }
        ready(s)
    }
    /** Preserve the actual foreground and model/semantics state before
     * ActivityScenario closes on failure. Diagnostics never replace the
     * original strict assertion or permit a second action. */
    private fun captureDeskFailure(s:ActivityScenario<NotesActivity>,label:String,failure:Throwable){
        runCatching{
            val state=model(s){m->
                val owner=m.homeDeleteRouteOwner
                val read=m.paperDraftDeskReadFor(owner)
                JSONObject().put("route",m.expandedDestination.toString())
                    .put("read",read.javaClass.simpleName)
                    .put("canStartNew",(read as? DraftDeskRead.Ready)?.observation?.canStartNew?:false)
                    .put("actionsEnabled",m.paperDraftDeskActionsEnabled(owner))
                    .put("busy",m.busy).put("editorOpen",m.draft!=null)
                    .put("actualEditorDraftId",m.draft?.draftId?:JSONObject.NULL)
                    .put("actualReadIdentity",System.identityHashCode(read))
                    .put("actualReadDraftId",(read as? DraftDeskRead.Ready)?.snapshot?.explicit?.available()?.draftId?:JSONObject.NULL)
                    .put("actualConfigOpen",m.paperDraftDeskConfigFor(owner)!=null)
                    .put("actualPreview",m.paperDraftDeskShowPreview).put("showRecoveryPrompt",m.showRecoveryPrompt)
            }
            val nodes=JSONObject()
            for(tag in listOf("paper-draft-desk","paper-draft-desk-tile","paper-draft-desk-new",
                "paper-draft-desk-resume","paper-draft-desk-retry","paper-draft-desk-refresh","paper-draft-desk-config","paper-draft-desk-privacy-toggle","editor-title")){
                val matches=screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes()
                nodes.put(tag,JSONObject().put("count",matches.size).put("displayed",shown(tag))
                    .put("actualNodeId",matches.singleOrNull()?.id?:JSONObject.NULL))
            }
            state.put("actualNodes",nodes)
            File(dir,"diagnostic-draft-desk-$label-failure-state.json").writeText(state.toString())
        }.exceptionOrNull()?.let(failure::addSuppressed)
        // Failure-only capture may show an IME or actual wrong route; do
        // not replace it with a successful canonical/no-keyboard capture.
        runCatching{
            val root=inst.uiAutomation.rootInActiveWindow
            val hierarchy=StringBuilder("actual failure foreground package=${root?.packageName}\n")
            fun append(n:AccessibilityNodeInfo,depth:Int){if(depth>60)return;val b=Rect();n.getBoundsInScreen(b)
                hierarchy.append("  ".repeat(depth)).append(n.className).append(" ").append(n.viewIdResourceName).append(" bounds=").append(b.toShortString())
                    .append(" text=").append(n.text).append(" contentDescription=").append(n.contentDescription).append(" enabled=").append(n.isEnabled).append('\n')
                for(i in 0 until n.childCount)n.getChild(i)?.let{append(it,depth+1)}}
            root?.let{append(it,0)};File(dir,"diagnostic-draft-desk-$label-failure-live-hierarchy.txt").writeText(hierarchy.toString())
            val raw=requireNotNull(inst.uiAutomation.takeScreenshot());try{assertEquals(891,raw.width);assertEquals(1980,raw.height)
                File(dir,"diagnostic-draft-desk-$label-failure-live.png").outputStream().use{assertTrue(raw.compress(Bitmap.CompressFormat.PNG,100,it))}}
            finally{raw.recycle()}
        }.exceptionOrNull()?.let(failure::addSuppressed)
    }
    private fun <T> actualDeskStep(s:ActivityScenario<NotesActivity>,label:String,action:()->T):T=
        try{action()}catch(failure:Throwable){captureDeskFailure(s,label,failure);throw failure}
    private fun recordRenderedDeskState(s:ActivityScenario<NotesActivity>,label:String,read:DraftDeskRead.Ready,d:Draft,raw:ByteArray){
        assertSame(read,ready(s));val actual=explicit.readBytes();assertArrayEquals(raw,actual)
        val info=model(s){m->val owner=m.homeDeleteRouteOwner;val current=m.paperDraftDeskReadFor(owner)
            JSONObject().put("actualRoute",m.expandedDestination.toString()).put("actualSameReadReference",current===read)
                .put("actualReadIdentity",System.identityHashCode(current)).put("actualEditorOpen",m.draft!=null)
                .put("actualDraftId",(current as? DraftDeskRead.Ready)?.snapshot?.explicit?.available()?.draftId?:JSONObject.NULL)
                .put("actualCanResume",(current as? DraftDeskRead.Ready)?.observation?.canResumeExplicit(DraftDeskSource.Explicit)?:false)
                .put("actualPreview",m.paperDraftDeskShowPreview)
        }
        assertEquals(d.draftId,info.getString("actualDraftId"));assertFalse(info.getBoolean("actualEditorOpen"));assertTrue(info.getBoolean("actualSameReadReference"));assertTrue(info.getBoolean("actualCanResume"))
        info.put("actualCheckpointSHA256",digest(actual))
        File(dir,"diagnostic-draft-desk-rendered-$label.json").writeText(info.toString())
        File(dir,"diagnostic-draft-desk-rendered-$label-checkpoint.json").writeBytes(actual)
    }
    private fun verifyHidden(){
        exactText("paper-draft-desk-preview-hidden","Body preview is hidden.")
        absent("paper-draft-desk-preview")
        assertTrue(screen.onAllNodes(hasText(body,substring=false),useUnmergedTree=true).fetchSemanticsNodes().isEmpty())
    }
    private fun savedCard(s:ActivityScenario<NotesActivity>,d:Draft){
        val read=ready(s)
        assertEquals(d,read.snapshot.explicit.available());assertEquals(DraftDeskCheckpoint.Missing,read.snapshot.media)
        assertTrue(read.observation.canResumeExplicit(DraftDeskSource.Explicit));assertFalse(read.observation.canStartNew)
        exactText("paper-draft-desk-title",title)
        exactText("paper-draft-desk-words","4 words")
        // Independently known 22 displayed graphemes, including newline;
        // decomposed e+acute remains one character, original UTF-16 is exact.
        exactText("paper-draft-desk-characters","22 characters")
        exactText("paper-draft-desk-updated","Updated "+DateFormat.getDateTimeInstance(DateFormat.SHORT,DateFormat.SHORT).format(Date(d.modified)))
        absent("paper-draft-desk-new")
    }
    @Test fun testActualDraftDeskExplicitRoundtripPrivacyAndOwnership(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        val theme=requireNotNull(InstrumentationRegistry.getArguments().getString("paperTheme"))
        assertTrue(theme in listOf("Light","Dark"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertFalse(disk.exists());assertFalse(explicit.exists());assertFalse(media.exists())
        assertFalse(prefs.contains("show-body-preview"));assertTrue(dir.isDirectory||dir.mkdirs())
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        val before=Notebook(disk.toPath()).snapshot();val beforeBytes=disk.takeIf{it.isFile}?.readBytes()
        beforeBytes?.let{File(dir,"diagnostic-draft-desk-notebook-before.json").writeBytes(it)}
        var saved:Draft?=null;var savedBytes:ByteArray?=null;var relaunchBytes:ByteArray?=null
        var priorActivity:NotesActivity?=null;var priorModel:NotesModel?=null
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            idle(s);s.onActivity{a->priorActivity=a;priorModel=ViewModelProvider(a)[NotesModel::class.java]
                assertEquals(theme=="Dark",(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES)}
            assertEquals(GrapseeAppearanceStyle.Paper,model(s){it.appearanceStyle})
            openDeskFromHome(s);assertTrue(ready(s).observation.canStartNew)
            assertFalse(model(s){it.paperDraftDeskShowPreview})
            try{target("paper-draft-desk-new")}catch(failure:Throwable){
                captureDeskFailure(s,"initial",failure)
                throw failure
            }
            absent("paper-draft-desk-resume");absent("paper-draft-desk-title")
            val staleEmpty=callback("paper-draft-desk-tile")
            capture(s,"empty")
            stage("actual empty Draft desk displays real New and default privacy")
            // Actual native widget tile uses the same real New action.
            tap("paper-draft-desk-tile");await("editor-title")
            val id=requireNotNull(model(s){it.draft?.draftId})
            type(s,"editor-title",title,id);type(s,"editor-body",body,id)
            val current=requireNotNull(model(s){it.draft})
            assertEquals(title,current.title);assertEquals(body,current.body);assertTrue(current.changed)
            tap("editor-more");tap("editor-save-draft")
            screen.waitUntil(30000){model(s){m->!m.busy&&m.draft==null}&&explicit.isFile}
            val d=requireNotNull(DraftFileStore(explicit.toPath()).load())
            assertEquals(id,d.draftId);assertEquals(title,d.title);assertEquals(body,d.body)
            val bytes=explicit.readBytes();saved=d;savedBytes=bytes
            File(dir,"diagnostic-draft-desk-checkpoint-before.json").writeBytes(bytes)
            savedCard(s,d);verifyHidden();exactSaved(d,bytes,before,beforeBytes);capture(s,"saved-hidden")
            stage("actual tile New and real Save Draft persisted exact source identity and live counts")
            screen.runOnIdle{staleEmpty()};screen.waitForIdle();savedCard(s,d)
            exactSaved(d,bytes,before,beforeBytes);assertNull(model(s){it.draft})
            stage("old actual empty tile cannot create over saved exact draft")
            val priorRead=ready(s)
            val staleResume=actualDeskStep(s,"before-refresh-resume-target"){renderedAction("paper-draft-desk-resume")}
            val staleTile=actualDeskStep(s,"before-refresh-tile-target"){renderedAction("paper-draft-desk-tile")}
            actualDeskStep(s,"before-refresh"){recordRenderedDeskState(s,"before-refresh",priorRead,d,bytes)}
            tap("paper-draft-desk-refresh")
            val freshRead=actualDeskStep(s,"refreshed-before-old-actions"){
                screen.waitUntil(30000){val currentRead=model(s){m->m.paperDraftDeskReadFor(m.homeDeleteRouteOwner)}
                    currentRead is DraftDeskRead.Ready&&currentRead!==priorRead}
                savedCard(s,d);exactSaved(d,bytes,before,beforeBytes);val fresh=ready(s);assertNotSame(priorRead,fresh)
                val freshResume=renderedAction("paper-draft-desk-resume");val freshTile=renderedAction("paper-draft-desk-tile")
                assertNotEquals("actual refreshed Resume native action node",staleResume.nodeId,freshResume.nodeId)
                assertNotEquals("actual refreshed tile native action node",staleTile.nodeId,freshTile.nodeId)
                assertEquals(4,setOf(staleResume.nodeId,staleTile.nodeId,freshResume.nodeId,freshTile.nodeId).size)
                File(dir,"diagnostic-draft-desk-rendered-actions.json").writeText(JSONObject()
                    .put("actualOldResumeNodeId",staleResume.nodeId).put("actualOldTileNodeId",staleTile.nodeId)
                    .put("actualNewResumeNodeId",freshResume.nodeId).put("actualNewTileNodeId",freshTile.nodeId)
                    .put("actualReadChanged",priorRead!==fresh).toString())
                recordRenderedDeskState(s,"fresh-before-old-actions",fresh,d,bytes);fresh
            }
            actualDeskStep(s,"after-old-resume-action"){
                screen.runOnIdle{staleResume.invoke()};screen.waitForIdle();savedCard(s,d)
                exactSaved(d,bytes,before,beforeBytes);assertNull(model(s){it.draft})
                recordRenderedDeskState(s,"after-old-resume",freshRead,d,bytes)
            }
            actualDeskStep(s,"after-old-tile-action"){
                screen.runOnIdle{staleTile.invoke()};screen.waitForIdle();savedCard(s,d)
                exactSaved(d,bytes,before,beforeBytes);assertNull(model(s){it.draft})
                recordRenderedDeskState(s,"after-old-tile",freshRead,d,bytes)
            }
            stage("old actual Resume after fresh actual read rejected with raw draft unchanged")
            tap("paper-draft-desk-config")
            target("paper-draft-desk-privacy-toggle");node("paper-draft-desk-privacy-toggle").assertIsOff()
            val oldConfig=requireNotNull(model(s){m->m.paperDraftDeskConfigFor(m.homeDeleteRouteOwner)})
            val stalePrivacy=renderedAction("paper-draft-desk-privacy-toggle")
            tap("paper-draft-desk-config-done");absent("paper-draft-desk-privacy-toggle")
            tap("paper-draft-desk-config");target("paper-draft-desk-privacy-toggle")
            actualDeskStep(s,"after-old-privacy-action"){
                val freshConfig=requireNotNull(model(s){m->m.paperDraftDeskConfigFor(m.homeDeleteRouteOwner)})
                val freshPrivacy=renderedAction("paper-draft-desk-privacy-toggle")
                assertNotSame(oldConfig,freshConfig);assertNotEquals(stalePrivacy.nodeId,freshPrivacy.nodeId)
                screen.runOnIdle{stalePrivacy.invoke()};screen.waitForIdle();node("paper-draft-desk-privacy-toggle").assertIsOff()
                assertSame(freshConfig,model(s){m->m.paperDraftDeskConfigFor(m.homeDeleteRouteOwner)})
                assertFalse(model(s){it.paperDraftDeskShowPreview});assertFalse(prefs.contains("show-body-preview"))
                exactSaved(d,bytes,before,beforeBytes)
                File(dir,"diagnostic-draft-desk-rendered-config.json").writeText(JSONObject()
                    .put("actualOldPrivacyNodeId",stalePrivacy.nodeId).put("actualNewPrivacyNodeId",freshPrivacy.nodeId)
                    .put("actualConfigChanged",oldConfig!==freshConfig).put("actualFreshConfigRetained",model(s){m->m.paperDraftDeskConfigFor(m.homeDeleteRouteOwner)===freshConfig})
                    .put("actualPreview",model(s){it.paperDraftDeskShowPreview}).put("actualPreferencePresent",prefs.contains("show-body-preview"))
                    .put("actualCheckpointSHA256",digest(explicit.readBytes())).toString())
                File(dir,"diagnostic-draft-desk-rendered-after-old-privacy-checkpoint.json").writeBytes(explicit.readBytes())
            }
            tap("paper-draft-desk-privacy-toggle");node("paper-draft-desk-privacy-toggle").assertIsOn()
            assertEquals(true,prefs.all["show-body-preview"])
            tap("paper-draft-desk-config-done");absent("paper-draft-desk-privacy-toggle")
            exactText("paper-draft-desk-preview",body);absent("paper-draft-desk-preview-hidden")
            exactSaved(d,bytes,before,beforeBytes);capture(s,"explicit-preview")
            stage("actual fresh configure request enables private preview only after explicit touch; stale config rejected")
        }
        val d=requireNotNull(saved);val bytes=requireNotNull(savedBytes)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            idle(s);s.onActivity{a->assertNotSame(priorActivity,a);assertNotSame(priorModel,ViewModelProvider(a)[NotesModel::class.java])}
            openDeskFromHome(s);savedCard(s,d);exactText("paper-draft-desk-preview",body)
            assertEquals(true,prefs.all["show-body-preview"]);exactSaved(d,bytes,before,beforeBytes)
            relaunchBytes=explicit.readBytes();File(dir,"diagnostic-draft-desk-checkpoint-relaunch.json").writeBytes(requireNotNull(relaunchBytes))
            capture(s,"actual-relaunch-preview")
            stage("actual Activity close and new owner relaunch retained exact draft and explicitly configured preview")
            tap("paper-draft-desk-config");tap("paper-draft-desk-privacy-toggle");node("paper-draft-desk-privacy-toggle").assertIsOff()
            tap("paper-draft-desk-config-done");verifyHidden();assertEquals(false,prefs.all["show-body-preview"])
            exactSaved(d,bytes,before,beforeBytes)
            tap("paper-draft-desk-resume");await("editor-title")
            val resumed=requireNotNull(model(s){it.draft})
            assertEquals(d.draftId,resumed.draftId);assertEquals(title,resumed.title);assertEquals(body,resumed.body)
            node("editor-title").assertTextContains(title);node("editor-body").assertTextContains(body)
            exactSaved(d,bytes,before,beforeBytes);hideIme(s);capture(s,"actual-resumed")
            stage("actual primary Resume reopens exact durable draft ID title body without overwriting")
            hideIme(s);tap("editor-save")
            screen.waitUntil(30000){model(s){m->!m.busy&&m.draft==null&&m.notes.any{it.committedDraftId==d.draftId}}&&!explicit.exists()}
            val actual=Notebook(disk.toPath()).snapshot();val note=actual.notes.single{it.committedDraftId==d.draftId}
            assertEquals(title,note.title);assertEquals(body,note.body)
            assertEquals(before.notes,actual.notes.filterNot{it.id==note.id})
            assertFalse(explicit.exists());assertFalse(media.exists())
            val empty=ready(s);assertTrue(empty.observation.canStartNew);target("paper-draft-desk-new")
            absent("paper-draft-desk-title");absent("paper-draft-desk-resume");absent("paper-draft-desk-preview")
            capture(s,"committed-empty")
            val committedBytes=disk.readBytes()
            File(dir,"diagnostic-draft-desk-notebook-actual.json").writeBytes(committedBytes)
            File(dir,"diagnostic-draft-desk-integrity.json").writeText(JSONObject()
                .put("draftId",d.draftId).put("noteId",note.id).put("title",title).put("body",body)
                .put("checkpointSHA256",digest(bytes)).put("relaunchCheckpointSHA256",digest(requireNotNull(relaunchBytes)))
                .put("notebookSHA256",digest(committedBytes)).put("initialNotebookPresent",beforeBytes!=null)
                .put("initialNotebookSHA256",beforeBytes?.let(::digest)?:JSONObject.NULL)
                .put("words",4).put("graphemes",22).put("actualOriginalCheckpointAbsent",!explicit.exists())
                .put("actualMediaCheckpointAbsent",!media.exists()).put("actualInitialNotesUnchanged",before.notes==actual.notes.filterNot{it.id==note.id})
                .put("previewOptOutPersisted",prefs.all["show-body-preview"]==false).toString())
            stage("actual Save published original exact draft once; live desk empty and no private checkpoint remains")
        }
    }
}
