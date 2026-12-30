package com.grapsee.notes

import android.content.Context
import android.content.ContentValues
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.graphics.BitmapFactory
import android.graphics.pdf.PdfRenderer
import android.view.accessibility.AccessibilityNodeInfo
import java.security.MessageDigest
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.Build
import android.os.SystemClock
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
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
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.time.LocalDate
import java.time.ZoneId

/** Explicit disposable Batch C actual notebook/attachment fixtures and
 * native journeys; isolated from Phase 1 and all user stores. */
@RunWith(AndroidJUnit4::class)
class PaperBatchCJourneyTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val file get()=ctx.filesDir.toPath().resolve("notes-v1.json")
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-batch-c")
    private fun uuid(n:Int)=String.format(java.util.Locale.ROOT,"00000000-0000-4000-8000-%012x",n)
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun shown(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun exists(id:String)=runCatching{screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1}.getOrDefault(false)
    private fun await(id:String)=screen.waitUntil(25000){shown(id)}
    private fun waitExists(id:String)=screen.waitUntil(25000){exists(id)}
    private fun tap(id:String){await(id);node(id).performTouchInput{click()}}
    private fun reveal(id:String,scroll:String?=null){
        if(!exists(id)&&scroll!=null){
            await(scroll)
            val primary=screen.onNode((hasTestTag(scroll) or hasAnyAncestor(hasTestTag(scroll))) and SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange),useUnmergedTree=true)
            primary.performScrollToNode(hasTestTag(id))
        }
        waitExists(id)
        if(!shown(id)||!fullyVisible(id)){node(id).performScrollTo()}
        await(id)
    }
    private fun action(id:String,scroll:String?=null){reveal(id,scroll);target(id);tap(id)}
    private fun text(value:String)=screen.onNodeWithText(value,useUnmergedTree=true)
    private fun tapText(value:String){
        val item=screen.onNodeWithText(value)
        screen.waitUntil(20000){runCatching{item.isDisplayed()}.getOrDefault(false)}
        item.performTouchInput{click()}
    }
    private fun dialogAction(title:String,label:String){
        val dialog=SemanticsMatcher.keyIsDefined(SemanticsProperties.IsDialog)
        val titleNode=screen.onNode(hasText(title) and hasAnyAncestor(dialog),useUnmergedTree=true)
        screen.waitUntil(20000){runCatching{titleNode.isDisplayed()}.getOrDefault(false)}
        val item=screen.onNode(hasText(label) and hasAnyAncestor(dialog))
        screen.waitUntil(20000){runCatching{item.assertIsEnabled();item.isDisplayed()}.getOrDefault(false)}
        item.performTouchInput{click()}
    }
    private fun fullyVisible(id:String):Boolean=runCatching{
        val n=node(id).fetchSemanticsNode();val b=n.boundsInRoot
        node(id).isDisplayed()&&n.size.width>0&&n.size.height>0&&b.width>=n.size.width-1f&&b.height>=n.size.height-1f
    }.getOrDefault(false)
    private fun target(id:String,minimum:Float=48f){
        assertTrue("$id must be fully visible",fullyVisible(id))
        val b=node(id).fetchSemanticsNode().boundsInRoot
        val density=ctx.resources.displayMetrics.density
        assertTrue("$id actual width ${b.width/density}dp",b.width/density>=minimum-.02f)
        assertTrue("$id actual height ${b.height/density}dp",b.height/density>=minimum-.02f)
    }
    private fun ready(s:ActivityScenario<NotesActivity>){
        screen.waitUntil(30000){var ready=false;s.onActivity{a->
            val m=ViewModelProvider(a)[NotesModel::class.java];ready=m.readable&&!m.busy&&m.notes.size==17
        };ready}
    }
    private fun nativeIme(s:ActivityScenario<NotesActivity>):Boolean{
        var visible=false;s.onActivity{a->
            val root=a.window.decorView.rootWindowInsets;val type=android.view.WindowInsets.Type.ime()
            visible=root?.isVisible(type)==true||(root?.getInsets(type)?.bottom?:0)>0
        }
        return visible||inst.uiAutomation.windows.any{it.type==android.view.accessibility.AccessibilityWindowInfo.TYPE_INPUT_METHOD}
    }
    private fun imeText(s:ActivityScenario<NotesActivity>,id:String,value:String){
        reveal(id);tap(id);node(id).performTextReplacement(value)
        screen.waitUntil(12000){nativeIme(s)}
        android.os.ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
        var since=0L
        screen.waitUntil(20000){if(nativeIme(s)){since=0;false}else{
            val now=SystemClock.uptimeMillis();if(since==0L)since=now;now-since>=500
        }}
        node(id).assertTextContains(value)
    }
    private fun focusAndHide(s:ActivityScenario<NotesActivity>,id:String){
        reveal(id);tap(id)
        screen.waitUntil(12000){nativeIme(s)}
        shell("input keyevent 4")
        var since=0L
        screen.waitUntil(20000){if(nativeIme(s)){since=0;false}else{
            val now=SystemClock.uptimeMillis();if(since==0L)since=now;now-since>=500
        }}
        node(id).assertIsFocused()
        if(!fullyVisible("editor-title"))node("editor-title").performScrollTo()
    }
    private fun seed(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertTrue(dir.isDirectory||dir.mkdirs())
        PaperBatchCFixture.seed(ctx,inst.context)
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        val ui=inst.uiAutomation;val info=ui.serviceInfo;info.flags=info.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;ui.setServiceInfo(info)
    }
    private fun snapshot()=Notebook(file).snapshot()
    private fun stored(id:Int)=snapshot().notes.single{it.id==uuid(id)}
    private fun tasks(body:String)=draftChecklistLines(body).filter{it.second.text.isNotBlank()}
    private fun model(s:ActivityScenario<NotesActivity>,check:(NotesModel)->Boolean):Boolean{
        var answer=false;s.onActivity{a->answer=check(ViewModelProvider(a)[NotesModel::class.java])};return answer
    }
    private fun awaitModel(s:ActivityScenario<NotesActivity>,check:(NotesModel)->Boolean)=screen.waitUntil(30000){model(s,check)}
    private fun fullyText(value:String){
        val all=screen.onAllNodesWithText(value,useUnmergedTree=true).fetchSemanticsNodes()
        assertTrue("Actual expected text clipped/missing: "+value,all.any{n->n.boundsInRoot.width>=n.size.width-1f&&n.boundsInRoot.height>=n.size.height-1f&&n.size.width>0&&n.size.height>0})
    }
    private fun textWithin(tag:String,value:String,substring:Boolean=false){
        screen.onNode(hasText(value,substring=substring) and hasAnyAncestor(hasTestTag(tag)),useUnmergedTree=true).assertIsDisplayed()
    }
    private fun proof(name:String,detail:String){File(dir,"diagnostic-$name-proof.txt").writeText("NONCANONICAL real native functional evidence\n"+detail)}
    private fun sha(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it)}
    private fun shell(cmd:String)=ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand(cmd)).use{it.readBytes().decodeToString()}
    private fun bytes(a:NoteAttachment)=requireNotNull(ctx.contentResolver.openInputStream(Uri.parse(a.uri))).use{it.readBytes()}
    private fun bitmapBounds(bytes:ByteArray):Pair<Int,Int>{
        val opts=BitmapFactory.Options().apply{inJustDecodeBounds=true};BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts)
        assertTrue(opts.outWidth>0&&opts.outHeight>0);return opts.outWidth to opts.outHeight
    }
    private fun activeAppWindow():Boolean=inst.uiAutomation.rootInActiveWindow?.packageName?.toString()==ctx.packageName||
        inst.uiAutomation.windows.any{it.type==android.view.accessibility.AccessibilityWindowInfo.TYPE_APPLICATION&&(it.isActive||it.isFocused)&&it.root?.packageName?.toString()==ctx.packageName}
    private fun ownsWindow(s:ActivityScenario<NotesActivity>,dialog:Boolean=false):Boolean{
        var visible=false;s.onActivity{a->visible=a.window.decorView.isShown&&a.packageName==ctx.packageName&&(dialog||a.hasWindowFocus())}
        return visible&&activeAppWindow()
    }
    private fun settleFrame(s:ActivityScenario<NotesActivity>,dialog:Boolean):Boolean{
        // Full-screen native Dialog owns its own real window; do not pretend
        // the covered Activity received a dialog surface's frame callback.
        if(!dialog)repeat(2){
            val commit=java.util.concurrent.CountDownLatch(1);var registered=false
            s.onActivity{a->val view=a.window.decorView;if(view.isHardwareAccelerated&&view.isShown&&view.hasWindowFocus()){
                view.viewTreeObserver.registerFrameCommitCallback{commit.countDown()};registered=true;view.postInvalidateOnAnimation()
            }}
            if(!registered||!commit.await(3,java.util.concurrent.TimeUnit.SECONDS))return false
        }
        // Public Android SDK UiAutomation idle window only; actual frame
        // commits above and native route/ownership/raw guards remain strict.
        try{inst.uiAutomation.waitForIdle(100,3000)}catch(_:java.util.concurrent.TimeoutException){return false}
        SystemClock.sleep(250);return true
    }
    private var stateFailure=""
    private fun state(id:String,s:ActivityScenario<NotesActivity>):Boolean=runCatching{
        assertFalse(nativeIme(s))
        var dark=false;s.onActivity{a->dark=(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES}
        assertEquals(InstrumentationRegistry.getArguments().getString("paperTheme")=="Dark",dark)
        assertTrue(model(s){m->m.readable&&!m.busy&&m.drawingSession==null&&m.notes.size==17&&when(id){
            "09a","22"->m.draft?.let{it.original?.id==uuid(2)&&it.checklist&&paperEditorRoute(it)==PaperEditorRoute.PopulatedNote&&it.paperCoverIndex==5&&tasks(it.body).size==5&&tasks(it.body).count{row->row.second.checked}==3}==true
            "10"->m.draft?.let{it.original?.id==uuid(6)&&paperEditorRoute(it)==PaperEditorRoute.Checklist&&it.checklistDueAt==stored(6).checklistDueAt&&tasks(it.body).size==8&&tasks(it.body).count{row->row.second.checked}==4}==true
            "12"->m.expandedDestination==ExpandedDestination.Attachments
            "13"->m.expandedDestination==ExpandedDestination.AttachmentPreview(uuid(10),uuid(3010))
            "14","14a"->m.draft!=null&&m.draft?.attachments?.isEmpty()==true
            "15"->m.expandedDestination==ExpandedDestination.Templates&&m.draft==null
            "25"->m.expandedDestination==ExpandedDestination.ShareNote(uuid(2))&&m.draft==null
            else->false
        }})
        when(id){
            "09a"->{
                fullyText("Edit note");node("editor-title").assertTextContains("Product Roadmap");fullyText("#launch");fullyText("#design")
                assertEquals(5,tasks(stored(2).body).size)
                node("checklist-task-"+tasks(stored(2).body).last().first).assertIsFocused()
                node("editor-undo").assertIsEnabled();node("editor-redo").assertIsNotEnabled()
                tasks(stored(2).body).forEach{(line,t)->target("checklist-toggle-$line");node("checklist-task-$line").assertTextContains(t.text);if(t.checked)node("checklist-toggle-$line").assertIsSelected()else node("checklist-toggle-$line").assertIsNotSelected()}
                listOf("editor-save","editor-undo","editor-redo","editor-more","editor-reminder","editor-insert","editor-checklist","editor-attach","editor-image","editor-scan","editor-voice").forEach{target(it)}
                listOf("paper-format-all","paper-format-bold","paper-format-italic","paper-format-underline","paper-format-strike","paper-format-highlight","paper-format-bullet","paper-format-numbered").forEach{target(it)}
            }
            "10"->{
                fullyText("Checklist");node("editor-title").assertTextContains("Launch checklist");fullyText("4 of 8 completed");fullyText("50%")
                node("editor-undo").assertIsEnabled();node("editor-redo").assertIsNotEnabled()
                tasks(stored(6).body).forEach{(line,t)->target("checklist-toggle-$line");target("checklist-reorder-$line");node("checklist-task-$line").assertTextContains(t.text)}
                listOf("editor-save","checklist-due-date","paper-checklist-completed","paper-checklist-clear","checklist-add").forEach{target(it)}
                listOf("indent","sort","due-date","attach","tags").forEach{target("paper-checklist-tool-$it")}
            }
            "22"->{
                node("note-cover-chooser").assertExists();assertTrue(fullyVisible("paper-cover-preview"));fullyText("Product Roadmap")
                node("paper-cover-5").assertIsSelected();listOf("editor-art-apply","editor-custom-cover-pick","editor-art-none").forEach{target(it)}
                listOf(5,6,3,0,8,7,9,2,4).forEach{target("paper-cover-$it")}
            }
            "12"->{
                node("paper-attachments").assertExists();node("tab-more").assertIsSelected()
                target("paper-attachments-select");node("paper-attachments-filter-0").assertIsSelected()
                (0..4).forEach{target("paper-attachments-filter-$it")}
                target("paper-attachments-view-images");target("paper-attachments-sort")
                listOf(3010,3008,3003).forEach{id->
                    target("paper-attachment-image-"+uuid(id));assertTrue("Actual current attachment image decoded at full native target: "+uuid(id),fullyVisible("paper-attachment-decoded-"+uuid(id)))
                }
                listOf(2002 to "2 pages",2003 to "02:14",2007 to "4 pages",2010 to "3 pages").forEach{(i,v)->
                    target("paper-attachment-"+uuid(i));target("paper-attachment-options-"+uuid(i));textWithin("paper-attachment-"+uuid(i),v,true)
                }
            }
            "13"->{
                node("paper-attachment-preview").assertExists();node("paper-preview-file-name").assertTextContains("Kingfisher.png")
                node("paper-preview-file-metadata").assertTextContains("Image · "+paperAttachmentBytes(stored(10).attachments.single{it.id==uuid(3010)}));assertTrue(fullyVisible("paper-preview-actual-image"))
                node("paper-preview-image-count").assertTextContains("1 of 14");target("paper-preview-parent-note")
                textWithin("paper-preview-parent-note","Birds of the wetlands");textWithin("paper-preview-parent-note","Study")
                listOf("paper-preview-prev-image","paper-preview-next-image","paper-preview-fullscreen","paper-preview-save","paper-preview-crop","paper-preview-markup","paper-preview-details","paper-preview-delete").forEach{target(it)}
                assertEquals(2732016,bytes(stored(10).attachments.single{it.id==uuid(3010)}).size)
            }
            "14"->{
                node("paper-scanner").assertExists();node("paper-camera-native-preview").assertIsDisplayed();assertFalse(shown("paper-scan-activate"))
                node("paper-scan-mode-0").assertIsSelected();node("paper-scan-shutter").assertIsEnabled()
                textWithin("paper-scan-page-count","1")
                listOf("paper-scan-shutter","paper-scan-gallery","paper-scan-mode-0","paper-scan-mode-1","paper-scan-mode-2","paper-scan-page-count","paper-scan-auto").forEach{target(it)}
            }
            "14a"->{
                node("paper-scan-review").assertExists();assertTrue(fullyVisible("paper-scan-actual-page"));fullyText("Page 1 of 2")
                node("paper-scan-filter-1").assertIsSelected()
                (0..3).forEach{target("paper-scan-filter-$it")}
                listOf("paper-scan-save","paper-scan-prev","paper-scan-next","paper-scan-retake","paper-scan-crop","paper-scan-rotate","paper-scan-ocr","paper-scan-add-page").forEach{target(it)}
            }
            "15"->{
                node("note-template-chooser").assertExists();node("paper-templates-tab-0").assertIsSelected()
                listOf("weekly-planner","meeting-notes","daily-journal","habit-tracker","reading-log","project-brief").forEach{val tid="paper-$it";target("editor-template-$tid");target("paper-template-favorite-$tid")}
                (0..2).forEach{target("paper-templates-tab-$it")};target("paper-template-search")
            }
            "25"->{
                node("paper-share-note").assertExists();fullyText("Product Roadmap");node("paper-share-format-0").assertIsSelected();node("paper-share-include-cover").assertIsOn()
                (0..3).forEach{target("paper-share-format-$it")};target("paper-share-include-cover");target("paper-share-apply")
            }
        };true
    }.getOrElse{stateFailure=it.toString();false}
    private fun capture(id:String,s:ActivityScenario<NotesActivity>,liveCamera:Boolean=false){
        val ui=inst.uiAutomation;val dialog=id=="22";val animatedCaret=id=="09a"
        try{
            val deadline=SystemClock.uptimeMillis()+35000
            while(SystemClock.uptimeMillis()<deadline){
                screen.waitForIdle()
                if(!ownsWindow(s,dialog)||!state(id,s)||!settleFrame(s,dialog)||!state(id,s)||!ownsWindow(s,dialog)){SystemClock.sleep(200);continue}
                val first=ui.takeScreenshot()?:continue;SystemClock.sleep(250)
                val actual=ui.takeScreenshot();val stable=actual!=null&&first.sameAs(actual);first.recycle()
                if(actual==null)continue
                try{
                    if((!liveCamera&&!animatedCaret&&!stable)||!ownsWindow(s,dialog)||!state(id,s)||actual.width>=actual.height)continue
                    // Mixed prose/checklist uses the actual note-editor route;
                    // the pure checklist keeps its existing separate root.
                    val rootTag=when(id){"22"->"note-cover-chooser";"09a"->"note-editor";"10"->"checklist-editor";"12"->"paper-attachments";"13"->"paper-attachment-preview";"14"->"paper-scanner";"14a"->"paper-scan-review";"15"->"note-template-chooser";"25"->"paper-share-note";else->error("Unknown screen")}
                    val tree=node(rootTag).printToString(maxDepth=60)
                    assertTrue(tree.isNotBlank()&&tree.contains(rootTag))
                    if(!ownsWindow(s,dialog)||!state(id,s))continue
                    val heading=if(liveCamera)"Actual LIVE Camera2 native frame; state/ownership verified before/after, camera pixels may naturally change; no masking/resize.\n" else if(animatedCaret)"Actual committed native editor frame, genuinely focused animated caret; state/ownership verified before/after, no freezing, masking or resize.\n" else "Actual app-owned route and fixture before/after; two full native screenshots identical; no masking/resize.\n"
                    val path=File(dir,"paper-$id.png");val hierarchy=File(dir,"paper-$id-hierarchy.txt")
                    assertFalse(path.exists());assertFalse(hierarchy.exists())
                    try{hierarchy.writeText(heading+tree);path.outputStream().use{assertTrue(actual.compress(Bitmap.CompressFormat.PNG,100,it))}}
                    catch(t:Throwable){path.delete();hierarchy.delete();throw t}
                    return
                }finally{actual.recycle()}
            };runCatching{pickerDiagnostic("app-route-$id-failure")};fail("Native C state/viewport/real frame not verified for $id: $stateFailure")
        }catch(t:Throwable){
            File(dir,"diagnostic-paper-$id.txt").writeText("NO CANONICAL CAPTURE\n"+t+"\n"+runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrDefault("Unavailable"))
            ui.takeScreenshot()?.let{b->try{File(dir,"diagnostic-paper-$id.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{b.recycle()}};throw t
        }
    }
    private fun product(s:ActivityScenario<NotesActivity>){
        tapText("View all");await("expanded-favorites");reveal("favorite-pinned-"+uuid(2));tap("favorite-pinned-"+uuid(2));await("expanded-detail")
        awaitModel(s){it.expandedDestination==ExpandedDestination.Detail(uuid(2))}
    }
    private fun edit(s:ActivityScenario<NotesActivity>,id:Int){
        val expected=ExpandedDestination.Detail(uuid(id))
        try{
            awaitModel(s){it.readable&&!it.busy&&it.expandedDestination==expected&&it.draft==null}
            reveal("detail-edit")
            liveStage("detail-edit-$id-before",s,true)
            screen.waitUntil(25000){model(s){it.readable&&!it.busy&&it.expandedDestination==expected&&it.draft==null}&&
                runCatching{node("detail-edit").assertIsEnabled();fullyVisible("detail-edit")}.getOrDefault(false)}
            target("detail-edit");node("detail-edit").assertIsEnabled()
            node("detail-edit").performTouchInput{click()}
            liveStage("detail-edit-$id-actual-tap",s,true)
            await("editor-title");awaitModel(s){it.draft?.original?.id==uuid(id)}
            liveStage("detail-edit-$id-actual-open",s,true)
        }catch(t:Throwable){liveStage("detail-edit-$id-failure",s,true);throw t}
    }
    private fun save(s:ActivityScenario<NotesActivity>,id:Int?=null,title:String?=null){
        action("editor-save");awaitModel(s){m->m.draft==null&&!m.busy}
        screen.waitUntil(25000){if(id!=null)snapshot().notes.any{it.id==uuid(id)}else snapshot().notes.any{it.title==title}}
    }
    private val galleryToken=java.util.UUID.randomUUID().toString()
    private fun openMoreEntry(tag:String,scroll:String="expanded-more"){action("tab-more");await("expanded-more");action(tag,scroll)}
    @Test fun testNativePaperWritingJourney(){
        seed()
        val before=stored(2);val initialTasks=tasks(before.body)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);product(s);edit(s,2)
            val done=initialTasks.first{it.second.checked}.first
            action("checklist-toggle-$done");awaitModel(s){!tasks(it.draft!!.body).single{r->r.first==done}.second.checked}
            action("checklist-toggle-$done");awaitModel(s){it.draft?.body==before.body&&it.draft?.runs==before.runs}
            focusAndHide(s,"checklist-task-"+initialTasks.last().first)
            capture("09a",s)
            val line=initialTasks.first{!it.second.checked}.first
            action("checklist-toggle-$line");awaitModel(s){tasks(it.draft!!.body).single{r->r.first==line}.second.checked}
            action("editor-undo");awaitModel(s){it.draft?.body==before.body&&it.draft?.runs==before.runs}
            action("editor-redo");awaitModel(s){tasks(it.draft!!.body).single{r->r.first==line}.second.checked}
            action("editor-undo");awaitModel(s){it.draft?.body==before.body}
            action("editor-more");await("editor-art");action("editor-art");await("note-cover-chooser");capture("22",s)
            action("paper-cover-3");node("paper-cover-3").assertIsSelected();action("editor-art-apply")
            awaitModel(s){it.draft?.paperCoverIndex==3};save(s,2)
            assertEquals(3,stored(2).paperCoverIndex);assertEquals(before.body,stored(2).body);assertEquals(before.runs,stored(2).runs);assertEquals(before.attachments,stored(2).attachments);assertEquals(before.tags,stored(2).tags)
        }
        // Separate explicit hiding from automatic cover selection. Actual
        // cancel must retain existing choice; Apply is a single draft edit.
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);product(s);edit(s,2)
            fun coverPicker(){action("editor-more");await("editor-art");action("editor-art");await("note-cover-chooser")}
            fun actualNoCover(){
                try{await("paper-cover-none-preview");textWithin("paper-cover-none-preview","No cover")}
                catch(t:Throwable){runCatching{liveStage("actual-no-cover-preview-failed",s,true)};throw t}
            }
            coverPicker();node("paper-cover-3").assertIsSelected()
            action("editor-art-none");actualNoCover()
            action("paper-page-back");await("editor-title")
            awaitModel(s){it.draft?.paperCoverIndex==3&&it.draft?.hideCover!=true}
            coverPicker();node("paper-cover-3").assertIsSelected()
            action("editor-art-none");actualNoCover();action("editor-art-apply")
            awaitModel(s){it.draft?.hideCover==true&&it.draft?.paperCoverIndex==null&&it.draft?.artIndex==null&&it.draft?.customCover==null}
            action("editor-undo");awaitModel(s){it.draft?.paperCoverIndex==3&&it.draft?.hideCover!=true}
            action("editor-redo");awaitModel(s){it.draft?.hideCover==true&&it.draft?.paperCoverIndex==null}
            save(s,2)
            screen.waitUntil(20000){stored(2).hideCover==true}
            val hidden=stored(2);assertNull(hidden.paperCoverIndex);assertNull(hidden.artIndex);assertNull(hidden.customCover)
            assertEquals(before.body,hidden.body);assertEquals(before.runs,hidden.runs);assertEquals(before.attachments,hidden.attachments);assertEquals(before.tags,hidden.tags)
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);await("paper-note-cover-hidden-"+uuid(2));product(s)
            assertTrue(stored(2).hideCover==true)
            action("detail-share");await("paper-share-note");node("paper-share-include-cover").assertIsOff().assertIsNotEnabled()
            action("paper-page-back");await("expanded-detail");edit(s,2)
            action("editor-more");action("editor-art");await("paper-cover-none-preview");textWithin("paper-cover-none-preview","No cover")
            action("editor-art-auto");screen.waitUntil(15000){!exists("paper-cover-none-preview")};action("editor-art-apply")
            awaitModel(s){it.draft?.hideCover!=true&&it.draft?.paperCoverIndex==null&&it.draft?.artIndex==null&&it.draft?.customCover==null}
            save(s,2);screen.waitUntil(20000){stored(2).hideCover!=true&&stored(2).paperCoverIndex==null}
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);assertTrue(stored(2).hideCover!=true);assertNull(stored(2).paperCoverIndex);assertFalse(exists("paper-note-cover-hidden-"+uuid(2)))
            product(s);edit(s,2);action("editor-more");action("editor-art");await("note-cover-chooser")
            action("paper-cover-3");action("editor-art-apply");awaitModel(s){it.draft?.paperCoverIndex==3&&it.draft?.hideCover!=true};save(s,2)
            screen.waitUntil(20000){stored(2).paperCoverIndex==3&&stored(2).hideCover!=true}
            assertEquals(before.body,stored(2).body);assertEquals(before.runs,stored(2).runs);assertEquals(before.attachments,stored(2).attachments);assertEquals(before.tags,stored(2).tags)
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);action("tab-folders");await("folders-heading");action("paper-folder-work");await("paper-folder-detail")
            action("folder-note-"+uuid(6),"paper-folder-detail");await("expanded-detail");edit(s,6)
            val original=stored(6);val completed=tasks(original.body).first{it.second.checked}.first
            action("checklist-toggle-$completed");awaitModel(s){!tasks(it.draft!!.body).single{r->r.first==completed}.second.checked}
            action("checklist-toggle-$completed");awaitModel(s){it.draft?.body==original.body}
            capture("10",s)
            action("checklist-toggle-0");awaitModel(s){tasks(it.draft!!.body).count{r->r.second.checked}==5}
            action("editor-undo");awaitModel(s){it.draft?.body==original.body}
            action("paper-checklist-completed");screen.waitUntil(15000){!exists("checklist-toggle-4")}
            action("paper-checklist-completed");await("checklist-toggle-4")
            action("paper-checklist-clear");dialogAction("Clear completed tasks?","Cancel")
            awaitModel(s){it.draft?.body==original.body}
            action("paper-checklist-clear");dialogAction("Clear completed tasks?","Clear")
            awaitModel(s){tasks(it.draft!!.body).size==4&&tasks(it.draft!!.body).none{r->r.second.checked}}
            action("editor-undo");awaitModel(s){it.draft?.body==original.body}
            action("checklist-due-date");action("paper-checklist-remove-date");awaitModel(s){it.draft?.checklistDueAt==null}
            save(s,6);assertNull(stored(6).checklistDueAt);assertEquals(original.body,stored(6).body)
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->ready(s);assertEquals(3,stored(2).paperCoverIndex);assertNull(stored(6).checklistDueAt);assertEquals(17,snapshot().notes.size)}
        proof("writing-functional","Actual mixed rich note with embedded checklist remains mixed, genuine task undo/redo and exact cover change/save, staged no-cover cancel and one Undo/Redo, durable hidden renderer/share disabled, real automatic reset and explicit cover reselection with content preserved, independent pure checklist completion/clear/undo, real due removal and fresh model reload. Other rich content and original media preserved.")
    }
    private fun exactAttachmentPreview(s:ActivityScenario<NotesActivity>,owner:String,source:NoteAttachment,position:String){
        awaitModel(s){m->m.expandedDestination==ExpandedDestination.AttachmentPreview(owner,source.id)&&m.notes.any{it.id==owner&&source in it.attachments}}
        screen.waitUntil(25000){runCatching{
            node("paper-preview-actual-image").assertContentDescriptionEquals(source.name)
            node("paper-preview-file-name").assertTextContains(source.name)
            node("paper-preview-image-count").assertTextContains(position)
            shown("paper-preview-actual-image")
        }.getOrDefault(false)}
        try{
            screen.waitUntil(25000){runCatching{
                val root=inst.uiAutomation.rootInActiveWindow?:return@runCatching false
                if(root.packageName?.toString()!=ctx.packageName)return@runCatching false
                val all=mutableListOf<String>();val queue=java.util.ArrayDeque<AccessibilityNodeInfo>();queue.add(root)
                while(queue.isNotEmpty()){
                    val n=queue.removeFirst()
                    if(n.isVisibleToUser)all+=listOfNotNull(n.text?.toString(),n.contentDescription?.toString())
                    for(i in 0 until n.childCount)n.getChild(i)?.let(queue::addLast)
                }
                source.name in all && position in all && shown("paper-preview-actual-image")
            }.getOrDefault(false)}
        }catch(t:Throwable){runCatching{liveStage("attachment-device-current-frame-failed",s,true)};throw t}
        assertTrue(shown("paper-preview-actual-image"))
    }
    /** Native SAF CreateDocument writes the explicitly selected COPY. Use an
     * isolated unique synthetic filename in Downloads, never a preexisting
     * or user-owned file. Verify every actual output byte before cleanup. */
    private fun liveStage(name:String,s:ActivityScenario<NotesActivity>?=null,window:Boolean=false){
        val msg="${SystemClock.uptimeMillis()} actual stage=$name"
        File(dir,"diagnostic-live-stages.txt").appendText(msg+"\n")
        android.util.Log.i("PaperCNative",msg)
        if(window)runCatching{pickerDiagnostic("stage-"+name)}
        if(s!=null)runCatching{
            s.onActivity{a->val m=ViewModelProvider(a)[NotesModel::class.java]
                File(dir,"diagnostic-live-stages.txt").appendText("actual Activity=${a.javaClass.simpleName} focus=${a.hasWindowFocus()} route=${m.expandedDestination} draft=${m.draft?.draftId} busy=${m.busy}\n")
            }
        }
    }
    private fun nativeAttachmentCopy(source:NoteAttachment,original:ByteArray){
        val name="GrapseePaperC-$galleryToken-copy.png"
        liveStage("copy-before-actual-unique-destination-check")
        val selectedFile=PaperDisposableDeviceFile.begin(name){liveStage(it)}
        liveStage("copy-actual-unique-destination-absent")
        val packages=setOf("com.google.android.documentsui","com.android.documentsui")
        try{
            liveStage("copy-before-save-action",window=true)
            action("paper-preview-save");liveStage("copy-save-action-returned",window=true)
            systemClickExact({it.contentDescription?.toString() in setOf("Show roots","Open navigation drawer")},packages,30000)
            // Native DocumentsUI can expose the background folder title and
            // the drawer row simultaneously. Target only the actual drawer.
            physicalExact("Downloads",packages,"/drawer_roots")
            liveStage("copy-downloads-selected",window=true)
            selectedFile.renamePicker(source.name)
            liveStage("copy-name-entered",window=true)
            // Exact real DocumentsUI confirmation is uppercased on API35.
        physicalExact("Save",packages,directResourceId="android:id/button1",ignoreCase=true)
            liveStage("copy-native-save-tapped",window=true)
            screen.waitUntil(45000){runCatching{screen.onAllNodesWithText("Copy saved.",useUnmergedTree=true).fetchSemanticsNodes().size==1}.getOrDefault(false)}
            val saved=screen.onNodeWithText("Copy saved.",useUnmergedTree=true);if(!saved.isDisplayed())saved.performScrollTo();saved.assertIsDisplayed()
            liveStage("copy-real-receipt-visible",window=true)
            val copied=selectedFile.read()
            assertArrayEquals("Native document-provider copy must preserve the exact selected source bytes",original,copied)
            assertArrayEquals(original,bytes(source))
            File(dir,"diagnostic-real-attachment-copy.png").writeBytes(copied)
            proof("attachment-copy-bytes","Actual native SAF Downloads copy, bytes=${copied.size}, sha256=${sha(copied)}, original still exact; synthetic filename=$name")
        }finally{selectedFile.cleanup()}
    }
    @Test fun testNativePaperAttachmentsJourney(){
        seed();val original=stored(10).attachments.single{it.id==uuid(3010)};val originalBytes=bytes(original)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);openMoreEntry("more-attachments");await("paper-attachments");capture("12",s)
            action("paper-attachment-image-"+uuid(3010));exactAttachmentPreview(s,uuid(10),original,"1 of 14");capture("13",s)
            liveStage("attachment-before-next",s,true)
            action("paper-preview-next-image");liveStage("attachment-next-tapped",s,true)
            val other=stored(8).attachments.single{it.id==uuid(3008)}
            exactAttachmentPreview(s,uuid(8),other,"2 of 14")
            liveStage("attachment-before-previous",s,true)
            action("paper-preview-prev-image");exactAttachmentPreview(s,uuid(10),original,"1 of 14")
            liveStage("attachment-before-copy",s,true)
            nativeAttachmentCopy(original,originalBytes);exactAttachmentPreview(s,uuid(10),original,"1 of 14")
            liveStage("attachment-before-fullscreen",s,true)
            try{
                action("paper-preview-fullscreen");await("paper-preview-zoom")
                // Fullscreen now owns the same genuine Activity as an
                // exclusive page. No invisible underlying reader controls,
                // off-screen modal or alternate synthetic route is accepted.
                fun exclusiveZoomReady()=runCatching{
                    shown("paper-preview-zoom")&&screen.onAllNodesWithTag("paper-attachment-preview",useUnmergedTree=true).fetchSemanticsNodes().isEmpty()&&
                        galleryForeground(s)&&!nativeIme(s)&&model(s){it.expandedDestination==ExpandedDestination.AttachmentPreview(uuid(10),uuid(3010))&&it.draft==null}
                }.getOrDefault(false)
                screen.waitUntil(25000){exclusiveZoomReady()}
                liveStage("attachment-actual-fullscreen-open",s,true)
                textWithin("paper-preview-zoom","100%")
                fun actualZoomImage(full:Boolean){
                    await("paper-preview-zoom-actual-image")
                    node("paper-preview-zoom-actual-image").assertContentDescriptionEquals("Kingfisher.png")
                    if(full)assertTrue("Actual unzoomed source image within the viewport",fullyVisible("paper-preview-zoom-actual-image"))
                }
                actualZoomImage(true)
                val min=48f*ctx.resources.displayMetrics.density-.1f
                fun safeZoomTarget(item:SemanticsNodeInteraction,label:String){
                    val actual=item.fetchSemanticsNode();val b=actual.boundsInRoot;val windowBounds=actual.boundsInWindow
                    var safe:android.graphics.Rect?=null
                    s.onActivity{a->
                        val inset=requireNotNull(a.window.decorView.rootWindowInsets).getInsets(android.view.WindowInsets.Type.systemBars())
                        val size=a.windowManager.currentWindowMetrics.bounds
                        safe=android.graphics.Rect(inset.left,inset.top,size.width()-inset.right,size.height()-inset.bottom)
                    }
                    val viewport=requireNotNull(safe)
                    assertTrue("Actual $label target fully visible and >=48dp on safe physical Activity viewport $viewport: $windowBounds",
                        item.isDisplayed()&&b.width>=actual.size.width-1f&&b.height>=actual.size.height-1f&&b.width>=min&&b.height>=min&&
                        windowBounds.left>=viewport.left-1f&&windowBounds.top>=viewport.top-1f&&windowBounds.right<=viewport.right+1f&&windowBounds.bottom<=viewport.bottom+1f)
                }
                fun fullZoomControl(label:String):SemanticsNodeInteraction{
                    val item=screen.onNode((hasContentDescription(label) or hasAnyDescendant(hasContentDescription(label))) and
                        SemanticsMatcher.expectValue(SemanticsProperties.Role,androidx.compose.ui.semantics.Role.Button) and hasAnyAncestor(hasTestTag("paper-preview-zoom")),useUnmergedTree=true)
                    screen.waitUntil(20000){runCatching{item.isDisplayed()}.getOrDefault(false)}
                    safeZoomTarget(item,label)
                    return item
                }
                val zoomIn=fullZoomControl("Zoom in");zoomIn.assertIsEnabled()
                val zoomOut=fullZoomControl("Zoom out");zoomOut.assertIsNotEnabled()
                target("paper-preview-zoom-reset");safeZoomTarget(node("paper-preview-zoom-reset"),"Reset");node("paper-preview-zoom-reset").assertIsEnabled()
                zoomIn.performTouchInput{click()}
                screen.waitUntil(20000){runCatching{textWithin("paper-preview-zoom","125%");exclusiveZoomReady()}.getOrDefault(false)}
                actualZoomImage(false)
                fullZoomControl("Zoom out").assertIsEnabled();fullZoomControl("Zoom in").assertIsEnabled()
                liveStage("attachment-actual-zoom-in",s,true)
                await("paper-preview-zoom-reset")
                liveStage("attachment-actual-reset-before",s,true)
                screen.waitUntil(20000){fullyVisible("paper-preview-zoom-reset")}
                target("paper-preview-zoom-reset");safeZoomTarget(node("paper-preview-zoom-reset"),"Reset");node("paper-preview-zoom-reset").assertIsEnabled();tap("paper-preview-zoom-reset")
                screen.waitUntil(20000){runCatching{textWithin("paper-preview-zoom","100%");exclusiveZoomReady()}.getOrDefault(false)}
                actualZoomImage(true)
                fullZoomControl("Zoom out").assertIsNotEnabled();fullZoomControl("Zoom in").assertIsEnabled()
                liveStage("attachment-actual-reset-after",s,true)
                val closeZoom=screen.onNode(hasTestTag("paper-page-back") and hasAnyAncestor(hasTestTag("paper-preview-zoom")),useUnmergedTree=true)
                closeZoom.assertIsDisplayed();closeZoom.assertIsEnabled()
                safeZoomTarget(closeZoom,"Back")
                closeZoom.performTouchInput{click()};screen.waitUntil(20000){!exists("paper-preview-zoom")}
                exactAttachmentPreview(s,uuid(10),original,"1 of 14")
                assertArrayEquals(originalBytes,bytes(original))
                liveStage("attachment-actual-fullscreen-back",s,true)
            }catch(t:Throwable){liveStage("attachment-fullscreen-or-reset-failure",s,true);throw t}
            liveStage("attachment-before-crop",s,true)
            action("paper-preview-crop");await("paper-image-edit");reveal("paper-image-crop-left")
            node("paper-image-crop-left").performSemanticsAction(SemanticsActions.SetProgress){assertTrue(it(.15f))}
            action("paper-image-edit-apply")
            screen.waitUntil(25000){stored(10).attachments.size==3}
            val derivative=stored(10).attachments.single{it.id!=uuid(3010)&&it.id!=uuid(2010)}
            assertEquals(NoteAttachmentKind.IMAGE,derivative.sourceKind);assertNotEquals(original.id,derivative.id)
            assertArrayEquals(originalBytes,bytes(original));assertTrue(bitmapBounds(bytes(derivative)).first<bitmapBounds(originalBytes).first)
            // Actual reader's removal confirmation uses the exact displayed
            // source. Cancel keeps both, real confirm unlinks only the newly
            // generated derivative, not the original or any unrelated file.
            liveStage("attachment-before-parent-reader",s,true)
            action("paper-preview-parent-note");await("expanded-detail")
            awaitModel(s){it.expandedDestination==ExpandedDestination.Detail(uuid(10))}
            val beforeRemove=snapshot();val removeId="detail-attachment-remove-"+derivative.id
            fun actualRemovalDialog(stage:String){
                await("confirm-remove-attachment");await("cancel-remove-attachment");fullyText(derivative.name)
                liveStage(stage,s,true)
                // Both controls must be the actual unique, visible dialog
                // targets, not an expanded external hit frame or a text-only tap.
                listOf("confirm-remove-attachment","cancel-remove-attachment").forEach{id->
                    target(id);node(id).assertIsEnabled()
                }
            }
            action(removeId,"expanded-detail");actualRemovalDialog("attachment-reader-remove-cancel-ready")
            tap("cancel-remove-attachment")
            screen.waitUntil(25000){listOf("confirm-remove-attachment","cancel-remove-attachment").all{id->
                    screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().isEmpty()
                }&&model(s){it.expandedDestination==ExpandedDestination.Detail(uuid(10))}
            }
            liveStage("attachment-reader-remove-cancelled",s,true)
            assertEquals(beforeRemove,snapshot())
            action(removeId,"expanded-detail");actualRemovalDialog("attachment-reader-remove-confirm-ready")
            tap("confirm-remove-attachment")
            screen.waitUntil(25000){stored(10).attachments.none{it.id==derivative.id}}
            assertEquals(beforeRemove.notes.filter{it.id!=uuid(10)},snapshot().notes.filter{it.id!=uuid(10)})
            assertEquals(beforeRemove.notes.single{it.id==uuid(10)}.attachments.filter{it.id!=derivative.id},stored(10).attachments)
            assertArrayEquals(originalBytes,bytes(original))
            action("paper-page-back");exactAttachmentPreview(s,uuid(10),original,"1 of 14")
            action("paper-page-back");await("paper-attachments")
            // Actual delete of distinct selected local files, originals outside
            // the note are not overwritten or falsely counted as deleted.
            val before=snapshot();val first=stored(2).attachments.single{it.id==uuid(2002)};val second=stored(7).attachments.single{it.id==uuid(2007)}
            liveStage("attachment-before-bulk-selection",s,true)
            action("paper-attachments-select");action("paper-attachment-"+first.id,"paper-attachments");action("paper-attachment-"+second.id,"paper-attachments")
            action("paper-attachment-delete-selection");tapText("Remove")
            screen.waitUntil(25000){stored(2).attachments.none{it.id==first.id}&&stored(7).attachments.none{it.id==second.id}}
            assertEquals(before.notes.filter{it.id !in setOf(uuid(2),uuid(7))},snapshot().notes.filter{it.id !in setOf(uuid(2),uuid(7))})
            assertArrayEquals(originalBytes,bytes(original))
        }
        proof("attachments-functional","Actual 14 image collection and exact source bytes/position/parent, browse exact selected decoded source, native SAF copy byte equality and native fullscreen, crop separate derivative of real source without overwriting, actual reader Cancel/confirmed exact derivative unlink and real confirmed two-note atomic unlink while unrelated notes preserved.")
    }
    private fun systemNode(predicate:(AccessibilityNodeInfo)->Boolean,packages:Set<String>):AccessibilityNodeInfo?{
        val root=inst.uiAutomation.rootInActiveWindow?:return null
        if(root.packageName?.toString() !in packages)return null
        val queue=java.util.ArrayDeque<AccessibilityNodeInfo>();queue.add(root)
        while(queue.isNotEmpty()){
            val n=queue.removeFirst();if(predicate(n))return n
            for(i in 0 until n.childCount)n.getChild(i)?.let(queue::addLast)
        }
        return null
    }
    private fun clickSystemIf(predicate:(AccessibilityNodeInfo)->Boolean,packages:Set<String>,timeout:Long):Boolean{
        val deadline=SystemClock.uptimeMillis()+timeout
        while(SystemClock.uptimeMillis()<deadline){
            var target=systemNode(predicate,packages)
            while(target!=null){
                if(target.isClickable&&target.isEnabled&&target.performAction(AccessibilityNodeInfo.ACTION_CLICK))return true
                target=target.parent
            }
            SystemClock.sleep(150)
        }
        return false
    }
    /** Physically touch the unique actual enabled native row, not a
     * semantic test action or label of a different/background window. */
    private fun physicalExact(label:String,packages:Set<String>,scopeSuffix:String?=null,directResourceId:String?=null,ignoreCase:Boolean=false){
        var result:android.graphics.Rect?=null
        var exactPackage:String?=null
        val deadline=SystemClock.uptimeMillis()+15000
        while(SystemClock.uptimeMillis()<deadline&&result==null){
            val root=inst.uiAutomation.rootInActiveWindow
            if(root!=null&&root.packageName?.toString() in packages){
                val rows=linkedMapOf<String,android.graphics.Rect>()
                val q=java.util.ArrayDeque<AccessibilityNodeInfo>();q.add(root)
                val window=android.graphics.Rect();root.getBoundsInScreen(window)
                while(q.isNotEmpty()){
                    val n=q.removeFirst()
                    for(i in 0 until n.childCount)n.getChild(i)?.let(q::addLast)
                    if(!n.isVisibleToUser||!n.isEnabled||n.isEditable||
                        listOfNotNull(n.text?.toString(),n.contentDescription?.toString()).none{it.equals(label,ignoreCase)})continue
                    if(directResourceId!=null&&(n.viewIdResourceName!=directResourceId||!n.isClickable))continue
                    var scope:AccessibilityNodeInfo?=n
                    while(scope!=null&&scopeSuffix!=null&&scope.viewIdResourceName?.endsWith(scopeSuffix)!=true)scope=scope.parent
                    if(scopeSuffix!=null&&scope==null)continue
                    var row:AccessibilityNodeInfo?=n
                    while(row!=null&&!row.isClickable)row=row.parent
                    if(row==null||!row.isEnabled||!row.isVisibleToUser)continue
                    val bounds=android.graphics.Rect();row.getBoundsInScreen(bounds)
                    val minimum=48f*ctx.resources.displayMetrics.density-.1f
                    if(window.contains(bounds)&&bounds.width()>=minimum&&bounds.height()>=minimum)
                        rows[bounds.toShortString()]=bounds
                }
                if(rows.size>1)fail("Ambiguous actual native row $label")
                if(rows.size==1){result=rows.values.single();exactPackage=root.packageName?.toString()}
            }
            if(result==null)SystemClock.sleep(150)
        }
        val bounds=checkNotNull(result){"No actual full 48dp native row: $label"}
        assertEquals(exactPackage,inst.uiAutomation.rootInActiveWindow?.packageName?.toString())
        physicalScreenTouch(bounds.exactCenterX(),bounds.exactCenterY())
    }
    private fun physicalScreenTouch(x:Float,y:Float){
        val start=SystemClock.uptimeMillis()
        for(kind in listOf(android.view.MotionEvent.ACTION_DOWN,android.view.MotionEvent.ACTION_UP)){
            val event=android.view.MotionEvent.obtain(start,SystemClock.uptimeMillis(),kind,x,y,0)
            try{event.source=android.view.InputDevice.SOURCE_TOUCHSCREEN;assertTrue("Actual native touchscreen event",inst.uiAutomation.injectInputEvent(event,true))}finally{event.recycle()}
        }
    }
    /** Real external system picker failure state, only on the disposable
     * native emulator. Never substitute its pixels for a canonical app view. */
    private fun pickerDiagnostic(label:String){
        val safe=label.replace(Regex("[^A-Za-z0-9_-]"),"-")
        val root=inst.uiAutomation.rootInActiveWindow
        val out=StringBuilder("NONCANONICAL genuine native system window.\nPackage=").append(root?.packageName).append('\n')
        fun visit(n:AccessibilityNodeInfo,depth:Int){
            if(depth>50)return
            val r=android.graphics.Rect();n.getBoundsInScreen(r)
            out.append("  ".repeat(depth)).append(n.className).append(" ID=").append(n.viewIdResourceName)
                .append(" text=").append(n.text).append(" desc=").append(n.contentDescription).append(" bounds=").append(r.toShortString())
                .append(" visible=").append(n.isVisibleToUser).append(" clickable=").append(n.isClickable).append(" editable=").append(n.isEditable).append('\n')
            for(i in 0 until n.childCount)n.getChild(i)?.let{visit(it,depth+1)}
        }
        root?.let{visit(it,0)}
        File(dir,"diagnostic-system-$safe.txt").writeText(out.toString())
        inst.uiAutomation.takeScreenshot()?.let{bitmap->try{File(dir,"diagnostic-system-$safe.png").outputStream().use{bitmap.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{bitmap.recycle()}}
    }
    private fun systemClickExact(predicate:(AccessibilityNodeInfo)->Boolean,packages:Set<String>,timeout:Long=18000){
        if(clickSystemIf(predicate,packages,timeout))return
        runCatching{pickerDiagnostic("unreachable-system-target")}
        fail("Actual system picker/permission target not reachable; no substitute selected. Active package="+inst.uiAutomation.rootInActiveWindow?.packageName)
    }
    private data class GalleryCheckpoint(val owner:String,val token:String,val queue:PaperScanQueue?)
    private fun galleryCheckpoint(s:ActivityScenario<NotesActivity>):GalleryCheckpoint{
        var result:GalleryCheckpoint?=null
        s.onActivity{a->
            val m=ViewModelProvider(a)[NotesModel::class.java]
            val owner=requireNotNull(m.draft?.draftId)
            val token=requireNotNull(m.paperScanHandoffToken(owner))
            result=GalleryCheckpoint(owner,token,PaperScanQueueStore.load(ctx,token))
        }
        return requireNotNull(result)
    }
    private fun galleryForeground(s:ActivityScenario<NotesActivity>):Boolean{
        if(inst.uiAutomation.rootInActiveWindow?.packageName?.toString()!=ctx.packageName)return false
        var focused=false;s.onActivity{focused=it.hasWindowFocus()}
        return focused
    }
    /** Real native DocumentsUI List item accessibility action, never the
     * separate Preview child or query. The action is valid only on the
     * same unique enabled full-size filename row and unchanged real scanner
     * ticket/queue. A successful dispatch is not the result: require actual
     * foreground scanner return and later independently verified source bytes. */
    private fun selectExactGalleryRow(s:ActivityScenario<NotesActivity>,name:String,packages:Set<String>,timeout:Long):Boolean{
        fun exactRow(root:AccessibilityNodeInfo,wanted:String=name):AccessibilityNodeInfo?{
            val rows=linkedMapOf<String,AccessibilityNodeInfo>();val q=java.util.ArrayDeque<AccessibilityNodeInfo>();q.add(root)
            while(q.isNotEmpty()){
                val n=q.removeFirst()
                val title=n.text?.toString();val desc=n.contentDescription?.toString().orEmpty()
                if(n.isVisibleToUser&&n.isEnabled&&!n.isEditable&&
                    (title==wanted||desc==wanted||desc.startsWith(wanted+","))){
                    var row:AccessibilityNodeInfo?=n
                    while(row!=null){
                        val parent=row.parent?:break
                        if(parent.viewIdResourceName?.endsWith("/dir_list")==true){
                            val r=android.graphics.Rect();row.getBoundsInScreen(r)
                            if(row.isVisibleToUser&&row.isEnabled&&r.width()>0&&r.height()>0)rows[r.toShortString()]=row
                            break
                        }
                        row=parent
                    }
                }
                for(i in 0 until n.childCount)n.getChild(i)?.let(q::addLast)
            }
            if(rows.size>1)fail("Ambiguous actual native exact rows: $wanted")
            return rows.values.singleOrNull()
        }
        fun waitForeground(ms:Long):Boolean{
            val end=SystemClock.uptimeMillis()+ms
            do{if(galleryForeground(s))return true;SystemClock.sleep(150)}while(SystemClock.uptimeMillis()<end)
            return false
        }
        fun imagesParent(root:AccessibilityNodeInfo,pkg:String):Boolean{
            // Actual failed API35 transition exposed the Images root's only
            // real folder GrapseePaperC, not the exact selected filename.
            val q=java.util.ArrayDeque<AccessibilityNodeInfo>();q.add(root)
            val crumbs=mutableListOf<String>()
            while(q.isNotEmpty()){
                val n=q.removeFirst()
                if(n.isVisibleToUser&&n.viewIdResourceName=="$pkg:id/breadcrumb_text")crumbs+=n.text?.toString().orEmpty()
                for(i in 0 until n.childCount)n.getChild(i)?.let(q::addLast)
            }
            return crumbs==listOf("Images")&&exactRow(root,"GrapseePaperC")!=null&&exactRow(root)==null
        }
        fun actualListRow(root:AccessibilityNodeInfo,pkg:String,wanted:String):Pair<AccessibilityNodeInfo,android.graphics.Rect>?{
            val row=exactRow(root,wanted)?:return null
            val bounds=android.graphics.Rect();row.getBoundsInScreen(bounds)
            val window=android.graphics.Rect();root.getBoundsInScreen(window)
            val min=48f*ctx.resources.displayMetrics.density-.1f
            return if(window.contains(bounds)&&bounds.width()>=min&&bounds.height()>=min&&
                row.viewIdResourceName=="$pkg:id/item_root"&&row.parent?.viewIdResourceName=="$pkg:id/dir_list"&&
                row.isVisibleToUser&&row.isEnabled&&row.isClickable&&row.actionList.any{it.id==AccessibilityNodeInfo.ACTION_CLICK})
                row to bounds else null
        }
        val deadline=SystemClock.uptimeMillis()+timeout
        while(SystemClock.uptimeMillis()<deadline){
            val initial=inst.uiAutomation.rootInActiveWindow
            if(initial!=null&&initial.packageName?.toString() in packages&&
                (exactRow(initial)!=null||imagesParent(initial,requireNotNull(initial.packageName?.toString())))){
                val pkg=requireNotNull(initial.packageName?.toString())
                val before=galleryCheckpoint(s)
                val listResource="$pkg:id/sub_menu_list"
                val listToggle=systemNode({it.viewIdResourceName==listResource&&it.contentDescription?.toString()=="List view"&&it.isEnabled&&it.isClickable&&it.isVisibleToUser},setOf(pkg))
                if(listToggle!=null)physicalExact("List view",setOf(pkg),directResourceId=listResource)
                // List view/directory navigation may replace the actual
                // DocumentsUI window or initially expose its Images parent.
                // Do not reuse the pre-transition root, click a stale file,
                // or allow any scanner callback before the one exact file.
                val settle=SystemClock.uptimeMillis()+10000
                var observed:String?=null
                var folderOpened=false
                var acceptedWindow:Int?=null
                var acceptedBounds:android.graphics.Rect?=null
                while(SystemClock.uptimeMillis()<settle&&acceptedWindow==null){
                    assertEquals("Actual scanner owner/token/queue unchanged before native file action",before,galleryCheckpoint(s))
                    val actual=inst.uiAutomation.rootInActiveWindow
                    if(actual==null){observed=null;SystemClock.sleep(150);continue}
                    assertEquals("Actual selected provider must remain the same during native navigation",pkg,actual.packageName?.toString())
                    val file=actualListRow(actual,pkg,name)
                    val folder=if(file==null&&!folderOpened&&imagesParent(actual,pkg))actualListRow(actual,pkg,"GrapseePaperC")else null
                    val wanted=if(file!=null)name else if(folder!=null)"GrapseePaperC"else null
                    val hit=file?:folder
                    val key=if(wanted!=null&&hit!=null)"${actual.windowId}|$wanted|${hit.second.toShortString()}"else null
                    if(key!=null&&key==observed&&hit!=null&&wanted!=null){
                        if(wanted==name){acceptedWindow=actual.windowId;acceptedBounds=hit.second;break}
                        // This is only the genuine parent directory navigation.
                        // Verify the actual current native directory again after
                        // taking noncanonical diagnostics, before one ACTION_CLICK.
                        liveStage("gallery-actual-images-parent-directory",s,true)
                        assertEquals(before,galleryCheckpoint(s))
                        val live=requireNotNull(inst.uiAutomation.rootInActiveWindow)
                        val current=requireNotNull(actualListRow(live,pkg,"GrapseePaperC")){"Exact native directory changed"}
                        assertTrue("Exact Images-parent List directory remains current",
                            live.packageName?.toString()==pkg&&live.windowId==actual.windowId&&imagesParent(live,pkg)&&current.second==hit.second)
                        assertTrue("Actual native directory ACTION_CLICK",current.first.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                        folderOpened=true;observed=null;SystemClock.sleep(150);continue
                    }
                    observed=key;SystemClock.sleep(150)
                }
                if(acceptedWindow==null||acceptedBounds==null){
                    pickerDiagnostic("gallery-list-view-exact-row-unavailable")
                    fail("Actual current native List filename not verified after bounded provider navigation: $name")
                }
                val windowId=requireNotNull(acceptedWindow)
                val bounds=requireNotNull(acceptedBounds)
                liveStage("gallery-exact-list-action:$name bounds=${bounds.toShortString()}",window=true)
                assertEquals("Actual scanner owner/token/queue unchanged before document choice",before,galleryCheckpoint(s))
                val live=requireNotNull(inst.uiAutomation.rootInActiveWindow)
                val liveRow=requireNotNull(exactRow(live)){"Exact row no longer present before real native action"}
                val liveBounds=android.graphics.Rect();liveRow.getBoundsInScreen(liveBounds)
                assertTrue("Exact actual List row and owner still match before native click",live.windowId==windowId&&live.packageName?.toString()==pkg&&
                    liveBounds==bounds&&liveRow.viewIdResourceName=="$pkg:id/item_root"&&liveRow.parent?.viewIdResourceName=="$pkg:id/dir_list"&&
                    liveRow.isVisibleToUser&&liveRow.isEnabled&&liveRow.isClickable&&liveRow.actionList.any{it.id==AccessibilityNodeInfo.ACTION_CLICK})
                assertTrue("Actual native DocumentsUI List item ACTION_CLICK not dispatched",liveRow.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                if(!waitForeground(13400)){
                    pickerDiagnostic("gallery-exact-list-action-no-foreground-return")
                    fail("Actual native List selection did not return to foreground scanner: $name")
                }
                proof("gallery-selection-"+name.substringAfterLast("-page-").substringBefore(".png"),
                    "Actual system package=$pkg; exact file=$name; unique native List row=${bounds.toShortString()}; real ACTION_CLICK; actual foreground scanner returned")
                return true
            }
            SystemClock.sleep(150)
        }
        return false
    }
    private fun pickExactGalleryFile(s:ActivityScenario<NotesActivity>,name:String){
        val packages=setOf("com.google.android.documentsui","com.android.documentsui")
        // Real Recent / initial document view, no assumed selected URI.
        if(selectExactGalleryRow(s,name,packages,3000))return
        runCatching{pickerDiagnostic("gallery-initial")}
        // Navigate only through an actual exposed system root. The fixture
        // files really live under Pictures/GrapseePaperC in MediaStore.
        val roots:(AccessibilityNodeInfo)->Boolean={it.contentDescription?.toString() in setOf("Show roots","Open navigation drawer")}
        if(clickSystemIf(roots,packages,5000)){
            if(clickSystemIf({it.isVisibleToUser&&(it.text?.toString()=="Images"||it.contentDescription?.toString()=="Images")},packages,5000)){
                if(selectExactGalleryRow(s,name,packages,3000))return
                if(clickSystemIf({it.isVisibleToUser&&it.text?.toString()=="GrapseePaperC"},packages,3000)&&selectExactGalleryRow(s,name,packages,5000))return
            }else{
                // An opened drawer must not hide the real search view.
                shell("input keyevent 4")
            }
        }
        runCatching{pickerDiagnostic("gallery-root")}
        // If files are not immediately materialized, use the actual native
        // file search, with the exact unique name from this test's insertion.
        if(clickSystemIf({n->n.isVisibleToUser&&(n.contentDescription?.toString() in setOf("Search","Search files","Search in files")||n.viewIdResourceName?.endsWith("menu_search")==true)},packages,6000)){
            val deadline=SystemClock.uptimeMillis()+10000
            var entered=false
            while(SystemClock.uptimeMillis()<deadline&&!entered){
                val field=systemNode({it.isVisibleToUser&&it.isEditable&&it.isEnabled},packages)
                if(field!=null){val args=android.os.Bundle().apply{putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,name)};entered=field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT,args)}
                if(!entered)SystemClock.sleep(150)
            }
            if(entered){
                if(selectExactGalleryRow(s,name,packages,6000))return
                // Commit the real native Search keyboard action if present.
                if(systemNode({it.isVisibleToUser&&it.isEditable&&it.text?.toString()==name},packages)!=null){shell("input keyevent 66");if(selectExactGalleryRow(s,name,packages,10000))return}
            }
        }
        runCatching{pickerDiagnostic("gallery-exact-not-reachable")}
        fail("Actual native DocumentsUI exact fixture row was not selectable: $name. No substitute file selected.")
    }
    private fun scannerStart(s:ActivityScenario<NotesActivity>){action("home-scan");await("paper-scanner");awaitModel(s){it.draft!=null}}
    /** Read only the exact scanner checkpoint of this disposable native draft.
     * The durable page UUID must agree with the decoded native Image, not
     * merely the static review title or an older page left on screen. */
    private fun exactScanPage(s:ActivityScenario<NotesActivity>,pageIndex:Int,count:Int,expectedId:String?=null,filter:Int?=null,rotation:Int?=null,cropped:Boolean=false):PaperScanQueue {
        var result:PaperScanQueue?=null
        var lastActual="Awaiting actual scanner state"
        try{screen.waitUntil(30000){
            var owner:String?=null;var token:String?=null
            s.onActivity{a->val m=ViewModelProvider(a)[NotesModel::class.java];owner=m.draft?.draftId;token=owner?.let(m::paperScanHandoffToken)}
            val q=token?.let{runCatching{PaperScanQueueStore.load(ctx,it)}.getOrNull()}
            val selectedFilters=(0..3).filter{i->runCatching{node("paper-scan-filter-$i").fetchSemanticsNode().config[SemanticsProperties.Selected]==true}.getOrDefault(false)}
            val saveReady=runCatching{node("paper-scan-save").assertIsEnabled();true}.getOrDefault(false)
            lastActual="Actual owner=$owner token=$token queue=$q; selected actual filters=$selectedFilters; actual Save enabled=$saveReady; expected pageIndex=$pageIndex count=$count ID=$expectedId filter=$filter rotation=$rotation cropped=$cropped"
            if(q==null||q.draftId!=owner||q.token!=token||q.pages.size!=count||q.current!=pageIndex||!q.review)return@waitUntil false
            val id=q.pages[pageIndex];if(expectedId!=null&&id!=expectedId)return@waitUntil false
            val fields=q.edits[pageIndex].split(',');if(fields.size!=6)return@waitUntil false
            if(filter!=null&&fields[1].toIntOrNull()!=filter)return@waitUntil false
            if(rotation!=null&&fields[0].toIntOrNull()!=rotation)return@waitUntil false
            if(cropped){val coords=fields.drop(2).map{it.toFloatOrNull() ?: return@waitUntil false};if(coords.zip(listOf(.04f,.037f,.96f,.963f)).any{(actual,wanted)->kotlin.math.abs(actual-wanted)>.006f})return@waitUntil false}
            if(!exists("paper-scan-page-$id")||!exists("paper-scan-actual-page")||q.pages.filter{it!=id}.any{exists("paper-scan-page-$it")})return@waitUntil false
            if(!saveReady||filter!=null&&selectedFilters!=listOf(filter))return@waitUntil false
            result=q;true
        }}catch(t:Throwable){
            File(dir,"diagnostic-scan-exact-page-failed.txt").writeText(lastActual+"\n"+t)
            runCatching{liveStage("scan-exact-page-failed",s,true)};throw t
        }
        val q=requireNotNull(result);val id=q.pages[pageIndex]
        reveal("paper-scan-page-$id");assertTrue(shown("paper-scan-actual-page"))
        textWithin("paper-scan-review","Page ${pageIndex+1} of $count")
        proof("scan-current-$id-${q.edits[pageIndex].replace(',','-')}","Actual persisted scan page $id ${pageIndex+1}/$count, edits=${q.edits[pageIndex]}, current decoded native page and enabled Save")
        return q
    }
    private fun scanStored(s:ActivityScenario<NotesActivity>,name:String,pages:Int){
        action("paper-scan-save");awaitModel(s){m->m.draft?.attachments?.singleOrNull()?.let{it.sourceKind==NoteAttachmentKind.SCAN&&it.mime=="application/pdf"}==true}
        await("editor-title");val a=run{var value:NoteAttachment?=null;s.onActivity{act->value=ViewModelProvider(act)[NotesModel::class.java].draft?.attachments?.single()};requireNotNull(value)}
        val original=bytes(a);assertTrue(original.copyOfRange(0,5).decodeToString()=="%PDF-")
        val f=File(dir,"diagnostic-scan-$name.pdf");f.writeBytes(original);assertEquals(pages,pdfPages(f))
        imeText(s,"editor-title",name);save(s,title=name)
        val persisted=snapshot().notes.single{it.title==name}.attachments.single();assertEquals(a,persisted);assertArrayEquals(original,bytes(persisted))
        proof("scan-$name-bytes", "Exact native scan PDF bytes=${original.size}, pages=$pages, sha256=${sha(original)}; persisted real SCAN attachment ID=${a.id}")
    }
    private fun pdfPages(f:File,requireImage:Boolean=false):Int {
        val descriptor=ParcelFileDescriptor.open(f,ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer=PdfRenderer(descriptor)
        return try{
            val chromatic=mutableSetOf<Int>()
            assertTrue(renderer.pageCount>0)
            for(i in 0 until renderer.pageCount){val p=renderer.openPage(i);try{
                val bitmap=Bitmap.createBitmap(180,240,Bitmap.Config.ARGB_8888)
                try{bitmap.eraseColor(Color.WHITE);p.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    val pixels=IntArray(180*240);bitmap.getPixels(pixels,0,180,0,0,180,240)
                    assertTrue("PDF page $i is truly rendered/nonblank",pixels.any{Color.red(it)<235||Color.green(it)<235||Color.blue(it)<235})
                    pixels.forEach{rgb->val r=Color.red(rgb);val g=Color.green(rgb);val b=Color.blue(rgb)
                        if(maxOf(r,g,b)-minOf(r,g,b)>22)chromatic.add(((r/4) shl 12) or ((g/4) shl 6) or (b/4))
                    }
                }finally{bitmap.recycle()}
            }finally{p.close()}}
            if(requireImage)assertTrue("Actual returned PDF with cover off must render the real chromatic source image",chromatic.size>=100)
            renderer.pageCount
        }finally{renderer.close()}
    }
    @Test fun testNativePaperCameraJourney(){
        seed()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);scannerStart(s);action("paper-scan-activate")
            systemClickExact({it.viewIdResourceName?.endsWith("permission_allow_foreground_only_button")==true||it.text?.toString()=="While using the app"},setOf("com.google.android.permissioncontroller","com.android.permissioncontroller"))
            await("paper-camera-native-preview")
            // Reference has one already acquired real page. Capture it first,
            // add another page through the native control, and only then
            // record the still-live scanner with the actual count 1.
            action("paper-scan-shutter");await("paper-scan-review");val captured=exactScanPage(s,0,1,filter=0,rotation=0)
            action("paper-scan-add-page");await("paper-camera-native-preview");capture("14",s,liveCamera=true)
            action("paper-scan-page-count");await("paper-scan-review");exactScanPage(s,0,1,captured.pages.single(),0,0);scanStored(s,"Native-camera-proof",1)
        }
        proof("scanner-functional","Real disposable platform Camera2 preview + permission action, actual shutter/image review and single-page native PDF persisted. Emulator camera not physical phone/document parity.")
    }
    private data class GalleryInput(val uri:Uri,val name:String,val sha256:String)
    private fun addGalleryPage(bytes:ByteArray,index:Int):GalleryInput{
        val name="GrapseePaperC-$galleryToken-page-$index.png"
        val values=ContentValues().apply{put(MediaStore.Images.Media.DISPLAY_NAME,name);put(MediaStore.Images.Media.MIME_TYPE,"image/png");put(MediaStore.Images.Media.RELATIVE_PATH,"Pictures/GrapseePaperC");put(MediaStore.Images.Media.IS_PENDING,1)}
        val uri=requireNotNull(ctx.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        requireNotNull(ctx.contentResolver.openOutputStream(uri)).use{it.write(bytes)}
        assertEquals(1,ctx.contentResolver.update(uri,ContentValues().apply{put(MediaStore.Images.Media.IS_PENDING,0)},null,null))
        assertEquals("content",uri.scheme);assertEquals("media",uri.authority)
        requireNotNull(ctx.contentResolver.query(uri,arrayOf(android.provider.OpenableColumns.DISPLAY_NAME),null,null,null)).use{c->
            assertTrue(c.moveToFirst());assertEquals(name,c.getString(0));assertFalse(c.moveToNext())
        }
        assertArrayEquals(bytes,requireNotNull(ctx.contentResolver.openInputStream(uri)).use{it.readBytes()})
        return GalleryInput(uri,name,sha(bytes))
    }
    private fun chooseGallery(s:ActivityScenario<NotesActivity>,index:Int){
        liveStage("scan-gallery-$index-before",s,true)
        action("paper-scan-gallery")
        val name="GrapseePaperC-$galleryToken-page-$index.png"
        try{
            pickExactGalleryFile(s,name)
            liveStage("scan-gallery-$index-actual-choice",s,true)
            await("paper-scan-review");await("paper-scan-actual-page")
            liveStage("scan-gallery-$index-current-review",s,true)
        }catch(t:Throwable){liveStage("scan-gallery-$index-failure",s,true);throw t}
    }
    private fun assertGalleryPageBytes(id:String,input:ByteArray){
        // The production import intentionally normalizes the selected PNG
        // to JPEG95. Independently use the known disposable input bytes
        // and native codec; no queue/media/model injection.
        val bitmap=requireNotNull(BitmapFactory.decodeByteArray(input,0,input.size,BitmapFactory.Options().apply{inPreferredConfig=Bitmap.Config.ARGB_8888}))
        val converted=try{ByteArrayOutputStream().use{out->assertTrue(bitmap.compress(Bitmap.CompressFormat.JPEG,95,out));out.toByteArray()}}finally{bitmap.recycle()}
        val f=File(ctx.filesDir,"editor-media/paper-scans/$id.jpg")
        assertTrue(f.isFile&&!java.nio.file.Files.isSymbolicLink(f.toPath()))
        val actual=f.readBytes();assertArrayEquals("Native selected input must be the exact independent synthetic page after JPEG95 normalization",converted,actual)
        proof("gallery-exact-page-$id","Actual queued image ID=$id input sha=${sha(input)} normalized JPEG sha=${sha(actual)} actual bytes=${actual.size}")
    }
    private fun progress(id:String,value:Float){reveal(id);node(id).performSemanticsAction(SemanticsActions.SetProgress){assertTrue(it(value))}}
    @Test fun testNativePaperScanReviewJourney(){
        seed();val input=PaperBatchCFixture.scanPages();val sources=input.mapIndexed{i,b->addGalleryPage(b,i+1)}
        assertEquals(2,sources.map{it.uri}.distinct().size)
        var completed=false;var primary:Throwable?=null
        try{
            ActivityScenario.launch(NotesActivity::class.java).use{s->
                ready(s);scannerStart(s);chooseGallery(s,1)
                val first=exactScanPage(s,0,1,filter=0,rotation=0).pages.single()
                assertGalleryPageBytes(first,input[0])
                action("paper-scan-add-page");await("paper-scanner");chooseGallery(s,2)
                val pair=exactScanPage(s,1,2,filter=0,rotation=0).pages
                assertEquals(first,pair.first());assertNotEquals(first,pair.last())
                assertFalse(input[0].contentEquals(input[1]))
                assertGalleryPageBytes(pair.first(),input[0]);assertGalleryPageBytes(pair.last(),input[1])
                action("paper-scan-prev");exactScanPage(s,0,2,first,0,0)
                reveal("paper-scan-filter-1");target("paper-scan-filter-1");node("paper-scan-filter-1").assertIsEnabled()
                liveStage("scan-real-filter-before",s,true)
                physicalExact("Colour",setOf(ctx.packageName))
                liveStage("scan-real-filter-tapped",s,true)
                exactScanPage(s,0,2,first,1,0)
                action("paper-scan-crop");progress("paper-scan-crop-0",.04f);progress("paper-scan-crop-1",.037f);progress("paper-scan-crop-2",.96f);progress("paper-scan-crop-3",.963f);action("paper-scan-crop-done")
                exactScanPage(s,0,2,first,1,0,cropped=true)
                action("paper-scan-next");exactScanPage(s,1,2,pair.last(),0,0)
                action("paper-scan-prev");exactScanPage(s,0,2,first,1,0,cropped=true)
                // Actual document input through the OS-selected file, not a
                // fake camera image. Filter and two-page state are canonical.
                capture("14a",s)
                listOf(90,180,270,0).forEach{degrees->action("paper-scan-rotate");exactScanPage(s,0,2,first,1,degrees,cropped=true)}
                action("paper-scan-ocr")
                screen.waitUntil(90000){runCatching{screen.onNodeWithText("Launch brief",substring=true,useUnmergedTree=true).isDisplayed()}.getOrDefault(false)}
                tapText("Done");scanStored(s,"Imported-scan-proof",2)
            }
            assertEquals(18,snapshot().notes.size)
            proof("scan-review-functional","Two actual imported private document PNGs through native picker, real filter/crop/rotation/offline OCR verified and genuine multipage native PDF attachment persisted. Input sha256="+input.joinToString(","){sha(it)})
            completed=true
        }catch(t:Throwable){primary=t;throw t}
        finally{
            val records=org.json.JSONArray()
            var cleanupFailure:Throwable?=null
            for((index,source) in sources.withIndex()){
                val record=org.json.JSONObject().put("uri",source.uri.toString()).put("name",source.name).put("inputSHA256",source.sha256)
                try{
                    assertEquals("GrapseePaperC-$galleryToken-page-${index+1}.png",source.name)
                    assertEquals(sha(input[index]),source.sha256)
                    assertEquals("content",source.uri.scheme);assertEquals("media",source.uri.authority)
                    val removed=ctx.contentResolver.delete(source.uri,null,null)
                    assertEquals("Delete only the exact test-created source",1,removed)
                    record.put("result","deleted").put("deletedRows",removed)
                }catch(denied:SecurityException){
                    // The genuine scanner already normalized and persisted
                    // both pages. The native MediaStore may deny deleting its
                    // now-released exact synthetic source after the real proof.
                    // Do not request broad permission or swallow any other
                    // failure. The strict host receipt must prove that this
                    // fresh disposable AVD itself was subsequently deleted.
                    val expected="${ctx.packageName} has no access to ${source.uri}"
                    if(completed&&denied.message==expected){
                        record.put("result","provider-denied-disposable-teardown-required").put("actualError",expected)
                    }else{
                        record.put("result","cleanup-failure").put("actualError",denied.toString())
                        if(cleanupFailure==null)cleanupFailure=denied else cleanupFailure!!.addSuppressed(denied)
                    }
                }catch(t:Throwable){
                    record.put("result","cleanup-failure").put("actualError",t.toString())
                    if(cleanupFailure==null)cleanupFailure=t else cleanupFailure!!.addSuppressed(t)
                }
                records.put(record)
            }
            try{File(dir,"diagnostic-scan-gallery-cleanup.json").writeText(org.json.JSONObject()
                .put("functionalVerified",completed).put("sources",records).toString(2))}
            catch(t:Throwable){if(cleanupFailure==null)cleanupFailure=t else cleanupFailure!!.addSuppressed(t)}
            cleanupFailure?.let{failure->if(primary!=null)primary!!.addSuppressed(failure)else throw failure}
        }
    }
    @Test fun testNativePaperTemplatesJourney(){
        seed();val id="paper-weekly-planner";val template=paperAdditionalTemplates.single{it.id==id}
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);openMoreEntry("more-templates");await("note-template-chooser");capture("15",s)
            action("paper-template-favorite-$id");screen.waitUntil(20000){runCatching{node("paper-template-favorite-$id").assertIsSelected();true}.getOrDefault(false)}
            action("paper-templates-tab-1");await("editor-template-$id");action("editor-template-$id");tapText("Use template")
            awaitModel(s){it.draft?.title==template.noteTitle&&it.draft?.body==template.body&&it.draft?.runs==template.runs}
            save(s,title=template.noteTitle)
        }
        assertEquals(18,snapshot().notes.size);assertEquals(template.body,snapshot().notes.single{it.title==template.noteTitle}.body)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            awaitModel(s){it.readable&&!it.busy&&it.notes.size==18}
            action("tab-more");await("expanded-more");action("more-templates","expanded-more");await("note-template-chooser")
            action("paper-templates-tab-1");node("paper-template-favorite-$id").assertIsSelected()
        }
        proof("templates-functional","Actual saved template bookmark survives fresh launch; real template body and rich headings created and persisted through native UI.")
    }
    private fun exportedFiles()=File(ctx.filesDir,"editor-media/paper-exports").listFiles()?.filter{it.isFile}?.toSet().orEmpty()
    private fun shareExport(s:ActivityScenario<NotesActivity>,format:Int,title:String):File{
        val before=exportedFiles();action("paper-share-format-$format");node("paper-share-format-$format").assertIsSelected()
        action("paper-share-apply")
        val ext=listOf("pdf","txt","png","md")[format]
        val deadline=SystemClock.uptimeMillis()+30000
        var result:File?=null
        while(SystemClock.uptimeMillis()<deadline){val now=exportedFiles()-before;result=now.singleOrNull{it.extension==ext&&(format!=2||it.name.startsWith("paper-export-"))&&it.length()>0}
            val pkg=inst.uiAutomation.rootInActiveWindow?.packageName?.toString().orEmpty()
            if(result!=null&&pkg!=ctx.packageName&&pkg in setOf("android","com.android.intentresolver","com.google.android.intentresolver"))break
            result=null;SystemClock.sleep(150)
        }
        val actual=requireNotNull(result){"Real native system share was not opened with $ext output"}
        val copied=File(dir,"diagnostic-export-${title.replace(' ','-')}.$ext");assertFalse(copied.exists());actual.copyTo(copied)
        assertArrayEquals(actual.readBytes(),copied.readBytes());shell("input keyevent 4")
        screen.waitUntil(20000){activeAppWindow()&&shown("paper-share-note")};return copied
    }
    @Test fun testNativePaperShareJourney(){
        seed()
        val outputs=mutableListOf<File>()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);product(s);awaitModel(s){it.readable&&!it.busy}
            val baseline=snapshot()
            action("detail-share");await("paper-share-note");capture("25",s)
            val pdf=shareExport(s,0,"Product Roadmap");assertTrue(pdfPages(pdf)>=1);outputs+=pdf
            // Text+Markdown output without cover; no silent format reduction,
            // no external recipient selected.
            action("paper-share-include-cover");node("paper-share-include-cover").assertIsOff()
            val txt=shareExport(s,1,"Product Roadmap");assertTrue(txt.readText().contains("Product Roadmap")&&txt.readText().contains("Before we ship"));outputs+=txt
            val png=shareExport(s,2,"Product Roadmap");val size=bitmapBounds(png.readBytes());assertEquals(1000,size.first);outputs+=png
            val md=shareExport(s,3,"Product Roadmap");val text=md.readText();assertTrue(text.contains("# Product Roadmap")&&text.contains("- [x]")&&text.contains("- [ ]"));outputs+=md
            assertEquals(baseline,snapshot())
            action("paper-page-back");await("expanded-detail");action("paper-page-back");await("expanded-favorites")
            action("tab-folders");await("folders-heading");action("paper-folder-ideas");await("paper-folder-detail")
            action("folder-note-"+uuid(8),"paper-folder-detail");await("expanded-detail");awaitModel(s){it.readable&&!it.busy}
            val imageBaseline=snapshot();action("detail-share");await("paper-share-note")
            if(runCatching{node("paper-share-include-cover").assertIsOn();true}.getOrDefault(false))action("paper-share-include-cover")
            node("paper-share-include-cover").assertIsOff()
            val imagePdf=shareExport(s,0,"A river in bloom");assertTrue(pdfPages(imagePdf,requireImage=true)>=2);outputs+=imagePdf
            assertEquals(imageBaseline,snapshot())
        }
        File(dir,"diagnostic-share-export-manifest.json").writeText(JSONArray(outputs.map{f->JSONObject().put("name",f.name).put("sha256",sha(f.readBytes())).put("bytes",f.length())}).toString(2))
        proof("share-functional","Real native system share opened then cancelled; actual private PDF/PNG/TXT/Markdown bytes and actual separate rendered image page; no external recipient selected. Saved notebook unchanged.")
    }
    private fun compactHeader(title:String,ids:List<String>){
        ids.forEach{target(it)}
        val boxes=ids.map{node(it).fetchSemanticsNode().boundsInRoot}
        val heading=screen.onAllNodesWithText(title,useUnmergedTree=true).fetchSemanticsNodes().minByOrNull{it.boundsInRoot.top}
        assertNotNull("Actual compact heading $title missing",heading)
        val h=requireNotNull(heading).boundsInRoot
        assertTrue(h.width>0f&&h.height>0f)
        boxes.forEach{r->assertTrue("Actual title overlaps real touch region $title",h.right<=r.left+1f||h.left>=r.right-1f||h.bottom<=r.top+1f||h.top>=r.bottom-1f)}
        for(i in boxes.indices)for(j in i+1 until boxes.size){val a=boxes[i];val b=boxes[j];assertTrue("Compact actual controls overlap",a.right<=b.left+1f||a.left>=b.right-1f||a.bottom<=b.top+1f||a.top>=b.bottom-1f)}
    }
    private fun actualCompactWritingAfterBack(s:ActivityScenario<NotesActivity>){
        // Short actual note must naturally fit after releasing the IME and
        // real chooser. Do not scroll to hide an overlapping/clipped title.
        screen.waitUntil(25000){
            galleryForeground(s)&&!nativeIme(s)&&!exists("note-template-chooser")&&
                fullyVisible("paper-editor-header-title")&&fullyVisible("editor-title")&&fullyVisible("editor-body")&&
                listOf("editor-back","editor-undo","editor-redo","editor-more","editor-save").all(::fullyVisible)
        }
        compactHeader("New note",listOf("editor-back","editor-undo","editor-redo","editor-more","editor-save"))
        val heading=node("paper-editor-header-title")
        heading.assertTextEquals("New note")
        val layouts=mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
        heading.performSemanticsAction(SemanticsActions.GetTextLayoutResult){result->assertTrue(result(layouts))}
        assertEquals("Actual compact header text layout",1,layouts.size)
        assertFalse("Actual compact header must not clip or truncate real title",layouts.single().hasVisualOverflow)
        target("editor-title");target("editor-body")
        node("editor-title").assertTextContains("Compact C")
        node("editor-body").assertTextContains("Actual compact native writing.")
        liveStage("compact-returned-writing-full-title-body-header",s,true)
    }
    private fun switchStyle(s:ActivityScenario<NotesActivity>,style:GrapseeAppearanceStyle){
        s.onActivity{a->ViewModelProvider(a)[NotesModel::class.java].setAppearanceStyle(style)}
        awaitModel(s){it.appearanceStyle==style}
    }
    @Test fun testNativePaperCompactAccessibility(){
        seed();val baseline=snapshot();val originalBytes=java.nio.file.Files.readAllBytes(file)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s)
            openMoreEntry("more-attachments");await("paper-attachments");compactHeader("Attachments",listOf("paper-page-back","paper-attachments-select"))
            for(i in 0..5){action("paper-attachments-filter-$i");node("paper-attachments-filter-$i").assertIsSelected()}
            action("paper-attachments-filter-0");action("paper-page-back");await("expanded-more")
            action("more-templates","expanded-more");await("note-template-chooser");compactHeader("Templates",listOf("paper-page-back","paper-template-search","paper-template-create"))
            listOf("All","Planning","Work","Journal","Study").forEach{reveal("paper-template-category-$it");target("paper-template-category-$it")}
            action("paper-page-back");await("expanded-more")
            // Actual Original appearance keeps existing native routes while
            // genuine new-only destinations are reached through real controls.
            switchStyle(s,GrapseeAppearanceStyle.Legacy);await("expanded-more")
            action("more-attachments","expanded-more");await("paper-attachments");action("paper-page-back");await("expanded-more")
            action("more-templates","expanded-more");await("note-template-chooser");action("paper-page-back");await("expanded-more")
            action("tab-notes")
            val bell=screen.onNodeWithContentDescription("Notifications",useUnmergedTree=true)
            screen.waitUntil(25000){runCatching{bell.isDisplayed()}.getOrDefault(false)}
            val beforePermission=ctx.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)
            val bellRect=bell.fetchSemanticsNode().boundsInRoot;val density=ctx.resources.displayMetrics.density
            assertTrue(bellRect.width/density>=47.98f&&bellRect.height/density>=47.98f);bell.performTouchInput{click()}
            await("paper-reminder-inbox");assertEquals(beforePermission,ctx.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS))
            awaitModel(s){it.expandedDestination==ExpandedDestination.Notifications}
            node("paper-page-back").assertIsEnabled()
            screen.onNodeWithTag("paper-page-back",useUnmergedTree=false).assertContentDescriptionEquals("Back")
            action("paper-page-back");screen.waitUntil(20000){runCatching{bell.isDisplayed()}.getOrDefault(false)}
            awaitModel(s){it.expandedDestination==null}
            assertEquals(beforePermission,ctx.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS))
            assertEquals(baseline,snapshot());assertArrayEquals(originalBytes,java.nio.file.Files.readAllBytes(file))
            switchStyle(s,GrapseeAppearanceStyle.Paper);await("home-new-note")
            action("home-new-note");await("editor-title");imeText(s,"editor-title","Compact C")
            imeText(s,"editor-body","Actual compact native writing.")
            var written:Draft?=null;s.onActivity{a->written=ViewModelProvider(a)[NotesModel::class.java].draft};val exact=requireNotNull(written)
            action("editor-more");action("editor-templates");await("note-template-chooser")
            liveStage("compact-before-template-preview",s,true)
            action("editor-template-paper-weekly-planner")
            val replace=screen.onNodeWithText("Replace writing")
            screen.waitUntil(20000){runCatching{replace.isDisplayed()}.getOrDefault(false)}
            awaitModel(s){it.draft==exact}
            liveStage("compact-real-replace-preview",s,true)
            tapText("Cancel")
            liveStage("compact-preview-cancel-tapped",s,true)
            try{await("note-template-chooser")}
            catch(t:Throwable){liveStage("compact-cancel-return-failed",s,true);throw t}
            assertFalse(runCatching{replace.isDisplayed()}.getOrDefault(false))
            awaitModel(s){it.draft==exact}
            liveStage("compact-real-chooser-restored",s,true)
            reveal("paper-page-back");target("paper-page-back");node("paper-page-back").assertIsEnabled()
            physicalExact("Back",setOf(ctx.packageName))
            liveStage("compact-real-chooser-back-tapped",s,true)
            try{actualCompactWritingAfterBack(s)}catch(t:Throwable){
                liveStage("compact-real-chooser-back-failed",s,true)
                File(dir,"diagnostic-compact-after-back-compose.txt").writeText(runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrElse{it.toString()})
                throw t
            }
            awaitModel(s){it.draft==exact}
            target("editor-save");action("editor-save")
            awaitModel(s){it.draft==null&&!it.busy}
            screen.waitUntil(20000){snapshot().notes.any{it.title=="Compact C"&&it.body=="Actual compact native writing."}}
        }
        assertEquals(18,snapshot().notes.size)
        proof("compact-functional","Actual compact large-text native header non-overlap and genuine 48dp chips; Legacy new-only Notes routes, actual Bell without permission request and unchanged notebook bytes; Paper writing and explicit template preview Cancel preserves exact live draft; restored natural short-writing viewport has unclipped genuine title/header/body and all five separate 48dp actions with IME absent, no test scroll; 48dp Save, exact persisted note.")
    }
}
