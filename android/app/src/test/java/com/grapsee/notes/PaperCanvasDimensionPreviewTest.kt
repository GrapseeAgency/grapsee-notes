package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.launch
import kotlinx.coroutines.cancelAndJoin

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
    @Test fun dimensionRequestUsesExactDocumentIdentityAndLatestRealWorkerOnly()=kotlinx.coroutines.runBlocking {
        val source=DrawingDocument(width=2400,height=1600,resolutionDpi=300)
        val first=PaperCanvasDimensionRequest(source,1800,1200,300)
        val latest=PaperCanvasDimensionRequest(source,1200,800,300)
        assertEquals(first,PaperCanvasDimensionRequest(source,1800,1200,300))
        assertNotEquals(first,PaperCanvasDimensionRequest(source.copy(),1800,1200,300))
        assertNotEquals(first,latest)
        assertTrue(latest.matches(source,1200,800,300))
        assertFalse(latest.matches(source.copy(),1200,800,300))
        val requests=kotlinx.coroutines.flow.MutableStateFlow<PaperCanvasDimensionRequest?>(first)
        val outcomes=mutableListOf<PaperCanvasDimensionOutcome>()
        val executor=java.util.concurrent.Executors.newSingleThreadExecutor()
        val dispatcher=executor.asCoroutineDispatcher()
        val blocker=java.util.concurrent.CountDownLatch(1)
        val ready=java.util.concurrent.CountDownLatch(1)
        executor.execute{ready.countDown();blocker.await()}
        assertTrue(ready.await(3,java.util.concurrent.TimeUnit.SECONDS))
        try{
            val collection=launch{collectPaperCanvasDimensionCandidates(requests,dispatcher){if(it!=null)outcomes.add(it)}}
            try{
                // The first actual request is blocked on the worker when a
                // newer dimensions input supersedes it; no old result can publish.
                kotlinx.coroutines.delay(100)
                requests.value=latest
                // Let the real collectLatest cancellation reach its queued
                // worker before releasing that blocked dispatcher.
                kotlinx.coroutines.delay(30)
                blocker.countDown()
                kotlinx.coroutines.withTimeout(5000){while(outcomes.none{it.request==latest})kotlinx.coroutines.delay(10)}
                assertEquals(listOf(latest),outcomes.map{it.request})
                val actual=outcomes.single().candidate
                assertEquals(paperCanvasDimensionCandidate(source,1200,800,300),actual)
                assertEquals(2400,source.width);assertEquals(1600,source.height)
            }finally{collection.cancelAndJoin()}
        }finally{blocker.countDown();dispatcher.close();executor.shutdownNow()}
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
