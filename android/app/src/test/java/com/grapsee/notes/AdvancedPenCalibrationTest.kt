package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test

class AdvancedPenCalibrationTest{
    @Test fun medianIsInDocumentPixelsOnLetterboxedPaperNotWholeScreen(){
        val w=1080;val h=1536;val view=PenPadViewport(480.0,220.0,w,h)
        assertTrue(view.left>0);assertNull(view.onPaper(3.0,3.0))
        val e=DrawingEngine(DrawingDocument(width=w,height=h));val old=e.document
        var progress=AdvancedPenCalibration()
        for((index,offset) in listOf(GeometryPoint(3.0,-5.0),GeometryPoint(5.0,-3.0),GeometryPoint(4.0,-4.0)).withIndex()){
            val raw=GeometryPoint(progress.target.x-offset.x/w,progress.target.y-offset.y/h)
            val actual=view.onPad(raw);val sample=progress.sample(view.onPaper(actual.x,actual.y),true,w,h)
            progress=sample.next
            if(index<2){assertNull(sample.offset);assertSame(old,e.document)}
            else{val final=sample.offset!!;assertEquals(4.0,final.x,1e-8);assertEquals(-4.0,final.y,1e-8)
                assertTrue(e.setAdvancedInputSettings(e.advancedInputSettings.copy(offsetX=final.x,offsetY=final.y)))}
        }
        val pen=e.advancedInputSettings.calibrated(DrawingPoint(.5,.5,.4,.3),w,h,true)
        assertEquals(.5+4.0/w,pen.x,1e-9);assertEquals(.5-4.0/h,pen.y,1e-9)
        val touch=DrawingPoint(.5,.5,.2,.8);assertEquals(touch,e.advancedInputSettings.calibrated(touch,w,h,false))
        assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)))
    }
    @Test fun farFingerNonfiniteOrInconsistentSamplesCannotReplaceThePriorOffset(){
        var c=AdvancedPenCalibration();val w=1200;val h=600
        assertTrue(c.sample(c.target,false,w,h).next.accepted.isEmpty())
        assertTrue(c.sample(GeometryPoint(Double.NaN,.5),true,w,h).next.accepted.isEmpty())
        val far=c.sample(GeometryPoint(0.0,0.0),true,w,h);assertNull(far.offset);assertEquals(c,far.next)
        for(dx in listOf(-24.0,0.0,24.0)){
            val r=c.sample(GeometryPoint(c.target.x-dx/w,c.target.y),true,w,h);assertNull(r.offset);c=r.next
        }
        assertTrue(c.accepted.isEmpty())
        assertNull(c.sample(null,true,w,h).offset)
    }
}
