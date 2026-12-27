package com.grapsee.notes
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
@RunWith(AndroidJUnit4::class)
class AdvancedLayerNativeTest{
    private fun box(color:String,left:Double,top:Double,right:Double,bottom:Double)=DrawingObject(kind="fill",toolId="fill.solid",shape="rectangle",points=listOf(DrawingPoint(left,top),DrawingPoint(right,bottom)),color=color)
    @Test fun actualClippedAndAlphaLockedPixelsAndGroupOpacity(){
        val e=DrawingEngine(DrawingDocument(width=128,height=128,transparentPaper=true));assertTrue(e.createLayerFolder("Artwork"));val group=e.document.activeLayer.folderId!!;assertTrue(e.insertObjects(listOf(box("#FF0000",.15,.15,.6,.6))));val base=e.document.activeLayerId;assertTrue(e.addLayer("Clipped"));val top=e.document.activeLayerId;assertTrue(e.insertObjects(listOf(box("#0000FF",.4,.4,.9,.9))));assertTrue(e.setLayerClipping(top,true));var img=DrawingRaster.render(e.document);try{assertTrue(Color.blue(img.getPixel(65,65))>248);assertEquals(0,Color.alpha(img.getPixel(100,100)));assertTrue(Color.red(img.getPixel(30,30))>248)}finally{img.recycle()};assertTrue(e.setLayerFolder(group,opacity=.5));img=DrawingRaster.render(e.document);try{assertTrue(Color.alpha(img.getPixel(65,65)) in 126..129)}finally{img.recycle()};assertTrue(e.setLayerFolder(group,opacity=1.0));assertTrue(e.selectLayer(base));assertTrue(e.setLayerAlphaLock(base,true));assertTrue(e.insertObjects(listOf(box("#00FF00",.0,.0,1.0,1.0))));img=DrawingRaster.renderLayerForPsd(e.document,base);try{assertEquals(0,Color.alpha(img.getPixel(2,2)));assertTrue(Color.green(img.getPixel(30,30))>248);assertEquals(255,Color.alpha(img.getPixel(30,30)))}finally{img.recycle()}
    }
    @Test fun actualNativeMergeKeepsPixelsAndUndo(){val e=DrawingEngine(DrawingDocument(width=128,height=128,transparentPaper=true));assertTrue(e.insertObjects(listOf(box("#AA2200",.1,.2,.5,.7))));assertTrue(e.addLayer("Upper"));assertTrue(e.insertObjects(listOf(box("#2288EE",.3,.3,.9,.9))));val original=e.document;val before=DrawingRaster.render(original);val merged=DrawingRaster.prepareLayerMerge(original,"down");assertTrue(e.mergeLayers(merged.operation,merged.layerIds,merged.pngBase64));val after=DrawingRaster.render(e.document);try{assertTrue(before.sameAs(after))}finally{before.recycle();after.recycle()};assertTrue(e.undo());assertEquals(original,e.document)}
}
