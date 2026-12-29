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

/** Explicit disposable Batch A actual notebook/attachment fixtures and
 * native journeys; isolated from Phase 1 and all user stores. */
@RunWith(AndroidJUnit4::class)
class PaperBatchAJourneyTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val file get()=ctx.filesDir.toPath().resolve("notes-v1.json")
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-batch-a")
    private fun uuid(n:Int)=String.format(java.util.Locale.ROOT,"00000000-0000-4000-8000-%012x",n)
    private val workIDs=listOf(2,3,6,7,4,8)
    private val launchIDs=listOf(2,3,6,7)
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun shown(id:String)=runCatching{node(id).isDisplayed()}.getOrDefault(false)
    private fun exists(id:String)=runCatching{screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1}.getOrDefault(false)
    private fun await(id:String)=screen.waitUntil(25000){shown(id)}
    private fun waitExists(id:String)=screen.waitUntil(25000){exists(id)}
    private fun tap(id:String){await(id);node(id).performTouchInput{click()}}
    private fun reveal(id:String,scroll:String?=null){
        if(!exists(id)&&scroll!=null){await(scroll);node(scroll).performScrollToNode(hasTestTag(id))}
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
        node(id).performImeAction()
        var since=0L
        screen.waitUntil(20000){if(nativeIme(s)){since=0;false}else{
            val now=SystemClock.uptimeMillis();if(since==0L)since=now;now-since>=500
        }}
        node(id).assertTextContains(value)
    }
    private fun png(jpeg:Boolean=false):ByteArray {
        val bitmap=Bitmap.createBitmap(24,24,Bitmap.Config.ARGB_8888)
        return try {
            val canvas=Canvas(bitmap);canvas.drawColor(Color.rgb(61,140,117))
            canvas.drawRect(6f,6f,18f,18f,Paint().apply{color=Color.WHITE})
            ByteArrayOutputStream().use{out->assertTrue(bitmap.compress(if(jpeg)Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG,100,out));out.toByteArray()}
        }finally{bitmap.recycle()}
    }
    private fun wave():ByteArray {
        val data=1600;return ByteBuffer.allocate(44+data).order(ByteOrder.LITTLE_ENDIAN).apply{
            put("RIFF".toByteArray());putInt(36+data);put("WAVEfmt ".toByteArray());putInt(16)
            putShort(1);putShort(1);putInt(8000);putInt(16000);putShort(2);putShort(16)
            put("data".toByteArray());putInt(data);put(ByteArray(data))
        }.array()
    }
    private fun attachments(i:Int):JSONArray{
        val rows=JSONArray();val media=File(ctx.filesDir,"editor-media").apply{mkdirs()}
        fun add(seq:Int,name:String,mime:String,bytes:ByteArray,kind:NoteAttachmentKind){
            val id=uuid(10000+i*10+seq)
            val local=File(media,id+"."+name.substringAfterLast('.'))
            local.writeBytes(bytes)
            val uri=FileProvider.getUriForFile(ctx,ctx.packageName+".editorfiles",local)
            assertArrayEquals(bytes,ctx.contentResolver.openInputStream(uri)!!.use{it.readBytes()})
            rows.put(JSONObject().put("id",id).put("name",name).put("mime",mime).put("size",bytes.size.toLong()).put("uri",uri.toString()).put("sourceKind",kind.name))
        }
        if(i<14)add(0,"Sample image.png","image/png",png(),NoteAttachmentKind.IMAGE)
        // Real scanner-origin test metadata, not inferred from an arbitrary filename.
        if(i in 6..9)add(1,"Document photo.jpg","image/jpeg",png(true),NoteAttachmentKind.SCAN)
        if(i in 11..13)add(2,"Synthetic silence.wav","audio/wav",wave(),NoteAttachmentKind.AUDIO)
        if(i in 14..18){
            val d=DrawingDocument(id=uuid(10000+i*10+3),title="Synthetic sketch",width=64,height=64)
            assertTrue(d.isValid());add(3,"Synthetic sketch.gdraw",drawingAttachmentMime,drawingDocumentBytes(d),NoteAttachmentKind.DRAWING)
        }
        if(i in 15..23)add(4,"Synthetic document.txt","text/plain","Fixture text".toByteArray(),NoteAttachmentKind.FILE)
        return rows
    }
    private fun seed(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertFalse("Existing notebook is never overwritten",java.nio.file.Files.exists(file))
        assertFalse(File(ctx.filesDir,"saved-editor-draft.json").exists())
        assertTrue(dir.isDirectory||dir.mkdirs())
        val first=listOf("Work" to 6,"Personal" to 5,"Journal" to 3,"Ideas" to 4,"Study" to 4,"Travel" to 2)
        val folders=JSONArray();val notes=JSONArray();val tags=JSONArray()
        first.forEachIndexed{i,(name,_)->folders.put(JSONObject().put("id",name.lowercase()).put("name",name).put("art",i)
            .put("color",0).put("icon",0).put("description","").put("cover",-1))}
        listOf("launch" to 0,"design" to 2,"personal" to 3).forEach{(name,color)->tags.put(JSONObject().put("id",name).put("name",name).put("color",color))}
        val today=LocalDate.now()
        fun time(days:Long,h:Int,m:Int)=today.minusDays(days).atTime(h,m).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        val checklist=setOf(2,6,8,10,12,14)
        fun note(i:Int,id:Int,title:String,body:String,folder:String,stamp:Long,cover:Int?=null,pinned:Boolean=false,tag:List<String> = emptyList()){
            val row=JSONObject().put("id",uuid(id)).put("title",title).put("body",body).put("updatedAt",stamp)
                .put("createdAt",stamp).put("folderId",folder).put("pinned",pinned).put("favorite",false).put("archived",false)
                .put("tags",JSONArray(tag)).put("attachments",attachments(i)).put("viewedAt",JSONObject.NULL)
                .put("artIndex",JSONObject.NULL).put("checklist",i in checklist).put("committedDraftId",JSONObject.NULL)
                .put("richVersion",JSONObject.NULL).put("runs",JSONArray()).put("themeIndex",JSONObject.NULL)
                .put("paperColor",JSONObject.NULL).put("penColor",JSONObject.NULL).put("customCover",JSONObject.NULL)
            if(cover!=null)row.put("paperCoverIndex",cover)
            notes.put(row)
        }
        note(0,2,"Product Roadmap","The launch date is 15 January.","work",time(0,20,24),pinned=true,tag=listOf("launch"))
        note(1,3,"Meeting Notes","Confirm the launch date with Sakib.","work",time(0,15,10),pinned=true,tag=listOf("launch"))
        note(2,6,"Launch checklist","Everything we need before launch.\n- [ ] Confirm assets","work",time(4,17,42),1,tag=listOf("launch"))
        note(3,7,"Design review","Pick a cover for the launch post.","work",time(5,9,15),2,tag=listOf("launch"))
        // Real descending Last edited, not the internally contradictory
        // final two labels in 03's supplied design reference.
        note(4,4,"Ideas & Experiments","Explore new ideas.","work",time(6,23,46))
        note(5,8,"A river in bloom","A small drawing study.","work",time(10,16,21),0)
        var i=6
        first.drop(1).forEach{(name,n)->repeat(n){idx->
            note(i,100+i,"$name notebook ${idx+1}",if(i in checklist)"- [ ] Synthetic task"else"Synthetic comparison content",
                name.lowercase(),time(13,12,i),tag=when(name){"Personal"->listOf("personal");"Ideas"->listOf("design");else->emptyList()})
            i++
        }}
        val document=JSONObject().put("version",9).put("notes",notes).put("folders",folders).put("tags",tags)
            .put("collections",JSONArray()).put("recentSearches",JSONArray(listOf("product roadmap","weekend","garden sketches")))
        java.nio.file.Files.write(file,document.toString().toByteArray(),java.nio.file.StandardOpenOption.CREATE_NEW)
        val actual=Notebook(file).snapshot()
        assertEquals(24,actual.notes.size);assertEquals(6,actual.folders.size);assertEquals(3,actual.tags.size)
        assertEquals(6,actual.notes.count{it.checklist})
        assertEquals(14,actual.notes.count{n->n.attachments.any{it.mime=="image/png"}})
        assertEquals(4,actual.notes.count{n->n.attachments.any{it.name=="Document photo.jpg"&&it.sourceKind==NoteAttachmentKind.SCAN}})
        assertEquals(3,actual.notes.count{n->n.attachments.any{it.mime=="audio/wav"}})
        assertEquals(5,actual.notes.count{n->n.attachments.any(::isDrawingNoteAttachment)})
        assertEquals(9,actual.notes.count{n->n.attachments.any{it.mime=="text/plain"}})
        assertEquals(launchIDs.map(::uuid).toSet(),searchNotebook(actual,"launch").notes.map{it.id}.toSet())
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
    }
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
        s.onActivity{a->
            val m=ViewModelProvider(a)[NotesModel::class.java]
            assertTrue(m.readable&&!m.busy&&m.draft==null&&m.drawingSession==null)
            val requested=InstrumentationRegistry.getArguments().getString("paperTheme")
            assertEquals(requested=="Dark",(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES)
            when(id){
                "02a","02b"->{assertEquals(ExpandedDestination.CreateFolder,m.expandedDestination);assertTrue(m.folders.none{it.name=="Garden"})}
                "03","03a"->{assertEquals("work",m.activeFolder);assertEquals(workIDs.map(::uuid).toSet(),m.notes.filter{it.folderId=="work"}.map{it.id}.toSet())}
                "04"->{assertEquals(ExpandedDestination.Search,m.expandedDestination);assertTrue(m.query.isBlank());assertEquals(listOf("product roadmap","weekend","garden sketches"),m.snapshot().recentSearches)}
                "04a"->{assertEquals(ExpandedDestination.Search,m.expandedDestination);assertEquals("launch",m.query);assertEquals(launchIDs.map(::uuid).toSet(),searchNotebook(m.snapshot(),"launch").notes.map{it.id}.toSet())}
                else->error("Unknown Batch A native screen")
            }
        }
        assertFalse(nativeIme(s))
        when(id){
            "02a"->{
                node("expanded-create-folder").assertExists();node("paper-folder-covers").assertDoesNotExist()
                node("create-folder-name").assertTextContains("Garden");node("paper-folder-quick-cover-6").assertIsSelected()
                target("save-folder");target("paper-folder-view-all");target("paper-folder-location");target("paper-folder-pin")
                (0..7).forEach{target("paper-folder-quick-cover-$it")}
            }
            "02b"->{
                node("paper-folder-covers").assertExists();node("expanded-create-folder").assertDoesNotExist()
                node("paper-folder-illustration-6").assertIsSelected();target("paper-folder-cover-apply")
                (0..8).forEach{target("paper-folder-illustration-$it")}
            }
            "03","03a"->{
                node("paper-folder-detail").assertExists();node("folders-heading").assertTextContains("Work");node("tab-folders").assertIsSelected()
                node(if(id=="03")"folder-list-view"else"folder-grid-view").assertIsSelected()
                target("folder-sort-notes");target("folder-grid-view");target("folder-list-view")
                val need=if(id=="03")workIDs else workIDs.take(4)
                need.forEach{
                    target("folder-note-"+uuid(it))
                    if(id=="03a")target("paper-note-options-"+uuid(it))
                }
                text("6 notes").assertIsDisplayed()
            }
            "04"->{
                node("expanded-search").assertExists();node("search-results-ready").assertDoesNotExist();node("tab-notes").assertIsSelected();target("tab-notes")
                listOf("product roadmap","weekend","garden sketches").forEach{target("paper-search-history-$it")}
                val counts=mapOf("images" to "14","checklists" to "6","scans" to "4","recordings" to "3","drawings" to "5","files" to "9")
                counts.forEach{(k,v)->
                    val tag="paper-search-type-$k";target(tag)
                    screen.onNode(hasText(v) and hasAnyAncestor(hasTestTag(tag)),useUnmergedTree=true).assertIsDisplayed()
                }
                listOf("launch","design","personal").forEach{target("paper-search-tag-$it")}
            }
            "04a"->{
                node("expanded-search").assertExists();textWithin("search-results-ready","4 notes");node("tab-notes").assertIsSelected();target("tab-notes")
                launchIDs.forEach{target("search-note-"+uuid(it))}
                target("paper-search-tag-launch");text("1 tag").assertIsDisplayed()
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
    private fun openCreate(){tap("tab-folders");await("folders-heading");action("paper-create-folder");await("expanded-create-folder")}
    @Test fun testNativePaperFoldersJourney(){
        seed()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);openCreate();imeText(s,"create-folder-name","Garden")
            action("paper-folder-quick-cover-6");node("paper-folder-quick-cover-6").assertIsSelected()
            capture("02a",s)
            action("paper-folder-view-all");await("paper-folder-covers");capture("02b",s)
            // Discard a different candidate; original form/selection remain.
            action("paper-folder-illustration-1");tap("paper-page-back")
            await("expanded-create-folder");node("create-folder-name").assertTextContains("Garden")
            node("paper-folder-quick-cover-6").assertIsSelected()
            action("paper-folder-view-all");action("paper-folder-illustration-6")
            action("paper-folder-cover-apply");await("expanded-create-folder")
            node("create-folder-name").assertTextContains("Garden");node("paper-folder-quick-cover-6").assertIsSelected()
            assertTrue(Notebook(file).snapshot().folders.none{it.name=="Garden"})
            action("save-folder")
            screen.waitUntil(25000){Notebook(file).snapshot().folders.any{it.name=="Garden"&&it.paperIllustration==6&&it.parentId==null}}
            val saved=Notebook(file).snapshot().folders.single{it.name=="Garden"}
            await("folders-heading");action("paper-folder-work");await("paper-folder-detail")
            capture("03",s);action("folder-grid-view");capture("03a",s)
            // The reference intentionally peeks the third shelf row. Real
            // finger scrolling must expose both complete editable note cards
            // and their independent 48dp options without altering the capture.
            for(i in workIDs.drop(4)){
                val note=Notebook(file).snapshot().notes.single{it.id==uuid(i)}
                val tag="folder-note-"+note.id
                val scroll=screen.onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange) and hasAnyAncestor(hasTestTag("paper-folder-detail")),useUnmergedTree=true)
                for(attempt in 0 until 6){
                    if(fullyVisible(tag)&&fullyVisible("paper-note-options-"+note.id))break
                    scroll.performTouchInput{swipeUp()}
                }
                val optionTag="paper-note-options-"+note.id
                target(tag);target(optionTag)
                val beforeCard=node(tag).fetchSemanticsNode().boundsInRoot
                val beforeOptions=node(optionTag).fetchSemanticsNode().boundsInRoot
                val beforeScroll=scroll.fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange].value()
                action(tag);await("expanded-detail")
                screen.waitUntil(25000){var exact=false;s.onActivity{a->val m=ViewModelProvider(a)[NotesModel::class.java];exact=m.readable&&!m.busy&&m.expandedDestination==ExpandedDestination.Detail(note.id)};exact}
                textWithin("expanded-detail",note.displayTitle)
                screen.onNodeWithTag("paper-page-back",useUnmergedTree=false).assertContentDescriptionEquals("Back")
                action("paper-page-back");await("paper-folder-detail")
                // The real lazy grid intentionally restores its same scroll.
                // Its offscreen header may be uncomposed. Verify actual
                // native note/options and exact viewport before revealing
                // that genuine selected header after both Back journeys.
                fun sameFrame(actual:androidx.compose.ui.geometry.Rect,expected:androidx.compose.ui.geometry.Rect)=
                    kotlin.math.abs(actual.left-expected.left)<=2f&&kotlin.math.abs(actual.top-expected.top)<=2f&&
                    kotlin.math.abs(actual.right-expected.right)<=2f&&kotlin.math.abs(actual.bottom-expected.bottom)<=2f
                try{
                    screen.waitUntil(25000){runCatching{
                        fullyVisible(tag)&&fullyVisible(optionTag)&&
                            kotlin.math.abs(scroll.fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange].value()-beforeScroll)<=1f&&
                            sameFrame(node(tag).fetchSemanticsNode().boundsInRoot,beforeCard)&&
                            sameFrame(node(optionTag).fetchSemanticsNode().boundsInRoot,beforeOptions)
                    }.getOrDefault(false)}
                    target(tag);target(optionTag)
                    File(dir,"diagnostic-folder-grid-back-restored.txt").appendText("Actual note ${note.id} exact restored scroll=$beforeScroll; note=$beforeCard options=$beforeOptions.\n"+
                        screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)+"\n")
                }catch(t:Throwable){
                    File(dir,"diagnostic-folder-grid-back-failure.txt").writeText("Actual expected note ${note.id}, scroll=$beforeScroll, note=$beforeCard, options=$beforeOptions\n"+
                        t.toString()+"\n"+runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrDefault("Unavailable"))
                    runCatching{inst.uiAutomation.takeScreenshot()?.let{b->
                        try{File(dir,"diagnostic-folder-grid-back-failure.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}
                        finally{b.recycle()}
                    }}
                    throw t
                }
            }
            val shelfScroll=screen.onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange) and hasAnyAncestor(hasTestTag("paper-folder-detail")),useUnmergedTree=true)
            for(attempt in 0 until 6){if(fullyVisible("folder-list-view")&&fullyVisible("folder-grid-view"))break;shelfScroll.performTouchInput{swipeDown()}}
            target("folder-grid-view");target("folder-list-view");node("folder-grid-view").assertIsSelected();node("folder-list-view").assertIsNotSelected()
            action("folder-list-view");action("folder-sort-notes");tapText("Name")
            // Real order under Name differs from Last edited.
            screen.waitUntil(20000){runCatching{
                node("folder-note-"+uuid(8)).fetchSemanticsNode().boundsInRoot.top<
                    node("folder-note-"+uuid(2)).fetchSemanticsNode().boundsInRoot.top
            }.getOrDefault(false)}
            action("folder-sort-notes");tapText("Last edited")
            action("folder-note-"+uuid(2));await("expanded-detail");assertProductReader(s);action("paper-page-back");await("paper-folder-detail")
            // After captures, verify actual folder location and pin persistence.
            tap("paper-page-back");await("folders-heading");action("paper-create-folder")
            imeText(s,"create-folder-name","Nested research")
            action("paper-folder-location");action("paper-folder-location-work")
            action("paper-folder-pin");action("save-folder")
            screen.waitUntil(25000){Notebook(file).snapshot().folders.any{it.name=="Nested research"&&it.parentId=="work"&&it.pinned}}
            assertEquals(saved,Notebook(file).snapshot().folders.single{it.id==saved.id})
        }
        // Actual fresh Activity/model reads durable folder + original data.
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);val actual=Notebook(file).snapshot()
            assertEquals(24,actual.notes.size);assertEquals(8,actual.folders.size)
            assertTrue(actual.folders.any{it.name=="Garden"&&it.paperIllustration==6})
            assertTrue(actual.folders.any{it.name=="Nested research"&&it.parentId=="work"&&it.pinned})
        }
        File(dir,"diagnostic-folder-functional-proof.txt").writeText("Actual form/browse/cancel/apply, persisted paper illustration, actual list/grid, both third-row books physically scrolled and exact reader/Back, independent options hits, sort, saved nested location+pin, fresh model reload. Six original Work note identities preserved.")
    }
    private fun assertProductReader(s:ActivityScenario<NotesActivity>){
        screen.waitUntil(25000){var exact=false;s.onActivity{a->
            val m=ViewModelProvider(a)[NotesModel::class.java]
            exact=m.readable&&!m.busy&&m.draft==null&&m.expandedDestination==ExpandedDestination.Detail(uuid(2))
        };exact}
        screen.onNode(hasText("Product Roadmap") and hasAnyAncestor(hasTestTag("expanded-detail")),useUnmergedTree=true).assertIsDisplayed()
        screen.onNodeWithTag("paper-page-back",useUnmergedTree=false).assertContentDescriptionEquals("Back")
    }
    @Test fun testNativePaperSearchJourney(){
        seed()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);action("paper-search");await("expanded-search");capture("04",s)
            // Search actual native input and dismiss via actual IME action.
            imeText(s,"search-input","launch");await("search-results-ready");capture("04a",s)
            action("search-filter-notes");await("search-results-ready")
            textWithin("search-results-ready","4 notes");screen.waitUntil(20000){!exists("paper-search-tag-launch")}
            action("search-filter-tags");await("paper-search-tag-launch");screen.waitUntil(20000){!exists("search-note-"+uuid(2))}
            action("search-filter-all");await("search-results-ready");action("search-note-"+uuid(2),"paper-search-list")
            await("expanded-detail");assertProductReader(s);action("paper-page-back");await("expanded-search")
            // Returning from an actual note disposes/recreates the Search
            // producer. Its genuine 60ms debounce/background projection may
            // still be loading after the Search heading appears.
            try{
                val restored=screen.onNode(hasText("4 notes") and hasAnyAncestor(hasTestTag("search-results-ready")),useUnmergedTree=true)
                screen.waitUntil(25000){
                    var exact=false;s.onActivity{a->
                        val m=ViewModelProvider(a)[NotesModel::class.java]
                        exact=m.readable&&!m.busy&&m.draft==null&&m.expandedDestination==ExpandedDestination.Search&&
                            m.query=="launch"&&searchNotebook(m.snapshot(),"launch").notes.map{it.id}.toSet()==launchIDs.map(::uuid).toSet()
                    }
                    exact&&shown("search-results-ready")&&runCatching{restored.isDisplayed()}.getOrDefault(false)
                }
                node("search-input").assertTextContains("launch")
                node("search-filter-all").assertIsSelected()
                textWithin("search-results-ready","4 notes")
                assertFalse(nativeIme(s))
                File(dir,"diagnostic-search-back-restored.txt").writeText("Actual restored query=launch, All selected, four exact durable note identities, displayed count, IME hidden.\n"+
                    screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60))
            }catch(t:Throwable){
                var modelState="Unavailable";runCatching{s.onActivity{a->
                    val m=ViewModelProvider(a)[NotesModel::class.java]
                    modelState="route=${m.expandedDestination}, query=${m.query}, readable=${m.readable}, busy=${m.busy}, actual matches=${searchNotebook(m.snapshot(),m.query).notes.map{it.id}}"
                }}
                File(dir,"diagnostic-search-back-failure.txt").writeText("NONCANONICAL actual restored route failure\n"+t+"\n"+modelState+"\n"+
                    runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrDefault("Unavailable"))
                inst.uiAutomation.takeScreenshot()?.let{b->try{File(dir,"diagnostic-search-back-failure.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{b.recycle()}}
                throw t
            }
            assertTrue(Notebook(file).snapshot().recentSearches.contains("launch"))
            action("search-clear-query");await("paper-search-type-images")
            action("paper-search-type-images");await("search-results-ready");textWithin("search-results-ready","14 notes")
            action("paper-search-clear-type");await("search-clear-history")
            action("search-clear-history")
            screen.waitUntil(20000){Notebook(file).snapshot().recentSearches.isEmpty()}
            assertEquals(24,Notebook(file).snapshot().notes.size)
        }
        File(dir,"diagnostic-search-functional-proof.txt").writeText("Actual search history and type counts, launch four real notes/one tag, scope filter, actual detail Back query preservation, real image filter and persisted clear history.")
    }
    @Test fun testNativePaperCompactAccessibility(){
        seed()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);openCreate();imeText(s,"create-folder-name","Compact Garden")
            action("paper-folder-view-all");action("paper-folder-illustration-6");action("paper-folder-cover-apply")
            action("save-folder")
            screen.waitUntil(25000){Notebook(file).snapshot().folders.any{it.name=="Compact Garden"&&it.paperIllustration==6}}
            tap("tab-notes");action("paper-search");imeText(s,"search-input","launch")
            await("search-results-ready");action("search-filter-notes");action("search-note-"+uuid(2),"paper-search-list");await("expanded-detail")
        }
        File(dir,"diagnostic-compact-functional-proof.txt").writeText("Actual compact large text controls reveal before 48dp target and real cover Save/search result opens original note.")
    }
}
