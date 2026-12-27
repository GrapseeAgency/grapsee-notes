package com.grapsee.notes

import org.junit.Test
import org.junit.Assert.*
class AdvancedDrawingSvgGroupsTest{
    @Test fun normalNestedGroupOpacityRetainsEditableVectors(){
        val doc=DrawingDocument(width=500,height=300,paperTexture=false,transparentPaper=true)
        val outer=AdvancedLayerFolder(name="Outer",opacity=.65);val inner=AdvancedLayerFolder(name="Inner",parentId=outer.id,opacity=.5)
        val shape=DrawingObject(kind="shape",toolId="shape.rectangle",shape="rectangle",points=listOf(DrawingPoint(.1,.1),DrawingPoint(.5,.5)))
        val layer=doc.activeLayer.copy(folderId=inner.id,group="Outer / Inner",objects=listOf(shape))
        val frame=doc.activeFrame.copy(layers=listOf(layer),layerFolders=listOf(outer,inner))
        val value=doc.copy(frames=listOf(frame))
        assertTrue(value.isValid());val xml=DrawingEditableSvg.export(value).toString(Charsets.UTF_8)
        assertTrue(xml.contains("id=\"folder-${outer.id}\" opacity=\"0.65\""))
        assertTrue(xml.contains("id=\"folder-${inner.id}\" opacity=\"0.5\""))
        assertTrue(xml.contains("<rect"));assertFalse(xml.contains("<image"))
        assertTrue(DrawingEditableSvg.description(value).contains("1 editable vector"))
    }
    @Test fun complexClippingOrGroupBlendNeverPretendsToBeEditableVectors(){
        val doc=DrawingDocument(width=500,height=300,paperTexture=false)
        val outer=AdvancedLayerFolder(name="Group",blendMode="multiply")
        val layer=doc.activeLayer.copy(folderId=outer.id,group="Group")
        val frame=doc.activeFrame.copy(layers=listOf(layer),layerFolders=listOf(outer))
        assertTrue(DrawingEditableSvg.description(doc.copy(frames=listOf(frame))).startsWith("Rendered SVG"))
        val clipped=layer.copy(clippingMask=true)
        assertTrue(DrawingEditableSvg.description(doc.copy(frames=listOf(frame.copy(layers=listOf(clipped),layerFolders=listOf(outer.copy(blendMode="normal")))))).startsWith("Rendered SVG"))
    }
}
