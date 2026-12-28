package com.grapsee.notes

import android.graphics.Color
import org.junit.Assert.*
import org.junit.Test

/** Uses DrawingRaster, not preview chips. Three whitespace-free pixels are inside
 * shapes; five others straddle edges with distinct authored colors/width. */
class DiagramElementPaintRasterTest {
    @Test fun appliedAndRestoredInkRendersOnOnlySelectedShapesAndConnectors(){
        val g=GeometryDiagramGraph(listOf(
            GeometryDiagramNode("a","",GeometryRect(8.0,36.0,40.0,40.0),"rectangle"),
            GeometryDiagramNode("b","",GeometryRect(108.0,36.0,40.0,40.0),"rectangle"),
            GeometryDiagramNode("c","",GeometryRect(208.0,36.0,40.0,40.0),"rectangle")),
            listOf(GeometryDiagramEdge("a-b","a","b","straight","none"),GeometryDiagramEdge("b-c","b","c","straight","none")))
        val e=DrawingEngine(DrawingDocument(width=256,height=112,transparentPaper=true))
        assertTrue(e.setAdvancedDiagramGraph(g,AdvancedDiagramStyle(fillColor="#334455",strokeColor="#777777")))
        assertTrue(e.setDiagramNodePaint("a",AdvancedDiagramNodePaint(fillColor="#FF1100")))
        assertTrue(e.setDiagramNodePaint("b",AdvancedDiagramNodePaint(fillColor="#0044FF")))
        assertTrue(e.setDiagramEdgePaint("a-b",AdvancedDiagramEdgePaint(color="#00DD11",width=12.0)))
        assertTrue(e.setDiagramEdgePaint("b-c",AdvancedDiagramEdgePaint(color="#CC0088",width=2.0)))
        val file=DrawingDocumentCodec.encode(e.document);val before=DrawingRaster.render(DrawingDocumentCodec.decode(file),maxDimension=256)
        try{
            assertEquals(Color.rgb(255,17,0),before.getPixel(30,56));assertEquals(Color.rgb(0,68,255),before.getPixel(128,56))
            assertEquals(Color.rgb(51,68,85),before.getPixel(230,56));assertEquals(Color.rgb(0,221,17),before.getPixel(78,60));assertEquals(Color.rgb(204,0,136),before.getPixel(178,56));assertEquals(0,Color.alpha(before.getPixel(178,60)))
        }finally{before.recycle()}
        assertTrue(e.setDiagramEdgePaint("a-b",AdvancedDiagramEdgePaint(opacity=0.0)));val after=DrawingRaster.render(e.document,maxDimension=256)
        try{assertEquals(0,Color.alpha(after.getPixel(78,56)));assertEquals(Color.rgb(204,0,136),after.getPixel(178,56))}finally{after.recycle()}
    }
}
