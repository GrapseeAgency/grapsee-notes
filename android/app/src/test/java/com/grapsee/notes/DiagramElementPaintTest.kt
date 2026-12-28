package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject

class DiagramElementPaintTest {
    private val graph=GeometryDiagramGraph(listOf(
        GeometryDiagramNode("a","Origin",GeometryRect(12.0,17.0,80.0,80.0)),
        GeometryDiagramNode("b","Decision",GeometryRect(164.0,169.0,80.0,80.0)),
        GeometryDiagramNode("c","No",GeometryRect(312.0,18.0,80.0,80.0))),
        listOf(GeometryDiagramEdge("ab","a","b","straight"),GeometryDiagramEdge("bc","b","c","dashed")))
    private val base=AdvancedDiagramStyle(bold=true,strokeColor="#123456",fillColor="#888888",connectorWidth=2.0)
    private val warm=AdvancedDiagramNodePaint(fillColor="#EE3311",fontSize=26.0,cornerRadius=0.0,bold=false,shadow=false)
    private val cool=AdvancedDiagramNodePaint(fillColor="#0022EE",textColor="#DDEEFF",italic=true,cornerRadius=36.0)
    private val first=AdvancedDiagramEdgePaint(color="#FF0000",width=9.0)
    private val second=AdvancedDiagramEdgePaint(color="#0000FF",width=2.0,opacity=0.0)

    @Test fun selectedEditDoesNotReplaceGeometryOrFreezeLiveDefaultsAndRoundTrips(){
        val e=DrawingEngine(DrawingDocument(width=641,height=399))
        assertTrue(e.setAdvancedDiagramGraph(graph,base))
        val stored=e.document.activeLayer.advancedDiagramGraph!!
        assertTrue(e.setDiagramNodePaint("a",warm));assertTrue(e.setDiagramNodePaint("b",cool))
        assertTrue(e.setDiagramEdgePaint("ab",first));assertTrue(e.setDiagramEdgePaint("bc",second))
        assertFalse(e.setDiagramEdgePaint("bc",second));assertFalse(e.setDiagramEdgePaint("absent",null))
        val changed=base.copy(fontFamily="mono",shadow=true,fontSize=33.0,strokeColor="#010203")
        assertTrue(e.setAdvancedDiagramStyle(changed));val saved=DrawingDocumentCodec.encode(e.document)
        val reopened=DrawingDocumentCodec.decode(saved);assertEquals(e.document,reopened)
        val g=reopened.activeLayer.advancedDiagramGraph!!
        assertEquals(stored.nodes.map{it.rect},g.nodes.map{it.rect})
        assertEquals(listOf(warm,cool,null),g.nodes.map{it.paint});assertEquals(listOf(first,second),g.edges.map{it.paint})
        val a=g.nodes[0].paint!!.resolve(changed);val b=g.nodes[1].paint!!.resolve(changed)
        assertEquals("#EE3311",a.fillColor);assertEquals("#0022EE",b.fillColor);assertEquals("mono",b.fontFamily)
        assertFalse(a.bold);assertFalse(a.shadow);assertTrue(b.bold);assertTrue(b.shadow);assertEquals(33.0,b.fontSize,0.0)
        assertEquals(9.0,first.resolve(changed).connectorWidth,0.0);assertEquals(0.0,second.resolve(changed).opacity,0.0)
        assertTrue(e.setDiagramEdgePaint("bc",AdvancedDiagramEdgePaint()));assertNull(e.document.activeLayer.advancedDiagramGraph!!.edges[1].paint)
        assertTrue(e.undo());assertEquals(reopened,e.document);assertTrue(e.redo());assertEquals(first,e.document.activeLayer.advancedDiagramGraph!!.edges[0].paint)
        val old=e.document;assertFalse(e.setDiagramNodePaint("a",warm.copy(strokeWidth=Double.NaN)));assertFalse(e.setDiagramNodePaint("b",cool.copy(fillColor="garbage")));assertEquals(old,e.document)
        assertTrue(e.setLayer(e.document.activeLayerId,locked=true));val locked=e.document;assertFalse(e.setDiagramNodePaint("a",null));assertEquals(locked,e.document)
        assertEquals(listOf(warm,cool,null),DrawingDiagramLayout.layout(e.advancedDiagramGraph!!,GeometryRect(0.0,0.0,641.0,399.0)).nodes.map{it.paint})
        // Default wire schema omits new keys entirely. Ill-typed booleans cannot silently become a new override.
        val legacy=DrawingDiagramCodec.graph(stored);assertFalse(legacy.getJSONArray("nodes").getJSONObject(0).has("paint"))
        legacy.getJSONArray("nodes").getJSONObject(0).put("paint",JSONObject().put("bold","false"))
        assertTrue(runCatching{DrawingDiagramCodec.graph(legacy)}.isFailure)
    }

