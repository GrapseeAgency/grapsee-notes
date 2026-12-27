package com.grapsee.notes
import android.graphics.Paint
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
@RunWith(AndroidJUnit4::class)
class AdvancedTextNativeTest{
    @Test fun realBundledFontFamiliesAndWeightActuallyChangePixels(){DrawingRaster.initialize(ApplicationProvider.getApplicationContext());val a=DrawingRaster.advancedTypeface("cormorant-garamond",400,false);val b=DrawingRaster.advancedTypeface("fraunces",700,true);assertNotNull(a);assertNotNull(b);val p=Paint().apply{textSize=42f;typeface=a};val first=p.measureText("Grapsee");p.typeface=b;assertNotEquals(first,p.measureText("Grapsee"),.05f);val e=DrawingEngine(DrawingDocument(width=320,height=160,transparentPaper=true));assertTrue(e.insertAdvancedText("Grapsee",GeometryPoint(20.0,70.0),AdvancedTextStyle(fontSize=38.0)));val firstImage=DrawingRaster.render(e.document);val id=e.selection.single();assertTrue(e.updateAdvancedText(id,"Grapsee",GeometryPoint(20.0,70.0),AdvancedTextStyle(family="fraunces",fontSize=38.0,weight=700,italic=true,effect="outline",effectAmount=.3)));val secondImage=DrawingRaster.render(e.document);try{assertFalse(firstImage.sameAs(secondImage))}finally{firstImage.recycle();secondImage.recycle()}}
}
