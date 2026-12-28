package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test

class ReferenceSizeRasterEditTest{
    private val w=2560;private val h=1600
    // Lossless indexed PNG at true paper size, transparent except opaque bottom-right red pixel.
    private val full="iVBORw0KGgoAAAANSUhEUgAACgAAAAZAAQMAAACPYomDAAAABlBMVEUAAADqMxGfyal7AAAAAnRSTlMA/1uRIrUAAAIJSURBVHja7cEBCQAAAAKg+n+6HYGaAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAnQ7WqgACBcsCvwAAAABJRU5ErkJggg=="
    @Test fun nativeSizedSelectionSubpixelDetailMaskCompositionAndLift(){
        assertTrue(DrawingEditRaster.fits(w,h));assertFalse(DrawingEditRaster.fits(4096,4096));assertFalse(DrawingEditRaster.fits(Int.MAX_VALUE,Int.MAX_VALUE))
        val index=1500*w+2450;val pixel=0x80bb4422.toInt()
        val source=IntArray(w*h);source[index]=pixel;source[index+1]=pixel;source[index-2]=pixel
        val seed=DrawingPixelTools.selectRegion(source,w,h,2450,1500,0)!!
        assertEquals(2,seed.pixels.count{it!=0});assertEquals(-1,seed.pixels[index]);assertEquals(0,seed.pixels[index-2])
        val rectangle=AdvancedSelection.shape(w,h,"rectangle",listOf(DrawingPoint(2449.0/w,1499.0/h),DrawingPoint(2452.0/w,1502.0/h)))!!
        assertEquals(9,rectangle.pixels.count{it!=0})
        val feather=AdvancedSelection.feather(rectangle,1)!!
        assertEquals(255,feather.pixels[index] ushr 24);assertEquals(113,feather.pixels[index-w-1] ushr 24)
        val chosen=IntArray(w*h);chosen[index]=0x40ffffff;chosen[index+1]=0x80ffffff.toInt()
        val selection=DrawingRasterSelection(w,h,chosen);val prior=IntArray(w*h);prior[index]=0x80ffffff.toInt()
        val both=DrawingEditRaster.composeMask(selection,"intersect",prior)!!;assertEquals(32,both[index] ushr 24);assertEquals(0,both[index+1])
        val subtraction=DrawingEditRaster.composeMask(selection,"subtract",prior)!!;assertEquals(96,subtraction[index] ushr 24)
        val legacy=DrawingEditRaster.composeMask(selection,"intersect",intArrayOf(0,-1),2,1)!!;assertEquals(64,legacy[index] ushr 24)
        val visible=source.copyOf();visible[index+1]=0
        val lift=DrawingPixelTools.liftRegion(source,w,h,selection,visible)!!;assertEquals(2450,lift.left);assertEquals(1500,lift.top);assertEquals(1,lift.width);assertEquals(1,lift.height)
        assertEquals(0x20bb4422,lift.image[0]);assertEquals(0x40ffffff,lift.cut[0]);assertEquals(pixel,source[index])
        assertNull(AdvancedSelection.shape(4096,4096,"rectangle",listOf(DrawingPoint(0.0,0.0),DrawingPoint(1.0,1.0))))
    }
    @Test fun realSizePngMergeKeepsOtherFramesAndGroupAndRejectsDependencies(){
        val doc=DrawingDocument(width=w,height=h,transparentPaper=true);val e=DrawingEngine(doc)
        assertTrue(e.addFrame("Other"));assertTrue(e.createLayerFolder("Group"));val group=e.document.activeLayer.folderId!!
        assertTrue(e.setLayerFolder(group,opacity=.55));val lower=e.document.activeLayerId
        assertTrue(e.addAdvancedLayer("Upper",group));val upper=e.document.activeLayerId
        assertTrue(e.addAdvancedLayer("Still clipped",group));val third=e.document.activeLayerId;assertTrue(e.setLayerClipping(third,true));assertTrue(e.selectLayer(upper))
        val blocked=e.document;assertTrue(runCatching{AdvancedLayerTree.mergePlan(blocked,"down")}.isFailure)
        assertFalse(e.mergeLayers("down",listOf(lower,upper),full));assertEquals(blocked,e.document)
        assertTrue(e.setLayerClipping(third,false))
        val before=e.document;val plan=AdvancedLayerTree.mergePlan(before,"down")
        assertEquals(w to h,DrawingEditRaster.dimensions(full));assertEquals(listOf(lower,upper),plan.layerIds)
        assertEquals(true,AdvancedLayerTree.mergeDocument(before,plan).transparentPaper)
        assertTrue(e.mergeLayers("down",plan.layerIds,full));assertEquals(group,e.document.activeLayer.folderId)
        assertEquals(before.activeFrame.layers.last(),e.document.activeFrame.layers.last());assertEquals(before.frames.first(),e.document.frames.first())
        assertEquals(before.advancedAnimationState,e.document.advancedAnimationState);assertEquals(before.activeFrame.layerFolders,e.document.activeFrame.layerFolders)
        assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)));assertTrue(e.undo());assertEquals(before,e.document)
        // Separate animated-target guard uses an actual active scene and target rather than deleting tracks.
        val initial=AdvancedAnimationState.fromFrame(e.document.activeFrameId)!!
        val animated=initial.upsertingKeyframe(initial.activeSceneId,lower,"layer","translation-x",0,.2,"linear")!!
        assertTrue(e.setAdvancedAnimationState(animated));val armed=e.document
        assertFalse(e.mergeLayers("down",listOf(lower,upper),full));assertEquals(armed,e.document)
    }
}
