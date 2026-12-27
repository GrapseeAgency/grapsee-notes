package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.IOException
import javax.imageio.ImageIO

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
        val reader=ImageIO.getImageReadersByFormatName("gif").next()
        ImageIO.createImageInputStream(encoded.inputStream()).use{stream->
            reader.input=stream
            assertEquals(2,reader.getNumImages(true))
            for((index,expected) in listOf(0xffff0000.toInt(),0xff0000ff.toInt()).withIndex()){
                val image=reader.read(index)
                assertEquals(width,image.width);assertEquals(expected,image.getRGB(0,0))
                assertEquals(expected,image.getRGB(250,0));assertEquals(-1,image.getRGB(200,0))
                val metadata=reader.getImageMetadata(index).getAsTree("javax_imageio_gif_image_1.0")
                val control=(0 until metadata.childNodes.length).map{metadata.childNodes.item(it)}
                    .single{it.nodeName=="GraphicControlExtension"}
                assertEquals(if(index==0)"17" else "35",control.attributes.getNamedItem("delayTime").nodeValue)
            }
        }
        reader.dispose()
    }
}
