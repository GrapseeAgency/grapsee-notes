package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperHueWheelPigmentTest{
    @Test fun measuredPaperHueOnlySpectrum(){
        assertEquals(listOf("#F14A4A","#F1F14A","#4AF14A","#4AF1F1","#4A4AF1","#F14AF1","#F14A4A"),
            (0..6).map{paperHueWheelPigment(it*60.0)})
        assertEquals("#F19E4A",paperHueWheelPigment(30.0))
    }
    @Test fun pickerRemainsFullGamutAndSelectedRgbUntouched(){
        val selected="#6923DA"
        val hsb=requireNotNull(AdvancedColourMath.toHSB(selected))
        assertEquals(selected,AdvancedColourMath.fromHSB(hsb.hue,hsb.saturation,hsb.brightness))
        assertNotEquals(selected,paperHueWheelPigment(hsb.hue))
        assertEquals("#FF0000",AdvancedColourMath.fromHSB(0.0,1.0,1.0))
        assertEquals("#000000",AdvancedColourMath.fromHSB(0.0,1.0,0.0))
    }
}
