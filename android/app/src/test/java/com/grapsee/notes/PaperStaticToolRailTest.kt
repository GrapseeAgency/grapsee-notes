package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperStaticToolRailTest{
    @Test fun realStaticRouteDispatchesCanvasAndOtherDestinationsExactlyOnce(){
        var canvas=0;var more=0;val pages=mutableListOf<AdvancedDrawingPage>();val tools=mutableListOf<String>()
        fun choose(id:String)=paperStaticToolRailAction(id,{canvas++},{pages+=it},{tools+=it},{more++})
        choose("pan");choose("brush");choose("eraser");choose("selection");choose("vector-paths");choose("typography");choose("workspaces");choose("unknown")
        assertEquals(1,canvas);assertEquals(1,more)
        assertEquals(listOf(AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.Selection,AdvancedDrawingPage.VectorPaths,AdvancedDrawingPage.Typography),pages)
        assertEquals(listOf("erase.hard"),tools)
    }
    @Test fun leavingIndependentTestPadDoesNotChangeGenuineBrushDraftOrStoredInput(){
        val engine=DrawingEngine(paperDrawingDocument(false))
        assertTrue(engine.updateAdvancedBrushSettings(engine.advancedBrushState.selectedProfile.settings.copy(taper=.73)))
        assertTrue(engine.setAdvancedInputSettings(engine.advancedInputSettings.copy(tiltEnabled=false,drawingHand="left")))
        val original=engine.document;val oldBrushUndo=engine.canUndoAdvancedBrushEdit
        var canvas=0
        paperStaticToolRailAction("pan",{canvas++},{fail("Unexpected page")},{fail("Unexpected tool")},{fail("Unexpected menu")})
        assertEquals(1,canvas);assertSame(original,engine.document)
        assertEquals(.73,engine.advancedBrushState.selectedProfile.settings.taper!!,.001)
        assertEquals("left",engine.advancedInputSettings.drawingHand);assertEquals(false,engine.advancedInputSettings.tiltEnabled)
        assertEquals(oldBrushUndo,engine.canUndoAdvancedBrushEdit)
    }
}
