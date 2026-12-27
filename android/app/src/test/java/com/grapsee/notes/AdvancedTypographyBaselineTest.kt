package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.*

class AdvancedTypographyBaselineTest {
    @Test fun visiblePeakIsExactlyFontSizeTimesAmountAcrossArcAndWave(){
        val fs=48.0;val left=17.0;val y=125.0;val width=260.0
        val arc=AdvancedTypographyBaseline.points("arc",.5,fs,left,y,width)!!
        val wave=AdvancedTypographyBaseline.points("wave",.5,fs,left,y,width)!!
        val n=AdvancedTypographyBaseline.segmentCount
        assertEquals(193,arc.size);assertEquals(GeometryPoint(left,y),arc.first());assertEquals(GeometryPoint(left+width,y),arc.last())
        assertEquals(y-48.0,arc[n/2].y,1e-10);assertEquals(y-48.0,wave[n/4].y,1e-10);assertEquals(y+48.0,wave[3*n/4].y,1e-10)
        val reverse=AdvancedTypographyBaseline.points("wave",-.5,fs,left,y,width)!!
        for(i in wave.indices){assertEquals(2*y,wave[i].y+reverse[i].y,1e-9);assertEquals(wave[i].x,reverse[i].x,0.0)}
        val scaled=AdvancedTypographyBaseline.points("arc",.5,fs*.5,left*.5,y*.5,width*.5)!!
        for(i in arc.indices){assertEquals(arc[i].x*.5,scaled[i].x,1e-9);assertEquals(arc[i].y*.5,scaled[i].y,1e-9)}
        assertNull(AdvancedTypographyBaseline.points("none",.5,fs,left,y,width));assertNull(AdvancedTypographyBaseline.points("arc",0.0,fs,left,y,width));assertNull(AdvancedTypographyBaseline.points("wave",Double.NaN,fs,left,y,width))
        assertNull(AdvancedTypographyBaseline.points("wave",.5,fs,left,y,0.0))
    }
    @Test fun actualArcLengthAndPhysicalPlacementHaveIndependentAnalyticOracle(){
        val width=192.0;val amp=48.0;val points=AdvancedTypographyBaseline.points("arc",.5,48.0,0.0,0.0,width)!!
        val d=AdvancedTypographyBaseline.distances(points)!!
        // Integral of sqrt(width² + (4A*(2t-1))²), t=0…1.
        val b=4*amp;val exact=(sqrt(width*width+b*b)+(width*width/b)*asinh(b/width))/2
        assertEquals(exact,d.last(),.005)
        val middle=AdvancedTypographyBaseline.placement(points,d,d.last()/2)!!
        assertEquals(width/2,middle.point.x,1e-8);assertEquals(-amp,middle.point.y,1e-8);assertTrue(abs(middle.angleRadians)<.02)
        assertEquals(points.first(),AdvancedTypographyBaseline.placement(points,d,-50.0)!!.point)
        assertEquals(points.last(),AdvancedTypographyBaseline.placement(points,d,1e7)!!.point)
        assertNull(AdvancedTypographyBaseline.distances(listOf(GeometryPoint(1.0,2.0),GeometryPoint(1.0,2.0))))
    }
    @Test fun bengaliDrawingTitleAndShapedTextStayEditableAcrossProjectRoundTrip(){
        val title="বসন্তের দিন";val original="ঝিল্লি | Quiet Days";val revised="ঝিল্লি | Edited Quiet Days"
        val engine=DrawingEngine(DrawingDocument(title=title,width=1024,height=640))
        val style=AdvancedTextStyle(fontSize=48.0,warp="wave",warpAmount=.5,letterCase="original",tracking=1.0)
        assertTrue(engine.insertAdvancedText(original,GeometryPoint(120.0,240.0),style));val id=engine.selection.single();val first=engine.document
        val decoded=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(first));assertEquals(first,decoded);assertEquals(title,decoded.title);assertEquals(original,decoded.activeLayer.objects.single().text)
        assertTrue(engine.updateAdvancedText(id,revised,GeometryPoint(120.0,240.0),style.copy(warp="arc",family="noto-serif-bengali")))
        val second=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document));assertEquals(title,second.title);assertEquals(id,second.activeLayer.objects.single().id);assertEquals(revised,second.activeLayer.objects.single().text);assertEquals("arc",second.activeLayer.objects.single().advancedText!!.warp);assertEquals("noto-serif-bengali",second.activeLayer.objects.single().advancedText!!.family)
        assertTrue(engine.undo());assertEquals(first,engine.document);assertTrue(engine.redo());assertEquals(second,engine.document)
    }
}
