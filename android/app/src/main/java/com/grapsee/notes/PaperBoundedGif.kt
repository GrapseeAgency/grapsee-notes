package com.grapsee.notes

/** Offline GIF87a/89a parser and compositor. No Movie, disk I/O, WebView, or
 * header-only claims. Both compressed indices and decoded canvas allocation
 * are bounded before a frame is exposed. ARGB pixels returned to callers are
 * owned copies; mutable decoder state never enters a durable note. */
internal class PaperBoundedGif private constructor(val width:Int,val height:Int,val iterations:Int?,val frames:List<Frame>) {
    data class Frame(val pixels:IntArray,val durationMs:Int)
    companion object {
        fun decode(data:ByteArray):PaperBoundedGif {
            require(data.size in 14..10*1024*1024)
            var pos=0
            fun byte():Int {require(pos<data.size);return data[pos++].toInt() and 255}
            fun word()=byte() or (byte() shl 8)
            fun read(n:Int):ByteArray {require(n>=0&&n<=data.size-pos);return data.copyOfRange(pos,pos+n).also{pos+=n}}
            fun table(n:Int)=IntArray(n){(255 shl 24) or (byte() shl 16) or (byte() shl 8) or byte()}
            fun blocks():ByteArray {val out=java.io.ByteArrayOutputStream();while(true){val n=byte();if(n==0)break;out.write(read(n))};return out.toByteArray()}
            require(read(6).toString(Charsets.US_ASCII) in setOf("GIF87a","GIF89a"))
            val w=word();val h=word();require(w in 1..1024&&h in 1..1024)
            val packed=byte();val bgIndex=byte();byte()
            val palette=if(packed and 128!=0)table(2 shl (packed and 7)) else null
            if(palette!=null)require(bgIndex in palette.indices)
            val bg=palette?.get(bgIndex)?:0
            var delay=100;var disposal=0;var transparent:Int?=null;var loops:Int?=null
            val pixels=IntArray(w*h);val frames=mutableListOf<Frame>()
            while(true)when(byte()){
                0x3b->{require(pos==data.size&&frames.isNotEmpty());return PaperBoundedGif(w,h,loops,frames.toList())}
                0x21->when(byte()){
                    0xf9->{require(byte()==4);val f=byte();require(f and 0xe0==0);disposal=(f shr 2) and 7;require(disposal in 0..3);delay=(word()*10).coerceIn(20,10_000);val idx=byte();transparent=idx.takeIf{f and 1!=0};require(byte()==0)}
                    0xff->{require(byte()==11);val app=read(11).toString(Charsets.US_ASCII);val body=blocks();if(app in setOf("NETSCAPE2.0","ANIMEXTS1.0")){require(body.size==3&&body[0]==1.toByte()&&loops==null);loops=(body[1].toInt() and 255) or ((body[2].toInt() and 255) shl 8)}}
                    0xfe->blocks()
                    else->throw IllegalArgumentException("Unsupported GIF rendering extension")
                }
                0x2c->{
                    require(frames.size<120&&w.toLong()*h*(frames.size+1)<=8_388_608)
                    val x=word();val y=word();val fw=word();val fh=word();require(fw>0&&fh>0&&x+fw<=w&&y+fh<=h)
                    val flags=byte();require(flags and 0x18==0)
                    val colors=if(flags and 128!=0)table(2 shl (flags and 7))else requireNotNull(palette)
                    transparent?.let{require(it in colors.indices)}
                    if(frames.isEmpty())pixels.fill(if(transparent!=null)0 else bg)
                    val before=if(disposal==3)pixels.copyOf()else null
                    val minCode=byte();require(minCode in 2..8)
                    val idx=decodeIndices(blocks(),minCode,fw*fh)
                    val rows=if(flags and 64==0)(0 until fh).toList() else listOf(0 to 8,4 to 8,2 to 4,1 to 2).flatMap{(start,step)->(start until fh step step).toList()}
                    var i=0
                    for(row in rows)for(col in 0 until fw){val c=idx[i++].toInt() and 255;require(c in colors.indices);if(c!=transparent)pixels[(y+row)*w+x+col]=colors[c]}
                    frames.add(Frame(pixels.copyOf(),delay))
                    if(disposal==2){val clear=if(transparent!=null)0 else bg;for(row in y until y+fh)pixels.fill(clear,row*w+x,row*w+x+fw)}
                    if(before!=null)before.copyInto(pixels)
                    transparent=null;disposal=0;delay=100
                }
                else->throw IllegalArgumentException("Invalid GIF block")
            }
        }
        private fun decodeIndices(bytes:ByteArray,minimum:Int,expected:Int):ByteArray {
            val clear=1 shl minimum;val end=clear+1;var next=end+1;var width=minimum+1;var prev=-1;var bit=0
            val prefix=IntArray(4096);val suffix=ByteArray(4096);val stack=IntArray(4097)
            val out=ByteArray(expected);var at=0;var first=0;var started=false
            while(true){
                require(bit+width<=bytes.size*8)
                var code=0;for(i in 0 until width){code=code or (((bytes[(bit+i) ushr 3].toInt() ushr ((bit+i) and 7)) and 1) shl i)};bit+=width
                if(!started){require(code==clear);started=true}
                if(code==clear){width=minimum+1;next=end+1;prev=-1;continue}
                if(code==end){require(at==expected);return out}
                require(code<4096&&code<=next)
                var cur=code;var count=0
                if(cur==next){require(prev>=0);stack[count++]=first;cur=prev}
                while(cur>=clear){require(cur>end&&cur<next&&count<4096);stack[count++]=suffix[cur].toInt() and 255;cur=prefix[cur]}
                first=cur;stack[count++]=cur;require(count<=expected-at)
                while(count>0)out[at++]=stack[--count].toByte()
                if(prev>=0&&next<4096){prefix[next]=prev;suffix[next]=first.toByte();next++;if(next==(1 shl width)&&width<12)width++}
                prev=code
            }
        }
    }
}
