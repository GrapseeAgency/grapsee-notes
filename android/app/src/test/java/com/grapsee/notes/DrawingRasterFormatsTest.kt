package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.IOException
import java.io.Closeable
import org.w3c.dom.Node

class DrawingRasterFormatsTest {
    @Test fun actualPsdPixelsAndStrictBounds(){
        val rgba=byteArrayOf(255.toByte(),0,10,255.toByte(),4,120,220.toByte(),64)
        val raster=DrawingRgbaRaster(2,1,rgba)
        val encoded=DrawingPsdCodec.encode(raster)
        val actual=DrawingPsdCodec.decode(encoded)
        assertEquals(2,actual.width);assertEquals(1,actual.height)
        assertArrayEquals(rgba,actual.rgba)
        assertThrows(IOException::class.java){DrawingPsdCodec.decode(encoded.copyOf(encoded.size-1))}
        assertThrows(IOException::class.java){DrawingPsdCodec.decode(encoded.clone().also{it[23]=16})}
        assertThrows(IOException::class.java){DrawingPsdCodec.decode(encoded.clone().also{it[39]=2})}
        assertThrows(IllegalArgumentException::class.java){DrawingPsdCodec.encode(DrawingRgbaRaster(4096,4097,byteArrayOf()))}
    }

    @Test fun genuineRgbRawAndPackBitsComposite(){
        fun fixture(compression:Int):ByteArray{
            val buffer=ByteArrayOutputStream()
            DataOutputStream(buffer).use{out->
                out.writeBytes("8BPS");out.writeShort(1);out.write(ByteArray(6))
                out.writeShort(3);out.writeInt(1);out.writeInt(2);out.writeShort(8);out.writeShort(3)
                repeat(3){out.writeInt(0)};out.writeShort(compression)
                if(compression==0)out.write(byteArrayOf(0,255.toByte(),5,10,70,70))
                else{
                    out.writeShort(3);out.writeShort(3);out.writeShort(2)
                    out.write(byteArrayOf(1,0,255.toByte(),1,5,10,(-1).toByte(),70))
                }
            }
            return buffer.toByteArray()
        }
        val expected=byteArrayOf(0,5,70,255.toByte(),255.toByte(),10,70,255.toByte())
        for(compression in 0..1)assertArrayEquals(expected,DrawingPsdCodec.decode(fixture(compression)).rgba)
        assertThrows(IOException::class.java){DrawingPsdCodec.decode(fixture(1).copyOf(fixture(1).size-1))}
    }

