package com.grapsee.notes
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class PaperDrawingFEngineTest {
    private fun dabs(settings:AdvancedBrushSettings,pressure:Double=.5)=AdvancedBrushRaster.dabs(
        listOf(DrawingPoint(.1,.5,pressure),DrawingPoint(.5,.5,pressure),DrawingPoint(.9,.5,pressure)),
        256.0,256.0,24.0,settings,"paper-real-taper")
    @Test fun realIndependentTaperAndPressureNotProxy(){
        val base=AdvancedBrushSettings(size=24.0,pressureSize=0.0,pressureOpacity=0.0,tiltSize=0.0,spacing=.12)
        val normal=dabs(base);assertEquals(normal,dabs(base.copy(taper=0.0)))
        val tapered=dabs(base.copy(taper=.8))
        assertEquals(normal.size,tapered.size)
        assertTrue(tapered.first().diameter<normal.first().diameter*.3)
        assertTrue(tapered.last().diameter<normal.last().diameter*.31)
        assertEquals(normal[normal.size/2].diameter,tapered[tapered.size/2].diameter,1e-9)
        assertEquals(normal.map{it.alpha},tapered.map{it.alpha})
        val response=base.copy(pressureSize=1.0,pressureOpacity=1.0,pressureCurve=listOf(0.0,.2,.4,.8))
        assertNotEquals(dabs(response,.1),dabs(response,.9))
        assertEquals(dabs(response.copy(pressureEnabled=false),.1),dabs(response.copy(pressureEnabled=false),.9))
        val tap=listOf(DrawingPoint(.5,.5,.5))
        assertEquals(AdvancedBrushRaster.dabs(tap,256.0,256.0,24.0,base,"tap"),AdvancedBrushRaster.dabs(tap,256.0,256.0,24.0,base.copy(taper=1.0),"tap"))
    }
    @Test fun exactSubpixelMasksAndSeparateFeather(){
        val points=listOf(DrawingPoint(.1875,.1875),DrawingPoint(.8125,.8125))
        val hard=AdvancedSelection.shape(8,8,"rectangle",points)!!
        val soft=AdvancedSelection.shape(8,8,"rectangle",points,true)!!
        assertTrue(hard.isBinary);assertFalse(soft.isBinary)
        assertEquals(64,soft.pixels[1*8+1] ushr 24)
        assertEquals(128,soft.pixels[1*8+3] ushr 24)
        assertEquals(255,soft.pixels[3*8+3] ushr 24);assertEquals(0,soft.pixels[0] ushr 24)
        val ellipse=AdvancedSelection.shape(8,8,"ellipse",points,true)!!
        val polygon=AdvancedSelection.shape(8,8,"polygon",listOf(DrawingPoint(.15,.15),DrawingPoint(.9,.2),DrawingPoint(.2,.85)),true)!!
        assertFalse(ellipse.isBinary);assertFalse(polygon.isBinary)
        assertArrayEquals(soft.pixels,AdvancedSelection.prepare(null,soft,AdvancedSelectionSettings(antiAlias=true))!!.pixels)
        assertNotEquals(soft.pixels.contentHashCode(),AdvancedSelection.feather(soft,2)!!.pixels.contentHashCode())
        val image=IntArray(64){if(it%8<4)0xff000000.toInt() else -1}
        val edge=AdvancedSelection.pixels(image,8,8,AdvancedSelectionSettings(mode="magic",tolerance=0,antiAlias=true),listOf(DrawingPoint(.25,.5)))!!
        assertFalse(edge.isBinary);assertEquals(255,edge.pixels[4*8+1] ushr 24);assertEquals(0,edge.pixels[4*8+7] ushr 24)
    }
    @Test fun actualSelectedPaperProfilesStrokeAndProtectedSchema(){
        val legacy=DrawingEngine(DrawingDocument(width=128,height=128))
        val v1=DrawingDocumentCodec.encode(legacy.document)
        assertEquals(1,JSONObject(v1).getInt("schemaVersion"));assertFalse(JSONObject(v1).has("paperFeatures"))
        assertEquals(legacy.document,DrawingDocumentCodec.decode(v1))
        assertTrue(legacy.setAdvancedSelection(antiAlias=true));assertEquals(2,legacy.document.schemaVersion)
        assertEquals(listOf("selection-antialias"),legacy.document.paperFeatures)
        assertTrue(legacy.setAdvancedSelection(antiAlias=false));assertEquals(v1,DrawingDocumentCodec.encode(legacy.document))
        assertTrue(legacy.selectAdvancedBrush("advanced.paper-studio-pen"))
        val studio=legacy.advancedBrushState.selectedProfile.settings
        assertEquals(6.0,studio.size,0.0);assertEquals(.12,studio.spacing,0.0);assertEquals(.65,studio.smoothing,0.0);assertEquals(.47,studio.taper!!,0.0)
        assertTrue(legacy.begin(DrawingPoint(.1,.1,.4)))
        legacy.append(DrawingPoint(.8,.8,.8));assertTrue(legacy.end())
        val actual=legacy.document
        assertEquals(2,actual.schemaVersion);assertTrue(actual.paperFeatures!!.contains("brush-geometry"))
        assertEquals(.47,actual.activeLayer.objects.last().advancedBrush!!.taper!!,0.0)
        val wire=DrawingDocumentCodec.encode(actual);assertEquals(actual,DrawingDocumentCodec.decode(wire))
        for(v in listOf(1,3)){
            assertThrows(Exception::class.java){DrawingDocumentCodec.decode(JSONObject(wire).put("schemaVersion",v).toString())}
        }
        assertThrows(Exception::class.java){DrawingDocumentCodec.decode(JSONObject(wire).put("paperFeatures",org.json.JSONArray(listOf("future-unknown"))).toString())}
        assertTrue(legacy.undo());assertTrue(legacy.redo());assertEquals(actual,legacy.document)
        assertEquals(5,AdvancedBrushCatalog.paperProfileIds.size)
        assertEquals(6,(AdvancedBrushCatalog.builtIns.filter{it.id in AdvancedBrushCatalog.paperProfileIds||it.id=="advanced.broad-nib"}).map{it.settings}.distinct().size)
    }
    @Test fun actualNotebookPaletteAndPortablePackProtection(){
        val e=DrawingEngine()
        val palette=AdvancedColourMath.libraryPalettes.single{it.id=="builtin-paper-notebook"}
        assertEquals(18,palette.colors.size);assertTrue(palette.isValid())
        assertTrue(e.saveAdvancedPalette("Measured",palette.colors))
        assertEquals(2,e.document.schemaVersion);assertTrue(e.document.paperFeatures!!.contains("palette-18"))
        assertEquals(e.document,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)))
        assertFalse(e.saveAdvancedPalette("Too many",palette.colors+"#000001"))
        assertTrue(e.selectAdvancedBrush("advanced.paper-studio-pen"))
        assertTrue(e.saveAdvancedBrush("My studio",asNew=true))
        val library=e.captureAdvancedStudioPresetLibrary()
        val bytes=library.encoded()
        assertEquals(2,JSONObject(String(bytes)).getInt("schemaVersion"))
        assertEquals(library,AdvancedStudioPresetLibrary.decode(bytes))
        assertThrows(Exception::class.java){AdvancedStudioPresetLibrary.decode(JSONObject(String(bytes)).put("schemaVersion",1).toString().toByteArray())}
        val pack=AdvancedBrushPack(profiles=listOf(e.advancedBrushState.selectedProfile))
        val encoded=AdvancedBrushCodec.encodePack(pack)
        assertEquals(2,JSONObject(encoded).getInt("schemaVersion"))
        assertEquals(pack.normalizedSchema(),AdvancedBrushCodec.decodePack(encoded))
        assertThrows(Exception::class.java){AdvancedBrushCodec.decodePack(JSONObject(encoded).put("schemaVersion",1).toString())}
    }
}
