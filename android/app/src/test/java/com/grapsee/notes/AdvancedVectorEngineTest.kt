package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedVectorEngineTest{
    private fun rect(x:Double,y:Double,w:Double,h:Double)=GeometryRegion(listOf(DrawingGeometry.shape("rectangle",GeometryRect(x,y,w,h))))
    @Test fun actualEditableCubicGeometryStyleAndPersistence(){
        val e=DrawingEngine(DrawingDocument(width=240,height=120));val region=GeometryRegion(listOf(DrawingGeometry.shape("ellipse",GeometryRect(20.0,20.0,70.0,40.0))));val style=AdvancedVectorStyle(fillColor="#D4AA55",strokeColor="#334422",fillOpacity=.4,strokeOpacity=.8,strokeWidth=3.0,dash=listOf(2.0,4.0),shapeLabel="Ellipse")
        assertTrue(e.insertAdvancedVector(region,style));val first=e.document.activeLayer.objects.single();assertEquals("advanced-vector",first.shape);assertEquals(style,first.advancedVectorStyle);assertEquals(setOf(first.id),e.selection)
        val read=e.advancedVectorRegion(first.id)!!;assertEquals(region.contours.first().nodes.size,read.contours.first().nodes.size);assertEquals(70.0,AdvancedVector.bounds(read).width,1e-7);assertTrue(read.contours.first().nodes.any{it.incoming!=null})
        val before=e.document;assertTrue(e.transformAdvancedSelection(translation=GeometryPoint(30.0,8.0),scaleX=1.4,scaleY=.5,pivot=GeometryPoint(20.0,20.0)));val moved=e.advancedObjectBounds(first.id)!!;assertEquals(50.0,moved.x,1e-7);assertEquals(98.0,moved.width,1e-7);assertEquals(20.0,moved.height,1e-7)
        assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)));assertTrue(e.undo());assertEquals(before,e.document);assertTrue(e.setAdvancedObjectVisibility(first.id,false));assertEquals(false,e.document.activeLayer.objects.single().objectVisible);assertFalse(e.selectAdvancedObject(first.id));assertTrue(e.undo())
    }
    @Test fun actualBooleanAndAlignDistributeAtomic(){
        val e=DrawingEngine(DrawingDocument(width=240,height=120));val style=AdvancedVectorStyle(fillColor="#FF0000",strokeColor=null);assertTrue(e.insertAdvancedVector(rect(10.0,10.0,60.0,40.0),style));val a=e.selection.single();assertTrue(e.insertAdvancedVector(rect(40.0,10.0,60.0,40.0),style));val b=e.selection.single();val original=e.document
        assertTrue(e.combineAdvancedVectors(listOf(a,b),"union"));assertEquals(1,e.document.activeLayer.objects.size);val r=e.advancedVectorRegion(e.selection.single())!!;assertEquals(90.0,AdvancedVector.bounds(r).width,1e-6);assertTrue(e.undo());assertEquals(original,e.document);assertTrue(e.selectAdvancedObject(a));assertTrue(e.selectAdvancedObject(b,true));assertTrue(e.alignAdvancedSelection("left"));assertEquals(e.advancedObjectBounds(a)!!.x,e.advancedObjectBounds(b)!!.x,1e-6);assertTrue(e.undo());assertEquals(original,e.document)
    }
    @Test fun exactNonuniformLegacyAffineOnActualShapeAndSourceUnchanged(){
        val e=DrawingEngine(DrawingDocument(width=200,height=100));val shape=DrawingObject(kind="shape",toolId="shape.rectangle",shape="rectangle",points=listOf(DrawingPoint(.2,.2),DrawingPoint(.4,.6)));assertTrue(e.insertObjects(listOf(shape)));assertTrue(e.selectAdvancedObject(shape.id));val before=e.document;assertTrue(e.transformAdvancedSelection(translation=GeometryPoint(20.0,5.0),scaleX=2.0,scaleY=.5,pivot=GeometryPoint(0.0,0.0)));val transformed=e.document.activeLayer.objects.single();assertEquals(shape.points,transformed.points);assertNotNull(transformed.advancedAffine);val bounds=e.advancedObjectBounds(shape.id)!!;assertEquals(100.0,bounds.x,1e-7);assertEquals(15.0,bounds.y,1e-7);assertEquals(80.0,bounds.width,1e-7);assertEquals(20.0,bounds.height,1e-7);assertTrue(e.undo());assertEquals(before,e.document);assertTrue(e.redo());assertEquals(transformed,e.document.activeLayer.objects.single())
    }
    @Test fun joinActualOpenPathsAtomic(){
        val e=DrawingEngine(DrawingDocument(width=256,height=256))
        fun path(x:Double,y:Double)=GeometryRegion(listOf(GeometryPath(listOf(GeometryNode(GeometryPoint(x,y)),GeometryNode(GeometryPoint(x+30,y+20))),false)))
        assertTrue(e.insertAdvancedVector(path(10.0,10.0),AdvancedVectorStyle(strokeColor="#112233")));val a=e.selection.first()
        assertTrue(e.insertAdvancedVector(path(40.0,30.0),AdvancedVectorStyle(strokeColor="#112233")));val b=e.selection.first()
        val before=e.document;assertTrue(e.joinAdvancedVectors(listOf(a,b)));assertEquals(1,e.document.activeLayer.objects.size);assertEquals(1,e.document.activeLayer.objects.single().vectorRegion!!.contours.size)
        assertTrue(e.undo());assertEquals(before,e.document)
    }
}
