package com.grapsee.notes

import kotlin.math.*

/** Straight ARGB pixels. The crop contains only the connected region (transparent
 * elsewhere) and can be persisted as a lossless editable raster fill object. */
data class DrawingPixelRegion(val left:Int,val top:Int,val width:Int,val height:Int,val pixels:IntArray)
data class DrawingRasterSelection(val width:Int,val height:Int,val pixels:IntArray) {
    val isBinary get()=pixels.all{it==0||it==-1}
    fun isValid()=DrawingEditRaster.fits(width,height)&&pixels.size==width*height&&pixels.any{it ushr 24 !=0}&&pixels.all{it==0||(it ushr 24!=0&&(it and 0xffffff)==0xffffff)}
}
data class DrawingPixelLift(val left:Int,val top:Int,val width:Int,val height:Int,val image:IntArray,val cut:IntArray)
/** Live editing budget is identical on both platforms; no preview downsampling on commit. */
object DrawingEditRaster {
    const val maximumPixels=4_194_304
    const val maximumSide=4096
    fun fits(w:Int,h:Int)=w in 1..maximumSide && h in 1..maximumSide && w.toLong()*h<=maximumPixels
    fun dimensions(pngBase64:String):Pair<Int,Int>?{
        if(!pngBase64.startsWith("iVBORw0KGgo")||!DrawingObject.validImage(pngBase64))return null
        val data=java.util.Base64.getDecoder().decode(pngBase64.take(32))
        fun read(i:Int)=(0..3).fold(0){v,k->(v shl 8) or (data[i+k].toInt() and 255)}
        return read(16) to read(20)
    }
    /** Existing persisted lower-resolution masks keep normalized pixel-center mapping. New selections are exact. */
    fun composeMask(selection:DrawingRasterSelection,mode:String,prior:IntArray?=null,priorWidth:Int=selection.width,priorHeight:Int=selection.height,polygon:List<DrawingPoint> = emptyList(),invert:Boolean=false):IntArray?{
        if(!selection.isValid()||mode !in setOf("replace","add","subtract","intersect")||
            (prior!=null&&(!fits(priorWidth,priorHeight)||prior.size!=priorWidth*priorHeight)))return null
        val w=selection.width;val h=selection.height
        val clip=if(polygon.isEmpty())null else AdvancedSelection.shape(w,h,"polygon",polygon)?.pixels?:IntArray(w*h)
        val hasPrior=prior!=null||clip!=null
        return IntArray(w*h){i->
            val x=i%w;val y=i/w
            val a=prior?.get(((2*y+1)*priorHeight/(2*h))*priorWidth+(2*x+1)*priorWidth/(2*w))?.ushr(24)?:255
            val old=if(hasPrior)(a*(clip?.get(i)?.ushr(24)?:255)+127)/255 else if(mode=="subtract")255 else 0
            val b=(selection.pixels[i] ushr 24).let{if(invert)255-it else it}
            val v=when(mode){"replace"->b;"add"->max(old,b);"subtract"->(old*(255-b)+127)/255;else->if(!hasPrior)b else (old*b+127)/255}
            if(v==0)0 else (v shl 24) or 0xffffff
        }
    }
}
object DrawingPixelTools {
    private fun channel(p:Int,shift:Int)=(p ushr shift) and 255
    private fun same(a:Int,b:Int,tolerance:Int)=
        abs(channel(a,24)-channel(b,24))<=tolerance&&abs(channel(a,16)-channel(b,16))<=tolerance&&
        abs(channel(a,8)-channel(b,8))<=tolerance&&abs(channel(a,0)-channel(b,0))<=tolerance

