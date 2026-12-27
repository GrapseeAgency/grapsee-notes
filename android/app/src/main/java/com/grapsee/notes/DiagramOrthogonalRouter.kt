package com.grapsee.notes

import java.util.PriorityQueue
import kotlin.math.*

/**
 * Rectilinear visibility grid in document units, not screen units. Obstacles
 * are conservative node envelopes; endpoints land on the actual shape paths.
 * A multi-source shortest-path search scores distance plus bends. Edge masks
 * use difference arrays rather than testing every segment against every node.
 */
internal object DiagramOrthogonalRouter {
    internal data class Port(val point: GeometryPoint, val lead: GeometryPoint, val axis: Int)
    private data class Step(val state: Int, val cost: Double)
    private const val EPS = 1e-10

    fun route(from: List<Port>, to: List<Port>, boxes: List<GeometryRect>, bend: Double): List<GeometryPoint>? {
        if (from.isEmpty() || to.isEmpty()) return null
        val ports = from + to
        val xs = (ports.map { it.lead.x } + boxes.flatMap { listOf(it.x, it.x + it.width) }).distinct().sorted()
        val ys = (ports.map { it.lead.y } + boxes.flatMap { listOf(it.y, it.y + it.height) }).distinct().sorted()
        val nx = xs.size; val ny = ys.size; val n = nx * ny
        require(n <= 72000) { "Diagram routing exceeds bounded node budget." }
        val stride = nx + 1
        fun cell(p: GeometryPoint) = ys.binarySearch(p.y) * nx + xs.binarySearch(p.x)

        // h[x,y]: edge (x,y) -> (x+1,y); v[x,y]: edge (x,y) -> (x,y+1).
        val h = IntArray(stride * (ny + 1)); val v = IntArray(h.size)
        fun block(diff: IntArray, x0: Int, y0: Int, x1: Int, y1: Int) {
            if (x0 >= x1 || y0 >= y1) return
            diff[y0*stride+x0]++; diff[y0*stride+x1]--
            diff[y1*stride+x0]--; diff[y1*stride+x1]++
        }
        for (r in boxes) {
            val l=xs.binarySearch(r.x); val t=ys.binarySearch(r.y)
            val rr=xs.binarySearch(r.x+r.width); val b=ys.binarySearch(r.y+r.height)
            block(h,l,t+1,rr,b); block(v,l+1,t,rr,b)
        }
        for (diff in arrayOf(h,v)) for (y in ys.indices) {
            var row=0
            for (x in xs.indices) { val i=y*stride+x; row+=diff[i]; diff[i]=row+if(y>0)diff[i-stride] else 0 }
        }
        val costs=DoubleArray(n*2){Double.POSITIVE_INFINITY}; val prev=IntArray(n*2){-1}
        val queue=PriorityQueue<Step>(compareBy<Step>{it.cost}.thenBy{it.state})
        for ((index,port) in from.withIndex()) {
            val s=cell(port.lead)*2+port.axis; val cost=(port.point-port.lead).length()
            if(cost<costs[s]){costs[s]=cost;prev[s]=-2-index;queue.add(Step(s,cost))}
        }
        val targets=to.indices.groupBy{cell(to[it].lead)}
        var best=Double.POSITIVE_INFINITY;var last=-1;var target=-1
        while(queue.isNotEmpty()){
            val step=queue.remove();val s=step.state;val cost=step.cost
            if(cost!=costs[s])continue
            if(cost>best+EPS)break
            val c=s/2;val axis=s%2;val x=c%nx;val y=c/nx;val k=y*stride+x
            for(i in targets[c].orEmpty()){val port=to[i];val total=cost+(port.point-port.lead).length()+(if(axis==port.axis)0.0 else bend)
                if(total<best-EPS){best=total;last=s;target=i}}
            fun go(next:Int,newAxis:Int,distance:Double){val t=next*2+newAxis;val newCost=cost+distance+if(axis==newAxis)0.0 else bend
                if(newCost<costs[t]-EPS){costs[t]=newCost;prev[t]=s;queue.add(Step(t,newCost))}}
            if(x>0&&h[k-1]==0)go(c-1,0,xs[x]-xs[x-1])
            if(x+1<nx&&h[k]==0)go(c+1,0,xs[x+1]-xs[x])
            if(y>0&&v[k-stride]==0)go(c-nx,1,ys[y]-ys[y-1])
            if(y+1<ny&&v[k]==0)go(c+nx,1,ys[y+1]-ys[y])
        }
        if(last<0)return null
        val reverse=mutableListOf(to[target].point);var s=last
        while(s>=0){val c=s/2;reverse.add(GeometryPoint(xs[c%nx],ys[c/nx]));s=prev[s]}
        reverse.add(from[-s-2].point)
        val out=mutableListOf<GeometryPoint>()
        for(p in reverse.asReversed()){
            if(out.lastOrNull()==p)continue
            if(out.size>=2){val a=out[out.lastIndex-1];val b=out.last()
                if((a.x==b.x&&b.x==p.x)||(a.y==b.y&&b.y==p.y))out.removeAt(out.lastIndex)}
            out.add(p)
        }
        return out.takeIf{it.size>=2}
    }

    /** Endpoint lead must not pass through an unrelated obstacle. Boundaries
     * may be followed; this is what allows legal tangent and zero-gap routes. */
    fun crosses(a:GeometryPoint,b:GeometryPoint,r:GeometryRect):Boolean = if(a.x==b.x)
        a.x>r.x+EPS&&a.x<r.x+r.width-EPS&&max(min(a.y,b.y),r.y)<min(max(a.y,b.y),r.y+r.height)-EPS
    else a.y>r.y+EPS&&a.y<r.y+r.height-EPS&&max(min(a.x,b.x),r.x)<min(max(a.x,b.x),r.x+r.width)-EPS
}
