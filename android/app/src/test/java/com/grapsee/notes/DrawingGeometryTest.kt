package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
import kotlin.math.*
import kotlin.random.Random
class DrawingGeometryTest{
    private fun p(x:Double,y:Double)=GeometryPoint(x,y)
    private fun rect(x:Double,y:Double,w:Double,h:Double)=GeometryRect(x,y,w,h)
    private fun shape(x:Double,y:Double,w:Double,h:Double)=DrawingGeometry.shape("rectangle",rect(x,y,w,h))
    private fun r(p:GeometryPath)=GeometryRegion(listOf(p))
    private fun area(parts:List<GeometryRegion>)=parts.sumOf{DrawingGeometry.area(it)}
    private fun near(a:Double,b:Double,e:Double=1e-5)=assertEquals(a,b,e)
    @Test fun shapeLibraryHasDistinctRealGeometryAndCubicHandles(){
        val ids=listOf("rectangle","rounded-rectangle","circle","ellipse","triangle","diamond","pentagon","hexagon","octagon","polygon","star","burst","cloud","heart","crescent","line","arrow","double-arrow","curve","arc")
        val s=ids.map{DrawingGeometry.shape(it,rect(10.0,20.0,160.0,100.0),sides=if(it=="polygon")7 else 5)}
        assertTrue(s.all{it.isValid()});assertEquals(20,s.distinct().size);assertEquals(10,s[10].nodes.size);assertEquals(16,s[11].nodes.size);assertFalse(s[15].closed);assertNotNull(s[18].nodes.first().outgoing)
        val c=DrawingGeometry.bounds(s[2]);near(100.0,c.width,.1);near(100.0,c.height,.1)
        val e=DrawingGeometry.bounds(s[3]);near(160.0,e.width,.1);near(100.0,e.height,.1);near(PI*80*50,DrawingGeometry.area(r(s[3])),8.0)
        assertTrue(DrawingGeometry.area(r(s[1])) in 15000.0..16000.0);assertTrue(DrawingGeometry.area(r(s[14])) in 1000.0..16000.0)
    }
    @Test fun deCasteljauNodeSubdivisionPreservesCurveAndNodeOperations(){
        val path=DrawingGeometry.shape("curve",rect(0.0,0.0,200.0,140.0));val inserted=DrawingGeometry.insertNode(path,0,.33)
        val a=DrawingGeometry.flatten(path,.02);val b=DrawingGeometry.flatten(inserted,.02)
        fun err(x:List<GeometryPoint>,y:List<GeometryPoint>)=x.maxOf{v->(0 until y.lastIndex).minOf{DrawingGeometry.distanceToSegment(v,y[it],y[it+1])}}
        assertTrue(err(a,b)<.05&&err(b,a)<.05)
        val moved=DrawingGeometry.moveNode(inserted,1,inserted.nodes[1].point+p(10.0,20.0));assertEquals(inserted.nodes[1].outgoing!!+p(10.0,20.0),moved.nodes[1].outgoing)
        val sym=DrawingGeometry.setHandle(moved,1,true,moved.nodes[1].point+p(8.0,2.0),"symmetric");assertEquals(sym.nodes[1].point-p(8.0,2.0),sym.nodes[1].outgoing)
        val corner=DrawingGeometry.convertNode(sym,1,"corner");assertNull(corner.nodes[1].incoming);assertNull(corner.nodes[1].outgoing)
        assertEquals(2,DrawingGeometry.removeNode(sym,1).nodes.size);val pieces=DrawingGeometry.breakPath(moved,1);assertEquals(2,pieces.size);assertEquals(3,DrawingGeometry.joinPaths(pieces[1],pieces[0]).nodes.size)
        assertEquals(path.nodes.first().point,DrawingGeometry.reverse(path).nodes.last().point)
        val opened=DrawingGeometry.breakPath(shape(0.0,0.0,50.0,50.0),2).single();assertFalse(opened.closed);assertEquals(opened.nodes.first().point,opened.nodes.last().point)
    }
    @Test fun planarBooleanAreaOracleAndIndependentOccupancy(){
        val rng=Random(517);repeat(35){
            val ax=rng.nextInt(0,40).toDouble();val ay=rng.nextInt(0,40).toDouble();val bx=rng.nextInt(10,50).toDouble();val by=rng.nextInt(10,50).toDouble()
            val aw=rng.nextInt(12,50).toDouble();val ah=rng.nextInt(12,50).toDouble();val bw=rng.nextInt(12,50).toDouble();val bh=rng.nextInt(12,50).toDouble()
            val a=r(shape(ax,ay,aw,ah));val b=r(shape(bx,by,bw,bh));val overlap=max(0.0,min(ax+aw,bx+bw)-max(ax,bx))*max(0.0,min(ay+ah,by+bh)-max(ay,by));val aa=aw*ah;val ba=bw*bh
            for((op,v)in mapOf("union" to aa+ba-overlap,"subtract" to aa-overlap,"intersect" to overlap,"exclude" to aa+ba-2*overlap,"divide" to aa+ba-overlap)){
                val result=DrawingGeometry.combine(a,b,op);assertEquals("$op $ax,$ay,$aw,$ah $bx,$by,$bw,$bh",v,area(result),1e-5)
                for(i in 0..8)for(j in 0..8){val q=p(i*11+.371,j*11+.627);val x=q.x>ax&&q.x<ax+aw&&q.y>ay&&q.y<ay+ah;val y=q.x>bx&&q.x<bx+bw&&q.y>by&&q.y<by+bh
                    assertEquals("$op $q",when(op){"subtract"->x&&!y;"intersect"->x&&y;"exclude"->x!=y;else->x||y},result.any{DrawingGeometry.contains(it,q)})}
            }}
    }
    @Test fun booleanCompoundHoleDisjointTouchingAndNonConvex(){
        val a=r(shape(0.0,0.0,100.0,100.0));val b=r(shape(20.0,20.0,60.0,60.0));val hole=DrawingGeometry.combine(a,b,"subtract").single()
        assertEquals(2,hole.contours.size);near(6400.0,DrawingGeometry.area(hole));assertTrue(DrawingGeometry.contains(hole,p(5.0,5.0)));assertFalse(DrawingGeometry.contains(hole,p(50.0,50.0)))
        val disjoint=r(shape(140.0,0.0,20.0,20.0));near(10400.0,area(DrawingGeometry.combine(a,disjoint,"union")));assertTrue(DrawingGeometry.combine(a,disjoint,"intersect").isEmpty())
        for(q in listOf(r(shape(100.0,0.0,20.0,20.0)),r(shape(100.0,100.0,20.0,20.0))))near(10400.0,area(DrawingGeometry.combine(a,q,"union")))
        assertTrue(DrawingGeometry.combine(a,a,"exclude").isEmpty())
        val concave=GeometryPath(listOf(p(0.0,0.0),p(80.0,0.0),p(80.0,20.0),p(20.0,20.0),p(20.0,80.0),p(0.0,80.0)).map{GeometryNode(it)})
        near(700.0,area(DrawingGeometry.combine(r(concave),r(shape(10.0,10.0,40.0,40.0)),"intersect")))
        val compound=DrawingGeometry.combine(hole,disjoint,"union").single();assertFalse(DrawingGeometry.contains(compound,p(50.0,50.0)));near(6800.0,DrawingGeometry.area(compound))
    }
    @Test fun offsetAlignmentDistributionAndSingularRejection(){
        val path=shape(0.0,0.0,100.0,60.0);val out=DrawingGeometry.offset(path,10.0);val inset=DrawingGeometry.offset(path,-5.0)
        assertEquals(rect(-10.0,-10.0,120.0,80.0),DrawingGeometry.bounds(out));near(9600.0,DrawingGeometry.area(r(out)));near(4500.0,DrawingGeometry.area(r(inset)))
        assertThrows(IllegalArgumentException::class.java){DrawingGeometry.offset(path,-40.0)};assertThrows(IllegalArgumentException::class.java){DrawingGeometry.transform(path,scaleX=0.0)}
        val b=DrawingGeometry.bounds(DrawingGeometry.transform(path,translation=p(20.0,10.0),rotation=90.0));near(-40.0,b.x);near(10.0,b.y);near(60.0,b.width);near(100.0,b.height)
        val rects=listOf(rect(0.0,20.0,10.0,10.0),rect(30.0,2.0,20.0,15.0),rect(100.0,40.0,10.0,10.0));assertEquals(listOf(-18.0,0.0,-38.0),DrawingGeometry.align(rects,"top").map{it.y})
        val shifts=DrawingGeometry.distribute(rects,"horizontal");near(15.0,shifts[1].x);near(0.0,shifts[0].x);near(0.0,shifts[2].x)
    }
    @Test fun guideGridPerspectiveAndPhysicalUnitOracles(){
        val b=rect(0.0,0.0,100.0,80.0);val square=DrawingTechnicalGuides.grid(b,"square",20.0,divisions=2);assertEquals(20,square.size);assertEquals(8,DrawingTechnicalGuides.grid(b,"rectangular",25.0,40.0).size)
        near(10.0,DrawingTechnicalGuides.snap(p(23.0,11.0),square,5.0).y);assertEquals(p(25.0,15.0),DrawingTechnicalGuides.snap(p(25.0,15.0),square,2.0))
        val iso=DrawingTechnicalGuides.grid(b,"isometric",20.0);assertTrue(iso.size>10);val v=p(50.0,40.0);val one=DrawingTechnicalGuides.perspective(b,"one",listOf(v))
        assertTrue(one.count{l->l.nodes.any{(it.point-v).length()<1e-6}}>20)
        val two=DrawingTechnicalGuides.perspective(b,"two",listOf(p(-30.0,30.0),p(130.0,30.0)));val three=DrawingTechnicalGuides.perspective(b,"three",listOf(p(-30.0,30.0),p(130.0,30.0),p(50.0,-50.0)));val curved=DrawingTechnicalGuides.perspective(b,"curved",listOf(v))
        assertTrue(two.size>20&&three.size>two.size&&curved.size>one.size);assertTrue((one+two+three+curved+iso).flatMap{it.nodes}.all{it.point.x in -1e-6..100.000001&&it.point.y in -1e-6..80.000001})
        val m=DrawingTechnicalGuides.measure(p(0.0,0.0),p(300.0,400.0),100.0,"cm",10.0);near(127.0,m.length);near(76.2,m.dx);near(101.6,m.dy);near(53.13010235,m.angle)
        near(300.0,DrawingTechnicalGuides.convert(1.0,"in","px",300.0));assertThrows(IllegalArgumentException::class.java){DrawingTechnicalGuides.grid(b,"square",.00001)}
    }
    @Test fun normalizedCodecAndValidationWithoutRenormalizingUserPaths(){
        val path=DrawingGeometry.shape("ellipse",rect(.1,.2,.7,.6));val original=r(path);assertTrue(original.isValid(true));assertEquals(original,DrawingGeometryCodec.region(DrawingGeometryCodec.region(original)))
        val invalid=r(DrawingGeometry.moveNode(path,0,p(9.0,.3)));assertFalse(invalid.isValid(true));assertThrows(IllegalArgumentException::class.java){DrawingGeometryCodec.region(invalid)}
        assertThrows(IllegalArgumentException::class.java){DrawingGeometry.combine(r(DrawingGeometry.shape("line",rect(0.0,0.0,50.0,10.0))),original,"union")}
    }
}
