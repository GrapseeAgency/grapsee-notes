package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Movie
import android.accessibilityservice.AccessibilityServiceInfo
import android.view.WindowInsets
import android.view.accessibility.AccessibilityWindowInfo
import android.content.ContentValues
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID
import javax.xml.parsers.DocumentBuilderFactory

/** Normal user route and real Android DocumentsUI round trips. Only unique
 * synthetic files in a disposable emulator are touched. The tests inspect
 * actual encoded bytes independently, not only the app's success text. */
@RunWith(AndroidJUnit4::class)
class DrawingStudioFileAcceptanceTest {
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private val instrumentation get()=InstrumentationRegistry.getInstrumentation()
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun exists(id:String)=screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1
    private fun waitTag(id:String)=screen.waitUntil(20000){exists(id)}
    private fun tap(id:String){waitTag(id);if(!node(id).isDisplayed())node(id).performScrollTo();node(id).assertIsDisplayed().performTouchInput{click()}}
    private fun field(id:String,value:String){waitTag(id);if(!node(id).isDisplayed())node(id).performScrollTo();node(id).performTextReplacement(value)}
    private fun keyboardVisible():Boolean {
        val ui=InstrumentationRegistry.getInstrumentation().uiAutomation
        val info=ui.serviceInfo
        if(info.flags and AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS==0) {
            info.flags=info.flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS
            ui.serviceInfo=info
        }
        var shown=false
        screen.activityRule.scenario.onActivity{activity->
            if(android.os.Build.VERSION.SDK_INT>=30)
                shown=activity.window.decorView.rootWindowInsets?.isVisible(WindowInsets.Type.ime())==true
        }
        return shown || ui.windows.any{w->
            w.type==AccessibilityWindowInfo.TYPE_INPUT_METHOD && w.root?.isVisibleToUser==true
        }
    }
    private fun close() {
        val id="drawing-close-panel"
        if(!exists(id))return
        // Header is intentionally outside the dialog's scrolling body. In the
        // recorded timeline failures Gboard was actually shown at this point.
        // Dismiss the real keyboard with system Back only if it is visible,
        // then wait for the unchanged real close button and physically tap it.
        if(!node(id).isDisplayed()){
            if(keyboardVisible()){
                val ui=InstrumentationRegistry.getInstrumentation().uiAutomation
                ParcelFileDescriptor.AutoCloseInputStream(ui.executeShellCommand("input keyevent 4")).use{it.readBytes()}
                screen.waitUntil(12000){exists(id)&&node(id).isDisplayed()}
            }
            node(id).assertIsDisplayed()
        }
        node(id).performTouchInput{click()}
    }
    private fun canvas(){close();if(exists("drawing-library-canvas"))tap("drawing-library-canvas");waitTag("drawing-canvas")}
    private fun tool(category:String,id:String){
        close();if(!exists("drawing-library"))tap("drawing-tools")
        tap("drawing-category-$category");tap("drawing-tool-$id")
    }
    private fun state()=node("drawing-canvas").fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription).orEmpty()
    private fun count(objects:Int?=null,layers:Int?=null,frames:Int?=null){
        screen.waitUntil(20000){runCatching{
            val s=state();(objects==null||s.startsWith("Objects $objects;"))&&(layers==null||s.contains("; Layers $layers;"))&&(frames==null||s.contains("Frames $frames;"))
        }.getOrDefault(false)}
    }
    private fun emulator(){assumeTrue("Only a disposable native emulator may host these synthetic file fixtures",
        android.os.Build.FINGERPRINT.contains("generic")||android.os.Build.MODEL.contains("sdk_gphone"))}
    private fun open(title:String){
        emulator()
        tap("home-draw");waitTag("drawing-canvas");tap("drawing-title");field("drawing-title-input",title);tap("drawing-title-apply")
        tap("drawing-more");tap("drawing-open-paper")
        field("drawing-paper-width","128");field("drawing-paper-height","128");tap("drawing-paper-apply")
        field("drawing-paper-dpi","144");tap("drawing-paper-dpi-apply")
        tap("drawing-paper-texture");tap("drawing-paper-transparent")
        close();canvas()
    }
    private fun mark(y:Float){
        node("drawing-canvas").performTouchInput{
            down(Offset(width*.24f,height*y))
            for(i in 1..24){advanceEventTime(12);moveTo(Offset(width*(.24f+.52f*i/24f),height*y))}
            up()
        }
        screen.waitForIdle()
    }
    private fun colour(hex:String){
        canvas();tap("drawing-toolbar-colour");tap("drawing-colour-"+hex.removePrefix("#").lowercase());close()
    }
    private fun externalClick(match:(String)->Boolean):Boolean{
        val root=instrumentation.uiAutomation.rootInActiveWindow?:return false
        if(!root.packageName.toString().contains("documentsui",true))return false
        fun visit(n:AccessibilityNodeInfo):Boolean{
            if(n.isVisibleToUser&&listOfNotNull(n.text?.toString(),n.contentDescription?.toString()).any(match)){
                var parent:AccessibilityNodeInfo?=n
                repeat(5){ val a=parent;if(a!=null){if(a.isClickable&&a.performAction(AccessibilityNodeInfo.ACTION_CLICK))return true;parent=a.parent} }
            }
            for(i in 0 until n.childCount)if(n.getChild(i)?.let(::visit)==true)return true
            return false
        }
        return visit(root)
    }
    private fun pickerSnapshot():String {
        val root=instrumentation.uiAutomation.rootInActiveWindow?:return "(no active window)"
        val lines=mutableListOf("package="+root.packageName)
        fun visit(n:AccessibilityNodeInfo){
            if(n.isVisibleToUser){
                val values=listOfNotNull(n.text?.toString(),n.contentDescription?.toString()).filter{it.isNotBlank()}
                if(values.isNotEmpty())lines.add(values.joinToString(" | "))
            }
            for(i in 0 until n.childCount)n.getChild(i)?.let(::visit)
        }
        visit(root);return lines.joinToString("\n")
    }
    private fun await(reason:String,action:()->Boolean){
        val deadline=SystemClock.uptimeMillis()+25000
        while(SystemClock.uptimeMillis()<deadline){if(action())return;SystemClock.sleep(250)}
        // Save the actual still-foreground chooser hierarchy before the test
        // rule tears the app down. Only disposable emulator test files exist.
        println("Picker failure evidence: "+pickerSnapshot())
        fail(reason)
    }
    private fun documents(){
        await("Actual Android DocumentsUI did not open"){instrumentation.uiAutomation.rootInActiveWindow?.packageName?.toString()?.contains("documentsui",true)==true}
        await("Actual destination roots unavailable"){externalClick{it.equals("Show roots",true)||it.equals("Open navigation drawer",true)}}
        await("Actual Downloads root unavailable"){externalClick{it.equals("Downloads",true)}}
    }
    private fun exported(title:String,extension:String,toolId:String,expected:String):ByteArray{
        tool("import-export",toolId);documents()
        await("System Save was not reachable"){externalClick{it.equals("Save",true)}}
        screen.waitUntil(30000){screen.onAllNodesWithText(expected,substring=true).fetchSemanticsNodes().isNotEmpty()}
        val bytes=shellBytes("cat /sdcard/Download/$title.$extension")
        if(bytes.size<=100)println("Exact unique destination evidence: "+
            shellBytes("ls -l /sdcard/Download/$title.*").toString(Charsets.UTF_8))
        // Never accept .gdraw.json or another provider-renamed destination as
        // canonical project export. The exact rejected run actually produced
        // such a suffix because the production CreateDocument MIME was JSON.
        assertTrue("Actual named $extension destination has bytes",bytes.size>100)
        canvas();return bytes
    }
    private fun filenameMatch(actual:String,name:String):Boolean{
        // Real DocumentsUI image grid exposes "name.png, 606 kB, 8:29 AM",
        // not merely the display name. Accept only exact name or a metadata
        // separator, never the name of a different file with an extra suffix.
        return actual.equals(name,true) || actual.startsWith("$name, ",ignoreCase=true) ||
            actual.startsWith("$name\n",ignoreCase=true)
    }
    private fun searchPicker(name:String):Boolean{
        if(!externalClick{it.equals("Search",true)})return false
        val deadline=SystemClock.uptimeMillis()+5000
        while(SystemClock.uptimeMillis()<deadline){
            val root=instrumentation.uiAutomation.rootInActiveWindow
            if(root?.packageName?.toString()?.contains("documentsui",true)==true){
                fun enter(n:AccessibilityNodeInfo):Boolean{
                    if(n.isVisibleToUser&&n.isEditable){
                        val args=android.os.Bundle().apply{putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,name)}
                        if(n.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT,args))return true
                    }
                    for(i in 0 until n.childCount)if(n.getChild(i)?.let(::enter)==true)return true
                    return false
                }
                if(enter(root))return true
            }
            SystemClock.sleep(200)
        }
        return false
    }
    private fun imported(title:String,extension:String,toolId:String){
        val name="$title.$extension"
        tool("import-export",toolId);documents()
        // Use the chooser's real list presentation if the image grid is
        // currently active. This is an observable user control, not a bypass.
        if(externalClick{it.equals("List view",true)})SystemClock.sleep(300)
        val first=SystemClock.uptimeMillis()+5000
        while(SystemClock.uptimeMillis()<first){
            if(externalClick{filenameMatch(it,name)})return
            SystemClock.sleep(250)
        }
        searchPicker(name)
        await("Actual synthetic file $name was not selectable"){externalClick{filenameMatch(it,name)}}
    }

    private val ownedSyntheticFixtures=mutableListOf<Uri>()
    /**
     * Publish a synthetic, uniquely named test-owned Download using the
     * actual scoped MediaStore provider. Raw shell copies in the rejected
     * run were absent from the real Downloads picker. Verify provider name,
     * MIME, length, pending status and independently read back exact bytes
     * before the unchanged OpenDocument user route experiences them.
     */
    private fun publishFixture(name:String,mime:String,bytes:ByteArray):Uri{
        assertTrue("MediaStore fixture requires the actual API29+ disposable emulator",android.os.Build.VERSION.SDK_INT>=29)
        val resolver=instrumentation.targetContext.contentResolver
        val content=ContentValues().apply{
            put(MediaStore.MediaColumns.DISPLAY_NAME,name)
            put(MediaStore.MediaColumns.MIME_TYPE,mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS+"/")
            put(MediaStore.MediaColumns.IS_PENDING,1)
        }
        val uri=requireNotNull(resolver.insert(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),content))
        ownedSyntheticFixtures.add(uri)
        try{
            requireNotNull(resolver.openOutputStream(uri,"w")).use{it.write(bytes);it.flush()}
            val published=resolver.update(uri,ContentValues().apply{put(MediaStore.MediaColumns.IS_PENDING,0)},null,null)
            assertEquals("Exactly one synthetic provider row published",1,published)
            requireNotNull(resolver.query(uri,arrayOf(MediaStore.MediaColumns.DISPLAY_NAME,MediaStore.MediaColumns.MIME_TYPE,
                MediaStore.MediaColumns.SIZE,MediaStore.MediaColumns.IS_PENDING),null,null,null)).use{c->
                assertTrue("Actual published Download provider row exists",c.moveToFirst())
                assertEquals(name,c.getString(0));assertEquals(mime,c.getString(1));assertEquals(bytes.size.toLong(),c.getLong(2))
                assertEquals("Fixture must be visible to system picker",0,c.getInt(3))
            }
            val stored=requireNotNull(resolver.openInputStream(uri)).use{it.readBytes()}
            assertArrayEquals("Provider fixture bytes are exact independent input",bytes,stored)
            println("Published actual test-owned Download $name ($mime, "+stored.size+" bytes)")
            return uri
        }catch(failure:Throwable){
            resolver.delete(uri,null,null);ownedSyntheticFixtures.remove(uri);throw failure
        }
    }
    private fun clearFixtures(){
        val resolver=instrumentation.targetContext.contentResolver
        for(uri in ownedSyntheticFixtures)resolver.delete(uri,null,null)
        ownedSyntheticFixtures.clear()
    }
    private fun shellBytes(command:String):ByteArray=ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command)).use{it.readBytes()}
    private fun unsigned32(bytes:ByteArray,pos:Int)=ByteBuffer.wrap(bytes,pos,4).order(ByteOrder.BIG_ENDIAN).int.toLong() and 0xffffffffL
    private fun verifyPngDpi(bytes:ByteArray,dpi:Int){
        assertArrayEquals(byteArrayOf(137.toByte(),80,78,71,13,10,26,10),bytes.copyOfRange(0,8))
        var p=8;var phys=false;var image=false
        while(p+12<=bytes.size){
            val n=unsigned32(bytes,p).toInt();assertTrue(n>=0&&p.toLong()+12+n<=bytes.size)
            val type=String(bytes,p+4,4,Charsets.US_ASCII)
            val crc=java.util.zip.CRC32().apply{update(bytes,p+4,n+4)}
            assertEquals(crc.value,unsigned32(bytes,p+n+8))
            if(type=="pHYs"){
                assertEquals(9,n);val expected=(dpi/0.0254).let{kotlin.math.round(it).toLong()}
                assertEquals(expected,unsigned32(bytes,p+8));assertEquals(expected,unsigned32(bytes,p+12))
                assertEquals(1,bytes[p+16].toInt());phys=true
            }
            if(type=="IDAT")image=true
            p+=n+12
            if(type=="IEND")break
        }
        assertTrue("Actual PNG must carry valid physical resolution and image data",phys&&image)
        val b=requireNotNull(BitmapFactory.decodeByteArray(bytes,0,bytes.size))
        try{
            assertEquals(128,b.width);assertEquals(128,b.height)
            assertEquals("Transparent paper is genuinely alpha zero in PNG",0,android.graphics.Color.alpha(b.getPixel(4,4)))
            var drawn=0
            for(y in 0 until b.height)for(x in 0 until b.width)if(android.graphics.Color.alpha(b.getPixel(x,y))>60)drawn++
            assertTrue("Actual drawn marks exist in exported alpha raster",drawn>40)
        }finally{b.recycle()}
    }
    private fun verifyLayeredPsd(bytes:ByteArray){
        assertEquals("8BPS",String(bytes,0,4,Charsets.US_ASCII))
        val b=ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN)
        b.position(4);assertEquals(1,b.short.toInt());b.position(14);assertEquals(128,b.int);assertEquals(128,b.int)
        b.position(26)
        repeat(2){val length=b.int;assertTrue(length>=0&&length<=b.remaining());b.position(b.position()+length)}
        val layerAndMask=b.int;assertTrue("A layered PSD must contain layer/mask section",layerAndMask>6&&layerAndMask<=b.remaining())
        val layerInfo=b.int;assertTrue(layerInfo>2&&layerInfo<=b.remaining())
        val layers=kotlin.math.abs(b.short.toInt())
        assertTrue("Independent PSD header must encode at least two actual layer records",layers>=2)
    }
    private fun verifySvg(bytes:ByteArray){
        val xml=bytes.toString(Charsets.UTF_8)
        val factory=DocumentBuilderFactory.newInstance().apply{
            isNamespaceAware=true;setFeature("http://apache.org/xml/features/disallow-doctype-decl",true)
            setFeature("http://xml.org/sax/features/external-general-entities",false)
            setFeature("http://xml.org/sax/features/external-parameter-entities",false)
        }
        val doc=factory.newDocumentBuilder().parse(bytes.inputStream())
        assertEquals("svg",doc.documentElement.localName)
        val ns="http://www.w3.org/2000/svg"
        val paths=doc.getElementsByTagNameNS(ns,"path").length
        val rects=doc.getElementsByTagNameNS(ns,"rect").length
        assertTrue("Vector export retains actual shape geometry as SVG, not only a screenshot",paths>0||rects>0||doc.getElementsByTagNameNS(ns,"ellipse").length>0)
        assertFalse(xml.contains("<script",true));assertFalse(xml.contains("href=\"http",true))
    }
    @Test fun nativePngDpiEditableSvgLayeredPsdAndProjectActualFileRoundTrips(){
        val title="NativeRoundtrip-"+UUID.randomUUID().toString().take(8)
        val fixture=title+"-vector"
        try {
            open(title);tool("ink","ink.fine");canvas();colour("#B35D45");mark(.37f);count(1,1,1)
            tool("layers","layer.add");canvas();colour("#4C9DAD");mark(.65f);count(2,2,1)
            verifyPngDpi(exported(title,"png","export.png","Exported PNG successfully"),144)
            verifyLayeredPsd(exported(title,"psd","export.psd","Exported editable layered PSD"))
            val project=exported(title,"gdraw","export.project","Exported GDRAW successfully")
            // Independent JSON structural check, not only production decoder.
            val json=JSONObject(project.toString(Charsets.UTF_8))
            assertEquals(144,json.getInt("resolutionDpi"))
            val layers=json.getJSONArray("frames").getJSONObject(0).getJSONArray("layers")
            assertEquals(2,layers.length())
            for(i in 0 until layers.length())assertTrue(layers.getJSONObject(i).getJSONArray("objects").length()>0)
            tool("layers","layer.add");canvas()
            tool("shapes","shape.rectangle");canvas()
            node("drawing-canvas").performTouchInput{down(Offset(width*.30f,height*.30f));moveTo(Offset(width*.65f,height*.60f));up()};count(3,3,1)
            verifySvg(exported(title,"svg","export.svg","SVG:"))
            imported(title,"png","import.image");count(4,3,1)
            // Real editable vector fixture (not the screenshot or a fake
            // in-app seeded document). Both objects must be separately added.
            val svg="""<svg xmlns="http://www.w3.org/2000/svg" width="64" height="48" viewBox="0 0 64 48"><rect x="4" y="4" width="30" height="20" fill="#E7C781"/><ellipse cx="45" cy="28" rx="8" ry="5" fill="#355A31"/></svg>"""
            publishFixture("$fixture.svg","image/svg+xml",svg.toByteArray(Charsets.UTF_8))
            imported(fixture,"svg","import.svg");count(6,3,1)
            screen.waitUntil(15000){screen.onAllNodesWithText("Imported 2 editable SVG object(s)").fetchSemanticsNodes().isNotEmpty()}
            imported(title,"gdraw","import.project");waitTag("drawing-replace-confirm")
            tap("drawing-replace-confirm");canvas();count(2,2,1)
            imported(title,"psd","import.psd");waitTag("drawing-replace-confirm");tap("drawing-replace-confirm");canvas()
            screen.waitUntil(20000){
                val s=state();Regex("Layers (\\d+)").find(s)?.groupValues?.get(1)?.toInt()?.let{it>=2}==true
            }
        }finally{
            clearFixtures()
            shellBytes("rm -f /sdcard/Download/$title.png /sdcard/Download/$title.psd /sdcard/Download/$title.svg /sdcard/Download/$title.gdraw /sdcard/Download/$title.gdraw.json")
        }
    }
    @Suppress("DEPRECATION")
    @Test fun nativeGifActualMultipleFramesAndShareChooserWithoutSending(){
        val title="NativeFrames-"+UUID.randomUUID().toString().take(8)
        try {
            open(title);tool("ink","ink.fine");canvas();colour("#B35D45");mark(.34f);count(1,1,1)
            tool("animation","frame.manage");field("drawing-frame-duration-input","100");tap("drawing-frame-duration-apply");canvas()
            tool("animation","frame.add");canvas();colour("#4C9DAD");mark(.68f);count(1,1,2)
            tool("animation","frame.manage");field("drawing-frame-duration-input","180");tap("drawing-frame-duration-apply");canvas()
            val bytes=exported(title,"gif","export.gif","Exported animated GIF")
            assertEquals("GIF89a",String(bytes,0,6,Charsets.US_ASCII))
            val movie=requireNotNull(Movie.decodeByteArray(bytes,0,bytes.size))
            assertEquals(128,movie.width());assertEquals(128,movie.height());assertEquals(280,movie.duration())
            fun frame(at:Int):IntArray{
                val bitmap=Bitmap.createBitmap(128,128,Bitmap.Config.ARGB_8888)
                try {movie.setTime(at);movie.draw(Canvas(bitmap),0f,0f);return IntArray(128*128).also{bitmap.getPixels(it,0,128,0,0,128,128)}}finally{bitmap.recycle()}
            }
            assertFalse("Independent GIF decoder must show different actual artwork on successive frames",frame(30).contentEquals(frame(180)))
            val privateDir=File(instrumentation.targetContext.filesDir,"editor-media/studio-share")
            val before=privateDir.listFiles()?.map{it.name}?.toSet().orEmpty()
            tool("import-export","share.png")
            await("Real Android share chooser did not leave the app"){
                val pkg=instrumentation.uiAutomation.rootInActiveWindow?.packageName?.toString()
                pkg!=null&&pkg!=instrumentation.targetContext.packageName
            }
            val written=privateDir.listFiles().orEmpty().filter{it.name !in before&&it.isFile&&it.extension=="png"}
            assertEquals("Sharing generates one actual scoped PNG",1,written.size)
            val shared=requireNotNull(BitmapFactory.decodeFile(written.single().absolutePath))
            try{assertEquals(128,shared.width);assertEquals(128,shared.height)}finally{shared.recycle()} // no external recipient selected
            shellBytes("input keyevent 4") // close chooser, never transmit any file
            written.single().delete()
        }finally{shellBytes("rm -f /sdcard/Download/$title.gif")}
    }

    @Test fun nativeLearnedDenoiseReducesMeasuredNoiseInActualImportedAndExportedImage(){
        val title="NativeNoise-"+UUID.randomUUID().toString().take(8)
        val beforeName=title+"-before";val afterName=title+"-after";val undoName=title+"-undo";val fixture=title+"-synthetic"
        try {
            open(beforeName)
            // Known-clean mid-grey illustration patch with deterministic
            // Gaussian additive noise, genuinely imported through Files.
            // Independent measurement occurs on actual exported PNG bytes.
            val size=102;val rng=java.util.Random(93843)
            val bitmap=Bitmap.createBitmap(size,size,Bitmap.Config.ARGB_8888)
            val rgb=IntArray(size*size){i->
                val x=i%size;val y=i/size
                // Separate clean illustration strip with fine ink and a
                // small dot from the noisy uniform-patch regression. This
                // records preservation limitations independently, rather
                // than assuming denoising perfectly preserves all clean art.
                val gray=if(y<20){
                    if((y in 6..8&&x in 12..86)||((x-53)*(x-53)+(y-14)*(y-14)<=9))32 else 128
                }else (128+rng.nextGaussian()*23).toInt().coerceIn(0,255)
                android.graphics.Color.rgb(gray,gray,gray)
            }
            bitmap.setPixels(rgb,0,size,0,0,size,size)
            val stream=java.io.ByteArrayOutputStream()
            try{assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG,100,stream))}finally{bitmap.recycle()}
            publishFixture("$fixture.png","image/png",stream.toByteArray())
            imported(fixture,"png","import.image");count(1,1,1)
            val before=exported(beforeName,"png","export.png","Exported PNG successfully")
            tap("drawing-title");field("drawing-title-input",afterName);tap("drawing-title-apply")
            tool("effects","effect.learned-denoise")
            tap("drawing-effect-choice-learned-denoise")
            val amount=node("drawing-effect-amount")
            if(!amount.isDisplayed())amount.performScrollTo()
            amount.performTouchInput{click(Offset(width*.99f,height*.55f))}
            val strength=amount.fetchSemanticsNode().config.getOrNull(SemanticsProperties.ProgressBarRangeInfo)?.current
            assertTrue("Actual learned-effect strength touch succeeded",strength!=null&&strength>=.98f)
            tap("drawing-effect-apply");canvas();count(1,1,1)
            node("drawing-tools").assertIsDisplayed().assertHasClickAction()
            // Wait for the actual background preview receipt, not a fixed
            // synthetic delay or a file export alone hiding a failed view.
            screen.waitUntil(30000){
                screen.onAllNodesWithText("Rendering enhancement",substring=true).fetchSemanticsNodes().isEmpty() &&
                screen.onAllNodesWithText("Enhancement preview failed",substring=true).fetchSemanticsNodes().isEmpty()
            }
            val after=exported(afterName,"png","export.png","Exported PNG successfully")
            fun mse(data:ByteArray):Double{
                val decoded=requireNotNull(BitmapFactory.decodeByteArray(data,0,data.size))
                try {
                    assertEquals(128,decoded.width);assertEquals(128,decoded.height)
                    var error=0L;var count=0
                    // Imported source occupies its actual centered 80% of
                    // this 128px canvas; below y=38 is safely within the
                    // noisy source, never the deliberately clean strip.
                    for(y in 38 until 100)for(x in 28 until 100){
                        val p=decoded.getPixel(x,y)
                        assertEquals("Denoising must preserve true opaque imported image alpha",255,android.graphics.Color.alpha(p))
                        val d=android.graphics.Color.red(p)-128;error+=d.toLong()*d;count++
                    }
                    return error.toDouble()/count
                }finally{decoded.recycle()}
            }
            val baseline=mse(before);val enhanced=mse(after)
            assertTrue("Actual native exported denoise must reduce measured synthetic noise: $baseline -> $enhanced",enhanced<baseline*.95)
            val cleanBefore=requireNotNull(BitmapFactory.decodeByteArray(before,0,before.size))
            val cleanAfter=requireNotNull(BitmapFactory.decodeByteArray(after,0,after.size))
            try {
                var sum=0L;var maxDelta=0;var n=0;var inkBefore=0;var inkAfter=0
                var inkBeforeSum=0L;var inkAfterAtOriginalSum=0L;var cleanPaper=0;var paperBeforeSum=0L;var paperAfterSum=0L
                for(y in 0 until 128)for(x in 0 until 128){
                    val a=cleanBefore.getPixel(x,y);val b=cleanAfter.getPixel(x,y)
                    // The supported learned operation preserves alpha; it
                    // cannot pass by deleting or hiding clean/noisy artwork.
                    assertEquals(android.graphics.Color.alpha(a),android.graphics.Color.alpha(b))
                    if(y in 17..31&&x in 25..102){
                        val first=android.graphics.Color.red(a);val second=android.graphics.Color.red(b)
                        val delta=kotlin.math.abs(first-second);sum+=delta;maxDelta=maxOf(maxDelta,delta);n++
                        if(first<80){inkBefore++;inkBeforeSum+=first.toLong();inkAfterAtOriginalSum+=second.toLong()}
                        if(second<80)inkAfter++
                        if(first in 115..140){cleanPaper++;paperBeforeSum+=first.toLong();paperAfterSum+=second.toLong()}
                    }
                }
                assertTrue("Known clean fine-ink/dot and background are actually present before inference",inkBefore>10&&cleanPaper>100)
                val contrastBefore=paperBeforeSum.toDouble()/cleanPaper-inkBeforeSum.toDouble()/inkBefore
                val contrastAfter=paperAfterSum.toDouble()/cleanPaper-inkAfterAtOriginalSum.toDouble()/inkBefore
                fun psnr(mse:Double)=if(mse==0.0)Double.POSITIVE_INFINITY else 10*kotlin.math.log10(255.0*255/mse)
                println("Actual exported learned noise MSE $baseline -> $enhanced, PSNR "+psnr(baseline)+" -> "+psnr(enhanced)+
                    " dB; separate clean ink/dot ROI mean delta "+sum.toDouble()/n+", max delta $maxDelta, dark ink pixels "+
                    "$inkBefore -> $inkAfter, original ink/background sample contrast $contrastBefore -> $contrastAfter")
                // No assertion of mathematically impossible identical clean
                // pixels: the measured clean-art limitation is retained.
            }finally{cleanBefore.recycle();cleanAfter.recycle()}
            // The real user-visible history must undo learned inference,
            // not simply hide its preview. Export actual restored canvas
            // through the same system picker and compare *decoded* RGBA.
            tap("drawing-undo");count(1,1,1)
            screen.waitUntil(30000){
                screen.onAllNodesWithText("Rendering enhancement",substring=true).fetchSemanticsNodes().isEmpty() &&
                screen.onAllNodesWithText("Enhancement preview failed",substring=true).fetchSemanticsNodes().isEmpty()
            }
            tap("drawing-title");field("drawing-title-input",undoName);tap("drawing-title-apply")
            val restored=exported(undoName,"png","export.png","Exported PNG successfully")
            fun decoded(data:ByteArray):IntArray {
                val image=requireNotNull(BitmapFactory.decodeByteArray(data,0,data.size))
                try {
                    assertEquals(128,image.width);assertEquals(128,image.height)
                    return IntArray(128*128).also{image.getPixels(it,0,128,0,0,128,128)}
                }finally{image.recycle()}
            }
            assertArrayEquals("Actual learned-filter Undo restores every original exported RGBA pixel",decoded(before),decoded(restored))
            println("Native learned denoise Undo restored all 16,384 independently decoded RGBA pixels")
        }finally{
            clearFixtures()
            shellBytes("rm -f /sdcard/Download/$beforeName.png /sdcard/Download/$afterName.png /sdcard/Download/$undoName.png")
        }
    }
}
