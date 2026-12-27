package com.grapsee.notes

/** Actual offline learned illustration denoiser. A supervised 8→12→1 ReLU
 * residual MLP trained on original synthetic drawing tiles; Q12 integer
 * inference. No external model runtime, network, user-data training, image
 * generation, inference about objects, or resolution changes. */
internal object DrawingLearnedDenoise {
    private const val Q=4096L
    private val w1=intArrayOf(246,466,-398,174,303,-292,-162,-394,-9,-170,-276,-221,-2428,-2224,-667,-1740,1791,-1793,-2562,3549,1972,-2066,2171,2081,-1951,2856,-1008,1144,996,-674,1568,1146,-950,1291,1951,-480,-1880,-459,2040,-831,-2080,522,2051,-2409,-1350,-1042,1202,1160,1733,-1561,221,-206,597,325,1740,523,-1853,579,-858,-808,115,-895,-1160,-2452,-28,538,1288,-279,752,1245,168,-2549,15,381,452,528,73,-505,-1100,-269,-540,353,29,657,-1591,-27,1502,-968,900,1789,-1910,-1718,-1390,-225,-1836,-1235)
    private val b1=intArrayOf(-250,-691,-326,885,403,120,912,-72,732,371,-177,941)
    private val w2=intArrayOf(-2172,2834,-558,-1411,1457,-455,1119,-682,-1415,-341,2285,1265)
    private const val b2=-87
    private fun div(n:Long,d:Long):Long=if(n>=0)(n+d/2)/d else -((-n+d/2)/d)
    /** Changes actual straight ARGB layer pixels. Alpha is never changed and
     * sharply different-alpha neighborhoods are ignored for edge safety.
     * At most one 4-MiB luma buffer plus 9-element scratch, no per-pixel allocation. */
    fun apply(pixels:IntArray,width:Int,height:Int,amount:Double):Boolean {
        if(width !in 1..2048||height !in 1..2048||pixels.size!=width*height||!amount.isFinite()||amount<=0||amount>1)return false
        val strength=(amount*1024+.5).toLong();if(strength==0L)return false
        val luma=ByteArray(pixels.size){i->val p=pixels[i];((77*((p ushr 16) and 255)+150*((p ushr 8) and 255)+29*(p and 255)+128) ushr 8).toByte()}
        val sort=IntArray(9)
        fun at(i:Int)=luma[i].toInt() and 255
        fun alpha(i:Int)=pixels[i] ushr 24
        var changed=false
        for(y in 0 until height){
            val above=maxOf(0,y-1)*width;val row=y*width;val below=minOf(height-1,y+1)*width
            for(x in 0 until width){
                val lx=maxOf(0,x-1);val rx=minOf(width-1,x+1);val i=row+x;val original=pixels[i];val op=original ushr 24
                if(op==0)continue
                if(kotlin.math.abs(alpha(row+lx)-op)>32||kotlin.math.abs(alpha(row+rx)-op)>32||
                    kotlin.math.abs(alpha(above+x)-op)>32||kotlin.math.abs(alpha(below+x)-op)>32||
                    kotlin.math.abs(alpha(above+lx)-op)>32||kotlin.math.abs(alpha(above+rx)-op)>32||
                    kotlin.math.abs(alpha(below+lx)-op)>32||kotlin.math.abs(alpha(below+rx)-op)>32)continue
                val c=at(i);val l=at(row+lx);val r=at(row+rx);val u=at(above+x);val d=at(below+x)
                val a=at(above+lx);val b=at(above+rx);val e=at(below+lx);val f=at(below+rx)
                sort[0]=a;sort[1]=u;sort[2]=b;sort[3]=l;sort[4]=c;sort[5]=r;sort[6]=e;sort[7]=d;sort[8]=f
                for(k in 1..8){val v=sort[k];var j=k;while(j>0&&sort[j-1]>v){sort[j]=sort[j-1];j--};sort[j]=v}
                val x0=c-128;val x1=(l+r+1)/2-c;val x2=(u+d+1)/2-c;val x3=(a+b+e+f+2)/4-c
                val x4=sort[4]-c;val x5=kotlin.math.abs(l-r);val x6=kotlin.math.abs(u-d);val x7=sort[8]-sort[0]
                var out=b2*Q
                for(k in 0 until 12){
                    val sum=b1[k]*255L+x0*w1[k]+x1*w1[12+k]+x2*w1[24+k]+x3*w1[36+k]+x4*w1[48+k]+x5*w1[60+k]+x6*w1[72+k]+x7*w1[84+k]
                    val h=maxOf(0L,div(sum,255));out+=h*w2[k]
                }
                val delta=div(div(out*255,Q*Q).coerceIn(-64,64)*strength,1024).toInt()
                if(delta==0)continue
                val red=(((original ushr 16) and 255)+delta).coerceIn(0,255)
                val green=(((original ushr 8) and 255)+delta).coerceIn(0,255)
                val blue=((original and 255)+delta).coerceIn(0,255)
                val updated=(op shl 24) or (red shl 16) or (green shl 8) or blue
                if(updated!=original){pixels[i]=updated;changed=true}
            }
        }
        return changed
    }
}
