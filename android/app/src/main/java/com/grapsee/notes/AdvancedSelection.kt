package com.grapsee.notes
import kotlin.math.*
data class AdvancedSelectionSettings(val mode:String="rectangle",val combine:String="replace",val tolerance:Int=24,val feather:Double=0.0){
    fun isValid()=mode in setOf("rectangle","ellipse","freehand","polygon","magic","colour-range","subject","quick")&&combine in setOf("replace","add","subtract","intersect")&&tolerance in 0..64&&feather.isFinite()&&feather in 0.0..64.0
}
/** Straight white RGB with real alpha, bounded selection raster. */
object AdvancedSelection{
    private fun alpha(p:Int)=p ushr 24
    private fun pixel(a:Int)=if(a<=0)0 else (a.coerceAtMost(255) shl 24) or 0xffffff
    private fun bounds(w:Int,h:Int)=DrawingEditRaster.fits(w,h)
    private fun result(p:IntArray,w:Int,h:Int)=DrawingRasterSelection(w,h,p).takeIf{it.isValid()}
    private fun similar(a:Int,b:Int,t:Int):Boolean=(0..3).all{shift->abs((a ushr (8*shift) and 255)-(b ushr (8*shift) and 255))<=t}
    fun shape(width:Int,height:Int,mode:String,points:List<DrawingPoint>):DrawingRasterSelection?{
        if(!bounds(width,height)||points.size<2||points.any{!it.isValid()})return null
        val out=IntArray(width*height);val a=points.first();val b=points.last();val left=min(a.x,b.x)*width;val right=max(a.x,b.x)*width;val top=min(a.y,b.y)*height;val bottom=max(a.y,b.y)*height
        if(mode=="rectangle"||mode=="ellipse"){
            if(right-left<.5||bottom-top<.5)return null;val cx=(left+right)/2;val cy=(top+bottom)/2;val rx=(right-left)/2;val ry=(bottom-top)/2
            for(y in max(0,floor(top).toInt()) until min(height,ceil(bottom).toInt()))for(x in max(0,floor(left).toInt()) until min(width,ceil(right).toInt())){val px=x+.5;val py=y+.5;if(px>=left&&px<=right&&py>=top&&py<=bottom&&(mode=="rectangle"||((px-cx)/rx).pow(2)+((py-cy)/ry).pow(2)<=1))out[y*width+x]=-1}
        }else if(mode in setOf("freehand","polygon")){
            if(points.size<3)return null;val count=min(points.size,512);val ps=(0 until count).map{points[it*points.lastIndex/(count-1)]}
            for(y in 0 until height){val py=(y+.5)/height;val spans=ArrayList<Double>();for(i in ps.indices){val p=ps[i];val q=ps[(i+1)%ps.size];if((p.y>py)!=(q.y>py))spans.add((p.x+(py-p.y)*(q.x-p.x)/(q.y-p.y))*width)};spans.sort();var i=0;while(i+1<spans.size){val start=ceil(spans[i]-.5).toInt().coerceIn(0,width);val end=ceil(spans[i+1]-.5).toInt().coerceIn(0,width);for(x in start until end)out[y*width+x]=-1;i+=2}}
        }else return null;return result(out,width,height)
    }
    /** Connected color, global range, multi-seed scribble, or alpha/edge-based foreground (not semantic AI). */
    fun pixels(source:IntArray,width:Int,height:Int,settings:AdvancedSelectionSettings,points:List<DrawingPoint>):DrawingRasterSelection?{
        if(!bounds(width,height)||source.size!=width*height||!settings.isValid()||points.isEmpty()||points.any{!it.isValid()})return null
        fun x(p:DrawingPoint)=(p.x*(width-1)).roundToInt().coerceIn(0,width-1)
        fun y(p:DrawingPoint)=(p.y*(height-1)).roundToInt().coerceIn(0,height-1)
        val out=IntArray(source.size)
        when(settings.mode){
            "magic"->return DrawingPixelTools.selectRegion(source,width,height,x(points.last()),y(points.last()),settings.tolerance)
            "colour-range"->{val target=source[y(points.last())*width+x(points.last())];for(i in source.indices)if(similar(source[i],target,settings.tolerance))out[i]=-1}
            "quick"->{val n=min(12,points.size);val seeds=(0 until n).map{points[if(n==1)0 else it*points.lastIndex/(n-1)]}.map{y(it)*width+x(it)}.distinct();for(seed in seeds){if(out[seed]!=0)continue;val candidate=DrawingPixelTools.selectRegion(source,width,height,seed%width,seed/width,settings.tolerance)?:continue;for(i in out.indices)if(candidate.pixels[i]!=0)out[i]=-1}}
            "subject"->{if(source.any{alpha(it)<16}){for(i in source.indices)out[i]=pixel(alpha(source[i]))}else{
                val seen=BooleanArray(source.size);val queue=IntArray(source.size);val origin=IntArray(source.size);var head=0;var tail=0
                val corners=listOf(source[0],source[width-1],source[(height-1)*width],source.last())
                fun enqueue(i:Int,target:Int){if(!seen[i]&&similar(source[i],target,settings.tolerance)){seen[i]=true;queue[tail]=i;origin[tail]=target;tail++}}
                fun seed(i:Int){val target=corners.minBy{v->(0..3).sumOf{c->abs((source[i] ushr (8*c) and 255)-(v ushr (8*c) and 255))}};enqueue(i,target)}
                for(ix in 0 until width){seed(ix);seed((height-1)*width+ix)};for(iy in 0 until height){seed(iy*width);seed(iy*width+width-1)}
                while(head<tail){val i=queue[head];val target=origin[head++];val ix=i%width;val iy=i/width;if(ix>0)enqueue(i-1,target);if(ix+1<width)enqueue(i+1,target);if(iy>0)enqueue(i-width,target);if(iy+1<height)enqueue(i+width,target)};for(i in out.indices)if(!seen[i])out[i]=-1
            }}
            else->return null
        };return result(out,width,height)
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
