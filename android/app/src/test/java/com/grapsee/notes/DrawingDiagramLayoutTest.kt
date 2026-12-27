package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
import kotlin.math.abs
class DrawingDiagramLayoutTest{
    private val page=GeometryRect(0.0,0.0,1400.0,1000.0)
    private fun n(id:String)=GeometryDiagramNode(id,id,GeometryRect(0.0,0.0,100.0,60.0))
    private fun e(id:String,a:String,b:String,style:String="curve",arrow:String="end")=GeometryDiagramEdge(id,a,b,style,arrow)
    private val graph=GeometryDiagramGraph(listOf("root","a","b","a1","b1","b2").map(::n),listOf(e("ra","root","a"),e("rb","root","b"),e("aa","a","a1"),e("bb","b","b1"),e("bc","b","b2")),rootId="root")
    @Test fun graphAutoLayoutUsesActualTopologyAndPreservesEveryUserNodeAndEdge(){
        val by=DrawingDiagramLayout.layout(graph,page).nodes.associateBy{it.id};assertEquals(page.center,by.getValue("root").rect.center);assertTrue(by.getValue("a").rect.center.x>page.center.x&&by.getValue("a1").rect.center.x>by.getValue("a").rect.center.x);assertTrue(by.getValue("b").rect.center.x<page.center.x&&by.getValue("b2").rect.center.x<by.getValue("b").rect.center.x)
        for(kind in DrawingDiagramLayout.kinds-"venn"){val r=DrawingDiagramLayout.layout(graph.copy(kind=kind),page)
            assertEquals(graph.nodes.map{it.id to it.title},r.nodes.map{it.id to it.title});assertEquals(graph.edges,r.edges);assertTrue(r.nodes.all{it.rect.width==100.0&&it.rect.height==60.0});assertEquals(r.nodes,DrawingDiagramLayout.layout(graph.copy(kind=kind),page).nodes)
            for(i in r.nodes.indices)for(j in i+1 until r.nodes.size){val a=r.nodes[i].rect;val b=r.nodes[j].rect;assertFalse("$kind overlaps",a.x<b.x+b.width&&a.x+a.width>b.x&&a.y<b.y+b.height&&a.y+a.height>b.y)}}
        val org=DrawingDiagramLayout.layout(graph.copy(kind="org-chart"),page).nodes.associateBy{it.id};assertTrue(org.getValue("root").rect.y<org.getValue("b").rect.y&&org.getValue("b").rect.y<org.getValue("b2").rect.y)
        val venn=DrawingDiagramLayout.layout(graph.copy(kind="venn"),page);assertTrue(venn.nodes.any{a->venn.nodes.any{b->a.id!=b.id&&abs(a.rect.center.x-b.rect.center.x)<a.rect.width&&abs(a.rect.center.y-b.rect.center.y)<a.rect.height}})
    }
    @Test fun connectorsRemainAttachedToMovedNodesAndArrowheadsAreRealPaths(){
        val g=graph.copy(nodes=listOf(n("root").copy(rect=GeometryRect(10.0,20.0,100.0,60.0)),n("a").copy(rect=GeometryRect(310.0,20.0,100.0,60.0))),edges=listOf(e("edge","root","a","curve","both")))
        val c=DrawingDiagramLayout.connector(g,g.edges.single());assertEquals(GeometryPoint(110.0,50.0),c.nodes.first().point);assertEquals(GeometryPoint(310.0,50.0),c.nodes.last().point)
        val moved=DrawingDiagramLayout.moveNode(g,"a",GeometryRect(310.0,140.0,100.0,60.0));val later=DrawingDiagramLayout.connector(moved,moved.edges.single());assertNotEquals(c,later);assertEquals(g.edges,moved.edges);val tip=later.nodes.last().point;assertEquals(10.8,kotlin.math.hypot(tip.x-320.8,tip.y-150.8),.15);assertEquals(0.0,(tip-GeometryPoint(360.0,170.0)).cross(GeometryPoint(-300.0,-120.0)),1e-6)
        val arrows=DrawingDiagramLayout.arrowheads(moved,moved.edges.single());assertEquals(2,arrows.size);assertEquals(later.nodes.first().point,arrows[0].nodes[1].point);assertEquals(later.nodes.last().point,arrows[1].nodes[1].point);assertTrue(arrows.all{it.nodes.size==3&&!it.closed})
        val elbow=moved.copy(edges=listOf(moved.edges.single().copy(style="elbow")));assertTrue(DrawingDiagramLayout.connector(elbow,elbow.edges.single()).nodes.size>=3)
    }
    @Test fun diagramGraphCodecCycleFallbackAndInvalidDataBounds(){
        val n=graph.copy(nodes=graph.nodes.map{it.copy(rect=GeometryRect(.1,.1,.2,.1))});assertEquals(n,DrawingDiagramCodec.graph(DrawingDiagramCodec.graph(n)))
        val cycle=graph.copy(kind="flowchart",edges=graph.edges+e("cycle","a1","root"));val layout=DrawingDiagramLayout.layout(cycle,page);assertEquals(cycle.edges,layout.edges);assertEquals(cycle.nodes.size,layout.nodes.size)
        assertThrows(IllegalArgumentException::class.java){DrawingDiagramLayout.connect(graph,e("bad","root","missing"))};assertFalse(DrawingDiagramLayout.removeNode(graph,"b").edges.any{it.fromId=="b"||it.toId=="b"});assertThrows(IllegalArgumentException::class.java){DrawingDiagramLayout.layout(graph,GeometryRect(0.0,0.0,80.0,60.0))}
    }
}
