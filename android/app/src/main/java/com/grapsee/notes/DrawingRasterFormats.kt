package com.grapsee.notes

import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.IOException

/** Straight-alpha, interleaved RGBA pixels. This is distinct from the
 * platform renderer. Bounded dimensions prevent malicious image imports from
 * allocating unbounded memory. */
internal data class DrawingRgbaRaster(val width:Int,val height:Int,val rgba:ByteArray){
    val isValid:Boolean get()=width in 1..4096&&height in 1..4096&&
        width.toLong()*height<=16L*1024*1024&&rgba.size.toLong()==width.toLong()*height*4L
}
internal data class DrawingGifFrame(val raster:DrawingRgbaRaster,val durationMs:Int)

/** Actual Photoshop PSD version 1 composite image support. This is
 * deliberately flattened RGB/RGBA 8-bit, not a fake claim to decode editable
 * Photoshop layers, 16/32-bit or CMYK. ZIP RGB8 supports at most six megapixels. */
internal object DrawingPsdCodec {
    private class Reader(private val data:ByteArray){
        var pos=0
        fun remaining()=data.size-pos
        fun byte():Int{if(pos>=data.size)throw IOException("Truncated PSD");return data[pos++].toInt() and 255}
        fun u16()=(byte() shl 8) or byte()
        fun u32():Long=(byte().toLong() shl 24) or (byte().toLong() shl 16) or (byte().toLong() shl 8) or byte().toLong()
        fun skip(n:Long){if(n<0||n>remaining())throw IOException("Invalid PSD section length");pos+=n.toInt()}
        fun bytes(n:Int):ByteArray{if(n<0||n>remaining())throw IOException("Truncated PSD");return data.copyOfRange(pos,pos+n).also{pos+=n}}
    }
    private fun requireFormat(condition:Boolean,message:String){if(!condition)throw IOException(message)}
    /** Bounded, exact one-member zlib decoding for RGB8 planes. PSD prediction
     * is a modulo-256 horizontal delta and restarts at each channel scanline. */
    fun inflatePlane(data:ByteArray,width:Int,rows:Int,predicted:Boolean):ByteArray {
        val n=width.toLong()*rows
        requireFormat(width>=0&&rows>=0&&n in 0..24L*1024*1024&&data.isNotEmpty(),"PSD ZIP plane exceeds the decode budget.")
        val result=ByteArray(n.toInt());val inflater=java.util.zip.Inflater();val extra=ByteArray(1)
        try {
            inflater.setInput(data);var filled=0
            while(!inflater.finished()){
                val count=if(filled<result.size)inflater.inflate(result,filled,result.size-filled)else inflater.inflate(extra)
                if(filled==result.size && count>0)throw IOException("PSD ZIP plane expands beyond its declared bounds.")
                filled+=count
                if(count==0 && !inflater.finished())throw IOException("Incomplete or invalid PSD ZIP plane.")
            }
            requireFormat(filled==result.size&&inflater.remaining==0,"PSD ZIP length or trailing member is invalid.")
        }catch(e:java.util.zip.DataFormatException){throw IOException("Malformed PSD ZIP stream.",e)}finally{inflater.end()}
        if(predicted&&width>1)for(y in 0 until rows)for(x in 1 until width){val i=y*width+x;result[i]=(result[i].toInt()+result[i-1].toInt()).toByte()}
        return result
    }
    fun decode(bytes:ByteArray):DrawingRgbaRaster{
        requireFormat(bytes.size in 26..(80*1024*1024),"PSD is too large or incomplete.")
        val r=Reader(bytes)
        requireFormat(r.bytes(4).contentEquals(byteArrayOf(56,66,80,83)),"Not a Photoshop PSD file.")
        requireFormat(r.u16()==1,"Only flattened PSD version 1 is supported.")
        requireFormat(r.bytes(6).all{it==0.toByte()},"Invalid PSD header.")
        val channels=r.u16();val h=r.u32();val w=r.u32();val depth=r.u16();val mode=r.u16()
        requireFormat(channels in 3..4&&depth==8&&mode==3,"PSD must have an 8-bit RGB/RGBA composite.")
        requireFormat(w in 1L..4096L&&h in 1L..4096L&&w*h<=16L*1024*1024,"PSD dimensions exceed the drawing limit.")
        repeat(3){r.skip(r.u32())} // color data, resources, layer/mask section; composite only
        val compression=r.u16()
        requireFormat(compression in 0..3,"Unsupported PSD compression.")
        val width=w.toInt();val height=h.toInt();val pixels=width*height
        if(compression>=2)requireFormat(pixels<=6*1024*1024,"ZIP PSD composite exceeds the six-megapixel decode budget.")
        val rgba=ByteArray(pixels*4)
        for(i in 0 until pixels)rgba[i*4+3]=(-1).toByte()
        if(compression==0){
            requireFormat(r.remaining()==pixels*channels,"PSD composite image length is invalid.")
            for(channel in 0 until channels)for(i in 0 until pixels)rgba[i*4+channel]=r.byte().toByte()
        }else if(compression>=2){
            val planar=inflatePlane(r.bytes(r.remaining()),width,height*channels,compression==3)
            for(c in 0 until channels)for(i in 0 until pixels)rgba[i*4+c]=planar[c*pixels+i]
        }else{
            val counts=IntArray(channels*height){r.u16()}
            for(channel in 0 until channels)for(y in 0 until height){
                val row=r.bytes(counts[channel*height+y]);var input=0;var x=0
                while(input<row.size){
                    val code=row[input++].toInt()
                    when{
                        code>=0->{val n=code+1;requireFormat(input+n<=row.size&&x+n<=width,"Invalid PSD literal row.")
                            repeat(n){rgba[(y*width+x++)*4+channel]=row[input++]}}
                        code>=-127->{val n=1-code;requireFormat(input<row.size&&x+n<=width,"Invalid PSD repeat row.")
                            val value=row[input++];repeat(n){rgba[(y*width+x++)*4+channel]=value}}
                        // -128 is a PackBits no-op; it never advances pixels.
                    }
                }
                requireFormat(x==width,"PSD PackBits row is incomplete.")
            }
            requireFormat(r.remaining()==0,"Unexpected bytes after PSD composite.")
        }
        return DrawingRgbaRaster(width,height,rgba)
    }
    fun encode(raster:DrawingRgbaRaster):ByteArray{
        require(raster.isValid){"Drawing pixels exceed PSD limits."}
        val pixels=raster.width*raster.height
        val out=ByteArrayOutputStream(40+pixels*4)
        DataOutputStream(out).use{d->
            d.writeBytes("8BPS");d.writeShort(1);d.write(ByteArray(6))
            d.writeShort(4);d.writeInt(raster.height);d.writeInt(raster.width);d.writeShort(8);d.writeShort(3)
            repeat(3){d.writeInt(0)} // no color/resources/layer tables: real flattened PSD
            d.writeShort(0) // actual raw planar composite
            val plane=ByteArray(pixels)
            for(channel in 0..3){for(i in 0 until pixels)plane[i]=raster.rgba[i*4+channel];d.write(plane)}
        }
        return out.toByteArray()
    }
}

