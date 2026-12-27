package com.grapsee.notes
import kotlin.math.*
data class GeometryRulerTick(val position:Double,val value:Double,val major:Boolean)
object DrawingTechnicalGuides{
    private const val EPS=1e-8
    private fun line(a:GeometryPoint,b:GeometryPoint)=GeometryPath(listOf(GeometryNode(a),GeometryNode(b)),false)
    private fun check(r:GeometryRect){require(r.valid()&&r.width>0&&r.height>0){"Invalid guide bounds"}}
    private fun clip(r:GeometryRect,o:GeometryPoint,d:GeometryPoint,ray:Boolean=false):GeometryPath?{
        var lo=if(ray)0.0 else Double.NEGATIVE_INFINITY;var hi=Double.POSITIVE_INFINITY
        fun bound(v:Double,delta:Double,m:Double,M:Double):Boolean{
            if(abs(delta)<EPS)return v in m-EPS..M+EPS
            val a=(m-v)/delta;val b=(M-v)/delta;lo=max(lo,min(a,b));hi=min(hi,max(a,b));return hi-lo>EPS}
        if(!bound(o.x,d.x,r.x,r.x+r.width)||!bound(o.y,d.y,r.y,r.y+r.height)||!lo.isFinite()||!hi.isFinite())return null
        return line(o+d*lo,o+d*hi)
    }
    fun grid(rect:GeometryRect,type:String,spacingX:Double,spacingY:Double=spacingX,divisions:Int=1):List<GeometryPath>{
        check(rect);require(type in setOf("square","rectangular","isometric","custom")&&spacingX.isFinite()&&spacingY.isFinite()&&spacingX>0&&spacingY>0&&divisions in 1..32){"Invalid grid spacing or divisions"}
        val sx=spacingX/divisions;val sy=(if(type=="square")spacingX else spacingY)/divisions;val lines=mutableListOf<GeometryPath>()
        if(type=="isometric"){
            val center=rect.center;val extent=hypot(rect.width,rect.height)/2
            for(a in listOf(PI/6,PI/2,5*PI/6)){val d=GeometryPoint(cos(a),sin(a));val n=GeometryPoint(-d.y,d.x);val count=ceil(extent/sx).toInt();require(count<=512){"Grid too dense; increase spacing"};for(i in -count..count)clip(rect,center+n*(i*sx),d)?.let{lines.add(it)}}
        }else{
            val nx=floor(rect.width/sx).toInt();val ny=floor(rect.height/sy).toInt();require(nx>=0&&ny>=0&&nx.toLong()+ny<=2046){"Grid too dense; increase spacing"}
            for(i in 0..nx){val x=rect.x+i*sx;lines.add(line(GeometryPoint(x,rect.y),GeometryPoint(x,rect.y+rect.height)))}
            for(i in 0..ny){val y=rect.y+i*sy;lines.add(line(GeometryPoint(rect.x,y),GeometryPoint(rect.x+rect.width,y)))}
        }
        require(lines.size<=2048){"Grid line limit exceeded"};return lines
    }
    fun perspective(rect:GeometryRect,kind:String,vanishingPoints:List<GeometryPoint>,divisions:Int=8,horizon:Boolean=true,angle:Double=0.0):List<GeometryPath>{
        check(rect);val count=when(kind){"one","1-point","curved"->1;"two","2-point"->2;"three","3-point"->3;else->throw IllegalArgumentException("Unknown perspective")}
        require(vanishingPoints.size==count&&vanishingPoints.all{it.valid()}&&vanishingPoints.distinct().size==count&&divisions in 2..32&&angle.isFinite()){"Invalid perspective"}
        val lines=mutableListOf<GeometryPath>();val theta=angle*PI/180;val width=rect.width;val height=rect.height
        val perimeter=(0..divisions).flatMap{i->val t=i.toDouble()/divisions;listOf(GeometryPoint(rect.x+t*width,rect.y),GeometryPoint(rect.x+t*width,rect.y+height),GeometryPoint(rect.x,rect.y+t*height),GeometryPoint(rect.x+width,rect.y+t*height))}.distinct()
        for(v in vanishingPoints)for(p in perimeter){
            val d=p-v;if(d.length()<EPS)continue
            if(kind=="curved"){val normal=GeometryPoint(-d.y,d.x)*(0.24*(if(d.x*d.y>=0)1 else -1));val control=(v+p)*.5+normal;var previous=v
                for(i in 1..24){val t=i/24.0;val q=v*((1-t)*(1-t))+control*(2*(1-t)*t)+p*(t*t);clipSegment(rect,previous,q)?.let{lines.add(it)};previous=q}}
            else clip(rect,v,d,true)?.let{lines.add(it)}
        }
        if(horizon){
            val center=vanishingPoints[0];val d=if(count>1){val delta=vanishingPoints[1]-center;val t=atan2(delta.y,delta.x)+theta;GeometryPoint(cos(t),sin(t))}else GeometryPoint(cos(theta),sin(theta))
            clip(rect,center,d)?.let{lines.add(it)}
        }
        if(count==1&&kind!="curved"){
            val v=vanishingPoints[0];val d=GeometryPoint(cos(theta),sin(theta));val n=GeometryPoint(-d.y,d.x)
            val corners=listOf(GeometryPoint(rect.x,rect.y),GeometryPoint(rect.x+width,rect.y),GeometryPoint(rect.x,rect.y+height),GeometryPoint(rect.x+width,rect.y+height))
            val depths=corners.map{(it-v).dot(n)}
            for(extent in listOf(depths.minOrNull()?:0.0,depths.maxOrNull()?:0.0))for(i in 1..divisions)clip(rect,v+n*(extent/i),d)?.let{lines.add(it)}
        }
        require(lines.size<=4096){"Perspective guide exceeds line limit"};return lines.distinct()
    }
    private fun clipSegment(rect:GeometryRect,a:GeometryPoint,b:GeometryPoint):GeometryPath?{
        val d=b-a;if(d.length()<EPS)return null;val ray=clip(rect,a,d,true)?:return null
        val v=ray.nodes[0].point;val w=ray.nodes[1].point;val dot=d.dot(d);val lo=((v-a).dot(d)/dot).coerceIn(0.0,1.0);val hi=((w-a).dot(d)/dot).coerceIn(0.0,1.0)
        return if(hi-lo>EPS)line(a+d*lo,a+d*hi)else null
    }
    fun snap(point:GeometryPoint,guides:List<GeometryPath>,tolerance:Double):GeometryPoint{
        require(point.valid()&&tolerance.isFinite()&&tolerance>=0&&guides.size<=4096){"Invalid snap"};var best=point;var distance=tolerance*tolerance;var processed=0
        for(path in guides){val p=DrawingGeometry.flatten(path,.2);for(i in 0 until p.size-(if(path.closed)0 else 1)){
            require(++processed<=32768){"Guide snapping complexity exceeds bound"};val a=p[i];val b=p[(i+1)%p.size];val v=b-a;val n=v.dot(v)
            val q=if(n<=EPS*EPS)a else a+v*((point-a).dot(v)/n).coerceIn(0.0,1.0);val e=point-q;val ds=e.dot(e);if(ds<distance){distance=ds;best=q}}}
        return best
    }
    fun snapGrid(point:GeometryPoint,origin:GeometryPoint,spacingX:Double,spacingY:Double=spacingX,divisions:Int=1,tolerance:Double):GeometryPoint{
        require(point.valid()&&origin.valid()&&spacingX.isFinite()&&spacingY.isFinite()&&spacingX>0&&spacingY>0&&divisions in 1..32&&tolerance.isFinite()&&tolerance>=0){"Invalid grid snap"}
        val sx=spacingX/divisions;val sy=spacingY/divisions;val q=GeometryPoint(origin.x+round((point.x-origin.x)/sx)*sx,origin.y+round((point.y-origin.y)/sy)*sy)
        return if(q.valid()&&(q-point).length()<=tolerance)q else point
    }
    fun smartSnap(point:GeometryPoint,guides:List<GeometryPath>,tolerance:Double):GeometryPoint{
        require(point.valid()&&tolerance.isFinite()&&tolerance>=0&&guides.size<=4096){"Invalid smart snap"}
        data class Candidate(val a:GeometryPoint,val b:GeometryPoint,val d:Double)
        val candidates=mutableListOf<Candidate>();var processed=0
        for(path in guides){val p=DrawingGeometry.flatten(path,.2);for(i in 0 until p.size-(if(path.closed)0 else 1)){
            require(++processed<=32768){"Guide snapping complexity exceeds bound"};val a=p[i];val b=p[(i+1)%p.size];val d=DrawingGeometry.distanceToSegment(point,a,b);if(d<=tolerance)candidates.add(Candidate(a,b,d))}}
        val nearest=candidates.sortedBy{it.d}.take(64);var best:GeometryPoint?=null;var bestDistance=tolerance
        for(i in nearest.indices)for(j in i+1 until nearest.size){val a=nearest[i];val b=nearest[j];val u=a.b-a.a;val v=b.b-b.a;val den=u.cross(v);if(abs(den)<=EPS*max(1.0,u.length()*v.length()))continue
            val d=b.a-a.a;val s=d.cross(v)/den;val t=d.cross(u)/den;if(s !in -EPS..1+EPS||t !in -EPS..1+EPS)continue
            val q=a.a+u*s;val distance=(q-point).length();if(distance<=bestDistance){best=q;bestDistance=distance}}
        return best?:snap(point,guides,tolerance)
    }
    fun reflect(point:GeometryPoint,origin:GeometryPoint,angle:Double):GeometryPoint{
        require(point.valid()&&origin.valid()&&angle.isFinite()){"Invalid symmetry axis"};val a=angle*PI/180;val axis=GeometryPoint(cos(a),sin(a));val d=point-origin;return origin+axis*(2*d.dot(axis))-d
    }
    fun rulerTicks(length:Double,dpi:Double,unit:String,majorStep:Double,minorDivisions:Int=5,scale:Double=1.0):List<GeometryRulerTick>{
        require(length.isFinite()&&length>0&&length<=1e6&&majorStep.isFinite()&&majorStep>0&&minorDivisions in 1..20){"Invalid ruler interval"}
        val step=majorStep/minorDivisions;val px=convert(step,unit,"px",dpi,scale);val count=floor(length/px)
        require(px.isFinite()&&px>0&&count.isFinite()&&count<=2048){"Ruler tick limit exceeded"}
        return (0..count.toInt()).map{GeometryRulerTick(it*px,it*step,it%minorDivisions==0)}
    }
    fun convert(value:Double,from:String,to:String,dpi:Double,scale:Double=1.0):Double{
        require(value.isFinite()&&dpi.isFinite()&&dpi in 1.0..2400.0&&scale.isFinite()&&scale in 1e-6..1e6){"Invalid DPI or scale"}
        fun inches(unit:String)=when(unit){"px"->scale/dpi;"mm"->1/25.4;"cm"->1/2.54;"m"->100/2.54;"in"->1.0;"pt"->1/72.0;else->throw IllegalArgumentException("Unsupported unit")}
        val result=value*inches(from)/inches(to);require(result.isFinite()){"Measurement overflow"};return result
    }
    fun measure(a:GeometryPoint,b:GeometryPoint,dpi:Double,unit:String="px",scale:Double=1.0):GeometryMeasurement{
        require(a.valid()&&b.valid()){"Invalid measurement"};val d=b-a;return GeometryMeasurement(convert(d.length(),"px",unit,dpi,scale),convert(d.x,"px",unit,dpi,scale),convert(d.y,"px",unit,dpi,scale),atan2(d.y,d.x)*180/PI)
    }
}
