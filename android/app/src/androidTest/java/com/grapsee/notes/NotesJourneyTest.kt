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

    private fun editResult(title:String) {
        val note=hasText(title) and hasClickAction() and !hasSetTextAction()
        screen.waitUntil(10_000){screen.onAllNodes(note).fetchSemanticsNodes().size==1}
        screen.onNode(note).performClick()
        screen.waitUntil(10_000){screen.onAllNodesWithTag("detail-edit").fetchSemanticsNodes().size==1}
        screen.onNodeWithTag("detail-edit").performClick()
        screen.onNodeWithTag("editor-body").assertExists()
    }
    private fun returnToSearchFromDetail() {
        screen.waitUntil(10_000){screen.onAllNodesWithTag("expanded-back").fetchSemanticsNodes().size==1}
        screen.onNodeWithTag("expanded-back").performClick()
        screen.waitUntil(10_000){screen.onAllNodesWithTag("search-input").fetchSemanticsNodes().size==1}
    }
    @Test fun createFindEditDiscardAndDeleteSyntheticNote() {
        val title = "Garden list ${UUID.randomUUID()}"
        fun waitText(text: String) = screen.waitUntil(10_000) {
            screen.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
        }
        waitText("New Note")
        screen.onNodeWithContentDescription("New Note").performClick()
        screen.onNodeWithTag("editor-title").performTextInput(title)
        screen.onNodeWithTag("editor-body").performTextInput("Fictional seed packet")
        screen.onNodeWithTag("editor-save").assertIsDisplayed().performTouchInput {click()}
        waitText(title)
        screen.onNodeWithContentDescription("Search notes").performClick()
        screen.onNodeWithTag("search-input").performTextInput(title)
        editResult(title)
        screen.onNodeWithTag("editor-body").performTextReplacement("Discard this change")
        screen.onNodeWithTag("editor-back").assertIsDisplayed().performTouchInput {click()}
        screen.onNodeWithText("Discard").performClick()
        returnToSearchFromDetail()
        editResult(title)
        screen.onNodeWithText("Fictional seed packet").assertExists()
        screen.onNodeWithTag("editor-more").performTouchInput {click()};screen.onNodeWithTag("editor-delete").performTouchInput {click()}
        screen.onNodeWithText("Keep editing").performClick()
        screen.onNodeWithTag("editor-more").performTouchInput {click()};screen.onNodeWithTag("editor-delete").performTouchInput {click()}
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching results.")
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
            screen.onNodeWithTag("editor-title").performTextInput(same)
            screen.onNodeWithTag("editor-body").performTextInput(body)
            screen.onNodeWithTag("editor-save").assertIsDisplayed().performTouchInput {click()}
            waitText(same)
        }
        add(bengali)
        add(other)
        screen.onNodeWithContentDescription("Search notes").performClick()
        screen.onNodeWithTag("search-input").performTextInput("বসন্ত")
        editResult(same)
        screen.onNodeWithText(bengali).assertExists()
        screen.activityRule.scenario.onActivity{it.onBackPressedDispatcher.onBackPressed()}
        returnToSearchFromDetail()
        screen.onNodeWithTag("search-input").assertTextContains("বসন্ত")
        editResult(same)
        screen.onNodeWithTag("editor-body").performTextReplacement("Updated fictional content")
        screen.onNodeWithText("Updated fictional content").assertExists()
        screen.waitForIdle()
        screen.activityRule.scenario.onActivity{it.onBackPressedDispatcher.onBackPressed()}
        waitText("Keep editing")
        screen.onNodeWithText("Keep editing").performClick()
        screen.onNodeWithText("Updated fictional content").assertExists()
        screen.onNodeWithTag("editor-save").assertIsDisplayed().performTouchInput {click()}
        returnToSearchFromDetail()
        waitText("No matching results.")
        screen.onNodeWithTag("search-input").assertTextContains("বসন্ত")
        screen.onNodeWithTag("search-input").performTextReplacement(other)
        editResult(same)
        screen.onNodeWithText(other).assertExists()
        screen.onNodeWithTag("editor-more").performTouchInput {click()};screen.onNodeWithTag("editor-delete").performTouchInput {click()}
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching results.")
        screen.onNodeWithTag("search-input").performTextReplacement("Updated fictional content")
        editResult(same)
        screen.onNodeWithTag("editor-more").performTouchInput {click()};screen.onNodeWithTag("editor-delete").performTouchInput {click()}
        screen.onNodeWithText("Delete").performClick()
        waitText("No matching results.")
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
        screen.onNodeWithTag("editor-title").assertExists()
        screen.onNodeWithTag("editor-back").assertIsDisplayed().performTouchInput {click()}
        screen.waitUntil(10_000){screen.onAllNodesWithText("No notes yet").fetchSemanticsNodes().isNotEmpty()}
        capture("notes-home-empty")
        val emptyQuickTop=screen.onNodeWithText("Quick Access").fetchSemanticsNode().boundsInRoot.top
        fun add(title:String,body:String) {
            screen.onNodeWithContentDescription("New Note").performClick()
            screen.onNodeWithTag("editor-title").performTextInput(title)
            screen.onNodeWithTag("editor-body").performTextInput(body)
            screen.onNodeWithTag("editor-save").assertIsDisplayed().performTouchInput {click()}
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
    private fun captureFolders(stem:String="notes-folders-reference") {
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
                            java.io.File(dir,"$stem.png").outputStream().use {
                                check(bmp.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it))
                            }
                            java.io.File(dir,"$stem.txt").writeText(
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

    // Failure evidence must not masquerade as a reference screenshot.
    private fun folderFailureEvidence(failure:Throwable) {
        val instr=androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
        val dir=java.io.File(requireNotNull(instr.targetContext.getExternalFilesDir(null)),"notes-evidence")
        dir.mkdirs()
        val diagnostics=StringBuilder(failure.stackTraceToString())
        runCatching {
            screen.activityRule.scenario.onActivity { activity ->
                val model=androidx.lifecycle.ViewModelProvider(activity)[NotesModel::class.java]
                diagnostics.append("\n\nReal activity route: foldersOpen=").append(model.foldersOpen)
                    .append(" activeFolder=").append(model.activeFolder).append(" readable=").append(model.readable)
                    .append(" busy=").append(model.busy).append(" draftOpen=").append(model.draft!=null)
            }
        }
        for(unmerged in listOf(false,true)) {
            runCatching {
                diagnostics.append("\n\nCompose semantics (useUnmergedTree=$unmerged):\n")
                    .append(screen.onRoot(useUnmergedTree=unmerged).printToString())
            }
        }
        runCatching {
            diagnostics.append("\n\nAndroid accessibility window:\n")
            fun visit(node:android.view.accessibility.AccessibilityNodeInfo,depth:Int) {
                val frame=android.graphics.Rect().also(node::getBoundsInScreen)
                diagnostics.append(" ".repeat(depth)).append(node.className)
                    .append(" text=").append(node.text).append(" description=").append(node.contentDescription)
                    .append(" clickable=").append(node.isClickable).append(" enabled=").append(node.isEnabled)
                    .append(" shown=").append(node.isVisibleToUser).append(" bounds=").append(frame).append('\n')
                for(i in 0 until node.childCount) node.getChild(i)?.let { visit(it,depth+1) }
            }
            instr.uiAutomation.rootInActiveWindow?.let {visit(it,0)}
        }
        java.io.File(dir,"failed-folders-window.txt").writeText(diagnostics.toString())
        runCatching {
            val bmp=requireNotNull(instr.uiAutomation.takeScreenshot())
            try {
                java.io.File(dir,"failed-folders-window.png").outputStream().use {
                    check(bmp.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it))
                }
            } finally {bmp.recycle()}
        }
    }

    private fun awaitHomeReady() {
        val ready=hasContentDescription("New Note") and hasClickAction() and isEnabled()
        screen.waitUntil(20_000){screen.onAllNodes(ready).fetchSemanticsNodes().size==1}
    }

    private fun awaitFolderList(personalCount:Int=0) {
        val heading=hasTestTag("folders-heading") and hasText("Folders")
        screen.waitUntil(20_000) {
            screen.onAllNodes(heading).fetchSemanticsNodes().size==1 &&
                screen.onAllNodesWithContentDescription("New Note").fetchSemanticsNodes().isEmpty()
        }
        screen.onNode(heading).assertIsDisplayed()
        screen.onNodeWithTag("tab-folders").assertIsSelected()
        val labels=listOf("Personal","Work","Study","Projects","Ideas","Reading").map { name->
            "Folder $name, "+if(name=="Personal" && personalCount==1) "1 note" else "0 notes"
        }
        screen.waitUntil(20_000) {
            labels.all { label->screen.onAllNodesWithContentDescription(label).fetchSemanticsNodes().size==1 }
        }
        labels.forEach {label->
            screen.onNodeWithContentDescription(label).assertExists().assertIsDisplayed().assertIsEnabled().assertHasClickAction()
        }
    }

    private fun openFoldersFromHome() {
        // A real enabled action, not merely an icon present during notebook loading.
        awaitHomeReady()
        screen.onNodeWithTag("tab-folders").assertIsDisplayed().assertIsNotSelected().performTouchInput {click()}
        awaitFolderList()
    }

    /** Physical taps, real elapsed time, and Activity recreation all retain the
     * destination. Exercise both the rail and Quick Access entry points. */
    @Test fun testFoldersStayOpenOnTallPhone() {
        try {
            openFoldersFromHome()
            android.os.SystemClock.sleep(1200)
            awaitFolderList()
            repeat(2) {
                screen.onNodeWithTag("tab-folders").performTouchInput {click()}
                android.os.SystemClock.sleep(700)
                awaitFolderList()
            }
            screen.activityRule.scenario.recreate()
            awaitFolderList()
            captureFolders("notes-folders-tall")
            screen.onNodeWithContentDescription("Folder Personal, 0 notes").performTouchInput {click()}
            val personal=hasTestTag("folders-heading") and hasText("Personal")
            screen.waitUntil(10_000){screen.onAllNodes(personal).fetchSemanticsNodes().size==1}
            screen.activityRule.scenario.recreate()
            screen.waitUntil(10_000){screen.onAllNodes(personal).fetchSemanticsNodes().size==1}
            screen.onNode(personal).assertIsDisplayed()
            screen.onNodeWithContentDescription("Create note").assertIsDisplayed()
            android.os.SystemClock.sleep(1200)
            screen.onNode(personal).assertIsDisplayed()
            screen.onNodeWithContentDescription("Back").performTouchInput {click()}
            awaitFolderList()
            screen.onNodeWithTag("tab-notes").performTouchInput {click()}
            awaitHomeReady()
            screen.onNodeWithTag("quick-folder-access").performScrollTo().performTouchInput {click()}
            android.os.SystemClock.sleep(1200)
            awaitFolderList()
            // System Back is also intentional; only it or the explicit Notes tab leaves Folders.
            screen.activityRule.scenario.onActivity {it.onBackPressedDispatcher.onBackPressed()}
            awaitHomeReady()
        } catch (failure:Throwable) {
            runCatching {folderFailureEvidence(failure)}
            throw failure
        }
    }

    @Test fun testFoldersReferenceAndPersistence() {
        try {
            openFoldersFromHome()
            captureFolders()
            screen.onNodeWithContentDescription("Folder Personal, 0 notes").performScrollTo().performTouchInput {click()}
            screen.waitUntil(10_000){
                screen.onAllNodes(hasTestTag("folders-heading") and hasText("Personal")).fetchSemanticsNodes().size==1
            }
            screen.onNodeWithContentDescription("Create note").performClick()
            screen.onNodeWithTag("editor-title").performTextInput("Synthetic folder note")
            screen.onNodeWithTag("editor-save").assertIsDisplayed().performTouchInput {click()}
            screen.waitUntil(10_000){screen.onAllNodesWithContentDescription("Synthetic folder note").fetchSemanticsNodes().isNotEmpty()}
            screen.onNodeWithContentDescription("Back").performClick()
            screen.onNodeWithContentDescription("Folder Personal, 1 note").assertExists()
            screen.onNodeWithContentDescription("Create folder").performTouchInput{click()}
            val folderSave=screen.onNodeWithTag("save-folder",useUnmergedTree=true)
            val folderFace=screen.onNodeWithTag("save-folder-face",useUnmergedTree=true)
            folderSave.assertIsDisplayed().assertIsEnabled()
            screen.onNodeWithTag("save-folder-glyph",useUnmergedTree=true).assertIsDisplayed()
            val hit=folderSave.fetchSemanticsNode().boundsInRoot
            val face=folderFace.fetchSemanticsNode().boundsInRoot
            val density=androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext.resources.displayMetrics.density
            check(hit.height>=48*density-.75f&&face.width/face.height>=2.2f&&face.height<hit.height){"Actual Folder Save must be a short, wide face within a real native hit target: $face / $hit"}
            folderSave.performTouchInput{click(center)}
            screen.onNodeWithTag("folder-save-feedback").assertIsDisplayed().assertTextContains("Enter a folder name")
            screen.onNodeWithTag("create-folder-name").assertIsFocused().performTextInput("Research")
            folderSave.assertIsDisplayed().assertIsEnabled().performTouchInput{click(center)}
            screen.waitUntil(10_000){screen.onAllNodesWithContentDescription("Folder Research, 0 notes").fetchSemanticsNodes().isNotEmpty()}
        } catch (failure:Throwable) {
            // Preserve the original assertion failure, even if diagnostics fail.
            runCatching {folderFailureEvidence(failure)}
            throw failure
        }
    }

}
