package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.IOException

class DrawingLayeredPsdTest {
    private fun pixel(w:Int,h:Int,color:IntArray)=DrawingRgbaRaster(w,h,ByteArray(w*h*4){i->color[i%4].toByte()})
    private fun create():DrawingLayeredPsd{
        val mask=DrawingPsdMask(1,1,2,2,byteArrayOf(0,64,127,255.toByte()),0)
        return DrawingLayeredPsd(64,64,listOf(
            DrawingPsdLayer("Paper",raster=pixel(64,64,intArrayOf(11,22,33,255))),
            DrawingPsdLayer("নদী",3,4,pixel(5,6,intArrayOf(220,40,60,160)),opacity=173,blendMode="multiply",groups=listOf("Art","Ink"),mask=mask),
            DrawingPsdLayer("Hidden",7,8,pixel(2,3,intArrayOf(20,130,240,255)),visible=false,locked=true,blendMode="screen",groups=listOf("Art"))),
            pixel(64,64,intArrayOf(11,22,33,255)))
    }
    private fun independentGroupBytes(name:String="foreign-isolated-groups.psd"):ByteArray {
        val file=generateSequence(java.io.File(System.getProperty("user.dir")).absoluteFile){it.parentFile}
            .map{java.io.File(it,"tools/psd-reference/$name")}.first{it.isFile}
        return file.readBytes()
    }
    @Test fun originalLandscapeSizeSurvivesActualLayeredExportWithoutResampling(){
        val file=independentGroupBytes("foreign-landscape.psd");val d=DrawingLayeredPsdCodec.decode(file);val l=d.layers.single()
        assertEquals(2560,d.width);assertEquals(1600,d.height);assertEquals(2470,l.left);assertEquals(1544,l.top)
        assertEquals(19,l.raster!!.width);assertEquals(13,l.raster.height);assertEquals(812L,d.tree!!.single().folder!!.id)
        val composed=DrawingPsdCodec.decode(file);val i=4*(1546*d.width+2472)
        assertArrayEquals(byteArrayOf(81,141.toByte(),109,-1),composed.rgba.copyOfRange(i,i+4))
        val out=DrawingLayeredPsdCodec.encode(d.copy(composite=composed));val reopened=DrawingLayeredPsdCodec.decode(out)
        assertEquals(d.tree,reopened.tree);assertArrayEquals(l.raster.rgba,reopened.layers.single().raster!!.rgba)
        assertArrayEquals(composed.rgba,DrawingPsdCodec.decode(out).rgba)
        assertFalse(DrawingLayeredPsdCodec.validCanvas(4096,2048));assertFalse(DrawingLayeredPsdCodec.validCanvas(4097,1))
        System.getenv("GRAPSEE_PSD_LANDSCAPE_ROUNDTRIP")?.let{java.io.File(it).writeBytes(out)}
    }
    @Test fun independentlyEncodedZipAndPredictionPreserveEveryLayerAndMergedPixel(){
        val expected=ByteArray(64*64*4){i->val x=(i/4)%64;val y=(i/4)/64;when(i%4){0->37*x+23*y+171;1->11*x+71*y+3;2->211*x+19*y+93;else->255}.toByte()}
        for(kind in 2..3){val file=independentGroupBytes("foreign-zip-$kind.psd")
            if(kind==3){val bad=file.copyOf();val bb=java.nio.ByteBuffer.wrap(bad)
                var i=26;repeat(2){i+=4+bb.getInt(i)};i+=4;val len=bb.getInt(i);bad[i+4+len-1]=1
                assertThrows(IOException::class.java){DrawingLayeredPsdCodec.decode(bad)}}
            val p=DrawingLayeredPsdCodec.decode(file);assertEquals("ZIP gradient",p.layers.single().name)
            assertArrayEquals(expected,p.layers.single().raster!!.rgba);assertArrayEquals(expected,DrawingPsdCodec.decode(file).rgba)
            assertThrows(IOException::class.java){DrawingPsdCodec.decode(file+byteArrayOf(0))}
            assertThrows(IOException::class.java){DrawingPsdCodec.decode(file.copyOf(file.size-1))}
        }
        // Independently created RFC1950 member for four bytes 00 01 02 03.
        val z=byteArrayOf(120,-100,99,96,100,98,6,0,0,14,0,7)
        assertArrayEquals(byteArrayOf(0,1,2,3),DrawingPsdCodec.inflatePlane(z,2,2,false))
        for(n in listOf(0,3,5))assertThrows(IOException::class.java){DrawingPsdCodec.inflatePlane(z,1,n,false)}
        assertThrows(IOException::class.java){DrawingPsdCodec.inflatePlane(z+z,2,2,false)}
    }
    @Test fun externalPhotoshopGroupsKeepIsolatedPaintIdentityAndEditableHierarchy(){
        val bytes=independentGroupBytes();val d=DrawingLayeredPsdCodec.decode(bytes);val t=d.tree!!
        assertEquals(listOf("Paper","Ink under","Highlight","Ink over","Top"),d.layers.map{it.name})
        val a=t[1].folder!!;val b=t[1].children[1].folder!!
        assertEquals(DrawingPsdGroup(310,"Ink",true,true,173,"multiply",false),a)
        assertEquals(DrawingPsdGroup(311,"Line",false,false,140,"screen"),b)
        assertEquals(listOf(310L,312L,313L),t.mapNotNull{it.folder?.id});assertTrue(t[2].children.isEmpty())
        assertEquals(1,t[1].children[0].layer);assertEquals(2,t[1].children[1].children.single().layer);assertEquals(3,t[1].children[2].layer)
        assertEquals(4,d.layers[1].left);assertEquals(6,d.layers[1].top)
        assertArrayEquals(byteArrayOf(230.toByte(),93,75,255.toByte()),d.layers[1].raster!!.rgba.copyOf(4));assertEquals(241,d.layers[1].mask!!.values[0].toInt() and 255)
        val plan=DrawingLayeredPsdCodec.importFolders(d);val f=plan.folders
        assertEquals(listOf(null,f[0].id,f[1].id,f[0].id,f[3].id),plan.parents)
        assertEquals(listOf(1,2,4,4),f.map{it.order});assertTrue(f[0].locked);assertFalse(f[1].visible);assertEquals(f[0].id,f[1].parentId)
        assertEquals("screen",f[1].blendMode);assertEquals(173.0/255.0,f[0].opacity,1e-10)
        val layers=d.layers.mapIndexed{i,l->DrawingLayer(name=l.name,folderId=plan.parents[i])};val frame=DrawingFrame(layers=layers,layerFolders=f)
        val doc=DrawingDocument(width=64,height=64,frames=listOf(frame),activeFrameId=frame.id,activeLayerId=layers[0].id)
        assertTrue(AdvancedLayerTree.locked(layers[1],frame));assertFalse(AdvancedLayerTree.visible(layers[2],frame))
        val actual=DrawingLayeredPsdCodec.sourceTree(doc,DrawingLayeredPsdCodec.validatedSourceLayers(doc),0)!!
        assertEquals(t,actual);assertEquals(true,f[0].collapsed);assertNull(f[1].collapsed)
        val restored=DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(doc));assertEquals(doc,restored)
        val engine=DrawingEngine(restored);assertTrue(engine.setLayerFolderExpanded(f[0].id,true))
        assertNull(engine.document.activeFrame.layerFolders!![0].collapsed);assertTrue(engine.undo());assertEquals(restored,engine.document)
        val encoded=DrawingLayeredPsdCodec.encode(d.copy(composite=DrawingPsdCodec.decode(bytes)))
        assertEquals(t,DrawingLayeredPsdCodec.decode(encoded).tree)
        System.getenv("GRAPSEE_PSD_GROUP_ROUNDTRIP")?.let{java.io.File(it).writeBytes(encoded)}
    }
    @Test fun positionedMaskKeepsAuthoredBoundsButNeverConcealsEditOrResize(){
        val extent=DrawingPsdMaskExtent(8,8,2,3,3,2,0)
        val source=ByteArray(64);source[3*8+3]=214.toByte()
        fun reconstruct(m:DrawingPsdMask)=ByteArray(64){i->
            val x=i%8-m.left;val y=i/8-m.top;if(x in 0 until m.width && y in 0 until m.height)m.values[y*m.width+x] else m.outside.toByte()}
        val same=DrawingLayeredPsdCodec.positionedMask(8,8,source,extent)
        assertEquals(listOf(2,3,3,2,0),listOf(same.left,same.top,same.width,same.height,same.outside));assertArrayEquals(source,reconstruct(same))
        val layer=DrawingLayer(name="Mask",psdMaskExtent=extent);val frame=DrawingFrame(layers=listOf(layer))
        val doc=DrawingDocument(frames=listOf(frame),activeFrameId=frame.id,activeLayerId=layer.id)
        assertEquals(doc,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(doc)))
        val edited=source.copyOf();edited[6*8+7]=88;val changed=DrawingLayeredPsdCodec.positionedMask(8,8,edited,extent)
        assertEquals(listOf(3,3,5,4,0),listOf(changed.left,changed.top,changed.width,changed.height,changed.outside));assertArrayEquals(edited,reconstruct(changed))
        val resized=DrawingLayeredPsdCodec.positionedMask(8,8,source,extent.copy(canvasWidth=9))
        assertEquals(listOf(3,3,1,1,0),listOf(resized.left,resized.top,resized.width,resized.height,resized.outside))
        val inverse=ByteArray(64){255.toByte()};inverse[1]=40;val compact=DrawingLayeredPsdCodec.positionedMask(8,8,inverse,null)
        assertEquals(255,compact.outside);assertEquals(1,compact.width);assertArrayEquals(inverse,reconstruct(compact))
        for(v in listOf(0,255)){val uniform=ByteArray(64){v.toByte()};assertArrayEquals(uniform,reconstruct(DrawingLayeredPsdCodec.positionedMask(8,8,uniform,null)))}
        assertFalse(extent.copy(left=Int.MAX_VALUE).valid())
    }
    @Test fun trueGroupsRejectCrossBoundaryClipsDuplicateIdsAndUnrepresentablePassThrough(){
        val bytes=independentGroupBytes();val d=DrawingLayeredPsdCodec.decode(bytes).copy(composite=DrawingPsdCodec.decode(bytes));val tree=d.tree!!.toMutableList()
        tree[2]=tree[2].copy(folder=tree[2].folder!!.copy(id=310));assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(d.copy(tree=tree))}
        val bad=d.layers.toMutableList();bad[1]=bad[1].copy(clipping=true);assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(d.copy(layers=bad))}
        val pass=d.tree!!.toMutableList();pass[1]=pass[1].copy(folder=pass[1].folder!!.copy(blendMode="pass"))
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.importFolders(d.copy(tree=pass))}
    }
    @Test fun independentLayersGroupsMasksOpacityAndUnicodeRoundTrip(){
        val doc=create();val encoded=DrawingLayeredPsdCodec.encode(doc);val result=DrawingLayeredPsdCodec.decode(encoded)
        assertEquals(listOf("Paper","নদী","Hidden"),result.layers.map{it.name})
        assertEquals(64,result.width);assertEquals(64,result.height)
        for(i in doc.layers.indices){
            val a=doc.layers[i];val b=result.layers[i]
            assertEquals(a.left,b.left);assertEquals(a.top,b.top);assertEquals(a.visible,b.visible);assertEquals(a.locked,b.locked)
            assertEquals(a.opacity,b.opacity);assertEquals(a.blendMode,b.blendMode);assertEquals(a.groups,b.groups)
            assertEquals(a.raster!!.width,b.raster!!.width);assertEquals(a.raster.height,b.raster.height)
            assertArrayEquals(a.raster.rgba,b.raster.rgba)
        }
        val expected=doc.layers[1].mask!!;val actual=result.layers[1].mask!!
        assertEquals(expected.left,actual.left);assertEquals(expected.top,actual.top);assertEquals(expected.outside,actual.outside)
        assertArrayEquals(expected.values,actual.values)
        assertArrayEquals(encoded,DrawingLayeredPsdCodec.encode(result.copy(composite=doc.composite)))
    }
    @Test fun flattenedRgbPsdRetainsActualPixelsAndAlpha(){
        val input=pixel(64,64,intArrayOf(80,90,100,128))
        val doc=DrawingLayeredPsdCodec.decode(DrawingPsdCodec.encode(input))
        assertEquals(1,doc.layers.size);assertArrayEquals(input.rgba,doc.layers.single().raster!!.rgba)
    }
    @Test fun malformedAndUnsupportedNeverReturnPartialProject(){
        val good=DrawingLayeredPsdCodec.encode(create())
        for(length in listOf(0,25,50,150,300))assertThrows(IOException::class.java){DrawingLayeredPsdCodec.decode(good.copyOf(length))}
        val broken=good.copyOf();broken[13]=127 // malicious height
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.decode(broken)}
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(create().copy(layers=listOf(DrawingPsdLayer("Bad",blendMode="unsupported"))))}
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(create().copy(width=3000,height=1800))}
        val oversized=good.copyOf();oversized[14]=0;oversized[15]=0;oversized[16]=11;oversized[17]=184.toByte() // width=3000
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.decode(oversized)}

        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(create().copy(layers=listOf(DrawingPsdLayer("Off canvas",63,0,pixel(2,2,intArrayOf(0,0,0,255))))))}
    }
    @Test fun realPackBitsLayerChannelsDecodeIndependentFixture(){
        // Minimal independent PSD v1 binary fixture: one 2x2 layer, four
        // separate RLE channel scanlines, actual raw merged RGB.
        fun build(block:DataOutputStream.()->Unit)=ByteArrayOutputStream().also{o->DataOutputStream(o).use{it.block()}}.toByteArray()
        fun recordPlane(value:Int)=build{writeShort(1);writeShort(2);writeShort(2);repeat(2){writeByte(255);writeByte(value)}}
        val channels=listOf(-1 to 128,0 to 210,1 to 40,2 to 90).map{it.first to recordPlane(it.second)}
        val extra=build{writeInt(0);writeInt(0);writeByte(3);writeBytes("RLE")}
        val info=build{
            writeShort(1);writeInt(0);writeInt(0);writeInt(2);writeInt(2);writeShort(channels.size)
            for((id,b) in channels){writeShort(id);writeInt(b.size)}
            writeBytes("8BIM");writeBytes("norm");writeByte(255);writeByte(0);writeByte(0);writeByte(0)
            writeInt(extra.size);write(extra);for((_,plane) in channels)write(plane)
        }
        val outer=build{writeInt(info.size+(info.size%2));write(info);if(info.size%2!=0)writeByte(0);writeInt(0)}
        val data=build{writeBytes("8BPS");writeShort(1);write(ByteArray(6));writeShort(3);writeInt(2);writeInt(2);writeShort(8);writeShort(3)
            writeInt(0);writeInt(0);writeInt(outer.size);write(outer);writeShort(0)
            repeat(4){writeByte(210)};repeat(4){writeByte(40)};repeat(4){writeByte(90)}}
        val decoded=DrawingLayeredPsdCodec.decode(data);assertEquals("RLE",decoded.layers.single().name)
        val expected=pixel(2,2,intArrayOf(210,40,90,128))
        assertArrayEquals(expected.rgba,decoded.layers.single().raster!!.rgba)
    }
    @Test fun actualClippingAndTransparencyOnlyLockRecords(){
        val base=pixel(64,64,intArrayOf(20,40,70,128));val top=pixel(16,16,intArrayOf(255,3,7,255))
        val stack=listOf(DrawingPsdLayer("Base",raster=base,groups=listOf("Art")),DrawingPsdLayer("Clipped",2,3,top,groups=listOf("Art"),clipping=true,alphaLock=true))
        val doc=DrawingLayeredPsd(64,64,stack,base);val bytes=DrawingLayeredPsdCodec.encode(doc);val decoded=DrawingLayeredPsdCodec.decode(bytes)
        assertFalse(decoded.layers[0].clipping);assertTrue(decoded.layers[1].clipping);assertTrue(decoded.layers[1].alphaLock);assertFalse(decoded.layers[1].locked);assertEquals(listOf("Art"),decoded.layers[1].groups)
        assertArrayEquals(top.rgba,decoded.layers[1].raster!!.rgba);assertArrayEquals(base.rgba,decoded.layers[0].raster!!.rgba)
        assertArrayEquals(bytes,DrawingLayeredPsdCodec.encode(decoded.copy(composite=base)))
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(doc.copy(layers=listOf(stack[1])))}
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(doc.copy(layers=listOf(stack[0],stack[1].copy(groups=listOf("Other")))))}
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.encode(doc.copy(layers=listOf(stack[0],DrawingPsdLayer("Outside"),stack[1].copy(clipping=false))))}
    }
    @Test fun clippingOrphanAfterRealReorderOrDeletionCannotBindToSyntheticPaper(){
        val e=DrawingEngine(DrawingDocument(width=64,height=64,transparentPaper=false));val base=e.document.activeLayerId
        assertTrue(e.addLayer("Clipped"));val clip=e.document.activeLayerId;assertTrue(e.setLayerClipping(clip,true));val original=e.document
        assertEquals(listOf(base,clip),DrawingLayeredPsdCodec.validatedSourceLayers(original).map{it.id})
        assertTrue(e.reorderLayer(clip,0));val reordered=e.document;assertTrue(reordered.isValid());assertEquals(false,reordered.transparentPaper)
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.validatedSourceLayers(reordered)};assertEquals(reordered,e.document)
        assertTrue(e.undo());assertEquals(original,e.document);assertTrue(e.removeLayer(base));val removed=e.document
        assertTrue(removed.isValid());assertEquals(false,removed.transparentPaper);assertEquals(true,removed.activeLayer.clippingMask)
        assertThrows(IOException::class.java){DrawingLayeredPsdCodec.validatedSourceLayers(removed)};assertEquals(removed,e.document);assertTrue(e.undo());assertEquals(original,e.document)
    }
}
