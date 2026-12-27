package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class DrawingUiRoutingTest {
    @Test fun everyActualCatalogToolHasAnExplicitRealDestination(){
        assertTrue(DrawingCatalog.tools.size>=100)
        assertEquals(DrawingCatalog.tools.size,DrawingCatalog.tools.map{it.id}.distinct().size)
        val missing=DrawingCatalog.tools.filter{DrawingUiRouting.route(it)==null}.map{it.id}
        assertTrue("Unwired catalog tools: $missing",missing.isEmpty())
        val stale=DrawingUiRouting.declaredCommands()-DrawingCatalog.tools.map{it.id}.toSet()
        assertTrue("Command routes without actual catalog tools: $stale",stale.isEmpty())
        for(tool in DrawingCatalog.tools.filter{it.kind=="action"})assertNotEquals(tool.id,DrawingUiRoute.Canvas,DrawingUiRouting.route(tool))
        assertNull(DrawingUiRouting.route(DrawingTool("unknown.command","Unknown","effects","action","Not installed")))
    }
    @Test fun rasterPlacementPreservesRealPhysicalAspectAndFitsBothOrientations(){
        for((imageW,imageH) in listOf(2400 to 600,600 to 2400,752 to 947)){
            val (a,b)=fitDrawingImage(imageW,imageH,1080,1536)
            assertTrue(a.isValid()&&b.isValid())
            val renderedWidth=(b.x-a.x)*1080
            val renderedHeight=(b.y-a.y)*1536
            assertEquals(imageW.toDouble()/imageH,renderedWidth/renderedHeight,1e-9)
            assertTrue(renderedWidth<=1080*.8+1e-8&&renderedHeight<=1536*.8+1e-8)
        }
    }
    @Test fun highPriorityNativeWorkflowsHaveDedicatedRoutes(){
        val expected=mapOf("select.magic" to DrawingUiRoute.Canvas,"select.refine" to DrawingUiRoute.Selection,
            "layer.effect" to DrawingUiRoute.Effects,"paper.resolution" to DrawingUiRoute.Paper,"diagram.note" to DrawingUiRoute.Text,
            "import.psd" to DrawingUiRoute.Import,"export.svg" to DrawingUiRoute.Export,"preset.workspace" to DrawingUiRoute.Presets)
        expected.forEach{(id,route)->assertEquals(id,route,DrawingUiRouting.route(requireNotNull(DrawingCatalog.find(id))))}
    }
}
