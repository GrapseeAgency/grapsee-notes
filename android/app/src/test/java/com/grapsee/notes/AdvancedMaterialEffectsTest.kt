package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test
class AdvancedMaterialEffectsTest{
    private val w=48;private val h=40
    private fun fixture()=IntArray(w*h){i->val x=i%w;val y=i/w;val a=if(x==0)0 else if(x==1)96 else 255
        (a shl 24) or ((30+4*x).coerceAtMost(235) shl 16) or ((30+5*y).coerceAtMost(240) shl 8) or ((25+(x*17+y*11)%210))}
    @Test fun actualLibraryDistinctTextureAndControlResponse(){
        val ps=AdvancedMaterialCatalog.profiles;assertEquals(40,ps.size);assertEquals(8,ps.map{it.category}.distinct().size)
        val previews=ps.map{AdvancedMaterialEffects.materialPreview(it.id,48)!!.pixels.contentHashCode()};assertEquals(40,previews.distinct().size)
        val f=fixture();val default=AdvancedMaterialOverlay()
        fun image(o:AdvancedMaterialOverlay):IntArray=f.copyOf().also{assertTrue(AdvancedMaterialEffects.applyMaterial(it,w,h,o))}
        assertArrayEquals(f,image(default.copy(strength=0.0)))
        val base=image(default);assertFalse(base.contentEquals(f));assertTrue(base.indices.all{base[it] ushr 24==f[it] ushr 24})
        for(o in listOf(default.copy(strength=.1),default.copy(scale=2.0),default.copy(grain=.9),default.copy(roughness=.1),default.copy(height=.9),default.copy(detail=.1),default.copy(blendMode="screen")))assertFalse(image(o).contentEquals(base))
        assertFalse(AdvancedMaterialEffects.applyMaterial(f.copyOf(),w,h,default.copy(scale=0.0)))
    }
    @Test fun realAdjustmentsAndEffectsPreserveAlphaAndZeroAmount(){
        val f=fixture();val zero=AdvancedEffectStack();val unchanged=f.copyOf();assertTrue(AdvancedMaterialEffects.applyEffects(unchanged,w,h,zero));assertArrayEquals(f,unchanged)
        val adjustment=AdvancedImageAdjustments(exposure=.8,contrast=.2,highlights=-.1,shadows=.4,saturation=.15,temperature=.25,tint=-.1,clarity=.4,detail=.3)
        val changed=f.copyOf();assertTrue(AdvancedMaterialEffects.applyEffects(changed,w,h,AdvancedEffectStack(adjustment)));assertFalse(changed.contentEquals(f))
        assertTrue(changed.indices.all{changed[it] ushr 24==f[it] ushr 24})
        val hashes=mutableSetOf<Int>();for(e in AdvancedImageCatalog.effects){
            val x=f.copyOf();assertTrue(e.id,AdvancedMaterialEffects.applyEffects(x,w,h,AdvancedEffectStack(effects=listOf(AdvancedImageEffect(e.id)))))
            assertTrue(e.id,x.indices.all{x[it] ushr 24==f[it] ushr 24});assertFalse(e.id,x.contentEquals(f));hashes+=x.contentHashCode()
            val z=f.copyOf();assertTrue(AdvancedMaterialEffects.applyEffects(z,w,h,AdvancedEffectStack(effects=listOf(AdvancedImageEffect(e.id,0.0)))));assertArrayEquals(f,z)
        }
        assertEquals(27,hashes.size)
    }
    @Test fun orderedStackAndStrictPersistence(){
        val f=fixture();val a=AdvancedEffectStack(AdvancedImageAdjustments(exposure=.3,contrast=.18),listOf(AdvancedImageEffect("grain",.4),AdvancedImageEffect("warm",.8)))
        val b=a.copy(effects=a.effects.reversed());val x=f.copyOf();val y=f.copyOf()
        assertTrue(AdvancedMaterialEffects.applyEffects(x,w,h,a));assertTrue(AdvancedMaterialEffects.applyEffects(y,w,h,b));assertFalse(x.contentEquals(y))
        assertEquals(a,AdvancedMaterialEffectCodec.decodeEffects(AdvancedMaterialEffectCodec.encodeEffects(a)))
        val m=AdvancedMaterialOverlay("wood",.4,1.5,"overlay");assertEquals(m,AdvancedMaterialEffectCodec.decodeMaterial(AdvancedMaterialEffectCodec.encodeMaterial(m)))
        assertFalse(AdvancedEffectStack(effects=List(13){AdvancedImageEffect("warm")}).isValid())
        assertFalse(AdvancedImageEffect("fake").isValid());assertFalse(AdvancedImageAdjustments(exposure=4.0).isValid())
    }
    @Test fun actualUpscalePremultipliedAndRepairSelectedOnly(){
        val red=0xffff0000.toInt();val invisibleBlue=0x000000ff;val up=AdvancedMaterialEffects.upscale2x(intArrayOf(red,invisibleBlue),2,1)!!
        assertEquals(4,up.width);assertEquals(2,up.height);assertEquals(red,up.pixels[0]);assertEquals(0,up.pixels[3])
        for(p in up.pixels)if(p ushr 24>0)assertEquals(0xff0000,p and 0xffffff)
        val base=0xff637c9a.toInt();val original=IntArray(100){base};val mask=IntArray(100);original[44]=0xfff00000.toInt();mask[44]=255
        val repaired=AdvancedMaterialEffects.removeSelected(original,10,10,mask)!!
        assertArrayEquals(IntArray(100){base},repaired.pixels);assertEquals(0xfff00000.toInt(),original[44])
        assertNull(AdvancedMaterialEffects.removeSelected(original,10,10,IntArray(100){255}))
        val partially=mask.copyOf().apply{this[44]=128};val q=AdvancedMaterialEffects.removeSelected(original,10,10,partially)!!
        assertTrue(q.pixels[44]!=base&&q.pixels[44]!=original[44]);assertTrue(q.pixels.indices.filter{it!=44}.all{q.pixels[it]==original[it]})
    }
    @Test fun customPngIntegrityAndActualTexturePixels(){
        // Generate a known CRC-correct local 1px PNG once through independently specified chunks.
        val good=java.io.ByteArrayOutputStream();good.write(byteArrayOf(-119,80,78,71,13,10,26,10))
        fun chunk(type:String,body:ByteArray){val d=java.io.DataOutputStream(good);val ty=type.toByteArray();d.writeInt(body.size);d.write(ty);d.write(body);d.writeInt(java.util.zip.CRC32().apply{update(ty);update(body)}.value.toInt())}
        chunk("IHDR",byteArrayOf(0,0,0,1,0,0,0,1,8,6,0,0,0));val compressed=java.io.ByteArrayOutputStream();java.util.zip.DeflaterOutputStream(compressed).use{it.write(byteArrayOf(0,32,64,96,-1))}
        chunk("IDAT",compressed.toByteArray());chunk("IEND",byteArrayOf())
        val m=AdvancedMaterialImage("Custom",1,1,java.util.Base64.getEncoder().encodeToString(good.toByteArray()));assertTrue(m.isValid())
        assertFalse(m.copy(width=2).isValid());val corrupt=good.toByteArray().also{it[it.lastIndex]=(it.last()+1).toByte()};assertFalse(m.copy(pngBase64=java.util.Base64.getEncoder().encodeToString(corrupt)).isValid())
        val o=AdvancedMaterialOverlay(materialId="custom",customImage=m);val input=fixture();val result=input.copyOf()
        assertFalse(AdvancedMaterialEffects.applyMaterial(result,w,h,o));assertTrue(AdvancedMaterialEffects.applyMaterial(result,w,h,o,intArrayOf(0xff204060.toInt())))
        assertFalse(result.contentEquals(input));assertEquals(o,AdvancedMaterialEffectCodec.decodeMaterial(AdvancedMaterialEffectCodec.encodeMaterial(o)))
    }
}
