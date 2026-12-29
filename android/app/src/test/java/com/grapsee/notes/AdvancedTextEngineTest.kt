package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedTextEngineTest{
    @Test fun realTextStylePathLinkAndHistory(){val e=DrawingEngine(DrawingDocument(width=320,height=220));val style=AdvancedTextStyle(family="fraunces",fontSize=36.0,weight=650,italic=true,underline=true,tracking=2.0,lineHeight=1.4,letterCase="upper",fillColor="#AABBCC",strokeColor="#443322",strokeWidth=2.0,effect="glow",effectAmount=.4,warp="arc",warpAmount=.3);assertTrue(style.isValid());assertEquals("HELLO",style.rendered("Hello"));assertFalse(style.copy(family="cormorant-garamond",weight=900).isValid());assertTrue(e.insertAdvancedText("Hello world",GeometryPoint(45.0,80.0),style));val textId=e.selection.single();val path=GeometryRegion(listOf(DrawingGeometry.shape("curve",GeometryRect(40.0,70.0,180.0,80.0))));assertTrue(e.insertAdvancedVector(path,AdvancedVectorStyle()));val pathId=e.selection.single();assertTrue(e.setAdvancedTextPath(textId,pathId));val o=e.document.activeLayer.objects.first{it.id==textId};assertNotNull(o.advancedTextPath);assertEquals(pathId,o.advancedTextPathObjectId);val before=e.document;val moved=GeometryRegion(path.contours.map{DrawingGeometry.transform(it,translation=GeometryPoint(10.0,20.0))});assertTrue(e.updateAdvancedVector(pathId,moved));assertNotEquals(o.advancedTextPath,e.document.activeLayer.objects.first{it.id==textId}.advancedTextPath);assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)));assertTrue(e.undo());assertEquals(before,e.document)}
    @Test fun actualImportedAssetMetadata(){val e=DrawingEngine();val png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";assertTrue(e.insertAdvancedImage(png,"Original.png","png"));val o=e.document.activeLayer.objects.single();assertEquals("Original.png",o.advancedAssetName);assertEquals("png",o.advancedAssetKind);assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)));assertFalse(e.insertAdvancedImage(png,"Bogus.xyz","bogus"))}
    @Test fun genuineCaveatStaticWeightsAndEditableDocumentRoundtrip(){
        val regular=AdvancedTextStyle(family="caveat",weight=400)
        val bold=regular.copy(weight=700,italic=true)
        assertTrue(regular.isValid());assertTrue(bold.isValid())
        assertFalse(regular.copy(weight=500).isValid())
        assertEquals(bold,AdvancedTextCodec.decode(AdvancedTextCodec.encode(bold)))
        val engine=DrawingEngine(DrawingDocument(width=320,height=220))
        val before=engine.document
        assertTrue(engine.insertAdvancedText("Paper lettering",GeometryPoint(45.0,80.0),bold))
        val after=engine.document
        assertEquals(bold,after.activeLayer.objects.single().advancedText)
        assertEquals(after,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(after)))
        assertTrue(engine.undo());assertEquals(before,engine.document);assertTrue(engine.redo());assertEquals(after,engine.document)
    }

}
