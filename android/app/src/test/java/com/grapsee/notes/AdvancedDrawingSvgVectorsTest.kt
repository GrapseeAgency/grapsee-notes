package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class AdvancedDrawingSvgVectorsTest{
    @Test fun editableCubicEvenOddFillDashAndAffineAreExported(){
        val doc=DrawingDocument(width=500,height=300,paperTexture=false,transparentPaper=true)
        val outer=GeometryPath(listOf(GeometryNode(GeometryPoint(.12,.12),outgoing=GeometryPoint(.22,.04)),GeometryNode(GeometryPoint(.7,.2),incoming=GeometryPoint(.5,.04)),GeometryNode(GeometryPoint(.7,.7)),GeometryNode(GeometryPoint(.15,.7))),true)
        val hole=GeometryPath(listOf(GeometryNode(GeometryPoint(.3,.3)),GeometryNode(GeometryPoint(.5,.3)),GeometryNode(GeometryPoint(.5,.5)),GeometryNode(GeometryPoint(.3,.5))),true)
        val mark=AdvancedVector.mark(GeometryRegion(listOf(outer,hole)),AdvancedVectorStyle(fillColor="#112233",strokeColor="#CCAA88",strokeWidth=3.0,fillOpacity=.8,strokeOpacity=.6,dash=listOf(7.0,3.0)))
            .copy(advancedAffine=AdvancedAffine(tx=.1,ty=.05))
        val hidden=mark.copy(id=java.util.UUID.randomUUID().toString(),objectVisible=false)
        val layer=doc.activeLayer.copy(objects=listOf(mark,hidden))
        val source=doc.copy(frames=listOf(doc.activeFrame.copy(layers=listOf(layer))))
        assertTrue(source.isValid())
        val xml=DrawingEditableSvg.export(source).toString(Charsets.UTF_8)
        assertTrue(xml.contains(" C "));assertTrue(xml.contains("fill-rule=\"evenodd\""));assertTrue(xml.contains("stroke-dasharray=\"7 3\""))
        assertTrue(xml.contains("matrix(1 0 0 1 50 15)"));assertTrue(xml.contains("opacity=\"0.8\""));assertTrue(xml.contains("opacity=\"0.6\""))
        assertEquals(2,Regex("<path ").findAll(xml).count());assertFalse(xml.contains("<image"))
    }
}
