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
        // Fill and stroke are distinct SVG paint operations on the same editable contour.
        // Emitting two copies loses the single compound path on import; counting two XML nodes is not a paint check.
        val factory=javax.xml.parsers.DocumentBuilderFactory.newInstance().apply{isNamespaceAware=true}
        val root=factory.newDocumentBuilder().parse(xml.byteInputStream()).documentElement
        val ns="http://www.w3.org/2000/svg"
        val paths=root.getElementsByTagNameNS(ns,"path")
        assertEquals("only the visible object is exported",1,paths.length)
        assertEquals(0,root.getElementsByTagNameNS(ns,"image").length)
        val path=paths.item(0) as org.w3c.dom.Element
        assertEquals("#112233",path.getAttribute("fill"));assertEquals("0.8",path.getAttribute("fill-opacity"))
        assertEquals("#CCAA88",path.getAttribute("stroke"));assertEquals("0.6",path.getAttribute("stroke-opacity"))
        assertEquals("evenodd",path.getAttribute("fill-rule"));assertEquals("3",path.getAttribute("stroke-width"));assertEquals("7 3",path.getAttribute("stroke-dasharray"))
        assertEquals("matrix(1 0 0 1 50 15)",(path.parentNode as org.w3c.dom.Element).getAttribute("transform"))
        val d=path.getAttribute("d")
        assertEquals(2,Regex("\\bM\\b").findAll(d).count());assertEquals(2,Regex("\\bZ\\b").findAll(d).count())
        val restored=EditableSvgCurves.parse(d)
        assertEquals(2,restored.contours.size);assertTrue(restored.contours.all{it.closed})
        assertEquals(GeometryPoint(110.0,12.0),restored.contours[0].nodes[0].outgoing)
        assertEquals(GeometryPoint(250.0,12.0),restored.contours[0].nodes[1].incoming)
        assertEquals(GeometryPoint(150.0,90.0),restored.contours[1].nodes.first().point)

    }
}
