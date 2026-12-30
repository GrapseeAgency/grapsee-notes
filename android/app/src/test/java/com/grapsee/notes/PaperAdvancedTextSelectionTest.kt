package com.grapsee.notes

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.*
import org.junit.Test

class PaperAdvancedTextSelectionTest{
    private val underlayId="00000000-0000-4000-8000-000000000027"
    private fun prepared(alignment:String?,rotation:Double=0.0,affine:Boolean=false):DrawingEngine{
        val fixture=DrawingEngine(DrawingDocument(width=1000,height=600))
        assertTrue(fixture.insertObjects(listOf(DrawingObject(id=underlayId,kind="shape",toolId="shape.rectangle",
            points=listOf(DrawingPoint(.05,.05),DrawingPoint(.95,.95)),color="#7AA2CC",shape="rectangle"))))
        if(alignment!=null)assertTrue(fixture.insertAdvancedText("Centered type",GeometryPoint(500.0,300.0),
            AdvancedTextStyle(family="caveat",fontSize=40.0,weight=700,alignment=alignment)))
        else assertTrue(fixture.insertText("Centered type",DrawingPoint(.5,.5),fontSize=40.0))
        if(rotation!=0.0){
            assertTrue(fixture.selectAdvancedObject(fixture.document.activeLayer.objects.last().id))
            if(affine)assertTrue(fixture.transformAdvancedSelection(scaleX=1.2,scaleY=.9,rotation=rotation,pivot=GeometryPoint(500.0,300.0)))
            else assertTrue(fixture.transformSelection(rotation=rotation))
        }
        val fresh=DrawingEngine(fixture.document)
        assertTrue(preparePaperTypographyEntry(fresh))
        assertEquals("select.rect",fresh.toolId)
        return fresh
    }
    private fun hit(engine:DrawingEngine,point:DrawingPoint,id:String){
        val before=engine.document
        // Even if another real object was already selected, a Text tap
        // picks the new object and never paints or moves the prior one.
        assertTrue(engine.begin(point));assertTrue(engine.end())
        assertEquals(setOf(id),engine.selection);assertEquals(before,engine.document)
        assertFalse(engine.canUndo);assertFalse(engine.canRedo)
    }
    @Test fun centerRightUseActualBaselineAlignmentNotLegacyLeftRegion(){
        val center=prepared("center");val centered=center.document.activeLayer.objects.last()
        hit(center,DrawingPoint(.425,.46),centered.id)
        hit(center,DrawingPoint(.7,.46),underlayId)
        hit(center,DrawingPoint(.425,.46),centered.id)
        assertEquals(500.0,requireNotNull(center.advancedObjectBounds(centered.id)).center.x,1e-8)
        val right=prepared("right");val item=right.document.activeLayer.objects.last()
        hit(right,DrawingPoint(.36,.46),item.id);hit(right,DrawingPoint(.65,.46),underlayId)
        val r=requireNotNull(right.advancedObjectBounds(item.id))
        assertEquals(500.0,r.x+r.width,1e-8)
    }
    @Test fun rotatedAndAffineCenteredTextSelectsTransformedLeftHalf(){
        val radians=37*PI/180;val pt=DrawingPoint(.425,.46)
        val dx=(pt.x-.5)*1000;val dy=(pt.y-.5)*600
        val rotated=DrawingPoint(.5+(dx*cos(radians)-dy*sin(radians))/1000,.5+(dx*sin(radians)+dy*cos(radians))/600)
        val rotation=prepared("center",37.0);val r=rotation.document.activeLayer.objects.last()
        assertEquals(37.0,r.rotation,1e-8);hit(rotation,rotated,r.id)
        val affine=prepared("center",37.0,true);val a=affine.document.activeLayer.objects.last()
        hit(affine,requireNotNull(a.advancedAffine).map(pt),a.id)
        assertEquals(affine.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(affine.document)))
    }
    @Test fun leftLegacyAndActualCalligraphyRetainTheirOwnBehaviors(){
        for(alignment in listOf(null,"left")){
            val e=prepared(alignment);val text=e.document.activeLayer.objects.last()
            assertEquals(alignment,text.advancedText?.alignment)
            hit(e,DrawingPoint(.425,.46),underlayId);hit(e,DrawingPoint(.56,.46),text.id)
            assertEquals(500.0,requireNotNull(e.advancedObjectBounds(text.id)).x,1e-8)
        }
        val e=prepared("center");val old=e.document.frames
        assertTrue(preparePaperTypographyEntry(e,true));assertEquals("ink.calligraphy",e.toolId)
        assertTrue(preparePaperTypographyEntry(e));assertEquals("select.rect",e.toolId)
        assertEquals(old,e.document.frames);assertFalse(e.canUndo);assertFalse(e.canRedo)
    }
}
