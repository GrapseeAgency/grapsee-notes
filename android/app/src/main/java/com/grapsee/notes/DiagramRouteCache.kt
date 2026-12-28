package com.grapsee.notes
import kotlin.math.*

/** Cache only computed numeric geometry and IDs; never graph titles or user marks.
 * All inputs that can alter a route are snapshotted. Painting an unchanged graph
 * reuses the result; canvas resize, node move/shape, connection style and removal miss. */
internal class DiagramRouteCache(private val capacity:Int=3,private val anchorBudget:Int=8_192) {
    data class Plan(val paths:List<GeometryPath?>)
    private data class NodeKey(val id:String,val rect:GeometryRect,val shape:String,val radius:Double)
    private data class EdgeKey(val id:String,val from:String,val to:String,val style:String)
    private data class Key(val nodes:List<NodeKey>,val edges:List<EdgeKey>,val w:Int,val h:Int,val radius:Double)
    private data class Entry(val key:Key,val plan:Plan,val anchors:Int)
    private val entries=mutableListOf<Entry>();private var retained=0
    init { require(capacity in 1..16&&anchorBudget in 1..65_536) }

    fun resolve(graph:GeometryDiagramGraph,width:Int,height:Int,radius:Double,radiusScale:Double=1.0):Plan {
        if(!graph.isValid()||width<=0||height<=0||!radius.isFinite()||radius<0||!radiusScale.isFinite()||radiusScale<=0)return Plan(List(graph.edges.size){null})
        val key=Key(graph.nodes.map{NodeKey(it.id,it.rect,it.shape,it.paint?.cornerRadius?.times(radiusScale)?:radius)},graph.edges.map{EdgeKey(it.id,it.fromId,it.toId,it.style)},width,height,radius)
        fun hit():Plan?{val at=entries.indexOfFirst{it.key==key};if(at<0)return null
            val e=entries.removeAt(at);entries.add(e);return e.plan}
        synchronized(this){hit()?.let{return it}}
        // Do not hold the lock while a different document or export computes geometry.
        val plan=Plan(graph.edges.map{edge->try{DrawingDiagramLayout.validatedConnector(graph,edge,radius,radiusScale)}catch(_:IllegalArgumentException){null}})
        val anchors=plan.paths.sumOf{it?.nodes?.size?:0}
        if(anchors>anchorBudget || graph.nodes.size>128 || graph.edges.size>512)return plan
        synchronized(this){
            hit()?.let{return it}
            while(entries.isNotEmpty()&&(entries.size>=capacity||retained+anchors>anchorBudget))retained-=entries.removeAt(0).anchors
            entries.add(Entry(key,plan,anchors));retained+=anchors
        };return plan
    }
}

/** Immutable, title-free narrow-phase pick geometry; build off the touch thread.
 * Dashes use cumulative arc length; arrow wings are solid, rounded strokes.
 * The rendered order wins equal ink-distance ties. No bounding-box-only hits. */
