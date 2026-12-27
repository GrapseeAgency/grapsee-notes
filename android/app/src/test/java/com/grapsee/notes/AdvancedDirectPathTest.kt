package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test

class AdvancedDirectPathTest {
    private fun p(x:Double,y:Double)=DrawingPoint(x,y)
    private fun place(s:AdvancedDirectPath,e:DrawingEngine,x:Double,y:Double,dx:Double=0.0,dy:Double=0.0){
        assertTrue(s.begin(e,p(x,y),12.0));s.move(e,p(x+dx,y+dy));assertTrue(s.end(e,p(x+dx,y+dy)))
    }
    @Test fun tappedCornerDraggedSymmetricHandlesFinishOpenCreatesExactlyOneHistoryItem(){
        val e=DrawingEngine();val s=AdvancedDirectPath();s.use(AdvancedDirectPath.Mode.PEN)
        place(s,e,.1,.3);place(s,e,.5,.4,.06,.07);assertFalse(e.canUndo)
        val draft=s.draft(e.document);assertNull(draft.first().incoming);assertEquals("symmetric",draft[1].mode)
        assertTrue(s.finish(e,false));val id=e.selection.single();val region=e.advancedVectorRegion(id)!!;val path=region.contours.single()
        assertFalse(path.closed);assertEquals(2,path.nodes.size);assertEquals(draft[1].outgoing!!.x,path.nodes[1].outgoing!!.x,.00001)
        assertTrue(e.undo());assertTrue(e.document.activeLayer.objects.isEmpty());assertFalse(e.canUndo)
        assertTrue(e.redo());assertEquals(region,e.advancedVectorRegion(id))
    }
    @Test fun tapFirstClosesWithoutDuplicatingAnchorAndInterruptedFingerDoesNotMark(){
        val e=DrawingEngine();val s=AdvancedDirectPath();s.use(AdvancedDirectPath.Mode.PEN)
        place(s,e,.15,.3);place(s,e,.6,.3);assertTrue(s.begin(e,p(.2,.4),12.0));s.cancelPointer()
        assertEquals(2,s.count);place(s,e,.4,.7);place(s,e,.15,.3)
        val path=e.advancedVectorRegion(e.selection.single())!!.contours.single()
        assertTrue(path.closed);assertEquals(3,path.nodes.size)
    }
    @Test fun nodeAndHandleUseLiveGeometryAndEndIsSingleHistoryBoundary(){
        val e=DrawingEngine();val s=AdvancedDirectPath();s.use(AdvancedDirectPath.Mode.PEN)
        place(s,e,.15,.3);place(s,e,.5,.4,.1,.09);assertTrue(s.finish(e,false))
        val id=e.selection.single();val saved=e.advancedVectorRegion(id)!!
        assertTrue(s.begin(e,p(.5,.4),10.0));s.move(e,p(.55,.45));val pre=s.edited(e.document)!!
        assertEquals(saved,e.advancedVectorRegion(id));assertTrue(s.end(e,p(.55,.45)))
        val current=e.advancedVectorRegion(id)!!.contours.single().nodes.last()
        assertEquals(pre.contours.single().nodes.last().point.x,current.point.x,.0001)
        assertTrue(s.begin(e,p(.65,.54),10.0));assertEquals("out",s.cursor!!.part)
        s.move(e,p(.72,.56));s.cancelPointer();assertEquals(current,e.advancedVectorRegion(id)!!.contours.single().nodes.last())
        assertTrue(s.begin(e,p(.65,.54),10.0));assertTrue(s.end(e,p(.72,.56)))
        val v=e.advancedVectorRegion(id)!!.contours.single().nodes.last()
        assertEquals(2*v.point.x,v.incoming!!.x+v.outgoing!!.x,.00001)
        assertTrue(e.undo());assertEquals(current,e.advancedVectorRegion(id)!!.contours.single().nodes.last());assertTrue(e.undo());assertEquals(saved,e.advancedVectorRegion(id))
    }
    @Test fun previewIsRenderedInTheOriginalLayerWithoutCommittingIntermediateChanges(){
        val e=DrawingEngine();val s=AdvancedDirectPath();s.use(AdvancedDirectPath.Mode.PEN)
        place(s,e,.2,.3);place(s,e,.5,.4);assertTrue(s.finish(e,false));val original=e.document
        assertTrue(s.begin(e,p(.5,.4),10.0));s.move(e,p(.65,.5))
        val preview=s.preview(original);assertNotSame(original,preview);assertSame(preview,s.preview(original));assertSame(original,e.document)
        assertEquals(original.activeLayer.objects.single().id,preview.activeLayer.objects.single().id)
        s.move(e,p(.66,.5));assertNotSame(preview,s.preview(original));s.cancelPointer();assertSame(original,s.preview(original))
    }
    @Test fun switchingLayerOrLockDoesNotRedirectOrCommitDraft(){
        val e=DrawingEngine();val s=AdvancedDirectPath();val first=e.document.activeLayer.id;s.use(AdvancedDirectPath.Mode.PEN)
        place(s,e,.2,.3);place(s,e,.8,.4);assertTrue(e.addLayer());assertFalse(s.finish(e,false));assertTrue(e.document.activeLayer.objects.isEmpty())
        assertTrue(e.selectLayer(first));assertTrue(e.setLayer(first,locked=true));assertFalse(s.finish(e,false));assertEquals(2,s.count)
        assertTrue(e.setLayer(first,locked=false));assertTrue(s.undoAnchor());assertFalse(s.finish(e,false));s.discard();assertEquals(0,s.count)
    }
}
