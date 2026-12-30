package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperPressurePadAppearanceTest{
    @Test fun actualCalibrationPadOnlyHasOpaqueMeasuredThemePaper(){
        for(dark in listOf(false,true)){
            val document=paperDrawingDocument(dark).copy(background="#E5BBA0")
            val settings=AdvancedInputSettings(pressureCurve=listOf(0.0,.68,.87,1.0),pressureEnabled=true,tiltEnabled=true,palmRejection=true)
            val sample=paperPressureSampleDocument(document,settings)
            val pad=paperPressurePadDocument(sample.brush,settings,dark)
            assertTrue(pad.isValid())
            assertEquals(if(dark)"#232139"else"#F2EEF1",pad.background)
            assertEquals(false,pad.transparentPaper);assertFalse(pad.paperTexture)
            assertEquals(sample.brush,pad.brush);assertEquals(settings,pad.advancedInputSettings)
            assertTrue(pad.activeLayer.objects.isEmpty())
            assertEquals(true,sample.transparentPaper);assertEquals(3,sample.activeLayer.objects.size)
            assertEquals("#E5BBA0",document.background);assertTrue(document.activeLayer.objects.isEmpty())
            val actual=DrawingEngine(pad);val original=actual.document
            assertTrue(actual.begin(DrawingPoint(.3,.4,.25)));actual.append(DrawingPoint(.7,.5,.85));assertTrue(actual.end())
            assertNotEquals(original,actual.document);assertTrue(document.activeLayer.objects.isEmpty())
            assertTrue(actual.undo());assertEquals(original,actual.document)
        }
    }
}