    /** Four-connected bucket region, bounded to 4,194,304 full-resolution paper pixels. No diagonal
     * leakage through closed ink, no guess based on a stroke's bounding box. */
    fun floodRegion(pixels:IntArray,width:Int,height:Int,seedX:Int,seedY:Int,color:Int,tolerance:Int=18):DrawingPixelRegion?{
        if(!DrawingEditRaster.fits(width,height) || pixels.size!=width*height ||
            seedX !in 0 until width || seedY !in 0 until height || tolerance !in 0..64)return null
        val target=pixels[seedY*width+seedX]
        val seen=ByteArray(pixels.size)
        val queue=IntArray(pixels.size)
        var head=0;var tail=0
        var left=seedX;var right=seedX;var top=seedY;var bottom=seedY
        fun enqueue(i:Int){
            if(seen[i]!=0.toByte())return
            seen[i]=1
            if(same(pixels[i],target,tolerance)){queue[tail++]=i;seen[i]=2}
        }
        enqueue(seedY*width+seedX)
        while(head<tail){
            val i=queue[head++];val x=i%width;val y=i/width
            left=min(left,x);right=max(right,x);top=min(top,y);bottom=max(bottom,y)
            if(x>0)enqueue(i-1);if(x+1<width)enqueue(i+1)
            if(y>0)enqueue(i-width);if(y+1<height)enqueue(i+width)
        }
        if(tail==0)return null
        val w=right-left+1;val h=bottom-top+1
        val out=IntArray(w*h)
        // Object opacity is stored separately by the engine; the PNG carries
        // opaque selected colour and transparent holes without double alpha.
        val fill=color or (255 shl 24)
        for(i in 0 until tail){val p=queue[i];out[(p/width-top)*w+p%width-left]=fill}
        return DrawingPixelRegion(left,top,w,h,out)
    }

