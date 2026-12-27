package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.util.Base64
import kotlin.math.abs

/** Real native Bitmap/Canvas codec paths, independently decoded pixel outputs. */
@RunWith(AndroidJUnit4::class)
class AdvancedGeometryMediaNativeTest{
    private fun p(x:Double,y:Double)=GeometryPoint(x,y)
    private fun ramp(x:Int,y:Int)=Color.argb(255,x*10,y*10,31)
    private fun fixture():String{
        val pixels=IntArray(16*16){ramp(it%16,it/16)}
        val b=Bitmap.createBitmap(pixels,16,16,Bitmap.Config.ARGB_8888)
        return try{val bytes=ByteArrayOutputStream().use{out->assertTrue(b.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()};Base64.getEncoder().encodeToString(bytes)}finally{b.recycle()}
    }
    private fun doc(layer:DrawingLayer)=DrawingDocument(width=128,height=128,transparentPaper=true,paperTexture=false,frames=listOf(DrawingFrame(layers=listOf(layer))))
    private fun decode(s:String):Bitmap{val bytes=Base64.getDecoder().decode(s);return checkNotNull(BitmapFactory.decodeByteArray(bytes,0,bytes.size))}
    @Test fun nativeWarpDecodesActualSelectedImageAndReturnsRealPixelsWithoutMutatingArtwork(){
        val source=fixture()
        val image=DrawingObject(kind="image",toolId="import.image",points=listOf(DrawingPoint(.2,.2),DrawingPoint(.7,.7)),imageBase64=source)
        val layer=DrawingLayer(objects=listOf(image));val document=doc(layer)
        assertTrue(document.isValid());assertEquals(16 to 16,AdvancedRasterWarpMedia.dimensions(document,image.id))
        val perspective=AdvancedRasterWarpMedia.prepare(document,image.id,"perspective",points=listOf(p(0.0,0.0),p(16.0,0.0),p(8.0,8.0),p(0.0,8.0)))
        assertEquals(image,perspective.original);assertEquals(image.id,perspective.objectId);assertEquals(source,document.activeLayer.objects.single().imageBase64)
        val b=decode(perspective.pngBase64)
        try{
            assertEquals(16,b.width);assertEquals(16,b.height);assertEquals(0,Color.alpha(b.getPixel(10,10)))
            val x=5.5;val y=3.5;val v=y/(16-y);val u=x*(1+v)/16;val c=b.getPixel(5,3)
            assertEquals(255,Color.alpha(c));assertTrue(abs(Color.red(c)-(u*16-.5)*10)<=1.1);assertTrue(abs(Color.green(c)-(v*16-.5)*10)<=1.1)
        }finally{b.recycle()}
        val grid=(0..2).flatMap{y->(0..2).map{x->p(x*8.0,y*8.0)}}.toMutableList();grid[4]=p(12.5,10.5)
        val mesh=decode(AdvancedRasterWarpMedia.prepare(document,image.id,"mesh",points=grid,columns=3,rows=3).pngBase64)
        try{val c=mesh.getPixel(12,10);assertTrue(abs(Color.red(c)-75)<=1);assertTrue(abs(Color.green(c)-75)<=1);assertEquals(255,Color.alpha(c))}finally{mesh.recycle()}
        val liquid=decode(AdvancedRasterWarpMedia.prepare(document,image.id,"liquify",center=p(8.5,8.5),delta=p(2.0,0.0),radius=5.0).pngBase64)
        try{assertEquals(ramp(6,8),liquid.getPixel(8,8));assertEquals(ramp(0,0),liquid.getPixel(0,0))}finally{liquid.recycle()}
        assertThrows(IllegalArgumentException::class.java){AdvancedRasterWarpMedia.prepare(document,image.id,"perspective",points=listOf(p(0.0,0.0),p(16.0,0.0),p(16.0,16.0),p(0.0,16.0)))}
        assertThrows(IllegalArgumentException::class.java){AdvancedRasterWarpMedia.prepare(doc(layer.copy(locked=true)),image.id,"liquify",center=p(8.5,8.5),delta=p(2.0,0.0),radius=5.0)}
    }
    @Test fun actualLayerGraphDrawsRealNodesLabelsAndAttachedConnectorAfterMove(){
        val graph=GeometryDiagramGraph(nodes=listOf(
            GeometryDiagramNode("a","A",GeometryRect(.10,.20,.28,.22),"rectangle"),
            GeometryDiagramNode("b","B",GeometryRect(.62,.20,.28,.22),"rectangle")),edges=listOf(GeometryDiagramEdge("edge","a","b","straight","end")),rootId="a")
        val style=AdvancedDiagramStyle(fillColor="#E8E1C9",strokeColor="#6B794D",textColor="#263324",strokeWidth=2.0,fontSize=16.0,connectorWidth=3.0,cornerRadius=0.0)
        val layer=DrawingLayer(advancedDiagramGraph=graph,advancedDiagramStyle=style)
        val document=doc(layer);assertTrue(document.isValid())
        val original=DrawingRaster.render(document,maxDimension=128)
        fun alphaNear(b:Bitmap,x:Int,y:Int)=(-2..2).any{dy->(-2..2).any{dx->Color.alpha(b.getPixel(x+dx,y+dy))>120}}
        try{
            assertEquals(Color.parseColor(style.fillColor),original.getPixel(20,32));assertTrue(alphaNear(original,64,40));assertEquals(0,Color.alpha(original.getPixel(64,80)))
            var textPixels=0
            for(y in 32..47)for(x in 24..37){val c=original.getPixel(x,y);if(Color.alpha(c)>150&&Color.red(c)<100&&Color.green(c)<130)textPixels++}
            assertTrue("Actual user label must have dark raster glyph pixels",textPixels>4)
            val movedGraph=DrawingDiagramLayout.moveNode(graph,"b",GeometryRect(.62,.62,.28,.22))
            val moved=DrawingRaster.render(doc(layer.copy(advancedDiagramGraph=movedGraph)),maxDimension=128)
            try{assertEquals(0,Color.alpha(moved.getPixel(64,40)));assertTrue("Connector should follow moved B",alphaNear(moved,64,66));assertEquals(Color.parseColor(style.fillColor),moved.getPixel(97,85))}finally{moved.recycle()}
        }finally{original.recycle()}
    }
}