/** Looping GIF89a with RGB332/one transparent index, bounded adaptive LZW and
 * 255-byte GIF data sub-blocks. The animation exporter streams frames from its
 * evaluated renderer; it need not retain the entire timeline in pixel memory. */
internal object DrawingGifCodec {
    private const val CLEAR=256
    private const val END=257
    private const val MAX_CODES=4096
    private const val TRANSPARENT=254

    private fun java.io.OutputStream.le16(v:Int){write(v and 255);write(v ushr 8 and 255)}

    /** Pack low-bit-first codes directly into GIF data blocks. The pending count
     * is at most seven before each (up to twelve-bit) code. */
    private class SubBlocks(private val out:java.io.OutputStream) {
        private val block=ByteArray(255)
        private var size=0
        private var accumulator=0
        private var bits=0
        private fun flushBlock(){if(size>0){out.write(size);out.write(block,0,size);size=0}}
        private fun byte(value:Int){block[size++]=value.toByte();if(size==block.size)flushBlock()}
        fun code(value:Int,width:Int){
            accumulator=accumulator or (value shl bits);bits+=width
            while(bits>=8){byte(accumulator and 255);accumulator=accumulator ushr 8;bits-=8}
        }
        fun finish(){if(bits!=0)byte(accumulator and 255);flushBlock();out.write(0)}
    }

    private fun index(red:Int,green:Int,blue:Int):Int {
        val value=(red and 224) or ((green and 224) ushr 3) or (blue ushr 6)
        return if(value==TRANSPARENT)255 else value
    }

