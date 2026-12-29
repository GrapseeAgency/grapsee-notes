package com.grapsee.notes
import kotlin.math.*
data class AdvancedSelectionSettings(val mode:String="rectangle",val combine:String="replace",val tolerance:Int=24,val feather:Double=0.0,val antiAlias:Boolean=false){
    fun isValid()=mode in setOf("rectangle","ellipse","freehand","polygon","magic","colour-range","subject","quick")&&combine in setOf("replace","add","subtract","intersect")&&tolerance in 0..64&&feather.isFinite()&&feather in 0.0..64.0
}
/** Straight white RGB with real alpha, bounded selection raster. */
object AdvancedSelection{
    private fun alpha(p:Int)=p ushr 24
    private fun pixel(a:Int)=if(a<=0)0 else (a.coerceAtMost(255) shl 24) or 0xffffff
    private fun bounds(w:Int,h:Int)=DrawingEditRaster.fits(w,h)
    private fun result(p:IntArray,w:Int,h:Int)=DrawingRasterSelection(w,h,p).takeIf{it.isValid()}
    private fun similar(a:Int,b:Int,t:Int):Boolean=(0..3).all{shift->abs((a ushr (8*shift) and 255)-(b ushr (8*shift) and 255))<=t}
    fun shape(width:Int,height:Int,mode:String,points:List<DrawingPoint>,antiAlias:Boolean=false):DrawingRasterSelection?{
        if(!bounds(width,height)||points.size<2||points.any{!it.isValid()})return null
        if(antiAlias)return smoothShape(width,height,mode,points)
        val out=IntArray(width*height);val a=points.first();val b=points.last();val left=min(a.x,b.x)*width;val right=max(a.x,b.x)*width;val top=min(a.y,b.y)*height;val bottom=max(a.y,b.y)*height
        if(mode=="rectangle"||mode=="ellipse"){
            if(right-left<.5||bottom-top<.5)return null;val cx=(left+right)/2;val cy=(top+bottom)/2;val rx=(right-left)/2;val ry=(bottom-top)/2
            for(y in max(0,floor(top).toInt()) until min(height,ceil(bottom).toInt()))for(x in max(0,floor(left).toInt()) until min(width,ceil(right).toInt())){val px=x+.5;val py=y+.5;if(px>=left&&px<=right&&py>=top&&py<=bottom&&(mode=="rectangle"||((px-cx)/rx).pow(2)+((py-cy)/ry).pow(2)<=1))out[y*width+x]=-1}
        }else if(mode in setOf("freehand","polygon")){
            if(points.size<3)return null;val count=min(points.size,512);val ps=(0 until count).map{points[it*points.lastIndex/(count-1)]}
            for(y in 0 until height){val py=(y+.5)/height;val spans=ArrayList<Double>();for(i in ps.indices){val p=ps[i];val q=ps[(i+1)%ps.size];if((p.y>py)!=(q.y>py))spans.add((p.x+(py-p.y)*(q.x-p.x)/(q.y-p.y))*width)};spans.sort();var i=0;while(i+1<spans.size){val start=ceil(spans[i]-.5).toInt().coerceIn(0,width);val end=ceil(spans[i+1]-.5).toInt().coerceIn(0,width);for(x in start until end)out[y*width+x]=-1;i+=2}}
        }else return null;return result(out,width,height)
    }
    /** Subpixel coverage, not a feather radius. Rectangle coverage is
     * analytic, ellipse evaluates only boundary cells, polygon integrates
     * exact horizontal span coverage at four sub-row samples. */
    private fun smoothShape(w:Int,h:Int,mode:String,points:List<DrawingPoint>):DrawingRasterSelection?{
        val out=IntArray(w*h)
        fun cover(value:Double)=pixel((value.coerceIn(0.0,1.0)*255).roundToInt())
        fun overlap(a:Double,b:Double,x:Int)=max(0.0,min(b,x+1.0)-max(a,x.toDouble()))
        if(mode=="rectangle"||mode=="ellipse"){
            val a=points.first();val b=points.last()
            val left=min(a.x,b.x)*w;val right=max(a.x,b.x)*w;val top=min(a.y,b.y)*h;val bottom=max(a.y,b.y)*h
            if(right-left<.5||bottom-top<.5)return null
            val cx=(left+right)/2;val cy=(top+bottom)/2;val rx=(right-left)/2;val ry=(bottom-top)/2
            fun ellipse(x:Double,y:Double)=((x-cx)/rx).pow(2)+((y-cy)/ry).pow(2)
            for(y in max(0,floor(top).toInt()) until min(h,ceil(bottom).toInt()))for(x in max(0,floor(left).toInt()) until min(w,ceil(right).toInt())){
                val c=if(mode=="rectangle")overlap(left,right,x)*overlap(top,bottom,y)else{
                    val nearX=cx.coerceIn(x.toDouble(),x+1.0);val nearY=cy.coerceIn(y.toDouble(),y+1.0)
                    val farX=if(abs(x-cx)>abs(x+1-cx))x.toDouble()else x+1.0
                    val farY=if(abs(y-cy)>abs(y+1-cy))y.toDouble()else y+1.0
                    if(ellipse(farX,farY)<=1)1.0 else if(ellipse(nearX,nearY)>=1)0.0 else{
                        var n=0;for(sy in 0..3)for(sx in 0..3)if(ellipse(x+(sx+.5)/4,y+(sy+.5)/4)<=1)n++
                        n/16.0
                    }
                }
                out[y*w+x]=cover(c)
            }
        }else if(mode=="freehand"||mode=="polygon"){
            if(points.size<3)return null
            val n=min(points.size,512);val ps=(0 until n).map{points[it*points.lastIndex/(n-1)]};val sums=DoubleArray(w)
            val top=max(0,floor(ps.minOf{it.y}*h).toInt());val bottom=min(h,ceil(ps.maxOf{it.y}*h).toInt())
            for(y in top until bottom){
                sums.fill(0.0)
                for(sy in 0..3){
                    val py=(y+(sy+.5)/4)/h
                    val spans=ArrayList<Double>()
                    for(index in ps.indices){val p=ps[index];val q=ps[(index+1)%ps.size];if((p.y>py)!=(q.y>py))spans.add((p.x+(py-p.y)*(q.x-p.x)/(q.y-p.y))*w)}
                    spans.sort();var k=0
                    while(k+1<spans.size){
                        val left=spans[k];val right=spans[k+1]
                        for(x in floor(left).toInt().coerceIn(0,w) until ceil(right).toInt().coerceIn(0,w))sums[x]+=overlap(left,right,x)*.25
                        k+=2
                    }
                }
                for(x in 0 until w)out[y*w+x]=cover(sums[x])
            }
        }else return null
        return result(out,w,h)
    }
    /** Reconstruct hard raster boundaries at one-pixel support only.
     * Existing partial alpha from actual subject segmentation is retained
     * verbatim; unlike feather, no wider radius or blur is applied. */
    private fun antialiasRaster(mask:DrawingRasterSelection?):DrawingRasterSelection?{
        if(mask==null||!mask.isBinary)return mask
        val w=mask.width;val h=mask.height;val p=mask.pixels;val out=p.copyOf()
        fun value(x:Int,y:Int)=alpha(p[y.coerceIn(0,h-1)*w+x.coerceIn(0,w-1)]).toDouble()
        for(y in 0 until h)for(x in 0 until w){
            val c=value(x,y)
            if((-1..1).all{dy->(-1..1).all{dx->value(x+dx,y+dy)==c}})continue
            var sum=0.0
            // Bilinear reconstruction of pixel-center indicator, integrated
            // on four fixed subpixel positions per axis. Bound samples to
            // the original raster, preserving fully selected paper edges.
            for(sy in 0..3)for(sx in 0..3){
                val px=x+(sx+.5)/4-.5;val py=y+(sy+.5)/4-.5
                val ix=floor(px).toInt();val iy=floor(py).toInt();val u=px-ix;val v=py-iy
                sum+=(value(ix,iy)*(1-u)+value(ix+1,iy)*u)*(1-v)+(value(ix,iy+1)*(1-u)+value(ix+1,iy+1)*u)*v
            }
            out[y*w+x]=pixel((sum/16).roundToInt())
        }
        return result(out,w,h)
    }

