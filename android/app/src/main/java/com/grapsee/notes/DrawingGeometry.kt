package com.grapsee.notes
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.*

/** Physical document pixels; persist normalized copies of this geometry. */
data class GeometryPoint(val x:Double,val y:Double){
    operator fun plus(p:GeometryPoint)=GeometryPoint(x+p.x,y+p.y)
    operator fun minus(p:GeometryPoint)=GeometryPoint(x-p.x,y-p.y)
    operator fun times(s:Double)=GeometryPoint(x*s,y*s)
    fun valid()=x.isFinite()&&y.isFinite()&&abs(x)<=1e6&&abs(y)<=1e6
    fun length()=hypot(x,y)
    fun dot(p:GeometryPoint)=x*p.x+y*p.y
    fun cross(p:GeometryPoint)=x*p.y-y*p.x
}
data class GeometryRect(val x:Double,val y:Double,val width:Double,val height:Double){
    val center get()=GeometryPoint(x+width/2,y+height/2)
    fun valid()=GeometryPoint(x,y).valid()&&GeometryPoint(x+width,y+height).valid()&&width>=0&&height>=0
}
data class GeometryNode(val point:GeometryPoint,val incoming:GeometryPoint?=null,val outgoing:GeometryPoint?=null,val mode:String="corner"){
    fun valid(normalized:Boolean=false):Boolean{
        fun p(v:GeometryPoint?)=v==null||(v.valid()&&(!normalized||(v.x in -2.0..3.0&&v.y in -2.0..3.0)))
        return mode in setOf("corner","smooth","symmetric")&&p(point)&&p(incoming)&&p(outgoing)
    }
}
data class GeometryPath(val nodes:List<GeometryNode>,val closed:Boolean=true){
    fun isValid(normalized:Boolean=false)=nodes.size in (if(closed)3 else 2)..2048&&nodes.all{it.valid(normalized)}
}
data class GeometryRegion(val contours:List<GeometryPath>){
    fun isValid(normalized:Boolean=false)=contours.size in 1..64&&contours.sumOf{it.nodes.size}<=4096&&contours.all{it.isValid(normalized)}
}
data class GeometryMeasurement(val length:Double,val dx:Double,val dy:Double,val angle:Double)
object DrawingGeometryCodec {
    fun region(region:GeometryRegion):JSONObject{
        require(region.isValid(true)){"Invalid normalized vector region"}
        fun point(p:GeometryPoint)=JSONObject().put("x",p.x).put("y",p.y)
        return JSONObject().put("contours",JSONArray().apply{region.contours.forEach{path->
            put(JSONObject().put("closed",path.closed).put("nodes",JSONArray().apply{path.nodes.forEach{n->
                put(JSONObject().put("point",point(n.point)).put("mode",n.mode).apply{n.incoming?.let{put("incoming",point(it))};n.outgoing?.let{put("outgoing",point(it))}})
            }}))
        }})
    }
    fun region(json:JSONObject):GeometryRegion{
        fun point(o:JSONObject)=GeometryPoint(o.getDouble("x"),o.getDouble("y"))
        val contours=json.getJSONArray("contours");require(contours.length() in 1..64){"Invalid contour count"}
        var total=0
        val r=GeometryRegion((0 until contours.length()).map{i->
            val path=contours.getJSONObject(i);val nodes=path.getJSONArray("nodes");total+=nodes.length()
            require(nodes.length() in 2..2048&&total<=4096){"Vector node limit exceeded"}
            GeometryPath((0 until nodes.length()).map{j->val n=nodes.getJSONObject(j)
                GeometryNode(point(n.getJSONObject("point")),n.optJSONObject("incoming")?.let(::point),n.optJSONObject("outgoing")?.let(::point),n.optString("mode","corner"))
            },path.getBoolean("closed"))
        })
        require(r.isValid(true)){"Invalid normalized vector geometry"};return r
    }
}
object DrawingGeometry {
    private const val EPS=1e-8
    private val ZERO=GeometryPoint(0.0,0.0)
    private fun check(p:GeometryPath){require(p.isValid()){"Invalid or oversized path"}}
    private fun lerp(a:GeometryPoint,b:GeometryPoint,t:Double)=a+(b-a)*t
    private fun unit(v:GeometryPoint)=if(v.length()>EPS)v*(1/v.length()) else ZERO
    private fun near(a:GeometryPoint,b:GeometryPoint,eps:Double=EPS)=(a-b).length()<=eps
    private fun poly(p:List<GeometryPoint>,closed:Boolean=true)=GeometryPath(p.map{GeometryNode(it)},closed)
    fun shape(id:String,rect:GeometryRect,sides:Int=6,innerRatio:Double=.48,radius:Double=0.0):GeometryPath{
        require(rect.valid()&&rect.width>EPS&&rect.height>EPS&&sides in 3..64&&innerRatio in .05..0.95&&radius.isFinite()&&radius>=0){"Invalid shape geometry"}
        val x=rect.x;val y=rect.y;val w=rect.width;val h=rect.height
        fun p(u:Double,v:Double)=GeometryPoint(x+u*w,y+v*h)
        fun q(u:Double,v:Double)=GeometryPoint(u,v)
        fun coords(vararg uv:Pair<Double,Double>)=uv.map{p(it.first,it.second)}
        fun regular(n:Int,inner:Double=1.0):GeometryPath{
            val count=if(inner<1)n*2 else n
            return poly((0 until count).map{i->val a=2*PI*i/count-PI/2;val r=if(inner<1&&i%2==1)inner else 1.0;p(.5+.5*r*cos(a),.5+.5*r*sin(a))})
        }
        fun ellipse(circle:Boolean):GeometryPath{
            val a=(if(circle)min(w,h)else w)/2;val b=(if(circle)min(w,h)else h)/2;val c=rect.center;val k=.5522847498307936
            return GeometryPath(listOf(
                GeometryNode(c+q(a,0.0),c+q(a,-b*k),c+q(a,b*k),"smooth"),
                GeometryNode(c+q(0.0,b),c+q(a*k,b),c+q(-a*k,b),"smooth"),
                GeometryNode(c+q(-a,0.0),c+q(-a,b*k),c+q(-a,-b*k),"smooth"),
                GeometryNode(c+q(0.0,-b),c+q(-a*k,-b),c+q(a*k,-b),"smooth")))
        }
        return when(id){
            "rectangle","rounded-rectangle"->{val r=if(id=="rounded-rectangle")min(if(radius==0.0)min(w,h)*.18 else radius,min(w,h)/2)else 0.0
                if(r<=EPS)poly(coords(0.0 to 0.0,1.0 to 0.0,1.0 to 1.0,0.0 to 1.0))
                else {val k=.5522847498307936*r;GeometryPath(listOf(
                    GeometryNode(q(x+r,y),q(x+r-k,y)),GeometryNode(q(x+w-r,y),outgoing=q(x+w-r+k,y)),
                    GeometryNode(q(x+w,y+r),incoming=q(x+w,y+r-k)),GeometryNode(q(x+w,y+h-r),outgoing=q(x+w,y+h-r+k)),
                    GeometryNode(q(x+w-r,y+h),incoming=q(x+w-r+k,y+h)),GeometryNode(q(x+r,y+h),outgoing=q(x+r-k,y+h)),
                    GeometryNode(q(x,y+h-r),incoming=q(x,y+h-r+k)),GeometryNode(q(x,y+r),outgoing=q(x,y+r-k))))}}
            "circle"->ellipse(true);"ellipse"->ellipse(false)
            "triangle"->poly(coords(.5 to 0.0,1.0 to 1.0,0.0 to 1.0))
            "diamond"->poly(coords(.5 to 0.0,1.0 to .5,.5 to 1.0,0.0 to .5))
            "pentagon"->regular(5);"hexagon"->regular(6);"octagon"->regular(8);"polygon"->regular(sides)
            "star"->regular(sides.coerceIn(3,32),innerRatio);"burst"->regular(max(8,sides).coerceAtMost(32),innerRatio)
            "line"->poly(coords(0.0 to .5,1.0 to .5),false)
            "arrow"->poly(coords(0.0 to .32,.65 to .32,.65 to 0.0,1.0 to .5,.65 to 1.0,.65 to .68,0.0 to .68))
            "double-arrow"->poly(coords(0.0 to .5,.23 to 0.0,.23 to .32,.77 to .32,.77 to 0.0,1.0 to .5,.77 to 1.0,.77 to .68,.23 to .68,.23 to 1.0))
            "curve"->GeometryPath(listOf(GeometryNode(p(0.0,.75),outgoing=p(.33,-.1)),GeometryNode(p(1.0,.25),incoming=p(.67,1.1))),false)
            "arc"->GeometryPath(listOf(GeometryNode(p(0.0,.75),outgoing=p(0.0,.1)),GeometryNode(p(1.0,.75),incoming=p(1.0,.1))),false)
            "heart"->GeometryPath(listOf(GeometryNode(p(.5,.2),p(.34,-.12),p(.66,-.12)),GeometryNode(p(.99,.36),p(.99,.02),p(.99,.68),"smooth"),GeometryNode(p(.5,1.0),p(.69,.83),p(.31,.83)),GeometryNode(p(.01,.36),p(.01,.68),p(.01,.02),"smooth")))
            "cloud"->smooth(poly((0 until 32).map{i->val a=2*PI*i/32;val r=.89+.11*cos(8*a);p(.5+.5*r*cos(a),.5+.45*r*sin(a))}))
            "crescent"->{val a=acos(.35);val outer=(0..32).map{i->val t=a+(2*PI-2*a)*i/32;p(.5+.48*cos(t),.5+.48*sin(t))}
                val inner=(1 until 32).map{i->val t=PI+a-2*a*i/32;p(.836+.48*cos(t),.5+.48*sin(t))};poly(outer+inner)}
            else->throw IllegalArgumentException("Unknown shape: $id")
        }
    }
    private fun segment(path:GeometryPath,index:Int):List<GeometryPoint>{
        require(index in 0 until(path.nodes.size-(if(path.closed)0 else 1))){"Invalid segment"}
        val a=path.nodes[index];val b=path.nodes[(index+1)%path.nodes.size]
        return listOf(a.point,a.outgoing?:a.point,b.incoming?:b.point,b.point)
    }
    private fun split(c:List<GeometryPoint>,t:Double):Pair<List<GeometryPoint>,List<GeometryPoint>>{
        val a=lerp(c[0],c[1],t);val b=lerp(c[1],c[2],t);val d=lerp(c[2],c[3],t)
        val e=lerp(a,b,t);val f=lerp(b,d,t);val q=lerp(e,f,t);return listOf(c[0],a,e,q) to listOf(q,f,d,c[3])
    }
    fun flatten(path:GeometryPath,tolerance:Double=.35):List<GeometryPoint>{
        check(path);require(tolerance.isFinite()&&tolerance>0){"Tolerance must be positive"}
        val result=mutableListOf(path.nodes.first().point)
        fun recurse(c:List<GeometryPoint>,depth:Int){
            require(result.size<=8192){"Flattened path exceeds 8192 points"}
            val chord=(c[3]-c[0]).length();val net=(c[1]-c[0]).length()+(c[2]-c[1]).length()+(c[3]-c[2]).length()
            if(depth>=18||(net-chord<=tolerance*.25&&max(distanceToSegment(c[1],c[0],c[3]),distanceToSegment(c[2],c[0],c[3]))<=tolerance)){
                if(!near(result.last(),c[3]))result.add(c[3])
            }else{val(l,r)=split(c,.5);recurse(l,depth+1);recurse(r,depth+1)}
        }
        for(i in 0 until path.nodes.size-(if(path.closed)0 else 1))recurse(segment(path,i),0)
        if(path.closed&&result.size>1&&near(result.first(),result.last()))result.removeAt(result.lastIndex)
        return result
    }
    private fun project(p:GeometryPoint,a:GeometryPoint,b:GeometryPoint):GeometryPoint{
        val v=b-a;val d=v.dot(v);return if(d<EPS*EPS)a else a+v*((p-a).dot(v)/d).coerceIn(0.0,1.0)
    }
    fun distanceToSegment(p:GeometryPoint,a:GeometryPoint,b:GeometryPoint)=(p-project(p,a,b)).length()
    private fun coefficients(c:List<GeometryPoint>)=listOf(c[0],(c[1]-c[0])*3.0,(c[2]-c[1]*2.0+c[0])*3.0,c[3]-c[2]*3.0+c[1]*3.0-c[0])
    fun bounds(path:GeometryPath):GeometryRect{
        check(path);val points=path.nodes.map{it.point}.toMutableList()
        fun roots(a:Double,b:Double,c:Double):List<Double>{
            if(abs(a)<EPS)return if(abs(b)<EPS)emptyList()else listOf(-c/b)
            val d=b*b-4*a*c;if(d<0)return emptyList();return listOf((-b+sqrt(d))/(2*a),(-b-sqrt(d))/(2*a))
        }
        for(i in 0 until path.nodes.size-(if(path.closed)0 else 1)){
            val q=coefficients(segment(path,i));val ts=roots(3*q[3].x,2*q[2].x,q[1].x)+roots(3*q[3].y,2*q[2].y,q[1].y)
            for(t in ts.filter{it>0&&it<1})points.add(q[0]+q[1]*t+q[2]*(t*t)+q[3]*(t*t*t))
        }
        val x=points.minOf{it.x};val y=points.minOf{it.y};return GeometryRect(x,y,points.maxOf{it.x}-x,points.maxOf{it.y}-y)
    }
    fun insertNode(path:GeometryPath,segment:Int,t:Double=.5):GeometryPath{
        check(path);require(t.isFinite()&&t in .000001..0.999999&&path.nodes.size<2048){"Invalid subdivision"}
        val(l,r)=split(segment(path,segment),t);val n=path.nodes.toMutableList();val next=(segment+1)%n.size
        n[segment]=n[segment].copy(outgoing=l[1]);n[next]=n[next].copy(incoming=r[2]);n.add(segment+1,GeometryNode(l[3],l[2],r[1],"smooth"))
        return path.copy(nodes=n)
    }
    fun removeNode(path:GeometryPath,index:Int):GeometryPath{
        check(path);require(index in path.nodes.indices&&path.nodes.size>(if(path.closed)3 else 2)){"Cannot remove minimum path node"}
        return path.copy(nodes=path.nodes.filterIndexed{i,_->i!=index})
    }
    fun moveNode(path:GeometryPath,index:Int,point:GeometryPoint):GeometryPath{
        check(path);require(index in path.nodes.indices&&point.valid()){"Invalid node move"}
        val n=path.nodes[index];val d=point-n.point
        return path.copy(nodes=path.nodes.mapIndexed{i,v->if(i==index)n.copy(point=point,incoming=n.incoming?.plus(d),outgoing=n.outgoing?.plus(d))else v})
    }
    fun setHandle(path:GeometryPath,index:Int,incoming:Boolean,point:GeometryPoint,mode:String="corner"):GeometryPath{
        check(path);require(index in path.nodes.indices&&point.valid()&&mode in setOf("corner","smooth","symmetric")){"Invalid handle"}
        val n=path.nodes[index];val other=if(incoming)n.outgoing else n.incoming;val v=point-n.point
        val opposite=when(mode){"symmetric"->n.point-v;"smooth"->n.point-unit(v)*(other?.minus(n.point)?.length()?:v.length());else->other}
        val edit=if(incoming)n.copy(incoming=point,outgoing=opposite,mode=mode)else n.copy(incoming=opposite,outgoing=point,mode=mode)
        return path.copy(nodes=path.nodes.mapIndexed{i,v0->if(i==index)edit else v0})
    }
    private fun smoothNode(path:GeometryPath,index:Int,mode:String):GeometryNode{
        val cur=path.nodes[index].point;val a=if(index>0)path.nodes[index-1].point else if(path.closed)path.nodes.last().point else cur
        val b=if(index<path.nodes.lastIndex)path.nodes[index+1].point else if(path.closed)path.nodes.first().point else cur
        val l=(cur-a).length()/3;val r=(b-cur).length()/3;val d=unit(b-a);val c=min(l,r)
        return GeometryNode(cur,if(l<=EPS)null else cur-d*(if(mode=="symmetric"&&r>EPS)c else l),if(r<=EPS)null else cur+d*(if(mode=="symmetric"&&l>EPS)c else r),mode)
    }
    fun convertNode(path:GeometryPath,index:Int,mode:String):GeometryPath{
        check(path);require(index in path.nodes.indices&&mode in setOf("corner","smooth","symmetric")){"Invalid conversion"}
        val n=if(mode=="corner")GeometryNode(path.nodes[index].point)else smoothNode(path,index,mode)
        return path.copy(nodes=path.nodes.mapIndexed{i,v->if(i==index)n else v})
    }
    fun smooth(path:GeometryPath):GeometryPath{check(path);return path.copy(nodes=path.nodes.indices.map{smoothNode(path,it,"smooth")})}
    fun reverse(path:GeometryPath):GeometryPath{check(path);return path.copy(nodes=path.nodes.reversed().map{it.copy(incoming=it.outgoing,outgoing=it.incoming)})}
    fun breakPath(path:GeometryPath,index:Int):List<GeometryPath>{
        check(path);require(index in path.nodes.indices){"Invalid break node"}
        if(path.closed){require(path.nodes.size<2048){"Path node limit exceeded"}
            val n=path.nodes.drop(index)+path.nodes.take(index)+path.nodes[index]
            return listOf(GeometryPath(n.mapIndexed{i,v->when(i){0->v.copy(incoming=null);n.lastIndex->v.copy(outgoing=null);else->v}},false))}
        require(index in 1 until path.nodes.lastIndex){"Break an open path at an interior node"}
        return listOf(GeometryPath(path.nodes.take(index)+path.nodes[index].copy(outgoing=null),false),GeometryPath(listOf(path.nodes[index].copy(incoming=null))+path.nodes.drop(index+1),false))
    }
    fun joinPaths(a:GeometryPath,b:GeometryPath):GeometryPath{
        check(a);check(b);require(!a.closed&&!b.closed&&a.nodes.size+b.nodes.size<=2048){"Join requires two bounded open paths"}
        val(x,y)=listOf(a to b,reverse(a) to b,a to reverse(b),reverse(a) to reverse(b)).minBy{(p,q)->(p.nodes.last().point-q.nodes.first().point).length()}
        return GeometryPath(if(near(x.nodes.last().point,y.nodes.first().point))x.nodes.dropLast(1)+x.nodes.last().copy(outgoing=y.nodes.first().outgoing)+y.nodes.drop(1)else x.nodes+y.nodes,false)
    }
    fun simplify(path:GeometryPath,tolerance:Double):GeometryPath{
        check(path);require(tolerance.isFinite()&&tolerance>0){"Invalid simplification tolerance"}
        val p=flatten(path,tolerance*.2);require(p.size>=if(path.closed)3 else 2){"Degenerate path"}
        fun rdp(p0:List<GeometryPoint>):List<GeometryPoint>{
            if(p0.size<=2)return p0
            val keep=BooleanArray(p0.size);keep[0]=true;keep[p0.lastIndex]=true
            val stack=java.util.ArrayDeque<Pair<Int,Int>>();stack.add(0 to p0.lastIndex)
            while(stack.isNotEmpty()){val(a,b)=stack.removeLast();var distance=tolerance;var k=-1
                for(i in a+1 until b){val d=distanceToSegment(p0[i],p0[a],p0[b]);if(d>distance){distance=d;k=i}}
                if(k>=0){keep[k]=true;stack.add(a to k);stack.add(k to b)}}
            return p0.filterIndexed{i,_->keep[i]}
        }
        val result=if(path.closed){val k=p.indices.maxBy{(p[it]-p[0]).length()};rdp(p.take(k+1)).dropLast(1)+rdp(p.drop(k)+p.first()).dropLast(1)}else rdp(p)
        require(result.size in(if(path.closed)3 else 2)..2048){"Simplification would collapse or exceed path"};return poly(result,path.closed)
    }
    fun transform(path:GeometryPath,translation:GeometryPoint=ZERO,scaleX:Double=1.0,scaleY:Double=1.0,rotation:Double=0.0,origin:GeometryPoint=ZERO,skewX:Double=0.0,skewY:Double=0.0):GeometryPath{
        check(path);require(translation.valid()&&origin.valid()&&listOf(scaleX,scaleY,rotation,skewX,skewY).all{it.isFinite()}&&abs(scaleX)>EPS&&abs(scaleY)>EPS&&abs(1-skewX*skewY)>EPS){"Singular transform"}
        val a=rotation*PI/180;val c=cos(a);val s=sin(a)
        fun move(p:GeometryPoint):GeometryPoint{val v=p-origin;val x=(v.x+skewX*v.y)*scaleX;val y=(v.y+skewY*v.x)*scaleY;return origin+translation+GeometryPoint(c*x-s*y,s*x+c*y)}
        val result=path.copy(nodes=path.nodes.map{it.copy(point=move(it.point),incoming=it.incoming?.let(::move),outgoing=it.outgoing?.let(::move))});check(result);return result
    }
    fun signedArea(points:List<GeometryPoint>):Double=points.indices.sumOf{i->points[i].cross(points[(i+1)%points.size])}/2
    fun signedArea(path:GeometryPath):Double{
        check(path);require(path.closed){"Area requires closed path"};var sum=0.0
        for(k in path.nodes.indices){val c=coefficients(segment(path,k));for(i in 0..3)for(j in 1..3)sum+=c[i].cross(c[j])*j/(i+j)}
        return sum/2
    }
    private fun contains(p:List<GeometryPoint>,q:GeometryPoint):Boolean{
        var inside=false
        for(i in p.indices){val a=p[i];val b=p[(i+1)%p.size];if((a.y>q.y)!=(b.y>q.y)&&q.x<(b.x-a.x)*(q.y-a.y)/(b.y-a.y)+a.x)inside=!inside}
        return inside
    }
    fun contains(region:GeometryRegion,p:GeometryPoint,tolerance:Double=.1):Boolean{
        require(region.isValid()&&region.contours.all{it.closed}&&p.valid()){"Containment requires valid closed contours"}
        return region.contours.count{contains(flatten(it,tolerance),p)}%2==1
    }
    fun area(region:GeometryRegion,tolerance:Double=.1):Double{
        if(region.contours.isEmpty())return 0.0
        require(region.isValid()&&region.contours.all{it.closed}){"Area requires closed contours"}
        val contours=region.contours.map{flatten(it,tolerance)}
        return contours.indices.sumOf{i->val c=contours[i];val signed=signedArea(region.contours[i])
            require(c.size>=3&&abs(signed)>EPS){"Area requires nondegenerate contours"}
            val k=c.indices.maxBy{(c[(it+1)%c.size]-c[it]).length()};val a=c[k];val b=c[(k+1)%c.size];val d=b-a
            val normal=unit(GeometryPoint(-d.y,d.x))*(if(signed>0)1.0 else -1.0)
            val p=(a+b)*.5+normal*min(d.length()*1e-5,1e-4);val depth=contours.indices.count{j->j!=i&&contains(contours[j],p)}
            abs(signed)*(if(depth%2==0)1 else -1)}
    }
    private data class Edge(val a:GeometryPoint,val b:GeometryPoint)
    private data class Key(val x:Long,val y:Long)
    private fun intersection(a:Edge,b:Edge,ca:MutableList<Double>,cb:MutableList<Double>){
        val u=a.b-a.a;val v=b.b-b.a;val d=b.a-a.a;val den=u.cross(v);val tol=EPS*max(u.length()*v.length(),1.0)
        if(abs(den)>tol){val s=d.cross(v)/den;val t=d.cross(u)/den;if(s in -EPS..1+EPS&&t in -EPS..1+EPS){ca.add(s.coerceIn(0.0,1.0));cb.add(t.coerceIn(0.0,1.0))}}
        else if(abs(d.cross(u))<=EPS*max(u.length()*max(d.length(),1.0),1.0)){val uu=u.dot(u);val vv=v.dot(v);if(uu<=EPS*EPS||vv<=EPS*EPS)return
            for(p in listOf(b.a,b.b)){val t=(p-a.a).dot(u)/uu;if(t in -EPS..1+EPS)ca.add(t.coerceIn(0.0,1.0))}
            for(p in listOf(a.a,a.b)){val t=(p-b.a).dot(v)/vv;if(t in -EPS..1+EPS)cb.add(t.coerceIn(0.0,1.0))}}
    }
    /** Split planar arrangement and classify both sides of every edge; output even-odd boundaries. */
    fun combine(a:GeometryRegion,b:GeometryRegion,operation:String,tolerance:Double=.2):List<GeometryRegion>{
        require(a.isValid()&&b.isValid()&&a.contours.all{it.closed}&&b.contours.all{it.closed}&&tolerance in .001..10.0&&operation in setOf("union","subtract","intersect","exclude","divide")){"Boolean requires bounded closed contours"}
        val pa=a.contours.map{flatten(it,tolerance)};val pb=b.contours.map{flatten(it,tolerance)}
        require((pa+pb).all{it.size>=3}&&(pa+pb).sumOf{it.size}<=1024){"Boolean limit is 1024 flattened edges"}
        if(operation=="divide")return listOf("subtract","intersect").flatMap{combine(a,b,it,tolerance)}+combine(b,a,"subtract",tolerance)
        val edges=(pa+pb).flatMap{p->p.indices.map{Edge(p[it],p[(it+1)%p.size])}}.filter{!near(it.a,it.b)}
        val cuts=edges.map{mutableListOf(0.0,1.0)}
        for(i in edges.indices)for(j in i+1 until edges.size)intersection(edges[i],edges[j],cuts[i],cuts[j])
        fun included(p:GeometryPoint):Boolean{val ia=pa.count{contains(it,p)}%2==1;val ib=pb.count{contains(it,p)}%2==1
            return when(operation){"union"->ia||ib;"subtract"->ia&&!ib;"intersect"->ia&&ib;else->ia!=ib}}
        val snap=1e-6;fun key(p:GeometryPoint)=Key(round(p.x/snap).toLong(),round(p.y/snap).toLong())
        val vertices=linkedMapOf<Key,GeometryPoint>();val boundary=linkedSetOf<Pair<Key,Key>>();var subedges=0
        for(i in edges.indices){val e=edges[i];val ts=cuts[i].sorted().fold(mutableListOf<Double>()){acc,t->if(acc.isEmpty()||t-acc.last()>EPS)acc.add(t);acc}
            for(k in 0 until ts.lastIndex){require(++subedges<=16384){"Boolean intersection complexity exceeds bound"}
                val p=lerp(e.a,e.b,ts[k]);val q=lerp(e.a,e.b,ts[k+1]);val v=q-p;if(v.length()<=snap*4)continue
                val mid=(p+q)*.5;val n=unit(GeometryPoint(-v.y,v.x));val shift=min(v.length()*.01,max(snap*6,tolerance*.0001))
                val left=included(mid+n*shift);val right=included(mid-n*shift);if(left==right)continue
                val s=key(if(left)p else q);val t=key(if(left)q else p);if(s==t)continue
                vertices.putIfAbsent(s,if(left)p else q);vertices.putIfAbsent(t,if(left)q else p);if(!boundary.remove(t to s))boundary.add(s to t)}}
        val outgoing=boundary.groupBy{it.first}.mapValues{(_,v)->v.map{it.second}.toMutableList()}.toMutableMap()
        val contours=mutableListOf<GeometryPath>()
        while(boundary.isNotEmpty()){val first=boundary.first();val keys=mutableListOf(first.first);var last=first.first;var cur=first.second
            boundary.remove(first);outgoing[last]?.remove(cur)
            while(cur!=keys[0]){require(keys.size<=4096){"Boolean contour exceeds path limit"};keys.add(cur)
                val prev=vertices.getValue(cur)-vertices.getValue(last);val candidates=outgoing[cur].orEmpty().filter{(cur to it) in boundary}
                require(candidates.isNotEmpty()){"Boolean boundary is non-manifold at near-coincident geometry"}
                val next=candidates.maxBy{val v=vertices.getValue(it)-vertices.getValue(cur);atan2(prev.cross(v),prev.dot(v))}
                boundary.remove(cur to next);outgoing[cur]?.remove(next);last=cur;cur=next}
            val p=keys.map{vertices.getValue(it)};val compact=p.filterIndexed{i,v->val u=v-p[(i+p.size-1)%p.size];val w=p[(i+1)%p.size]-v;abs(u.cross(w))>EPS*max(u.length()*w.length(),1.0)||u.dot(w)<0}
            if(compact.size>=3&&abs(signedArea(compact))>snap*snap){require(compact.size<=2048&&contours.size<64){"Boolean result too complex"};contours.add(poly(compact))}}
        if(contours.isEmpty())return emptyList()
        val result=GeometryRegion(contours);require(result.isValid()){"Boolean result exceeds vector bounds"};return listOf(result)
    }
    fun offset(path:GeometryPath,distance:Double,miterLimit:Double=4.0):GeometryPath{
        check(path);require(distance.isFinite()&&miterLimit in 1.0..20.0&&abs(distance)<=1e5){"Invalid offset"}
        if(abs(distance)<EPS)return path
        val p=flatten(path,.1);require(p.size in(if(path.closed)3 else 2)..1024){"Offset is bounded to 1024 flattened points"}
        val area=if(path.closed)signedArea(p)else 0.0;require(!path.closed||abs(area)>EPS){"Cannot offset degenerate closed path"}
        val sign=if(path.closed&&area>0)-1 else 1
        fun normal(a:GeometryPoint,b:GeometryPoint):GeometryPoint{val u=unit(b-a);return GeometryPoint(-u.y,u.x)*(distance*sign)}
        val out=mutableListOf<GeometryPoint>()
        for(i in p.indices){val cur=p[i]
            if(!path.closed&&i==0){out.add(cur+normal(cur,p[1]));continue}
            if(!path.closed&&i==p.lastIndex){out.add(cur+normal(p[i-1],cur));continue}
            val a=p[(i+p.size-1)%p.size];val b=p[(i+1)%p.size];val u=unit(cur-a);val v=unit(b-cur);val n1=normal(a,cur);val n2=normal(cur,b);val den=u.cross(v)
            val q=if(abs(den)>EPS)cur+n1+u*((n2-n1).cross(v)/den)else cur+(n1+n2)*.5
            if((q-cur).length()<=abs(distance)*miterLimit)out.add(q)else{out.add(cur+n1);out.add(cur+n2)}}
        require(out.size in(if(path.closed)3 else 2)..2048&&out.all{it.valid()}){"Offset result exceeds bounds"}
        val nEdges=out.size-(if(path.closed)0 else 1)
        for(i in 0 until nEdges)for(j in i+2 until nEdges){if(path.closed&&i==0&&j==nEdges-1)continue
            val a=mutableListOf<Double>();val b=mutableListOf<Double>();intersection(Edge(out[i],out[(i+1)%out.size]),Edge(out[j],out[(j+1)%out.size]),a,b);require(a.isEmpty()&&b.isEmpty()){"Offset would self-intersect; use smaller distance"}}
        if(path.closed){val next=signedArea(out);require(area*next>0&&abs(next)>EPS){"Offset collapses contour"}
            if(distance<0)require(abs(next)<abs(area)&&out.all{v->contains(p,v)&&p.indices.minOf{i->distanceToSegment(v,p[i],p[(i+1)%p.size])}>=abs(distance)-1e-5}){"Inset would collapse contour"}}
        return poly(out,path.closed)
    }
    fun align(rects:List<GeometryRect>,mode:String):List<GeometryPoint>{
        require(rects.isNotEmpty()&&rects.size<=4000&&rects.all{it.valid()}&&mode in setOf("left","center-x","right","top","center-y","bottom")){"Invalid alignment"}
        val l=rects.minOf{it.x};val t=rects.minOf{it.y};val r=rects.maxOf{it.x+it.width};val b=rects.maxOf{it.y+it.height}
        return rects.map{v->when(mode){"left"->GeometryPoint(l-v.x,0.0);"center-x"->GeometryPoint((l+r)/2-v.center.x,0.0);"right"->GeometryPoint(r-v.x-v.width,0.0);"top"->GeometryPoint(0.0,t-v.y);"center-y"->GeometryPoint(0.0,(t+b)/2-v.center.y);else->GeometryPoint(0.0,b-v.y-v.height)}}
    }
    fun distribute(rects:List<GeometryRect>,axis:String,equalGaps:Boolean=true):List<GeometryPoint>{
        require(rects.size in 2..4000&&rects.all{it.valid()}&&axis in setOf("horizontal","vertical")){"Invalid distribution"}
        val h=axis=="horizontal"
        fun start(r:GeometryRect)=if(h)r.x else r.y
        fun size(r:GeometryRect)=if(h)r.width else r.height
        val order=rects.indices.sortedBy{start(rects[it])+size(rects[it])/2};val first=rects[order.first()];val last=rects[order.last()]
        val result=MutableList(rects.size){ZERO};val gap=(start(last)+size(last)-start(first)-rects.sumOf{size(it)})/(rects.size-1)
        val step=(start(last)+size(last)/2-start(first)-size(first)/2)/(rects.size-1);var cursor=start(first)
        order.forEachIndexed{k,i->val r=rects[i];val dest=if(equalGaps)cursor else start(first)+size(first)/2+k*step-size(r)/2;val d=dest-start(r);result[i]=if(h)GeometryPoint(d,0.0)else GeometryPoint(0.0,d);cursor+=size(r)+gap}
        return result
    }
}