    /** Caller owns the stream and finalizes the private output only on success. */
    class Writer(private val out:java.io.OutputStream, private val width:Int,private val height:Int){
        private var frames=0
        private var finished=false
        private val keys=IntArray(8192)
        private val codes=ShortArray(8192)
        init {
            require(width in 1..2048&&height in 1..2048)
            out.write("GIF89a".toByteArray(Charsets.US_ASCII));out.le16(width);out.le16(height)
            out.write(0xf7);out.write(TRANSPARENT);out.write(0)
            for(i in 0..255){out.write(((i ushr 5) and 7)*255/7);out.write(((i ushr 2) and 7)*255/7);out.write((i and 3)*255/3)}
            out.write(byteArrayOf(0x21,0xff.toByte(),11));out.write("NETSCAPE2.0".toByteArray(Charsets.US_ASCII))
            out.write(byteArrayOf(3,1,0,0,0))
        }

        fun append(frame:DrawingGifFrame) {
            val raster=frame.raster
            require(raster.isValid&&raster.width==width&&raster.height==height)
            val data=raster.rgba
            appendPixels(frame.durationMs){ i ->
                val p=i*4
                if((data[p+3].toInt() and 255)<128)TRANSPARENT
                else index(data[p].toInt() and 255,data[p+1].toInt() and 255,data[p+2].toInt() and 255)
            }
        }
        /** Android Bitmap.getPixels supplies straight-alpha ARGB (including
         * antialiased edges). No duplicate RGBA frame buffer is allocated. */
        fun appendArgb(argb:IntArray,durationMs:Int){
            require(argb.size==width*height)
            appendPixels(durationMs){i->
                val p=argb[i]
                if((p ushr 24)<128)TRANSPARENT else index(p ushr 16 and 255,p ushr 8 and 255,p and 255)
            }
        }

        private inline fun appendPixels(durationMs:Int,indexAt:(Int)->Int){
            require(!finished&&frames<120&&durationMs>0)
            val count=width*height
            require(count.toLong()*(frames+1)<=24L*1024*1024){"Reduce GIF frame size or count."}
            // Disposal 2 restores the preceding frame's background before the
            // next image is drawn. Even opaque frames must declare that our
            // reserved background index is transparent: the following full
            // frame may contain holes. Opaque pixels never encode that index.
            out.write(byteArrayOf(0x21,0xf9.toByte(),4,9))
            out.le16(((durationMs.toLong()+5)/10).coerceIn(1,65535).toInt());out.write(TRANSPARENT);out.write(0)
            out.write(0x2c);out.le16(0);out.le16(0);out.le16(width);out.le16(height);out.write(0)
            out.write(8) // global 256-colour palette
            val blocks=SubBlocks(out)
            keys.fill(-1)
            var next=258;var widthBits=9
            blocks.code(CLEAR,widthBits)
            var prefix=indexAt(0)
            for(i in 1 until count){
                val symbol=indexAt(i);val key=(prefix shl 8) or symbol
                // Open addressing with at most 3838 entries in 8192 slots.
                var slot=((key xor (key ushr 9))*-1640531527) ushr 19
                while(keys[slot]!=-1&&keys[slot]!=key){slot=(slot+1) and 8191}
                if(keys[slot]==key){prefix=codes[slot].toInt();continue}
                blocks.code(prefix,widthBits)
                // Decoder's dictionary trails encoder insertion by one entry.
                // Grow only after emitting the code that lets it reach 2^width.
                if(next==(1 shl widthBits)&&widthBits<12)widthBits++
                if(next<MAX_CODES){keys[slot]=key;codes[slot]=next.toShort();next++}
                else{blocks.code(CLEAR,widthBits);keys.fill(-1);next=258;widthBits=9}
                prefix=symbol
            }
            blocks.code(prefix,widthBits)
            if(next==(1 shl widthBits)&&widthBits<12)widthBits++
            blocks.code(END,widthBits);blocks.finish();frames++
        }
        fun finish(){require(!finished&&frames>0);out.write(0x3b);finished=true}
    }
    fun encode(frames:List<DrawingGifFrame>):ByteArray{
        require(frames.isNotEmpty()&&frames.size<=120){"Choose 1–120 frames to export."}
        val first=frames.first().raster
        require(first.isValid&&first.width.toLong()*first.height*frames.size<=24L*1024*1024){"Reduce GIF frame size or count."}
        val output=ByteArrayOutputStream()
        val writer=Writer(output,first.width,first.height)
        frames.forEach(writer::append);writer.finish();return output.toByteArray()
    }
}
