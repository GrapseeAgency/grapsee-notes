package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.MediaMetadataRetriever
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.util.zip.ZipFile
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.abs

/** Actual reference-sized source document, generated as a synthetic test only. */
@RunWith(AndroidJUnit4::class)
class AdvancedArtistExportNativeTest{
    private fun fixture():DrawingDocument{
        val seed=DrawingEngine(DrawingDocument(title="Private seed",width=640,height=640,transparentPaper=true))
        fun insert(e:DrawingEngine,shape:String,rect:GeometryRect,color:String){
            assertTrue(e.insertAdvancedVector(GeometryRegion(listOf(DrawingGeometry.shape(shape,rect))),AdvancedVectorStyle(fillColor=color,strokeColor=null)))
        }
        insert(seed,"ellipse",GeometryRect(80.0,80.0,480.0,480.0),"#CC3322")
        insert(seed,"rectangle",GeometryRect(235.0,150.0,170.0,70.0),"#F0CC88")
        seed.selectAll()
        val sticker=AdvancedSticker.decode(AdvancedSticker.capture(seed,"Bouncing character").encode())
        val e=DrawingEngine(DrawingDocument(title="ঝিল্লি | Quiet Days",width=2560,height=1600,transparentPaper=true))
        insert(e,"rectangle",GeometryRect(0.0,1320.0,2560.0,280.0),"#223344")
        val base=e.document.activeLayerId
        assertTrue(e.addLayer("Shadow"));val shadow=e.document.activeLayerId
        insert(e,"ellipse",GeometryRect(1010.0,960.0,540.0,120.0),"#505050")
        assertTrue(e.addLayer("Character"));val character=e.document.activeLayerId
        assertTrue(sticker.insert(e,DrawingPoint(.5,.42),1.0));assertEquals(2,e.selection.size)
        assertTrue(e.selectTool("select.rect"));assertTrue(e.begin(DrawingPoint(.42,.31)));e.append(DrawingPoint(.56,.53));assertTrue(e.end())
        assertTrue(e.maskSelection());val masked=e.document.activeLayer.mask;assertEquals(4,masked.size)
        val editable=e.document.activeLayer.objects;assertTrue(editable.all{it.vectorRegion!=null});assertEquals(2,editable.size)
        assertTrue(editable.none{it.id in sticker.marks.map{mark->mark.id}})
        var s=AdvancedAnimationState.fromFrame(e.document.activeFrameId,durationMs=2000)!!.copy(fps=12);val scene=s.activeSceneId
        fun key(target:String,ch:String,t:Int,v:Double){s=s.upsertingKeyframe(scene,target,"layer",ch,t,v,"linear")!!}
        for((t,y) in listOf(0 to 0.0,800 to -.18,2000 to 0.0))key(character,"translation-y",t,y)
        for((t,x) in listOf(0 to 1.0,800 to 1.15,2000 to 1.0))key(character,"scale-x",t,x)
        for((t,a) in listOf(0 to .8,800 to .4,2000 to .8))key(shadow,"opacity",t,a)
        assertTrue(e.setAdvancedAnimationState(s));val before=e.document
        val picked=s.activeScene.tracks.map{AdvancedTimelineKeyRef(it.id,800)}.toSet()
        val retimed=AdvancedTimelineEditing.move(s,scene,picked,200)
        assertTrue(e.setAdvancedAnimationState(retimed.state));val committed=e.document
        assertTrue(e.undo());assertEquals(before,e.document);assertTrue(e.redo());assertEquals(committed,e.document)
        return DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(committed))
    }
    private data class RedInk(val count:Int,val y:Double)
    private fun redInk(bitmap:Bitmap):RedInk{
        val values=IntArray(bitmap.width*bitmap.height);bitmap.getPixels(values,0,bitmap.width,0,0,bitmap.width,bitmap.height)
        var count=0;var total=0L
        for(i in values.indices){val p=values[i];if(Color.alpha(p)>200&&Color.red(p)>150&&Color.red(p)>Color.green(p)*2&&Color.red(p)>Color.blue(p)*2){count++;total+=i/bitmap.width}}
        assertTrue("Expected visible actual red character pixels",count>300)
        return RedInk(count,total.toDouble()/count)
    }
    @Test fun reopenedMaskedEditableCharacterExportsEveryRealMotionFrameAndSeparateOpaqueVideo()=runBlocking{
        val document=fixture();val state=document.advancedAnimationState!!
        val cache=InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
        val dir=java.nio.file.Files.createTempDirectory(cache.toPath(),"artist-export-").toFile()
        val projection=AdvancedAnimationMedia.prepare(document,state)
        val renderer:(DrawingDocument,AdvancedAnimationState,String,Int,Int)->Bitmap={_,_,scene,time,side->DrawingRaster.renderAdvancedAnimation(projection,scene,time,side,false)}
        try{
            val output=File(dir,"frames.zip")
            val receipt=AdvancedAnimationExportMedia.export(document,state,"png-sequence",1024,output,renderer)
            assertEquals(1024,receipt.width);assertEquals(640,receipt.height);assertEquals(24,receipt.frames);assertEquals(2000,receipt.encodedDurationMs)
            ZipFile(output).use{zip->
                assertEquals(25,zip.size())
                val metadata=JSONObject(zip.getInputStream(zip.getEntry("timeline.json")).bufferedReader().use{it.readText()})
                assertEquals(1024,metadata.getInt("width"));assertEquals(640,metadata.getInt("height"));assertEquals(12,metadata.getInt("fps"));assertEquals(2000,metadata.getInt("durationMs"))
                val frames=metadata.getJSONArray("frames");assertEquals(24,frames.length())
                var duration=0
                for(i in 0 until frames.length()){
                    val row=frames.getJSONObject(i);assertEquals(duration,row.getInt("globalTimeMs"));duration+=row.getInt("durationMs")
                    val image=zip.getInputStream(zip.getEntry(row.getString("file"))).use{BitmapFactory.decodeStream(it)}!!
                    try{assertEquals(1024,image.width);assertEquals(640,image.height);assertEquals(0,Color.alpha(image.getPixel(10,10)));assertTrue(Color.blue(image.getPixel(10,600))>Color.red(image.getPixel(10,600)))}finally{image.recycle()}
                }
                assertEquals(2000,duration);assertEquals(1000,frames.getJSONObject(12).getInt("globalTimeMs"))
                fun decoded(i:Int)=zip.getInputStream(zip.getEntry(frames.getJSONObject(i).getString("file"))).use{BitmapFactory.decodeStream(it)}!!
                val first=decoded(0);val apex=decoded(12)
                try{
                    val a=redInk(first);val b=redInk(apex)
                    assertEquals("Actual masked layer Y motion",.18*640,a.y-b.y,4.0)
                    assertTrue("Scale-X must alter painted area",b.count>a.count*1.08)
                }finally{first.recycle();apex.recycle()}
            }
            // PNG alpha proof above is unconditional. A video encoder is a capability of this device,
            // not a fake filename. If present test the actual independently decoded opaque stream.
            val videoFormats=AdvancedAnimationExportMedia.availableVideoFormats(1024,640,12)
            val format=videoFormats.firstOrNull()
            if(format!=null){
                val video=File(dir,"movie.$format");val encoded=AdvancedAnimationExportMedia.export(document,state,format,1024,video,renderer)
                assertEquals(24,encoded.frames);assertEquals(1024,encoded.width);assertEquals(640,encoded.height)
                val retriever=MediaMetadataRetriever()
                try{
                    retriever.setDataSource(video.absolutePath)
                    assertEquals(1024,retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toInt())
                    assertEquals(640,retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toInt())
                    assertTrue(abs(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toInt()-2000)<=100)
                    val frame=retriever.getFrameAtTime(0,MediaMetadataRetriever.OPTION_CLOSEST_SYNC)!!
                    try{assertEquals(255,Color.alpha(frame.getPixel(10,10)));assertTrue(Color.red(frame.getPixel(10,10))<64)}finally{frame.recycle()}
                }finally{retriever.release()}
            }
            assertEquals(document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(document)))
        }finally{dir.deleteRecursively()}
    }
}