    fun selectRegion(pixels:IntArray,width:Int,height:Int,seedX:Int,seedY:Int,tolerance:Int=18):DrawingRasterSelection?{
        val crop=floodRegion(pixels,width,height,seedX,seedY,-1,tolerance)?:return null
        val result=IntArray(width*height)
        for(y in 0 until crop.height)System.arraycopy(crop.pixels,y*crop.width,result,(crop.top+y)*width+crop.left,crop.width)
        return DrawingRasterSelection(width,height,result)
    }
    /** Copy only real active-layer ink inside the connected selection.
     * Source pixels remain unchanged. Native destination-out mask and
     * independently editable PNG share the exact bounding crop. */
    fun liftRegion(source:IntArray,width:Int,height:Int,selection:DrawingRasterSelection,visible:IntArray?=null):DrawingPixelLift?{
        if(!DrawingEditRaster.fits(width,height)||source.size!=width*height||!selection.isValid()||
            (visible!=null&&visible.size!=source.size))return null
        fun coverage(x:Int,y:Int):Int {
            val sx=((2*x+1)*selection.width/(2*width)).coerceAtMost(selection.width-1)
            val sy=((2*y+1)*selection.height/(2*height)).coerceAtMost(selection.height-1)
            val i=y*width+x
            return if((source[i] ushr 24)!=0&&(visible==null||visible[i] ushr 24!=0))selection.pixels[sy*selection.width+sx] ushr 24 else 0
        }
        var left=width;var right=-1;var top=height;var bottom=-1
        for(y in 0 until height)for(x in 0 until width)if(coverage(x,y)>0){left=min(left,x);right=max(right,x);top=min(top,y);bottom=max(bottom,y)}
        if(right<left||bottom<top)return null
        val w=right-left+1;val h=bottom-top+1;val image=IntArray(w*h);val cut=IntArray(w*h)
        for(y in 0 until h)for(x in 0 until w)if(coverage(x+left,y+top)>0){
            val i=y*w+x;val pixel=source[(y+top)*width+x+left];val coverage=coverage(x+left,y+top);val a=((pixel ushr 24)*coverage+127)/255
            image[i]=if(a==0)0 else (a shl 24) or (pixel and 0xffffff);cut[i]=(coverage shl 24) or 0xffffff
        }
        return DrawingPixelLift(left,top,w,h,image,cut)
    }
    /** Two-pass bounded rectangular dilation/erosion. O(pixels), not radius².
     * Shrinking treats all off-paper pixels as unselected. */
    fun refineSelection(selection:DrawingRasterSelection,radius:Int):DrawingRasterSelection?{
        if(!selection.isValid()||radius !in -24..24)return null
        if(radius==0)return selection
        val w=selection.width;val h=selection.height;val r=abs(radius);val grow=radius>0
        val temp=ByteArray(w*h);val out=IntArray(w*h)
        fun present(v:Int)=if(v!=0)1 else 0
        val diameter=2*r+1
        for(y in 0 until h){
            val row=y*w;var sum=0
            for(x in 0..min(r,w-1))sum+=present(selection.pixels[row+x])
            for(x in 0 until w){
                temp[row+x]=if(if(grow)sum>0 else sum==diameter)1 else 0
                if(x-r>=0)sum-=present(selection.pixels[row+x-r])
                if(x+r+1<w)sum+=present(selection.pixels[row+x+r+1])
            }
        }
        for(x in 0 until w){
            var sum=0;for(y in 0..min(r,h-1))sum+=temp[y*w+x].toInt()
            for(y in 0 until h){
                if(if(grow)sum>0 else sum==diameter)out[y*w+x]=-1
                if(y-r>=0)sum-=temp[(y-r)*w+x].toInt()
                if(y+r+1<h)sum+=temp[(y+r+1)*w+x].toInt()
            }
        }
        return DrawingRasterSelection(w,h,out).takeIf{it.pixels.any{v->v!=0}}
    }
    /** Deterministic local tone enhancement. Percentile-based levels use
     * actual layer luminance, excluding fully transparent pixels. No ML/network. */
    fun applyTone(pixels:IntArray,effect:String,amount:Double=1.0):Boolean{
        if(pixels.isEmpty()||!amount.isFinite()||amount<=0||amount>1||effect !in setOf("grayscale","sepia","brightness","contrast","autoTone"))return false
        fun luma(p:Int)=(54*channel(p,16)+183*channel(p,8)+19*channel(p,0)+128)/256
        var low=0;var high=255
        if(effect=="autoTone"){
            val hist=IntArray(256);var n=0
            for(p in pixels)if(channel(p,24)>0){hist[luma(p)]++;n++}
            if(n==0)return false
            val trim=n/100;var sum=0
            for(i in 0..255){sum+=hist[i];if(sum>trim){low=i;break}}
            sum=0;for(i in 255 downTo 0){sum+=hist[i];if(sum>trim){high=i;break}}
            if(high-low<12)return false
        }
        var changed=false
        for(i in pixels.indices){
            val p=pixels[i];val a=channel(p,24);if(a==0)continue
            val r=channel(p,16);val g=channel(p,8);val b=channel(p,0)
            val next=when(effect){
                "grayscale"->{val y=luma(p);argb(a,y,y,y)}
                "sepia"->argb(a,(393*r+769*g+189*b+500)/1000,(349*r+686*g+168*b+500)/1000,(272*r+534*g+131*b+500)/1000)
                "brightness"->argb(a,r+25,g+25,b+25)
                "contrast"->argb(a,(r-128)*5/4+128,(g-128)*5/4+128,(b-128)*5/4+128)
                else->{val d=((luma(p)-low)*255/(high-low)).coerceIn(0,255)-luma(p);argb(a,r+d,g+d,b+d)}
            }
            val adjusted=if(amount==1.0)next else mix(p,next,amount)
            if(adjusted!=p){pixels[i]=adjusted;changed=true}
        }
        return changed
    }

