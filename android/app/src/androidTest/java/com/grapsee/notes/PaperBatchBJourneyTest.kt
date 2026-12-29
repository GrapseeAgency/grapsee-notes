package com.grapsee.notes

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.Build
import android.os.SystemClock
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

/** Explicit disposable Batch B actual notebook/attachment fixtures and
 * native journeys; isolated from Phase 1 and all user stores. */
@RunWith(AndroidJUnit4::class)
class PaperBatchBJourneyTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val file get()=ctx.filesDir.toPath().resolve("notes-v1.json")
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-batch-b")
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
            val primary=screen.onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange) and hasAnyAncestor(hasTestTag(scroll)),useUnmergedTree=true)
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
            val m=ViewModelProvider(a)[NotesModel::class.java];ready=m.readable&&!m.busy&&m.notes.size==24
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
    private fun seed(create:Boolean=false){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertTrue(dir.isDirectory||dir.mkdirs())
        PaperBatchBFixture.seed(ctx,create)
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
    }
    private fun tasks(note:Note)=draftChecklistLines(note.body).filter{it.second.text.isNotBlank()}
    private fun firstOpen(note:Note)=tasks(note).first{!it.second.checked}.first
    private fun model(s:ActivityScenario<NotesActivity>,check:(NotesModel)->Boolean):Boolean{
        var answer=false;s.onActivity{a->answer=check(ViewModelProvider(a)[NotesModel::class.java])};return answer
    }
    private fun textVisible(text:String):Boolean=runCatching{this.text(text).isDisplayed()}.getOrDefault(false)
    private fun fullyText(text:String){
        val item=this.text(text);item.assertIsDisplayed();val n=item.fetchSemanticsNode();val b=n.boundsInRoot
        assertTrue("Actual visible text clipped: "+text,b.width>=n.size.width-1f&&b.height>=n.size.height-1f)
    }
    private fun proof(name:String,detail:String){File(dir,"diagnostic-$name-proof.txt").writeText("NONCANONICAL actual native functional evidence\n"+detail)}
    private fun ownsWindow(s:ActivityScenario<NotesActivity>):Boolean{
        var focus=false;s.onActivity{a->focus=a.hasWindowFocus()&&a.window.decorView.isShown&&a.packageName==ctx.packageName}
        val ui=inst.uiAutomation
        return focus&&(ui.rootInActiveWindow?.packageName?.toString()==ctx.packageName||ui.windows.any{
            it.type==android.view.accessibility.AccessibilityWindowInfo.TYPE_APPLICATION&&(it.isActive||it.isFocused)&&it.root?.packageName?.toString()==ctx.packageName
        })
    }
    private var stateFailure=""
    private fun textWithin(tag:String,value:String){
        screen.onNode(hasText(value) and hasAnyAncestor(hasTestTag(tag)),useUnmergedTree=true).assertIsDisplayed()
    }
    private fun state(id:String,s:ActivityScenario<NotesActivity>):Boolean=runCatching{
        assertTrue(model(s){m->m.readable&&!m.busy&&m.draft==null&&m.drawingSession==null&&m.notes.size==24&&
            when(id){
                "05"->m.expandedDestination==ExpandedDestination.Tags&&m.tags.size==8&&m.collections.size==3
                "05a"->m.expandedDestination==ExpandedDestination.CreateTag()&&m.tags.none{it.name=="design"}
                "05b"->m.expandedDestination==ExpandedDestination.CreateCollection()&&m.collections.none{it.name=="Open tasks"}
                "05c"->m.expandedDestination==ExpandedDestination.Collection("tag:design")
                "06"->m.expandedDestination==ExpandedDestination.Collection("open-tasks")&&collectionNotes(m.snapshot(),"open-tasks").size==4
                "26"->m.expandedDestination==ExpandedDestination.CollectionsLibrary
                "07"->m.expandedDestination==ExpandedDestination.Favorites
                "08"->m.expandedDestination==ExpandedDestination.Detail(uuid(2))
                "08a"->m.expandedDestination==ExpandedDestination.MoveNote(uuid(2))&&m.notes.single{it.id==uuid(2)}.folderId=="work"
                else->false
            }})
        assertFalse(nativeIme(s))
        var actualTheme=false;s.onActivity{a->actualTheme=(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES}
        assertEquals(InstrumentationRegistry.getArguments().getString("paperTheme")=="Dark",actualTheme)
        when(id){
            "05"->{
                node("expanded-tags").assertExists();node("tab-tags").assertIsSelected();target("add-tag");target("add-collection")
                mapOf("design" to 7,"launch" to 4,"meeting" to 3,"personal" to 6,"travel" to 2,"reading" to 4,"ideas" to 3,"research" to 5).forEach{(tag,count)->
                    target("tag-chip-$tag");textWithin("tag-chip-$tag",count.toString())
                }
                listOf("open-tasks" to "4 notes","with-files" to "9 notes","this-week" to "12 notes").forEach{(id,count)->target("paper-collection-$id");textWithin("paper-collection-$id",count)}
            }
            "05a"->{
                node("paper-create-tag").assertExists();node("paper-tag-name").assertTextContains("design");fullyText("#design")
                for(i in 0..7)target("paper-tag-colour-$i")
                node("paper-tag-colour-6").assertIsSelected();target("paper-tag-assign");target("paper-folder-pin");node("paper-folder-pin").assertIsOff()
                target("paper-tag-save")
            }
            "05b"->{
                node("paper-create-collection").assertExists();node("paper-collection-name").assertTextContains("Open tasks");target("paper-collection-name-edit")
                node("paper-collection-match-0").assertIsSelected();target("paper-collection-match-0");target("paper-collection-match-1")
                target("paper-rule-value-0");target("paper-rule-value-1");target("paper-rule-remove-0");target("paper-rule-remove-1")
                fullyText("Has open items");fullyText("All active notes");target("paper-collection-add-rule")
                fullyText("4 matching notes");target("paper-collection-save")
            }
            "05c"->{
                node("paper-tag-detail").assertExists();node("tab-tags").assertIsSelected();fullyText("#design");fullyText("7 notes")
                node("paper-collection-list").assertIsSelected()
                listOf(2,3,4,8,6,7,9).forEach{target("folder-note-"+uuid(it))}
            }
            "06"->{
                node("paper-collection-detail").assertExists();node("tab-tags").assertIsSelected();fullyText("4 notes · 9 tasks left")
                val n=Notebook(file).snapshot().notes
                listOf(2,5,6,9).forEach{num->
                    val note=n.single{it.id==uuid(num)}
                    val t=tasks(note);fullyText(note.title);fullyText("${t.count{it.second.checked}} of ${t.size}")
                    target("paper-collection-task-${note.id}-${firstOpen(note)}");target("paper-collection-note-options-${note.id}")
                };target("paper-edit-rules")
            }
            "26"->{
                node("paper-collections-library").assertExists();node("tab-tags").assertIsSelected();fullyText("Collections")
                listOf("open-tasks" to "4 notes","with-files" to "9 notes","this-week" to "12 notes").forEach{(id,count)->target("paper-collection-$id");textWithin("paper-collection-$id",count)}
            }
            "07"->{
                node("expanded-favorites").assertExists();node("tab-notes").assertIsSelected();target("tab-notes")
                val notes=Notebook(file).snapshot().notes
                listOf(2,3).forEach{number->
                    val n=notes.single{it.id==uuid(number)};target("favorite-pinned-"+n.id);target("paper-note-options-"+n.id);fullyText(n.displayTitle)
                }
                listOf(4,5,10,8).forEach{number->
                    val n=notes.single{it.id==uuid(number)}
                    target("favorite-note-"+n.id);textWithin("favorite-note-"+n.id,n.displayTitle)
                    target("paper-unfavorite-"+n.id);node("paper-unfavorite-"+n.id).assertIsSelected()
                }
            }
            "08"->{
                node("expanded-detail").assertExists();fullyText("Product Roadmap");fullyText("January release");fullyText("Before we ship")
                screen.onNode(hasText("January release") and SemanticsMatcher.keyIsDefined(SemanticsProperties.Heading),useUnmergedTree=true).assertIsDisplayed()
                screen.onNode(hasText("Before we ship") and SemanticsMatcher.keyIsDefined(SemanticsProperties.Heading),useUnmergedTree=true).assertIsDisplayed()
                val note=Notebook(file).snapshot().notes.single{it.id==uuid(2)}
                tasks(note).forEach{(i,t)->target("detail-check-$i");fullyText(t.text)}
                val file=note.attachments.single{it.id==uuid(2002)}
                target("detail-tags")
                val catalog=Notebook(this.file).snapshot().tags
                note.tags.forEach{id->textWithin("detail-tags","#"+catalog.single{it.id==id}.name)}
                target("detail-attachment-"+file.id);textWithin("detail-attachment-"+file.id,file.name)
                textWithin("detail-attachment-"+file.id,"2 pages")
                target("detail-attachment-remove-"+file.id)
                listOf("detail-edit","detail-remind","detail-move","detail-archive","detail-delete").forEach{target(it)}
            }
            "08a"->{
                node("paper-move-note").assertExists();fullyText("Product Roadmap")
                listOf("work","personal","journal","ideas","study","travel").forEach{target("paper-move-folder-$it")}
                node("paper-move-folder-ideas").assertIsSelected();target("paper-move-confirm")
            }
        }
        true
    }.getOrElse{stateFailure=it.toString();false}
    private fun settleDisplayedFrame(s:ActivityScenario<NotesActivity>):Boolean{
        repeat(2){
            val commit=java.util.concurrent.CountDownLatch(1);var registered=false
            s.onActivity{a->
                val view=a.window.decorView
                if(view.isHardwareAccelerated&&view.isShown&&view.hasWindowFocus()){
                    view.viewTreeObserver.registerFrameCommitCallback{commit.countDown()}
                    registered=true;view.postInvalidateOnAnimation()
                }
            }
            if(!registered||!commit.await(3,java.util.concurrent.TimeUnit.SECONDS))return false
        }
        SystemClock.sleep(250);return true
    }
    private fun capture(id:String,s:ActivityScenario<NotesActivity>){
        val ui=inst.uiAutomation
        val info=ui.serviceInfo;info.flags=info.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;ui.setServiceInfo(info)
        try{
            val deadline=SystemClock.uptimeMillis()+30000
            while(SystemClock.uptimeMillis()<deadline){
                screen.waitForIdle()
                if(!ownsWindow(s)||!state(id,s)){SystemClock.sleep(200);continue}
                if(!settleDisplayedFrame(s)||!ownsWindow(s)||!state(id,s))continue
                val before=ui.takeScreenshot()?:continue
                SystemClock.sleep(250)
                val after=ui.takeScreenshot()
                val stable=after!=null&&before.sameAs(after);before.recycle()
                if(after==null)continue
                try{
                    if(!stable||!ownsWindow(s)||!state(id,s)||after.width>=after.height)continue
                    val path=File(dir,"paper-$id.png");assertFalse(path.exists())
                    path.outputStream().use{assertTrue(after.compress(Bitmap.CompressFormat.PNG,100,it))}
                    File(dir,"paper-$id-hierarchy.txt").writeText("Actual app-owned route and fixture before/after, two full native display screenshots identical; no masking/resize.\n"+
                        screen.onRoot(useUnmergedTree=true).printToString(maxDepth=50))
                    return
                }finally{after.recycle()}
            }
            fail("Expected route, actual fixture, simultaneous viewport and true native compositor state not confirmed for $id: $stateFailure")
        }catch(t:Throwable){
            File(dir,"diagnostic-paper-$id.txt").writeText("NO CANONICAL CAPTURE\n"+t+"\n"+
                runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrDefault("Unavailable"))
            ui.takeScreenshot()?.let{b->try{File(dir,"diagnostic-paper-$id.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{b.recycle()}}
            throw t
        }
    }

    private fun tagsRoot(){tap("tab-tags");await("expanded-tags")}
    @Test fun testNativePaperOrganizeJourney(){
        seed()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);tagsRoot();capture("05",s)
            action("tag-chip-design");await("paper-tag-detail");capture("05c",s)
            action("paper-collection-grid");node("paper-collection-grid").assertIsSelected()
            action("paper-collection-list");node("paper-collection-list").assertIsSelected()
            tap("paper-page-back");await("expanded-tags");action("paper-collection-open-tasks","expanded-tags")
            await("paper-collection-detail");capture("06",s)
            val note=Notebook(file).snapshot().notes.single{it.id==uuid(2)};val first=firstOpen(note)
            action("paper-collection-note-options-${note.id}")
            val option=screen.onNode(hasText("Open note") and hasAnyAncestor(hasTestTag("paper-popup-menu")),useUnmergedTree=true)
            option.assertIsDisplayed();option.performTouchInput{click()}
            await("expanded-detail")
            assertTrue(model(s){it.expandedDestination==ExpandedDestination.Detail(note.id)&&it.draft==null})
            fullyText("Product Roadmap");action("paper-page-back");await("paper-collection-detail")
            screen.waitUntil(25000){textVisible("4 notes · 9 tasks left")}
            assertEquals(note.body,Notebook(file).snapshot().notes.single{it.id==note.id}.body)
            action("paper-collection-task-${note.id}-$first")
            screen.waitUntil(25000){tasks(Notebook(file).snapshot().notes.single{it.id==note.id}).single{it.first==first}.second.checked}
            screen.waitUntil(20000){textVisible("4 notes · 8 tasks left")}
            fullyText("4 notes · 8 tasks left")
            tap("paper-page-back");await("expanded-tags")
            action("paper-collections-library","expanded-tags");await("paper-collections-library");capture("26",s)
            val actual=Notebook(file).snapshot()
            assertEquals(24,actual.notes.size);assertEquals(8,actual.tags.size);assertEquals(3,actual.collections.size)
        }
        proof("organize-functional","Actual tags/typed collections and counts, same real tag list/grid, actual per-note menu opens exact reader and Back restores 9 tasks, actual task toggle updates 9 to 8 remaining, other catalog identities preserved.")
    }
    @Test fun testNativePaperCreationJourney(){
        seed(true)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);tagsRoot();action("add-tag");await("paper-create-tag")
            imeText(s,"paper-tag-name","design");action("paper-tag-colour-6");capture("05a",s)
            action("paper-tag-assign");action("paper-tag-assign-"+uuid(2));tapText("Done")
            action("paper-folder-pin");action("paper-tag-save")
            screen.waitUntil(25000){Notebook(file).snapshot().tags.any{it.name=="design"&&it.color==6&&it.pinned}}
            val snapshot=Notebook(file).snapshot();val tag=snapshot.tags.single{it.name=="design"}
            assertEquals(listOf(uuid(2)),snapshot.notes.filter{tag.id in it.tags}.map{it.id})
            await("expanded-tags")
            // The actual duplicate is rejected with inline UI feedback; no
            // second persisted tag and no note membership mutation.
            action("add-tag","expanded-tags");await("paper-create-tag");imeText(s,"paper-tag-name","design")
            action("paper-tag-save")
            val tagError=text("A tag with this name already exists.")
            screen.waitUntil(20000){runCatching{tagError.fetchSemanticsNode();true}.getOrDefault(false)}
            if(!tagError.isDisplayed())tagError.performScrollTo()
            assertTrue(tagError.isDisplayed());await("paper-create-tag")
            assertEquals(snapshot,Notebook(file).snapshot())
            tap("paper-page-back");await("expanded-tags")
            action("add-collection","expanded-tags");await("paper-create-collection")
            action("paper-collection-name-edit");node("paper-collection-name").assertIsFocused()
            screen.waitUntil(12000){nativeIme(s)}
            // Real pencil focuses the actual name field; then perform the
            // existing data entry through the real IME and hide it.
            imeText(s,"paper-collection-name","Open tasks")
            action("paper-rule-remove-0");action("paper-collection-add-rule");action("paper-rule-kind-checklist");action("paper-rule-option-open")
            action("paper-collection-add-rule");action("paper-rule-kind-location");action("paper-rule-option-active")
            capture("05b",s)
            action("paper-collection-match-1");screen.waitUntil(20000){textVisible("24 matching notes")}
            action("paper-collection-match-0");screen.waitUntil(20000){textVisible("4 matching notes")}
            action("paper-collection-save")
            screen.waitUntil(25000){Notebook(file).snapshot().collections.any{it.name=="Open tasks"}}
            val saved=Notebook(file).snapshot();val c=saved.collections.single{it.name=="Open tasks"}
            assertTrue(c.requireAll);assertEquals(listOf(PaperCollectionRule(PaperCollectionRuleKind.CHECKLIST,"open"),PaperCollectionRule(PaperCollectionRuleKind.LOCATION,"active")),c.rules)
            assertEquals(4,collectionNotes(saved,c.id).size);assertEquals(24,saved.notes.size)
            await("expanded-tags");action("add-collection","expanded-tags");await("paper-create-collection")
            imeText(s,"paper-collection-name","Open tasks")
            screen.waitUntil(20000){runCatching{node("paper-collection-save").assertIsEnabled();true}.getOrDefault(false)}
            action("paper-collection-save")
            val collectionError=text("Choose a unique collection name.")
            screen.waitUntil(20000){runCatching{collectionError.fetchSemanticsNode();true}.getOrDefault(false)}
            if(!collectionError.isDisplayed())collectionError.performScrollTo()
            assertTrue(collectionError.isDisplayed());await("paper-create-collection")
            assertEquals(saved,Notebook(file).snapshot())
            tap("paper-page-back");await("expanded-tags")
        }
        proof("creation-functional","Actual design tag colour/assignment/pin saved; actual pencil focuses real keyboard field; real typed rules All/Any preview 4/24, exact rule order, persisted collection. Both actual duplicate submissions rejected inline with persisted snapshot unchanged.")
    }
    @Test fun testNativePaperReaderJourney(){
        seed()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);tapText("View all");await("expanded-favorites");capture("07",s)
            val first=Notebook(file).snapshot().notes.single{it.id==uuid(4)}
            action("paper-unfavorite-"+first.id)
            screen.waitUntil(25000){Notebook(file).snapshot().notes.single{it.id==first.id}.favorite==false}
            val pinBefore=Notebook(file).snapshot().notes.single{it.id==uuid(2)}
            assertTrue(pinBefore.pinned)
            action("favorite-pinned-"+uuid(2));await("expanded-detail");capture("08",s)
            action("detail-move");await("paper-move-note");action("paper-move-folder-ideas");capture("08a",s)
            action("paper-move-confirm")
            screen.waitUntil(25000){Notebook(file).snapshot().notes.single{it.id==pinBefore.id}.folderId=="ideas"}
            val moved=Notebook(file).snapshot().notes.single{it.id==pinBefore.id}
            assertEquals(pinBefore.title,moved.title);assertEquals(pinBefore.body,moved.body);assertEquals(pinBefore.runs,moved.runs)
            assertEquals(pinBefore.attachments,moved.attachments);assertEquals(pinBefore.tags,moved.tags);assertEquals(pinBefore.pinned,moved.pinned)
            assertEquals(pinBefore.favorite,moved.favorite);assertEquals(24,Notebook(file).snapshot().notes.size)
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->ready(s);assertEquals("ideas",Notebook(file).snapshot().notes.single{it.id==uuid(2)}.folderId)}
        proof("reader-functional","Actual independent pin/favourite, native rich tasks and actual same-note tags, genuine PDF filename/two-page metadata and separate Remove target, real move exact note to Ideas, body/runs/tags/attachments/flags unchanged and reload.")
    }
    @Test fun testNativePaperCompactAccessibility(){
        seed(true)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);tagsRoot();action("add-tag");await("paper-create-tag")
            imeText(s,"paper-tag-name","Compact tag");action("paper-tag-colour-6");action("paper-tag-save")
            screen.waitUntil(25000){Notebook(file).snapshot().tags.any{it.name=="Compact tag"&&it.color==6}}
            assertEquals(24,Notebook(file).snapshot().notes.size)
        }
        proof("compact-functional","Actual compact large-text 48dp tag controls, real save.")
    }
}
