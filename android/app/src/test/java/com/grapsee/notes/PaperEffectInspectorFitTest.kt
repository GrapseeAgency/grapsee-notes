package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperEffectInspectorFitTest {
    @Test fun measuredReferenceFitsWithoutShrinkingInteractiveTargets(){
        val actualBody=713f/2.25f
        val original=11+48+7+4*52+48+11
        val measured=11+48+4*52+48
        assertTrue(original>actualBody);assertTrue(measured<=actualBody)
        assertTrue(paperEffectInspectorFits(true,actualBody,1f,true))
        assertFalse(paperEffectInspectorFits(false,actualBody,1f,true))
        assertFalse(paperEffectInspectorFits(true,300f,1f,true))
        assertFalse(paperEffectInspectorFits(true,340f,1f,true))
        assertFalse(paperEffectInspectorFits(true,actualBody,1.25f,true))
        assertFalse(paperEffectInspectorFits(true,actualBody,1f,false))
    }
}
