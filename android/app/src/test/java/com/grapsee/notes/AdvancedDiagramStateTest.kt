package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedDiagramStateTest{
    @Test fun stylesAndNormalizedGraphKeepRealCoordinatesAndUserContent(){
        val s=AdvancedDiagramStyle(fontFamily="fraunces",bold=true,italic=true,underline=true,shadow=true,textAlign="right",connectorWidth=4.5,cornerRadius=0.0)
        assertTrue(s.isValid());assertEquals(s,AdvancedDiagramCodec.decode(AdvancedDiagramCodec.encode(s)))
        val g=GeometryDiagramGraph(listOf(GeometryDiagramNode("a","actual label",GeometryRect(100.0,120.0,200.0,60.0)),GeometryDiagramNode("b","second",GeometryRect(500.0,300.0,160.0,80.0),"circle")),listOf(GeometryDiagramEdge("e","a","b")))
        val n=AdvancedDiagramState.normalized(g,1000,800);assertTrue(n.isValid(true));assertEquals(g,AdvancedDiagramState.physical(n,1000,800))
        val resized=AdvancedDiagramState.physical(n,2000,1600);assertEquals(GeometryRect(200.0,240.0,400.0,120.0),resized.nodes[0].rect);assertEquals(g.edges,resized.edges)
        assertEquals(12000.0,DrawingGeometry.area(GeometryRegion(listOf(DrawingDiagramLayout.nodePath(g.nodes[0],0.0)))),1e-5)
        assertTrue(DrawingGeometry.area(GeometryRegion(listOf(DrawingDiagramLayout.nodePath(g.nodes[0],12.0))))<12000.0)
        val connector=DrawingDiagramLayout.connector(g,g.edges[0],12.0);val end=connector.nodes.last().point
        assertEquals(40.0,(end-g.nodes[1].rect.center).length(),.15)
    }
}
