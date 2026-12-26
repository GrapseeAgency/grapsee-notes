package com.grapsee.notes

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.compose.ui.test.*
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.unit.sp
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
        val unmerged=tag=="editor-save"
        if(unmerged)screen.waitUntil(20_000){screen.onAllNodesWithTag(tag,useUnmergedTree=true).fetchSemanticsNodes().size==1}
        else waitTag(tag)
        val element=screen.onNodeWithTag(tag,useUnmergedTree=unmerged)
        if(unmerged)element.assertIsEnabled()
        if(runCatching {element.assertIsDisplayed()}.isFailure)element.performScrollTo()
        element.performTouchInput { click() }
        if(tag=="search-submit"||tag.startsWith("search-filter-"))waitTag("search-results-ready")
        if(tag=="collection-filter"||tag=="collection-grid"||tag=="collection-list")waitTag("collection-results-ready")
    }
    private fun text(tag:String,value:String) {
        waitTag(tag)
        val element=screen.onNodeWithTag(tag)
        if(runCatching {element.assertIsDisplayed()}.isFailure)element.performScrollTo()
        element.performTextInput(value)
        if(tag=="collection-filter-input")waitTag("collection-results-ready")
    }
    private fun command(id:String){
        tap("editor-insert");text("editor-command-query",id);tap("editor-command-"+id)
    }
    private fun choosePersonalization(tag:String){
        waitTag("note-choice-list")
        val list=screen.onNodeWithTag("note-choice-list")
        list.performScrollToNode(hasTestTag(tag))
        tap(tag)
    }
    private fun newTask(value:String){
        val node=screen.onNodeWithContentDescription("New checklist item")
        if(runCatching {node.assertIsDisplayed()}.isFailure)node.performScrollTo()
        node.performTextInput(value)
        awaitDraft {d->draftChecklistLines(d.body).any{it.second.text==value}}
    }
    private fun tapText(value:String) {
        val row=hasText(value) and hasClickAction() and !hasSetTextAction()
        if(screen.onAllNodes(row).fetchSemanticsNodes().isEmpty()){
            // Lazy cards deliberately do not exist in semantics until visible.
            // Use the actual native collection/search/favorites scroll action,
            // never bypass navigation with a model mutation or fake fixture.
            val lazy=(hasTestTag("expanded-search") or hasTestTag("expanded-collection") or hasTestTag("expanded-favorites")) and
                SemanticsMatcher.keyIsDefined(androidx.compose.ui.semantics.SemanticsActions.ScrollToIndex)
            val candidates=screen.onAllNodes(lazy).fetchSemanticsNodes()
            if(candidates.size==1)runCatching{screen.onNode(lazy).performScrollToNode(row)}
        }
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
            val dock=rect("editor-direct-personalization")
            val cover=rect("editor-direct-cover");val theme=rect("editor-direct-theme");val templates=rect("editor-direct-templates")
            // Owner explicitly requested these three visible note-level
            // actions. Preserve writing-first toolbar absence, but require
            // the actual personalization dock between the header and title.
            check(save.bottom<=dock.top+2f&&dock.bottom<=title.top&&title.top-dock.bottom in 0f..90f&&title.left in 30f..125f){"$page direct dock/title registration: $dock $title"}
            check(cover.right<=theme.left+1f&&theme.right<=templates.left+1f&&cover.left>=dock.left&&templates.right<=dock.right+1f){"$page direct actions overlap or leave viewport"}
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
            tap("editor-more");tap("editor-art");choosePersonalization("editor-art-"+art);tap("editor-art-apply")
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
        val bulletStart=prose.indexOf("Analyse existing");val bulletEnd=prose.indexOf("\nCurrent Progress")
        select(bulletStart,bulletEnd);command("bullet")
        // The old receipt showed only the final bullet despite four selected
        // lines. Require the actual style to cover all selected paragraphs.
        awaitDraft{d->(bulletStart until bulletEnd).all{pos->d.runs.any{it.key=="list"&&it.value=="bullet"&&pos in it.start until it.end}}}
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
        val folderSave=screen.onNodeWithTag("save-folder")
        folderSave.assertIsDisplayed().assertIsEnabled().performTouchInput{click()}
        screen.onNodeWithTag("folder-save-feedback").assertTextEquals("Enter a folder name to save.")
        screen.onNodeWithTag("create-folder-name").assertIsFocused()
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
        screen.onNodeWithTag("favorite-add-glyph",useUnmergedTree=true).assertIsDisplayed()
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
        try{
            screen.waitUntil(15_000) {
                var ready=false
                screen.activityRule.scenario.onActivity { activity->
                    val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                    ready=!model.busy&&model.draft?.let(check)==true
                }
                ready
            }
        }catch(failure:androidx.compose.ui.test.ComposeTimeoutException){
            // Fresh synthetic test fixtures only. Capture the live draft
            // before ActivityScenario tears down and the launcher replaces it.
            runCatching{
                var actual="No live draft"
                screen.activityRule.scenario.onActivity {activity->
                    val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                    actual=model.draft?.let{d->"busy="+model.busy+"\nbody="+d.body+"\nruns="+d.runs}?:actual
                }
                val dir=File(requireNotNull(InstrumentationRegistry.getInstrumentation().targetContext.getExternalFilesDir(null)),"notes-evidence")
                dir.mkdirs();File(dir,"native-draft-timeout.txt").writeText(actual)
            }
            throw failure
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

    /** The model-only tests prove the math; this native journey exercises the
     * real selection, rich insertion, keyboard-space and displayed span. */
    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeRepeatedTextSelectionAndWritingViewport(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        text("editor-title","Native selection audit")
        val body=screen.onNodeWithTag("editor-body")
        body.performTextInput("aaaa")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(1,2))
        tap("editor-format-bold")
        awaitDraft{it.runs.any{r->r.key=="bold"&&r.start==1&&r.end==2}}
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(2))
        // Choose active bold again at a caret to turn it off for newly typed text.
        command("bold")
        body.performTextInput("a")
        awaitDraft{it.body=="aaaaa"&&it.runs.singleOrNull{r->r.key=="bold"}?.let{r->r.start==1&&r.end==2}==true}
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0))
        command("italic")
        body.performTextInput("a")
        awaitDraft{it.body=="aaaaaa"&&it.runs.any{r->r.key=="italic"&&r.start==0&&r.end==1}
            &&it.runs.any{r->r.key=="bold"&&r.start==2&&r.end==3}}
        body.performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult){get->
            val layout=mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
            check(get(layout)&&layout.first().layoutInput.text.let{anno->
                anno.text=="aaaaaa"&&anno.spanStyles.any{it.start==0&&it.end==1&&it.item.fontStyle==androidx.compose.ui.text.font.FontStyle.Italic}
            })
        }
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(6))
        body.performTextInput(" /underline")
        waitTag("editor-command-menu")
        val viewport=screen.onNodeWithTag("editor-writing-viewport").fetchSemanticsNode().boundsInRoot
        val picker=screen.onNodeWithTag("editor-command-menu").fetchSemanticsNode().boundsInRoot
        check(viewport.bottom<=picker.top+1f){"Slash menu covered writing area: $viewport and $picker"}
        tap("editor-command-underline")
        body.performTextInput("done")
        awaitDraft{it.body=="aaaaaa done"&&it.runs.any{r->r.key=="underline"&&r.start==7&&r.end==11}}
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeLinkPromptIndentAndCodeBlockPersistActualFormatting(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        text("editor-title","Rich block audit")
        val body=screen.onNodeWithTag("editor-body")
        val plain="A link\nCode one\nCode two"
        body.performTextInput(plain)
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0,6))
        command("link")
        text("editor-link-url","javascript:alert(1)")
        screen.onNodeWithTag("editor-link-apply").assertIsNotEnabled()
        tap("editor-link-cancel")
        awaitDraft{it.body==plain&&it.runs.none{r->r.key=="link"}}
        screen.waitUntil(10_000){
            body.fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.TextSelectionRange]==androidx.compose.ui.text.TextRange(0,6)
        }
        body.assertIsFocused()
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0,6))
        command("link")
        text("editor-link-url","https://example.com/docs")
        tap("editor-link-apply")
        awaitDraft{it.body==plain&&it.runs.any{r->r.key=="link"&&r.start==0&&r.end==6&&r.value=="https://example.com/docs"}}
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(7,plain.length))
        command("code-block")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(7,plain.length))
        command("indent-2")
        awaitDraft{it.body==plain&&it.runs.any{r->r.key=="code-block"&&r.start==7&&r.end==plain.length}
            &&it.runs.any{r->r.key=="indent"&&r.value=="2"}}
        body.performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult){get->
            val layouts=mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
            check(get(layouts)&&layouts.first().layoutInput.text.let{anno->
                anno.text==plain&&anno.spanStyles.any{it.item.fontFamily==androidx.compose.ui.text.font.FontFamily.Monospace}
                    &&anno.getStringAnnotations("rich-link",0,6).singleOrNull()?.item=="https://example.com/docs"
                    &&anno.paragraphStyles.any{it.item.textIndent?.firstLine==46.sp&&it.item.textIndent?.restLine==46.sp}
            })
        }
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(7,plain.length))
        command("indent-reset")
        awaitDraft{it.runs.none{r->r.key=="indent"}&&it.runs.any{r->r.key=="code-block"}}
        tap("editor-save")
        awaitPersisted{it.notes.any{n->n.title=="Rich block audit"&&n.body==plain&&n.runs.any{r->r.key=="code-block"}&&n.runs.any{r->r.key=="link"}}}
        tapText("Rich block audit");tap("detail-edit")
        awaitDraft{it.body==plain&&it.runs.any{r->r.key=="code-block"}&&it.runs.any{r->r.key=="link"}}
        // No browser launch/network is necessary to prove durable style payload.
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeChecklistIntroductionBlankTaskRemovalAndFocusContinuation(){
        tap("home-checklist")
        waitTag("checklist-editor")
        text("editor-title","Editable blank tasks")
        if(screen.onAllNodesWithTag("checklist-intro").fetchSemanticsNodes().isEmpty()){
            tap("editor-more");tap("checklist-edit-intro")
        }
        val intro=screen.onNodeWithTag("checklist-intro")
        intro.performTextInput("A")
        awaitDraft{it.body.startsWith("A\n")}
        intro.assertIsFocused()
        intro.performTextInput("BC")
        awaitDraft{it.body.startsWith("ABC\n")}
        intro.assertIsFocused()
        val next=screen.onNodeWithContentDescription("New checklist item")
        next.performTextInput("First\n\nThird")
        awaitDraft{it.body.contains("- [ ] First\n- [ ] \n- [ ] Third")}
        val blank=taskIndex("First")+1
        tap("checklist-reorder-"+blank)
        for(id in listOf("checklist-move-up","checklist-move-down","checklist-remove")){
            screen.onNodeWithTag("editor-action-icon-"+id,useUnmergedTree=true).assertIsDisplayed()
        }
        screen.onNodeWithTag("checklist-remove").assertIsEnabled()
        tap("checklist-remove")
        awaitDraft{it.body.contains("- [ ] First\n- [ ] Third")}
        val checked=taskIndex("Third")
        tap("checklist-toggle-"+checked)
        screen.onNodeWithTag("checklist-task-"+checked).performTextReplacement("")
        awaitDraft{draftChecklistLines(it.body).any{(_,task)->task.checked&&task.text.isEmpty()}}
        screen.onNodeWithTag("checklist-toggle-"+checked).assertIsSelected()
        screen.onNodeWithTag("checklist-add").assertExists()
        tap("checklist-reorder-"+checked);tap("checklist-remove")
        awaitDraft{draftChecklistLines(it.body).none{(_,task)->task.checked&&task.text.isEmpty()}}
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeStructuralSlashUndoAndRealListCalloutContinuation(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        text("editor-title","Block continuation audit")
        val body=screen.onNodeWithTag("editor-body")
        body.performTextInput("Before /checklist")
        tap("editor-command-insert-checklist")
        waitTag("checklist-editor")
        awaitDraft{it.checklist&&it.body.startsWith("Before ")&&!it.body.contains("/checklist")}
        screen.onNodeWithContentDescription("New checklist item").assertIsFocused()
        tap("editor-undo")
        waitTag("note-editor")
        awaitDraft{!it.checklist&&it.body=="Before /checklist"}
        body.assertIsFocused()
        screen.waitUntil(5_000){
            body.fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.TextSelectionRange]==androidx.compose.ui.text.TextRange("Before /checklist".length)
        }
        body.performTextReplacement("First")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(5))
        command("numbered")
        body.performTextInput("\n")
        body.performTextInput("Second")
        awaitDraft{it.body=="First\nSecond"&&it.runs.any{r->r.key=="list"&&r.start==0&&r.end>=12}}
        body.performTextInput("\n")
        awaitDraft{it.body=="First\nSecond\n"}
        body.performTextInput("\n")
        awaitDraft{it.body=="First\nSecond\n"}
        body.performTextInput("plain")
        awaitDraft{it.body=="First\nSecond\nplain"&&it.runs.none{r->r.key=="list"&&r.end>13}}
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(13,18))
        command("callout")
        awaitDraft{it.runs.any{r->r.key=="callout"&&r.start==13&&r.end==18}}
        body.performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult){get->
            val layouts=mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
            check(get(layouts)&&layouts.first().layoutInput.text.let{anno->
                anno.text=="First\nSecond\nplain"&&anno.paragraphStyles.any{r->r.start==13&&r.item.textIndent!=null}
            })
        }
        dismissNativeKeyboardIfShown()
        val instr=InstrumentationRegistry.getInstrumentation()
        val dir=File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(dir.exists()||dir.mkdirs())
        File(dir,"native-callout-writing.png").outputStream().use{out->
            check(body.captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG,100,out))
        }
        tap("editor-save")
        awaitPersisted{it.notes.any{n->n.title=="Block continuation audit"&&n.body=="First\nSecond\nplain"&&n.runs.any{r->r.key=="callout"}}}
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeHeadingBoldReturnAndChecklistExitBecomeNormalProse(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor");text("editor-title","Normal paragraph audit")
        val body=screen.onNodeWithTag("editor-body")
        body.performTextInput("Heading")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0,7));command("heading-2")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(7));body.performTextInput("\n")
        body.performTextInput("bold words")
        awaitDraft{d->d.body=="Heading\nbold words"&&d.runs.any{it.key=="heading"&&it.start==0}&&d.runs.none{it.key=="heading"&&it.end>8}}
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(8,18));command("bold")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(18));body.performTextInput("\n")
        body.performTextInput("Normal")
        awaitDraft{d->d.body=="Heading\nbold words\nNormal"&&d.runs.any{it.key=="bold"&&it.start==8}&&d.runs.none{it.key in setOf("bold","heading")&&it.end>19}}
        tap("editor-save")
        awaitPersisted{it.notes.any{n->n.title=="Normal paragraph audit"&&n.body=="Heading\nbold words\nNormal"}}
        tap("home-checklist");waitTag("checklist-editor");text("editor-title","Actual mixed checklist audit")
        newTask("First task")
        val first=taskIndex("First task")
        val firstField=screen.onNodeWithTag("checklist-task-"+first)
        firstField.performTextInputSelection(androidx.compose.ui.text.TextRange("First task".length));firstField.performTextInput("\n")
        awaitDraft{d->d.body=="- [ ] First task\n- [ ] "&&draftChecklistLines(d.body).size==2}
        screen.waitForIdle()
        awaitDraft{d->d.body=="- [ ] First task\n- [ ] "&&draftChecklistLines(d.body).size==2}
        val second=screen.onNodeWithTag("checklist-task-"+(first+1))
        second.assertIsFocused();second.performTextInput("Second task")
        awaitDraft{d->draftChecklistLines(d.body).any{it.second.text=="Second task"}}
        second.performTextInput("\n")
        awaitDraft{d->draftChecklistLines(d.body).size==3&&draftChecklistLines(d.body).last().second.text.isEmpty()}
        val empty=screen.onNodeWithTag("checklist-task-"+(first+2))
        empty.assertIsFocused();empty.performTextInput("\n")
        awaitDraft{d->draftChecklistLines(d.body).size==2&&d.body.endsWith("\n")}
        val proseTag="checklist-paragraph-"+(first+2)
        waitTag(proseTag)
        screen.onNodeWithTag(proseTag).assertIsFocused()
        // The actual empty Return is a structural transaction; Undo and Redo
        // return to the real task/prose field, not a hidden placeholder.
        tap("editor-undo");waitTag("checklist-task-"+(first+2))
        screen.onNodeWithTag("checklist-task-"+(first+2)).assertIsFocused()
        tap("editor-redo");waitTag(proseTag)
        val prose=screen.onNodeWithTag(proseTag)
        prose.assertIsFocused();prose.performTextInput("Bold prose")
        prose.performTextInputSelection(androidx.compose.ui.text.TextRange(0,10));command("bold")
        prose.performTextInputSelection(androidx.compose.ui.text.TextRange(10));prose.performTextInput("\n");prose.performTextInput("Normal prose below")
        val expected="- [ ] First task\n- [ ] Second task\nBold prose\nNormal prose below"
        awaitDraft{d->d.body==expected&&d.runs.any{it.key=="bold"}&&d.runs.none{r->r.key=="bold"&&r.end>expected.indexOf("Normal prose below")}}
        tap("editor-save")
        awaitPersisted{it.notes.any{n->n.title=="Actual mixed checklist audit"&&n.body==expected}}
        tapText("Actual mixed checklist audit");tap("detail-edit");waitTag(proseTag)
        screen.onNodeWithTag(proseTag).assertTextContains("Normal prose below",substring=true)
    }

    /** Unedited native foreground capture, paired with the real hierarchy.
     * Style/persistence assertions are performed by the caller before capture. */
    private fun capturePersonalizedNative(name:String,route:String,vararg expected:String){
        waitTag(route)
        val instr=InstrumentationRegistry.getInstrumentation()
        val ui=instr.uiAutomation
        val dir=File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(dir.exists()||dir.mkdirs())
        fun foreground():String?{
            val root=ui.rootInActiveWindow?:return null
            if(root.packageName?.toString()!=instr.targetContext.packageName)return null
            val lines=mutableListOf("actual_native_capture=true","route=$route","package="+root.packageName)
            fun visit(node:android.view.accessibility.AccessibilityNodeInfo){
                if(node.isVisibleToUser){
                    val bounds=android.graphics.Rect().also(node::getBoundsInScreen)
                    lines.add(node.text?.toString().orEmpty()+" | "+node.contentDescription?.toString().orEmpty()+" | "+bounds)
                }
                for(i in 0 until node.childCount)node.getChild(i)?.let(::visit)
            }
            visit(root)
            return lines.joinToString("\n").takeIf{hierarchy->expected.all{hierarchy.contains(it,ignoreCase=true)}}
        }
        var previous:List<Int>?=null
        val deadline=SystemClock.uptimeMillis()+18_000
        while(SystemClock.uptimeMillis()<deadline){
            screen.waitForIdle();SystemClock.sleep(240)
            val before=foreground()
            if(before==null){previous=null;continue}
            val raw=ui.takeScreenshot()?:continue
            val bitmap=if(raw.config==Bitmap.Config.HARDWARE)requireNotNull(raw.copy(Bitmap.Config.ARGB_8888,false)).also{raw.recycle()}else raw
            try{
                val pixels=ArrayList<Int>()
                for(y in 12..88 step 2)for(x in 6..94 step 3)pixels.add(bitmap.getPixel((bitmap.width-1)*x/100,(bitmap.height-1)*y/100))
                val after=foreground()
                // The settled caret may differ at one or two sampling points;
                // a stale screen or pending transition changes many pixels.
                val same=previous?.let{prior->prior.size==pixels.size&&prior.indices.count{prior[it]!=pixels[it]}<=2}==true
                if(before==after&&same){
                    File(dir,"$name.png").outputStream().use{check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it))}
                    File(dir,"$name.txt").writeText("stable_actual_frames=2\n"+after)
                    return
                }
                previous=if(before==after)pixels else null
            }finally{bitmap.recycle()}
        }
        error("No stable actual $name frame and matching foreground hierarchy")
    }

    @OptIn(ExperimentalTestApi::class)
    private fun assertSaveHitGeometry(){
        val hit=screen.onNodeWithTag("editor-save",useUnmergedTree=true)
        val face=screen.onNodeWithTag("editor-save-face",useUnmergedTree=true)
        hit.assertIsDisplayed().assertIsEnabled()
        face.assertIsDisplayed()
        val target=hit.fetchSemanticsNode().boundsInRoot
        val visible=face.fetchSemanticsNode().boundsInRoot
        val density=InstrumentationRegistry.getInstrumentation().targetContext.resources.displayMetrics.density
        check(target.height>=48*density-.75f&&target.width>=48*density-.75f){"Actual Save target too small: "+target}
        check(visible.width/visible.height>=2.2f&&visible.height<target.height){"Save artwork must be wide and shorter than its hit target: "+visible}
        val metrics=InstrumentationRegistry.getInstrumentation().targetContext.resources.displayMetrics
        val scale=720f/metrics.widthPixels
        if(InstrumentationRegistry.getInstrumentation().targetContext.resources.configuration.fontScale<=1.15f)
            check(visible.width*scale in 155f..207f&&visible.height*scale in 43f..65f){"Actual 720-scaled Save face must be distinctly wider and shorter: "+visible+" normalized "+visible.width*scale+"x"+visible.height*scale}
        check(visible.width>=target.width-1f&&visible.left>=target.left-1f&&visible.right<=target.right+1f&&visible.top>=target.top&&visible.bottom<=target.bottom){"Save face/hit mismatch: "+visible+" / "+target}
    }
    private fun assertPublishedSaveReceipt(expected:String){
        waitTag("note-save-receipt")
        screen.onNodeWithText(expected).assertIsDisplayed()
        tap("note-save-receipt-dismiss")
    }
    private fun assertVisibleDirectPersonalization(){
        screen.onNodeWithTag("editor-direct-personalization").assertIsDisplayed()
        for(id in listOf("cover","theme","templates")){
            screen.onNodeWithTag("editor-direct-"+id).assertIsDisplayed().assertIsEnabled()
            screen.onNodeWithTag("editor-direct-icon-"+id,useUnmergedTree=true).assertIsDisplayed()
        }
    }
    @Test fun nativeBlankSaveAcknowledgesThenCommitsExactlyOneAndUnchangedSaveExits(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        assertSaveHitGeometry();assertVisibleDirectPersonalization()
        // Real physical pointer in the icon-side hit area, not semantics click.
        screen.onNodeWithTag("editor-save",useUnmergedTree=true).performTouchInput{
            click(androidx.compose.ui.geometry.Offset(width*.17f,height*.5f))
        }
        waitTag("editor-empty-save-dialog")
        screen.onNodeWithTag("editor-save-message").assertIsDisplayed().assertTextContains(noteSaveEmptyMessage)
        screen.onNodeWithText("Nothing to save yet").assertIsDisplayed()
        capturePersonalizedNative("native-save-blank-note","editor-empty-save-dialog","Nothing to save yet",noteSaveEmptyMessage)
        awaitPersisted{it.notes.isEmpty()}
        tap("editor-save-write")
        screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("editor-title").assertIsFocused()}.isSuccess}
        text("editor-title","Save action audit")
        text("editor-body","Real writing after the empty Save feedback.")
        screen.waitUntil(20_000){screen.onAllNodesWithTag("editor-save-message").fetchSemanticsNodes().isEmpty()}
        // One actual accepted rapid pair of pointer taps must publish once.
        screen.onNodeWithTag("editor-save",useUnmergedTree=true).performTouchInput{
            doubleClick(androidx.compose.ui.geometry.Offset(width*.83f,height*.5f))
        }
        awaitPersisted{it.notes.count{n->n.title=="Save action audit"&&n.body=="Real writing after the empty Save feedback."}==1}
        capturePersonalizedNative("native-save-actual-confirmation","note-save-receipt","Note saved.")
        assertPublishedSaveReceipt("Note saved.")
        tapText("Save action audit");tap("detail-edit")
        waitTag("note-editor")
        assertSaveHitGeometry();tap("editor-save")
        waitTag("expanded-detail")
        awaitPersisted{it.notes.count{n->n.title=="Save action audit"&&n.body=="Real writing after the empty Save feedback."}==1}
        assertPublishedSaveReceipt("Already saved. No changes to publish.")
    }
    @Test fun nativeChecklistSaveUsesSameWideHitTargetAndActualBlankValidation(){
        tap("home-checklist");waitTag("checklist-editor")
        assertSaveHitGeometry();assertVisibleDirectPersonalization()
        capturePersonalizedNative("native-direct-personalization-checklist","editor-direct-personalization","Cover","Theme","Templates")
        tap("editor-save");waitTag("editor-empty-save-dialog")
        screen.onNodeWithTag("editor-save-message").assertIsDisplayed().assertTextContains(noteSaveEmptyMessage)
        capturePersonalizedNative("native-save-blank-checklist","editor-empty-save-dialog","Nothing to save yet",noteSaveEmptyMessage)
        awaitPersisted{it.notes.isEmpty()}
        tap("editor-save-write")
        screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("editor-title").assertIsFocused()}.isSuccess}
        text("editor-title","Checklist Save audit");newTask("One actual task")
        assertSaveHitGeometry();tap("editor-save")
        awaitPersisted{it.notes.count{n->n.title=="Checklist Save audit"&&n.checklist&&draftChecklistLines(n.body).any{row->row.second.text=="One actual task"}}==1}
        assertPublishedSaveReceipt("Note saved.")
    }
    @Test fun nativeBlankSaveDraftKeepsRecoveryAndNoFabricatedNote(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        tap("editor-save");waitTag("editor-empty-save-dialog")
        tap("editor-save-keep-draft")
        awaitPersisted{it.notes.isEmpty()}
        assertPublishedSaveReceipt("Draft saved. Resume it from Notes.")
        val instr=InstrumentationRegistry.getInstrumentation()
        val saved=DraftFileStore(instr.targetContext.filesDir.toPath().resolve("saved-editor-draft.json")).load()
        check(saved!=null&&saved.title.isEmpty()&&saved.body.isEmpty()&&!saved.valid)
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("editor-resume-draft");tap("editor-resume-draft")
        waitTag("note-editor");awaitDraft{it.draftId==saved.draftId&&it.title.isEmpty()&&it.body.isEmpty()}
    }
    @Test fun nativeMoreAndInsertExposeRealPersonalizationIconsAndRoutes(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor");assertVisibleDirectPersonalization()
        capturePersonalizedNative("native-direct-personalization-note","editor-direct-personalization","Cover","Theme","Templates")
        // All three are physically available and navigate from ordinary entry,
        // not only through More or the slash command palette.
        tap("editor-direct-cover");waitTag("note-cover-chooser");tap("editor-art-cancel")
        tap("editor-direct-theme");waitTag("note-theme-chooser");tap("editor-theme-cancel")
        tap("editor-direct-templates");waitTag("note-template-chooser");tap("editor-template-cancel")
        tap("editor-more")
        for(id in listOf("editor-art","editor-theme","editor-templates")){
            screen.onNodeWithTag("editor-action-icon-"+id,useUnmergedTree=true).assertIsDisplayed()
        }
        capturePersonalizedNative("native-editor-more-icons","editor-art","Cover artwork","Note theme and pen","Templates")
        tap("editor-art");waitTag("note-cover-chooser");tap("editor-art-cancel")
        tap("editor-insert");waitTag("editor-command-menu")
        screen.onNodeWithTag("editor-command-preview-note-cover",useUnmergedTree=true).assertIsDisplayed()
        screen.onNodeWithTag("editor-command-preview-note-theme",useUnmergedTree=true).assertIsDisplayed()
        capturePersonalizedNative("native-add-personalization-icons","editor-command-menu","Cover artwork","Note theme & pen")
        tap("editor-command-note-theme");waitTag("note-theme-chooser");tap("editor-theme-cancel")
        tap("editor-insert");text("editor-command-query","note-cover")
        screen.onNodeWithTag("editor-command-preview-note-cover",useUnmergedTree=true).assertIsDisplayed()
        tap("editor-command-note-cover");waitTag("note-cover-chooser");tap("editor-art-cancel")
        awaitDraft{it.body.isEmpty()&&it.title.isEmpty()&&it.artIndex==null&&it.themeIndex==null}
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeSelectionToolbarReportsActualAppliedMixedAndUnstyledText(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        text("editor-title","Actual marks audit");text("editor-body","Alpha beta")
        val body=screen.onNodeWithTag("editor-body")
        fun markState(value:String){
            waitTag("editor-format-bold")
            screen.waitUntil(20_000){runCatching{
                screen.onNodeWithTag("editor-format-bold").assert(
                    SemanticsMatcher.expectValue(androidx.compose.ui.semantics.SemanticsProperties.StateDescription,value))
            }.isSuccess}
        }
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0,5))
        markState("Not applied");tap("editor-format-bold")
        awaitDraft{d->writerMarkCoverage(d.runs,0,5,"bold")==WriterMarkCoverage.All&&writerMarkCoverage(d.runs,5,d.body.length,"bold")==WriterMarkCoverage.None}
        markState("Applied");screen.onNodeWithTag("editor-format-bold").assertIsSelected()
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0,10))
        markState("Partially applied")
        tap("editor-format-bold")
        awaitDraft{d->writerMarkCoverage(d.runs,0,d.body.length,"bold")==WriterMarkCoverage.All}
        markState("Applied");tap("editor-format-bold")
        awaitDraft{d->d.body=="Alpha beta"&&d.runs.none{it.key=="bold"}}
        markState("Not applied")
        tap("editor-save")
        awaitPersisted{it.notes.any{n->n.title=="Actual marks audit"&&n.body=="Alpha beta"&&n.runs.none{r->r.key=="bold"}}}
    }
    @Test fun nativeUndoRestoresActualTitleAndClearsObsoleteBlankSaveFeedback(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor");text("editor-title","Restored actual title")
        screen.onNodeWithTag("editor-title").performTextReplacement("")
        awaitDraft{it.title.isEmpty()&&it.body.isEmpty()}
        tap("editor-save");waitTag("editor-save-message")
        screen.onNodeWithTag("editor-save-message").assertTextContains(noteSaveEmptyMessage)
        tap("editor-save-dismiss")
        tap("editor-undo")
        awaitDraft{it.title=="Restored actual title"&&it.body.isEmpty()}
        screen.waitUntil(20_000){screen.onAllNodesWithTag("editor-save-message").fetchSemanticsNodes().isEmpty()}
        tap("editor-save")
        awaitPersisted{it.notes.count{n->n.title=="Restored actual title"&&n.body.isEmpty()}==1}
    }

    @Test fun nativeCustomCoverSelectionCancelApplyPersist(){
        org.junit.Assume.assumeTrue(android.os.Build.VERSION.SDK_INT>=29)
        val instr=InstrumentationRegistry.getInstrumentation()
        val resolver=instr.targetContext.contentResolver
        val fileName="grapsee-cover-"+java.util.UUID.randomUUID()+".png"
        val values=android.content.ContentValues().apply{
            put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME,fileName)
            put(android.provider.MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH,android.os.Environment.DIRECTORY_DOWNLOADS)
            put(android.provider.MediaStore.MediaColumns.IS_PENDING,1)
        }
        val media=requireNotNull(resolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI,values))
        val left=android.graphics.Color.rgb(24,89,119)
        val right=android.graphics.Color.rgb(219,171,76)
        val noteTitle="Actual custom cover audit"
        val noteBody="The selected photo must belong to this note only."
        val ui=instr.uiAutomation
        try{
            val fixture=Bitmap.createBitmap(128,80,Bitmap.Config.ARGB_8888)
            try{
                val canvas=android.graphics.Canvas(fixture)
                val paint=android.graphics.Paint()
                paint.color=left;canvas.drawRect(0f,0f,64f,80f,paint)
                paint.color=right;canvas.drawRect(64f,0f,128f,80f,paint)
                requireNotNull(resolver.openOutputStream(media)).use{check(fixture.compress(Bitmap.CompressFormat.PNG,100,it))}
            }finally{fixture.recycle()}
            resolver.update(media,android.content.ContentValues().apply{put(android.provider.MediaStore.MediaColumns.IS_PENDING,0)},null,null)
            fun waitActualPicker(){
                val deadline=SystemClock.uptimeMillis()+20_000
                var appeared=false
                while(SystemClock.uptimeMillis()<deadline&&!appeared){
                    val root=ui.rootInActiveWindow
                    appeared=root?.packageName?.toString()?.contains("documentsui",ignoreCase=true)==true
                    if(!appeared)SystemClock.sleep(250)
                }
                check(appeared){"The actual Android Documents picker did not open"}
            }
            fun clickExternalLabel(match:(String)->Boolean):Boolean{
                val root=ui.rootInActiveWindow?:return false
                if(root.packageName?.toString()?.contains("documentsui",ignoreCase=true)!=true)return false
                fun visit(node:android.view.accessibility.AccessibilityNodeInfo):Boolean{
                    if(node.isVisibleToUser&&listOfNotNull(node.text?.toString(),node.contentDescription?.toString()).any(match)){
                        var current:android.view.accessibility.AccessibilityNodeInfo?=node
                        repeat(5){
                            val target=current
                            if(target!=null){
                                if(target.isClickable&&target.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK))return true
                                current=target.parent
                            }
                        }
                    }
                    for(i in 0 until node.childCount)if(node.getChild(i)?.let(::visit)==true)return true
                    return false
                }
                return visit(root)
            }
            fun waitImportIdle(expectCandidate:Boolean){
                screen.waitUntil(25_000){
                    var ready=false
                    screen.activityRule.scenario.onActivity{activity->
                        val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                        ready=!model.busy&&!model.customCoverImportBusy&&(model.pendingCustomCover!=null)==expectCandidate
                    }
                    ready
                }
            }
            fun pickActualFixture(){
                choosePersonalization("editor-custom-cover-import");waitActualPicker()
                val deadline=SystemClock.uptimeMillis()+25_000
                var selected=false;var drawerOpened=false
                while(SystemClock.uptimeMillis()<deadline&&!selected){
                    selected=clickExternalLabel{it.contains(fileName)}
                    if(!selected){
                        if(!drawerOpened)drawerOpened=clickExternalLabel{it.equals("Show roots",true)||it.equals("Open navigation drawer",true)}
                        else clickExternalLabel{it.equals("Downloads",true)}
                        SystemClock.sleep(550)
                    }
                }
                check(selected){"Actual image picker did not expose the synthetic photo"}
                waitTag("note-cover-chooser");waitImportIdle(true)
                val list=screen.onNodeWithTag("note-choice-list")
                list.performScrollToNode(hasTestTag("editor-custom-cover-preview"))
                screen.waitUntil(20_000){screen.onAllNodesWithTag("editor-custom-cover-image-loaded",useUnmergedTree=true).fetchSemanticsNodes().size==1}
                screen.onNodeWithTag("editor-custom-cover-image-loaded",useUnmergedTree=true).assertIsDisplayed()
            }
            screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
            waitTag("note-editor");text("editor-title",noteTitle);text("editor-body",noteBody)
            tap("editor-more");tap("editor-art");waitTag("note-cover-chooser")
            // Actual system Back cancellation must not insert or publish any cover.
            choosePersonalization("editor-custom-cover-import");waitActualPicker()
            ui.executeShellCommand("input keyevent 4").close()
            waitTag("note-cover-chooser");waitImportIdle(false)
            awaitDraft{it.title==noteTitle&&it.body==noteBody&&it.artIndex==null&&it.customCover==null&&it.attachments.isEmpty()}
            pickActualFixture()
            awaitDraft{it.customCover==null&&it.artIndex==null&&it.body==noteBody&&it.attachments.isEmpty()}
            awaitPersisted{it.notes.none{n->n.title==noteTitle}}
            capturePersonalizedNative("native-custom-cover-preview","editor-custom-cover-preview","Custom cover preview","Use cover")
            choosePersonalization("editor-art-1")
            screen.activityRule.scenario.recreate()
            waitTag("note-cover-chooser")
            screen.onNodeWithTag("note-choice-list").performScrollToNode(hasTestTag("editor-art-1"))
            screen.onNodeWithTag("editor-art-1").assertIsSelected()
            screen.onNodeWithTag("note-choice-list").performScrollToNode(hasTestTag("editor-cover-preview"))
            screen.onNodeWithTag("editor-custom-cover-preview").assertDoesNotExist()
            screen.waitUntil(20_000){screen.onAllNodesWithTag("editor-selected-cover",useUnmergedTree=true).fetchSemanticsNodes().size==1}
            tap("editor-art-cancel");waitTag("note-editor");waitImportIdle(false)
            awaitDraft{it.customCover==null&&it.artIndex==null&&it.body==noteBody}
            // Pick again, deliberate Apply (not merely selecting an image), then real Undo/Redo.
            tap("editor-more");tap("editor-art");waitTag("note-cover-chooser")
            pickActualFixture();tap("editor-art-apply");waitTag("note-editor")
            dismissNativeKeyboardIfShown()
            awaitDraft{it.customCover!=null&&it.artIndex==null&&it.body==noteBody&&it.attachments.isEmpty()}
            screen.waitUntil(20_000){screen.onAllNodesWithTag("editor-applied-cover-custom",useUnmergedTree=true).fetchSemanticsNodes().size==1}
            screen.onNodeWithTag("editor-applied-cover-custom",useUnmergedTree=true).assertIsDisplayed()
            var actual:CustomNoteCover?=null
            screen.activityRule.scenario.onActivity{activity->actual=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java].draft?.customCover}
            val chosen=checkNotNull(actual)
            val imageBytes=chosen.bytes()
            val pixels=checkNotNull(android.graphics.BitmapFactory.decodeByteArray(imageBytes,0,imageBytes.size))
            try{
                check(pixels.width==chosen.width&&pixels.height==chosen.height)
                check(kotlin.math.abs(pixels.width.toFloat()/pixels.height-1.6f)<.05f)
                fun closeColor(a:Int,b:Int)=listOf(android.graphics.Color.red(a) to android.graphics.Color.red(b),android.graphics.Color.green(a) to android.graphics.Color.green(b),android.graphics.Color.blue(a) to android.graphics.Color.blue(b)).all{(x,y)->kotlin.math.abs(x-y)<=2}
                check(closeColor(pixels.getPixel(pixels.width/4,pixels.height/2),left)&&closeColor(pixels.getPixel(pixels.width*3/4,pixels.height/2),right)){"Actual persisted photo pixels did not match the user-selected fixture"}
            }finally{pixels.recycle()}
            tap("editor-undo");awaitDraft{it.customCover==null&&it.body==noteBody}
            tap("editor-redo");awaitDraft{it.customCover==chosen&&it.artIndex==null&&it.body==noteBody}
            tap("editor-save")
            awaitPersisted{it.notes.count{n->n.title==noteTitle&&n.body==noteBody&&n.customCover==chosen&&n.artIndex==null&&n.attachments.isEmpty()}==1}
            val saved=Notebook(instr.targetContext.filesDir.toPath().resolve("notes-v1.json")).snapshot().notes.single{it.title==noteTitle}
            // Genuine applied user photo is meaningful content by itself;
            // contrast with a preset-only empty draft, which must not publish.
            screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
            waitTag("note-editor");tap("editor-save");waitTag("editor-save-message")
            tap("editor-save-add-cover");waitTag("note-cover-chooser")
            choosePersonalization("editor-art-1");tap("editor-art-apply")
            awaitDraft{it.artIndex==1&&it.customCover==null&&it.title.isBlank()&&it.body.isBlank()&&!it.valid}
            tap("editor-save");waitTag("editor-save-message")
            awaitPersisted{it.notes.count{n->n.id==saved.id}==1&&it.notes.none{n->n.id!=saved.id&&n.title.isBlank()}}
            tap("editor-save-add-cover");waitTag("note-cover-chooser")
            pickActualFixture();tap("editor-art-apply");waitTag("note-editor")
            awaitDraft{it.title.isBlank()&&it.body.isBlank()&&it.attachments.isEmpty()&&it.artIndex==null&&it.customCover==chosen&&it.valid}
            tap("editor-save")
            awaitPersisted{it.notes.count{n->n.title.isBlank()&&n.body.isBlank()&&n.customCover==chosen&&n.artIndex==null&&n.displayTitle.equals("Untitled note",true)}==1}
            // Remove only the synthetic original external file. The saved
            // private image and all actual previews must remain available.
            check(resolver.delete(media,null,null)==1)
            awaitPersisted{it.notes.any{n->n.id==saved.id&&n.customCover==chosen}}
            val homeTag="home-cover-${saved.id}-custom"
            screen.waitUntil(20_000){screen.onAllNodesWithTag(homeTag,useUnmergedTree=true).fetchSemanticsNodes().size==1}
            screen.onNodeWithTag(homeTag,useUnmergedTree=true).assertIsDisplayed()
            capturePersonalizedNative("native-custom-cover-home","home-note-"+saved.id,"Recent Notes",noteTitle)
            tapText(noteTitle);waitTag("expanded-detail")
            screen.waitUntil(20_000){screen.onAllNodesWithTag("detail-cover-art-custom",useUnmergedTree=true).fetchSemanticsNodes().size==1}
            if(runCatching{screen.onNodeWithTag("detail-cover-art-custom",useUnmergedTree=true).assertIsDisplayed()}.isFailure)screen.onNodeWithTag("detail-cover-custom",useUnmergedTree=true).performScrollTo()
            screen.onNodeWithTag("detail-cover-art-custom",useUnmergedTree=true).assertIsDisplayed()
            capturePersonalizedNative("native-custom-cover-detail","expanded-detail",noteTitle)
            tap("detail-edit");waitTag("note-editor")
            screen.waitUntil(20_000){screen.onAllNodesWithTag("editor-applied-cover-custom",useUnmergedTree=true).fetchSemanticsNodes().size==1}
            // Directly editing that actual cover is a visible action; choosing
            // a preset then Cancel must keep the saved image and exact text.
            tap("editor-applied-cover");waitTag("note-cover-chooser")
            choosePersonalization("editor-art-1");tap("editor-art-cancel")
            awaitDraft{it.customCover==chosen&&it.artIndex==null&&it.body==noteBody}
        }finally{
            resolver.delete(media,null,null)
        }
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeCoverThemeCustomPenOpeningLeadAndReopen(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        command("lead-word")
        waitTag("editor-save-message")
        screen.onNodeWithTag("editor-save-message").assertTextContains("Type a word first, then apply Opening lead.")
        awaitDraft{it.body.isEmpty()&&it.runs.none{r->r.key=="lead-word"}}
        tap("editor-save-dismiss")
        text("editor-title","Personalized note audit")
        text("editor-body","Arafat writes a new page.")
        tap("editor-more");tap("editor-art")
        waitTag("note-cover-chooser");choosePersonalization("editor-art-19")
        screen.onNodeWithTag("editor-art-19").assertIsSelected()
        screen.onNodeWithTag("note-choice-list").performScrollToNode(hasTestTag("editor-cover-preview"))
        screen.waitUntil(20_000){screen.onAllNodesWithTag("editor-selected-cover",useUnmergedTree=true).fetchSemanticsNodes().size==1}
        screen.onNodeWithTag("editor-selected-cover",useUnmergedTree=true).assertIsDisplayed()
        tap("editor-art-cancel")
        awaitDraft{it.artIndex==null}
        tap("editor-more");tap("editor-art");choosePersonalization("editor-art-19");tap("editor-art-apply")
        awaitDraft{it.artIndex==19}
        tap("editor-more");tap("editor-theme")
        waitTag("note-theme-chooser");choosePersonalization("editor-theme-choice-17")
        choosePersonalization("editor-paper-hex")
        screen.onNodeWithTag("editor-paper-hex").performTextReplacement("#FDF6EF")
        choosePersonalization("editor-pen-hex")
        screen.onNodeWithTag("editor-pen-hex").performTextReplacement("#21543A")
        tap("editor-theme-apply")
        awaitDraft{it.themeIndex==17&&it.paperColor=="#FDF6EF"&&it.penColor=="#21543A"&&it.artIndex==19}
        val body=screen.onNodeWithTag("editor-body")
        val plain="Arafat writes a new page."
        val later=plain.indexOf("page")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0));command("lead-word")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0,6));command("color-b91c1c")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(later,later+4));command("color-1d4ed8")
        fun realMarks(runs:List<RichRun>)=runs.any{r->r.key=="lead-word"&&r.start==0&&r.end==6}&&
            runs.any{r->r.key=="color"&&r.start==0&&r.end==6&&r.value=="#B91C1C"}&&
            runs.any{r->r.key=="color"&&r.start==later&&r.end==later+4&&r.value=="#1D4ED8"}&&
            runs.none{r->r.key=="color"&&r.start<later&&r.end>6}
        awaitDraft{it.body==plain&&realMarks(it.runs)}
        body.performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult){get->
            val layouts=mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
            check(get(layouts)&&layouts.first().layoutInput.let{layout->
                layout.text.text==plain&&layout.style.color==writerSpanColor("#21543A")&&
                    layout.text.spanStyles.any{r->r.start==0&&r.end==6&&r.item.fontSize.value>layout.style.fontSize.value&&r.item.color==writerSpanColor("#B91C1C")}&&
                    layout.text.spanStyles.any{r->r.start==later&&r.end==later+4&&r.item.color==writerSpanColor("#1D4ED8")}&&
                    layout.text.spanStyles.none{r->r.start<later&&r.end>6&&r.item.color!=androidx.compose.ui.graphics.Color.Unspecified}
            })
        }
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(plain.length))
        dismissNativeKeyboardIfShown()
        capturePersonalizedNative("native-personalized-writing","note-editor","Personalized note audit",plain)
        tap("editor-save")
        var noteId=""
        awaitPersisted{it.notes.any{n->
            val exact=n.title=="Personalized note audit"&&n.artIndex==19&&n.themeIndex==17&&n.paperColor=="#FDF6EF"&&n.penColor=="#21543A"&&realMarks(n.runs)
            if(exact)noteId=n.id
            exact
        }}
        val homeCover="home-cover-"+noteId+"-19"
        screen.waitUntil(20_000){screen.onAllNodesWithTag(homeCover,useUnmergedTree=true).fetchSemanticsNodes().size==1}
        screen.onNodeWithTag(homeCover,useUnmergedTree=true).assertIsDisplayed()
        tapText("Personalized note audit");waitTag("expanded-detail")
        screen.onNodeWithTag("detail-cover-19",useUnmergedTree=true).assertIsDisplayed()
        screen.waitUntil(20_000){screen.onAllNodesWithTag("detail-cover-art-19",useUnmergedTree=true).fetchSemanticsNodes().size==1}
        screen.onNodeWithTag("detail-cover-art-19",useUnmergedTree=true).assertIsDisplayed()
        screen.onNodeWithTag("detail-personalized-paper",useUnmergedTree=true).assertIsDisplayed()
        capturePersonalizedNative("native-personalized-detail","expanded-detail","Personalized note audit","Secret Garden")
        tap("detail-edit")
        awaitDraft{it.artIndex==19&&it.themeIndex==17&&it.paperColor=="#FDF6EF"&&it.penColor=="#21543A"&&realMarks(it.runs)}
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeTemplatesAreEditableAndReplacementRequiresExplicitConfirmation(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        tap("editor-more");tap("editor-templates")
        waitTag("note-template-chooser");choosePersonalization("editor-template-meeting-notes")
        tap("editor-template-back");tap("editor-template-cancel")
        awaitDraft{it.title.isEmpty()&&it.body.isEmpty()}
        tap("editor-more");tap("editor-templates");choosePersonalization("editor-template-meeting-notes")
        tap("editor-template-use")
        awaitDraft{it.title=="Meeting notes"&&it.body.contains("Purpose: ")&&it.runs.any{r->r.key=="heading"}}
        val before=screen.onNodeWithTag("editor-body")
        before.performTextInput("Real agenda")
        awaitDraft{it.body.contains("Real agenda")}
        tap("editor-more");tap("editor-templates");choosePersonalization("editor-template-packing-checklist")
        tap("editor-template-use");waitTag("editor-template-confirm-replace")
        tap("editor-template-cancel-replace")
        awaitDraft{!it.checklist&&it.body.contains("Real agenda")}
        tap("editor-template-use");tap("editor-template-confirm-replace")
        waitTag("checklist-editor")
        awaitDraft{it.checklist&&draftChecklistLines(it.body).any{(_,t)->t.text=="Documents and tickets"}}
        tap("editor-undo")
        waitTag("note-editor");awaitDraft{it.body.contains("Real agenda")&&!it.checklist}
        tap("editor-redo")
        waitTag("checklist-editor")
        var unchanged=""
        awaitDraft{if(it.checklist){unchanged=it.body;true}else false}
        tap("checklist-add");command("lead-word")
        waitTag("editor-save-message")
        screen.onNodeWithTag("editor-save-message").assertTextContains("Type a word first, then apply Opening lead.")
        awaitDraft{it.body==unchanged}
        tap("editor-save-dismiss")
        tap("editor-more");tap("editor-theme")
        waitTag("note-theme-chooser");choosePersonalization("editor-pen-hex")
        screen.onNodeWithTag("editor-pen-hex").performTextReplacement("#21543A")
        tap("editor-theme-apply")
        awaitDraft{it.checklist&&it.penColor=="#21543A"}
        val task=screen.onNodeWithTag("checklist-task-"+taskIndex("Documents and tickets"))
        task.performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult){get->
            val layouts=mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
            check(get(layouts)&&layouts.first().layoutInput.style.color==writerSpanColor("#21543A"))
        }
        tap("checklist-toggle-"+taskIndex("Documents and tickets"))
        newTask("Personal real packing item")
        dismissNativeKeyboardIfShown()
        capturePersonalizedNative("native-template-checklist","checklist-editor","Checklist","Personal real packing item")
        tap("editor-save")
        awaitPersisted{it.notes.any{n->n.checklist&&n.penColor=="#21543A"&&n.body.contains("Personal real packing item")&&draftChecklistLines(n.body).any{(_,t)->t.text=="Documents and tickets"&&t.checked}}}
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeLongDocumentTypingAndNavigationResponsiveness(){
        val instr=InstrumentationRegistry.getInstrumentation()
        val dir=File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(dir.exists()||dir.mkdirs())
        val ui=instr.uiAutomation
        fun shell(command:String):String=android.os.ParcelFileDescriptor.AutoCloseInputStream(ui.executeShellCommand(command)).bufferedReader().use{it.readText()}
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor");text("editor-title","Long native responsiveness audit")
        val body=screen.onNodeWithTag("editor-body")
        val fixture=(0 until 120).joinToString("\n"){"Paragraph "+it+" — real offline writing, বাংলা notes and materials for a longer research document."}
        body.performTextInput(fixture)
        awaitDraft{it.body==fixture}
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(0,fixture.indexOf('\n')));command("heading-2")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(fixture.indexOf("Paragraph 50"),fixture.indexOf("Paragraph 51")-1));command("bold")
        body.performTextInputSelection(androidx.compose.ui.text.TextRange(fixture.length))
        screen.waitForIdle()
        var refresh=60f
        screen.activityRule.scenario.onActivity{activity->
            @Suppress("DEPRECATION")
            refresh=activity.windowManager.defaultDisplay.refreshRate.coerceAtLeast(1f)
        }
        shell("dumpsys gfxinfo com.grapsee.notes reset")
        val measurements=mutableListOf<Long>();var expected=fixture
        val typed=listOf("a","b","c"," ","ট","ে","স","্","ট"," ","x","y","z"," ","🪶"," ","n","o","t","e"," ","a","b","c")
        val details=mutableListOf("fixture_utf16="+fixture.length,"typing_operation_count="+typed.size,
            "refresh_rate_hz="+refresh,"frame_budget_ms="+(1000.0/refresh),"timings include actual Android instrumentation input and idle wait; not device-only keystroke latency")
        try{
            for((index,ch) in typed.withIndex()){
                val start=SystemClock.elapsedRealtime()
                body.performTextInput(ch)
                expected+=ch
                awaitDraft{it.body==expected};screen.waitForIdle()
                val elapsed=SystemClock.elapsedRealtime()-start
                measurements+=elapsed;details+="typing_operation_"+index+"_ms="+elapsed
                check(elapsed<2500){"Native instrumented typing stalled for "+elapsed+" ms"}
            }
            File(dir,"native-typing-framestats.txt").writeText(shell("dumpsys gfxinfo com.grapsee.notes framestats"))
            val ordered=measurements.sorted()
            details+="typing_operation_p95_ms="+ordered[((ordered.size-1)*.95).toInt()]
            dismissNativeKeyboardIfShown()
            val start=SystemClock.elapsedRealtime()
            tap("editor-save");awaitPersisted{it.notes.any{n->n.title=="Long native responsiveness audit"&&n.body==expected}}
            details+="native_save_ms="+(SystemClock.elapsedRealtime()-start)
            tapText("Long native responsiveness audit");waitTag("expanded-detail")
            tap("tab-more");waitTag("expanded-more")
            tap("more-search");waitTag("expanded-search")
            text("search-input","Long native responsiveness audit");tap("search-submit")
            // Search history persistence changes the snapshot used by the
            // asynchronous search projection. Wait for that real receipt and
            // the corresponding projection before scrolling the actual row.
            awaitPersisted{it.recentSearches.firstOrNull()=="Long native responsiveness audit"&&it.notes.any{n->n.title=="Long native responsiveness audit"&&n.body==expected}}
            waitTag("search-results-ready")
            val exactResult=hasContentDescription("Note Long native responsiveness audit") and hasClickAction()
            val searchList=screen.onNodeWithTag("expanded-search")
            searchList.performScrollToNode(exactResult)
            screen.onNode(exactResult).assertIsDisplayed().performTouchInput{click()}
            waitTag("expanded-detail")
            // The asynchronously matched lazy list must retain an actual deep
            // result anchor when its child is popped. Create all records via
            // the same native entry point, never a synthetic model shortcut.
            tap("tab-notes")
            repeat(12){addNote("Scroll restoration $it","Native result anchor fixture $it")}
            screen.onNodeWithContentDescription("Search notes").performTouchInput{click()}
            waitTag("expanded-search");text("search-input","Scroll restoration");tap("search-submit")
            awaitPersisted{it.recentSearches.firstOrNull()=="Scroll restoration"&&it.notes.count{n->n.title.startsWith("Scroll restoration ")}==12}
            waitTag("search-results-ready")
            val rowMatch=hasContentDescription("Note Scroll restoration 0") and hasClickAction()
            val list=screen.onNodeWithTag("expanded-search")
            list.performScrollToNode(rowMatch)
            val row=screen.onNode(rowMatch);row.assertIsDisplayed()
            val anchor=row.fetchSemanticsNode().boundsInRoot.top
            check(screen.onAllNodesWithTag("search-input").fetchSemanticsNodes().isEmpty()||!screen.onNodeWithTag("search-input").isDisplayed()){"Fixture did not actually scroll away from the search header"}
            row.performTouchInput{click()};waitTag("expanded-detail");tap("expanded-back");waitTag("expanded-search")
            // Deliberately no performScrollToNode here. A visible matching
            // row at the saved rendered position proves restored navigation.
            screen.waitUntil(15_000){runCatching{row.isDisplayed()&&kotlin.math.abs(row.fetchSemanticsNode().boundsInRoot.top-anchor)<=8f}.getOrDefault(false)}
            details+="restored_search_anchor_y="+row.fetchSemanticsNode().boundsInRoot.top
            details+="passed=true"
        }finally{
            File(dir,"native-typing-interaction-times.txt").writeText(details.joinToString("\n"))
        }
    }

    /** Real rendered pixels over two expansion cycles, not a check that an
     * animation constant exists. Run this separately on a motion-enabled
     * emulator/device. Disabled system animations explicitly block this gate. */
    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeCaretHeightContractsExpandsAndRepeats(){
        check(android.animation.ValueAnimator.areAnimatorsEnabled()){
            "Native caret motion gate requires system animator duration scale enabled"
        }
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        val field=screen.onNodeWithTag("editor-body")
        val words="Caret sample "
        val instr=InstrumentationRegistry.getInstrumentation()
        val dir=File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        check(dir.exists()||dir.mkdirs())
        val receipts=mutableListOf("clock=Compose test clock; actual rendered field crops, not FPS evidence","text=$words")
        var passed=false
        try{
            // The real device/OS IME animation was still changing the writing
            // viewport during the first sample in both themes. Let the actual
            // keyboard open and the field bounds settle with the normal clock.
            field.performTouchInput{click()}
            field.performTextInput(words.dropLast(1))
            var lastBounds:androidx.compose.ui.geometry.Rect?=null
            var stableSince=0L
            screen.waitUntil(15_000){
                val bounds=field.fetchSemanticsNode().boundsInRoot
                var ime=false
                screen.activityRule.scenario.onActivity{activity->
                    ime=if(android.os.Build.VERSION.SDK_INT>=30)
                        activity.window.decorView.rootWindowInsets?.isVisible(android.view.WindowInsets.Type.ime())==true
                    else androidx.core.view.ViewCompat.getRootWindowInsets(activity.window.decorView)?.isVisible(androidx.core.view.WindowInsetsCompat.Type.ime())==true
                }
                val now=SystemClock.uptimeMillis()
                if(!ime||bounds!=lastBounds){lastBounds=bounds;stableSince=now;false}
                else now-stableSince>=400L
            }
            receipts.add("real IME visible and native viewport stable >=400 ms before sampling: $lastBounds")
            // Final ordinary typing event resets the real caret to full
            // height; still require exactly fixed geometry during all frames.
            screen.mainClock.autoAdvance=false
            field.performTextInput(words.takeLast(1))
            screen.mainClock.advanceTimeBy(32)
            screen.waitForIdle()
            val layouts=mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
            field.performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult){get->check(get(layouts))}
            val cursor=layouts.first().getCursorRect(words.length)
            val dark=(InstrumentationRegistry.getInstrumentation().targetContext.resources.configuration.uiMode and
                    android.content.res.Configuration.UI_MODE_NIGHT_MASK)==android.content.res.Configuration.UI_MODE_NIGHT_YES
            val gold=androidx.compose.ui.graphics.Color(if(dark)0xffccae68 else 0xff8c6d36)
            val anchor=field.fetchSemanticsNode().boundsInRoot
            check(lastBounds==anchor){"The final typed character changed settled native geometry: $lastBounds to $anchor"}
            receipts.add("native editor bounds=$anchor; actual text cursor=$cursor")
            data class Stem(val height:Int,val left:Int,val right:Int,val colorError:Float){
                val width get()=if(left<0)0 else right-left+1
                val center get()=if(left<0)-1f else (left+right)/2f
            }
            fun height(frame:Int,selected:Boolean=false):Stem{
                screen.waitForIdle()
                val node=field.fetchSemanticsNode()
                check(node.config[androidx.compose.ui.semantics.SemanticsProperties.EditableText].text==words)
                if(!selected){
                    check(node.config[androidx.compose.ui.semantics.SemanticsProperties.TextSelectionRange]==androidx.compose.ui.text.TextRange(words.length))
                    val bounds=node.boundsInRoot
                    check(kotlin.math.abs(bounds.left-anchor.left)<=1f&&kotlin.math.abs(bounds.top-anchor.top)<=1f&&
                        kotlin.math.abs(bounds.width-anchor.width)<=1f&&kotlin.math.abs(bounds.height-anchor.height)<=1f){
                        "Caret animation changed the native document layout: $anchor to $bounds"
                    }
                }
                val actual=field.captureToImage()
                val pixels=actual.toPixelMap()
                val x=cursor.left.toInt().coerceIn(0,pixels.width-1)
                val middle=((cursor.top+cursor.bottom)/2).toInt().coerceIn(0,pixels.height-1)
                val lo=(cursor.top-cursor.height*.3f).toInt().coerceIn(0,pixels.height-1)
                val hi=(cursor.bottom+cursor.height*.3f).toInt().coerceIn(lo,pixels.height-1)
                fun error(c:androidx.compose.ui.graphics.Color)=maxOf(
                    kotlin.math.abs(c.red-gold.red),kotlin.math.abs(c.green-gold.green),kotlin.math.abs(c.blue-gold.blue))
                fun colored(c:androidx.compose.ui.graphics.Color)=error(c)<.06f
                val columns=(x-5).coerceAtLeast(0)..(x+5).coerceAtMost(pixels.width-1)
                val measured=columns.maxOf{col->
                    var longest=0;var run=0
                    for(y in lo..hi){
                        if(colored(pixels[col,y])){run++;longest=maxOf(longest,run)}else run=0
                    }
                    longest
                }
                val centerPixels=((middle-1).coerceAtLeast(0)..(middle+1).coerceAtMost(pixels.height-1))
                    .map{y->columns.filter{col->colored(pixels[col,y])}}.maxByOrNull{it.size}.orEmpty()
                val matchError=columns.minOf{col->error(pixels[col,middle])}
                val stem=Stem(measured,centerPixels.firstOrNull()?:-1,centerPixels.lastOrNull()?:-1,matchError)
                receipts.add("sample=$frame virtualMs=${screen.mainClock.currentTime} actualUptimeMs=${SystemClock.uptimeMillis()} heightPx=${stem.height} widthPx=${stem.width} centerX=${stem.center} rgbDistance=${stem.colorError}")
                if(frame%3==0)File(dir,"caret-motion-frame-$frame.png").outputStream().use {out->
                    check(actual.asAndroidBitmap().compress(Bitmap.CompressFormat.PNG,100,out))
                }
                return stem
            }
            // During active typing the stem is taller than the standard line's
            // caret; after the idle delay, its Y dimension oscillates smoothly.
            screen.mainClock.advanceTimeBy(32)
            val tall=height(0)
            screen.mainClock.advanceTimeBy(460)
            val samples=ArrayList<Stem>()
            repeat(48){screen.mainClock.advanceTimeBy(76);samples+=height(it+1)}
            val heights=samples.map{it.height}
            val low=heights.minOrNull()?:0
            val high=heights.maxOrNull()?:0
            val ratio=if(high>0)low.toFloat()/high else 0f
            val widths=samples.map{it.width}
            val centers=samples.map{it.center}
            check(tall.height>0&&high>=tall.height*.75f&&high>=cursor.height*1.05f&&ratio in 0.14f..0.30f&&heights.distinct().size>=5){
                "No actual taller, smooth expanding caret: full=${tall.height} line=${cursor.height} ratio=$ratio sampled=$heights"
            }
            check(widths.minOrNull()!!>0&&widths.maxOrNull()!!-widths.minOrNull()!!<=1&&
                centers.maxOrNull()!!-centers.minOrNull()!!<=1f&&samples.all{it.colorError<.06f}){
                "Caret drifted sideways, changed width or flickered in color: widths=$widths centers=$centers"
            }
            // At least two genuine contractions and subsequent rises.
            val transitions=heights.zipWithNext().map{(a,b)->b-a}.filter{it!=0}
            check(transitions.zipWithNext().count{(a,b)->a<0&&b>0}>=2){
                "Caret animation did not repeat: $heights"
            }
            field.performTextInputSelection(androidx.compose.ui.text.TextRange(2,5))
            screen.mainClock.advanceTimeBy(32)
            screen.waitForIdle()
            check(field.fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.TextSelectionRange]==androidx.compose.ui.text.TextRange(2,5)){
                "Native selection is not available"
            }
            val duringSelection=height(51,selected=true).height
            receipts.add("native selection=2..5, height at prior collapsed position=$duringSelection")
            check(duringSelection<high*.4f){"Collapsed custom caret remained at its old position during selection"}
            passed=true
        }finally{
            File(dir,"caret-motion-samples.txt").writeText("passed=$passed\n"+receipts.joinToString("\n"))
            screen.mainClock.autoAdvance=true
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
