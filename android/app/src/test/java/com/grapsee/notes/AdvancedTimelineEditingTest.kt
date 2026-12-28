package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class AdvancedTimelineEditingTest {
    private data class Fixture(val engine:DrawingEngine,val state:AdvancedAnimationState,val sceneId:String,val objectId:String,val layerId:String,val x:String,val y:String,val opacity:String)
    private fun fixture():Fixture{
        val e=DrawingEngine(DrawingDocument(width=1024,height=640));val region=GeometryRegion(listOf(DrawingGeometry.shape("rectangle",GeometryRect(30.0,40.0,120.0,100.0))))
        assertTrue(e.insertAdvancedVector(region,AdvancedVectorStyle(fillColor="#8B4411")));val objectId=e.selection.single();val layerId=e.document.activeLayerId
        var s=AdvancedAnimationState.fromFrame(e.document.activeFrameId,durationMs=1000)!!;val id=s.activeSceneId
        fun put(target:String,kind:String,channel:String,at:Int,value:Double,easing:String="linear") {s=s.upsertingKeyframe(id,target,kind,channel,at,value,easing)!!}
        put(objectId,"object","translation-x",0,0.0);put(objectId,"object","translation-x",200,.25,"ease-in");put(objectId,"object","translation-x",800,.75)
        put(objectId,"object","translation-y",300,.35,"hold");put(objectId,"object","translation-y",900,.7)
        put(layerId,"layer","opacity",400,.5);assertTrue(e.setAdvancedAnimationState(s));val x=s.activeScene.tracks.first{it.channel=="translation-x"}.id;val y=s.activeScene.tracks.first{it.channel=="translation-y"}.id;val opacity=s.activeScene.tracks.first{it.channel=="opacity"}.id
        return Fixture(e,s,id,objectId,layerId,x,y,opacity)
    }
    @Test fun directMultiTrackMoveChangesActualProjectedObjectOneUndo(){
        val f=fixture();val picked=setOf(AdvancedTimelineKeyRef(f.x,200),AdvancedTimelineKeyRef(f.y,300))
        val result=AdvancedTimelineEditing.move(f.state,f.sceneId,picked,250)
        assertEquals(setOf(AdvancedTimelineKeyRef(f.x,450),AdvancedTimelineKeyRef(f.y,550)),result.selection)
        assertEquals(listOf(0,450,800),result.state.activeScene.tracks.first{it.id==f.x}.keyframes.map{it.timeMs})
        assertEquals(listOf(550,900),result.state.activeScene.tracks.first{it.id==f.y}.keyframes.map{it.timeMs})
        val moved=result.state.evaluate(f.sceneId,450)!!.motions.first{it.targetId==f.objectId};assertEquals(.25,moved.translationX,1e-12)
        val projection=AdvancedAnimationMedia.prepare(f.engine.document,result.state).project(f.sceneId,450)
        assertEquals(.25,projection.document.activeLayer.objects.single().advancedAffine!!.tx,1e-8)
        val before=f.engine.document;assertTrue(f.engine.setAdvancedAnimationState(result.state));val after=f.engine.document;assertTrue(f.engine.undo());assertEquals(before,f.engine.document);assertTrue(f.engine.redo());assertEquals(after,f.engine.document)
        assertEquals(listOf(0,200,800),f.state.activeScene.tracks.first{it.id==f.x}.keyframes.map{it.timeMs})
    }
    @Test fun collisionsAndBoundsRejectWholeEditUnlessReplacementIsExplicit(){
        val f=fixture();val select=setOf(AdvancedTimelineKeyRef(f.x,200),AdvancedTimelineKeyRef(f.y,300));val before=f.engine.document
        assertThrows(IllegalArgumentException::class.java){AdvancedTimelineEditing.move(f.state,f.sceneId,select,600)} // x800 collision, y900 collision
        assertThrows(IllegalArgumentException::class.java){AdvancedTimelineEditing.move(f.state,f.sceneId,select,-301)};assertThrows(IllegalArgumentException::class.java){AdvancedTimelineEditing.move(f.state,f.sceneId,select,Int.MAX_VALUE)}
        assertEquals(before,f.engine.document)
        val replaced=AdvancedTimelineEditing.move(f.state,f.sceneId,select,600,replaceExisting=true);assertEquals(listOf(0,800),replaced.state.activeScene.tracks.first{it.id==f.x}.keyframes.map{it.timeMs});assertEquals(.25,replaced.state.activeScene.tracks.first{it.id==f.x}.keyframes.last().value,0.0)
        assertEquals(listOf(900),replaced.state.activeScene.tracks.first{it.id==f.y}.keyframes.map{it.timeMs});assertEquals("hold",replaced.state.activeScene.tracks.first{it.id==f.y}.keyframes.single().easing)
        val selectAdjacent=setOf(AdvancedTimelineKeyRef(f.x,0),AdvancedTimelineKeyRef(f.x,200));val shift=AdvancedTimelineEditing.move(f.state,f.sceneId,selectAdjacent,200);assertEquals(listOf(200,400,800),shift.state.activeScene.tracks.first{it.id==f.x}.keyframes.map{it.timeMs})
    }
    @Test fun clipboardPreservesIndependentChannelsOffsetsAndOnlyExplicitRetargeting(){
        val f=fixture();val selected=setOf(AdvancedTimelineKeyRef(f.x,200),AdvancedTimelineKeyRef(f.y,300));val clip=AdvancedTimelineEditing.copy(f.state,f.sceneId,selected)
        assertEquals(listOf(0,100),clip.entries.map{it.offsetMs});assertEquals(listOf("ease-in","hold"),clip.entries.map{it.easing})
        val paste=AdvancedTimelineEditing.paste(f.state,f.sceneId,clip,500);assertEquals(setOf(AdvancedTimelineKeyRef(f.x,500),AdvancedTimelineKeyRef(f.y,600)),paste.selection)
        val target=AdvancedTimelineEditing.paste(f.state,f.sceneId,clip,500,targetId=f.layerId,targetKind="layer");val layerTracks=target.state.activeScene.tracks.filter{it.targetId==f.layerId};assertEquals(3,layerTracks.size);assertEquals(.25,layerTracks.first{it.channel=="translation-x"}.keyframes.single().value,0.0)
        val multi=AdvancedTimelineEditing.copy(f.state,f.sceneId,selected+AdvancedTimelineKeyRef(f.opacity,400));assertThrows(IllegalArgumentException::class.java){AdvancedTimelineEditing.paste(f.state,f.sceneId,multi,500,targetId=f.layerId,targetKind="layer")}
        assertThrows(IllegalArgumentException::class.java){AdvancedTimelineEditing.paste(f.state,f.sceneId,clip,800)};assertThrows(IllegalArgumentException::class.java){AdvancedTimelineEditing.paste(f.state,f.sceneId,clip,950)}
    }
    @Test fun hitRangeRetimeAndDeleteUseActualKeysNotPlayhead(){
        val f=fixture();val x=f.state.activeScene.tracks.first{it.id==f.x};assertEquals(AdvancedTimelineKeyRef(f.x,200),AdvancedTimelineEditing.nearest(x,211,20));assertNull(AdvancedTimelineEditing.nearest(x,500,20))
        val range=AdvancedTimelineEditing.range(f.state,f.sceneId,setOf(f.x,f.y),100,400);assertEquals(setOf(AdvancedTimelineKeyRef(f.x,200),AdvancedTimelineKeyRef(f.y,300)),range)
        val scaled=AdvancedTimelineEditing.scale(f.state,f.sceneId,range,100,2.0);assertEquals(setOf(AdvancedTimelineKeyRef(f.x,300),AdvancedTimelineKeyRef(f.y,500)),scaled.selection)
        val delete=AdvancedTimelineEditing.remove(f.state,f.sceneId,setOf(AdvancedTimelineKeyRef(f.opacity,400)));assertFalse(delete.state.activeScene.tracks.any{it.id==f.opacity});assertEquals(2,delete.state.activeScene.tracks.size)
        assertThrows(IllegalArgumentException::class.java){AdvancedTimelineEditing.remove(f.state,f.sceneId,setOf(AdvancedTimelineKeyRef(f.x,222)))}
        assertEquals(f.state,AdvancedAnimationCodec.decode(AdvancedAnimationCodec.encode(f.state)))
    }
}
