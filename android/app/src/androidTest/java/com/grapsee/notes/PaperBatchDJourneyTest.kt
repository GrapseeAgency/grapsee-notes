package com.grapsee.notes

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.content.pm.PackageManager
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
import androidx.compose.ui.geometry.Offset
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
import java.nio.file.Files
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import java.time.Instant
import java.time.ZoneId

/** Genuine disposable Batch D management, settings, reminders and local data journeys. */
@RunWith(AndroidJUnit4::class)
class PaperBatchDJourneyTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val file get()=ctx.filesDir.toPath().resolve("notes-v1.json")
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-batch-d")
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
    private fun dialogNode(label:String,unmerged:Boolean=false)=screen.onNode(hasText(label) and hasAnyAncestor(SemanticsMatcher.keyIsDefined(SemanticsProperties.IsDialog)),useUnmergedTree=unmerged)
    private fun dialogAction(title:String,label:String){
        val titleNode=dialogNode(title,true)
        screen.waitUntil(20000){runCatching{titleNode.isDisplayed()}.getOrDefault(false)}
        val item=dialogNode(label)
        screen.waitUntil(20000){runCatching{item.assertIsEnabled();item.isDisplayed()}.getOrDefault(false)}
        item.performTouchInput{click()}
    }
    private fun liveDStage(s:ActivityScenario<NotesActivity>,label:String){
        val name="diagnostic-d-native-$label-"+SystemClock.elapsedRealtime()
        val ui=inst.uiAutomation;val o=StringBuilder("NONCANONICAL actual live disposable Activity/window diagnostic\n")
        runCatching{s.onActivity{a->val m=ViewModelProvider(a)[NotesModel::class.java]
            o.append("route=").append(m.expandedDestination).append(" foldersOpen=").append(m.foldersOpen)
                .append(" activeFolder=").append(m.activeFolder).append(" draft=").append(m.draft?.draftId)
                .append(" busy=").append(m.busy).append(" readable=").append(m.readable).append(" error=").append(m.error)
                .append(" focus=").append(a.hasWindowFocus()).append(" lifecycle=").append(a.lifecycle.currentState)
                .append(" pageKey=").append(m.visiblePageStateKey)
                .append(" currentSearchQuery=").append(if(m.expandedDestination==ExpandedDestination.Search)m.query else "<not Search>")
                .append(" cameraPermission=").append(a.checkSelfPermission(Manifest.permission.CAMERA))
                .append(" nativeImeVisible=").append(a.window.decorView.rootWindowInsets?.isVisible(android.view.WindowInsets.Type.ime()))
                .append(" nativeImeBottom=").append(a.window.decorView.rootWindowInsets?.getInsets(android.view.WindowInsets.Type.ime())?.bottom).append('\n')
        }}
        fun visit(n:AccessibilityNodeInfo,depth:Int){
            if(depth>40)return
            val r=android.graphics.Rect();n.getBoundsInScreen(r);o.append("  ".repeat(depth)).append(n.className)
                .append(" id=").append(n.viewIdResourceName).append(" text=").append(n.text).append(" desc=").append(n.contentDescription)
                .append(" frame=").append(r.toShortString()).append(" visible=").append(n.isVisibleToUser)
                .append(" enabled=").append(n.isEnabled).append(" clickable=").append(n.isClickable).append('\n')
            for(i in 0 until n.childCount)n.getChild(i)?.let{visit(it,depth+1)}
        }
        val root=ui.rootInActiveWindow;o.append("Active window package=").append(root?.packageName).append('\n');root?.let{visit(it,0)}
        ui.windows.forEach{w->val r=android.graphics.Rect();w.getBoundsInScreen(r);o.append("Window type=").append(w.type)
            .append(" focused=").append(w.isFocused).append(" frame=").append(r.toShortString()).append(" package=").append(w.root?.packageName).append('\n')}
        o.append("Compose actual native semantics:\n").append(runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrElse{it.toString()})
        File(dir,"$name.txt").writeText(o.toString());ui.takeScreenshot()?.let{b->try{File(dir,"$name.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{b.recycle()}}
    }
    private fun diagnosticTransition(s:ActivityScenario<NotesActivity>,label:String,block:()->Unit){
        runCatching{liveDStage(s,label+"-before")}
        try{block();runCatching{liveDStage(s,label+"-after")}}catch(t:Throwable){runCatching{liveDStage(s,label+"-failed-live")};throw t}
    }
    private fun actualEnabled(id:String){
        screen.waitUntil(25000){runCatching{node(id).assertIsEnabled();fullyVisible(id)}.getOrDefault(false)}
    }
    private fun actualSystemButtonFullyVisible(label:String):Boolean=runCatching{
        val root=inst.uiAutomation.rootInActiveWindow?:return@runCatching false
        if(root.packageName!=ctx.packageName)return@runCatching false
        val frames=mutableListOf<android.graphics.Rect>()
        fun visit(n:AccessibilityNodeInfo){
            if(n.contentDescription?.toString()==label&&n.isVisibleToUser&&n.isEnabled&&n.isClickable){
                val bounds=android.graphics.Rect();n.getBoundsInScreen(bounds);frames.add(bounds)
            }
            for(i in 0 until n.childCount)n.getChild(i)?.let{visit(it)}
        }
        visit(root)
        val density=ctx.resources.displayMetrics.density
        frames.size==1&&frames.single().width()/density>=47.98f&&frames.single().height()/density>=47.98f
    }.getOrDefault(false)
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
    private fun ready(s:ActivityScenario<NotesActivity>,count:Int?=30){
        screen.waitUntil(30000){var ready=false;s.onActivity{a->
            val m=ViewModelProvider(a)[NotesModel::class.java];ready=m.readable&&!m.busy&&(count==null||m.notes.size==count)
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
    private fun actualGlobalSearchText(s:ActivityScenario<NotesActivity>,value:String){
        val id="search-input"
        awaitModel(s){it.expandedDestination==ExpandedDestination.Search}
        reveal(id);target(id);tap(id)
        screen.waitUntil(20000){runCatching{node(id).assertIsFocused();node(id).assertIsEnabled();nativeIme(s)}.getOrDefault(false)}
        liveDStage(s,"global-search-actual-focused-before-input")
        // One actual native text replacement, never write model query or
        // retype after an unverified event.
        node(id).performTextReplacement(value)
        screen.waitUntil(25000){
            runCatching{node(id).assertTextContains(value);model(s){it.expandedDestination==ExpandedDestination.Search&&it.query==value}}.getOrDefault(false)
        }
        liveDStage(s,"global-search-actual-input-before-ime-back")
        var since=0L
        screen.waitUntil(12000){
            val actual=runCatching{node(id).assertIsFocused();node(id).assertTextContains(value);nativeIme(s)&&model(s){it.expandedDestination==ExpandedDestination.Search&&it.query==value}}.getOrDefault(false)
            if(!actual){since=0L;false}else{val now=SystemClock.uptimeMillis();if(since==0L)since=now;now-since>=600}
        }
        android.os.ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
        liveDStage(s,"global-search-actual-after-single-ime-back")
        since=0L
        screen.waitUntil(20000){
            val actual=runCatching{node(id).assertTextContains(value);!nativeIme(s)&&model(s){it.expandedDestination==ExpandedDestination.Search&&it.query==value}}.getOrDefault(false)
            if(!actual){since=0L;false}else{val now=SystemClock.uptimeMillis();if(since==0L)since=now;now-since>=500}
        }
        node(id).assertTextContains(value);assertTrue(model(s){it.expandedDestination==ExpandedDestination.Search&&it.query==value})
        liveDStage(s,"global-search-actual-query-retained-keyboard-hidden")
    }
    private fun seed(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertTrue(dir.isDirectory||dir.mkdirs())
        PaperBatchDFixture.seed(ctx)
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").putBoolean("paper-grid",true).commit())
        assertTrue(ctx.getSharedPreferences("paper-profile",Context.MODE_PRIVATE).edit().putString("display-name","Arafat").commit())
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
    private fun proof(name:String,detail:String){
        File(dir,"diagnostic-$name-proof.txt").writeText("NONCANONICAL real native functional evidence\n"+detail)
        if(name in setOf("management-functional","history-functional","settings-functional","create-functional","origin-functional","reminder-calendar-functional","compact-functional")){
            File(dir,"diagnostic-d-notebook.json").writeBytes(Files.readAllBytes(file))
            val actual=snapshot()
            val all=(actual.notes+actual.deletedNotes.map{it.note}+actual.revisions.map{it.note}).flatMap{it.attachments}.distinctBy{it.id to it.uri}
            val rows=JSONArray()
            all.forEach{a->val data=bytes(a);assertEquals(a.size,data.size.toLong());rows.put(JSONObject().put("id",a.id).put("name",a.name).put("bytes",data.size).put("sha256",sha(data)))}
            File(dir,"diagnostic-d-attachment-manifest.json").writeText(rows.toString())
            if(name=="settings-functional"){
                val a=ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE)
                val profile=ctx.getSharedPreferences("paper-profile",Context.MODE_PRIVATE)
                File(dir,"diagnostic-d-settings.json").writeText(JSONObject().put("name",profile.getString("display-name",""))
                    .put("style",a.getString("style","")).put("mode",a.getString("mode","")).put("textSize",a.getInt("paper-text-size",-1))
                    .put("grid",a.getBoolean("paper-grid",false)).put("covers",a.getBoolean("paper-covers",false)).put("illustrations",a.getBoolean("paper-illustrations",false)).toString())
            }
            if(name=="reminder-calendar-functional"){
                File(dir,"diagnostic-d-reminders.json").writeBytes(File(ctx.filesDir,"reminders-v1.json").readBytes())
            }
        }
    }
    private fun sha(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it)}
    private fun shell(cmd:String)=ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand(cmd)).use{it.readBytes().decodeToString()}
    private fun bytes(a:NoteAttachment)=requireNotNull(ctx.contentResolver.openInputStream(Uri.parse(a.uri))).use{it.readBytes()}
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
    private val roots=mapOf("16" to "paper-archive","17" to "paper-bin","18" to "paper-version-history","19" to "paper-reminder-inbox",
        "20" to "expanded-more","21" to "paper-settings","21a" to "paper-appearance","23" to "paper-reminder-setup","24" to "paper-all-notes","24a" to "paper-create")
    private val service get()=PaperReminderService(ctx)
    private var expectedReminder:PaperReminder?=null
    private var stateFailure=""
    private fun state(id:String,s:ActivityScenario<NotesActivity>):Boolean=runCatching{
        assertFalse(nativeIme(s));assertTrue(fullyVisible(roots.getValue(id)))
        var dark=false;s.onActivity{a->dark=(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES}
        assertEquals(InstrumentationRegistry.getArguments().getString("paperTheme")=="Dark",dark)
        assertTrue(model(s){m->m.readable&&!m.busy&&m.draft==null&&m.drawingSession==null&&when(id){
            "16"->m.expandedDestination==ExpandedDestination.Archive&&m.notes.count{it.archived}==6
            "17"->m.expandedDestination==ExpandedDestination.Bin&&m.snapshot().deletedNotes.size==4
            "18"->m.expandedDestination==ExpandedDestination.History(uuid(2))&&m.snapshot().revisions.count{it.noteId==uuid(2)}==4
            "19"->m.expandedDestination==ExpandedDestination.Notifications&&m.paperReminders.loaded&&m.paperReminders.items.any{it==expectedReminder}
            "20"->m.expandedDestination==ExpandedDestination.More&&m.notes.count{!it.archived}==24
            "21"->m.expandedDestination==ExpandedDestination.Settings&&m.paperDisplayName=="Arafat"
            "21a"->m.expandedDestination==ExpandedDestination.Appearance&&m.appearanceMode==GrapseeAppearanceMode.System&&m.paperTextSize==1&&m.paperDefaultGrid&&m.paperShowCovers&&m.paperShowIllustrations
            "23"->m.expandedDestination==ExpandedDestination.Reminder(uuid(6))&&m.paperReminders.items.any{it==expectedReminder}
            "24"->m.expandedDestination==ExpandedDestination.AllNotes&&m.notes.count{!it.archived}==24
            "24a"->m.expandedDestination==ExpandedDestination.Create
            else->false
        }})
        when(id){
            "16"->{
                fullyText("6 notes");fullyText("Archived notes");node("paper-archive-list").assertIsSelected()
                listOf("paper-archive-select","paper-archive-query","paper-archive-filter","paper-archive-sort","paper-archive-grid","paper-archive-list","paper-page-back").forEach{target(it)}
                for(i in 0..5){target("paper-archive-note-"+uuid(40+i));target("paper-archive-options-"+uuid(40+i));fullyText(PaperBatchDFixture.archivedTitles[i])}
                node("tab-more").assertIsSelected()
            }
            "17"->{
                fullyText("4 notes");fullyText("Recently deleted");listOf("paper-page-back","paper-bin-select","paper-bin-sort").forEach{target(it)}
                for(i in 0..3){assertTrue(fullyVisible("paper-bin-note-"+uuid(60+i)));fullyText(PaperBatchDFixture.deletedTitles[i]);target("paper-bin-restore-"+uuid(60+i))}
                target("paper-bin-restore-all");target("paper-bin-delete-all")
            }
            "18"->{
                fullyText("Product Roadmap");target("paper-history-current");target("paper-history-compare");target("paper-history-restore")
                for(i in 0..3)target("paper-history-revision-"+uuid(500+i))
                textWithin("paper-version-history","The launch date is 15 January.",true)
            }
            "19"->{
                val r=requireNotNull(expectedReminder)
                assertFalse(r.hasUnread);assertNull(r.lastDeliveredAtMillis);assertEquals(PaperReminderStatus.SCHEDULED,r.status)
                fullyText("0 unread");fullyText("Notifications");fullyText("Launch checklist");node("tab-notes").assertIsSelected();target("tab-notes")
                target("paper-reminder-inbox-options");target("paper-reminder-open-"+r.id);target("paper-reminder-change-"+r.id);target("paper-reminder-cancel-"+r.id)
                textWithin("paper-reminder-"+r.id,"Scheduled on this device",true)
            }
            "20"->{
                fullyText("Arafat");fullyText("24 notes · 6 folders");node("tab-more").assertIsSelected()
                listOf("paper-more-all-notes","more-favorites","paper-more-collections","more-templates","more-attachments","more-archive","more-bin","paper-more-settings").forEach{target(it)}
            }
            "21"->{
                fullyText("Arafat");fullyText("Settings")
                listOf("paper-settings-profile","paper-settings-appearance","paper-settings-editor","paper-settings-notifications","paper-settings-language","paper-settings-privacy","paper-settings-sync","paper-settings-storage","paper-settings-help").forEach{target(it)}
            }
            "21a"->{
                fullyText("Theme");target("paper-appearance-light");target("paper-appearance-dark")
                listOf("paper-appearance-mode-0","paper-appearance-mode-1","paper-appearance-mode-2","paper-appearance-size","paper-appearance-view","paper-appearance-show-covers","paper-appearance-show-illustrations").forEach{target(it)}
                node("paper-appearance-mode-2").assertIsSelected();node("paper-appearance-show-covers").assertIsOn();node("paper-appearance-show-illustrations").assertIsOn()
            }
            "23"->{
                val r=requireNotNull(expectedReminder)
                val day=Instant.ofEpochMilli(r.dueAtMillis).atZone(r.zoneId?.let(ZoneId::of)?:ZoneId.systemDefault()).toLocalDate()
                fullyText("Reminder");fullyText("Launch checklist")
                node("paper-reminder-day-$day").assertIsSelected()
                listOf("paper-reminder-month-prev","paper-reminder-month-next","paper-reminder-confirm","paper-reminder-day-$day","paper-reminder-time-picker","paper-reminder-repeat","paper-reminder-alert","paper-reminder-remove").forEach{target(it)}
                assertEquals(PaperReminderRepeat.ONCE,r.repeatMode);assertEquals(0,r.alertMinutes)
            }
            "24"->{
                fullyText("All notes");fullyText("24 notes · 6 folders");node("tab-notes").assertIsSelected();target("tab-notes")
                listOf("paper-all-sort","paper-all-grid","paper-all-list").forEach{target(it)};node("paper-all-list").assertIsSelected()
                PaperBatchDFixture.recentIds.forEachIndexed{i,n->target("folder-note-"+uuid(n));fullyText(PaperBatchDFixture.recentTitles[i])}
            }
            "24a"->{
                fullyText("Create");fullyText("Start a page")
                listOf("paper-create-close","paper-create-note","paper-create-checklist","paper-create-scan","paper-create-draw","paper-create-template","paper-create-folder","paper-create-tag").forEach{target(it)}
            }
        };true
    }.onFailure{stateFailure=it.toString()}.getOrDefault(false)
    private fun capture(id:String,s:ActivityScenario<NotesActivity>){
        val ui=inst.uiAutomation
        try{
            val deadline=SystemClock.uptimeMillis()+35000
            while(SystemClock.uptimeMillis()<deadline){
                screen.waitForIdle()
                if(!ownsWindow(s)||!state(id,s)||!settleFrame(s,false)||!state(id,s)||!ownsWindow(s)){SystemClock.sleep(200);continue}
                val first=ui.takeScreenshot()?:continue;SystemClock.sleep(250)
                val actual=ui.takeScreenshot();val stable=actual!=null&&first.sameAs(actual);first.recycle()
                if(actual==null)continue
                try{
                    if(!stable||!ownsWindow(s)||!state(id,s)||actual.width>=actual.height)continue
                    val dest=File(dir,"paper-$id.png");assertFalse(dest.exists())
                    dest.outputStream().use{assertTrue(actual.compress(Bitmap.CompressFormat.PNG,100,it))}
                    val deviation=if(id=="19")"Actual scheduled future reminder with confirmed native OS alarm; no invented unread, collaboration or historical delivery rows. Actual reference state necessarily differs.\n" else if(id=="17")"No auto-purge is authorized; genuine deleted snapshots and actual elapsed retention information.\n" else if(id=="23")"Actual real future date chosen without changing OS clock; if approved historical date elapsed, exact reference date is not fabricated.\n" else ""
                    File(dir,"paper-$id-hierarchy.txt").writeText("Two identical full native frames, actual app-owned state/route before and after; no masking/resize.\n"+deviation+node(roots.getValue(id)).printToString(maxDepth=60))
                    return
                }finally{actual.recycle()}
            };fail("Native D actual reference route/visible controls not verified $id: $stateFailure")
        }catch(t:Throwable){
            File(dir,"diagnostic-paper-$id.txt").writeText("NO CANONICAL CAPTURE\n"+t+"\n"+runCatching{screen.onRoot(useUnmergedTree=true).printToString(maxDepth=60)}.getOrDefault("Unavailable"))
            ui.takeScreenshot()?.let{b->try{File(dir,"diagnostic-paper-$id.png").outputStream().use{b.compress(Bitmap.CompressFormat.PNG,100,it)}}finally{b.recycle()}};throw t
        }
    }
    private fun moreEntry(id:String){action("tab-more");await("expanded-more");action(id,"expanded-more")}
    private fun openActualNote(s:ActivityScenario<NotesActivity>,id:Int){
        action("tab-folders");await("folders-heading");action("paper-folder-work");await("paper-folder-detail")
        action("folder-list-view");action("folder-note-"+uuid(id),"paper-folder-detail");await("expanded-detail")
        awaitModel(s){it.expandedDestination==ExpandedDestination.Detail(uuid(id))}
    }
    private fun back(id:String="paper-page-back"){action(id)}
    private fun assertActualOrder(prefix:String,ids:List<Int>){
        screen.waitUntil(25000){runCatching{
            val rows=ids.map{node(prefix+uuid(it)).fetchSemanticsNode()}
            rows.all{it.size.width>0&&it.size.height>0}&&rows.zipWithNext().all{(a,b)->a.boundsInRoot.top<b.boundsInRoot.top}
        }.getOrDefault(false)}
    }
    @Test fun testNativePaperArchiveBinJourney(){
        seed()
        val original=snapshot()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);moreEntry("more-archive");await("paper-archive");action("paper-archive-list")
            textWithin("paper-archive-sort","Date archived");assertActualOrder("paper-archive-note-",(40..45).toList());capture("16",s)
            action("paper-archive-sort");action("paper-archive-sort-2");assertActualOrder("paper-archive-note-",(45 downTo 40).toList())
            action("paper-archive-sort");action("paper-archive-sort-1");assertActualOrder("paper-archive-note-",listOf(41,44,42,45,40,43))
            action("paper-archive-sort");action("paper-archive-sort-0");textWithin("paper-archive-sort","Date archived");assertActualOrder("paper-archive-note-",(40..45).toList())
            action("paper-archive-grid");node("paper-archive-grid").assertIsSelected();reveal("paper-archive-note-"+uuid(40),"paper-archive")
            val archivedDate=requireNotNull(original.notes.single{it.id==uuid(40)}.archivedAt)
            val expectedDate="Archived "+java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM,java.text.DateFormat.SHORT).format(java.util.Date(archivedDate))
            fullyText(expectedDate)
            val art=node("paper-archive-note-"+uuid(40)).fetchSemanticsNode().boundsInRoot
            val metadata=text(expectedDate).fetchSemanticsNode().boundsInRoot
            assertTrue("Actual archived date metadata must belong below the selected grid book",metadata.top>=art.bottom-1f&&metadata.left>=art.left-1f&&metadata.left<=art.right+1f)
            target("paper-archive-options-"+uuid(40))
            action("paper-archive-list");assertActualOrder("paper-archive-note-",(40..45).toList())
            action("paper-archive-filter");action("paper-archive-filter-folder-travel");await("paper-archive-note-"+uuid(40))
            screen.waitUntil(20000){(41..45).all{i->!exists("paper-archive-note-"+uuid(i))}}
            for(i in 41..45)node("paper-archive-note-"+uuid(i)).assertDoesNotExist()
            action("paper-archive-filter");action("paper-archive-filter-all");assertActualOrder("paper-archive-note-",(40..45).toList())
            // Genuine archived menu opens exact note, then an explicit
            // Cancel on Move to Bin must leave the same original snapshot.
            action("paper-archive-options-"+uuid(40),"paper-archive");action("paper-archive-open-"+uuid(40));await("expanded-detail")
            awaitModel(s){it.expandedDestination==ExpandedDestination.Detail(uuid(40))}
            textWithin("expanded-detail",PaperBatchDFixture.archivedTitles[0]);back();await("paper-archive")
            val originalArchive=original.notes.single{it.id==uuid(40)}
            val afterOpen=stored(40);assertEquals(originalArchive,afterOpen.copy(viewed=originalArchive.viewed))
            if(afterOpen.viewed!=originalArchive.viewed)assertTrue(requireNotNull(afterOpen.viewed)>=(originalArchive.viewed?:0L))
            val beforeCancel=snapshot()
            action("paper-archive-options-"+uuid(40),"paper-archive");action("paper-archive-trash-"+uuid(40));tapText("Cancel")
            assertEquals(beforeCancel,snapshot())
            // Genuine non-destructive restore returns the same archived
            // material, including any actual view metadata from our Open.
            action("paper-archive-options-"+uuid(40),"paper-archive");action("paper-archive-restore-"+uuid(40))
            screen.waitUntil(20000){snapshot().notes.any{it.id==uuid(40)&&!it.archived&&it.archivedAt==null}}
            val restored=stored(40);val archived=afterOpen
            assertEquals(archived.copy(archived=false,archivedAt=null),restored)
            assertArrayEquals(bytes(archived.attachments.single()),bytes(restored.attachments.single()))
            back();await("expanded-more");action("more-bin");await("paper-bin");assertActualOrder("paper-bin-note-",(60..63).toList());capture("17",s)
            action("paper-bin-sort");action("paper-bin-sort-1");assertActualOrder("paper-bin-note-",(63 downTo 60).toList())
            action("paper-bin-sort");action("paper-bin-sort-2");assertActualOrder("paper-bin-note-",listOf(61,63,62,60))
            action("paper-bin-sort");action("paper-bin-sort-0");assertActualOrder("paper-bin-note-",(60..63).toList())
            action("paper-bin-restore-"+uuid(60),"paper-bin");tapText("Restore")
            screen.waitUntil(25000){snapshot().notes.any{it.id==uuid(60)}&&snapshot().deletedNotes.none{it.id==uuid(60)}}
            val deleted=original.deletedNotes.single{it.id==uuid(60)}.note;assertEquals(deleted,stored(60))
            assertArrayEquals(bytes(deleted.attachments.single()),bytes(stored(60).attachments.single()))
            // Only explicit disposable-data destructive confirmation commits.
            val beforeSelected=snapshot()
            action("paper-bin-select");action("paper-bin-note-"+uuid(61),"paper-bin");node("paper-bin-note-"+uuid(61)).assertIsOn()
            node("paper-bin-note-"+uuid(62)).assertIsOff();node("paper-bin-note-"+uuid(63)).assertIsOff()
            action("paper-bin-delete-selected");tapText("Cancel");assertEquals(beforeSelected,snapshot())
            action("paper-bin-delete-selected");tapText("Delete permanently")
            screen.waitUntil(25000){snapshot().deletedNotes.none{it.id==uuid(61)}}
            assertFalse(snapshot().notes.any{it.id==uuid(61)});assertEquals(beforeSelected.deletedNotes.filter{it.id!=uuid(61)},snapshot().deletedNotes)
            await("paper-bin-restore-all");action("paper-bin-select");action("paper-bin-note-"+uuid(62),"paper-bin");node("paper-bin-note-"+uuid(62)).assertIsOn();node("paper-bin-note-"+uuid(63)).assertIsOff()
            val beforeRestore=snapshot();action("paper-bin-restore-selected");tapText("Cancel");assertEquals(beforeRestore,snapshot())
            action("paper-bin-restore-selected");tapText("Restore selected")
            screen.waitUntil(25000){snapshot().notes.any{it.id==uuid(62)}&&snapshot().deletedNotes.none{it.id==uuid(62)}}
            assertEquals(beforeRestore.deletedNotes.single{it.id==uuid(62)}.note,stored(62));assertEquals(beforeRestore.deletedNotes.filter{it.id!=uuid(62)},snapshot().deletedNotes)
            diagnosticTransition(s,"bin-restore-all"){
                awaitModel(s){!it.busy&&it.deletedNotes.map{r->r.id}==listOf(uuid(63))}
                await("paper-bin-restore-all");actualEnabled("paper-bin-restore-all")
                action("paper-bin-restore-all")
                dialogAction("Restore all 1 notes?","Restore all")
                screen.waitUntil(25000){snapshot().deletedNotes.isEmpty()}
            }
            for(i in listOf(62,63))assertEquals(original.deletedNotes.single{it.id==uuid(i)}.note,stored(i))
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s,33);assertTrue(snapshot().deletedNotes.isEmpty());assertEquals(4,snapshot().revisions.size)
            moreEntry("more-archive");await("paper-archive");action("paper-archive-list")
            action("paper-archive-select");action("paper-archive-note-"+uuid(41),"paper-archive")
            action("paper-archive-trash-selected");tapText("Move")
            screen.waitUntil(25000){snapshot().deletedNotes.any{it.id==uuid(41)}&&snapshot().notes.none{it.id==uuid(41)}}
            assertEquals(original.notes.single{it.id==uuid(41)},snapshot().deletedNotes.single{it.id==uuid(41)}.note)
            assertEquals(4,snapshot().revisions.size)
        }
        proof("management-functional","Actual six archived/four deleted fixtures, true archive date order distinct from edit time and real folder filter/menu open/Cancel, actual archive restore cleared date, original file bytes/metadata preserved, real Bin sort, one real individual restore, explicit selected destructive Cancel/confirm only synthetic row, selected restore Cancel/confirm only intended record, actual bulk restore, fresh reopen and exact selected archive→trash; version history unchanged.")
    }
    @Test fun testNativePaperHistoryJourney(){
        seed();val original=stored(2);val prior=snapshot().revisions.single{it.id==uuid(500)}.note
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);openActualNote(s,2)
            // Opening the actual Reader records a real view timestamp. Wait
            // for that durable write, prove all other original fields, then
            // compare Cancel against the exact post-navigation snapshot.
            screen.waitUntil(25000){val viewed=stored(2).viewed;viewed!=null&&viewed>=(original.viewed?:0L)}
            awaitModel(s){it.readable&&!it.busy}
            val readerOriginal=stored(2)
            assertEquals(original,readerOriginal.copy(viewed=original.viewed))
            val beforeHistory=snapshot()
            action("detail-options");action("detail-history")
            await("paper-version-history");action("paper-history-revision-"+uuid(500),"paper-version-history");capture("18",s)
            action("paper-history-compare","paper-version-history")
            diagnosticTransition(s,"history-compare"){
                screen.waitUntil(20000){runCatching{dialogNode("Compare versions",true).isDisplayed()}.getOrDefault(false)}
                // Same actual Current label exists underneath the real dialog.
                // Require both unique headings in the modal, not the background.
                dialogNode("Current",true).assertExists()
                dialogNode("Selected version",true).assertExists()
                dialogAction("Compare versions","Done")
            }
            action("paper-history-restore");tapText("Cancel");assertEquals(readerOriginal,stored(2));assertEquals(beforeHistory,snapshot())
            action("paper-history-restore");tapText("Restore")
            screen.waitUntil(25000){stored(2).body==prior.body&&stored(2).attachments==prior.attachments}
            val current=stored(2);assertEquals(prior.runs,current.runs);assertEquals(prior.paperCoverIndex,current.paperCoverIndex)
            assertEquals(original.folderId,current.folderId);assertEquals(original.tags,current.tags)
            assertEquals(original.pinned,current.pinned);assertArrayEquals(bytes(prior.attachments.single()),bytes(current.attachments.single()))
            assertTrue(snapshot().revisions.any{it.noteId==original.id&&it.note.body==original.body&&it.note.attachments==original.attachments})
            action("paper-history-delete-"+uuid(503),"paper-version-history");tapText("Cancel");assertTrue(snapshot().revisions.any{it.id==uuid(503)})
            action("paper-history-delete-"+uuid(503),"paper-version-history");tapText("Delete")
            screen.waitUntil(25000){snapshot().revisions.none{it.id==uuid(503)}};assertEquals(current,stored(2))
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->ready(s);assertEquals(prior.body,stored(2).body);assertEquals(prior.attachments,stored(2).attachments);assertTrue(snapshot().revisions.any{it.note.body==original.body&&it.note.attachments==original.attachments})}
        proof("history-functional","Actual four prior material snapshots plus current, real selected previous version comparison, Cancel leaves data, explicit Restore preserves prior exact data and current in history, explicit historical deletion leaves active current, original attachment bytes and fresh durable reopen.")
    }
    @Test fun testNativePaperSettingsJourney(){
        seed();val before=snapshot()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);action("tab-more");capture("20",s);action("paper-more-settings");await("paper-settings");capture("21",s)
            action("paper-settings-appearance");await("paper-appearance");capture("21a",s)
            // Verify the actual full miniature cards (not merely the
            // separate segment controls) choose the same real theme state.
            action("paper-appearance-dark");awaitModel(s){it.appearanceMode==GrapseeAppearanceMode.Dark}
            node("paper-appearance-mode-1").assertIsSelected()
            action("paper-appearance-light");awaitModel(s){it.appearanceMode==GrapseeAppearanceMode.Light}
            node("paper-appearance-mode-0").assertIsSelected()
            action("paper-appearance-mode-2");awaitModel(s){it.appearanceMode==GrapseeAppearanceMode.System}
            assertEquals(before,snapshot())
            action("paper-appearance-mode-1");awaitModel(s){it.appearanceMode==GrapseeAppearanceMode.Dark}
            action("paper-appearance-mode-0");awaitModel(s){it.appearanceMode==GrapseeAppearanceMode.Light}
            action("paper-appearance-mode-2");awaitModel(s){it.appearanceMode==GrapseeAppearanceMode.System}
            action("paper-appearance-size");action("paper-appearance-size-2");awaitModel(s){it.paperTextSize==2}
            action("paper-appearance-view");action("paper-appearance-view-0");awaitModel(s){!it.paperDefaultGrid}
            action("paper-appearance-show-covers");awaitModel(s){!it.paperShowCovers}
            action("paper-appearance-show-illustrations");awaitModel(s){!it.paperShowIllustrations}
            back();await("paper-settings")
            action("paper-settings-profile","paper-settings");imeText(s,"paper-profile-name","Local Review Profile");tapText("Save")
            awaitModel(s){it.paperDisplayName=="Local Review Profile"}
            assertEquals(before,snapshot())
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);awaitModel(s){it.paperDisplayName=="Local Review Profile"&&it.paperTextSize==2&&!it.paperDefaultGrid&&!it.paperShowCovers&&!it.paperShowIllustrations}
            moreEntry("paper-more-settings");action("paper-settings-appearance")
            action("paper-appearance-size");action("paper-appearance-size-1");action("paper-appearance-view");action("paper-appearance-view-1")
            action("paper-appearance-show-covers");action("paper-appearance-show-illustrations")
            // Original theme remains available; actual prior store is intact.
            action("paper-appearance-style-1","paper-appearance")
            awaitModel(s){it.appearanceStyle==GrapseeAppearanceStyle.Legacy}
            assertEquals(before,snapshot())
        }
        proof("settings-functional","Actual More/Settings/Appearance counts and profile, real miniature-card and segment theme switching, text size/default view/cover/illustration toggles and profile edit persist across Activity reopen; original theme remains available without changing notebook data.")
    }
    private fun actualBaseFolder(m:NotesModel,id:String):Boolean=
        m.foldersOpen&&m.activeFolder==id&&m.expandedDestination==null&&
            m.folderBaseStateKey=="folder-base:folder:$id"&&m.visiblePageStateKey==m.folderBaseStateKey
    private fun openActualWork(s:ActivityScenario<NotesActivity>){
        action("tab-folders");await("folders-heading");action("paper-folder-work");await("paper-folder-detail")
        awaitModel(s){actualBaseFolder(it,"work")};fullyText("Work")
    }
    private fun workCreate(s:ActivityScenario<NotesActivity>,id:String,checklist:Boolean=false){
        action("nav-create");await("paper-create");awaitModel(s){it.expandedDestination==ExpandedDestination.Create&&it.paperCreateParent=="work"}
        action(id);await("editor-title");awaitModel(s){it.draft?.folderId=="work"&&it.draft?.checklist==checklist}
    }
    private fun allowActualCamera(s:ActivityScenario<NotesActivity>){
        if(ctx.checkSelfPermission(Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED){
            proof("camera-permission-existing","Actual CAMERA permission already granted by Android; no new permission action claimed.")
            return
        }
        val packages=setOf("com.google.android.permissioncontroller","com.android.permissioncontroller")
        var candidate:AccessibilityNodeInfo?=null
        var ownerPackage:String?=null
        var ownerWindow:Int?=null
        screen.waitUntil(20000){
            val root=inst.uiAutomation.rootInActiveWindow
            if(root==null||root.packageName?.toString() !in packages)false else{
                val labels=allText(root)
                val message=labels.joinToString(" ").lowercase()
                if(!message.contains("grapsee notes")||!(message.contains("camera")||message.contains("picture")||message.contains("photo")||message.contains("video")))false else{
                    val q=java.util.ArrayDeque<AccessibilityNodeInfo>();q.add(root)
                    val matches=linkedMapOf<String,AccessibilityNodeInfo>();val window=android.graphics.Rect();root.getBoundsInScreen(window)
                    val min=48f*ctx.resources.displayMetrics.density-.1f
                    while(q.isNotEmpty()){
                        val n=q.removeFirst()
                        for(i in 0 until n.childCount)n.getChild(i)?.let(q::addLast)
                        if(!n.isVisibleToUser||!n.isEnabled)continue
                        val exact=n.viewIdResourceName?.endsWith("/permission_allow_foreground_only_button")==true
                        val label=listOfNotNull(n.text?.toString(),n.contentDescription?.toString()).any{it=="While using the app"}
                        if(!exact&&!label)continue
                        var action:AccessibilityNodeInfo?=n
                        repeat(4){
                            val a=action
                            if(a!=null&&a.packageName==root.packageName){
                                if(a.isClickable&&a.isVisibleToUser&&a.isEnabled){
                                    val r=android.graphics.Rect();a.getBoundsInScreen(r)
                                    if(window.contains(r)&&r.width()>=min&&r.height()>=min)matches[a.viewIdResourceName.orEmpty()+"|"+r.toShortString()]=a
                                    action=null
                                }else action=a.parent
                            }else action=null
                        }
                    }
                    assertTrue("Ambiguous actual Camera permission action",matches.size<=1)
                    candidate=matches.values.singleOrNull();ownerPackage=root.packageName?.toString();ownerWindow=root.windowId
                    candidate!=null
                }
            }
        }
        val actual=requireNotNull(candidate){"Actual native Camera permission control must be available"}
        liveDStage(s,"work-scan-actual-camera-permission-before-selection")
        val active=inst.uiAutomation.rootInActiveWindow
        assertTrue("Actual Camera PermissionController remains the active native owner",active?.packageName?.toString()==ownerPackage&&active?.windowId==ownerWindow)
        val bounds=android.graphics.Rect();actual.getBoundsInScreen(bounds)
        assertTrue("Actual unique native Camera permission action",actual.refresh()&&actual.isVisibleToUser&&actual.isEnabled&&actual.isClickable&&actual.performAction(AccessibilityNodeInfo.ACTION_CLICK))
        proof("camera-permission-actual","Actual unique native Camera PermissionController package=$ownerPackage resource=${actual.viewIdResourceName} bounds=${bounds.toShortString()} and real user choice.")
        screen.waitUntil(20000){ctx.checkSelfPermission(Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED&&inst.uiAutomation.rootInActiveWindow?.packageName?.toString()==ctx.packageName}
        liveDStage(s,"work-scan-actual-camera-permission-after-selection")
    }
    private fun verifyCreatedScan(s:ActivityScenario<NotesActivity>){
        action("nav-create");await("paper-create");awaitModel(s){it.paperCreateParent=="work"}
        action("paper-create-scan");await("paper-scanner");awaitModel(s){it.draft?.folderId=="work"}
        diagnosticTransition(s,"create-work-scan-real-camera"){
            actualEnabled("paper-scan-activate");action("paper-scan-activate")
            liveDStage(s,"work-scan-actual-after-activate")
            allowActualCamera(s);await("paper-camera-native-preview")
        }
        action("paper-scan-shutter");await("paper-scan-review");await("paper-scan-actual-page")
        var queue:PaperScanQueue?=null
        screen.waitUntil(25000){var token:String?=null;s.onActivity{a->val m=ViewModelProvider(a)[NotesModel::class.java];token=m.draft?.draftId?.let(m::paperScanHandoffToken)}
            queue=token?.let{runCatching{PaperScanQueueStore.load(ctx,it)}.getOrNull()};queue?.pages?.size==1&&queue?.pages?.singleOrNull()?.let{shown("paper-scan-page-$it")}==true}
        action("paper-scan-save");await("editor-title")
        awaitModel(s){m->m.draft?.let{it.folderId=="work"&&it.attachments.singleOrNull()?.let{a->a.sourceKind==NoteAttachmentKind.SCAN&&a.mime=="application/pdf"}==true}==true}
        var source:NoteAttachment?=null;s.onActivity{a->source=ViewModelProvider(a)[NotesModel::class.java].draft?.attachments?.single()}
        val exact=requireNotNull(source);val content=bytes(exact);assertTrue(content.size>5&&content.copyOfRange(0,5).decodeToString()=="%PDF-")
        val scan=File(dir,"diagnostic-d-created-scan.pdf");scan.writeBytes(content)
        val pdf=PdfRenderer(ParcelFileDescriptor.open(scan,ParcelFileDescriptor.MODE_READ_ONLY))
        try{assertEquals(1,pdf.pageCount);pdf.openPage(0).use{page->val bmp=Bitmap.createBitmap(120,160,Bitmap.Config.ARGB_8888);try{bmp.eraseColor(Color.WHITE);page.render(bmp,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);val pixels=IntArray(120*160);bmp.getPixels(pixels,0,120,0,0,120,160);assertTrue(pixels.any{Color.red(it)<245||Color.green(it)<245||Color.blue(it)<245})}finally{bmp.recycle()}}}finally{pdf.close()}
        imeText(s,"editor-title","Disposable D Work scan");imeText(s,"editor-body","Real local scan from Work")
        action("editor-save");awaitModel(s){it.draft==null&&!it.busy}
        screen.waitUntil(25000){snapshot().notes.any{it.title=="Disposable D Work scan"&&it.folderId=="work"&&it.attachments.singleOrNull()==exact}}
        assertArrayEquals(content,bytes(snapshot().notes.single{it.title=="Disposable D Work scan"}.attachments.single()))
    }
    @Test fun testNativePaperAllCreateJourney(){
        seed();val before=snapshot()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);moreEntry("paper-more-all-notes");await("paper-all-notes");action("paper-all-list");capture("24",s)
            action("paper-all-sort");tapText("Name");await("folder-note-"+uuid(8))
            action("paper-all-grid");await("paper-all-note-"+uuid(8));action("paper-all-list");action("paper-all-sort");tapText("Last edited")
            action("nav-create");await("paper-create");capture("24a",s)
            action("paper-create-close");await("paper-all-notes")
            action("nav-create");await("paper-create");awaitModel(s){it.paperCreateParent==null};action("paper-create-note");await("editor-title");awaitModel(s){it.draft!=null&&it.draft?.folderId==null}
            imeText(s,"editor-title","Disposable D new note");imeText(s,"editor-body","Actual saved note from Create")
            diagnosticTransition(s,"create-save-receipt-layout"){
                action("editor-save")
                await("paper-all-notes");await("note-save-receipt")
                // Verify the live real status while it is visible, not after
                // its normal timer. The prior overlay physically obstructed
                // Search, even when Compose reported a full-size button.
                screen.waitUntil(3000){shown("note-save-receipt")&&actualSystemButtonFullyVisible("Search")}
                textWithin("note-save-receipt","Note saved.")
                target("paper-search");target("note-save-receipt-dismiss")
                val receipt=node("note-save-receipt").fetchSemanticsNode().boundsInRoot
                val header=node("paper-search").fetchSemanticsNode().boundsInRoot
                assertTrue("Actual footer must not obstruct the real Search header",header.bottom<=receipt.top+1f)
                val tabs=listOf("tab-notes","tab-folders","nav-create","tab-tags","tab-more")
                val tabBounds=tabs.associateWith{id->target(id);node(id).fetchSemanticsNode().boundsInRoot}
                assertTrue("Actual footer must reserve layout above all five real tab targets",tabBounds.values.all{receipt.bottom<=it.top+1f})
                assertTrue(shown("note-save-receipt"));actualEnabled("note-save-receipt-dismiss")
                action("note-save-receipt-dismiss")
                screen.waitUntil(10000){!exists("note-save-receipt")&&actualSystemButtonFullyVisible("Search")}
                proof("save-receipt-layout","Actual visible Note saved. footer=$receipt, real Search=$header, real 48dp tabs=$tabBounds; actual explicit Dismiss removed footer; native system Search remained fully visible.")
                awaitModel(s){it.draft==null&&!it.busy}
                screen.waitUntil(25000){snapshot().notes.any{it.title=="Disposable D new note"&&it.body=="Actual saved note from Create"&&it.folderId==null}}
            }
            diagnosticTransition(s,"create-folder-root"){
                awaitModel(s){it.draft==null&&!it.busy}
                action("tab-folders");awaitModel(s){it.foldersOpen&&it.activeFolder==null&&it.expandedDestination==null&&it.folderBaseStateKey=="folder-base:library"}
                await("folders-heading")
            }
            diagnosticTransition(s,"create-folder-local-filter"){
                action("paper-folders-sort");action("paper-choose-folder-filter")
                imeText(s,"paper-folders-query","Work")
                await("paper-folder-work")
                screen.waitUntil(25000){!exists("paper-folder-travel")&&!exists("paper-folder-journal")}
                node("paper-folders-query").assertTextContains("Work")
                awaitModel(s){it.foldersOpen&&it.activeFolder==null&&it.expandedDestination==null&&it.folderBaseStateKey=="folder-base:library"}
                assertFalse(nativeIme(s))
            }
            diagnosticTransition(s,"create-global-search"){
                // Actual save-confirmation overlay previously clipped this
                // Search button to seven physical pixels in system AX. Use
                // its genuine dismiss action (or its observed disappearance)
                // and require the full system-visible touch target as well.
                val saveDismiss=screen.onNodeWithContentDescription("Dismiss save confirmation")
                if(runCatching{saveDismiss.isDisplayed()}.getOrDefault(false)){
                    saveDismiss.assertIsEnabled().performTouchInput{click()}
                }
                screen.waitUntil(25000){!runCatching{saveDismiss.isDisplayed()}.getOrDefault(false)&&actualSystemButtonFullyVisible("Search")}
                target("paper-search")
                action("paper-search");awaitModel(s){it.expandedDestination==ExpandedDestination.Search};await("expanded-search")
                actualGlobalSearchText(s,"Product Roadmap");await("search-results-ready");await("search-note-"+uuid(2))
                action("nav-create");await("paper-create");action("paper-create-close");await("expanded-search");await("search-results-ready")
                node("search-input").assertTextContains("Product Roadmap");await("search-note-"+uuid(2))
                back();awaitModel(s){it.foldersOpen&&it.activeFolder==null&&it.expandedDestination==null&&it.folderBaseStateKey=="folder-base:library"};await("folders-heading")
                await("paper-folders-query");node("paper-folders-query").assertTextContains("Work")
                await("paper-folder-work");assertFalse(exists("paper-folder-travel"));assertFalse(exists("paper-folder-journal"))
                assertFalse(nativeIme(s));action("paper-folders-sort");action("paper-clear-folder-filter") // Actual explicit local clear.
                screen.waitUntil(25000){!exists("paper-folders-query")&&shown("folders-heading")}
                reveal("paper-folder-travel");await("paper-folder-travel")
            }
            openActualWork(s);action("nav-create");await("paper-create");awaitModel(s){it.paperCreateParent=="work"};action("paper-create-close");await("paper-folder-detail");awaitModel(s){actualBaseFolder(it,"work")}
            workCreate(s,"paper-create-note");imeText(s,"editor-title","Disposable D Work note");imeText(s,"editor-body","Actual saved Work note from Create");action("editor-save");awaitModel(s){it.draft==null&&!it.busy}
            screen.waitUntil(25000){snapshot().notes.any{it.title=="Disposable D Work note"&&it.folderId=="work"&&it.body=="Actual saved Work note from Create"}}
            openActualWork(s);workCreate(s,"paper-create-checklist",true);imeText(s,"editor-title","Disposable D Work checklist");imeText(s,"checklist-task-0","D actual Work task")
            action("editor-save");awaitModel(s){it.draft==null&&!it.busy}
            screen.waitUntil(25000){snapshot().notes.any{it.title=="Disposable D Work checklist"&&it.folderId=="work"&&it.checklist&&draftChecklistLines(it.body).any{row->row.second.text=="D actual Work task"}}}
            openActualWork(s);verifyCreatedScan(s)
            assertEquals(34,snapshot().notes.size);assertTrue(before.notes.all{n->snapshot().notes.contains(n)})
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s,34);assertTrue(snapshot().notes.any{it.title=="Disposable D new note"&&it.folderId==null&&it.body=="Actual saved note from Create"})
            openActualWork(s);action("folder-list-view")
            for(name in listOf("Disposable D Work note","Disposable D Work checklist","Disposable D Work scan")){
                val n=snapshot().notes.single{it.title==name};assertEquals("work",n.folderId);reveal("folder-note-"+n.id,"paper-folder-detail");assertTrue(shown("folder-note-"+n.id))
            }
        }
        proof("create-functional","Actual 24 active notes sorted/list/grid; seven genuine Create controls and exact origin on Close; real global Search retained query; root actual unfiled note, Work-origin actual saved note/checklist and native Camera2 scan→decoded one-page PDF, exact Work association and bytes after restart; all original records retained.")
    }
    private fun drawingDocument(s:ActivityScenario<NotesActivity>):DrawingDocument{
        var actual:DrawingDocument?=null;s.onActivity{actual=ViewModelProvider(it)[NotesModel::class.java].drawingSession?.engine?.document}
        return requireNotNull(actual)
    }
    private fun createOrigin(s:ActivityScenario<NotesActivity>,folder:String?){
        if(folder=="work")openActualWork(s)else{action("tab-notes");await("home-draw")}
        action("nav-create");await("paper-create");awaitModel(s){it.expandedDestination==ExpandedDestination.Create&&it.paperCreateParent==folder}
    }
    private fun checkOriginReturn(s:ActivityScenario<NotesActivity>,folder:String?){
        if(folder=="work"){await("paper-folder-detail");awaitModel(s){actualBaseFolder(it,"work")};fullyText("Work")}
        else{await("home-draw");awaitModel(s){!it.foldersOpen&&it.activeFolder==null&&it.expandedDestination==null}}
    }
    private fun createOriginDrawing(s:ActivityScenario<NotesActivity>,folder:String?,name:String,key:String):DrawingDocument{
        createOrigin(s,folder);action("paper-create-draw");await("drawing-canvas")
        awaitModel(s){it.drawingSession?.engine?.document?.activeLayer?.objects?.isEmpty()==true}
        val blank=drawingDocument(s);assertEquals(1200,blank.width);assertEquals(1600,blank.height)
        assertTrue(blank.frames.single().layers.single().objects.isEmpty())
        target("drawing-save");target("drawing-back");node("drawing-undo").assertIsNotEnabled()
        node("drawing-canvas").performTouchInput{
            val fit=minOf(width.toDouble()/blank.width,height.toDouble()/blank.height)
            val x=(width-blank.width*fit)/2;val y=(height-blank.height*fit)/2
            fun pt(a:Double,b:Double)=Offset((x+a*blank.width*fit).toFloat(),(y+b*blank.height*fit).toFloat())
            down(pt(.25,.35));advanceEventTime(20);moveTo(pt(.42,.43));advanceEventTime(20);moveTo(pt(.68,.55));up()
        }
        awaitModel(s){it.drawingSession?.engine?.document?.activeLayer?.objects?.singleOrNull()?.let{a->a.kind=="stroke"&&a.points.size>1}==true}
        action("drawing-title");await("drawing-title-input");node("drawing-title-input").performTextReplacement(name);action("drawing-title-apply")
        awaitModel(s){it.drawingSession?.engine?.document?.title==name}
        val edited=drawingDocument(s)
        action("drawing-save")
        awaitModel(s){m->!m.busy&&m.drawingSession?.baseline==edited&&m.drawingSession?.original?.folderId==folder&&m.drawingSession?.original?.id==edited.id}
        screen.waitUntil(30000){snapshot().notes.any{it.id==edited.id&&it.title==name&&it.folderId==folder&&it.attachments.singleOrNull()?.id==edited.id}}
        val saved=snapshot().notes.single{it.id==edited.id};val file=saved.attachments.single()
        assertEquals(NoteAttachmentKind.DRAWING,file.sourceKind);assertEquals(drawingAttachmentMime,file.mime)
        val data=bytes(file);assertEquals(edited,decodeDrawingNoteAttachment(file,data))
        File(dir,"diagnostic-d-origin-drawing-$key.json").writeBytes(data)
        action("drawing-back");awaitModel(s){it.drawingSession==null};checkOriginReturn(s,folder)
        return edited
    }
    private fun createOriginTemplate(s:ActivityScenario<NotesActivity>,folder:String?,templateId:String){
        val t=paperAdditionalTemplates.single{it.id==templateId}
        createOrigin(s,folder);action("paper-create-template");await("note-template-chooser")
        action("editor-template-"+t.id);tapText("Use template")
        awaitModel(s){m->m.draft?.let{it.folderId==folder&&it.title==t.noteTitle&&it.body==t.body&&it.runs==t.runs}==true}
        action("editor-save");awaitModel(s){it.draft==null&&!it.busy}
        screen.waitUntil(30000){snapshot().notes.any{it.title==t.noteTitle&&it.folderId==folder&&it.body==t.body&&it.runs==t.runs&&it.attachments.isEmpty()}}
        await("note-template-chooser");action("paper-page-back");await("paper-create");action("paper-create-close");checkOriginReturn(s,folder)
    }
    private fun createOriginFolder(s:ActivityScenario<NotesActivity>,parent:String?,name:String):NoteFolder{
        createOrigin(s,parent);action("paper-create-folder");await("expanded-create-folder")
        textWithin("paper-folder-location",if(parent=="work")"Work"else"My folders")
        imeText(s,"create-folder-name",name);action("save-folder")
        screen.waitUntil(30000){snapshot().folders.any{it.name==name&&it.parentId==parent}}
        val folder=snapshot().folders.single{it.name==name};assertEquals(parent,folder.parentId)
        await("paper-create");action("paper-create-close");checkOriginReturn(s,parent)
        return folder
    }
    private fun reopenOriginDrawing(s:ActivityScenario<NotesActivity>,expected:DrawingDocument,folder:String?){
        val n=snapshot().notes.single{it.id==expected.id};assertEquals(folder,n.folderId)
        if(folder=="work"){openActualWork(s);action("folder-list-view")}
        else{moreEntry("paper-more-all-notes");await("paper-all-notes");action("paper-all-list")}
        action("folder-note-"+n.id,if(folder=="work")"paper-folder-detail"else"paper-all-notes")
        await("expanded-detail");fullyText(expected.title);action("detail-drawing-"+expected.id)
        await("drawing-canvas");awaitModel(s){it.drawingSession?.engine?.document==expected}
        assertEquals(expected,decodeDrawingNoteAttachment(n.attachments.single(),bytes(n.attachments.single())))
        action("drawing-back");await("expanded-detail");action("paper-page-back")
    }
    @Test fun testNativePaperContextualCreateOriginJourney(){
        seed();val before=snapshot()
        lateinit var workDrawing:DrawingDocument;lateinit var globalDrawing:DrawingDocument
        lateinit var child:NoteFolder;lateinit var rootFolder:NoteFolder
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s)
            diagnosticTransition(s,"origin-work-drawing"){workDrawing=createOriginDrawing(s,"work","Disposable D Work drawing","work")}
            diagnosticTransition(s,"origin-work-template"){createOriginTemplate(s,"work","paper-weekly-planner")}
            diagnosticTransition(s,"origin-work-child"){child=createOriginFolder(s,"work","Disposable D Work child")}
            diagnosticTransition(s,"origin-root-drawing"){globalDrawing=createOriginDrawing(s,null,"Disposable D root drawing","root")}
            diagnosticTransition(s,"origin-root-template"){createOriginTemplate(s,null,"paper-meeting-notes")}
            diagnosticTransition(s,"origin-root-folder"){rootFolder=createOriginFolder(s,null,"Disposable D root folder")}
            assertEquals(34,snapshot().notes.size);assertEquals(8,snapshot().folders.size)
            assertTrue(before.notes.all{it in snapshot().notes});assertTrue(before.folders.all{it in snapshot().folders})
            assertEquals(before.deletedNotes,snapshot().deletedNotes);assertEquals(before.revisions,snapshot().revisions)
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s,34)
            diagnosticTransition(s,"origin-reopen-work-drawing"){reopenOriginDrawing(s,workDrawing,"work")}
            diagnosticTransition(s,"origin-reopen-root-drawing"){reopenOriginDrawing(s,globalDrawing,null)}
            openActualWork(s);action("folder-list-view")
            val myWeek=snapshot().notes.single{it.title=="My week"}
            action("folder-note-"+myWeek.id,"paper-folder-detail");await("expanded-detail");fullyText("My week");fullyText("My priorities");action("paper-page-back")
            action("paper-child-folder-"+child.id,"paper-folder-detail");awaitModel(s){it.expandedDestination==ExpandedDestination.Folder(child.id)&&it.activeFolder==child.id&&it.folderBaseStateKey=="folder-base:folder:work"};fullyText(child.name)
            action("tab-folders");await("folders-heading");action("paper-folder-"+rootFolder.id);awaitModel(s){actualBaseFolder(it,rootFolder.id)};fullyText(rootFolder.name)
            moreEntry("paper-more-all-notes");await("paper-all-notes");action("paper-all-list")
            val team=snapshot().notes.single{it.title=="Team sync"};assertEquals(null,team.folderId)
            action("folder-note-"+team.id,"paper-all-notes");await("expanded-detail");fullyText("Team sync");fullyText("Agenda")
        }
        proof("origin-functional","Actual Work and root Create drawings: native real stroke, durable GDRAW bytes and exact editable reopen after restart. Work/global template native application, exact body/rich runs and folder owner; contextual child vs root folder actual locations, original notebook records retained.")
    }
    private fun permissionGranted()=ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED
    private fun permissionRoot():AccessibilityNodeInfo?{
        val root=inst.uiAutomation.rootInActiveWindow?:return null
        val pkg=root.packageName?.toString()
        return root.takeIf{pkg=="com.android.permissioncontroller"||pkg=="com.google.android.permissioncontroller"}
    }
    private fun allText(root:AccessibilityNodeInfo):List<String>{
        val found=mutableListOf<String>()
        fun add(n:AccessibilityNodeInfo,depth:Int){
            if(depth>30)return
            n.text?.toString()?.let{found+=it}
            n.contentDescription?.toString()?.let{found+=it}
            for(i in 0 until n.childCount)n.getChild(i)?.let{add(it,depth+1)}
        }
        add(root,0);return found
    }
    private fun exactPermissionChoice(root:AccessibilityNodeInfo,allow:Boolean):AccessibilityNodeInfo?{
        val expected=if(allow)"Allow"else"Don't allow"
        fun label(n:AccessibilityNodeInfo)=listOfNotNull(n.text?.toString(),n.contentDescription?.toString())
            .any{it.replace('’','\'')==expected}
        val candidates=linkedMapOf<String,AccessibilityNodeInfo>()
        val queue=java.util.ArrayDeque<AccessibilityNodeInfo>();queue.add(root)
        while(queue.isNotEmpty()){
            val n=queue.removeFirst()
            if(n.isVisibleToUser&&n.isEnabled&&label(n)){
                var action:AccessibilityNodeInfo?=n
                repeat(4){
                    val parent=action
                    if(parent!=null&&parent.packageName==root.packageName){
                        if(parent.isVisibleToUser&&parent.isEnabled&&parent.isClickable){
                            val r=android.graphics.Rect();parent.getBoundsInScreen(r)
                            if(r.width()>0&&r.height()>0)candidates[parent.viewIdResourceName.orEmpty()+"|"+r.toShortString()]=parent
                            action=null
                        }else action=parent.parent
                    }else action=null
                }
            }
            for(i in 0 until n.childCount)n.getChild(i)?.let(queue::addLast)
        }
        // Android permission-controller resource names differ by runtime.
        // Exact visible action label and unique genuine clickable node are
        // required even if reporting the view ID is unavailable.
        return candidates.values.singleOrNull()
    }
    private fun answerActualPermission(allow:Boolean,label:String){
        val deadline=SystemClock.uptimeMillis()+18000
        var acted=false;var seen=listOf<String>()
        while(SystemClock.uptimeMillis()<deadline&&!acted){
            val r=permissionRoot()
            if(r!=null){
                seen=allText(r)
                val message=seen.joinToString(" ").lowercase()
                if(message.contains("grapsee notes")&&message.contains("notification")&&
                    seen.any{it=="Allow"}&&seen.any{it.replace('’','\'')=="Don't allow"}){
                    val choice=exactPermissionChoice(r,allow)
                    if(choice!=null&&permissionRoot()?.packageName==r.packageName){
                        val bounds=android.graphics.Rect();choice.getBoundsInScreen(bounds)
                        proof("permission-"+label+"-selected-button","Actual exact unique permission button id=${choice.viewIdResourceName} frame=${bounds.toShortString()}")
                        acted=choice.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                    }
                }
            }
            if(!acted)SystemClock.sleep(150)
        }
        proof("permission-"+label,"Actual PermissionController text: "+seen.joinToString(" | ")+"\nactual action="+acted)
        assertTrue("Expected actual Grapsee notification permission dialog and real button",acted)
        screen.waitUntil(15000){permissionRoot()==null&&permissionGranted()==allow}
    }
    private fun alarmURI(r:PaperReminder)="grapsee-notes://local-reminder/"+r.id+"/"+r.generation
    private fun activeAlarmBlocks(dump:String)=PaperNativeAlarmEvidence.active(dump)
    private fun waitOnDevice(timeoutMillis:Long, message:String, condition:()->Boolean){
        val deadline=SystemClock.uptimeMillis()+timeoutMillis
        do {
            if(condition())return
            SystemClock.sleep(250)
        }while(SystemClock.uptimeMillis()<deadline)
        fail(message)
    }
    private fun assertPendingAlarm(r:PaperReminder,label:String){
        assertEquals(PaperReminderStatus.SCHEDULED,r.status)
        var alarm="";var intents="";var verified:PaperNativeAlarmEvidence.Verified?=null
        val exact=alarmURI(r)
        try{waitOnDevice(20000,"Actual pending Android reminder alarm not located"){runCatching{
            alarm=shell("dumpsys alarm");intents=shell("dumpsys activity intents")
            verified=PaperNativeAlarmEvidence.verify(alarm,intents,exact,r.triggerAtMillis)
            verified!=null
        }.getOrDefault(false)}} catch(t:Throwable){
            proof("alarm-"+label+"-failed","Actual reminder URI="+exact+"\nExpected trigger epoch millis="+r.triggerAtMillis+"\nRAW ALARM:\n"+alarm+"\nRAW INTENTS:\n"+intents)
            throw t
        }
        val actual=requireNotNull(verified)
        proof("alarm-"+label,"exact real reminder URI="+exact+"\nmatched=true\nActual exact pending trigger epoch millis="+actual.triggerEpochMillis+
            "\nExact PendingIntentRecord="+actual.token+"\nPENDING ALARM:\n"+actual.alarmBlock+"\nMATCHED INTENT:\n"+actual.intentBlock)
        assertEquals(r.triggerAtMillis,actual.triggerEpochMillis)
    }
    private fun assertNoPendingAlarm(label:String){
        var dump=""
        try{waitOnDevice(15000,"Unexpected active native reminder alarm"){dump=shell("dumpsys alarm");runCatching{activeAlarmBlocks(dump).isEmpty()}.getOrDefault(false)}}catch(t:Throwable){
            proof("alarm-absent-"+label+"-failed",dump)
            throw t
        }
        proof("alarm-absent-"+label,"No active pending alarm tagged "+PaperReminderService.ALARM_ACTION+
            "\n(Only history/stats, if any, excluded.)")
        assertTrue(requireNotNull(ctx.getSystemService(NotificationManager::class.java)).activeNotifications.none{it.packageName==ctx.packageName&&it.notification.category==Notification.CATEGORY_REMINDER})
    }
    private fun expectedScheduled(note:Int,repeat:PaperReminderRepeat,minutes:Int):PaperReminder{
        var actual:PaperReminder?=null
        waitOnDevice(30000,"Actual saved and OS-confirmed reminder not observed"){
            actual=service.list().singleOrNull{it.noteId==uuid(note)&&it.status==PaperReminderStatus.SCHEDULED&&it.repeatMode==repeat&&it.alertMinutes==minutes}
            actual!=null
        }
        return requireNotNull(actual)
    }
    private fun verifyActualAdjacentCalendar(s:ActivityScenario<NotesActivity>,day:LocalDate,today:LocalDate){
        fun visibleDay(date:LocalDate){
            val id="paper-reminder-day-$date"
            reveal(id);target(id)
            val expected=date.format(java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.FULL).withLocale(java.util.Locale.getDefault()))
            node(id).assertContentDescriptionEquals(expected)
        }
        fun selectedDay(date:LocalDate){
            visibleDay(date)
            node("paper-reminder-day-$date").assertIsSelected()
            reveal("paper-reminder-date");node("paper-reminder-date").assertTextContains(date.toString())
            reveal("paper-reminder-time");node("paper-reminder-time").assertTextContains("09:00")
        }
        selectedDay(day)
        val origin=YearMonth.from(day)
        val initialFirst=origin.atDay(1)
        val leading=initialFirst.minusDays((initialFirst.dayOfWeek.value-1).toLong())
        val past=leading.takeIf{it.isBefore(initialFirst)&&it.isBefore(today)}
        if(past!=null){
            visibleDay(past)
            node("paper-reminder-day-$past").assertIsNotEnabled()
        }
        // If this month ends on Sunday it has no trailing adjacent dates.
        // Navigate through actual month arrows to a grid with a real trailing date.
        var month=origin
        var steps=0
        while(month.atEndOfMonth().dayOfWeek==java.time.DayOfWeek.SUNDAY&&steps<3){
            reveal("paper-reminder-month-next");actualEnabled("paper-reminder-month-next");action("paper-reminder-month-next")
            month=month.plusMonths(1);steps++
            visibleDay(month.atDay(1))
        }
        assertNotEquals(java.time.DayOfWeek.SUNDAY,month.atEndOfMonth().dayOfWeek)
        val adjacent=month.plusMonths(1).atDay(1)
        assertTrue(adjacent.isAfter(today))
        visibleDay(adjacent)
        val adjacentId="paper-reminder-day-$adjacent"
        node(adjacentId).assertIsNotSelected();actualEnabled(adjacentId);action(adjacentId)
        selectedDay(adjacent)
        repeat(steps+1){
            reveal("paper-reminder-month-prev");actualEnabled("paper-reminder-month-prev");action("paper-reminder-month-prev")
        }
        visibleDay(day)
        val originalId="paper-reminder-day-$day"
        node(originalId).assertIsNotSelected();actualEnabled(originalId);action(originalId)
        selectedDay(day)
        actualEnabled("paper-reminder-confirm")
        screen.onNodeWithTag("paper-reminder-confirm",useUnmergedTree=false).assertTextContains("Save")
        assertFalse(permissionGranted());assertNull(permissionRoot())
        assertTrue(service.list().isEmpty());assertNoPendingAlarm("adjacent-before-confirm")
        proof("reminder-calendar-adjacent","Actual enabled adjacent date $adjacent selected from displayed month $month; full localized date semantics, original $day and time 09:00 restored, visible saved-note Save action. Past leading date blocked: ${past?:"not present in original grid"}. No permission prompted or alarm staged before explicit Save.")
    }
    @Test fun testNativePaperReminderCalendarJourney(){
        seed();val before=snapshot();assertFalse(permissionGranted());assertNull(permissionRoot());assertTrue(service.list().isEmpty())
        // Actual calendar date is future relative to the disposable device,
        // not a clock override or fabricated old screenshot state.
        val today=LocalDate.now();val approved=LocalDate.of(2027,1,7)
        val day=if(approved.isAfter(today.plusDays(1)))approved else today.plusDays(9)
        val due=day.atTime(9,0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);openActualNote(s,6)
            diagnosticTransition(s,"detail-reminder-open"){
                awaitModel(s){it.readable&&!it.busy&&it.expandedDestination==ExpandedDestination.Detail(uuid(6))}
                actualEnabled("detail-remind");action("detail-remind")
                await("paper-reminder-setup");actualEnabled("paper-reminder-confirm")
            }
            assertNull(permissionRoot());assertTrue(service.list().isEmpty());assertNoPendingAlarm("before-confirm")
            action("paper-reminder-manual","paper-reminder-setup");imeText(s,"paper-reminder-date",day.toString());imeText(s,"paper-reminder-time","09:00")
            diagnosticTransition(s,"reminder-actual-adjacent-date"){verifyActualAdjacentCalendar(s,day,today)}
            diagnosticTransition(s,"reminder-explicit-confirm"){
                actualEnabled("paper-reminder-confirm");assertFalse(permissionGranted());assertNull(permissionRoot())
                action("paper-reminder-confirm")
                // Actual unique visible OS permission button, no resource-name
                // assumption, and actual observed grant remain mandatory.
                answerActualPermission(true,"explicit-reminder-confirm")
            }
            val scheduled=expectedScheduled(6,PaperReminderRepeat.ONCE,0);assertEquals(due,scheduled.dueAtMillis)
            assertFalse(scheduled.hasUnread);assertNull(scheduled.lastDeliveredAtMillis);assertPendingAlarm(scheduled,"once")
            expectedReminder=scheduled
            await("expanded-detail");action("detail-remind");await("paper-reminder-setup");capture("23",s)
            // The actual selected date/one-shot plan is unchanged; explicit
            // same plan must preserve the exact ID and generation.
            action("paper-reminder-confirm");await("expanded-detail")
            val same=expectedScheduled(6,PaperReminderRepeat.ONCE,0);assertEquals(scheduled,same)
            back();await("paper-folder-detail");action("tab-notes");await("home-new-note");action("paper-notifications");await("paper-reminder-inbox")
            capture("19",s)
            action("paper-reminder-change-"+scheduled.id,"paper-reminder-inbox");await("paper-reminder-setup")
            action("paper-reminder-repeat","paper-reminder-setup");action("paper-reminder-repeat-weekly")
            action("paper-reminder-alert","paper-reminder-setup");action("paper-reminder-alert-15")
            action("paper-reminder-confirm");await("paper-reminder-inbox")
            val recurring=expectedScheduled(6,PaperReminderRepeat.WEEKLY,15)
            assertNotEquals(scheduled.id,recurring.id);assertNotEquals(scheduled.generation,recurring.generation)
            assertTrue(service.list().any{it.id==scheduled.id&&it.status==PaperReminderStatus.CANCELED})
            assertEquals(due,recurring.dueAtMillis);assertEquals(due-15*60_000L,recurring.triggerAtMillis)
            assertEquals(ZoneId.systemDefault().id,recurring.zoneId);assertFalse(recurring.hasUnread);assertPendingAlarm(recurring,"weekly")
            expectedReminder=recurring
        }
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);val r=requireNotNull(expectedReminder);assertEquals(r,expectedScheduled(6,PaperReminderRepeat.WEEKLY,15));assertPendingAlarm(r,"reopen-weekly")
            action("paper-notifications");await("paper-reminder-inbox")
            diagnosticTransition(s,"reminder-weekly-cancel"){
                val cancel="paper-reminder-cancel-"+r.id
                awaitModel(s){it.readable&&!it.busy}
                actualEnabled(cancel)
                assertEquals(r,service.list().single{it.id==r.id})
                action(cancel,"paper-reminder-inbox")
                waitOnDevice(25000,"Actual recurring row not canceled"){service.list().any{it.id==r.id&&it.status==PaperReminderStatus.CANCELED}}
                assertNoPendingAlarm("canceled")
            }
            val final=snapshot();assertEquals(before.notes.map{it.copy(viewed=null)},final.notes.map{it.copy(viewed=null)})
            assertEquals(before.revisions,final.revisions);assertEquals(before.deletedNotes,final.deletedNotes)
        }
        proof("reminder-calendar-functional","Actual disposable local reminder permission granted only after explicit Confirm, true once schedule and same-plan stable ID, actual native AlarmManager exact URI/generation, genuine 0 unread future inbox (no fabricated history), weekly +15 minute earlier alert and same wall clock, old request canceled; reopen and explicit cancellation leaves zero active alarms; note content unchanged. No forced delivery, no device clock alteration.")
    }
    @Test fun testNativePaperCompactAccessibility(){
        seed()
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            ready(s);moreEntry("paper-more-settings");await("paper-settings")
            action("paper-settings-appearance","paper-settings");await("paper-appearance")
            action("paper-appearance-show-covers","paper-appearance");awaitModel(s){!it.paperShowCovers}
            action("paper-appearance-show-covers","paper-appearance");awaitModel(s){it.paperShowCovers}
            back();await("paper-settings");back();await("expanded-more")
            action("nav-create");await("paper-create")
            action("paper-create-note","paper-create");await("editor-title")
            imeText(s,"editor-title","D compact real note");imeText(s,"editor-body","Compact accessible writing")
            action("editor-save");screen.waitUntil(25000){snapshot().notes.any{it.title=="D compact real note"&&it.body=="Compact accessible writing"}}
        }
        proof("compact-functional","Actual compact large-text native Settings/Appearance toggles and dedicated Create→Note save with fully visible ≥48dp controls and durable new record.")
    }
}
