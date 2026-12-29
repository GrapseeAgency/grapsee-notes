package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperCanvasDimensionPreviewTest {
    @Test fun actualLinkedDimensionsPreserveRatioWithoutSilentClamp(){
        assertEquals(AdvancedPaperDimensions(1800,1200),paperCanvasLinkedDimensions(2400,1600,1800.0,true,1.5))
        assertEquals(AdvancedPaperDimensions(900,600),paperCanvasLinkedDimensions(1800,1200,600.0,false,1.5))
        assertEquals(AdvancedPaperDimensions(1800,1600),paperCanvasLinkedDimensions(2400,1600,1800.0,true,null))
        assertNull(paperCanvasLinkedDimensions(2400,1600,4096.0,false,1.5))
        assertNull(paperCanvasLinkedDimensions(2400,1600,64.0,true,1.5))
        assertNull(paperCanvasLinkedDimensions(2400,1600,Double.NaN,true,1.5))
    }
    @Test fun actualCandidateMatchesExplicitResizeAndNeverTouchesSourceHistory(){
        val engine=DrawingEngine(DrawingDocument(width=2400,height=1600,background="#FFF4D8",resolutionDpi=300))
        assertTrue(engine.begin(DrawingPoint(.17,.23)));engine.append(DrawingPoint(.71,.65));assertTrue(engine.end())
        val source=engine.document;val beforeUndo=engine.canUndo
        val candidate=requireNotNull(paperCanvasDimensionCandidate(source,1800,1200,300))
        assertEquals(1800,candidate.width);assertEquals(1200,candidate.height)
        assertEquals(source.activeFrame,candidate.activeFrame);assertEquals(source,engine.document)
        assertEquals(beforeUndo,engine.canUndo)
        assertNull(paperCanvasDimensionCandidate(source,4097,1200,300))
        assertNull(paperCanvasDimensionCandidate(source,1800,1200,0))
        assertTrue(engine.setAdvancedPaperDimensions(1800,1200,300))
        assertEquals(candidate,engine.document);assertTrue(engine.undo());assertEquals(source,engine.document)
    }
    @Test fun genuineColorCaptionUsesGeneralFamilyNotFixtureIdentity(){
        assertEquals("Warm ivory",paperCanvasSurfaceLabel(DrawingDocument(background="#FFF7E2")))
        assertEquals("Warm ivory",paperCanvasSurfaceLabel(DrawingDocument(background="#FFF4D8")))
        assertEquals("Warm ivory",paperCanvasSurfaceLabel(DrawingDocument(background="#FAEBCB")))
        assertEquals("White",paperCanvasSurfaceLabel(DrawingDocument(background="#FFFFFF")))
        assertEquals("#AABBCC",paperCanvasSurfaceLabel(DrawingDocument(background="#AABBCC")))
        assertEquals("Transparent",paperCanvasSurfaceLabel(DrawingDocument(background="#FFF7E2",transparentPaper=true)))
    }
}
