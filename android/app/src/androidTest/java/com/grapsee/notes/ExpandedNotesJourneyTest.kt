package com.grapsee.notes

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** All fixture records are added by the same native controls people use.
 * A real Android screen and accessibility window are required for every capture. */
@RunWith(AndroidJUnit4::class)
class ExpandedNotesJourneyTest {
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private val pagePrefix="expanded-"
    private val title="Translation Engine Research"

    private fun waitTag(tag:String) {
        screen.waitUntil(20_000){screen.onAllNodesWithTag(tag).fetchSemanticsNodes().size==1}
        screen.onNodeWithTag(tag).assertExists()
    }
    private fun tap(tag:String) {
        waitTag(tag)
        val element=screen.onNodeWithTag(tag)
        if(runCatching {element.assertIsDisplayed()}.isFailure)element.performScrollTo()
        element.performTouchInput { click() }
    }
    private fun text(tag:String,value:String) {
        waitTag(tag)
        val element=screen.onNodeWithTag(tag)
        if(runCatching {element.assertIsDisplayed()}.isFailure)element.performScrollTo()
        element.performTextInput(value)
    }
    private fun command(id:String){
        tap("editor-insert");text("editor-command-query",id);tap("editor-command-"+id)
    }
    private fun newTask(value:String){
        val node=screen.onNodeWithContentDescription("New checklist item")
        if(runCatching {node.assertIsDisplayed()}.isFailure)node.performScrollTo()
        node.performTextInput(value)
        awaitDraft {d->draftChecklistLines(d.body).any{it.second.text==value}}
    }
    private fun tapText(value:String) {
        val row=hasText(value) and hasClickAction() and !hasSetTextAction()
        screen.waitUntil(20_000){screen.onAllNodes(row).fetchSemanticsNodes().size==1}
        val element=screen.onNode(row)
        if(runCatching {element.assertIsDisplayed()}.isFailure)element.performScrollTo()
        element.performTouchInput { click() }
    }
    /** Compare native bounds on the actual 934×1684 reference viewport.
     * Audit fixed controls; never compare record-count-dependent rows to fake data. */
    private fun referenceGeometry(page:String):String {
        // Native More after recreation physically starts at y173, but its
        // Compose root started at y95. Measure whole display window bounds.
        val display=android.util.DisplayMetrics()
        val origin=IntArray(2)
        screen.activityRule.scenario.onActivity { activity ->
            @Suppress("DEPRECATION")
            activity.windowManager.defaultDisplay.getRealMetrics(display)
            activity.window.decorView.getLocationOnScreen(origin)
        }
        check(display.widthPixels>0&&display.heightPixels>0)
        val scale=934f/display.widthPixels
        val normalizedHeight=display.heightPixels*scale
        val out=mutableListOf("display=${display.widthPixels}x${display.heightPixels} origin=${origin.joinToString(",")}")
        fun rect(tag:String):androidx.compose.ui.geometry.Rect {
            val node=screen.onNodeWithTag(tag)
            node.assertIsDisplayed()
            val semantic=node.fetchSemanticsNode()
            val r=semantic.boundsInWindow
            val normalized=androidx.compose.ui.geometry.Rect((r.left+origin[0])*scale,(r.top+origin[1])*scale,(r.right+origin[0])*scale,(r.bottom+origin[1])*scale)
            out.add("$tag=$normalized (root=${semantic.boundsInRoot})")
            return normalized
        }
        if(page=="editor"||page=="checklist") {
            val title=rect("editor-title")
            val save=rect("editor-save")
            check(title.top in 150f..330f && title.left in 30f..125f){"$page title registration: $title"}
            // New product direction: no permanent media or style rows. The
            // only always-visible input affordance is the discrete insert control.
            val insert=rect("editor-insert")
            check(save.top<220f && save.right<=934f && save.bottom<title.bottom)
            check(insert.bottom<=normalizedHeight&&insert.top>normalizedHeight-320f)
            for(old in listOf("editor-command-menu","editor-format-bold","editor-attach","editor-voice"))
                screen.onNodeWithTag(old).assertDoesNotExist()
            if(page=="editor"){
                val writing=rect("editor-body")
                check(writing.top>title.bottom&&writing.bottom<insert.bottom&&writing.width>710f)
            }else{
                if(screen.onAllNodesWithTag("checklist-intro").fetchSemanticsNodes().isNotEmpty())rect("checklist-intro")
                rect("checklist-add");check(title.bottom<insert.top)
            }
            return out.joinToString("\n")
        }
        // Header, form bounds, fixed rail, and all five filter chips must be
        // present and fit the viewport. Permit OS status area/font raster differences.
        val title=rect("expanded-heading")
        check(title.top in 130f..220f && title.right<=925f) {"$page header displaced: $title"}
        // The artboards intentionally lead with different text indents, not
        // a generic universal heading origin. Bounds are native line boxes,
        // with tolerance for glyph metrics and status/OS chrome.
        val expectedLeft=when(page){
            "create-folder"->115f..180f
            "search"->68f..128f
            "tags"->40f..110f
            "collection"->115f..185f
            "favorites"->85f..155f
            "detail"->30f..90f
            else->35f..140f
        }
        check(title.left in expectedLeft) {"$page title indentation differs from reference: $title"}
        if(page!="create-folder") {
            val rail=rect("expanded-rail")
            check(rail.width>=780f && rail.height>=100f && rail.bottom<=normalizedHeight)
            check(normalizedHeight-rail.bottom in 30f..125f) {"$page rail displaced: $rail"}
        }
        if(normalizedHeight in 1630f..1740f) when(page) {
            "create-folder" -> {
                val name=rect("create-folder-name");val save=rect("save-folder")
                val cover=rect("create-folder-cover");rect("create-folder-hero")
                check(name.top in 475f..700f) {"Name field registration: $name"}
                check(save.height>=80f && save.bottom<=1650f && save.top>=1380f) {"Save Folder not fully visible: $save"}
                check(cover.bottom<save.top+12f) {"Cover overlaps save control"}
            }
            "search" -> {
                val field=rect("search-pill");val pills=rect("search-pills")
                check(field.top in 270f..440f && field.width>=750f && field.height in 65f..125f)
                check(pills.top in 385f..570f && pills.width>=760f)
                var previous=0f
                for(id in listOf("all","notes","folders","tags","collections")){
                    val chip=rect("search-filter-"+id)
                    check(chip.left>=previous-1f && chip.width>=80f && chip.right<=925f) {"Clipped filter $id: $chip"}
                    previous=chip.right
                }
            }
            "tags" -> {val grid=rect("tags-grid");check(grid.top in 295f..530f)}
            "collection" -> {val rules=rect("collection-rules");check(rules.top in 300f..610f)}
            "favorites" -> {val filter=rect("favorites-filter");check(filter.top in 220f..455f)}
            "detail" -> {val panel=rect("detail-body");check(panel.top in 290f..575f)}
        }
        return out.joinToString("\n")
    }
    private fun capture(name:String,vararg distinctive:String,prefix:String="notes-expanded") {
        waitTag(when(name){"editor"->"note-editor";"checklist"->"checklist-editor";else->pagePrefix+name})
        // Keep actual route evidence even if a geometry assertion fails. The
        // assertion still fails the test after saving the unedited frame.
        val geometry=runCatching { referenceGeometry(name) }
        val instr=InstrumentationRegistry.getInstrumentation()
        val ui=instr.uiAutomation
        val dir=File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(dir.exists()||dir.mkdirs())
        fun hierarchy():String? {
            val root=ui.rootInActiveWindow ?: return null
            if(root.packageName?.toString()!=instr.targetContext.packageName) return null
            val lines=mutableListOf<String>()
            fun visit(node:android.view.accessibility.AccessibilityNodeInfo) {
                if(node.isVisibleToUser) {
                    val bounds=android.graphics.Rect().also(node::getBoundsInScreen)
                    lines.add("${node.text?.toString().orEmpty()} | ${node.contentDescription?.toString().orEmpty()} | $bounds")
                }
                for(i in 0 until node.childCount) node.getChild(i)?.let(::visit)
            }
            visit(root)
            return lines.joinToString("\n").takeIf { labels->distinctive.all { labels.contains(it,ignoreCase=true) } }
        }
        fun signature(bmp:Bitmap):List<Int> {
            // Ignore volatile system clock/navigation chrome. The app's actual
            // central pixels must agree across two separately presented frames.
            val out=ArrayList<Int>()
            for(y in 12..88 step 2) for(x in 6..94 step 3)
                out.add(bmp.getPixel((bmp.width-1)*x/100,(bmp.height-1)*y/100))
            return out
        }
        var previous:List<Int>?=null
        val deadline=SystemClock.uptimeMillis()+18_000
        while(SystemClock.uptimeMillis()<deadline) {
            screen.waitForIdle()
            SystemClock.sleep(220)
            val before=hierarchy() ?: continue
            val raw=ui.takeScreenshot() ?: continue
            val bmp=if(raw.config==Bitmap.Config.HARDWARE)
                requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false)).also {raw.recycle()} else raw
            try {
                val pixels=signature(bmp)
                val after=hierarchy()
                if(previous==pixels && after==before) {
                    File(dir,"$prefix-$name.png").outputStream().use {
                        check(bmp.compress(Bitmap.CompressFormat.PNG,100,it))
                    }
                    val geometryEvidence=geometry.fold({it},{"geometry_failure="+it.message})
                    File(dir,"$prefix-$name.txt").writeText("route=$name\nframes=2\n$geometryEvidence\n$after")
                    geometry.getOrThrow()
                    return
                }
                previous=if(after==before)pixels else null
            } finally {bmp.recycle()}
        }
        // Diagnostics only: preserve the actual foreground window even if
        // Android put a device/system dialog over the app. Never write these
        // under the verified screenshot/receipt names.
        runCatching{
            val root=ui.rootInActiveWindow
            val lines=mutableListOf("diagnostic_only=true","route=$name","rootPackage="+root?.packageName,
                "geometry="+geometry.fold({it},{"failed: "+it.message}))
            fun collect(node:android.view.accessibility.AccessibilityNodeInfo,depth:Int){
                if(depth>8||lines.size>=180)return
                if(node.isVisibleToUser){
                    val bounds=android.graphics.Rect().also(node::getBoundsInScreen)
                    lines.add("${node.className}: ${node.text?.toString().orEmpty()} | ${node.contentDescription?.toString().orEmpty()} | $bounds")
                }
                for(i in 0 until node.childCount)node.getChild(i)?.let{collect(it,depth+1)}
            }
            root?.let{collect(it,0)}
            File(dir,"$prefix-$name-failure.txt").writeText(lines.joinToString("\n"))
            ui.takeScreenshot()?.let{raw->
                val bmp=if(raw.config==Bitmap.Config.HARDWARE)raw.copy(Bitmap.Config.ARGB_8888,false) else raw
                try{if(bmp!=null)File(dir,"$prefix-$name-failure.png").outputStream().use{bmp.compress(Bitmap.CompressFormat.PNG,100,it)}}
                finally{if(bmp!==raw)bmp?.recycle();raw.recycle()}
            }
        }
        error("No stable actual $name page with the expected accessibility content")
    }

    private fun awaitPersisted(check:(NotebookSnapshot)->Boolean) {
        screen.waitUntil(15_000) {
            var ready=false
            screen.activityRule.scenario.onActivity { activity->
                val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                ready=!model.busy && model.readable && check(model.snapshot()) &&
                    runCatching {check(Notebook(activity.filesDir.toPath().resolve("notes-v1.json")).snapshot())}.getOrDefault(false)
            }
            ready
        }
    }
    private fun fillEditor(title:String,body:String,art:Int?=null) {
        screen.waitUntil(15_000){screen.onAllNodesWithTag("editor-title").fetchSemanticsNodes().isNotEmpty()}
        screen.onNodeWithTag("editor-title").performTextInput(title)
        screen.onNodeWithTag("editor-body").performTextInput(body)
        if(art!=null){
            tap("editor-more");tap("editor-art");tap("editor-art-"+art)
        }
        tap("editor-save")
        awaitPersisted {it.notes.any {n->n.title==title && n.body==body && (art==null||n.artIndex==art)}}
    }
    private fun addNote(title:String,body:String,art:Int?=null) {
        screen.waitUntil(20_000) {
            screen.onAllNodes(hasContentDescription("New Note") and hasClickAction() and isEnabled()).fetchSemanticsNodes().size==1
        }
        screen.onNodeWithContentDescription("New Note").performClick()
        fillEditor(title,body,art)
    }
    private fun createTag(name:String,color:Int) {
        tap("add-tag")
        text("tag-name",name)
        tap("tag-color-"+color)
        tap("save-tag")
        awaitPersisted {it.tags.any {tag->tag.name==name && tag.color==color}}
    }

    /** Enter normal text, then use the real selection, slash palette and task rows.
     * Return the actual task row and committed canonical text for the toggle round-trip. */
    @OptIn(ExperimentalTestApi::class)
    private fun createResearchFixture(referenceTitle:String):Pair<Int,String>{
        val prose=listOf("Overview","A detailed study of rule-based translation approaches, open resources and evaluation methods.","Key Focus",
            "Analyse existing rule-based and hybrid translation systems.","Curate high-quality bilingual resources and dictionaries.",
            "Design an efficient, offline-first translation pipeline.","Define evaluation metrics and test sets for accuracy and coverage.","Current Progress").joinToString("\n")
        screen.onNodeWithContentDescription("New Note").performClick()
        text("editor-title",referenceTitle);text("editor-body",prose)
        val bodyField=screen.onNodeWithTag("editor-body")
        fun select(a:Int,b:Int){bodyField.performTextInputSelection(androidx.compose.ui.text.TextRange(a,b))}
        for(heading in listOf("Overview","Key Focus","Current Progress")){
            val start=prose.indexOf(heading);select(start,start+heading.length);command("heading-2")
        }
        select(prose.indexOf("Analyse existing"),prose.indexOf("\nCurrent Progress"));command("bullet")
        command("insert-checklist");waitTag("checklist-editor")
        val tasks=listOf("Resource collection and initial cleaning.","Bilingual dictionary integration.","Translation pipeline refinement.","Evaluation on representative test sets.")
        tasks.forEach{newTask(it)}
        for(task in tasks.take(2))tap("checklist-toggle-"+taskIndex(task))
        val pending=taskIndex(tasks[2])
        screen.onNodeWithTag("checklist-task-"+taskIndex(tasks.last())).performTextInputSelection(androidx.compose.ui.text.TextRange(tasks.last().length))
        command("insert-paragraph")
        val paragraph="checklist-paragraph-"+(taskIndex(tasks.last())+1)
        val quote="Next: run a controlled evaluation and compare results."
        text(paragraph,quote)
        screen.onNodeWithTag(paragraph).performTextInputSelection(androidx.compose.ui.text.TextRange(0,quote.length))
        command("quote");tap("editor-save")
        awaitPersisted{it.notes.any{n->n.title==referenceTitle&&n.rich&&n.checklist&&n.runs.any{r->r.key=="quote"}&&n.runs.any{r->r.key=="list"}}}
        val saved=Notebook(InstrumentationRegistry.getInstrumentation().targetContext.filesDir.toPath().resolve("notes-v1.json")).snapshot().notes.single{it.title==referenceTitle}
        return pending to saved.body
    }

    @Test fun sixRealExpandedReferenceRoutes() {
        val (pending,body)=createResearchFixture(title)
        addNote("Translation Resources","Collected bilingual dictionaries and reference material.")
        addNote("Translation Evaluation","Draft evaluation plan and test notes.")
        // Persist a customized folder through the new real form.
        tap("tab-folders")
        screen.onNodeWithContentDescription("Create folder").performClick()
        capture("create-folder","Create Folder","Folder Name","Folder Colour")
        text("create-folder-name","Archive research")
        tap("folder-color-3");tap("folder-icon-2");tap("folder-cover-1")
        text("create-folder-description","A real research folder")
        tap("save-folder")
        awaitPersisted {snap->snap.folders.any {f->f.name=="Archive research" && f.color==3 && f.icon==2 && f.cover==1 && f.description=="A real research folder"}}
        screen.waitUntil(20_000){screen.onAllNodesWithContentDescription("Folder Archive research, 0 notes").fetchSemanticsNodes().isNotEmpty()}
        tap("tab-notes")

        screen.onNodeWithContentDescription("Search notes").performClick()
        waitTag("expanded-search")
        text("search-input","Translation")
        tap("search-submit")
        awaitPersisted {it.recentSearches.firstOrNull()=="Translation"}
        tap("search-filter-folders")
        screen.onNodeWithText("No matching results.").assertExists()
        tap("search-filter-notes")
        screen.onNodeWithText(title).assertExists()
        tap("search-filter-all")
        capture("search","Search","Results",title)
        tapText(title)
        waitTag("expanded-detail")
        awaitPersisted {it.notes.any {n->n.title==title && (n.viewed ?: 0L)>0L}}
        tap("detail-favorite")
        awaitPersisted {it.notes.any {n->n.title==title && n.favorite}}
        tap("detail-options");tap("detail-pin")
        awaitPersisted {it.notes.any {n->n.title==title && n.favorite && n.pinned}}
        capture("detail",title,"Attachments")
        tap("detail-check-"+pending)
        awaitPersisted {it.notes.any {n->n.title==title && n.body.contains("- [x] Translation pipeline refinement.")}}
        tap("detail-check-"+pending)
        awaitPersisted {it.notes.any {n->n.title==title && n.body==body}}
        // Tags & Collections operates on real persistent tags, not illustrative counts.
        tap("tab-tags")
        waitTag("expanded-tags")
        for((index,name) in listOf("Work","Study","Project","Idea","Research","Meeting","Personal").withIndex())createTag(name,index)
        capture("tags","Tags & Smart Collections","Research","Today","Favorites")
        tap("tab-notes")
        screen.onNodeWithContentDescription("Search notes").performClick()
        waitTag("expanded-search")
        screen.onNodeWithTag("search-input").performTextReplacement("Translation")
        tap("search-submit")
        tapText(title)
        awaitPersisted {it.notes.any {n->n.title==title}}
        tap("detail-tags")
        tap("note-tag-Research");tap("note-tag-Study")
        tap("save-note-tags")
        awaitPersisted {snap->snap.notes.any {n->n.title==title && snap.tags.filter {t->t.name=="Research"||t.name=="Study"}.all {t->t.id in n.tags}}}
        tap("tab-tags")
        tap("manage-collections");tap("add-collection")
        text("collection-name","Research Desk")
        tap("collection-tag-Research");tap("collection-tag-Study")
        tap("collection-require-all")
        tap("save-collection")
        awaitPersisted {it.collections.any {c->c.name=="Research Desk" && c.requireAll && c.tagIds.size==2}}
        tapText("Research Desk")
        capture("collection","Research Desk","Notes in this Collection",title)
        tap("collection-grid");screen.onNodeWithContentDescription("List view").performClick()
        tap("collection-filter");text("collection-filter-input","nonmatching")
        screen.onNodeWithText("No notes in this collection yet.").assertExists()
        screen.onNodeWithTag("collection-filter-input").performTextReplacement("")
        tap("collection-filter")
        tap("collection-sort");tapText("Title")
        tap("collection-add-note")
        fillEditor("Collection memo","A saved note created inside its collection.")
        awaitPersisted {snap->
            val c=snap.collections.first {it.name=="Research Desk"}
            collectionNotes(snap,c.id).any{it.title=="Collection memo"}
        }
        tapText("Edit Collection")
        tap("collection-has-attachments");tap("save-collection")
        awaitPersisted {snap->val c=snap.collections.first{it.name=="Research Desk"};c.hasAttachments && collectionNotes(snap,c.id).isEmpty()}
        tap("collection-add-note")
        fillEditor("Attachment memo","A note waiting for a real attachment.")
        waitTag("expanded-detail");waitTag("detail-add-attachment")
        tap("expanded-back")
        tapText("Edit Collection");tap("collection-has-attachments");tap("save-collection")
        awaitPersisted {snap->val c=snap.collections.first {it.name=="Research Desk"};!c.hasAttachments && collectionNotes(snap,c.id).any{it.title=="Attachment memo"}}
        tap("tab-tags")
        tap("collection-favorites")
        capture("favorites","Pinned & Favorite Notes",title)
        tap("favorites-filter-pinned")
        screen.onNodeWithText(title).assertExists()
        tap("favorites-filter-favorites")
        screen.onNodeWithText(title).assertExists()
        tap("favorite-add")
        fillEditor("Favorite memo","A real note made in Favorites.")
        awaitPersisted {it.notes.any {n->n.title=="Favorite memo" && n.favorite}}
        tap("tab-tags")
        val instr=InstrumentationRegistry.getInstrumentation()
        val snapshot=Notebook(instr.targetContext.filesDir.toPath().resolve("notes-v1.json")).snapshot()
        val study=snapshot.tags.first{it.name=="Study"}.id
        tap("manage-tags");tap("edit-tag-"+study)
        screen.onNodeWithTag("tag-name").performTextReplacement("Study plan")
        tap("save-tag")
        awaitPersisted {it.tags.any {t->t.id==study && t.name=="Study plan"}}
        tap("manage-tags");tap("delete-tag-"+study);tap("confirm-delete-tag")
        awaitPersisted {snap->snap.tags.none{it.id==study} && snap.notes.none{study in it.tags} &&
            snap.collections.none{study in it.tagIds} && snap.notes.any{it.title==title}}
    }

    private fun awaitDraft(check:(Draft)->Boolean) {
        screen.waitUntil(15_000) {
            var ready=false
            screen.activityRule.scenario.onActivity { activity->
                val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                ready=!model.busy&&model.draft?.let(check)==true
            }
            ready
        }
    }
    private fun dismissNativeKeyboardIfShown(){
        var visible=false
        screen.activityRule.scenario.onActivity { activity ->
            if(android.os.Build.VERSION.SDK_INT>=30)visible=activity.window.decorView.rootWindowInsets?.isVisible(android.view.WindowInsets.Type.ime())==true
        }
        if(visible){
            // Real system Back while IME is shown; not an app-level BackHandler call.
            val ui=InstrumentationRegistry.getInstrumentation().uiAutomation
            ui.executeShellCommand("input keyevent 4").close()
            screen.waitUntil(5_000){
                var hidden=false
                screen.activityRule.scenario.onActivity { activity ->
                    hidden=android.os.Build.VERSION.SDK_INT<30||activity.window.decorView.rootWindowInsets?.isVisible(android.view.WindowInsets.Type.ime())!=true
                };hidden
            }
        }
    }
    private fun taskIndex(task:String):Int {
        var index=-1
        screen.activityRule.scenario.onActivity { activity->
            val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
            index=model.draft?.body?.split('\n')?.indexOfFirst{it.contains(task)}?:-1
        }
        check(index>=0) {"Missing actual task "+task}
        return index
    }
    /** CI invokes this method once per route on a fresh disposable notebook.
     * A failure on one route cannot prevent the other reference entry captures. */
    @OptIn(ExperimentalTestApi::class)
    @Test fun independentReferenceEntry() {
        val route=InstrumentationRegistry.getArguments().getString("notesRoute") ?: "search"
        val fixture="Reference entry note"
        when(route) {
            "editor" -> {
                screen.onNodeWithContentDescription("New Note").performTouchInput {click()}
                waitTag("note-editor")
                capture(route,"Grapsee Notes","Title","Save","Insert or format","Body",prefix="notes-entry")
                text("editor-title","Durable editor audit")
                val plain="Write selected text **literal** বাংলা 👋"
                val formatted=plain+" deep"
                text("editor-body",plain)
                screen.onNodeWithTag("editor-body").performTextInputSelection(androidx.compose.ui.text.TextRange(6,14))
                tap("editor-format-bold")
                awaitDraft {it.rich&&it.body==plain&&it.runs.any{r->r.key=="bold"&&r.start==6&&r.end==14}}
                // Inspect the actual display layout, not just expected model flags.
                screen.onNodeWithTag("editor-body").performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult){get->
                    val layout=mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
                    check(get(layout)&&layout.first().layoutInput.text.let{t->t.text==plain&&t.spanStyles.any{it.start==6&&it.end==14&&it.item.fontWeight==androidx.compose.ui.text.font.FontWeight.Bold}})
                }
                tap("editor-undo");awaitDraft {it.body==plain&&it.runs.none{r->r.key=="bold"}}
                tap("editor-redo");awaitDraft {it.body==plain&&it.runs.any{r->r.key=="bold"&&r.start==6}}
                val field=screen.onNodeWithTag("editor-body")
                field.performTextInputSelection(androidx.compose.ui.text.TextRange(plain.length))
                field.performTextInput(" /italic");tap("editor-command-italic")
                field.performTextInput("deep")
                awaitDraft {it.body==formatted&&it.runs.any{r->r.key=="italic"&&r.end==formatted.length}}
                tap("editor-more");tap("editor-favorite");awaitDraft {it.favorite}
                tap("editor-more");tap("editor-save-draft")
                screen.waitUntil(15_000){screen.onAllNodesWithTag("note-editor").fetchSemanticsNodes().isEmpty()}
                awaitPersisted {snap->snap.notes.none{it.title=="Durable editor audit"}}
                screen.activityRule.scenario.recreate()
                screen.waitUntil(15_000){
                    screen.onAllNodesWithTag("editor-resume-draft").fetchSemanticsNodes().isNotEmpty() ||
                    screen.onAllNodesWithContentDescription("New Note").fetchSemanticsNodes().isNotEmpty()
                }
                if(screen.onAllNodesWithTag("editor-resume-draft").fetchSemanticsNodes().isEmpty()){
                    screen.onNodeWithContentDescription("New Note").performTouchInput {click()}
                }
                tap("editor-resume-draft")
                waitTag("note-editor")
                awaitDraft {it.title=="Durable editor audit"&&it.body==formatted&&it.favorite&&it.runs.any{r->r.key=="bold"&&r.start==6&&r.end==14}&&it.runs.any{r->r.key=="italic"&&r.end==formatted.length}}
                tap("editor-save")
                awaitPersisted {snap->snap.notes.count{it.title=="Durable editor audit"&&it.body==formatted&&it.favorite&&it.runs.any{r->r.key=="bold"&&r.start==6&&r.end==14}&&it.runs.any{r->r.key=="italic"&&r.end==formatted.length}}==1}
                tapText("Durable editor audit");tap("detail-edit")
                waitTag("note-editor")
                screen.onNodeWithTag("editor-title").assertTextContains("Durable editor audit")
                awaitDraft {it.body==formatted&&it.favorite&&it.runs.any{r->r.key=="bold"&&r.start==6&&r.end==14}&&it.runs.any{r->r.key=="italic"&&r.end==formatted.length}}
                tap("editor-back")
                waitTag("expanded-detail")
            }
            "checklist" -> {
                val instr=InstrumentationRegistry.getInstrumentation()
                val dark=(instr.targetContext.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK)==android.content.res.Configuration.UI_MODE_NIGHT_YES
                if(!dark){
                    tap("tab-tags");createTag("Planning",0);tap("tab-notes")
                }
                tap("home-checklist");waitTag("checklist-editor")
                val title=if(dark)"Reading & Study Plan" else "Project Planning"
                val tasks=if(dark)listOf("Read Chapter 4: Language and Meaning","Take notes and highlight key ideas","Review new vocabulary (20 words)","Complete the practice exercises","Summarise the chapter in my own words","Add important points to the main notes")
                    else listOf("Finalize the app design","Implement the note editor","Integrate cloud sync","Prepare the test build","Review and fix feedback","Publish the release")
                text("editor-title",title)
                if(!dark){
                    tap("editor-folder");tap("editor-folder-work")
                    tap("editor-more");tap("editor-tags")
                    val tag=Notebook(instr.targetContext.filesDir.toPath().resolve("notes-v1.json")).snapshot().tags.single{it.name=="Planning"}
                    tap("editor-tag-"+tag.id)
                    screen.onNodeWithText("Done").performTouchInput {click()}
                    text("checklist-intro","Key tasks for the next release.")
                }
                for(task in tasks){
                    newTask(task)
                    awaitDraft {it.body.contains(task)}
                }
                val checked=if(dark)tasks[1] else tasks[0]
                val i=taskIndex(checked)
                tap("checklist-toggle-"+i)
                awaitDraft {it.body.lines().any{line->line.contains(checked)&&line.contains("[x]",true)}}
                dismissNativeKeyboardIfShown()
                waitTag("checklist-editor")
                capture(route,"Checklist",title,tasks.first(),tasks.last(),prefix="notes-entry")
                // Both the visible drag handle and accessible move action share
                // the same canonical task-order mutation. Check saved order.
                val moved=tasks.last()
                tap("checklist-reorder-"+taskIndex(moved));tap("checklist-move-up")
                awaitDraft {it.body.indexOf(moved)<it.body.indexOf(tasks[tasks.size-2])}
                val grip=screen.onNodeWithTag("checklist-reorder-"+taskIndex(moved))
                grip.performTouchInput {
                    down(center);advanceEventTime(700)
                    moveBy(androidx.compose.ui.geometry.Offset(0f,-20f));advanceEventTime(120)
                    moveBy(androidx.compose.ui.geometry.Offset(0f,-115f));up()
                }
                awaitDraft {it.body.indexOf(moved)<it.body.indexOf(tasks[tasks.size-3])}
                tap("editor-save")
                awaitPersisted {snap->snap.notes.any{n->n.title==title&&n.checklist&&n.body.indexOf(moved)<n.body.indexOf(tasks[tasks.size-2])&&n.body.lines().any{line->line.contains(checked)&&line.contains("[x]",true)}}}
                tapText(title);tap("detail-edit")
                waitTag("checklist-editor")
                awaitDraft {it.checklist&&it.body.lines().any{line->line.contains(checked)&&line.contains("[x]",true)}}
                screen.onNodeWithTag("checklist-toggle-"+taskIndex(checked)).assertIsSelected()
                tap("editor-back")
            }
            "create-folder" -> {
                tap("tab-folders")
                screen.onNodeWithContentDescription("Create folder").performTouchInput {click()}
                capture(route,"Create Folder","Folder Name","Cover Artwork",prefix="notes-entry")
            }
            "search" -> {
                // Populate the real three-card reference layout through the
                // normal editor and record all four actual history searches.
                addNote("Ideas & Experiments","A space for raw ideas and early concepts.",8)
                addNote("Meeting Notes","Key takeaways and action items.",1)
                addNote("Product Roadmap","Next milestones, priorities and key tasks.",0)
                screen.onNodeWithContentDescription("Search notes").performTouchInput {click()}
                waitTag("search-input")
                for(term in listOf("project","ideas","meeting","roadmap")) {
                    screen.onNodeWithTag("search-input").performTextReplacement(term)
                    tap("search-submit")
                    awaitPersisted {it.recentSearches.firstOrNull()==term}
                }
                screen.onNodeWithTag("search-input").performTextReplacement("")
                tap("search-submit")
                capture(route,"Search","Results (3)","roadmap","meeting","ideas","project","Product Roadmap","Meeting Notes","Ideas & Experiments",prefix="notes-entry")
                screen.onNodeWithTag("search-input").performTextReplacement("Personal")
                tap("search-submit");tap("search-filter-folders")
                tap("search-folder-personal")
                screen.onNodeWithTag("folders-heading").assertTextContains("Personal")
                screen.onNodeWithContentDescription("Back").performTouchInput {click()}
                waitTag("expanded-search")
                screen.onNodeWithTag("search-input").assertTextContains("Personal")
                screen.onNodeWithTag("search-filter-folders").assertIsSelected()
                tap("search-clear-history")
                awaitPersisted {it.recentSearches.isEmpty()}
                screen.onNodeWithTag("search-input").assertTextContains("Personal")
            }
            "tags" -> {
                tap("tab-tags")
                for((name,color) in listOf("Work" to 0,"Study" to 2,"Project" to 3,"Idea" to 4,"Research" to 5,"Meeting" to 2,"Personal" to 1))createTag(name,color)
                val app=InstrumentationRegistry.getInstrumentation().targetContext
                val work=Notebook(app.filesDir.toPath().resolve("notes-v1.json")).snapshot().tags.single{it.name=="Work"}
                tap("tag-chip-"+work.id);waitTag("expanded-collection");tap("expanded-back");waitTag("expanded-tags")
                screen.onNodeWithTag("tag-chip-"+work.id).assertIsSelected()
                capture(route,"Tags & Smart Collections","My Tags","Research","Personal","Today","Favorites",prefix="notes-entry")
            }
            "collection" -> {
                // Real custom collection, its actual description and tag
                // rule, with notes created through the collection's own Plus.
                tap("tab-tags")
                createTag("Research",0);createTag("Reference",1)
                tap("manage-collections");tap("add-collection")
                text("collection-name","Research Desk")
                text("collection-description","A focused collection for your research notes, references and materials.")
                tap("collection-tag-Research");tap("collection-tag-Reference")
                tap("save-collection")
                awaitPersisted {it.collections.any {c->c.name=="Research Desk"&&c.tagIds.size==2&&!c.requireAll}}
                tapText("Research Desk")
                for((name,body,art) in listOf(
                    Triple("Evaluation Plan","Metrics, test sets and comparison results.",3),
                    Triple("Dataset & Sources","Curated list of datasets, dictionaries and open resources.",2),
                    Triple("Bengali Morphology Notes","Morphological patterns, inflections and examples.",1),
                    Triple("Translation Engine Research","Notes on rule-based approaches, resources and evaluation methods.",0)
                )) {
                    tap("collection-add-note");fillEditor(name,body,art)
                    awaitPersisted {snap->collectionNotes(snap,snap.collections.single{it.name=="Research Desk"}.id).any{it.title==name}}
                }
                capture(route,"Research Desk","Matching Rules","Notes in this Collection","Translation Engine Research","Bengali Morphology Notes","Dataset & Sources","Evaluation Plan",prefix="notes-entry")
            }
            "favorites" -> {
                val marks=listOf(
                    Triple("Ideas & Experiments","A space for raw ideas and early concepts.",false),
                    Triple("Reading List","Books I want to read this year.",false),
                    Triple("Travel Ideas","Places to visit, routes and things to experience.",false),
                    Triple("Learning Plan","Study goals, practice schedule and progress notes.",true),
                    Triple("Research References","Collected sources, papers and key readings.",true),
                    Triple("Product Roadmap","Next milestones, priorities and key tasks.",true))
                val fixtureArt=listOf(9,6,5,4,2,0)
                for((index,mark) in marks.withIndex()){
                    val (name,body,pin)=mark
                    addNote(name,body,fixtureArt[index]);tapText(name)
                    awaitPersisted {it.notes.any{n->n.title==name&&(n.viewed?:0L)>0L}}
                    if(pin){tap("detail-options");tap("detail-pin")}else tap("detail-favorite")
                    awaitPersisted {it.notes.any{n->n.title==name&&(if(pin)n.pinned else n.favorite)}}
                    tap("tab-notes")
                }
                tap("tab-more");tap("more-favorites")
                capture(route,"Pinned & Favorite Notes","Pinned Notes","Favorite Notes","Product Roadmap","Research References","Learning Plan","Travel Ideas","Reading List","Ideas & Experiments",prefix="notes-entry")
                tap("favorites-filter-pinned")
                screen.onNodeWithTag("favorites-filter-pinned").assertIsSelected()
                screen.onNodeWithText("Product Roadmap").assertExists()
                screen.onNodeWithText("Travel Ideas").assertExists()
                tap("favorites-filter-favorites")
                screen.onNodeWithTag("favorites-filter-favorites").assertIsSelected()
                screen.onNodeWithText("Product Roadmap").assertDoesNotExist()
                screen.onNodeWithText("Travel Ideas").assertExists()
                tap("favorites-filter-all")
                screen.onNodeWithTag("favorites-filter-all").assertIsSelected()
                screen.onNodeWithText("Product Roadmap").assertExists()
                screen.onNodeWithText("Travel Ideas").assertExists()
            }
            "detail" -> {
                val referenceTitle="Translation Engine Research"
                tap("tab-tags")
                createTag("Research",0);createTag("Translation",1)
                tap("tab-notes")
                val (pending,_)=createResearchFixture(referenceTitle)
                tapText(referenceTitle);awaitPersisted {it.notes.any{n->n.title==referenceTitle&&(n.viewed?:0L)>0L}}
                tap("detail-tags");tap("note-tag-Research");tap("note-tag-Translation");tap("save-note-tags")
                awaitPersisted {snap->snap.notes.any{n->n.title==referenceTitle&&n.tags.size==2}}
                tap("detail-favorite");awaitPersisted {it.notes.any{n->n.title==referenceTitle&&n.favorite}}
                capture(route,referenceTitle,"Research","Translation","Overview","Key Focus","Current Progress",prefix="notes-entry")
                // Native checkbox targets must remain accessible below the
                // fold on compact phones and actually persist their change.
                tap("detail-check-"+pending)
                awaitPersisted {it.notes.any{n->n.title==referenceTitle && n.body.contains("- [x] Translation pipeline refinement.")}}
                tap("detail-check-"+pending)
                awaitPersisted {it.notes.any{n->n.title==referenceTitle && n.body.contains("- [ ] Translation pipeline refinement.")}}
            }
            "more" -> {
                tap("tab-more")
                waitTag("expanded-more")
                screen.onNodeWithTag("tab-more").assertIsSelected()
                SystemClock.sleep(900)
                waitTag("expanded-more")
                screen.activityRule.scenario.recreate()
                waitTag("expanded-more")
                screen.onNodeWithTag("tab-more").assertIsSelected()
                tap("tab-more")
                waitTag("expanded-more")
                capture(route,"More","Your notebook","Pinned & Favorite Notes",prefix="notes-entry")
                tap("more-favorites");waitTag("expanded-favorites")
                tap("expanded-back");waitTag("expanded-more")
                tap("more-search");waitTag("expanded-search")
                tap("expanded-back");waitTag("expanded-more")
                tap("more-create-folder");waitTag("expanded-create-folder")
                tap("expanded-back");waitTag("expanded-more")
                tap("more-tags");waitTag("expanded-tags")
                tap("expanded-back");waitTag("expanded-more")
                tap("more-archive");waitTag("expanded-collection")
                tap("expanded-back");waitTag("expanded-more")
                tap("more-folders")
                screen.onNodeWithTag("folders-heading").assertTextContains("Folders")
                screen.onNodeWithContentDescription("Folder Personal, 0 notes").performTouchInput {click()}
                screen.onNodeWithTag("folders-heading").assertTextContains("Personal")
                screen.onNodeWithContentDescription("Back").performTouchInput {click()}
                screen.onNodeWithTag("folders-heading").assertTextContains("Folders")
                screen.onNodeWithContentDescription("Back").performTouchInput {click()}
                waitTag("expanded-more")
                tap("more-new-note");fillEditor("More note","Created using More, not redirected to Notes.")
                waitTag("expanded-more")
                tap("tab-tags");waitTag("expanded-tags");screen.onNodeWithTag("tab-tags").assertIsSelected()
                tap("tab-folders");screen.onNodeWithTag("tab-folders").assertIsSelected()
                screen.onNodeWithContentDescription("Folder Personal, 0 notes").performTouchInput {click()}
                screen.onNodeWithContentDescription("Create note").performTouchInput {click()}
                fillEditor("Personal route note","Created using the actual folder context.")
                awaitPersisted {snap->snap.notes.any{n->n.title=="Personal route note"&&n.folderId=="personal"}}
                tap("tab-notes")
                tap("home-checklist")
                waitTag("checklist-editor")
                text("editor-title","Checklist route note")
                newTask("Real checklist task")
                tap("editor-save")
                awaitPersisted {it.notes.any{n->n.title=="Checklist route note"&&n.checklist&&n.body.contains("- [ ] Real checklist task")}}
            }
            else -> error("Unknown independently requested test route $route")
        }
    }

    @Test fun nativeArchiveRestoreAndDeleteFromDetail() {
        val original="Detail lifecycle audit"
        addNote(original,"Real note created through the editor.")
        tapText(original)
        waitTag("expanded-detail")
        var identity=""
        awaitPersisted {snap->snap.notes.any {n->if(n.title==original && (n.viewed?:0L)>0L){identity=n.id;true}else false}}
        tap("detail-options");tap("detail-archive")
        awaitPersisted {it.notes.any{n->n.id==identity&&n.archived}}
        waitTag("expanded-detail")
        tap("tab-notes")
        screen.onNodeWithText(original).assertDoesNotExist()
        tap("tab-more");tap("more-archive");tapText(original)
        waitTag("expanded-detail")
        tap("detail-options");tap("detail-restore")
        awaitPersisted {it.notes.any{n->n.id==identity&&!n.archived}}
        waitTag("expanded-detail")
        tap("expanded-back")
        waitTag("expanded-collection")
        screen.onNodeWithText(original).assertDoesNotExist()
        tap("tab-notes");tapText(original)
        tap("detail-options");tap("detail-delete")
        screen.onNodeWithText("Cancel").performTouchInput {click()}
        waitTag("expanded-detail")
        awaitPersisted {it.notes.any{n->n.id==identity}}
        tap("detail-options");tap("detail-delete");tap("confirm-delete-note")
        awaitPersisted {it.notes.none{n->n.id==identity}}
        screen.waitUntil(10_000){screen.onAllNodesWithTag("expanded-detail").fetchSemanticsNodes().isEmpty()}
        screen.onNodeWithText(original).assertDoesNotExist()
    }

    @Test fun nativeAttachmentSelectionAndUnlink() {
        org.junit.Assume.assumeTrue(android.os.Build.VERSION.SDK_INT>=29)
        val instr=InstrumentationRegistry.getInstrumentation()
        val resolver=instr.targetContext.contentResolver
        val fileName="notes-attachment-"+java.util.UUID.randomUUID()+".txt"
        val contents="Synthetic Notes attachment created by the native test."
        val values=android.content.ContentValues().apply {
            put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME,fileName)
            put(android.provider.MediaStore.MediaColumns.MIME_TYPE,"text/plain")
            put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH,android.os.Environment.DIRECTORY_DOWNLOADS)
            put(android.provider.MediaStore.MediaColumns.IS_PENDING,1)
        }
        val media=requireNotNull(resolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI,values))
        try {
            requireNotNull(resolver.openOutputStream(media)).use {it.write(contents.toByteArray())}
            resolver.update(media,android.content.ContentValues().apply {put(android.provider.MediaStore.MediaColumns.IS_PENDING,0)},null,null)
            val noteTitle="Attachment audit"
            screen.onNodeWithContentDescription("New Note").performTouchInput {click()}
            waitTag("note-editor")
            text("editor-title",noteTitle)
            text("editor-body","Actual draft file picker and unlink audit")
            // The actual new editor stages the chosen file before committing
            // any note. Creating a fake note just to attach is not necessary.
            command("insert-attachment")
            val ui=instr.uiAutomation
            fun clickLabel(match:(String)->Boolean):Boolean {
                val root=ui.rootInActiveWindow ?: return false
                if(root.packageName?.toString()==instr.targetContext.packageName)return false
                fun visit(node:android.view.accessibility.AccessibilityNodeInfo):Boolean {
                    if(node.isVisibleToUser && listOfNotNull(node.text?.toString(),node.contentDescription?.toString()).any(match)){
                        var current:android.view.accessibility.AccessibilityNodeInfo?=node
                        repeat(5) {
                            val target=current
                            if(target!=null) {
                                if(target.isClickable && target.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK))return true
                                current=target.parent
                            }
                        }
                    }
                    for(i in 0 until node.childCount)if(node.getChild(i)?.let(::visit)==true)return true
                    return false
                }
                return visit(root)
            }
            var selected=false
            var drawerOpened=false
            val deadline=SystemClock.uptimeMillis()+25_000
            while(SystemClock.uptimeMillis()<deadline && !selected) {
                selected=clickLabel{it.contains(fileName)}
                if(!selected) {
                    if(!drawerOpened)drawerOpened=clickLabel {it.equals("Show roots",true)||it.equals("Open navigation drawer",true)}
                    else clickLabel{it.equals("Downloads",true)}
                    SystemClock.sleep(650)
                }
            }
            check(selected) {"Actual Android Files picker did not expose the test document"}
            awaitDraft {it.attachments.any{a->a.name==fileName}}
            awaitPersisted {it.notes.none{n->n.title==noteTitle}}
            tap("editor-save")
            awaitPersisted {it.notes.any{n->n.title==noteTitle&&n.attachments.any{a->a.name==fileName}}}
            tapText(noteTitle);waitTag("expanded-detail")
            val snap=Notebook(instr.targetContext.filesDir.toPath().resolve("notes-v1.json")).snapshot()
            val attachment=snap.notes.single{it.title==noteTitle}.attachments.single{it.name==fileName}
            // Verify the actual persisted document grant leads to the exact selected bytes.
            val loaded=requireNotNull(resolver.openInputStream(android.net.Uri.parse(attachment.uri))).use{it.bufferedReader().readText()}
            check(loaded==contents)
            screen.onNodeWithTag("expanded-heading").performScrollTo()
            capture("detail",noteTitle,fileName,prefix="notes-attachment")
            tap("detail-attachment-remove-"+attachment.id)
            tap("confirm-remove-attachment")
            awaitPersisted {it.notes.any{n->n.title==noteTitle&&n.attachments.isEmpty()}}
            // Unlink must not delete the original external document.
            check(requireNotNull(resolver.openInputStream(media)).use{it.bufferedReader().readText()}==contents)
        } finally {
            resolver.delete(media,null,null)
        }
    }
}