    private fun argb(a:Int,r:Int,g:Int,b:Int)=
        (a.coerceIn(0,255) shl 24) or (r.coerceIn(0,255) shl 16) or (g.coerceIn(0,255) shl 8) or b.coerceIn(0,255)
    /** Premultiplied mixing converted back to straight ARGB to avoid dark
     * fringes when smearing existing ink into transparent layer pixels. */
    private fun mix(dst:Int,src:Int,t:Double):Int{
        if(t<=0)return dst
        val da=channel(dst,24)*(1-t);val sa=channel(src,24)*t;val a=da+sa
        if(a<.5)return 0
        return argb(a.roundToInt(),((channel(dst,16)*da+channel(src,16)*sa)/a).roundToInt(),
            ((channel(dst,8)*da+channel(src,8)*sa)/a).roundToInt(),((channel(dst,0)*da+channel(src,0)*sa)/a).roundToInt())
    }
    /** Replay a genuine active-layer smudge/blur. No brush-colour paint is
     * introduced. Source is frozen at the start of the gesture; cropped
     * snapshots and the bounded dab budget prevent pathological allocations. */
    fun applyBlend(pixels:IntArray,width:Int,height:Int,sourceWidth:Int,objectValue:DrawingObject):Boolean{
        val o=objectValue
        if(width !in 1..4096 || height !in 1..4096 || sourceWidth !in 64..4096 ||
            pixels.size!=width*height || o.kind!="blend" || o.shape !in setOf("pixel-smudge","pixel-blur","pixel-mix") ||
            o.points.isEmpty() || !o.isValid() || o.opacity<=0)return false
        val scale=width.toDouble()/sourceWidth
        fun radius(p:DrawingPoint)=(o.size*scale*.5*(.28+.72*p.pressure)*(1+p.tilt*.35)).coerceAtLeast(1.0)
        val maxRadius=o.points.maxOf(::radius)
        val pad=ceil(maxRadius*2+4).toInt()
        val x0=(floor(o.points.minOf{it.x}*(width-1)).toInt()-pad).coerceAtLeast(0)
        val y0=(floor(o.points.minOf{it.y}*(height-1)).toInt()-pad).coerceAtLeast(0)
        val x1=(ceil(o.points.maxOf{it.x}*(width-1)).toInt()+pad).coerceAtMost(width-1)
        val y1=(ceil(o.points.maxOf{it.y}*(height-1)).toInt()+pad).coerceAtMost(height-1)
        val cw=x1-x0+1;val ch=y1-y0+1
        if(cw<=0||ch<=0)return false
        val before=IntArray(cw*ch)
        for(y in 0 until ch)System.arraycopy(pixels,(y+y0)*width+x0,before,y*cw,cw)
        fun sample(x:Int,y:Int):Int=before[(y.coerceIn(y0,y1)-y0)*cw+x.coerceIn(x0,x1)-x0]
        fun blur(x:Int,y:Int,d:Int):Int{
            val a=sample(x,y);val b=sample(x-d,y);val c=sample(x+d,y);val e=sample(x,y-d);val f=sample(x,y+d)
            val aa=channel(a,24);val ba=channel(b,24);val ca=channel(c,24);val ea=channel(e,24);val fa=channel(f,24)
            val total=aa+ba+ca+ea+fa;if(total==0)return 0
            fun rgb(s:Int)=(channel(a,s)*aa+channel(b,s)*ba+channel(c,s)*ca+channel(e,s)*ea+channel(f,s)*fa+total/2)/total
            return argb((total+2)/5,rgb(16),rgb(8),rgb(0))
        }
        fun px(p:DrawingPoint)=p.x*(width-1)
        fun py(p:DrawingPoint)=p.y*(height-1)
        val total=o.points.zipWithNext().sumOf{(a,b)->hypot(px(b)-px(a),py(b)-py(a))}
        val maximumDabs=(18_000_000/max(4.0,PI*maxRadius*maxRadius)).toInt().coerceIn(2,4096)
        val step=max(max(1.0,maxRadius*.38),total/maximumDabs)
        var changed=false
        var previous:DrawingPoint?=null
        fun dab(p:DrawingPoint) {
            val cx=px(p);val cy=py(p);val r=radius(p)
            val old=previous;previous=p
            val vx=if(old==null)0.0 else cx-px(old);val vy=if(old==null)0.0 else cy-py(old)
            val length=hypot(vx,vy)
            if(o.shape=="pixel-smudge"&&length<.0001)return
            val sx=if(length>0)vx/length*r*.56 else 0.0;val sy=if(length>0)vy/length*r*.56 else 0.0
            val distance=max(1,(r*(if(o.toolId=="blend.blur").48 else .22)).roundToInt())
            val lx=floor(cx-r).toInt().coerceIn(0,width-1);val rx=ceil(cx+r).toInt().coerceIn(0,width-1)
            val ly=floor(cy-r).toInt().coerceIn(0,height-1);val ry=ceil(cy+r).toInt().coerceIn(0,height-1)
            val radius2=r*r
            for(y in ly..ry)for(x in lx..rx){
                val d2=((x-cx)*(x-cx)+(y-cy)*(y-cy))/radius2
                if(d2>=1)continue
                val t=(1-d2)*(1-d2)*o.opacity*.82
                val source=when(o.shape){
                    "pixel-blur"->blur(x,y,distance)
                    "pixel-mix"->mix(blur(x,y,distance),sample((x-sx).roundToInt(),(y-sy).roundToInt()),.65)
                    else->sample((x-sx).roundToInt(),(y-sy).roundToInt())
                }
                val i=y*width+x;val adjusted=mix(pixels[i],source,t)
                if(adjusted!=pixels[i]){pixels[i]=adjusted;changed=true}
            }
        }
        dab(o.points.first())
        var remaining=step
        for(i in 1 until o.points.size){
            val a=o.points[i-1];val b=o.points[i]
            val len=hypot(px(b)-px(a),py(b)-py(a))
            if(len<=1e-8)continue
            while(remaining<=len){
                val t=remaining/len
                dab(DrawingPoint(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t,a.pressure+(b.pressure-a.pressure)*t,a.tilt+(b.tilt-a.tilt)*t))
                remaining+=step
            }
            remaining-=len
        }
        if(o.points.size>1&&previous!=o.points.last())dab(o.points.last())
        return changed
    }
}

