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
    private fun tapText(value:String) {
        val row=hasText(value) and hasClickAction() and !hasSetTextAction()
        screen.waitUntil(20_000){screen.onAllNodes(row).fetchSemanticsNodes().size==1}
        val element=screen.onNode(row)
        if(runCatching {element.assertIsDisplayed()}.isFailure)element.performScrollTo()
        element.performTouchInput { click() }
    }
    private fun capture(name:String,vararg distinctive:String) {
        waitTag(pagePrefix+name)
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
                    File(dir,"notes-expanded-$name.png").outputStream().use {
                        check(bmp.compress(Bitmap.CompressFormat.PNG,100,it))
                    }
                    File(dir,"notes-expanded-$name.txt").writeText("route=$name\nframes=2\n$after")
                    return
                }
                previous=if(after==before)pixels else null
            } finally {bmp.recycle()}
        }
        error("No stable actual $name page with the expected accessibility content")
    }

    private fun awaitPersisted(check:(NotebookSnapshot)->Boolean) {
        screen.waitUntil(15_000) {
            var ready=false
            screen.activityRule.scenario.onActivity { activity->
                val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                ready=!model.busy && model.readable && check(model.snapshot())
            }
            ready
        }
    }
    private fun addNote(title:String,body:String) {
        screen.waitUntil(20_000) {
            screen.onAllNodes(hasContentDescription("New Note") and hasClickAction() and isEnabled()).fetchSemanticsNodes().size==1
        }
        screen.onNodeWithContentDescription("New Note").performClick()
        screen.onNodeWithText("Title").performTextInput(title)
        screen.onNodeWithText("Body").performTextInput(body)
        screen.onNodeWithText("Save").performScrollTo().performClick()
        screen.waitUntil(20_000) {
            screen.onAllNodes(hasText(title) and hasClickAction() and !hasSetTextAction()).fetchSemanticsNodes().isNotEmpty()
        }
    }

    @Test fun sixRealExpandedReferenceRoutes() {
        addNote(title, "## Overview\nA test note about translation.\n## Key Focus\n- Inspect resources\n## Current Progress\n- [x] Prepare sample\n- [ ] Verify output\n> Next: review the results.")
        addNote("Reading List","Books to read this year")
        // Persist a customized folder through the new real form.
        tap("tab-folders")
        screen.onNodeWithContentDescription("Create folder").performClick()
        capture("create-folder","Create Folder","Folder Name","Folder Colour")
        text("create-folder-name","Archive research")
        tap("save-folder")
        screen.waitUntil(20_000){screen.onAllNodesWithContentDescription("Folder Archive research, 0 notes").fetchSemanticsNodes().isNotEmpty()}
        tap("tab-notes")

        screen.onNodeWithContentDescription("Search notes").performClick()
        waitTag("expanded-search")
        text("search-input","Translation")
        tap("search-submit")
        capture("search","Search","Results",title)
        tapText(title)
        waitTag("expanded-detail")
        tap("detail-favorite")
        screen.waitUntil(10_000){screen.onAllNodesWithContentDescription("Remove favorite").fetchSemanticsNodes().isNotEmpty()}
        tap("detail-options")
        tap("detail-pin")
        awaitPersisted { it.notes.any { n->n.title==title && n.favorite && n.pinned } }
        capture("detail",title,"Attachments")
        // Tags & Collections operates on real persistent tags.
        tap("tab-tags")
        waitTag("expanded-tags")
        tap("add-tag")
        text("tag-name","Research")
        tap("save-tag")
        awaitPersisted {it.tags.any {tag->tag.name=="Research"}}
        capture("tags","Tags & Smart Collections","Research","Today","Favorites")
        tap("tab-notes")
        screen.onNodeWithContentDescription("Search notes").performClick()
        waitTag("expanded-search")
        screen.onNodeWithTag("search-input").performTextReplacement("Translation")
        tap("search-submit")
        tapText(title)
        tap("detail-tags")
        tap("note-tag-Research")
        tap("save-note-tags")
        awaitPersisted {snap->snap.notes.any {n->n.title==title && snap.tags.any {tag->tag.name=="Research" && tag.id in n.tags}}}
        tap("tab-tags")
        tap("add-collection")
        text("collection-name","Research Desk")
        tap("collection-tag-Research")
        tap("save-collection")
        awaitPersisted {it.collections.any {c->c.name=="Research Desk"}}
        tapText("Research Desk")
        capture("collection","Research Desk","Notes in this Collection",title)
        tap("tab-tags")
        tap("collection-favorites")
        capture("favorites","Pinned & Favorite Notes",title)
    }
}
