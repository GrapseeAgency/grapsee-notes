package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.zip.CRC32
import java.util.zip.Inflater
import kotlin.math.roundToInt

private fun rasterBound(w:Int,h:Int){require(w in 1..8192&&h in 1..8192&&w.toLong()*h<=16_777_216)}
/** Single-frame PNG, bounded inflate, CRCs, row filters, legal channels and
 * exact scanline count (including Adam7). No Android decoder needed on reopen. */
internal fun paperPngSize(b:ByteArray):Pair<Int,Int>{
    require(b.size>=45&&b.copyOfRange(0,8).contentEquals(byteArrayOf(-119,80,78,71,13,10,26,10)))
    fun n(i:Int)=b[i].toInt() and 255
    fun u(i:Int):Long=(n(i).toLong() shl 24) or (n(i+1).toLong() shl 16) or (n(i+2).toLong() shl 8) or n(i+3).toLong()
    var off=8;var w=0;var h=0;var depth=0;var color=0;var adam=0;var ended=false;var seenData=false;var dataClosed=false;var palette=false
    val compressed=ByteArrayOutputStream()
    while(off<=b.size-12&&!ended){val len=u(off);require(len<=b.size-off-12);val size=len.toInt();val start=off+8;val end=start+size;val name=String(b,off+4,4,Charsets.US_ASCII)
        require(CRC32().apply{update(b,off+4,size+4)}.value==u(end));if(off==8)require(name=="IHDR");if(seenData&&name!="IDAT")dataClosed=true
        when(name){
            "IHDR"->{require(off==8&&size==13);w=u(start).toInt();h=u(start+4).toInt();rasterBound(w,h)
                depth=n(start+8);color=n(start+9);require(when(color){0->depth in setOf(1,2,4,8,16);3->depth in setOf(1,2,4,8);2,4,6->depth==8||depth==16;else->false});adam=n(start+12);require(n(start+10)==0&&n(start+11)==0&&adam in 0..1)}
            "PLTE"->{require(!palette&&!seenData&&size in 3..768&&size%3==0&&color!=0&&color!=4);if(color==3)require(size/3<=1 shl depth);palette=true}
            "IDAT"->{require(!dataClosed&&(color!=3||palette));seenData=true;compressed.write(b,start,size)}
            "IEND"->{require(size==0&&seenData&&end+4==b.size);ended=true}
            "acTL","fcTL","fdAT"->error("Animated PNG requires an explicit still conversion")
            else->{require(name.length==4&&name.all{it in 'A'..'Z'||it in 'a'..'z'}&&name[0] in 'a'..'z')}
        };off=end+4}
    require(ended&&off==b.size)
    val channels=when(color){0,3->1;2->3;4->2;else->4};val scan=ByteArray(65536)
    val inf=Inflater();try{inf.setInput(compressed.toByteArray())
        val passes=if(adam==0)arrayOf(intArrayOf(0,0,1,1))else arrayOf(intArrayOf(0,0,8,8),intArrayOf(4,0,8,8),intArrayOf(0,4,4,8),intArrayOf(2,0,4,4),intArrayOf(0,2,2,4),intArrayOf(1,0,2,2),intArrayOf(0,1,1,2))
        for((x,y,sx,sy)in passes){if(w<=x||h<=y)continue;val cols=(w-x+sx-1)/sx;val rows=(h-y+sy-1)/sy
            val row=1+(cols*channels*depth+7)/8;var at=0;var remain=row*rows
            while(remain>0){val got=inf.inflate(scan,0,minOf(scan.size,remain));require(got>0);var first=(row-at)%row
                while(first<got){require((scan[first].toInt() and 255) in 0..4);first+=row};at=(at+got)%row;remain-=got}}
        require(inf.inflate(scan,0,1)==0&&inf.finished()&&inf.remaining==0)
    }finally{inf.end()};return w to h
}
private fun probeRaster(bytes:ByteArray,type:String):Pair<Int,Int>{
    val opts=BitmapFactory.Options().apply{inJustDecodeBounds=true;inScaled=false};BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts)
    require(opts.outMimeType=="image/"+type);rasterBound(opts.outWidth,opts.outHeight)
    if(type=="jpeg"){require(bytes.size>=4&&bytes[0]==(-1).toByte()&&bytes[1]==0xd8.toByte()&&bytes[bytes.size-2]==(-1).toByte()&&bytes.last()==0xd9.toByte())}
    if(type=="webp"){
        fun s(o:Int)=String(bytes,o,4,Charsets.US_ASCII)
        fun le(o:Int):Long=(0..3).fold(0L){v,i->v or ((bytes[o+i].toLong() and 255) shl (8*i))}
        require(bytes.size>=20&&s(0)=="RIFF"&&s(8)=="WEBP"&&le(4)==bytes.size.toLong()-8)
        var p=12;while(p<=bytes.size-8){val name=s(p);val len=le(p+4);require(len<=bytes.size-p-8&&name !in setOf("ANIM","ANMF"))
            if(name=="VP8X")require(len>=10&&(bytes[p+8].toInt() and 2)==0)
            p+=(8+len+(len and 1)).toInt()};require(p==bytes.size)
    };return opts.outWidth to opts.outHeight
}
internal fun paperVisualSourceSize(b:ByteArray,type:String):Triple<Int,Int,Int> = when(type){
    "png"->paperPngSize(b).let{Triple(it.first,it.second,1)}
    "gif"->PaperBoundedGif.decode(b).let{Triple(it.width,it.height,it.frames.size)}
    "svg"->{var size:Pair<Int,Int>?=null;StudioMedia.simpleSvg(b){w,h->rasterBound(w,h);size=w to h}.recycle();requireNotNull(size).let{Triple(it.first,it.second,1)}}
    "jpeg","webp"->probeRaster(b,type).let{(w,h)->
        val options=BitmapFactory.Options().apply{inSampleSize=8;inScaled=false};requireNotNull(BitmapFactory.decodeByteArray(b,0,b.size,options)).recycle();Triple(w,h,1)}
    else->error("Unsupported local visual")
}
/** Always preserve exact original; a separate bounded PNG is only a display
 * representation. If a lossless 4 MiB derivative requires a smaller size it
 * is explicitly downsampled, never stretched or substituted. */
