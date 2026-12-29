package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperDiagramBranchPlacementTest {
    private fun node(id:String,x:Double,y:Double,w:Double,h:Double)=GeometryDiagramNode(id,id,GeometryRect(x,y,w,h))
    private fun proofGraph():GeometryDiagramGraph {
        val old=listOf(node("root",354.0,222.0,296.0,100.0),node("folders",56.0,76.0,228.0,84.0),
            node("checklists",56.0,384.0,228.0,84.0),node("templates",716.0,76.0,228.0,84.0),
            node("sketches",716.0,384.0,228.0,84.0))
        return GeometryDiagramGraph(old,old.drop(1).map{GeometryDiagramEdge("edge-${it.id}","root",it.id)},"concept-map","root")
    }
    private fun engine(g:GeometryDiagramGraph,w:Int=1004,h:Int=564):DrawingEngine {
        val stored=AdvancedDiagramState.normalized(g,w,h)
        val blank=DrawingDocument(width=w,height=h)
        val frame=blank.activeFrame;val layer=blank.activeLayer.copy(advancedDiagramGraph=stored,advancedDiagramStyle=AdvancedDiagramStyle())
        return DrawingEngine(blank.copy(frames=listOf(frame.copy(layers=listOf(layer)))))
    }
    @Test fun exactManualDiagramAddsOneBranchWithoutMovingOldNodesAndUndoesExactly(){
        val source=proofGraph();val engine=engine(source);val before=engine.document
        val prior=before.activeLayer.advancedDiagramGraph!!
        val new=node("branch",0.0,0.0,210.84,50.76);val edge=GeometryDiagramEdge("edge-new","root",new.id)
        val paper=GeometryRect(50.2,28.2,903.6,507.6)
        assertTrue(runCatching{DrawingDiagramLayout.layout(source.copy(nodes=source.nodes+new,edges=source.edges+edge),paper)}.isFailure)
        assertFalse(engine.canUndo)
        assertTrue(engine.appendPaperDiagramNode(new,edge,"concept-map",AdvancedDiagramStyle()))
        val after=engine.document;val updated=after.activeLayer.advancedDiagramGraph!!
        assertEquals(prior.nodes,updated.nodes.dropLast(1));assertEquals(prior.edges,updated.edges.dropLast(1));assertEquals(edge,updated.edges.last())
        assertEquals(prior.rootId,updated.rootId);assertEquals(prior.kind,updated.kind)
        val actual=engine.advancedDiagramGraph!!.nodes.last().rect
        assertTrue(actual.x>=paper.x-1e-6&&actual.y>=paper.y-1e-6&&actual.x+actual.width<=paper.x+paper.width+1e-6&&actual.y+actual.height<=paper.y+paper.height+1e-6)
        source.nodes.forEach{val r=it.rect;assertTrue(actual.x+actual.width+16<=r.x+1e-6||actual.x>=r.x+r.width+16-1e-6||actual.y+actual.height+16<=r.y+1e-6||actual.y>=r.y+r.height+16-1e-6)}
        assertEquals(updated.nodes.last().id,"branch")
        assertTrue(engine.undo());assertEquals(before,engine.document);assertFalse(engine.canUndo);assertTrue(engine.canRedo)
        assertTrue(engine.redo());assertEquals(after,engine.document)
    }
    @Test fun noFreeRoomAndStaleEdgeAreAtomicAndKeepTheExactPriorDocument(){
        val g=GeometryDiagramGraph(listOf(node("root",5.0,5.0,90.0,90.0)),emptyList(),"mind-map","root")
        val engine=engine(g,100,100);val before=engine.document
        val new=node("branch",0.0,0.0,24.0,20.0);val style=AdvancedDiagramStyle()
        assertFalse(engine.appendPaperDiagramNode(new,GeometryDiagramEdge("bad","missing","branch"),"mind-map",style))
        assertEquals(before,engine.document);assertFalse(engine.canUndo)
        assertFalse(engine.appendPaperDiagramNode(new,GeometryDiagramEdge("new","root","branch"),"mind-map",style))
        assertTrue(engine.lastError.orEmpty().contains("No free room"))
        assertEquals(before,engine.document);assertFalse(engine.canUndo)
    }
    @Test fun deterministicNearestFreePositionAndValidFirstNode(){
        val g=proofGraph();val size=GeometryRect(0.0,0.0,210.84,50.76);val paper=GeometryRect(50.2,28.2,903.6,507.6)
        val a=DrawingDiagramLayout.paperFreeBranchRect(g.nodes,size,paper,g.nodes.first().rect.center,16.0)
        assertNotNull(a);assertEquals(a,DrawingDiagramLayout.paperFreeBranchRect(g.nodes.reversed(),size,paper,g.nodes.first().rect.center,16.0))
        val engine=DrawingEngine(DrawingDocument(width=600,height=400));val before=engine.document
        assertTrue(engine.appendPaperDiagramNode(node("first",0.0,0.0,126.0,36.0),null,"mind-map",AdvancedDiagramStyle()))
        val actual=engine.advancedDiagramGraph!!
        assertEquals("first",actual.rootId);assertEquals(GeometryPoint(300.0,200.0),actual.nodes.single().rect.center);assertTrue(actual.edges.isEmpty())
        assertTrue(engine.undo());assertEquals(before,engine.document)
    }
}
