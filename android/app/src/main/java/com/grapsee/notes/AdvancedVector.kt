package com.grapsee.notes
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.*
data class AdvancedVectorStyle(val fillColor:String?=null,val strokeColor:String?="#748530",val strokeWidth:Double=2.0,val opacity:Double=1.0,val lineCap:String="round",val lineJoin:String="round",val dash:List<Double> = emptyList(),val shapeLabel:String="Path",val fillOpacity:Double=1.0,val strokeOpacity:Double=1.0,val fillRule:String="evenodd"){
    fun isValid()=fillRule in setOf("evenodd","nonzero")&&(fillColor==null||fillColor.matches(Regex("#[0-9A-Fa-f]{6}")))&&(strokeColor==null||strokeColor.matches(Regex("#[0-9A-Fa-f]{6}")))&&(fillColor!=null||strokeColor!=null)&&strokeWidth.isFinite()&&strokeWidth in 0.0..512.0&&listOf(opacity,fillOpacity,strokeOpacity).all{it.isFinite()&&it in 0.0..1.0}&&lineCap in setOf("round","butt","square")&&lineJoin in setOf("round","miter","bevel")&&dash.size<=16&&dash.size%2==0&&dash.all{it.isFinite()&&it in .1..2048.0}&&shapeLabel.isNotBlank()&&shapeLabel.length<=120
}
object AdvancedVectorCodec{
    fun encode(s:AdvancedVectorStyle)=JSONObject().put("fillColor",s.fillColor?:JSONObject.NULL).put("strokeColor",s.strokeColor?:JSONObject.NULL).put("strokeWidth",s.strokeWidth).put("opacity",s.opacity).put("lineCap",s.lineCap).put("lineJoin",s.lineJoin).put("dash",JSONArray(s.dash)).put("shapeLabel",s.shapeLabel).put("fillOpacity",s.fillOpacity).put("strokeOpacity",s.strokeOpacity).apply{if(s.fillRule!="evenodd")put("fillRule",s.fillRule)}
    fun decode(o:JSONObject):AdvancedVectorStyle{val a=o.getJSONArray("dash");require(a.length()<=16);return AdvancedVectorStyle(if(o.isNull("fillColor"))null else o.getString("fillColor"),if(o.isNull("strokeColor"))null else o.getString("strokeColor"),o.getDouble("strokeWidth"),o.getDouble("opacity"),o.getString("lineCap"),o.getString("lineJoin"),(0 until a.length()).map{a.getDouble(it)},o.getString("shapeLabel"),o.getDouble("fillOpacity"),o.getDouble("strokeOpacity"),if(o.has("fillRule"))o.getString("fillRule")else "evenodd").also{require(it.isValid())}}
}
object AdvancedVector{
    fun bounds(region:GeometryRegion):GeometryRect{val rects=region.contours.map(DrawingGeometry::bounds);val x=rects.minOf{it.x};val y=rects.minOf{it.y};return GeometryRect(x,y,rects.maxOf{it.x+it.width}-x,rects.maxOf{it.y+it.height}-y)}
    fun normalized(region:GeometryRegion,width:Int,height:Int)=GeometryRegion(region.contours.map{DrawingGeometry.transform(it,scaleX=1.0/width,scaleY=1.0/height)}).also{require(it.isValid(true)){"Vector geometry exceeds editable bounds."}}
    fun physical(region:GeometryRegion,width:Int,height:Int)=GeometryRegion(region.contours.map{DrawingGeometry.transform(it,scaleX=width.toDouble(),scaleY=height.toDouble())})
    fun points(region:GeometryRegion):List<DrawingPoint>{val r=bounds(region);return listOf(DrawingPoint(r.x.coerceIn(0.0,1.0),r.y.coerceIn(0.0,1.0)),DrawingPoint((r.x+r.width).coerceIn(0.0,1.0),(r.y+r.height).coerceIn(0.0,1.0)))}
    fun mark(region:GeometryRegion,style:AdvancedVectorStyle):DrawingObject=DrawingObject(kind="path",toolId="path.pen",shape="advanced-vector",points=points(region),color=style.strokeColor?:style.fillColor!!,size=style.strokeWidth.coerceIn(.5,512.0),opacity=1.0,vectorRegion=region,advancedVectorStyle=style)
    fun change(o:DrawingObject,region:GeometryRegion,style:AdvancedVectorStyle=o.advancedVectorStyle!!)=o.copy(points=points(region),vectorRegion=region,advancedVectorStyle=style,color=style.strokeColor?:style.fillColor!!,size=style.strokeWidth.coerceIn(.5,512.0))
    fun contours(region:GeometryRegion,documentWidth:Int,documentHeight:Int):List<Pair<List<DrawingPoint>,Boolean>> = physical(region,documentWidth,documentHeight).contours.map{path->DrawingGeometry.flatten(path,.5).map{DrawingPoint(it.x/documentWidth,it.y/documentHeight)} to path.closed}
    fun hit(region:GeometryRegion,style:AdvancedVectorStyle,p:DrawingPoint,w:Int,h:Int):Boolean{
        val paths=runCatching{contours(region,w,h)}.getOrNull()?:return false
        fun winding(ps:List<DrawingPoint>):Int{var n=0;var a=ps.last()
            for(b in ps){val orient=(b.x-a.x)*(p.y-a.y)-(p.x-a.x)*(b.y-a.y)
                if(a.y<=p.y && b.y>p.y && orient>0)n++ else if(a.y>p.y && b.y<=p.y && orient<0)n--
                a=b};return n}
        val wsum=paths.filter{it.second}.sumOf{winding(it.first)}
        if(style.fillColor!=null && style.fillOpacity>0 && (if(style.fillRule=="nonzero")wsum!=0 else abs(wsum)%2==1))return true;if(style.strokeColor==null||style.strokeOpacity<=0||style.strokeWidth<=0)return false;val tolerance=max(3.0,style.strokeWidth/2)
        fun distance(a:DrawingPoint,b:DrawingPoint):Double{val x=(b.x-a.x)*w;val y=(b.y-a.y)*h;val px=(p.x-a.x)*w;val py=(p.y-a.y)*h;val t=if(x*x+y*y==0.0)0.0 else ((px*x+py*y)/(x*x+y*y)).coerceIn(0.0,1.0);return hypot(px-t*x,py-t*y)}
        return paths.any{(pts,closed)->val vertices=if(closed)pts+pts.first()else pts;vertices.zipWithNext().any{distance(it.first,it.second)<=tolerance}}
    }
}
data class AdvancedAffine(val a:Double=1.0,val b:Double=0.0,val c:Double=0.0,val d:Double=1.0,val tx:Double=0.0,val ty:Double=0.0){
    fun isValid()=listOf(a,b,c,d).all{it.isFinite()&&abs(it)<=128}&&listOf(tx,ty).all{it.isFinite()&&abs(it)<=16}&&abs(a*d-b*c)>=1e-6
    fun map(p:DrawingPoint)=p.copy(x=a*p.x+c*p.y+tx,y=b*p.x+d*p.y+ty)
    fun after(inner:AdvancedAffine)=AdvancedAffine(a*inner.a+c*inner.b,b*inner.a+d*inner.b,a*inner.c+c*inner.d,b*inner.c+d*inner.d,a*inner.tx+c*inner.ty+tx,b*inner.tx+d*inner.ty+ty)
    fun inverse():AdvancedAffine{val det=a*d-b*c;require(abs(det)>1e-6);return AdvancedAffine(d/det,-b/det,-c/det,a/det,(c*ty-d*tx)/det,(b*tx-a*ty)/det)}
    companion object{
        fun physical(width:Int,height:Int,translation:GeometryPoint,scaleX:Double,scaleY:Double,rotation:Double,skewX:Double,skewY:Double,pivot:GeometryPoint):AdvancedAffine{val theta=rotation*PI/180;val co=cos(theta);val si=sin(theta);val a=co*scaleX-si*scaleY*skewY;val b=si*scaleX+co*scaleY*skewY;val c=co*scaleX*skewX-si*scaleY;val d=si*scaleX*skewX+co*scaleY;return AdvancedAffine(a,b*width/height,c*height/width,d,(pivot.x+translation.x-a*pivot.x-c*pivot.y)/width,(pivot.y+translation.y-b*pivot.x-d*pivot.y)/height).also{require(it.isValid()){"Transform exceeds editable affine bounds."}}}
        fun encode(v:AdvancedAffine)=JSONObject().put("a",v.a).put("b",v.b).put("c",v.c).put("d",v.d).put("tx",v.tx).put("ty",v.ty)
        fun decode(o:JSONObject)=AdvancedAffine(o.getDouble("a"),o.getDouble("b"),o.getDouble("c"),o.getDouble("d"),o.getDouble("tx"),o.getDouble("ty")).also{require(it.isValid())}
    }
}
