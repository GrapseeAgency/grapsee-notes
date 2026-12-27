package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedMediaOperationTest{
    private val png="iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAfElEQVR4nBXK2UJBUQBA0WPIVCGhUAohc2Ya9P9fda3zsPbTDiGEJIQUaTJkuSFHnlCQIiVuueOeMpU4VOWBGo/UadDkKQ7P0qJNhxde6fIWh3fp0WfAB0NGjOPwKROmzJizYMkqDl+yZsOWHXsOHONwkjPf/PDLHxf+kysuRUehWLgGmgAAAABJRU5ErkJggg=="
    private fun image()=DrawingObject(kind="image",toolId="import.image",points=listOf(DrawingPoint(.1,.2),DrawingPoint(.5,.6)),imageBase64=png)
    private fun doc(o:DrawingObject,width:Int=800,height:Int=600,mask:List<DrawingPoint> = emptyList()):DrawingDocument{
        val layer=DrawingLayer(objects=listOf(o),mask=mask);val f=DrawingFrame(layers=listOf(layer))
        return DrawingDocument(width=width,height=height,frames=listOf(f),activeFrameId=f.id,activeLayerId=layer.id)
    }
    @Test fun animatedObjectAndMaskedLayerHaveIndependentActualAffine(){
        val original=DrawingObject(kind="stroke",toolId="pencil.graphite",points=listOf(DrawingPoint(.2,.3),DrawingPoint(.6,.5)),opacity=.8)
        val mask=listOf(DrawingPoint(.1,.1),DrawingPoint(.9,.1),DrawingPoint(.9,.9))
        val d=doc(original,1000,500,mask);assertTrue(d.isValid())
        val s=AdvancedAnimationState.fromFrame(d.activeFrameId,durationMs=1000)!!;val id=s.activeSceneId
        var e=s.upsertingKeyframe(id,original.id,"object","translation-x",0,0.0,"linear")!!
        e=e.upsertingKeyframe(id,original.id,"object","translation-x",1000,.3,"linear")!!
        e=e.upsertingKeyframe(id,original.id,"object","opacity",0,.5,"linear")!!
        e=e.upsertingKeyframe(id,d.activeLayerId,"layer","translation-y",0,.2,"linear")!!
        e=e.upsertingKeyframe(id,d.activeLayerId,"layer","opacity",0,.4,"linear")!!
        e=e.settingOnion(2,1,.6)!!
        val expectedOnion=e.seeking(500)!!.onionSamples()
        val projection=AdvancedAnimationMedia.prepare(d,e)
        assertEquals(expectedOnion,projection.onionSamples(id,500));assertEquals(3,expectedOnion.size)
        assertTrue(projection.onionSamples("missing",500).isEmpty());assertEquals(e.seeking(1000)!!.onionSamples(),projection.onionSamples(id,1200))
        val prepared=AdvancedAnimationMedia.prepare(d,e);val plan=prepared.project(id,500);assertEquals(plan,AdvancedAnimationMedia.project(d,e,id,500));assertEquals(.3,prepared.project(id,1000).document.activeLayer.objects.single().advancedAffine!!.tx,1e-8);val layer=plan.document.activeLayer;val o=layer.objects.single()
        assertEquals(.15,o.advancedAffine!!.tx,1e-8);assertEquals(.4,o.opacity,1e-8);assertEquals(.4,layer.opacity,1e-8)
        assertEquals(.20,plan.layerAffines.getValue(layer.id).ty,1e-8);assertEquals(mask,layer.mask)
        assertNull(d.activeLayer.objects.single().advancedAffine);assertEquals(.8,d.activeLayer.objects.single().opacity,0.0);assertEquals(1.0,d.activeLayer.opacity,0.0)
    }
    @Test fun cropKeepsPreviouslyRotatedImageWorldPlacementAndActualPixels(){
        val o=image().copy(rotation=30.0,scaleX=1.2,scaleY=.8,skewX=.1,advancedAffine=AdvancedAffine(tx=.05,ty=.02))
        val d=doc(o);assertTrue(o.isValid());val pixels=IntArray(64){0xff000000.toInt() or it}
        val result=AdvancedImageOperations.prepare(d,o.id,pixels,8,8,"crop",GeometryRect(2.0,1.0,4.0,5.0))
        assertEquals(4,result.raster.width);assertEquals(5,result.raster.height);assertArrayEquals(IntArray(20){pixels[(1+it/4)*8+2+it%4]},result.raster.pixels)
        assertTrue(result.resetLegacyTransform);val old=AdvancedImageOperations.sourceAffine(d,o)
        val a=DrawingPoint(.2,.25);val b=DrawingPoint(.4,.5)
        assertEquals(a.x,result.topLeft!!.x,1e-7);assertEquals(a.y,result.topLeft.y,1e-7);assertEquals(b.x,result.bottomRight!!.x,1e-7);assertEquals(b.y,result.bottomRight.y,1e-7)
        assertEquals(old.map(a).x,result.cropAffine!!.map(result.topLeft).x,1e-8);assertEquals(old.map(b).y,result.cropAffine.map(result.bottomRight).y,1e-8)
        assertEquals(o,d.activeLayer.objects.single())
    }
    @Test fun maskMapsToActuallyTranslatedSourceAndLocalDodgeBurnAreBounded(){
        val o=image().copy(points=listOf(DrawingPoint(.0,.0),DrawingPoint(.5,.5)),advancedAffine=AdvancedAffine(tx=.5,ty=.25));val d=doc(o)
        val selection=DrawingRasterSelection(32,32,IntArray(1024){i->if(i%32 in 16..23&&i/32 in 8..23)-1 else 0})
        val mask=AdvancedImageOperations.sourceMask(d,o,8,8,selection)
        assertTrue(mask.indices.filter{it%8<4}.all{mask[it]==255});assertTrue(mask.indices.filter{it%8>=4}.all{mask[it]==0})
        val pixels=IntArray(64){0x80606060.toInt()}
        val dodge=AdvancedImageOperations.prepare(d,o.id,pixels,8,8,"dodge",center=GeometryPoint(3.5,3.5),radius=2.0,strength=.6).raster.pixels
        val burn=AdvancedImageOperations.prepare(d,o.id,pixels,8,8,"burn",center=GeometryPoint(3.5,3.5),radius=2.0,strength=.6).raster.pixels
        assertEquals(pixels[0],dodge[0]);assertEquals(pixels[0],burn[0]);assertTrue((dodge[27] and 255)>96);assertTrue((burn[27] and 255)<96)
        assertTrue(dodge.indices.all{dodge[it] ushr 24==128&&burn[it] ushr 24==128})
        assertTrue(runCatching{AdvancedImageOperations.prepare(d,o.id,pixels,8,8,"remove")}.isFailure)
    }
}
