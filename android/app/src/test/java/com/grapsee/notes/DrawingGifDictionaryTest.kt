package com.grapsee.notes

import java.io.ByteArrayOutputStream
import java.io.Closeable
import org.junit.Assert.*
import org.junit.Test

class DrawingGifDictionaryTest {
    private fun encode(width:Int,height:Int,pixels:IntArray):ByteArray{
        val bytes=ByteArrayOutputStream()
        DrawingGifCodec.Writer(bytes,width,height).apply{appendArgb(pixels,80);finish()}
        return bytes.toByteArray()
    }
    // Resolve the independent host JDK GIF reader at execution, not via the
    // Android compile classpath (java.desktop does not ship in an Android APK).
    private fun decode(bytes:ByteArray,w:Int,h:Int,frame:Int=0):IntArray{
        val io=Class.forName("javax.imageio.ImageIO")
        val readerClass=Class.forName("javax.imageio.ImageReader")
        val int=Int::class.javaPrimitiveType!!
        val reader=(io.getMethod("getImageReadersByFormatName",String::class.java).invoke(null,"GIF") as Iterator<*>).next()!!
        try{
            (io.getMethod("createImageInputStream",Any::class.java).invoke(null,bytes.inputStream()) as Closeable).use{input->
                readerClass.getMethod("setInput",Any::class.java).invoke(reader,input)
                val im=readerClass.getMethod("read",int).invoke(reader,frame)
                val type=Class.forName("java.awt.image.BufferedImage")
                assertEquals(w,type.getMethod("getWidth").invoke(im));assertEquals(h,type.getMethod("getHeight").invoke(im))
                return type.getMethod("getRGB",int,int,int,int,IntArray::class.java,int,int)
                    .invoke(im,0,0,w,h,IntArray(w*h),0,w) as IntArray
            }
        }finally{readerClass.getMethod("dispose").invoke(reader)}
    }
    private fun assertPaletteAndAlpha(pixels:IntArray,actual:IntArray){
        assertEquals(pixels.size,actual.size)
        for(i in pixels.indices){
            val p=pixels[i]
            if((p ushr 24)<128){assertEquals("alpha@$i",0,actual[i] ushr 24);continue}
            var index=((p ushr 16) and 224) or (((p ushr 8) and 224) ushr 3) or ((p and 255) ushr 6)
            if(index==254)index=255
            val expected=0xff000000.toInt() or (((index ushr 5)*255/7) shl 16) or ((((index ushr 2) and 7)*255/7) shl 8) or ((index and 3)*255/3)
            assertEquals("RGB332@$i",expected,actual[i])
        }
    }
    private fun colorForIndex(i:Int)=0xff000000.toInt() or ((i and 224) shl 16) or (((i ushr 2) and 7) shl 13) or ((i and 3) shl 6)
    /** Decoder-side code-width accounting plus standard-format block traversal.
     * This only observes real wire codes; independent JDK ImageIO validates pixels. */
    private fun trace(bytes:ByteArray):Pair<Set<Int>,Int>{
        fun u(i:Int)=bytes[i].toInt() and 255
        var offset=13+3*(1 shl ((u(10) and 7)+1))
        while(u(offset)==0x21){
            offset+=2
            while(u(offset)>0){offset+=u(offset)+1};offset++
        }
        assertEquals(0x2c,u(offset));val packed=u(offset+9)
        offset+=10;if((packed and 128)!=0)offset+=3*(1 shl ((packed and 7)+1))
        assertEquals(8,u(offset++))
        val payload=ByteArrayOutputStream()
        while(u(offset)>0){val n=u(offset++);payload.write(bytes,offset,n);offset+=n}
        val stream=payload.toByteArray();var bit=0;var size=9;var next=258;var hasPrevious=false;var clears=0
        val widths=mutableSetOf<Int>()
        while(bit+size<=stream.size*8){
            var code=0;for(j in 0 until size){val pos=bit+j;val value=(stream[pos/8].toInt() ushr (pos and 7)) and 1;code=code or (value shl j)}
            bit+=size;widths+=size
            when(code){
                256->{size=9;next=258;hasPrevious=false;clears++}
                257->return widths to clears
                else->{
                    assertTrue("invalid dictionary ref=$code next=$next",code<=next)
                    if(hasPrevious&&next<4096){next++;if(next==(1 shl size)&&size<12)size++}
                    hasPrevious=true
                }
            }
        }
        error("missing GIF end code")
    }
    @Test fun opaqueFirstFrameRestoresTransparentCanvasForFollowingMovingShapes(){
        // ImageIO returns individual images; its first image must declare the
        // logical background index transparent for disposal 2 in GIF players.
        val frames=arrayOf(IntArray(8){0xffff0000.toInt()},
            IntArray(8){if(it==2)0xff00ff00.toInt() else 0},
            IntArray(8){if(it==7)0xff0000ff.toInt() else 0})
        val out=ByteArrayOutputStream()
        DrawingGifCodec.Writer(out,4,2).apply {frames.forEach{appendArgb(it,80)};finish()}
        val bytes=out.toByteArray()
        for(i in frames.indices)assertPaletteAndAlpha(frames[i],decode(bytes,4,2,i))
        val bg=bytes[11].toInt() and 255
        val io=Class.forName("javax.imageio.ImageIO")
        val rc=Class.forName("javax.imageio.ImageReader")
        val reader=(io.getMethod("getImageReadersByFormatName",String::class.java).invoke(null,"GIF") as Iterator<*>).next()!!
        try{
            (io.getMethod("createImageInputStream",Any::class.java).invoke(null,bytes.inputStream()) as Closeable).use{input->
                rc.getMethod("setInput",Any::class.java).invoke(reader,input)
                for(i in frames.indices){
                    val meta=rc.getMethod("getImageMetadata",Int::class.javaPrimitiveType).invoke(reader,i)
                    val root=Class.forName("javax.imageio.metadata.IIOMetadata")
                        .getMethod("getAsTree",String::class.java).invoke(meta,"javax_imageio_gif_image_1.0") as org.w3c.dom.Element
                    val control=root.getElementsByTagName("GraphicControlExtension").item(0) as org.w3c.dom.Element
                    assertEquals("restoreToBackgroundColor",control.getAttribute("disposalMethod"))
                    assertEquals("TRUE",control.getAttribute("transparentColorFlag"))
                    assertEquals(bg,control.getAttribute("transparentColorIndex").toInt())
                }
            }
        }finally{rc.getMethod("dispose").invoke(reader)}
    }
    @Test fun highEntropyCrossesEveryCodeWidthAndClearsWithoutPixelLoss(){
        val w=449;val h=277;var seed=0x2468137
        val pixels=IntArray(w*h){i->
            seed=seed xor (seed shl 13);seed=seed xor (seed ushr 17);seed=seed xor (seed shl 5)
            ((if(i%71==0)127 else if(i%53==0)128 else 255) shl 24) or (seed and 0xffffff)
        }
        val bytes=encode(w,h,pixels);val (widths,clears)=trace(bytes)
        assertEquals(setOf(9,10,11,12),widths);assertTrue("must exercise full dictionary resets: $clears",clears>10)
        assertPaletteAndAlpha(pixels,decode(bytes,w,h))
    }
    @Test fun terminalCodeAtWidthBoundaryAndLongRunsRemainDecodable(){
        for(length in listOf(1,2,253,254,255,256,257,385,512,1025)){
            val pixels=IntArray(length){i->colorForIndex(i%254)}
            val bytes=encode(length,1,pixels);trace(bytes);assertPaletteAndAlpha(pixels,decode(bytes,length,1))
        }
        val w=1024;val h=640
        val art=IntArray(w*h){i->val x=i%w;val y=i/w;when{y>525->0xff223344.toInt();x in 330..540&&y in 130..250->0xffcc3322.toInt();else->0}}
        val encoded=encode(w,h,art)
        assertTrue("flat artist content should use a real dictionary: ${encoded.size} bytes",encoded.size<15_000)
        assertPaletteAndAlpha(art,decode(encoded,w,h))
    }
    @Test fun streamingArgbAndPortableRgbaProduceIdenticalSubblocksAndRejectBadState(){
        val p=intArrayOf(0x7fffffff,0x80ffffff.toInt(),0xffe1fe80.toInt(),0xff102030.toInt())
        val rgba=ByteArray(16){i->val pixel=p[i/4];(pixel ushr intArrayOf(16,8,0,24)[i%4]).toByte()}
        val portable=DrawingGifCodec.encode(listOf(DrawingGifFrame(DrawingRgbaRaster(4,1,rgba),80)))
        assertArrayEquals(portable,encode(4,1,p));assertPaletteAndAlpha(p,decode(portable,4,1))
        val writer=DrawingGifCodec.Writer(ByteArrayOutputStream(),4,1)
        assertThrows(IllegalArgumentException::class.java){writer.finish()}
        assertThrows(IllegalArgumentException::class.java){writer.appendArgb(IntArray(5),80)}
        writer.appendArgb(p,80);writer.finish()
        assertThrows(IllegalArgumentException::class.java){writer.appendArgb(p,80)}
    }
}
