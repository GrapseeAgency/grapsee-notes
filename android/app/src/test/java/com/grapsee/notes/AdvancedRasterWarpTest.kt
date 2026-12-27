package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
import kotlin.math.*
class AdvancedRasterWarpTest{
    private fun p(x:Double,y:Double)=GeometryPoint(x,y)
    private fun pixel(x:Int,y:Int)=0xff000000.toInt() or (x*10 shl 16) or (y*10 shl 8) or 31
    private fun data()=IntArray(256){pixel(it%16,it/16)}
    private fun quad(w:Double,h:Double)=listOf(p(0.0,0.0),p(w,0.0),p(w,h),p(0.0,h))
    @Test fun exactIdentityAndTranslationAndTransparentPadding(){
        val src=data();assertArrayEquals(src,AdvancedRasterWarp.perspective(src,16,16,quad(16.0,16.0)));val alpha=intArrayOf(0x00abcdef,0xff102030.toInt());assertArrayEquals(alpha,AdvancedRasterWarp.perspective(alpha,2,1,quad(2.0,1.0)))
        val r=AdvancedRasterWarp.perspective(src,16,16,quad(16.0,16.0).map{it+p(2.0,3.0)},20,20)
        for(y in 0 until 20)for(x in 0 until 20)assertEquals("Translated pixel $x,$y",if(x in 2..17&&y in 3..18)pixel(x-2,y-3)else 0,r[y*20+x])
    }
    @Test fun trueProjectiveMappingNotAffineAndAlphaCorrectSampling(){
        val src=data();val r=AdvancedRasterWarp.perspective(src,16,16,listOf(p(0.0,0.0),p(16.0,0.0),p(8.0,8.0),p(0.0,8.0)))
        for(y in 1..5)for(x in 1..6){val py=y+.5;val px=x+.5;val v=py/(16-py);val u=px*(1+v)/16;val got=r[y*16+x];assertEquals(255,got ushr 24);assertTrue(abs(((u*16-.5)*10).roundToInt()-((got ushr 16) and 255))<=1);assertTrue(abs(((v*16-.5)*10).roundToInt()-((got ushr 8) and 255))<=1)}
        assertEquals(0,r[10*16+10]);val off=AdvancedRasterWarp.perspective(src,16,16,listOf(p(10.0,0.0),p(20.0,0.0),p(30.0,20.0),p(15.0,10.0)),32,24)
        val xx=15.5;val yy=5.5;val den=10/(xx-.5*yy);val u=2*(1-den);val v=yy*den/10;val got=off[5*32+15];assertEquals(255,got ushr 24);assertTrue(abs(((u*16-.5)*10).roundToInt()-((got ushr 16) and 255))<=1);assertTrue(abs(((v*16-.5)*10).roundToInt()-((got ushr 8) and 255))<=1)
        val a=AdvancedRasterWarp.perspective(intArrayOf(0xffff0000.toInt(),0x000000ff),2,1,quad(4.0,1.0),4,1)[1];assertEquals(191,a ushr 24);assertEquals(255,(a ushr 16) and 255);assertEquals(0,a and 255)
    }
    @Test fun meshGridActualInteriorDeformationAndFoldRejection(){
        val src=data();val grid=(0..2).flatMap{y->(0..2).map{x->p(8.0*x,8.0*y)}};assertArrayEquals(src,AdvancedRasterWarp.mesh(src,16,16,3,3,grid))
        val w=grid.toMutableList();w[4]=p(12.5,10.5);val r=AdvancedRasterWarp.mesh(src,16,16,3,3,w);assertNotEquals(src[10*16+12],r[10*16+12]);assertTrue(abs(75-((r[10*16+12] ushr 16) and 255))<=1);assertTrue(abs(75-((r[10*16+12] ushr 8) and 255))<=1);assertTrue(r.all{it ushr 24==255})
        val f=grid.toMutableList();f[4]=p(30.0,30.0);assertThrows(IllegalArgumentException::class.java){AdvancedRasterWarp.mesh(src,16,16,3,3,f)};assertThrows(IllegalArgumentException::class.java){AdvancedRasterWarp.perspective(src,16,16,listOf(p(0.0,0.0),p(16.0,16.0),p(16.0,0.0),p(0.0,16.0)))}
    }
    @Test fun liquifyLocalRealDisplacementAndIdentityAndLimits(){
        val src=data();val c=p(8.5,8.5);val d=p(2.0,0.0);assertArrayEquals(src,AdvancedRasterWarp.liquify(src,16,16,c,d,5.0,0.0));val r=AdvancedRasterWarp.liquify(src,16,16,c,d,5.0,1.0);assertEquals(pixel(6,8),r[8*16+8]);var changed=0
        for(y in 0..15)for(x in 0..15){if((p(x+.5,y+.5)-c).length()>=5.0)assertEquals(src[y*16+x],r[y*16+x])else if(src[y*16+x]!=r[y*16+x])changed++};assertTrue(changed>20);assertThrows(IllegalArgumentException::class.java){AdvancedRasterWarp.liquify(src,16,16,c,p(8.0,0.0),5.0,1.0)};assertThrows(IllegalArgumentException::class.java){AdvancedRasterWarp.perspective(src,16,16,quad(16.0,16.0),2049,1)}
    }
}
