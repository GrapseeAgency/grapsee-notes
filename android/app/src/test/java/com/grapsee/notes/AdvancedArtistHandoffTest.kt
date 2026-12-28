package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

/** Actual editable tools, not demo objects embedded in the application. */
class AdvancedArtistHandoffTest{
    @Test fun stickerMaskLayerBounceRetimeProjectReopenPreservesEditableGeometry(){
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
        val projected=AdvancedAnimationMedia.prepare(committed,retimed.state).project(scene,1000)
        val transform=projected.layerAffines.getValue(character)
        assertEquals(-.18,transform.ty,1e-12);assertEquals(1.15,transform.a,1e-12)
        val frame=projected.document.activeFrame
        assertEquals(masked,frame.layers.first{it.id==character}.mask);assertEquals(editable,frame.layers.first{it.id==character}.objects)
        assertEquals(.4,frame.layers.first{it.id==shadow}.opacity,1e-12);assertFalse(projected.layerAffines.containsKey(base))
        assertTrue(e.undo());assertEquals(before,e.document);assertTrue(e.redo());assertEquals(committed,e.document)
        val reopened=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document));assertEquals(committed,reopened)
        assertEquals(2560,reopened.width);assertEquals(1600,reopened.height);assertEquals("ঝিল্লি | Quiet Days",reopened.title)
        val samples=reopened.advancedAnimationState!!.exportSamples()!!
        assertEquals(24,samples.size);assertEquals(2000,samples.sumOf{it.durationMs});assertEquals(1000,samples[12].sceneTimeMs)
    }
}