    /** Connected color, global range, multi-seed scribble, or alpha/edge-based foreground (not semantic AI). */
    fun pixels(source:IntArray,width:Int,height:Int,settings:AdvancedSelectionSettings,points:List<DrawingPoint>):DrawingRasterSelection?{
        if(!bounds(width,height)||source.size!=width*height||!settings.isValid()||points.isEmpty()||points.any{!it.isValid()})return null
        fun x(p:DrawingPoint)=(p.x*(width-1)).roundToInt().coerceIn(0,width-1)
        fun y(p:DrawingPoint)=(p.y*(height-1)).roundToInt().coerceIn(0,height-1)
        fun edge(m:DrawingRasterSelection?)=if(settings.antiAlias)antialiasRaster(m)else m
        if(settings.mode=="subject")return edge(try{foreground(source,width,height,points.last(),settings.tolerance)}catch(_:IllegalArgumentException){null})
        val out=IntArray(source.size)
        when(settings.mode){
            "magic"->return edge(DrawingPixelTools.selectRegion(source,width,height,x(points.last()),y(points.last()),settings.tolerance))
            "colour-range"->{val target=source[y(points.last())*width+x(points.last())];for(i in source.indices)if(similar(source[i],target,settings.tolerance))out[i]=-1}
            "quick"->{val n=min(12,points.size);val seeds=(0 until n).map{points[if(n==1)0 else it*points.lastIndex/(n-1)]}.map{y(it)*width+x(it)}.distinct();for(seed in seeds){if(out[seed]!=0)continue;val candidate=DrawingPixelTools.selectRegion(source,width,height,seed%width,seed/width,settings.tolerance)?:continue;for(i in out.indices)if(candidate.pixels[i]!=0)out[i]=-1}}
            else->return null
        };return edge(result(out,width,height))
    }
    /**
     * Interactive local foreground, not semantic recognition. For transparent artwork, select
     * the tapped 4-connected alpha island with its adjacent low-alpha fringe. For a photograph,
     * the first background-to-tap bottleneck over original pixel edges defines a strict basin.
     * Every perimeter pixel is a background seed, independent of corner colour. A bounded
     * tap-side flood below that barrier cannot leak onto any seeded background component.
     */
    fun foreground(source:IntArray,width:Int,height:Int,point:DrawingPoint,tolerance:Int):DrawingRasterSelection{
        require(bounds(width,height)&&source.size==width*height&&point.isValid()&&tolerance in 0..64){"Foreground selection requires a valid original-paper raster and tap within the pixel budget."}
        val w=width;val h=height;val n=source.size
        val px=(point.x*(w-1)).roundToInt().coerceIn(0,w-1);val py=(point.y*(h-1)).roundToInt().coerceIn(0,h-1);val seed=py*w+px
        require(alpha(source[seed])>=16){"Tap a visible interior pixel, not the transparent background."}
        if(source.any{alpha(it)<16}){
            when(val island=alphaIsland(source,w,h,seed)){
                is Island.Mask -> return DrawingRasterSelection(w,h,island.value)
                is Island.Plate -> {
                    val local=try{edgeBasin(source,island.w,island.h,(py-island.y)*island.w+px-island.x,tolerance,island.y*w+island.x,w)}
                    catch(e:IllegalArgumentException){if(island.varied)throw e else null}
                    val output=IntArray(source.size)
                    for(y in 0 until island.h){
                        val dst=(island.y+y)*w+island.x
                        if(local==null)output.fill(-1,dst,dst+island.w)
                        else local.copyInto(output,dst,y*island.w,(y+1)*island.w)
                    }
                    return DrawingRasterSelection(w,h,output)
                }
                null -> {}
            }
        }
        require(px>0&&py>0&&px<w-1&&py<h-1){"Tap inside the foreground, away from the paper boundary."}
        return DrawingRasterSelection(w,h,edgeBasin(source,w,h,seed,tolerance))
    }
    private sealed interface Island{
        data class Mask(val value:IntArray):Island
        data class Plate(val x:Int,val y:Int,val w:Int,val h:Int,val varied:Boolean):Island
    }
    private fun alphaIsland(source:IntArray,w:Int,h:Int,seed:Int):Island?{
        val n=source.size;val out=IntArray(n);val queue=IntArray(n);var head=0;var tail=1;var touchesBoundary=false;var loX=w;var loY=h;var hiX=0;var hiY=0;var opaque=true;var varied=false;var hasFringe=false
        queue[0]=seed;out[seed]=pixel(alpha(source[seed]))
        fun add(i:Int){if(out[i]==0&&alpha(source[i])>=16){out[i]=pixel(alpha(source[i]));queue[tail++]=i}}
        while(head<tail){
            val i=queue[head++];val x=i%w;val y=i/w
            loX=min(loX,x);loY=min(loY,y);hiX=max(hiX,x);hiY=max(hiY,y)
            if(alpha(source[i])!=255)opaque=false
            if(!varied&&delta(source[i],source[seed])>=8)varied=true
            if(x==0||x==w-1||y==0||y==h-1)touchesBoundary=true
            if(x>0)add(i-1);if(x+1<w)add(i+1);if(y>0)add(i-w);if(y+1<h)add(i+w)
        }
        // If only an insignificant alpha hole exists in an almost-full opaque canvas,
        // use edge inference instead of pretending the connected whole sheet is a subject.
        if(touchesBoundary&&tail.toLong()*100>n.toLong()*98)return null
        fun fringe(i:Int){if(out[i]==0){val a=alpha(source[i]);if(a in 1..15){out[i]=pixel(a);hasFringe=true}}}
        for(j in 0 until tail){val i=queue[j];val x=i%w;val y=i/w
            if(x>0)fringe(i-1);if(x+1<w)fringe(i+1);if(y>0)fringe(i-w);if(y+1<h)fringe(i+w)}
        val rw=hiX-loX+1;val rh=hiY-loY+1
        if(opaque&&!hasFringe&&rw>=8&&rh>=8&&tail==rw*rh)return Island.Plate(loX,loY,rw,rh,varied)
        return Island.Mask(out)
    }
    private fun delta(a:Int,b:Int):Int{
        val r=abs(((a ushr 16) and 255)-((b ushr 16) and 255))
        val g=abs(((a ushr 8) and 255)-((b ushr 8) and 255))
        val blue=abs((a and 255)-(b and 255))
        return max(max(r,g),max(blue,abs(alpha(a)-alpha(b))))
    }
    // Robust local colour feature: weight the original pixel four times and each adjacent
    // neighbour once. Edge cost mixes this spatial feature with raw colour so thin boundaries
    // survive noise suppression; there is no resize, interpolation of the output, or AI model.
    private fun smooth(source:IntArray,w:Int,h:Int,offset:Int,stride:Int):IntArray{
        val out=IntArray(w*h)
        for(i in out.indices){
            val x=i%w;val y=i/w;val p=offset+y*stride+x;val a=source[p]
            val l=source[if(x>0)p-1 else p];val r=source[if(x+1<w)p+1 else p]
            val u=source[if(y>0)p-stride else p];val d=source[if(y+1<h)p+stride else p]
            if(a==l&&a==r&&a==u&&a==d){out[i]=a;continue}
            fun channel(s:Int)=(((a ushr s and 255)*4+(l ushr s and 255)+(r ushr s and 255)+(u ushr s and 255)+(d ushr s and 255)+4)/8) shl s
            out[i]=channel(24) or channel(16) or channel(8) or channel(0)
        };return out
    }
    private fun edgeBasin(source:IntArray,w:Int,h:Int,seed:Int,tolerance:Int,offset:Int=0,stride:Int=w):IntArray{
        require(seed%w>0&&seed%w<w-1&&seed/w>0&&seed/w<h-1){"Tap inside the foreground, away from the image boundary."}
        val n=w*h;val filtered=smooth(source,w,h,offset,stride)
        fun raw(i:Int)=source[if(stride==w)offset+i else offset+(i/w)*stride+i%w]
        fun edge(i:Int,j:Int)=if(filtered[i]==filtered[j]&&raw(i)==raw(j))0 else (3*delta(filtered[i],filtered[j])+delta(raw(i),raw(j))+2)/4
        // Intrusive 256-bucket minimax priority queue. A pixel has exactly one queue slot
        // (removed on decrease-key), 16-bit distance, and two 32-bit links. O(area) memory.
        val cost=ShortArray(n){256};val next=IntArray(n);val prev=IntArray(n);val heads=IntArray(256){-1}
        fun push(i:Int,v:Int){
            val old=cost[i].toInt();if(old<0||old<=v)return
            if(old<256){val a=prev[i];val b=next[i];if(a<0)heads[old]=b else next[a]=b;if(b>=0)prev[b]=a}
            val first=heads[v];prev[i]=-1;next[i]=first;if(first>=0)prev[first]=i;heads[v]=i;cost[i]=v.toShort()
        }
        for(x in 0 until w){push(x,0);push((h-1)*w+x,0)}
        for(y in 0 until h){push(y*w,0);push(y*w+w-1,0)}
        var barrier=-1
        search@ for(level in 0..255){
            while(heads[level]>=0){
                val i=heads[level];val following=next[i];heads[level]=following;if(following>=0)prev[following]=-1;cost[i]=(-1).toShort()
                if(i==seed){barrier=level;break@search}
                val x=i%w;val y=i/w
                if(x>0&&cost[i-1]>=0)push(i-1,max(level,edge(i,i-1)))
                if(x+1<w&&cost[i+1]>=0)push(i+1,max(level,edge(i,i+1)))
                if(y>0&&cost[i-w]>=0)push(i-w,max(level,edge(i,i-w)))
                if(y+1<h&&cost[i+w]>=0)push(i+w,max(level,edge(i,i+w)))
            }
        }
        require(barrier>=3){"No reliable edge separates this tap from the background. Use Quick Select or a manual outline."}
        val limit=barrier-1;val drift=max(8+2*tolerance,min(56,2*barrier+8));val tone=filtered[seed];val originalTone=raw(seed)
        val out=IntArray(n);var head=0;var tail=1;next[0]=seed;out[seed]=pixel(alpha(raw(seed)))
        // Reuse the forward-link storage as an ordinary queue. Mark visited candidates in
        // the actual mask, so no additional full-size queue or floating-point distance map.
        fun add(i:Int,j:Int){if(out[j]==0&&alpha(raw(j))>=16&&edge(i,j)<=limit&&(delta(tone,filtered[j])<=drift||delta(originalTone,raw(j))<=drift)){out[j]=pixel(alpha(raw(j)));next[tail++]=j}}
        while(head<tail){
            val i=next[head++];val x=i%w;val y=i/w
            require(x>0&&x<w-1&&y>0&&y<h-1){"The foreground is connected to the paper boundary. Refine it manually."}
            add(i,i-1);add(i,i+1);add(i,i-w);add(i,i+w)
        }
        require(tail>=max(4,min(24,n/262144))){"Only an isolated colour speck could be identified. Tap a clearer foreground or use Quick Select."}
        return out
    }
    fun combine(prior:DrawingRasterSelection?,next:DrawingRasterSelection,mode:String):DrawingRasterSelection?{
        if(!next.isValid()||mode !in setOf("replace","add","subtract","intersect")||prior?.isValid()==false)return null;if(mode=="replace"||prior==null&&mode=="add")return next;if(prior==null)return null
        val w=next.width;val h=next.height;val out=IntArray(w*h){i->val x=i%w;val y=i/w;val a=alpha(prior.pixels[min(prior.height-1,(2*y+1)*prior.height/(2*h))*prior.width+min(prior.width-1,(2*x+1)*prior.width/(2*w))]);val b=alpha(next.pixels[i]);pixel(when(mode){"add"->max(a,b);"subtract"->(a*(255-b)+127)/255;else->(a*b+127)/255})};return result(out,w,h)
    }
    fun prepare(prior:DrawingRasterSelection?,candidate:DrawingRasterSelection,settings:AdvancedSelectionSettings):DrawingRasterSelection?{
        require(candidate.isValid()&&settings.isValid());require(prior!=null||settings.combine !in setOf("subtract","intersect")){"Make an initial selection first."}
        val soft=feather(candidate,settings.feather.roundToInt())?:error("The selection is too small to feather.")
        return combine(prior,soft,settings.combine)
    }
    fun invert(value:DrawingRasterSelection):DrawingRasterSelection?=if(!value.isValid())null else result(IntArray(value.pixels.size){pixel(255-alpha(value.pixels[it]))},value.width,value.height)
    fun feather(value:DrawingRasterSelection,radius:Int):DrawingRasterSelection?{
        if(!value.isValid()||radius !in 0..64)return null;if(radius==0)return value;val w=value.width;val h=value.height;val d=2*radius+1;val temp=IntArray(w*h);val out=IntArray(w*h)
        for(y in 0 until h){val row=y*w;var sum=0;for(x in 0..min(radius,w-1))sum+=alpha(value.pixels[row+x]);for(x in 0 until w){temp[row+x]=(sum+d/2)/d;if(x-radius>=0)sum-=alpha(value.pixels[row+x-radius]);if(x+radius+1<w)sum+=alpha(value.pixels[row+x+radius+1])}}
        for(x in 0 until w){var sum=0;for(y in 0..min(radius,h-1))sum+=temp[y*w+x];for(y in 0 until h){out[y*w+x]=pixel((sum+d/2)/d);if(y-radius>=0)sum-=temp[(y-radius)*w+x];if(y+radius+1<h)sum+=temp[(y+radius+1)*w+x]}};return result(out,w,h)
    }
    fun expand(value:DrawingRasterSelection,radius:Int):DrawingRasterSelection?{
        if(!value.isValid()||radius !in -64..64)return null;if(radius==0)return value;val w=value.width;val h=value.height;val r=abs(radius);val grow=radius>0;val temp=IntArray(w*h);val out=IntArray(w*h)
        fun line(n:Int,input:(Int)->Int,write:(Int,Int)->Unit){val deque=IntArray(n+2*r+1);var head=0;var tail=0;fun at(i:Int)=if(i<0||i>=n)0 else input(i)
            for(i in -r until n+r){val a=at(i);while(head<tail&&(if(grow)at(deque[tail-1])<=a else at(deque[tail-1])>=a))tail--;deque[tail++]=i;while(head<tail&&deque[head]<i-2*r)head++;if(i>=r)write(i-r,at(deque[head]))}}
        for(y in 0 until h)line(w,{x->alpha(value.pixels[y*w+x])},{x,a->temp[y*w+x]=a});for(x in 0 until w)line(h,{y->temp[y*w+x]},{y,a->out[y*w+x]=pixel(a)});return result(out,w,h)
    }
}
