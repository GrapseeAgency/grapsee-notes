package com.grapsee.notes
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF

/** UI overlay only: guides never enter artwork, exports, or the undo stack. */
internal fun drawDirectPathOverlay(c:Canvas,r:RectF,e:DrawingEngine,s:AdvancedDirectPath,density:Float){
    val d=e.document
    fun x(p:GeometryPoint)=r.left+(p.x*r.width()/d.width).toFloat()
    fun y(p:GeometryPoint)=r.top+(p.y*r.height()/d.height).toFloat()
    val pen=Paint(Paint.ANTI_ALIAS_FLAG);val accent=0xffffd591.toInt();val edge=0xff17212c.toInt()
    fun line(a:GeometryPoint,b:GeometryPoint){pen.style=Paint.Style.STROKE;pen.color=edge;pen.strokeWidth=2.8f*density;c.drawLine(x(a),y(a),x(b),y(b),pen);pen.color=accent;pen.strokeWidth=1.1f*density;c.drawLine(x(a),y(a),x(b),y(b),pen)}
    fun dot(a:GeometryPoint,chosen:Boolean,handle:Boolean){
        val px=x(a);val py=y(a);val v=(if(chosen)4.4f else if(handle)2.8f else 3.2f)*density
        if(px< -v||py< -v||px>c.width+v||py>c.height+v)return
        fun shape(z:Float){if(handle)c.drawCircle(px,py,z,pen)else c.drawRect(px-z,py-z,px+z,py+z,pen)}
        pen.style=Paint.Style.FILL;pen.color=edge;shape(v+1.1f*density);pen.color=if(chosen)0xffffaf42.toInt() else accent;shape(v)
    }
    fun contour(nodes:List<GeometryNode>,closed:Boolean,ci:Int,active:Int){
        if(nodes.isEmpty())return
        val path=Path();val first=nodes.first().point;path.moveTo(x(first),y(first))
        val end=nodes.lastIndex+(if(closed)1 else 0)
        for(i in 1..end){val a=nodes[(i-1)%nodes.size];val b=nodes[i%nodes.size];val u=a.outgoing?:a.point;val v=b.incoming?:b.point
            path.cubicTo(x(u),y(u),x(v),y(v),x(b.point),y(b.point))}
        if(closed)path.close()
        pen.style=Paint.Style.STROKE;pen.color=edge;pen.strokeWidth=2.7f*density;c.drawPath(path,pen)
        pen.color=accent;pen.strokeWidth=1.05f*density;c.drawPath(path,pen)
        nodes.getOrNull(active)?.let{n->listOfNotNull(n.incoming,n.outgoing).forEach{line(n.point,it);dot(it,true,true)}}
        nodes.forEachIndexed{i,n->dot(n.point,i==active,false)}
    }
    if(s.mode==AdvancedDirectPath.Mode.PEN){val nodes=s.draft(d);contour(nodes,false,0,nodes.lastIndex);return}
    val o=d.activeLayer.objects.lastOrNull{it.id in e.selection&&it.objectVisible!=false&&it.advancedAffine==null&&it.rotation==0.0&&it.scaleX==1.0&&it.scaleY==1.0&&it.skewX==0.0&&it.skewY==0.0}?:return
    val region=s.edited(d)?:e.advancedVectorRegion(o.id)?:return
    val cursor=s.cursor?.takeIf{it.id==o.id}
    region.contours.forEachIndexed{i,p->contour(p.nodes,p.closed,i,if(cursor!=null&&cursor.contour==i)cursor.node else -1)}
}