    @Test fun styleOnlyRepaintsHitRouteCacheButCornerEditReattachesToVisibleShape(){
        val cache=DiagramRouteCache()
        val g=graph.copy(nodes=graph.nodes.map{it.copy(paint=warm)})
        val firstPlan=cache.resolve(g,641,399,0.0)
        assertEquals(92.0,firstPlan.paths[0]!!.nodes.first().point.x,1e-6)
        val recolored=g.copy(nodes=g.nodes.map{it.copy(title="renamed",paint=warm.copy(fillColor="#AAFF00"))},edges=g.edges.map{it.copy(paint=first,arrow="both")})
        assertSame(firstPlan,cache.resolve(recolored,641,399,0.0))
        val round=g.copy(nodes=g.nodes.map{if(it.id=="a")it.copy(paint=warm.copy(cornerRadius=40.0))else it})
        val next=cache.resolve(round,641,399,0.0);assertNotSame(firstPlan,next)
        val p=next.paths[0]!!.nodes.first().point
        assertEquals(52.0+40.0/kotlin.math.sqrt(2.0),p.x,.12)
        assertEquals(57.0+40.0/kotlin.math.sqrt(2.0),p.y,.12)
        val half=cache.resolve(round,641,399,0.0,.5).paths[0]!!.nodes.first().point
        assertTrue(p.x+3<half.x&&half.x<92)
    }

    @Test fun physicalPickerFollowsActualDashesArrowWingsAndVisibleNodeSilhouettes(){
        val a=GeometryDiagramNode("a","",GeometryRect(10.0,30.0,20.0,20.0),"ellipse")
        val b=GeometryDiagramNode("b","",GeometryRect(140.0,30.0,20.0,20.0),"rectangle")
        val hole=GeometryDiagramNode("clear","",GeometryRect(10.0,30.0,20.0,20.0),"rectangle",AdvancedDiagramNodePaint(opacity=0.0))
        val d=GeometryDiagramEdge("dash","a","b","dashed","end",AdvancedDiagramEdgePaint(width=1.0))
        val g=GeometryDiagramGraph(listOf(a,b,hole),listOf(d,d.copy(id="hidden",paint=AdvancedDiagramEdgePaint(opacity=0.0))))
        val c=DiagramRouteCache();val map=c.prepareHitMap(g,192,100,AdvancedDiagramStyle(strokeWidth=.5))
        fun p(x:Number,y:Number)=GeometryPoint(x.toDouble(),y.toDouble())
        assertEquals(DrawingDiagramLayout.connector(g,d,base.cornerRadius),map.pathFor("dash"));assertNull(map.pathFor("hidden"))
        assertNull(map.nodeAt(p(11,31)));assertEquals("a",map.nodeAt(p(20,40)))
        assertEquals("dash",map.connectorAt(p(34,40),.1));assertNull(map.connectorAt(p(38,40),.1))
        assertEquals("dash",map.connectorAt(p(130,44.5),.1));assertNull(map.connectorAt(p(78,55),1.0))
        assertEquals("dash",map.connectorAt(p(38,40),1.6))
        val upper=c.prepareHitMap(g.copy(edges=listOf(d,d.copy(id="top"))),192,100,base);assertEquals("top",upper.connectorAt(p(34,40),.1))
        val b2=b.copy(rect=GeometryRect(140.0,90.0,20.0,20.0));val curved=g.copy(nodes=listOf(a,b2),edges=listOf(d.copy(style="curve",arrow="none")))
        val path=DrawingDiagramLayout.connector(curved,curved.edges.first());val n=path.nodes
        val point=n[0].point*(.75*.75*.75)+n[0].outgoing!!*(3*.75*.75*.25)+n[1].incoming!!*(3*.75*.25*.25)+n[1].point*(.25*.25*.25)
        assertEquals("dash",c.prepareHitMap(curved,192,140,base).connectorAt(point,.25))
    }
}