    /** Independently decode both actual encoded frames with the JVM's GIF
     * implementation, including the literal-LZW reset boundary. */
    @Test fun actualAnimatedGifDecodesBothFramesAndWhite(){
        val width=251
        fun frame(rgb:Int):DrawingRgbaRaster{
            val data=ByteArray(width*4)
            repeat(width){i->
                val color=if(i==200)0xffffff else rgb
                data[4*i]=(color shr 16).toByte();data[4*i+1]=(color shr 8).toByte()
                data[4*i+2]=color.toByte();data[4*i+3]=255.toByte()
            }
            return DrawingRgbaRaster(width,1,data)
        }
        val encoded=DrawingGifCodec.encode(listOf(DrawingGifFrame(frame(0xff0000),170),DrawingGifFrame(frame(0x0000ff),350)))
        // Android's Gradle Kotlin compiler only exposes the Android SDK
        // compile classpath, which omits the host JDK java.desktop module.
        // The test itself runs on the real host JDK. Resolve the public
        // ImageIO API there, so the independent GIF decoder and every
        // original pixel/duration assertion are still exercised.
        val io=Class.forName("javax.imageio.ImageIO")
        val readerClass=Class.forName("javax.imageio.ImageReader")
        val imageClass=Class.forName("java.awt.image.BufferedImage")
        val metadataClass=Class.forName("javax.imageio.metadata.IIOMetadata")
        val integer=Int::class.javaPrimitiveType!!
        val readers=io.getMethod("getImageReadersByFormatName",String::class.java)
            .invoke(null,"gif") as Iterator<*>
        val reader=requireNotNull(readers.next())
        try{
            val stream=io.getMethod("createImageInputStream",Any::class.java)
                .invoke(null,encoded.inputStream()) as Closeable
            stream.use{
                readerClass.getMethod("setInput",Any::class.java).invoke(reader,it)
                val frameCount=readerClass.getMethod("getNumImages",Boolean::class.javaPrimitiveType!!)
                    .invoke(reader,true) as Int
                assertEquals(2,frameCount)
                val read=readerClass.getMethod("read",integer)
                val rgb=imageClass.getMethod("getRGB",integer,integer)
                for((index,expected) in listOf(0xffff0000.toInt(),0xff0000ff.toInt()).withIndex()){
                    val image=read.invoke(reader,index)
                    assertEquals(width,imageClass.getMethod("getWidth").invoke(image) as Int)
                    assertEquals(expected,rgb.invoke(image,0,0) as Int)
                    assertEquals(expected,rgb.invoke(image,250,0) as Int)
                    assertEquals(-1,rgb.invoke(image,200,0) as Int)
                    val metadata=readerClass.getMethod("getImageMetadata",integer).invoke(reader,index)
                    val tree=metadataClass.getMethod("getAsTree",String::class.java)
                        .invoke(metadata,"javax_imageio_gif_image_1.0") as Node
                    val control=(0 until tree.childNodes.length).map{tree.childNodes.item(it)}
                        .single{it.nodeName=="GraphicControlExtension"}
                    assertEquals(if(index==0)"17" else "35",control.attributes.getNamedItem("delayTime").nodeValue)
                }
            }
        }finally{
            readerClass.getMethod("dispose").invoke(reader)
        }
    }
    @Test fun asymmetricFullSizeGifPreservesDimensionsTimingAndRejectsOversized(){
        fun frame(width:Int,height:Int,second:Boolean):DrawingRgbaRaster{
            val data=ByteArray(width*height*4)
            for(y in 0 until height)for(x in 0 until width){val i=(y*width+x)*4
                val inside=y in 100..500&&x in (if(second)480..750 else 80..350)
                data[i]=if(inside&&!second)255.toByte() else 0
                data[i+1]=if(inside&&second)255.toByte() else 0
                data[i+2]=0;data[i+3]=255.toByte()}
            return DrawingRgbaRaster(width,height,data)
        }
        val encoded=DrawingGifCodec.encode(listOf(DrawingGifFrame(frame(1024,640,false),100),DrawingGifFrame(frame(1024,640,true),180)))
        val io=Class.forName("javax.imageio.ImageIO");val readerClass=Class.forName("javax.imageio.ImageReader")
        val imageClass=Class.forName("java.awt.image.BufferedImage");val metadataClass=Class.forName("javax.imageio.metadata.IIOMetadata");val integer=Int::class.javaPrimitiveType!!
        val reader=requireNotNull((io.getMethod("getImageReadersByFormatName",String::class.java).invoke(null,"gif") as Iterator<*>).next())
        try{(io.getMethod("createImageInputStream",Any::class.java).invoke(null,encoded.inputStream()) as Closeable).use{stream->
            readerClass.getMethod("setInput",Any::class.java).invoke(reader,stream)
            assertEquals(2,readerClass.getMethod("getNumImages",Boolean::class.javaPrimitiveType!!).invoke(reader,true))
            for(index in 0..1){val image=readerClass.getMethod("read",integer).invoke(reader,index);val rgb=imageClass.getMethod("getRGB",integer,integer)
                assertEquals(1024,imageClass.getMethod("getWidth").invoke(image));assertEquals(640,imageClass.getMethod("getHeight").invoke(image))
                assertEquals(if(index==0)0xffff0000.toInt() else 0xff00ff00.toInt(),rgb.invoke(image,if(index==0)180 else 580,240));assertEquals(0xff000000.toInt(),rgb.invoke(image,if(index==0)580 else 180,240))
                val metadata=readerClass.getMethod("getImageMetadata",integer).invoke(reader,index)
                val tree=metadataClass.getMethod("getAsTree",String::class.java).invoke(metadata,"javax_imageio_gif_image_1.0") as Node
                val children=tree.childNodes;val control=(0 until children.length).map{children.item(it)}.first{it.nodeName=="GraphicControlExtension"}
                assertEquals(if(index==0)"10" else "18",control.attributes.getNamedItem("delayTime").nodeValue)
            }
        }}finally{readerClass.getMethod("dispose").invoke(reader)}
        assertThrows(IllegalArgumentException::class.java){DrawingGifCodec.encode(listOf(DrawingGifFrame(frame(2560,1600,false),100)))}
        val original=DrawingDocument(width=2560,height=1600)
        assertEquals(original,DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(original)))
    }
}