internal fun paperCreateVisual(bytes:ByteArray,type:String,alt:String,assetId:String?=null):PaperVisualRef{
    require(bytes.size in 1..10*1024*1024)
    var w=0;var h=0;var frames=1
    var image=when(type){
        "gif"->{val g=PaperBoundedGif.decode(bytes);w=g.width;h=g.height;frames=g.frames.size;Bitmap.createBitmap(g.frames.first().pixels,w,h,Bitmap.Config.ARGB_8888)}
        "svg"->StudioMedia.simpleSvg(bytes){x,y->rasterBound(x,y);w=x;h=y}
        "jpeg","png","webp"->{val size=if(type=="png")paperPngSize(bytes)else probeRaster(bytes,type);w=size.first;h=size.second
            var sample=1;while(maxOf(w,h)/sample>=3200)sample*=2
            requireNotNull(BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{inSampleSize=sample;inScaled=false}))}
        else->error("Unsupported visual")
    }
    try{
        if(type=="jpeg")image=orientPaperRasterSafe(image,bytes)
        val orientationScale=minOf(1.0,1600.0/maxOf(image.width,image.height),w.toDouble()/image.width,h.toDouble()/image.height)
        if(orientationScale<1.0){val scale=orientationScale;val next=Bitmap.createScaledBitmap(image,(image.width*scale).roundToInt().coerceAtLeast(1),(image.height*scale).roundToInt().coerceAtLeast(1),true);if(next!==image)image.recycle();image=next}
        while(true){val out=ByteArrayOutputStream();require(image.compress(Bitmap.CompressFormat.PNG,100,out));val png=out.toByteArray()
            if(png.size<=4*1024*1024){val src=PaperVisualBlob.of(bytes);val display=if(type=="png"&&bytes.contentEquals(png))src else PaperVisualBlob.of(png)
                return PaperVisualRef(src,display,type,w,h,image.width,image.height,frames,alt,assetId).checked()}
            val next=Bitmap.createScaledBitmap(image,(image.width*0.85).toInt().coerceAtLeast(1),(image.height*0.85).toInt().coerceAtLeast(1),true);require(next!==image);image.recycle();image=next}
    }finally{image.recycle()}
}
