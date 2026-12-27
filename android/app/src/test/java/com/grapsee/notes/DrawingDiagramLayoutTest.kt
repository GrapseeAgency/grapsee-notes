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

class SmartElbowRouteTest {
    private fun node(id:String,x:Int,y:Int,w:Int,h:Int,shape:String="rectangle")=GeometryDiagramNode(id,id,GeometryRect(x.toDouble(),y.toDouble(),w.toDouble(),h.toDouble()),shape)
    private val a=node("ink",10,100,40,40,"ellipse");private val b=node("colour",320,100,40,40,"diamond")
    private val obstruction=node("panel",120,65,80,105)
    private val e=GeometryDiagramEdge("e","ink","colour","elbow","both")
    private val graph=GeometryDiagramGraph(listOf(a,b,obstruction),listOf(e))
    private fun safe(p:GeometryPath,g:GeometryDiagramGraph){
        assertFalse(p.closed);assertTrue(p.nodes.size>=2)
        for((s,t) in p.nodes.map{it.point}.zipWithNext()){
            assertNotEquals(s,t);assertTrue("Orthogonal segment: $s to $t",s.x==t.x||s.y==t.y)
            for(n in g.nodes){val r=n.rect
                // Independent mid-segment sampling, not the router intersection implementation.
                for(j in 1..99){val u=j/100.0;val x=s.x*(1-u)+t.x*u;val y=s.y*(1-u)+t.y*u
                    assertFalse("Crossed ${n.id} at $x,$y",x>r.x+1e-6&&x<r.x+r.width-1e-6&&y>r.y+1e-6&&y<r.y+r.height-1e-6)}}
        }
    }
    @Test fun obstacleChangesPortsAndRestoresStraightWhenMoved(){
        val route=DrawingDiagramLayout.connector(graph,e);safe(route,graph);assertTrue(route.nodes.size>=4)
        assertEquals(route,DrawingDiagramLayout.connector(graph.copy(nodes=graph.nodes.reversed()),e))
        val arrows=DrawingDiagramLayout.arrowheads(graph,e);assertEquals(route.nodes.first().point,arrows.first().nodes[1].point);assertEquals(route.nodes.last().point,arrows.last().nodes[1].point)
        val moved=DrawingDiagramLayout.moveNode(graph,"panel",GeometryRect(120.0,0.0,80.0,40.0));val direct=DrawingDiagramLayout.connector(moved,e);safe(direct,moved);assertEquals(listOf(GeometryPoint(50.0,120.0),GeometryPoint(320.0,120.0)),direct.nodes.map{it.point})
    }
    @Test fun multipleObstaclesAndDifferentAxisEndpointStayClear(){
        val g=graph.copy(nodes=listOf(a,node("colour",320,235,40,40,"diamond"),obstruction,node("p2",195,128,48,85),node("p3",260,155,30,70)))
        val path=DrawingDiagramLayout.connector(g,e);safe(path,g);assertEquals(path,DrawingDiagramLayout.connector(g,e))
    }
}

class DiagramRouteCacheTest {
    @org.junit.Test fun repeatedPaintReusesGeometryAndMoveResizeOrDeleteInvalidates(){
        fun n(id:String,x:Double,y:Double)=GeometryDiagramNode(id,id,GeometryRect(x,y,35.0,35.0))
        val c=DiagramRouteCache();val e=GeometryDiagramEdge("e","a","b","elbow","end")
        val g=GeometryDiagramGraph(listOf(n("a",8.0,60.0),n("b",205.0,60.0),n("wall",95.0,60.0)),listOf(e))
        val p=c.resolve(g,300,180,5.0);check(p.paths.single()!!.nodes.size>=4)
        org.junit.Assert.assertSame(p,c.resolve(g.copy(nodes=g.nodes.map{it.copy(title="Edited label")}),300,180,5.0))
        val moved=DrawingDiagramLayout.moveNode(g,"wall",GeometryRect(95.0,10.0,35.0,35.0));val after=c.resolve(moved,300,180,5.0)
        org.junit.Assert.assertNotSame(p,after);check(after.paths.single()!!.nodes.size==2)
        val resized=c.resolve(moved,600,360,5.0);org.junit.Assert.assertNotSame(after,resized)
        org.junit.Assert.assertNotSame(resized,c.resolve(moved,600,360,8.0))
        val changed=g.copy(edges=listOf(e.copy(style="curve")));check(c.resolve(changed,300,180,5.0).paths.single()!!.nodes.size==2)
        val removed=DrawingDiagramLayout.removeNode(g,"b");check(c.resolve(removed,300,180,5.0).paths.isEmpty())
        val tiny=DiagramRouteCache(1,1);org.junit.Assert.assertNotSame(tiny.resolve(g,300,180,5.0),tiny.resolve(g,300,180,5.0))
    }
}
