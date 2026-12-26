package com.grapsee.notes

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class NotesJourneyTest {
    @get:Rule val screen = createAndroidComposeRule<NotesActivity>()

    @Test fun createFindEditDiscardAndDeleteSyntheticNote() {
        val title = "Garden list ${UUID.randomUUID()}"
        fun waitText(text: String) = screen.waitUntil(10_000) {
            screen.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
        }
        waitText("New Note")
        screen.onNodeWithContentDescription("New Note").performClick()
        screen.onNodeWithText("Title").performTextInput(title)
        screen.onNodeWithText("Body").performTextInput("Fictional seed packet")
        screen.onNodeWithText("Save").performScrollTo().performClick()
        waitText(title)
        screen.onNodeWithContentDescription("Search notes").performClick()
        screen.onNodeWithText("Search notes").performTextInput(title)
        screen.onNode(hasText(title) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText("Body").performTextReplacement("Discard this change")
        screen.onNodeWithText("Cancel").performScrollTo().performClick()
        screen.onNodeWithText("Discard").performClick()
        screen.onNode(hasText(title) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText("Fictional seed packet").assertExists()
        screen.onNodeWithText("Delete note").performScrollTo().performClick()
        screen.onNodeWithText("Keep editing").performClick()
        screen.onNodeWithText("Delete note").performScrollTo().performClick()
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching notes.")
    }
    @Test fun duplicateTitleSearchKeepsQueryAndProtectsMatchingDraft() {
        val same = "Duplicate title ${UUID.randomUUID()}"
        val bengali = "বসন্তের মেঘ ☁️"
        val other = "Different fictional body ${UUID.randomUUID()}"
        fun waitText(value:String) = screen.waitUntil(10_000) {
            screen.onAllNodesWithText(value).fetchSemanticsNodes().isNotEmpty()
        }
        fun add(body:String) {
            waitText("New Note")
            screen.onNodeWithContentDescription("New Note").performClick()
            screen.onNodeWithText("Title").performTextInput(same)
            screen.onNodeWithText("Body").performTextInput(body)
            screen.onNodeWithText("Save").performScrollTo().performClick()
            waitText(same)
        }
        add(bengali)
        add(other)
        screen.onNodeWithContentDescription("Search notes").performClick()
        screen.onNodeWithText("Search notes").performTextInput("বসন্ত")
        screen.onNode(hasText(same) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText(bengali).assertExists()
        screen.activityRule.scenario.onActivity{it.onBackPressedDispatcher.onBackPressed()}
        screen.onNodeWithText("বসন্ত").assertExists()
        screen.onNode(hasText(same) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText("Body").performTextReplacement("Updated fictional content")
        screen.onNodeWithText("Updated fictional content").assertExists()
        screen.waitForIdle()
        screen.activityRule.scenario.onActivity{it.onBackPressedDispatcher.onBackPressed()}
        waitText("Keep editing")
        screen.onNodeWithText("Keep editing").performClick()
        screen.onNodeWithText("Updated fictional content").assertExists()
        screen.onNodeWithText("Save").performScrollTo().performClick()
        waitText("No matching notes.")
        screen.onNodeWithText("বসন্ত").assertExists()
        screen.onNodeWithText("Search notes").performTextReplacement(other)
        screen.onNode(hasText(same) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText(other).assertExists()
        screen.onNodeWithText("Delete note").performScrollTo().performClick()
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching notes.")
        screen.onNodeWithText("Search notes").performTextReplacement("Updated fictional content")
        screen.onNode(hasText(same) and hasClickAction() and !hasSetTextAction()).performClick()
        screen.onNodeWithText("Delete note").performScrollTo().performClick()
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching notes.")
    }
    /** Screenshot only on a fresh disposable emulator. No seeded production mode. */
    @Test fun testHomeReferenceLayout() {
        org.junit.Assume.assumeTrue(android.os.Build.FINGERPRINT.contains("generic") ||
            android.os.Build.MODEL.contains("sdk_gphone"))
        val runner=androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
        val folder=java.io.File(requireNotNull(runner.targetContext.getExternalFilesDir(null)), "notes-evidence")
        check(folder.exists() || folder.mkdirs())
        fun capture(name:String) {
            // Wait for the normal Home route, Compose idle AND a presented native
            // window. The rejected baseline caught an editor frame mid-save.
            screen.onNodeWithContentDescription("New Note").assertIsDisplayed()
            screen.onNodeWithText("Recent Notes").assertIsDisplayed()
            screen.waitForIdle()
            runner.uiAutomation.waitForIdle(300,5000)
            val bitmap=requireNotNull(runner.uiAutomation.takeScreenshot())
            java.io.File(folder,name+".png").outputStream().use {
                check(bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it))
            }
            bitmap.recycle()
        }
        screen.waitUntil(10_000){screen.onAllNodesWithText("No notes yet").fetchSemanticsNodes().isNotEmpty()}
        screen.onNodeWithText("Product Roadmap").assertDoesNotExist()
        screen.onNodeWithText("Meeting Notes").assertDoesNotExist()
        screen.onNodeWithText("Ideas & Experiments").assertDoesNotExist()
        // The compact empty row is an actual create operation, not a decorative fake note.
        screen.onNodeWithContentDescription("Create your first note").performClick()
        screen.onNodeWithText("Title").assertExists()
        screen.onNodeWithText("Cancel").performScrollTo().performClick()
        screen.waitUntil(10_000){screen.onAllNodesWithText("No notes yet").fetchSemanticsNodes().isNotEmpty()}
        capture("notes-home-empty")
        val emptyQuickTop=screen.onNodeWithText("Quick Access").fetchSemanticsNode().boundsInRoot.top
        fun add(title:String,body:String) {
            screen.onNodeWithContentDescription("New Note").performClick()
            screen.onNodeWithText("Title").performTextInput(title)
            screen.onNodeWithText("Body").performTextInput(body)
            screen.onNodeWithText("Save").performScrollTo().performClick()
            val realRow=hasText(title) and hasClickAction() and !hasSetTextAction()
            screen.waitUntil(10_000){
                screen.onAllNodesWithContentDescription("New Note").fetchSemanticsNodes().isNotEmpty() &&
                    screen.onAllNodes(realRow).fetchSemanticsNodes().isNotEmpty()
            }
            screen.onNode(realRow).assertIsDisplayed()
        }
        add("Ideas & Experiments","A space for raw ideas and early concepts.")
        add("Meeting Notes","Key takeaways and action items.")
        add("Product Roadmap","Next milestones, priorities and key tasks.")
        listOf("Product Roadmap","Meeting Notes","Ideas & Experiments").forEach { title ->
            screen.onNode(hasText(title) and hasClickAction() and !hasSetTextAction()).assertIsDisplayed()
        }
        screen.waitForIdle()
        val populatedQuickTop=screen.onNodeWithText("Quick Access").fetchSemanticsNode().boundsInRoot.top
        org.junit.Assert.assertEquals("Quick Access must stay registered with the same illustration on a fitting handset",
            emptyQuickTop,populatedQuickTop,2f)
        // Populated evidence is captured by the runner after a genuine cold
        // normal-launcher relaunch. The UIAutomation screenshot can lag Compose
        // semantics during asynchronous Save; the assertions above stay intact.
    }
    /**
     * Compose semantics can commit before the compositor presents a new window.
     * Identify the live page through Android's accessibility service, then match
     * actual rendered folder art in the captured pixels. Never save a Home frame
     * just because the intended route was correct in memory.
     */
    private fun captureFolders() {
        val instr=androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
        val ui=instr.uiAutomation
        val names=listOf("Personal","Work","Study","Projects","Ideas","Reading")
        val labels=names.map { "Folder $it, 0 notes" }
        val dark=instr.targetContext.resources.configuration.uiMode and
            android.content.res.Configuration.UI_MODE_NIGHT_MASK == android.content.res.Configuration.UI_MODE_NIGHT_YES
        val art=if(dark) listOf(R.drawable.dark_folder_0,R.drawable.dark_folder_1,R.drawable.dark_folder_2,
            R.drawable.dark_folder_3,R.drawable.dark_folder_4,R.drawable.dark_folder_5) else listOf(
            R.drawable.light_folder_0,R.drawable.light_folder_1,R.drawable.light_folder_2,
            R.drawable.light_folder_3,R.drawable.light_folder_4,R.drawable.light_folder_5)
        val templates=art.map { android.graphics.BitmapFactory.decodeResource(instr.targetContext.resources,it) }
        fun bounds():List<android.graphics.Rect>? {
            val root=ui.rootInActiveWindow ?: return null
            if(root.packageName?.toString()!=instr.targetContext.packageName) return null
            val found=mutableMapOf<String,android.graphics.Rect>()
            var title=false;var home=false
            fun visit(node:android.view.accessibility.AccessibilityNodeInfo) {
                val words=listOfNotNull(node.text?.toString(),node.contentDescription?.toString())
                if(node.isVisibleToUser) {
                    if("Folders" in words) title=true
                    if(words.any { it in listOf("New Note","Quick Access","Recent Notes","No notes yet") }) home=true
                    labels.firstOrNull { label->words.any { it.contains(label) } }?.let { label->
                        found[label]=android.graphics.Rect().also(node::getBoundsInScreen)
                    }
                }
                for(i in 0 until node.childCount) node.getChild(i)?.let(::visit)
            }
            visit(root)
            if(!title || home || !labels.all { found[it]?.isEmpty==false }) return null
            return labels.map {found.getValue(it)}
        }
        fun maxArtError(frame:android.graphics.Bitmap,rows:List<android.graphics.Rect>):Int {
            val scale=frame.width/934f
            return templates.mapIndexed { i,img->
                val row=rows[i];var minimum=255
                for(dy in -2..2) for(dx in -2..2) {
                    var error=0;var channels=0
                    for(y in 8 until img.height-5 step 8) for(x in 8 until img.width-5 step 8) {
                        val target=img.getPixel(x,y)
                        if(android.graphics.Color.alpha(target)<248) continue
                        val xx=(row.left+((if(dark)36 else 38)+x+0.5f)*scale).toInt()+dx
                        val yy=(row.exactCenterY()+(y-img.height/2f+0.5f+(if(dark)5 else 0))*scale).toInt()+dy
                        if(xx !in 0 until frame.width || yy !in 0 until frame.height) continue
                        val actual=frame.getPixel(xx,yy)
                        for(shift in listOf(0,8,16)) {
                            error+=kotlin.math.abs(((actual ushr shift) and 255)-((target ushr shift) and 255));channels++
                        }
                    }
                    if(channels>=60) minimum=minOf(minimum,error/channels)
                }
                minimum
            }.maxOrNull() ?: 255
        }
        try {
            val dir=java.io.File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
            check(dir.exists()||dir.mkdirs())
            val deadline=android.os.SystemClock.uptimeMillis()+18_000
            var stable=0;var last:List<android.graphics.Rect>?=null;var artError=255
            while(android.os.SystemClock.uptimeMillis()<deadline) {
                screen.waitForIdle()
                android.os.SystemClock.sleep(180)
                val before=bounds() ?: continue
                val raw=ui.takeScreenshot() ?: continue
                val bmp=if(raw.config==android.graphics.Bitmap.Config.HARDWARE) {
                    requireNotNull(raw.copy(android.graphics.Bitmap.Config.ARGB_8888,false)).also {raw.recycle()}
                } else raw
                try {
                    artError=maxArtError(bmp,before)
                    val after=bounds()
                    if(artError<=22 && before==after) {
                        stable=if(last==before) stable+1 else 1
                        last=before
                        if(stable>=2) {
                            java.io.File(dir,"notes-folders-reference.png").outputStream().use {
                                check(bmp.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it))
                            }
                            java.io.File(dir,"notes-folders-reference.txt").writeText(
                                "theme="+(if(dark)"dark" else "light")+"\npage=Folders\n"+
                                "no_home=true\nconfirmed_frames=$stable\nworst_icon_channel_mae=$artError\n"+
                                labels.zip(before).joinToString("\n") { (label,b)->"$label | ${b.flattenToString()}" })
                            return
                        }
                    } else { stable=0;last=null }
                } finally {bmp.recycle()}
            }
            error("No stable rendered Folders window with all six actual folder illustrations; worst icon error=$artError")
        } finally {templates.forEach {it.recycle()} }
    }

    @Test fun testFoldersReferenceAndPersistence() {
        screen.waitUntil(10_000){screen.onAllNodesWithContentDescription("New Note").fetchSemanticsNodes().isNotEmpty()}
        screen.onNodeWithTag("tab-folders").performClick()
        screen.onNodeWithContentDescription("Folder Personal, 0 notes").assertExists()
        screen.onNodeWithContentDescription("Folder Reading, 0 notes").assertExists()
        captureFolders()
        screen.onNodeWithContentDescription("Folder Personal, 0 notes").performScrollTo().performClick()
        screen.onNodeWithContentDescription("Create note").performClick()
        screen.onNodeWithText("Title").performTextInput("Synthetic folder note")
        screen.onNodeWithText("Save").performScrollTo().performClick()
        screen.waitUntil(10_000){screen.onAllNodesWithContentDescription("Synthetic folder note").fetchSemanticsNodes().isNotEmpty()}
        screen.onNodeWithContentDescription("Back").performClick()
        screen.onNodeWithContentDescription("Folder Personal, 1 note").assertExists()
        screen.onNodeWithContentDescription("Create folder").performClick()
        screen.onNodeWithText("Folder name").performTextInput("Research")
        screen.onNodeWithText("Create").performClick()
        screen.waitUntil(10_000){screen.onAllNodesWithContentDescription("Folder Research, 0 notes").fetchSemanticsNodes().isNotEmpty()}
    }

}
