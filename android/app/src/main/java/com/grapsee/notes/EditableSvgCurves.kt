package com.grapsee.notes

import kotlin.math.*

/** Bounded SVG path decoder. Cubics and quadratic degree elevation preserve
 * editable handles exactly. Elliptical arcs are split into cubic spans of at
 * most 22.5 degrees, never reduced to a cloud of sampled line vertices. */
internal object EditableSvgCurves {
    private val number=Regex("[-+]?(?:(?:[0-9]+(?:\\.[0-9]*)?)|(?:\\.[0-9]+))(?:[eE][-+]?[0-9]+)?")
    /** Serialize original control points, without rounding to a fixed screen precision. */
    fun encode(paths:List<GeometryPath>,w:Double=1.0,h:Double=1.0):String {
        require(w.isFinite()&&h.isFinite()&&w>0&&h>0)
        fun scalar(x:Double)=if(x==0.0)"0" else if(x==x.toLong().toDouble())x.toLong().toString()else x.toString()
        fun pair(p:GeometryPoint)=scalar(p.x*w)+" "+scalar(p.y*h)
        return paths.joinToString(" "){p->buildString{
            val n=p.nodes;require(p.isValid());append("M "+pair(n[0].point))
            for(i in 0 until (if(p.closed)n.size else n.size-1)){
                val a=n[i];val b=n[(i+1)%n.size]
                if(a.outgoing!=null||b.incoming!=null)append(" C "+pair(a.outgoing?:a.point)+" "+pair(b.incoming?:b.point)+" "+pair(b.point))
                else if(i+1<n.size)append(" L "+pair(b.point))
            };if(p.closed)append(" Z")
        }}
    }
    fun ellipse(x:Double,y:Double,rx:Double,ry:Double):GeometryRegion{
        require(rx>0&&ry>0)
        return parse("M ${x+rx} $y A $rx $ry 0 1 1 ${x-rx} $y A $rx $ry 0 1 1 ${x+rx} $y Z")
    }
    fun rectangle(x:Double,y:Double,w:Double,h:Double,rx0:Double=0.0,ry0:Double=0.0):GeometryRegion{
        require(w>0&&h>0&&rx0>=0&&ry0>=0)
        val rx=min(w/2,rx0);val ry=min(h/2,ry0)
        if(rx==0.0||ry==0.0)return parse("M $x $y H ${x+w} V ${y+h} H $x Z")
        val corner="A $rx $ry 0 0 1 "
        return parse("M ${x+rx} $y H ${x+w-rx} ${corner}${x+w} ${y+ry} V ${y+h-ry} ${corner}${x+w-rx} ${y+h} H ${x+rx} ${corner}$x ${y+h-ry} V ${y+ry} ${corner}${x+rx} $y Z")
    }
    fun parse(data:String):GeometryRegion {
        require(data.length in 1..200_000){"SVG path size exceeds limit"}
        var i=0
        fun skip(){while(i<data.length&&(data[i] in " \r\n\t,"))i++}
        fun value():Double{skip();val m=number.matchAt(data,i)?:error("Invalid SVG path number");i=m.range.last+1
            return m.value.toDouble().also{require(it.isFinite()&&abs(it)<=1e6){"Invalid SVG coordinate"}}}
        // Flags are individual characters; SVG permits compact '01' arc flags.
        fun flag():Boolean{skip();require(i<data.length&&data[i] in "01"){"Invalid arc flag"};return data[i++]=='1'}
        var current=GeometryPoint(0.0,0.0);var start=current;var op=' ';var begun=false
        var lastC:GeometryPoint?=null;var lastQ:GeometryPoint?=null
        val contours=mutableListOf<GeometryPath>();var nodes=mutableListOf<GeometryNode>();var total=0;var commands=0
        fun append(n:GeometryNode){require(n.valid()&&nodes.size<2048&&++total<=4096){"SVG exceeds editable node limits"};nodes.add(n)}
        fun flush(closed:Boolean){
            if(nodes.size>=2){
                if(closed&&nodes.size>=3&&nodes.first().point==nodes.last().point){
                    val duplicate=nodes.removeAt(nodes.lastIndex);nodes[0]=nodes[0].copy(incoming=duplicate.incoming)
                }
                var p=GeometryPath(nodes.toList(),false)
                // Two-vertex closed loops (e.g. two lens arcs) are valid SVG.
                // Split one segment exactly to represent it in the 3-anchor model.
                if(closed&&nodes.size==2)p=DrawingGeometry.insertNode(p,0,.5)
                require(contours.size<64);contours.add(p.copy(closed=closed))
            }
            nodes=mutableListOf()
        }
        fun xy(rel:Boolean):GeometryPoint {val p=GeometryPoint(value(),value());return if(rel)p+current else p}
        fun anchor(){if(nodes.isEmpty()){start=current;append(GeometryNode(current))}}
        fun line(p:GeometryPoint){anchor();append(GeometryNode(p));current=p}
        fun cubic(a:GeometryPoint,b:GeometryPoint,p:GeometryPoint){
            anchor();nodes[nodes.lastIndex]=nodes.last().copy(outgoing=a);append(GeometryNode(p,incoming=b));current=p
        }
        fun arc(rx0:Double,ry0:Double,phi:Double,large:Boolean,sweep:Boolean,end:GeometryPoint){
            require(rx0>=0&&ry0>=0){"Negative SVG arc radius"}
            if(current==end)return
            if(rx0==0.0||ry0==0.0){line(end);return}
            var rx=rx0;var ry=ry0;val angle=Math.toRadians(phi%360);val co=cos(angle);val si=sin(angle)
            val d=(current-end)*.5;val x=co*d.x+si*d.y;val y= -si*d.x+co*d.y
            val factor=hypot(x/rx,y/ry);require(factor.isFinite()&&factor>0){"Invalid SVG arc radii"}
            if(factor>1){rx*=factor;ry*=factor}
            val u=x/rx;val v=y/ry;val unit=u*u+v*v
            require(unit>0&&unit.isFinite());val sign=if(large==sweep)-1.0 else 1.0
            val coeff=sign*sqrt(max(0.0,(1-unit)/unit))
            val cxp=coeff*rx*v;val cyp= -coeff*ry*u
            val mid=(current+end)*.5;val center=GeometryPoint(mid.x+co*cxp-si*cyp,mid.y+si*cxp+co*cyp)
            val u1=GeometryPoint((x-cxp)/rx,(y-cyp)/ry);val u2=GeometryPoint((-x-cxp)/rx,(-y-cyp)/ry)
            val theta=atan2(u1.y,u1.x);var delta=atan2(u1.cross(u2),u1.dot(u2))
            if(sweep&&delta<0)delta+=2*PI;if(!sweep&&delta>0)delta-=2*PI
            val steps=ceil(abs(delta)/(PI/8)).toInt().coerceIn(1,16);val dt=delta/steps;val k=4.0/3*tan(dt/4)
            fun mapped(t:Double)=GeometryPoint(center.x+co*rx*cos(t)-si*ry*sin(t),center.y+si*rx*cos(t)+co*ry*sin(t))
            fun tangent(t:Double)=GeometryPoint(-co*rx*sin(t)-si*ry*cos(t),-si*rx*sin(t)+co*ry*cos(t))
            for(j in 0 until steps){val t=theta+j*dt;val next=t+dt;val p=if(j==steps-1)end else mapped(next)
                cubic(current+tangent(t)*k,p-tangent(next)*k,p)}
        }
        while(true){skip();if(i>=data.length)break
            if(data[i] in 'A'..'Z'||data[i] in 'a'..'z')op=data[i++]
            else require(op!=' '&&op.uppercaseChar()!='Z'){"Expected SVG path command"}
            require(++commands<=8192){"Too many SVG path commands"}
            val rel=op.isLowerCase();val cmd=op.uppercaseChar()
            require(begun||cmd=='M'){"Path must start with move"}
            var nextC:GeometryPoint?=null;var nextQ:GeometryPoint?=null
            when(cmd){
                'M'->{val p=xy(rel);flush(false);current=p;start=p;append(GeometryNode(p));begun=true;op=if(rel)'l' else 'L'}
                'L'->line(xy(rel))
                'H'->line(GeometryPoint(value()+if(rel)current.x else 0.0,current.y))
                'V'->line(GeometryPoint(current.x,value()+if(rel)current.y else 0.0))
                'C'->{val a=xy(rel);val b=xy(rel);val p=xy(rel);cubic(a,b,p);nextC=b}
                'S'->{val a=lastC?.let{current*2.0-it}?:current;val b=xy(rel);val p=xy(rel);cubic(a,b,p);nextC=b}
                'Q','T'->{val q=if(cmd=='Q')xy(rel) else lastQ?.let{current*2.0-it}?:current;val p=xy(rel);cubic(current+(q-current)*(2.0/3),p+(q-p)*(2.0/3),p);nextQ=q}
                'A'->{val rx=value();val ry=value();val phi=value();val lg=flag();val sw=flag();arc(rx,ry,phi,lg,sw,xy(rel))}
                'Z'->{flush(true);current=start}
                else->error("Unsupported SVG path command")
            }
            lastC=nextC;lastQ=nextQ
        }
        flush(false);return GeometryRegion(contours).also{require(it.isValid()){"Invalid or oversized SVG contours"}}
    }
}
