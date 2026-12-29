package com.grapsee.notes

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.click
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.util.concurrent.atomic.AtomicInteger
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Genuine native component test at constrained viewports, not evidence
 * that the OS refused rotation. The exact production fallback is mounted
 * with a real editable document and an actual durable codec save callback.
 * End-to-end application Save stays covered by the independent E–I journey. */
@RunWith(AndroidJUnit4::class)
class PaperDrawingCompactFallbackComponentTest {
    @get:Rule val screen=createComposeRule()
    private val ctx get()=InstrumentationRegistry.getInstrumentation().targetContext
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun target(id:String){
        val n=node(id);n.assertIsDisplayed()
        val bounds=n.fetchSemanticsNode().boundsInRoot
        val density=ctx.resources.displayMetrics.density
        assertTrue("$id actual width ${bounds.width/density}dp",bounds.width/density>=47.98f)
        assertTrue("$id actual height ${bounds.height/density}dp",bounds.height/density>=47.98f)
    }
    private fun tap(id:String){target(id);node(id).performTouchInput{click()}}
    private fun exercise(width:Int,dark:Boolean){
        val initial=DrawingEngine(paperDrawingDocument(dark))
        assertTrue(initial.begin(DrawingPoint(.20,.32)));initial.append(DrawingPoint(.55,.58));assertTrue(initial.end())
        val snapshot=initial.document
        assertTrue(snapshot.isValid());assertEquals(1,snapshot.activeLayer.objects.size)
        val closes=AtomicInteger();val saves=AtomicInteger()
        val file=File.createTempFile("paper-compact-component-",".gdraw",ctx.cacheDir)
        try{
            screen.setContent{
                val revision=remember{mutableIntStateOf(0)}
                CompositionLocalProvider(LocalGrapseePaper provides true){
                    Box(Modifier.width(width.dp).height(510.dp)){
                        AdvancedCompactWorkspace(AdvancedDrawingPage.BrushEditor,initial,dark,revision.intValue,
                            onMutation={revision.intValue++},onPageChange={},onClose={closes.incrementAndGet()},
                            onSave={file.writeText(DrawingDocumentCodec.encode(initial.document));saves.incrementAndGet()},onPortraitTool={})
                    }
                }
            }
            target("advanced-drawing-use-compact");target("advanced-drawing-cancel-rotation")
            // Native readback of the actual unadorned Paper surface, no
            // synthetic rendered reference or screenshot parity claim.
            val bitmap=node("advanced-drawing-orientation-wait").captureToImage().asAndroidBitmap()
            assertEquals(GrapseePaperPalette(dark).background.toArgb(),bitmap.getPixel(2,2))
            tap("advanced-drawing-use-compact")
            target("advanced-compact-back");target("advanced-compact-pan-toggle");target("paper-compact-save")
            node("advanced-compact-pan-toggle").assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription,"Viewport scrolling enabled"))
            tap("advanced-compact-pan-toggle")
            node("advanced-compact-pan-toggle").assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription,"Canvas gestures enabled"))
            tap("paper-compact-save")
            screen.runOnIdle{
                assertEquals(1,saves.get());assertEquals(snapshot,initial.document)
                assertEquals(snapshot,DrawingDocumentCodec.decode(file.readText()))
                assertEquals(0,closes.get())
            }
            tap("advanced-compact-pan-toggle")
            tap("advanced-compact-back")
            screen.runOnIdle{assertEquals(1,closes.get());assertEquals(1,saves.get());assertEquals(snapshot,initial.document)}
        }finally{file.delete()}
    }
    @Test fun nativeLight320PaperFallbackActualControlsAndSave(){exercise(320,false)}
    @Test fun nativeDark240PaperFallbackReflowsWithoutShrinkingControls(){exercise(240,true)}
    @Test fun unchangedLegacyCompactFallbackDoesNotAddPaperSave(){
        val engine=DrawingEngine()
        screen.setContent{
            CompositionLocalProvider(LocalGrapseePaper provides false){
                Box(Modifier.width(320.dp).height(510.dp)){
                    AdvancedCompactWorkspace(AdvancedDrawingPage.BrushEditor,engine,false,0,{},{},{},{},{})
                }
            }
        }
        node("advanced-drawing-use-compact").performTouchInput{click()}
        node("advanced-compact-back").assertIsDisplayed()
        node("advanced-compact-pan-toggle").assertIsDisplayed()
        node("paper-compact-save").assertDoesNotExist()
        screen.runOnIdle{assertEquals(1,engine.document.schemaVersion)}
    }
}