internal class DiagramHitMap private constructor(private val nodes:List<Ink>,private val edges:List<Ink>,private val routes:Map<String,GeometryPath>){
    fun pathFor(edgeID:String):GeometryPath?=routes[edgeID]
    private class Ink(val id:String,val points:List<GeometryPoint>,val half:Double,val on:Double=0.0,val gap:Double=0.0){
        private val minX=points.minOf{it.x};private val maxX=points.maxOf{it.x}
        private val minY=points.minOf{it.y};private val maxY=points.maxOf{it.y}
        fun near(p:GeometryPoint,r:Double)=p.x>=minX-r&&p.x<=maxX+r&&p.y>=minY-r&&p.y<=maxY+r
        fun inside(p:GeometryPoint):Boolean{
            if(!near(p,half))return false
            var fill=false
            for(i in points.indices){val a=points[i];val b=points[(i+1)%points.size]
                if(DrawingGeometry.distanceToSegment(p,a,b)<=half)return true
                if((a.y>p.y)!=(b.y>p.y)&&p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x)fill=!fill
            };return fill
        }
        fun distance(p:GeometryPoint,slop:Double):Double{
            if(!near(p,half+slop))return Double.POSITIVE_INFINITY
            var best=Double.POSITIVE_INFINITY;var at=0.0
            for(i in 1 until points.size){
                val a=points[i-1];val delta=points[i]-a;val len=delta.length();if(len<=1e-9)continue
                val unit=delta*(1/len);val t=(p-a).dot(unit).coerceIn(0.0,len)
                if(on<=0)best=min(best,(p-(a+unit*t)).length())
                else{
                    val period=on+gap;val center=floor((at+t)/period)
                    for(d in -1..1){val start=(center+d)*period-at;val lo=max(0.0,start);val hi=min(len,start+on)
                        if(start+at>=-1e-8&&hi>=lo){val s=t.coerceIn(lo,hi);best=min(best,(p-(a+unit*s)).length())}}
                };at+=len
            };return max(0.0,best-half)
        }
    }
    fun nodeAt(point:GeometryPoint):String?=if(!point.valid())null else nodes.asReversed().firstOrNull{it.inside(point)}?.id
    fun connectorAt(point:GeometryPoint,hitSlop:Double=8.0):String?{
        if(!point.valid()||!hitSlop.isFinite()||hitSlop<0)return null
        var best=Double.POSITIVE_INFINITY;var id:String?=null
        for(e in edges.asReversed()){val d=e.distance(point,hitSlop);if(d<=hitSlop&&d<best-1e-8){best=d;id=e.id;if(d==0.0)return id}}
        return id
    }
    companion object{
        fun make(cache:DiagramRouteCache,g:GeometryDiagramGraph,w:Int,h:Int,base:AdvancedDiagramStyle,scale:Double):DiagramHitMap{
            val nodes=mutableListOf<Ink>();val edges=mutableListOf<Ink>();val geometry=mutableMapOf<String,GeometryPath>()
            if(!g.isValid()||!base.isValid()||w<=0||h<=0||!scale.isFinite()||scale<=0)return DiagramHitMap(nodes,edges,geometry)
            val r=base.cornerRadius*scale;val routes=cache.resolve(g,w,h,r,scale)
            // Source shapes and generated routes are bounded by the graph's 128 nodes/512 edges.
            fun flatten(path:GeometryPath)=DrawingGeometry.flatten(path,.15)
            for(n in g.nodes){val s=n.paint?.resolve(base)?:base;if(s.opacity<=0)continue
                val p=runCatching{flatten(DrawingDiagramLayout.nodePath(n,r,scale))}.getOrNull()?:continue
                if(p.size>=3)nodes+=Ink(n.id,p,max(.5,s.strokeWidth*scale)/2)
            }
            for((i,e) in g.edges.withIndex()){val s=e.paint?.resolve(base)?:base;val path=routes.paths[i]?:continue;if(s.opacity<=0)continue
                val half=max(.5,s.connectorWidth*scale)/2;val pts=runCatching{flatten(path)}.getOrNull()?:continue
                if(pts.size>=2)geometry[e.id]=path
                if(pts.size>=2)edges+=Ink(e.id,pts,half,if(e.style=="dashed")max(2.0,6*scale)else 0.0,max(2.0,4*scale))
                for(a in runCatching{DrawingDiagramLayout.arrowheads(path,e,max(6.0,12*scale))}.getOrDefault(emptyList()))edges+=Ink(e.id,a.nodes.map{it.point},half)
            };return DiagramHitMap(nodes,edges,geometry)
        }
    }
}
internal fun DiagramRouteCache.prepareHitMap(graph:GeometryDiagramGraph,width:Int,height:Int,base:AdvancedDiagramStyle,radiusScale:Double=1.0)=DiagramHitMap.make(this,graph,width,height,base,radiusScale)
internal fun DiagramRouteCache.hitConnector(graph:GeometryDiagramGraph,width:Int,height:Int,point:GeometryPoint,base:AdvancedDiagramStyle,radiusScale:Double=1.0,hitSlop:Double=8.0)=prepareHitMap(graph,width,height,base,radiusScale).connectorAt(point,hitSlop)
