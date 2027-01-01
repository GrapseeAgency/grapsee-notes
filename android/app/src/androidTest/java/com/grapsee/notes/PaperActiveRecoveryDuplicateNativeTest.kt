package com.grapsee.notes

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.view.WindowInsets
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

/** Separate actual disposable native startup fixture. Uses only real private
 * storage APIs to establish exact persisted test copies; actual UI owns all
 * Later/Resume/Discard decisions and ordinary Save. No hidden model mutation. */
@OptIn(ExperimentalTestApi::class)
class PaperActiveRecoveryDuplicateNativeTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-active-recovery-duplicate-native")
    private val book get()=File(ctx.filesDir,"notes-v1.json")
    private val explicit get()=File(ctx.filesDir,"saved-editor-draft.json")
    private val media get()=File(ctx.filesDir,"handoff-editor-draft.json")
    private val journal get()=File(ctx.filesDir,"editor-active-recovery.json")
    private fun node(tag:String)=screen.onNodeWithTag(tag,useUnmergedTree=true)
    private fun exists(tag:String)=runCatching{screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().size==1}.getOrDefault(false)
    private fun shown(tag:String)=runCatching{exists(tag)&&node(tag).isDisplayed()}.getOrDefault(false)
    private fun await(tag:String)=screen.waitUntil(30000){shown(tag)}
    private fun absent(tag:String)=screen.waitUntil(25000){screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().isEmpty()}
    private fun full(tag:String):Boolean{val n=node(tag).fetchSemanticsNode();val b=n.boundsInRoot
        return b.width>0&&b.height>0&&b.width>=n.size.width-1f&&b.height>=n.size.height-1f}
    private fun target(tag:String){
        screen.waitUntil(30000){exists(tag)};if(!shown(tag)||!full(tag))node(tag).performScrollTo()
        await(tag);node(tag).assertIsEnabled();assertTrue(full(tag))
        val b=node(tag).fetchSemanticsNode().boundsInRoot;val d=ctx.resources.displayMetrics.density
        assertTrue("Actual full48 $tag ${b.width/d}x${b.height/d}",b.width/d>=47.98f&&b.height/d>=47.98f)
    }
    private fun stage(value:String){val line="${SystemClock.uptimeMillis()} actual $value"
        File(dir,"native-stages.txt").appendText(line+"\n");android.util.Log.i("PaperActiveRecoveryDuplicateNative",line)}
    private fun tap(tag:String){target(tag);stage("touch $tag");node(tag).performTouchInput{click()}}
    // Only this actual platform-dialog route may use its unique vertical scroll.
    // Match native screen geometry independently from Compose's dialog-local bounds.
    private fun activeModalTouch(s:ActivityScenario<NotesActivity>,tag:String,expectedRecord:ActiveDraftRecovery?=null){
        val owner=requireNotNull(model(s){it.activeRecoveryPrompt})
        assertTrue(tag in setOf("active-recovery-later","active-recovery-discard"))
        val files=listOf(book,explicit,media,journal)
        val before=files.map{it.takeIf(File::isFile)?.readBytes()}
        fun exactOwner(){
            assertTrue(model(s){it.activeRecoveryPrompt===owner&&!it.showRecoveryPrompt&&it.draft==null&&!it.busy})
            files.zip(before).forEach{(file,bytes)->if(bytes==null)assertFalse(file.exists()) else assertArrayEquals(bytes,file.readBytes())}
        }
        val modalTag="active-recovery-dialog";val scrollTag="active-recovery-dialog-scroll"
        val scrollMatcher=hasTestTag(scrollTag) and hasAnyAncestor(hasTestTag(modalTag)) and
            SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange) and
            SemanticsMatcher.keyIsDefined(SemanticsActions.ScrollBy)
        await(modalTag);await(scrollTag);exactOwner()
        assertEquals(1,screen.onAllNodes(scrollMatcher,useUnmergedTree=true).fetchSemanticsNodes().size)
        val modal=node(modalTag).fetchSemanticsNode()
        val scroll=screen.onNode(scrollMatcher,useUnmergedTree=true).fetchSemanticsNode()
        assertNotEquals(modal.id,scroll.id)
        fun measure(actionTag:String,label:String,retain:Boolean=true):JSONObject{
            val matcher=hasTestTag(actionTag) and hasAnyAncestor(hasTestTag(modalTag)) and hasAnyAncestor(hasTestTag(scrollTag))
            val interaction=screen.onNode(matcher,useUnmergedTree=true)
            screen.waitUntil(25000){exists(actionTag)}
            if(!shown(actionTag)||!full(actionTag)){
                assertTrue("Read-only post-capture check must not scroll",retain)
                interaction.performScrollTo();screen.waitForIdle()
            }
            exactOwner();await(actionTag);interaction.assertIsEnabled();assertTrue(full(actionTag))
            val currentModal=node(modalTag).fetchSemanticsNode();val currentScroll=screen.onNode(scrollMatcher,useUnmergedTree=true).fetchSemanticsNode()
            assertEquals(modal.id,currentModal.id);assertEquals(scroll.id,currentScroll.id)
            val n=interaction.fetchSemanticsNode();assertTrue(n.id>0&&n.id!=modal.id&&n.id!=scroll.id)
            val local=n.boundsInRoot;val viewport=currentScroll.boundsInRoot
            assertTrue(viewport.left<=local.left&&viewport.top<=local.top&&viewport.right>=local.right&&viewport.bottom>=local.bottom)
            val density=ctx.resources.displayMetrics.density
            assertTrue(local.width/density>=47.98f&&local.height/density>=47.98f)
            fun rect(r:Rect)=org.json.JSONArray(listOf(r.left,r.top,r.right,r.bottom))
            fun composeRect(r:androidx.compose.ui.geometry.Rect)=org.json.JSONArray(listOf(r.left,r.top,r.right,r.bottom))
            val modalBounds=currentModal.boundsInRoot
            assertTrue(modalBounds.left==0f&&modalBounds.top==0f)
            data class NativeReady(val windowId:Int,val window:Rect,val native:Rect)
            val observations=org.json.JSONArray()
            var stable:NativeReady?=null;var stableSince=0L;var stableSamples=0
            var accepted:NativeReady?=null;var acceptedDuration=0L
            val deadline=SystemClock.uptimeMillis()+12000L
            fun exactRenderedOwner(){
                exactOwner()
                val m=node(modalTag).fetchSemanticsNode()
                val sc=screen.onNode(scrollMatcher,useUnmergedTree=true).fetchSemanticsNode()
                val a=interaction.fetchSemanticsNode()
                assertEquals(modal.id,m.id);assertEquals(scroll.id,sc.id);assertEquals(n.id,a.id)
                assertEquals(modalBounds,m.boundsInRoot);assertEquals(viewport,sc.boundsInRoot)
                assertEquals(local,a.boundsInRoot);assertTrue(full(actionTag))
                interaction.assertIsEnabled()
            }
            fun actualSample():NativeReady?{
                exactRenderedOwner()
                val root=inst.uiAutomation.rootInActiveWindow
                val window=Rect();root?.getBoundsInScreen(window)
                val pkg=root?.packageName?.toString()
                val windowId=root?.windowId?:-1
                val matches=pkg==ctx.packageName&&windowId>=0&&Rect(0,0,891,1980).contains(window)&&
                    window.width()==kotlin.math.round(modalBounds.width).toInt()&&
                    window.height()==kotlin.math.round(modalBounds.height).toInt()
                val bounds=Rect(kotlin.math.round(window.left+local.left-modalBounds.left).toInt(),
                    kotlin.math.round(window.top+local.top-modalBounds.top).toInt(),
                    kotlin.math.round(window.left+local.right-modalBounds.left).toInt(),
                    kotlin.math.round(window.top+local.bottom-modalBounds.top).toInt())
                val candidates=mutableListOf<Rect>()
                fun labels(a:AccessibilityNodeInfo):Boolean{
                    if(a.text?.toString()==label||a.contentDescription?.toString()==label)return true
                    return (0 until a.childCount).any{a.getChild(it)?.let(::labels)==true}
                }
                fun walk(a:AccessibilityNodeInfo){
                    val r=Rect();a.getBoundsInScreen(r)
                    if(a.isVisibleToUser&&a.isEnabled&&a.isClickable&&r==bounds&&labels(a))candidates.add(r)
                    for(i in 0 until a.childCount)a.getChild(i)?.let(::walk)
                }
                if(matches&&window.contains(bounds)&&Rect(0,0,891,1980).contains(bounds))root?.let(::walk)
                exactRenderedOwner()
                observations.put(JSONObject().put("uptimeMillis",SystemClock.uptimeMillis())
                    .put("rootPackage",pkg?:JSONObject.NULL).put("rootWindowId",windowId).put("rootBounds",rect(window))
                    .put("rootMatchesModal",matches).put("expectedNativeBounds",rect(bounds))
                    .put("candidates",org.json.JSONArray().also{array->candidates.forEach{array.put(rect(it))}})
                    .put("actualSameOwnerAndRaw",true))
                return if(matches&&candidates.size==1)NativeReady(windowId,window,candidates.single())else null
            }
            fun readinessProof()=JSONObject().put("dialogNodeId",modal.id).put("scrollNodeId",scroll.id)
                .put("actionNodeId",n.id).put("tag",actionTag).put("label",label)
                .put("modalBounds",composeRect(modalBounds)).put("scrollBounds",composeRect(viewport))
                .put("actionBounds",composeRect(local)).put("observations",observations)
                .put("acceptedWindowId",accepted?.windowId?:JSONObject.NULL)
                .put("stableSamples",stableSamples).put("stableDurationMillis",acceptedDuration)
            val name="$tag-$actionTag-ax-ready"
            try{
                while(SystemClock.uptimeMillis()<deadline){
                    val sample=actualSample()
                    val now=observations.getJSONObject(observations.length()-1).getLong("uptimeMillis")
                    if(now>=deadline)break
                    if(sample==null){stable=null;stableSince=0L;stableSamples=0}
                    else if(sample!=stable){stable=sample;stableSince=now;stableSamples=1}
                    else{
                        stableSamples++
                        if(stableSamples>=2&&now-stableSince>=160L){accepted=sample;acceptedDuration=now-stableSince;break}
                    }
                    SystemClock.sleep(120)
                }
                assertNotNull("Actual same foreground modal has no stable unique enabled native $label",accepted)
            }catch(e:Throwable){
                File(dir,"$name-failure.json").writeText(readinessProof().toString())
                runCatching{
                    val root=inst.uiAutomation.rootInActiveWindow
                    val lines=StringBuilder("actual foreground package=${root?.packageName} windowId=${root?.windowId}\n")
                    fun append(a:AccessibilityNodeInfo,depth:Int){
                        if(depth>60)return;val r=Rect();a.getBoundsInScreen(r)
                        lines.append("  ".repeat(depth)).append(a.className).append(" ").append(a.viewIdResourceName)
                            .append(" bounds=").append(r.toShortString()).append(" text=").append(a.text)
                            .append(" contentDescription=").append(a.contentDescription).append(" enabled=").append(a.isEnabled)
                            .append(" visible=").append(a.isVisibleToUser).append(" clickable=").append(a.isClickable).append('\n')
                        for(i in 0 until a.childCount)a.getChild(i)?.let{append(it,depth+1)}
                    }
                    root?.let{append(it,0)};File(dir,"$name-failure-hierarchy.txt").writeText(lines.toString())
                }
                throw e
            }
            val proved=requireNotNull(accepted);val window=proved.window;val native=proved.native
            assertTrue(native.width()/density>=47.98f&&native.height()/density>=47.98f)
            if(retain)File(dir,"$name.json").writeText(readinessProof().toString())
            val result=JSONObject().put("tag",actionTag).put("label",label).put("nodeId",n.id)
                .put("density",density.toDouble()).put("semanticSize",org.json.JSONArray(listOf(n.size.width,n.size.height)))
                .put("composeBounds",composeRect(local)).put("scrollBounds",composeRect(viewport))
                .put("nativeBounds",rect(native)).put("windowBounds",rect(window)).put("nativeWindowId",proved.windowId)
                .put("visibleEnabledUniqueNativeAction",true)
            if(retain){
                val name="$tag-$actionTag-target"
                capture(s,name);exactOwner()
                assertEquals(result.toString(),measure(actionTag,label,false).toString())
                result.put("axReadinessSHA256",sha(File(dir,"$tag-$actionTag-ax-ready.json").readBytes()))
                    .put("nativeHierarchySHA256",sha(File(dir,"$name-hierarchy.txt").readBytes()))
                    .put("nativeScreenshotSHA256",sha(File(dir,"$name.png").readBytes()))
            }
            return result
        }
        val other=if(tag=="active-recovery-later")"active-recovery-discard" else "active-recovery-later"
        fun label(t:String)=if(t=="active-recovery-later")"Later" else "Discard recovery copy"
        val first=measure(other,label(other));val selected=measure(tag,label(tag))
        assertNotEquals(first.getInt("nodeId"),selected.getInt("nodeId"));exactOwner()
        val result=JSONObject().put("dialogNodeId",modal.id).put("scrollNodeId",scroll.id)
            .put("actualRetainedOwner",true).put("actualRawUnchangedBeforeTouch",true)
            .put("other",first).put("selected",selected)
        File(dir,"$tag-target-proof.json").writeText(result.toString())
        val r=selected.getJSONArray("nativeBounds")
        val x=(r.getInt(0)+r.getInt(2))/2f;val y=(r.getInt(1)+r.getInt(3))/2f
        if(tag=="active-recovery-discard"){
            // The exact current Desk Review owner is checked after both
            // real physical targets and all existing geometry/raw checks,
            // just before the original single genuine Discard touch.
            exactOwner()
            val raw=mapOf("notebook" to book.readBytes(),"journal" to journal.readBytes(),
                "explicit" to explicit.takeIf(File::isFile)?.readBytes(),"media" to media.takeIf(File::isFile)?.readBytes())
            val onDisk=actualJournal()
            model(s){m->actualRecoveryPreActionReadProof(m,requireNotNull(expectedRecord),onDisk,"discard",raw,
                File(dir,"committed-pre-discard-read-identity.json"))}
            exactOwner()
        }
        stage("active modal full48 physical proof $tag sha256="+sha(File(dir,"$tag-target-proof.json").readBytes()))
        stage("touch $tag")
        val down=SystemClock.uptimeMillis()
        for(kind in listOf(android.view.MotionEvent.ACTION_DOWN,android.view.MotionEvent.ACTION_UP)){
            val event=android.view.MotionEvent.obtain(down,SystemClock.uptimeMillis(),kind,x,y,0)
            try{event.source=android.view.InputDevice.SOURCE_TOUCHSCREEN;assertTrue(inst.uiAutomation.injectInputEvent(event,true))}
            finally{event.recycle()}
        }
    }
    private data class Rendered(val id:Int,val action:()->Boolean)
    private fun rendered(tag:String):Rendered{target(tag);val n=node(tag).fetchSemanticsNode();assertTrue(n.id>0)
        return Rendered(n.id,requireNotNull(n.config[SemanticsActions.OnClick].action))}
    private fun <T> model(s:ActivityScenario<NotesActivity>,read:(NotesModel)->T):T{
        var result:Any?=null;s.onActivity{result=read(ViewModelProvider(it)[NotesModel::class.java])}
        @Suppress("UNCHECKED_CAST") return result as T
    }
    private fun idle(s:ActivityScenario<NotesActivity>)=screen.waitUntil(30000){model(s){it.readable&&!it.busy&&!it.saveRequested}}
    private fun exactText(tag:String,value:String){
        screen.waitUntil(30000){runCatching{node(tag).assertTextEquals(value);true}.getOrDefault(false)}
        if(!shown(tag)||!full(tag))node(tag).performScrollTo()
        await(tag);node(tag).assertTextEquals(value);assertTrue(full(tag))
    }
    private fun actualBook()=Notebook(book.toPath()).snapshot()
    private fun sha(b:ByteArray)=MessageDigest.getInstance("SHA-256").digest(b).joinToString(""){"%02x".format(it.toInt() and 255)}
    private fun actualJournal()=ActiveDraftRecoveryStore(journal.toPath()).load()
    private fun noRecoveryFiles(){assertFalse(explicit.exists());assertFalse(media.exists());assertFalse(journal.exists())}
    private fun capture(s:ActivityScenario<NotesActivity>,name:String){
        screen.waitForIdle()
        screen.waitUntil(25000){
            var ime=false;s.onActivity{a->val t=WindowInsets.Type.ime();val i=a.window.decorView.rootWindowInsets
                ime=i?.isVisible(t)==true||(i?.getInsets(t)?.bottom?:0)>0}
            !ime&&inst.uiAutomation.windows.none{it.type==AccessibilityWindowInfo.TYPE_INPUT_METHOD}&&
                inst.uiAutomation.rootInActiveWindow?.packageName?.toString()==ctx.packageName
        }
        inst.uiAutomation.waitForIdle(100,3000)
        val root=requireNotNull(inst.uiAutomation.rootInActiveWindow)
        val lines=StringBuilder("actual foreground package=${root.packageName}\n")
        fun append(n:AccessibilityNodeInfo,depth:Int){if(depth>60)return;val b=Rect();n.getBoundsInScreen(b)
            lines.append("  ".repeat(depth)).append(n.className).append(" ").append(n.viewIdResourceName)
                .append(" bounds=").append(b.toShortString()).append(" text=").append(n.text)
                .append(" contentDescription=").append(n.contentDescription).append(" enabled=").append(n.isEnabled)
                .append(" visible=").append(n.isVisibleToUser).append(" clickable=").append(n.isClickable).append('\n')
            for(i in 0 until n.childCount)n.getChild(i)?.let{append(it,depth+1)}}
        append(root,0);File(dir,"$name-hierarchy.txt").writeText(lines.toString())
        val raw=requireNotNull(inst.uiAutomation.takeScreenshot())
        try{assertEquals(891,raw.width);assertEquals(1980,raw.height)
            File(dir,"$name.png").outputStream().use{assertTrue(raw.compress(Bitmap.CompressFormat.PNG,100,it))}}
        finally{raw.recycle()}
    }
    private fun verifyTheme(s:ActivityScenario<NotesActivity>,theme:String){
        idle(s);s.onActivity{a->assertEquals(theme=="Dark",(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES)
            assertEquals(GrapseeAppearanceStyle.Paper,ViewModelProvider(a)[NotesModel::class.java].appearanceStyle)}
    }

    private fun actualFailure(s:ActivityScenario<NotesActivity>,label:String,original:Throwable){
        runCatching{
            val state=model(s){m->JSONObject().put("actualRoute",m.expandedDestination.toString())
                .put("actualDraftId",m.draft?.draftId?:JSONObject.NULL).put("actualSavedPrompt",m.showRecoveryPrompt)
                .put("actualReviewTokenPresent",m.savedCheckpointReviewToken!=null).put("actualActivePrompt",m.activeRecoveryPrompt!=null)
                .put("actualBusy",m.busy).put("actualCanResume",m.canResumeSavedDraft)}
            state.put("actualRootPackage",inst.uiAutomation.rootInActiveWindow?.packageName?.toString()?:JSONObject.NULL)
                .put("actualBookPresent",book.isFile).put("actualExplicitPresent",explicit.isFile)
                .put("actualMediaPresent",media.isFile).put("actualJournalPresent",journal.isFile)
            File(dir,"$label-live-failure-state.json").writeText(state.toString())
            val b=requireNotNull(inst.uiAutomation.takeScreenshot())
            try{File(dir,"$label-live-failure.png").outputStream().use{assertTrue(b.compress(Bitmap.CompressFormat.PNG,100,it))}}
            finally{b.recycle()}
        }.exceptionOrNull()?.let(original::addSuppressed)
        runCatching{File(dir,"$label-live-failure-compose.txt").writeText(screen.onAllNodes(isRoot(),useUnmergedTree=true).printToString(maxDepth=60))}
            .exceptionOrNull()?.let(original::addSuppressed)
    }

    @Test fun testActualCommittedDuplicateAndSavedReviewIncarnation(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        val theme=requireNotNull(InstrumentationRegistry.getArguments().getString("paperTheme"))
        assertTrue(theme in listOf("Light","Dark"));assertTrue(Build.VERSION.SDK_INT==35&&Build.HARDWARE in setOf("ranchu","goldfish")&&
            (Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertFalse(book.exists());noRecoveryFiles();assertTrue(dir.isDirectory||dir.mkdirs())
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        val ui=inst.uiAutomation;val info=ui.serviceInfo;info.flags=info.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;ui.setServiceInfo(info)
        val explicitStore=DraftFileStore(explicit.toPath())
        val handoffStore=DraftFileStore(media.toPath())
        val recoveryStore=ActiveDraftRecoveryStore(journal.toPath())
        val ordinary=Draft(null,"Saved review QA","Actual saved checkpoint writing")
        explicitStore.writeExpected(null,ordinary);val ordinaryRaw=explicit.readBytes()
        File(dir,"ordinary-explicit-before.json").writeBytes(ordinaryRaw)
        val ordinaryTags=listOf("editor-resume-draft","editor-discard-draft","editor-recovery-later")
        lateinit var firstSaved:Note
        ActivityScenario.launch(NotesActivity::class.java).use{s->try{
            verifyTheme(s,theme);stage("actual disposable saved review Paper $theme")
            ordinaryTags.forEach(::target)
            val oldToken=requireNotNull(model(s){it.savedCheckpointReviewToken})
            val old=ordinaryTags.map(::rendered)
            capture(s,"ordinary-actual-first-modal")
            tap("editor-recovery-later");absent("editor-recovery-later");await("home-new-note")
            tap("home-new-note");ordinaryTags.forEach(::target)
            val freshToken=requireNotNull(model(s){it.savedCheckpointReviewToken})
            val fresh=ordinaryTags.map(::rendered)
            assertNotSame(oldToken,freshToken);assertEquals(6,(old+fresh).map{it.id}.toSet().size)
            File(dir,"ordinary-rendered-actions.json").writeText(JSONObject()
                .put("actualOldResumeNodeId",old[0].id).put("actualOldDiscardNodeId",old[1].id).put("actualOldLaterNodeId",old[2].id)
                .put("actualNewResumeNodeId",fresh[0].id).put("actualNewDiscardNodeId",fresh[1].id).put("actualNewLaterNodeId",fresh[2].id)
                .put("actualDifferentReviewToken",oldToken!==freshToken).toString())
            for((index,action) in old.withIndex()){
                screen.runOnIdle{action.action()};screen.waitForIdle()
                assertTrue(model(s){it.showRecoveryPrompt&&!it.busy&&it.draft==null&&it.savedCheckpointReviewToken===freshToken})
                assertArrayEquals(ordinaryRaw,explicit.readBytes());assertFalse(book.exists());assertFalse(media.exists());assertFalse(journal.exists())
                File(dir,"ordinary-after-stale-$index.json").writeBytes(explicit.readBytes())
            }
            capture(s,"ordinary-actual-stale-rejected")
            stage("actual old Resume Discard Later same-record native callbacks rejected")
            tap("editor-resume-draft");await("editor-title");idle(s)
            val opened=requireNotNull(model(s){it.draft});assertEquals(ordinary,opened)
            node("editor-title").assertTextContains(ordinary.title);node("editor-body").assertTextContains(ordinary.body)
            tap("editor-save")
            screen.waitUntil(30000){model(s){it.readable&&!it.busy&&it.draft==null}&&actualBook().notes.any{committedDraftMatches(it,ordinary)}}
            firstSaved=actualBook().notes.single();assertTrue(committedDraftMatches(firstSaved,ordinary))
            noRecoveryFiles();File(dir,"ordinary-notebook-saved.json").writeBytes(book.readBytes())
            stage("actual current Resume and Save published exact ordinary checkpoint once")
        }catch(failure:Throwable){actualFailure(s,"ordinary",failure);throw failure}}
        // Deliberately create the exact durable startup state possible after
        // a completed note commit and before cleanup of older recovery copies.
        // All storage writes use the existing real file validation and CAS.
        val duplicate=Draft(null,"Committed recovery QA","Already durable original note")
        explicitStore.writeExpected(null,duplicate)
        val pending=MediaHandoffRecord(duplicate,MediaHandoffTicket(UUID.randomUUID().toString(),duplicate.draftId,"picker",
            expectedSavedFingerprint=explicitStore.explicitFingerprint(duplicate)))
        handoffStore.writeHandoffExpected(null,pending)
        val base=explicitStore.withActiveRecoveryBase(handoffStore,duplicate,pending){it}
        val record=ActiveDraftRecovery(UUID.randomUUID().toString(),1L,duplicate,base.explicitFingerprint,base.mediaToken,base.mediaFingerprint)
        recoveryStore.writeExpected(null,record)
        val store=Notebook(book.toPath());val before=store.commitDraft(store.snapshot(),duplicate)
        val committed=before.notes.single{committedDraftMatches(it,duplicate)}
        assertEquals(firstSaved,before.notes.single{it.id==firstSaved.id});assertEquals(2,before.notes.size)
        val allRaw=listOf(book,explicit,media,journal).associateWith{it.readBytes()}
        File(dir,"committed-notebook-before.json").writeBytes(allRaw.getValue(book))
        File(dir,"committed-explicit-before.json").writeBytes(allRaw.getValue(explicit))
        File(dir,"committed-media-before.json").writeBytes(allRaw.getValue(media))
        File(dir,"committed-journal-before.json").writeBytes(allRaw.getValue(journal))
        fun exactAll(){allRaw.forEach{(file,bytes)->assertArrayEquals(bytes,file.readBytes())}}
        ActivityScenario.launch(NotesActivity::class.java).use{s->try{
            verifyTheme(s,theme);target("editor-discard-draft");absent("editor-resume-draft")
            assertTrue(model(s){it.savedCheckpointSelection.explicitCommitted&&it.savedCheckpointSelection.mediaCommitted&&
                !it.canResumeSavedDraft&&it.draft==null&&it.showRecoveryPrompt})
            exactAll();capture(s,"committed-actual-no-resume")
            val oldToken=requireNotNull(model(s){it.savedCheckpointReviewToken})
            val oldDiscard=rendered("editor-discard-draft");val oldLater=rendered("editor-recovery-later")
            tap("editor-recovery-later")
            exactText("active-recovery-title",duplicate.title);absent("active-recovery-resume");target("active-recovery-retry")
            assertTrue(model(s){(it.activeRecoveryPrompt?.shown as? ActiveRecoveryRead.Available)?.let{a->a.notebookStatus==ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED&&!a.canResume}==true})
            exactAll();capture(s,"committed-actual-journal-no-resume")
            activeModalTouch(s,"active-recovery-later");await("home-new-note")
            tap("home-new-note");target("editor-discard-draft");absent("editor-resume-draft")
            val freshToken=requireNotNull(model(s){it.savedCheckpointReviewToken})
            val freshDiscard=rendered("editor-discard-draft");val freshLater=rendered("editor-recovery-later")
            assertNotSame(oldToken,freshToken);assertEquals(4,setOf(oldDiscard.id,oldLater.id,freshDiscard.id,freshLater.id).size)
            for(action in listOf(oldDiscard,oldLater)){
                screen.runOnIdle{action.action()};screen.waitForIdle()
                assertTrue(model(s){it.showRecoveryPrompt&&it.savedCheckpointReviewToken===freshToken&&it.draft==null&&!it.busy})
                exactAll()
            }
            File(dir,"committed-rendered-actions.json").writeText(JSONObject().put("actualOldDiscardNodeId",oldDiscard.id)
                .put("actualOldLaterNodeId",oldLater.id).put("actualNewDiscardNodeId",freshDiscard.id)
                .put("actualNewLaterNodeId",freshLater.id).put("actualDifferentReviewToken",oldToken!==freshToken).toString())
            stage("actual committed recovery copies never offered Resume and stale same-record actions kept raw copies")
            tap("editor-recovery-later");await("home-new-note")
            tap("tab-more");tap("paper-more-draft-desk");await("paper-draft-desk")
            tap("paper-draft-desk-active-review");exactText("active-recovery-title",duplicate.title);absent("active-recovery-resume")
            activeModalTouch(s,"active-recovery-discard",record)
            screen.waitUntil(30000){!journal.exists()&&model(s){it.activeRecoveryPrompt==null&&!it.busy}}
            assertArrayEquals(allRaw.getValue(book),book.readBytes());assertArrayEquals(allRaw.getValue(explicit),explicit.readBytes())
            assertArrayEquals(allRaw.getValue(media),media.readBytes());assertEquals(before,actualBook())
            File(dir,"committed-explicit-after-journal-discard.json").writeBytes(explicit.readBytes())
            File(dir,"committed-media-after-journal-discard.json").writeBytes(media.readBytes())
            stage("actual current deliberate journal Discard removed only journal kept committed note and both other copies")
            // Genuine Review reload after journal deletion must still preserve
            // the exact already-committed other copies, not silently clean them.
            await("paper-draft-desk");target("paper-draft-desk-review");tap("paper-draft-desk-review")
            target("editor-discard-draft");absent("editor-resume-draft")
            assertArrayEquals(allRaw.getValue(book),book.readBytes());assertArrayEquals(allRaw.getValue(explicit),explicit.readBytes())
            assertArrayEquals(allRaw.getValue(media),media.readBytes());assertFalse(journal.exists())
            capture(s,"committed-actual-review-kept-copies")
            tap("editor-discard-draft")
            screen.waitUntil(30000){model(s){!it.busy&&it.draft==null&&!it.showRecoveryPrompt}&&!explicit.exists()&&!media.exists()}
            noRecoveryFiles();assertEquals(before,actualBook());assertArrayEquals(allRaw.getValue(book),book.readBytes())
            assertEquals(committed,actualBook().notes.single{it.id==committed.id})
            File(dir,"committed-notebook-final.json").writeBytes(book.readBytes())
            File(dir,"duplicate-result.json").writeText(JSONObject().put("ordinaryNoteId",firstSaved.id).put("committedNoteId",committed.id)
                .put("committedDraftId",duplicate.draftId).put("notebookSHA256",sha(book.readBytes()))
                .put("explicitSHA256",sha(allRaw.getValue(explicit))).put("mediaSHA256",sha(allRaw.getValue(media)))
                .put("journalSHA256",sha(allRaw.getValue(journal)))
                .put("actualNoResumeWhenCommitted",true).put("actualAllCopiesAbsent",true)
                .put("actualNotebookUnchanged",true).toString())
            stage("actual current deliberate committed-copy Discard removed exact copies and not published notes")
        }catch(failure:Throwable){actualFailure(s,"committed",failure);throw failure}}
    }
}
