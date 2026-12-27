package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Movie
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
    private fun close(){if(exists("drawing-close-panel"))tap("drawing-close-panel")}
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
    private fun await(reason:String,action:()->Boolean){
        val deadline=SystemClock.uptimeMillis()+25000
        while(SystemClock.uptimeMillis()<deadline){if(action())return;SystemClock.sleep(250)}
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
        assertTrue("Actual named $extension destination has bytes",bytes.size>100)
        canvas();return bytes
    }
    private fun imported(title:String,extension:String,toolId:String){
        tool("import-export",toolId);documents()
        await("Actual synthetic file $title.$extension was not selectable"){externalClick{it.equals("$title.$extension",true)}}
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
            val base=android.util.Base64.encodeToString(svg.toByteArray(),android.util.Base64.NO_WRAP)
            shellBytes("echo $base | base64 -d > /sdcard/Download/$fixture.svg")
            imported(fixture,"svg","import.svg");count(6,3,1)
            screen.waitUntil(15000){screen.onAllNodesWithText("Imported 2 editable SVG object(s)").fetchSemanticsNodes().isNotEmpty()}
            imported(title,"gdraw","import.project");waitTag("drawing-replace-confirm")
            tap("drawing-replace-confirm");canvas();count(2,2,1)
            imported(title,"psd","import.psd");waitTag("drawing-replace-confirm");tap("drawing-replace-confirm");canvas()
            screen.waitUntil(20000){
                val s=state();Regex("Layers (\\d+)").find(s)?.groupValues?.get(1)?.toInt()?.let{it>=2}==true
            }
        }finally{shellBytes("rm -f /sdcard/Download/$title.png /sdcard/Download/$title.psd /sdcard/Download/$title.svg /sdcard/Download/$title.gdraw /sdcard/Download/$fixture.svg")}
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
        val beforeName=title+"-before";val afterName=title+"-after";val fixture=title+"-synthetic"
        try {
            open(beforeName)
            // Known-clean mid-grey illustration patch with deterministic
            // Gaussian additive noise, genuinely imported through Files.
            // Independent measurement occurs on actual exported PNG bytes.
            val size=102;val rng=java.util.Random(93843)
            val bitmap=Bitmap.createBitmap(size,size,Bitmap.Config.ARGB_8888)
            val rgb=IntArray(size*size){
                val gray=(128+rng.nextGaussian()*23).toInt().coerceIn(0,255)
                android.graphics.Color.rgb(gray,gray,gray)
            }
            bitmap.setPixels(rgb,0,size,0,0,size,size)
            val stream=java.io.ByteArrayOutputStream()
            try{assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG,100,stream))}finally{bitmap.recycle()}
            val base64=android.util.Base64.encodeToString(stream.toByteArray(),android.util.Base64.NO_WRAP)
            shellBytes("echo $base64 | base64 -d > /sdcard/Download/$fixture.png")
            imported(fixture,"png","import.image");count(1,1,1)
            val before=exported(beforeName,"png","export.png","Exported PNG successfully")
            tap("drawing-title");field("drawing-title-input",afterName);tap("drawing-title-apply")
            tool("effects","effect.learned-denoise")
            tap("drawing-effect-choice-learned-denoise")
            val amount=node("drawing-effect-amount")
            if(!amount.isDisplayed())amount.performScrollTo()
            amount.performTouchInput{click(Offset(width*.99f,height*.55f))}
            tap("drawing-effect-apply");canvas()
            val after=exported(afterName,"png","export.png","Exported PNG successfully")
            fun mse(data:ByteArray):Double{
                val decoded=requireNotNull(BitmapFactory.decodeByteArray(data,0,data.size))
                try {
                    assertEquals(128,decoded.width);assertEquals(128,decoded.height)
                    var error=0L;var count=0
                    for(y in 28 until 100)for(x in 28 until 100){
                        val p=decoded.getPixel(x,y)
                        assertEquals("Denoising must preserve true opaque imported image alpha",255,android.graphics.Color.alpha(p))
                        val d=android.graphics.Color.red(p)-128;error+=d.toLong()*d;count++
                    }
                    return error.toDouble()/count
                }finally{decoded.recycle()}
            }
            val baseline=mse(before);val enhanced=mse(after)
            assertTrue("Actual native exported denoise must reduce measured synthetic noise: $baseline -> $enhanced",enhanced<baseline*.95)
        }finally{shellBytes("rm -f /sdcard/Download/$fixture.png /sdcard/Download/$beforeName.png /sdcard/Download/$afterName.png")}
    }
}
