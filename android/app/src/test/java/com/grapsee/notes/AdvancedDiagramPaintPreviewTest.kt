package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class AdvancedDiagramPaintPreviewTest{
    @Test fun previewIsNormalizedIsolatedAndSparseAndApplyIsOneDocumentEdit(){
        val e=DrawingEngine();val originalGraph=GeometryDiagramGraph(listOf(
            GeometryDiagramNode("a","Ink",GeometryRect(10.0,25.0,90.0,60.0)),
            GeometryDiagramNode("b","Paper",GeometryRect(220.0,180.0,100.0,60.0))),listOf(GeometryDiagramEdge("e","a","b")))
        assertTrue(e.setAdvancedDiagramGraph(originalGraph));val before=e.document
        val paint=AdvancedDiagramNodePaint(fillColor="#034C78",bold=true)
        val draft=diagramPaintPreview(before,"a",true,paint,null)
        val actual=draft.activeLayer.advancedDiagramGraph!!
        assertEquals(before,e.document);assertTrue(actual.isValid(true));assertEquals(paint,actual.nodes.first().paint)
        assertEquals(before.activeLayer.advancedDiagramGraph!!.nodes.last(),actual.nodes.last())
        assertNull(actual.edges.single().paint);assertNull(paint.textColor)
        assertTrue(e.setDiagramNodePaint("a",paint));assertEquals(draft,e.document);assertTrue(e.undo());assertEquals(before,e.document)
        val ep=AdvancedDiagramEdgePaint(color="#115511",width=8.0)
        val edgeDraft=diagramPaintPreview(before,"e",false,null,ep);assertEquals(before,e.document)
        assertEquals(before.activeLayer.advancedDiagramGraph!!.nodes,edgeDraft.activeLayer.advancedDiagramGraph!!.nodes)
        assertTrue(e.setDiagramEdgePaint("e",ep));assertEquals(edgeDraft,e.document)
        assertEquals(before,diagramPaintPreview(e.document,"e",false,null,null));assertTrue(e.undo());assertEquals(before,e.document)
    }
}
