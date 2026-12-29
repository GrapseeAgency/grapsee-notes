package com.grapsee.notes
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.*
data class GeometryDiagramNode(val id:String,val title:String,val rect:GeometryRect,val shape:String="rounded-rectangle",val paint:AdvancedDiagramNodePaint?=null)
data class GeometryDiagramEdge(val id:String,val fromId:String,val toId:String,val style:String="curve",val arrow:String="end",val paint:AdvancedDiagramEdgePaint?=null)
data class GeometryDiagramGraph(val nodes:List<GeometryDiagramNode>,val edges:List<GeometryDiagramEdge>,val kind:String="mind-map",val rootId:String?=null){
    fun isValid(normalized:Boolean=false):Boolean{val ids=nodes.map{it.id}.toSet()
        return kind in DrawingDiagramLayout.kinds&&nodes.size in 1..128&&edges.size<=512&&ids.size==nodes.size&&(rootId==null||rootId in ids)&&nodes.all{n->n.id.length in 1..120&&n.paint?.isValid()!=false&&n.title.length<=500&&n.rect.valid()&&n.rect.width>0&&n.rect.height>0&&n.shape in DrawingDiagramLayout.shapes&&(!normalized||(n.rect.x in -2.0..3.0&&n.rect.y in -2.0..3.0&&n.rect.x+n.rect.width<=3&&n.rect.y+n.rect.height<=3))}&&edges.map{it.id}.distinct().size==edges.size&&edges.all{e->e.id.length in 1..120&&e.paint?.isValid()!=false&&e.fromId in ids&&e.toId in ids&&e.fromId!=e.toId&&e.style in DrawingDiagramLayout.styles&&e.arrow in setOf("none","start","end","both")}}
}
object DrawingDiagramCodec{
    fun graph(g:GeometryDiagramGraph):JSONObject{
        require(g.isValid(true)){"Invalid normalized diagram graph"}
        return JSONObject().put("kind",g.kind).apply{g.rootId?.let{put("rootId",it)}}.put("nodes",JSONArray().apply{g.nodes.forEach{n->put(JSONObject().put("id",n.id).put("title",n.title).put("shape",n.shape).apply{n.paint?.let{put("paint",it.json())}}.put("rect",JSONObject().put("x",n.rect.x).put("y",n.rect.y).put("width",n.rect.width).put("height",n.rect.height)))}}).put("edges",JSONArray().apply{g.edges.forEach{e->put(JSONObject().put("id",e.id).put("fromId",e.fromId).put("toId",e.toId).put("style",e.style).put("arrow",e.arrow).apply{e.paint?.let{put("paint",it.json())}})}})
    }
    fun graph(j:JSONObject):GeometryDiagramGraph{
        val n=j.getJSONArray("nodes");val e=j.getJSONArray("edges");require(n.length() in 1..128&&e.length()<=512){"Diagram graph limit exceeded"}
        val r=GeometryDiagramGraph((0 until n.length()).map{i->val a=n.getJSONObject(i);val v=a.getJSONObject("rect");GeometryDiagramNode(a.getString("id"),a.getString("title"),GeometryRect(v.getDouble("x"),v.getDouble("y"),v.getDouble("width"),v.getDouble("height")),a.getString("shape"),if(a.isNull("paint"))null else AdvancedDiagramNodePaint.decode(a.getJSONObject("paint")))},(0 until e.length()).map{i->val a=e.getJSONObject(i);GeometryDiagramEdge(a.getString("id"),a.getString("fromId"),a.getString("toId"),a.getString("style"),a.getString("arrow"),if(a.isNull("paint"))null else AdvancedDiagramEdgePaint.decode(a.getJSONObject("paint")))},j.getString("kind"),if(j.has("rootId")&&!j.isNull("rootId"))j.getString("rootId")else null)
        require(r.isValid(true)){"Invalid normalized diagram graph"};return r
    }
}
object DrawingDiagramLayout{
    val kinds=setOf("mind-map","flowchart","org-chart","concept-map","uml","timeline","process-flow","venn","fishbone","matrix")
    val shapes=setOf("rounded-rectangle","rectangle","ellipse","circle","ribbon","cloud","diamond")
    val styles=setOf("straight","curve","elbow","dashed","arrow")
    private fun validate(g:GeometryDiagramGraph){require(g.isValid()){"Invalid graph, missing endpoint, or diagram limit"}}
    private fun overlap(a:GeometryRect,b:GeometryRect)=a.x<b.x+b.width-1e-6&&a.x+a.width>b.x+1e-6&&a.y<b.y+b.height-1e-6&&a.y+a.height>b.y+1e-6
    /** Place one genuine new node in remaining bounded paper, not a new
     * global layout. The optimum nearest anchor lies on the preferred axis
     * or an obstacle/bounds edge; the sweep examines those finite candidates.
     * Already-arranged and even intentionally overlapping old nodes are left
     * untouched. No user node is resized or pushed out of bounds. */
    internal fun paperFreeBranchRect(old:List<GeometryDiagramNode>,size:GeometryRect,
        paper:GeometryRect,anchor:GeometryPoint,gap:Double):GeometryRect? {
        require(paper.valid()&&size.valid()&&anchor.valid()&&size.width>0&&size.height>0&&gap.isFinite()&&gap>=0)
        val lowX=paper.x;val highX=paper.x+paper.width-size.width
        val lowY=paper.y;val highY=paper.y+paper.height-size.height
        if(highX<lowX||highY<lowY)return null
        val preferredX=(anchor.x-size.width/2).coerceIn(lowX,highX)
        val preferredY=(anchor.y-size.height/2).coerceIn(lowY,highY)
        val obstacles=old.map{it.rect}
        val ys=(listOf(lowY,highY,preferredY)+obstacles.flatMap{listOf(it.y-gap-size.height,it.y+it.height+gap)})
            .filter{it in lowY..highY}.distinct().sorted()
        var best:GeometryRect?=null;var bestDistance=Double.POSITIVE_INFINITY
        val eps=1e-7
        for(y in ys){
            val blockers=obstacles.filter{y<it.y+it.height+gap-eps&&y+size.height>it.y-gap+eps}
            val xs=(listOf(lowX,highX,preferredX)+blockers.flatMap{listOf(it.x-gap-size.width,it.x+it.width+gap)})
                .filter{it in lowX..highX}.distinct().sorted()
            val dy=y-preferredY
            for(x in xs){
                val dx=x-preferredX;val distance=dx*dx+dy*dy
                if(distance>=bestDistance)continue
                if(blockers.any{x<it.x+it.width+gap-eps&&x+size.width>it.x-gap+eps})continue
                best=GeometryRect(x,y,size.width,size.height);bestDistance=distance
            }
        }
        return best
    }
    fun layout(graph:GeometryDiagramGraph,rect:GeometryRect,gap:Double=16.0):GeometryDiagramGraph{
        validate(graph);require(rect.valid()&&rect.width>0&&rect.height>0&&gap.isFinite()&&gap>=0){"Invalid diagram bounds"}
        val nodes=graph.nodes;val by=nodes.associateBy{it.id};val root=graph.rootId?:nodes.first().id;val positions=linkedMapOf<String,GeometryRect>()
        fun place(id:String,c:GeometryPoint){val r=by.getValue(id).rect;positions[id]=GeometryRect(c.x-r.width/2,c.y-r.height/2,r.width,r.height)}
        fun row(ids:List<String>,center:GeometryPoint,h:Boolean){if(ids.isEmpty())return;val sizes=ids.map{if(h)by.getValue(it).rect.width else by.getValue(it).rect.height}
            var at=(if(h)center.x else center.y)-(sizes.sum()+gap*(ids.size-1))/2
            ids.forEachIndexed{i,id->val pos=at+sizes[i]/2;place(id,if(h)GeometryPoint(pos,center.y)else GeometryPoint(center.x,pos));at+=sizes[i]+gap}}
        val outgoing=nodes.associate{n->n.id to graph.edges.filter{it.fromId==n.id}.map{it.toId}.distinct()}
        val undirected=nodes.associate{n->n.id to graph.edges.mapNotNull{e->when(n.id){e.fromId->e.toId;e.toId->e.fromId;else->null}}.distinct()}
        fun distances(start:String,undirect:Boolean):Map<String,Int>{
            val map=linkedMapOf(start to 0);val queue=java.util.ArrayDeque<String>();queue.add(start)
            while(queue.isNotEmpty()){val id=queue.removeFirst();(if(undirect)undirected else outgoing).getValue(id).forEach{if(it !in map){map[it]=map.getValue(id)+1;queue.add(it)}}};return map}
        fun levels():List<List<String>>{
            val indegree=nodes.associate{it.id to graph.edges.count{e->e.toId==it.id}}.toMutableMap();val depth=nodes.associate{it.id to 0}.toMutableMap();val queue=java.util.ArrayDeque<String>();nodes.filter{indegree.getValue(it.id)==0}.forEach{queue.add(it.id)}
            val seen=mutableSetOf<String>()
            while(queue.isNotEmpty()){val id=queue.removeFirst();seen.add(id);graph.edges.filter{it.fromId==id}.forEach{e->depth[e.toId]=max(depth.getValue(e.toId),depth.getValue(id)+1);indegree[e.toId]=indegree.getValue(e.toId)-1;if(indegree.getValue(e.toId)==0)queue.add(e.toId)}}
            if(seen.size!=nodes.size){var offset=0;val assigned=mutableSetOf<String>();for(start in listOf(root)+nodes.map{it.id})if(start !in assigned){val d=distances(start,true).filterKeys{it !in assigned};for((id,k)in d){depth[id]=offset+k;assigned.add(id)};offset+=1+(d.values.maxOrNull()?:0)}}
            return nodes.groupBy{depth.getValue(it.id)}.toSortedMap().values.map{g->g.map{it.id}}
        }
        fun layered(groups:List<List<String>>,h:Boolean){val extents=groups.map{ids->ids.maxOf{val r=by.getValue(it).rect;if(h)r.width else r.height}};var at=(if(h)rect.center.x else rect.center.y)-(extents.sum()+gap*(groups.size-1))/2
            groups.forEachIndexed{i,g->val c=at+extents[i]/2;row(g,if(h)GeometryPoint(c,rect.center.y)else GeometryPoint(rect.center.x,c),!h);at+=extents[i]+gap}}
        when(graph.kind){
            "flowchart","org-chart","uml"->layered(levels(),false)
            "process-flow"->layered(levels(),true)
            "timeline"->row(nodes.map{it.id},rect.center,true)
            "matrix"->{val cols=ceil(sqrt(nodes.size.toDouble()*rect.width/rect.height)).toInt().coerceIn(1,nodes.size);layered(nodes.map{it.id}.chunked(cols),false)}
            "mind-map"->{place(root,rect.center);val side=linkedMapOf<String,Int>();val depth=linkedMapOf<String,Int>();val q=java.util.ArrayDeque<String>()
                undirected.getValue(root).forEachIndexed{i,id->side[id]=if(i%2==0)1 else -1;depth[id]=1;q.add(id)}
                while(q.isNotEmpty()){val id=q.removeFirst();undirected.getValue(id).filter{it!=root&&it !in side}.forEach{c->side[c]=side.getValue(id);depth[c]=depth.getValue(id)+1;q.add(c)}}
                for(n in nodes)if(n.id!=root&&n.id !in side){side[n.id]=if(side.values.count{it==1}<=side.values.count{it==-1})1 else -1;depth[n.id]=1}
                for(s in listOf(-1,1)){val groups=nodes.filter{side[it.id]==s}.groupBy{depth.getValue(it.id)}.toSortedMap().values;var offset=by.getValue(root).rect.width/2+gap
                    for(g in groups){val w=g.maxOf{it.rect.width};row(g.map{it.id},GeometryPoint(rect.center.x+s*(offset+w/2),rect.center.y),false);offset+=w+gap}}}
            "concept-map"->{val d=distances(root,true);place(root,rect.center);val groups=nodes.filter{it.id!=root}.groupBy{d[it.id]?:((d.values.maxOrNull()?:0)+1)}.toSortedMap().values;val step=nodes.maxOf{hypot(it.rect.width,it.rect.height)}+gap
                groups.forEachIndexed{i,g->val radius=step*(i+1);for((j,n)in g.withIndex()){val a=2*PI*j/g.size-PI/2;place(n.id,rect.center+GeometryPoint(cos(a)*radius,sin(a)*radius))}}}
            "venn"->{require(nodes.size<=6){"Venn supports up to six sets"};if(nodes.size==1)place(root,rect.center)else{val radius=nodes.minOf{min(it.rect.width,it.rect.height)}*.29;nodes.forEachIndexed{i,n->val a=2*PI*i/nodes.size-PI/2;place(n.id,rect.center+GeometryPoint(radius*cos(a),radius*sin(a)))}}}
            "fishbone"->{val head=by.getValue(root).rect;place(root,GeometryPoint(rect.x+rect.width-head.width/2,rect.center.y));val others=nodes.filter{it.id!=root};val branch=undirected.getValue(root)
                val families=if(branch.isEmpty())others.map{listOf(it.id)}else{val owner=mutableMapOf<String,String>();val q=java.util.ArrayDeque<String>();for(id in branch){owner[id]=id;q.add(id)}
                    while(q.isNotEmpty()){val id=q.removeFirst();for(c in undirected.getValue(id))if(c!=root&&c !in owner){owner[c]=owner.getValue(id);q.add(c)}}
                    branch.map{b->others.filter{owner[it.id]==b}.map{it.id}}+others.filter{it.id !in owner}.map{listOf(it.id)}}
                if(families.isNotEmpty()){val step=(rect.width-head.width-gap)/families.size;families.forEachIndexed{i,ids->row(ids,GeometryPoint(rect.x+step*(i+.5),rect.center.y+(if(i%2==0)-1 else 1)*rect.height/4),false)}}}
        }
        require(positions.size==nodes.size){"Diagram layout did not place every node"};val result=nodes.map{it.copy(rect=positions.getValue(it.id))}
        require(result.all{n->val r=n.rect;r.x>=rect.x-1e-6&&r.y>=rect.y-1e-6&&r.x+r.width<=rect.x+rect.width+1e-6&&r.y+r.height<=rect.y+rect.height+1e-6}){"Nodes do not fit; increase canvas or reduce sizes"}
        if(graph.kind!="venn")require(result.indices.all{i->(i+1 until result.size).none{j->overlap(result[i].rect,result[j].rect)}}){"Nodes overlap; increase canvas or reduce sizes"}
        return graph.copy(nodes=result)
    }
    fun moveNode(graph:GeometryDiagramGraph,id:String,rect:GeometryRect):GeometryDiagramGraph{validate(graph);require(graph.nodes.any{it.id==id}&&rect.valid()&&rect.width>0&&rect.height>0){"Invalid diagram move"};return graph.copy(nodes=graph.nodes.map{if(it.id==id)it.copy(rect=rect)else it})}
    fun connect(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge):GeometryDiagramGraph{validate(graph);val r=graph.copy(edges=graph.edges+edge);validate(r);return r}
    fun removeNode(graph:GeometryDiagramGraph,id:String):GeometryDiagramGraph{validate(graph);require(graph.nodes.size>1&&graph.nodes.any{it.id==id}){"Cannot remove last or missing node"};return graph.copy(nodes=graph.nodes.filter{it.id!=id},edges=graph.edges.filter{it.fromId!=id&&it.toId!=id},rootId=graph.rootId?.takeIf{it!=id})}
    fun nodePath(node:GeometryDiagramNode,cornerRadius:Double?=null,radiusScale:Double=1.0):GeometryPath {
        require(radiusScale.isFinite()&&radiusScale>0)
        val radius=node.paint?.cornerRadius?.times(radiusScale)?:cornerRadius
        val r=node.rect
        require(r.valid()&&r.width>0&&r.height>0&&(radius==null||(radius.isFinite()&&radius>=0))){"Invalid node geometry"}
        if(node.shape=="ribbon"){
            fun p(x:Double,y:Double)=GeometryNode(GeometryPoint(r.x+r.width*x,r.y+r.height*y))
            return GeometryPath(listOf(p(0.0,0.0),p(1.0,0.0),p(.92,.5),p(1.0,1.0),p(0.0,1.0),p(.08,.5)))
        }
        return DrawingGeometry.shape(if(node.shape=="rounded-rectangle"&&radius==0.0)"rectangle" else node.shape,r,radius=radius?:0.0)
    }
    fun connector(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge,cornerRadius:Double?=null):GeometryPath{
        validate(graph);require(edge in graph.edges){"Connector is not in graph"}
        return validatedConnector(graph,edge,cornerRadius,1.0)
    }
    internal fun validatedConnector(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge,cornerRadius:Double?,radiusScale:Double):GeometryPath{
        val from=graph.nodes.first{it.id==edge.fromId};val to=graph.nodes.first{it.id==edge.toId}
        fun anchor(n:GeometryDiagramNode,toward:GeometryPoint):GeometryPoint {
            val c=n.rect.center;val d=toward-c;require(d.length()>1e-9){"Coincident centers"}
            val p=DrawingGeometry.flatten(nodePath(n,cornerRadius,radiusScale),.1)
            var best=Double.POSITIVE_INFINITY
            for(i in p.indices){val a=p[i];val v=p[(i+1)%p.size]-a;val den=d.cross(v);if(abs(den)<1e-9)continue
                val t=(a-c).cross(v)/den;val u=(a-c).cross(d)/den
                if(t>1e-9&&u in -1e-8..1.00000001)best=min(best,t)}
            require(best.isFinite()){"Cannot attach connector to node boundary"};return c+d*best
        }
        if(edge.style=="elbow"){
            val nominal = .12 * min(min(from.rect.width,from.rect.height),min(to.rect.width,to.rect.height))
            val dirs = listOf(GeometryPoint(1.0,0.0),GeometryPoint(-1.0,0.0),GeometryPoint(0.0,1.0),GeometryPoint(0.0,-1.0))
            // A straight unobstructed cardinal link is already globally shortest.
            if(from.rect.center.x==to.rect.center.x||from.rect.center.y==to.rect.center.y){
                val a=anchor(from,to.rect.center);val b=anchor(to,from.rect.center)
                if((b-a).dot(to.rect.center-from.rect.center)>1e-10&&graph.nodes.none{it.id!=from.id&&it.id!=to.id&&DiagramOrthogonalRouter.crosses(a,b,it.rect)})
                    return GeometryPath(listOf(GeometryNode(a),GeometryNode(b)),false)
            }
            for(pad in listOf(nominal,0.0)){
                val boxes=graph.nodes.map{n->val r=n.rect;GeometryRect(r.x-pad,r.y-pad,r.width+2*pad,r.height+2*pad)}
                fun ports(n:GeometryDiagramNode):List<DiagramOrthogonalRouter.Port>{
                    val index=graph.nodes.indexOf(n);val r=boxes[index];val c=n.rect.center
                    return dirs.mapIndexedNotNull{i,d->
                        val p=anchor(n,c+d);val q=when(i){0->GeometryPoint(r.x+r.width,c.y);1->GeometryPoint(r.x,c.y);2->GeometryPoint(c.x,r.y+r.height);else->GeometryPoint(c.x,r.y)}
                        if(boxes.indices.any{it!=index&&DiagramOrthogonalRouter.crosses(p,q,boxes[it])})null else DiagramOrthogonalRouter.Port(p,q,i/2)
                    }
                }
                DiagramOrthogonalRouter.route(ports(from),ports(to),boxes,nominal*2)?.let{
                    return GeometryPath(it.map{p->GeometryNode(p)},false)
                }
            }
            throw IllegalArgumentException("No clear orthogonal route between these node ports.")
        }
        val a=anchor(from,to.rect.center);val b=anchor(to,from.rect.center);require((a-b).length()>1e-9){"Touching nodes have no connector length"}
        val mid=(a+b)*.5;val h=abs(b.x-a.x)>=abs(b.y-a.y)
        return when(edge.style){"curve"->GeometryPath(listOf(GeometryNode(a,outgoing=if(h)GeometryPoint(mid.x,a.y)else GeometryPoint(a.x,mid.y)),GeometryNode(b,incoming=if(h)GeometryPoint(mid.x,b.y)else GeometryPoint(b.x,mid.y))),false)
            else->GeometryPath(listOf(GeometryNode(a),GeometryNode(b)),false)}
    }
    fun arrowheads(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge,size:Double=12.0,cornerRadius:Double?=null):List<GeometryPath>{
        require(size.isFinite()&&size>0){"Invalid arrow size"};return arrowheads(connector(graph,edge,cornerRadius),edge,size)
    }
    fun arrowheads(path:GeometryPath,edge:GeometryDiagramEdge,size:Double):List<GeometryPath>{
        require(size.isFinite()&&size>0);val p=DrawingGeometry.flatten(path,.1)
        fun arrow(tip:GeometryPoint,prev:GeometryPoint):GeometryPath{val d=tip-prev;val u=d*(1/d.length());val n=GeometryPoint(-u.y,u.x);val l=min(size,(p.last()-p.first()).length()*.35);return GeometryPath(listOf(GeometryNode(tip-u*l+n*(l*.45)),GeometryNode(tip),GeometryNode(tip-u*l-n*(l*.45))),false)}
        return buildList{if(edge.arrow=="start"||edge.arrow=="both")add(arrow(p.first(),p[1]));if(edge.arrow=="end"||edge.arrow=="both")add(arrow(p.last(),p[p.lastIndex-1]))}
    }
}