data class DrawingBrushProfile(val style:String,val width:Double,val minPressure:Double,val pressureExponent:Double,
    val tiltWidth:Double,val alpha:Double,val grainCount:Int=0,val grainSize:Double=0.0)
object DrawingBrushProfiles {
    private val profiles=mapOf(
        "pencil.graphite" to DrawingBrushProfile("grain",1.03,.20,.85,.48,.86,27,.08),
        "pencil.mechanical" to DrawingBrushProfile("solid",.56,.70,.65,.04,1.0),
        "pencil.sketch" to DrawingBrushProfile("grain",.85,.15,.80,.40,.67,13,.12),
        "pencil.charcoal" to DrawingBrushProfile("grain",1.75,.36,.80,.90,.68,36,.17),
        "ink.fine" to DrawingBrushProfile("solid",.60,.85,.55,.03,1.0),
        "ink.dip" to DrawingBrushProfile("solid",.90,.14,1.45,.15,1.0),
        "ink.calligraphy" to DrawingBrushProfile("nib",1.06,.36,.90,.16,1.0),
        "ink.brush" to DrawingBrushProfile("taper",1.25,.10,1.25,.28,.98),
        "paint.watercolour" to DrawingBrushProfile("wash",1.46,.42,.80,.45,.17),
        "paint.oil" to DrawingBrushProfile("bristle",1.35,.48,.8,.34,.88,11,.12),
        "paint.gouache" to DrawingBrushProfile("matte",1.16,.40,.8,.22,.78),
        "paint.acrylic" to DrawingBrushProfile("acrylic",1.0,.56,.82,.10,.98),
        "texture.grain" to DrawingBrushProfile("grain",1.23,.28,.75,.4,.73,33,.065),
        "texture.canvas" to DrawingBrushProfile("hatch",1.22,.30,.85,.4,.78,19,.095),
        "texture.chalk" to DrawingBrushProfile("grain",1.48,.30,.85,.60,.65,25,.18),
        "texture.paper" to DrawingBrushProfile("grain",1.15,.26,.85,.35,.66,9,.20),
        "texture.fabric" to DrawingBrushProfile("thread",1.33,.35,.8,.65,.73,14,.09)
    )
    fun profile(id:String):DrawingBrushProfile=profiles[id] ?:DrawingBrushProfile("solid",1.0,.24,1.0,.60,1.0)
}
