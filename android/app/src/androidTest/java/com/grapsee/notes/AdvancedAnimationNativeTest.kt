package com.grapsee.notes
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
@RunWith(AndroidJUnit4::class)
class AdvancedAnimationNativeTest{
    @Test fun actualLayerAffineMovesMaskedArtworkWithoutMutatingSource(){val e=DrawingEngine(DrawingDocument(width=128,height=128,transparentPaper=true));val mark=DrawingObject(kind="fill",toolId="fill.solid",shape="rectangle",points=listOf(DrawingPoint(.05,.1),DrawingPoint(.35,.6)),color="#FF0000");assertTrue(e.insertObjects(listOf(mark)));assertTrue(e.selectAdvancedObject(mark.id));assertTrue(e.maskSelection());val source=e.document;val state=AdvancedAnimationState.fromFrame(source.activeFrameId)!!;val moved=state.upsertingKeyframe(state.activeSceneId,source.activeLayerId,"layer","translation-x",0,.4,"linear")!!;val projection=AdvancedAnimationMedia.prepare(source,moved);val image=DrawingRaster.renderAdvancedAnimationPlan(projection.project(moved.activeSceneId,0),128);try{assertEquals(0,Color.alpha(image.getPixel(20,30)));assertTrue(Color.red(image.getPixel(67,30))>240);assertEquals(0,Color.alpha(image.getPixel(100,110)))}finally{image.recycle()};assertEquals(source,e.document)}
}
