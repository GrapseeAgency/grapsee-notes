package com.grapsee.notes

/** Cache only computed numeric geometry and IDs; never graph titles or user marks.
 * All inputs that can alter a route are snapshotted. Painting an unchanged graph
 * reuses the result; canvas resize, node move/shape, connection style and removal miss. */
internal class DiagramRouteCache(private val capacity:Int=3,private val anchorBudget:Int=8_192) {
    data class Plan(val paths:List<GeometryPath?>)
    private data class NodeKey(val id:String,val rect:GeometryRect,val shape:String)
    private data class Key(val nodes:List<NodeKey>,val edges:List<GeometryDiagramEdge>,val w:Int,val h:Int,val radius:Double)
    private data class Entry(val key:Key,val plan:Plan,val anchors:Int)
    private val entries=mutableListOf<Entry>();private var retained=0
    init { require(capacity in 1..16&&anchorBudget in 1..65_536) }

    fun resolve(graph:GeometryDiagramGraph,width:Int,height:Int,radius:Double):Plan {
        if(!graph.isValid()||width<=0||height<=0||!radius.isFinite()||radius<0)return Plan(List(graph.edges.size){null})
        val key=Key(graph.nodes.map{NodeKey(it.id,it.rect,it.shape)},graph.edges.toList(),width,height,radius)
        fun hit():Plan?{val at=entries.indexOfFirst{it.key==key};if(at<0)return null
            val e=entries.removeAt(at);entries.add(e);return e.plan}
        synchronized(this){hit()?.let{return it}}
        // Do not hold the lock while a different document or export computes geometry.
        val plan=Plan(graph.edges.map{edge->try{DrawingDiagramLayout.connector(graph,edge,radius)}catch(_:IllegalArgumentException){null}})
        val anchors=plan.paths.sumOf{it?.nodes?.size?:0}
        if(anchors>anchorBudget || graph.nodes.size>128 || graph.edges.size>512)return plan
        synchronized(this){
            hit()?.let{return it}
            while(entries.isNotEmpty()&&(entries.size>=capacity||retained+anchors>anchorBudget))retained-=entries.removeAt(0).anchors
            entries.add(Entry(key,plan,anchors));retained+=anchors
        };return plan
    }
}
