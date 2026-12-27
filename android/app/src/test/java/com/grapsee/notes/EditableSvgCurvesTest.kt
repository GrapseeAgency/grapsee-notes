package com.grapsee.notes
import kotlin.math.*
import org.junit.Assert.*
import org.junit.Test

class EditableSvgCurvesTest {
    private fun nodes(d:String)=EditableSvgCurves.parse(d).contours.single().nodes
    private fun pt(x:Int,y:Int)=GeometryPoint(x.toDouble(),y.toDouble())
    @Test fun exactCubicSmoothAndQuadraticHandles() {
        val n=nodes("M10 20 c10 -12 30 -8 40 0 s30 10 40 0")
        assertEquals(listOf(pt(10,20),pt(50,20),pt(90,20)),n.map{it.point})
        assertEquals(pt(20,8),n[0].outgoing);assertEquals(pt(40,12),n[1].incoming)
        assertEquals(pt(60,28),n[1].outgoing);assertEquals(pt(80,30),n[2].incoming)
        val q=nodes("M0 0 Q30 60 60 0 T120 0")
        assertEquals(pt(20,40),q[0].outgoing);assertEquals(pt(40,40),q[1].incoming)
        assertEquals(pt(80,-40),q[1].outgoing);assertEquals(pt(100,-40),q[2].incoming)
    }
    @Test fun compactArcFlagsAndAnalyticQuarterCircle() {
        val n=nodes("M100 50a50 50 0 01-50 50");assertEquals(5,n.size)
        val region=GeometryRegion(listOf(GeometryPath(n,false)));assertEquals(region,EditableSvgCurves.parse(EditableSvgCurves.encode(region.contours)))
        for((a,b) in n.zipWithNext()) for(j in 0..100){
            val t=j/100.0;val s=1-t
            val x=a.point*(s*s*s)+a.outgoing!!*(3*t*s*s)+b.incoming!!*(3*t*t*s)+b.point*(t*t*t)
            assertEquals(50.0,hypot(x.x-50,x.y-50),.00002)
        }
        assertEquals(pt(100,50),n.first().point);assertEquals(pt(50,100),n.last().point)
    }
    @Test fun ellipseAndRoundedRectRemainEditable() {
        val e=EditableSvgCurves.ellipse(60.0,40.0,34.0,17.0)
        val n=e.contours.single().nodes;assertEquals(16,n.size);assertTrue(n.all{it.outgoing!=null&&it.incoming!=null})
        assertEquals(e,EditableSvgCurves.parse(EditableSvgCurves.encode(e.contours)))
        val r=EditableSvgCurves.rectangle(10.0,20.0,60.0,45.0,4.0,8.0);val b=DrawingGeometry.bounds(r.contours.single())
        assertEquals(10.0,b.x,1e-7);assertEquals(20.0,b.y,1e-7);assertEquals(60.0,b.width,1e-7);assertEquals(45.0,b.height,1e-7)
        assertTrue(r.contours.single().nodes.any{it.incoming!=null});assertEquals(r,EditableSvgCurves.parse(EditableSvgCurves.encode(r.contours)))
    }
    @Test fun topologyAndInvalidData(){
        val r=EditableSvgCurves.parse("M0 0 C3 0 3 4 4 4 C2 3 1 2 0 0Z M20 20L30 30")
        assertEquals(listOf(true,false),r.contours.map{it.closed});assertEquals(pt(1,2),r.contours[0].nodes[0].incoming)
        for(bad in listOf("M0 0 A5 5 0 21 8 2","C0 0 1 1 2 2","M0 0Q0 1 NaN 7","M0 0"+" L1 1".repeat(2050)))assertTrue(runCatching{EditableSvgCurves.parse(bad)}.isFailure)
        val unit=EditableSvgCurves.parse("M.1 .2Q.25 .55 .4 .2T.7 .2");assertEquals(unit,DrawingGeometryCodec.region(DrawingGeometryCodec.region(unit)))
    }
}
