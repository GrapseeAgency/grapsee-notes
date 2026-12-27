package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedGuideStateTest{
    private fun p(x:Double,y:Double)=GeometryPoint(x,y)
    @Test fun portableGuideSettingsActualPathsAndNormalizedVanishingPoint(){
        val s=AdvancedGuideState(mode="perspective",perspectiveKind="two",vanishingPoints=listOf(p(-.25,.4),p(1.25,.4)),symmetry="vertical",measurementUnit="mm",measurementScale=2.0)
        assertTrue(s.isValid());assertEquals(s,AdvancedGuideCodec.decode(AdvancedGuideCodec.encode(s)));val flags=s.copy(snapObjects=true,dynamicPerspective=true);assertEquals(flags,AdvancedGuideCodec.decode(AdvancedGuideCodec.encode(flags)));assertNull(AdvancedGuideCodec.decode(AdvancedGuideCodec.encode(s)).snapObjects);val a=s.paths(800,600);val b=s.paths(1600,1200);assertTrue(a.size>20&&a.size==b.size)
        for(i in a.indices)for(j in a[i].nodes.indices){assertEquals(a[i].nodes[j].point.x*2,b[i].nodes[j].point.x,1e-6);assertEquals(a[i].nodes[j].point.y*2,b[i].nodes[j].point.y,1e-6)}
        assertTrue(a.any{it.nodes.all{n->kotlin.math.abs(n.point.x-400)<1e-6}});assertFalse(s.copy(vanishingPoints=listOf(p(.5,.5))).isValid());assertThrows(IllegalArgumentException::class.java){s.copy(mode="square",spacingX=1.0,spacingY=1.0,divisions=32).paths(4096,4096)}
    }
    @Test fun realGridAndSmartIntersectionSnapAndDisabledNoOp(){
        val g=AdvancedGuideState(mode="rectangular",spacingX=20.0,spacingY=30.0,gridSnap=true);assertEquals(p(40.0,60.0),g.snap(p(43.0,56.0),100,120,6.0));assertEquals(p(43.0,56.0),g.copy(gridSnap=false).snap(p(43.0,56.0),100,120,6.0))
        val s=AdvancedGuideState(mode="none",symmetry="both",smartSnap=true);assertEquals(p(50.0,60.0),s.snap(p(53.0,56.0),100,120,6.0));assertEquals(p(50.0,56.0),s.copy(smartSnap=false,guideSnap=true).snap(p(53.0,56.0),100,120,6.0))
        assertEquals(listOf(p(20.0,30.0),p(20.0,90.0),p(80.0,30.0),p(80.0,90.0)),s.mirrors(p(20.0,30.0),100,120));assertEquals(listOf(p(50.0,60.0)),s.mirrors(p(50.0,60.0),100,120))
    }
    @Test fun actualPhysicalRulerTicksMeasurementsAndArbitraryReflection(){
        val t=DrawingTechnicalGuides.rulerTicks(600.0,300.0,"in",1.0,5);assertEquals(11,t.size);assertEquals(60.0,t[1].position,1e-9);assertFalse(t[1].major);assertEquals(300.0,t[5].position,1e-9);assertEquals(1.0,t[5].value,1e-9);assertTrue(t[5].major)
        assertEquals(50.8,AdvancedGuideState(measurementUnit="mm",measurementScale=2.0).measurement(p(0.0,0.0),p(300.0,0.0),300.0).length,1e-8)
        val r=DrawingTechnicalGuides.reflect(p(4.0,1.0),p(0.0,0.0),45.0);assertEquals(1.0,r.x,1e-8);assertEquals(4.0,r.y,1e-8)
    }
}
