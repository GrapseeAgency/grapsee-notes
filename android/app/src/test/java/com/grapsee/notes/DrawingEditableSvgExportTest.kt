package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class DrawingEditableSvgExportTest {
    @Test fun pureVectorSvgHasActualCoordinatesColorCapJoinAndNoFlattenedImage(){
        val fill=DrawingObject(kind="path",toolId="path.pen",shape="svg-fill",
            points=listOf(DrawingPoint(.1,.2),DrawingPoint(.8,.2),DrawingPoint(.4,.8),DrawingPoint(.1,.2)),color="#DDAA55",opacity=.75,size=1.0)
        val stroke=DrawingObject(kind="path",toolId="path.pen",shape="svg-stroke-butt-miter",
            points=listOf(DrawingPoint(.2,.1),DrawingPoint(.7,.9)),color="#123456",size=5.0)
        val initial=DrawingDocument(width=100,height=200,paperTexture=false,transparentPaper=true)
        val layer=initial.activeLayer.copy(objects=listOf(fill,stroke))
        val doc=initial.copy(frames=listOf(initial.activeFrame.copy(layers=listOf(layer))))
        assertTrue(doc.isValid())
        val svg=DrawingEditableSvg.export(doc).toString(Charsets.UTF_8)
        assertTrue(svg.contains("viewBox=\"0 0 100 200\""))
        assertTrue(svg.contains("M 10,40 80,40 40,160 10,40 Z"))
        assertTrue(svg.contains("fill=\"#DDAA55\""))
        assertTrue(svg.contains("opacity=\"0.75\""))
        assertTrue(svg.contains("stroke=\"#123456\" stroke-width=\"5\" stroke-linecap=\"butt\" stroke-linejoin=\"miter\""))
        assertFalse(svg.contains("<image"));assertFalse(svg.contains("<rect"))
        assertEquals("SVG: 2 editable vector object(s), 0 raster layer(s)",DrawingEditableSvg.description(doc))
    }
}
