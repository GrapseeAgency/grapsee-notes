import Foundation
public struct GeometryDiagramNode:Codable,Equatable,Sendable{
    public var id:String;public var title:String;public var rect:GeometryRect;public var shape:String;public var paint:AdvancedDiagramNodePaint?
    public init(id:String,title:String,rect:GeometryRect,shape:String="rounded-rectangle",paint:AdvancedDiagramNodePaint?=nil){self.paint=paint;self.id=id;self.title=title;self.rect=rect;self.shape=shape}
}
public struct GeometryDiagramEdge:Codable,Equatable,Sendable{
    public var id:String;public var fromId:String;public var toId:String;public var style:String;public var arrow:String;public var paint:AdvancedDiagramEdgePaint?
    public init(id:String,fromId:String,toId:String,style:String="curve",arrow:String="end",paint:AdvancedDiagramEdgePaint?=nil){self.paint=paint;self.id=id;self.fromId=fromId;self.toId=toId;self.style=style;self.arrow=arrow}
}
public struct GeometryDiagramGraph:Codable,Equatable,Sendable{
    public var nodes:[GeometryDiagramNode];public var edges:[GeometryDiagramEdge];public var kind:String;public var rootId:String?
    public init(nodes:[GeometryDiagramNode],edges:[GeometryDiagramEdge],kind:String="mind-map",rootId:String?=nil){self.nodes=nodes;self.edges=edges;self.kind=kind;self.rootId=rootId}
    public func isValid(normalized:Bool=false)->Bool{
        let ids=Set(nodes.map(\.id));guard DrawingDiagramLayout.kinds.contains(kind),(1...128).contains(nodes.count),edges.count<=512,ids.count==nodes.count,rootId==nil || ids.contains(rootId!),Set(edges.map(\.id)).count==edges.count else{return false}
        for n in nodes{let r=n.rect;guard n.paint?.isValid != false,(1...120).contains(n.id.utf16.count),n.title.utf16.count<=500,r.valid,r.width>0,r.height>0,DrawingDiagramLayout.shapes.contains(n.shape)else{return false};if normalized && (!(-2...3).contains(r.x) || !(-2...3).contains(r.y) || r.x+r.width>3 || r.y+r.height>3){return false}}
        for e in edges{guard e.paint?.isValid != false,(1...120).contains(e.id.utf16.count),ids.contains(e.fromId),ids.contains(e.toId),e.fromId != e.toId,DrawingDiagramLayout.styles.contains(e.style),["none","start","end","both"].contains(e.arrow)else{return false}};return true
    }
}
public enum DrawingDiagramLayout{
    public static let kinds:Set<String>=["mind-map","flowchart","org-chart","concept-map","uml","timeline","process-flow","venn","fishbone","matrix"]
    public static let shapes:Set<String>=["rounded-rectangle","rectangle","ellipse","circle","ribbon","cloud","diamond"]
    public static let styles:Set<String>=["straight","curve","elbow","dashed","arrow"]
    private static func validate(_ g:GeometryDiagramGraph)throws{guard g.isValid()else{throw DrawingGeometryError.invalid("Invalid graph, missing endpoint or diagram limit")}}
    private static func overlap(_ a:GeometryRect,_ b:GeometryRect)->Bool{a.x<b.x+b.width-1e-6 && a.x+a.width>b.x+1e-6 && a.y<b.y+b.height-1e-6 && a.y+a.height>b.y+1e-6}
    /// Find a bounded free position for just one new Paper node. Existing
    /// manually arranged/overlapping nodes remain exactly where they are.
    /// The nearest feasible top-left lies at the preferred axis/bounds or
    /// gap-expanded obstacle edges, so the deterministic sweep is finite.
    static func paperFreeBranchRect(old:[GeometryDiagramNode],size:GeometryRect,paper:GeometryRect,anchor:GeometryPoint,gap:Double)throws->GeometryRect?{
        guard paper.valid,paper.width>0,paper.height>0,size.valid,size.width>0,size.height>0,
            anchor.valid,gap.isFinite,gap>=0,old.allSatisfy({$0.rect.valid}) else{
            throw DrawingGeometryError.invalid("Invalid diagram branch geometry.")
        }
        let lowX=paper.x,highX=paper.x+paper.width-size.width
        let lowY=paper.y,highY=paper.y+paper.height-size.height
        guard highX>=lowX,highY>=lowY else{return nil}
        let preferredX=max(lowX,min(highX,anchor.x-size.width/2))
        let preferredY=max(lowY,min(highY,anchor.y-size.height/2))
        let obstacles=old.map(\.rect),eps=1e-7
        var yCandidates:Set<Double>=[lowY,highY,preferredY]
        for obstacle in obstacles{
            let above=obstacle.y-gap-size.height,below=obstacle.y+obstacle.height+gap
            if (lowY...highY).contains(above){yCandidates.insert(above)}
            if (lowY...highY).contains(below){yCandidates.insert(below)}
        }
        var best:GeometryRect?,bestDistance=Double.infinity
        // Ascending Y then X is the same deterministic tie break as Android.
        for y in yCandidates.sorted(){
            let dy=y-preferredY
            let blockers=obstacles.filter{y<$0.y+$0.height+gap-eps && y+size.height>$0.y-gap+eps}
            var xCandidates:Set<Double>=[lowX,highX,preferredX]
            for obstacle in blockers{
                let left=obstacle.x-gap-size.width,right=obstacle.x+obstacle.width+gap
                if (lowX...highX).contains(left){xCandidates.insert(left)}
                if (lowX...highX).contains(right){xCandidates.insert(right)}
            }
            for x in xCandidates.sorted(){
                let dx=x-preferredX,distance=dx*dx+dy*dy
                guard distance<bestDistance else{continue}
                guard !blockers.contains(where:{x<$0.x+$0.width+gap-eps && x+size.width>$0.x-gap+eps}) else{continue}
                best=GeometryRect(x:x,y:y,width:size.width,height:size.height);bestDistance=distance
            }
        }
        return best
    }
    public static func layout(graph:GeometryDiagramGraph,rect:GeometryRect,gap:Double=16)throws->GeometryDiagramGraph{
        try validate(graph);guard rect.valid,rect.width>0,rect.height>0,gap.isFinite,gap>=0 else{throw DrawingGeometryError.invalid("Invalid diagram bounds")}
        let nodes=graph.nodes,by=Dictionary(uniqueKeysWithValues:graph.nodes.map{($0.id,$0)}),root=graph.rootId ?? graph.nodes[0].id;var positions:[String:GeometryRect]=[:]
        func place(_ id:String,_ c:GeometryPoint){let r=by[id]!.rect;positions[id]=GeometryRect(x:c.x-r.width/2,y:c.y-r.height/2,width:r.width,height:r.height)}
        func row(_ ids:[String],_ center:GeometryPoint,_ h:Bool){if ids.isEmpty{return};let sizes=ids.map{h ? by[$0]!.rect.width:by[$0]!.rect.height};var at=(h ? center.x:center.y)-(sizes.reduce(0,+)+gap*Double(ids.count-1))/2
            for(i,id)in ids.enumerated(){let p=at+sizes[i]/2;place(id,h ? .init(x:p,y:center.y):.init(x:center.x,y:p));at+=sizes[i]+gap}}
        func unique(_ values:[String])->[String]{var seen=Set<String>();return values.filter{seen.insert($0).inserted}}
        let outgoing=Dictionary(uniqueKeysWithValues:nodes.map{n in(n.id,unique(graph.edges.filter{$0.fromId==n.id}.map(\.toId)))})
        let undirected=Dictionary(uniqueKeysWithValues:nodes.map{n in(n.id,unique(graph.edges.compactMap{e in if e.fromId==n.id{return e.toId};if e.toId==n.id{return e.fromId};return nil}))})
        func distances(_ start:String,_ undirect:Bool)->[String:Int]{var map=[start:0],queue=[start],cursor=0
            while cursor<queue.count{let id=queue[cursor];cursor+=1;for v in (undirect ? undirected:outgoing)[id]! where map[v]==nil{map[v]=map[id]!+1;queue.append(v)}};return map}
        func levels()->[[String]]{
            var indegree=Dictionary(uniqueKeysWithValues:nodes.map{n in(n.id,graph.edges.filter{$0.toId==n.id}.count)}),depth=Dictionary(uniqueKeysWithValues:nodes.map{($0.id,0)})
            var queue=nodes.filter{indegree[$0.id]==0}.map(\.id),cursor=0,seen=Set<String>()
            while cursor<queue.count{let id=queue[cursor];cursor+=1;seen.insert(id);for e in graph.edges where e.fromId==id{depth[e.toId]=max(depth[e.toId]!,depth[id]!+1);indegree[e.toId]!-=1;if indegree[e.toId]==0{queue.append(e.toId)}}}
            if seen.count != nodes.count{var offset=0,assigned=Set<String>();for start in [root]+nodes.map(\.id) where !assigned.contains(start){let d=distances(start,true).filter{!assigned.contains($0.key)};for(id,k)in d{depth[id]=offset+k;assigned.insert(id)};offset+=1+(d.values.max() ?? 0)}}
            let groups=Dictionary(grouping:nodes,by:{depth[$0.id]!});return groups.keys.sorted().map{groups[$0]!.map(\.id)}
        }
        func layered(_ groups:[[String]],_ h:Bool){let extents=groups.map{ids in ids.map{h ? by[$0]!.rect.width:by[$0]!.rect.height}.max()!};var at=(h ? rect.center.x:rect.center.y)-(extents.reduce(0,+)+gap*Double(groups.count-1))/2
            for(i,g)in groups.enumerated(){let c=at+extents[i]/2;row(g,h ? .init(x:c,y:rect.center.y):.init(x:rect.center.x,y:c),!h);at+=extents[i]+gap}}
        switch graph.kind{
        case "flowchart","org-chart","uml":layered(levels(),false)
        case "process-flow":layered(levels(),true)
        case "timeline":row(nodes.map(\.id),rect.center,true)
        case "matrix":
            let columns=Int(min(Double(nodes.count),max(1,ceil(sqrt(Double(nodes.count)*rect.width/rect.height)))));let groups=stride(from:0,to:nodes.count,by:columns).map{i in Array(nodes[i..<min(i+columns,nodes.count)]).map(\.id)};layered(groups,false)
        case "mind-map":
            place(root,rect.center);var side:[String:Int]=[:],depth:[String:Int]=[:],q:[String]=[],cursor=0
            for(i,id)in undirected[root]!.enumerated(){side[id]=i%2==0 ? 1:-1;depth[id]=1;q.append(id)}
            while cursor<q.count{let id=q[cursor];cursor+=1;for c in undirected[id]! where c != root && side[c]==nil{side[c]=side[id];depth[c]=depth[id]!+1;q.append(c)}}
            for n in nodes where n.id != root && side[n.id]==nil{side[n.id]=side.values.filter{$0==1}.count<=side.values.filter{$0 == -1}.count ? 1:-1;depth[n.id]=1}
            for s in [-1,1]{let groups=Dictionary(grouping:nodes.filter{side[$0.id]==s},by:{depth[$0.id]!});var offset=by[root]!.rect.width/2+gap
                for k in groups.keys.sorted(){let g=groups[k]!,w=g.map{$0.rect.width}.max()!;row(g.map(\.id),.init(x:rect.center.x+Double(s)*(offset+w/2),y:rect.center.y),false);offset+=w+gap}}
        case "concept-map":
            let d=distances(root,true);place(root,rect.center);let maxDepth=(d.values.max() ?? 0)+1,groups=Dictionary(grouping:nodes.filter{$0.id != root},by:{d[$0.id] ?? maxDepth}),step=nodes.map{hypot($0.rect.width,$0.rect.height)}.max()!+gap
            for(i,k)in groups.keys.sorted().enumerated(){let g=groups[k]!,r=step*Double(i+1);for(j,n)in g.enumerated(){let a=2*Double.pi*Double(j)/Double(g.count)-Double.pi/2;place(n.id,rect.center+GeometryPoint(x:cos(a)*r,y:sin(a)*r))}}
        case "venn":
            guard nodes.count<=6 else{throw DrawingGeometryError.invalid("Venn supports up to six sets")};if nodes.count==1{place(root,rect.center)}else{let r=nodes.map{min($0.rect.width,$0.rect.height)}.min()!*0.29;for(i,n)in nodes.enumerated(){let a=2*Double.pi*Double(i)/Double(nodes.count)-Double.pi/2;place(n.id,rect.center+GeometryPoint(x:r*cos(a),y:r*sin(a)))}}
        case "fishbone":
            let head=by[root]!.rect;place(root,.init(x:rect.x+rect.width-head.width/2,y:rect.center.y));let others=nodes.filter{$0.id != root},branch=undirected[root]!
            let families:[[String]]
            if branch.isEmpty{families=others.map{[$0.id]}}else{var owner:[String:String]=[:],q:[String]=[],cursor=0;for id in branch{owner[id]=id;q.append(id)}
                while cursor<q.count{let id=q[cursor];cursor+=1;for c in undirected[id]! where c != root && owner[c]==nil{owner[c]=owner[id];q.append(c)}}
                families=branch.map{b in others.filter{owner[$0.id]==b}.map(\.id)}+others.filter{owner[$0.id]==nil}.map{[$0.id]}}
            if !families.isEmpty{let step=(rect.width-head.width-gap)/Double(families.count);for(i,ids)in families.enumerated(){row(ids,.init(x:rect.x+step*(Double(i)+0.5),y:rect.center.y+(i%2==0 ? -1:1)*rect.height/4),false)}}
        default:throw DrawingGeometryError.invalid("Unknown diagram layout")}
        guard positions.count==nodes.count else{throw DrawingGeometryError.invalid("Diagram layout did not place every node")}
        let result=nodes.map{n->GeometryDiagramNode in var node=n;node.rect=positions[n.id]!;return node}
        guard result.allSatisfy({n in let r=n.rect;return r.x>=rect.x-1e-6 && r.y>=rect.y-1e-6 && r.x+r.width<=rect.x+rect.width+1e-6 && r.y+r.height<=rect.y+rect.height+1e-6})else{throw DrawingGeometryError.invalid("Nodes do not fit; increase canvas or reduce sizes")}
        if graph.kind != "venn"{for i in result.indices{for j in i+1..<result.count{if overlap(result[i].rect,result[j].rect){throw DrawingGeometryError.invalid("Nodes overlap; increase canvas or reduce sizes")}}}}
        var r=graph;r.nodes=result;return r
    }
    public static func moveNode(graph:GeometryDiagramGraph,id:String,rect:GeometryRect)throws->GeometryDiagramGraph{try validate(graph);guard graph.nodes.contains(where:{$0.id==id}),rect.valid,rect.width>0,rect.height>0 else{throw DrawingGeometryError.invalid("Invalid diagram move")};var r=graph;r.nodes=graph.nodes.map{n in var v=n;if v.id==id{v.rect=rect};return v};return r}
    public static func connect(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge)throws->GeometryDiagramGraph{try validate(graph);var r=graph;r.edges.append(edge);try validate(r);return r}
    public static func removeNode(graph:GeometryDiagramGraph,id:String)throws->GeometryDiagramGraph{try validate(graph);guard graph.nodes.count>1,graph.nodes.contains(where:{$0.id==id})else{throw DrawingGeometryError.invalid("Cannot remove last or missing node")};var r=graph;r.nodes.removeAll{$0.id==id};r.edges.removeAll{$0.fromId==id || $0.toId==id};if r.rootId==id{r.rootId=nil};return r}
    public static func nodePath(node:GeometryDiagramNode,cornerRadius:Double?=nil,radiusScale:Double=1)throws->GeometryPath {
        let radius=node.paint?.cornerRadius.map{$0*radiusScale} ?? cornerRadius
        let r=node.rect;guard radiusScale.isFinite,radiusScale>0,r.valid,r.width>0,r.height>0,radius.map({$0.isFinite && $0>=0}) ?? true else{throw DrawingGeometryError.invalid("Invalid node geometry")}
        if node.shape=="ribbon" {
            func p(_ x:Double,_ y:Double)->GeometryNode{.init(point:.init(x:r.x+r.width*x,y:r.y+r.height*y))}
            return .init(nodes:[p(0,0),p(1,0),p(0.92,0.5),p(1,1),p(0,1),p(0.08,0.5)])
        }
        return try DrawingGeometry.shape(id:node.shape=="rounded-rectangle" && radius==0 ? "rectangle":node.shape,rect:r,radius:radius ?? 0)
    }
    public static func connector(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge,cornerRadius:Double?=nil)throws->GeometryPath{
        try validate(graph);guard graph.edges.contains(edge)else{throw DrawingGeometryError.invalid("Connector is not in graph")}
        return try validatedConnector(graph:graph,edge:edge,cornerRadius:cornerRadius,radiusScale:1)
    }
    fileprivate static func validatedConnector(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge,cornerRadius:Double?,radiusScale:Double)throws->GeometryPath{
        let from=graph.nodes.first{$0.id==edge.fromId}!,to=graph.nodes.first{$0.id==edge.toId}!
        func anchor(_ n:GeometryDiagramNode,_ toward:GeometryPoint)throws->GeometryPoint{
            let c=n.rect.center,d=toward-c;guard d.length>1e-9 else{throw DrawingGeometryError.invalid("Coincident centers")}
            let p=try DrawingGeometry.flatten(path:nodePath(node:n,cornerRadius:cornerRadius,radiusScale:radiusScale),tolerance:0.1);var best=Double.infinity
            for i in p.indices{let a=p[i],v=p[(i+1)%p.count]-a,den=d.cross(v);if abs(den)<1e-9{continue}
                let t=(a-c).cross(v)/den,u=(a-c).cross(d)/den
                if t>1e-9 && (-1e-8...1.00000001).contains(u){best=min(best,t)}}
            guard best.isFinite else{throw DrawingGeometryError.invalid("Cannot attach connector to node boundary")};return c+d*best
        }
        if edge.style=="elbow"{
            let nominal=0.12*min(min(from.rect.width,from.rect.height),min(to.rect.width,to.rect.height))
            let dirs=[GeometryPoint(x:1,y:0),GeometryPoint(x:-1,y:0),GeometryPoint(x:0,y:1),GeometryPoint(x:0,y:-1)]
            if from.rect.center.x==to.rect.center.x || from.rect.center.y==to.rect.center.y{
                let a=try anchor(from,to.rect.center),b=try anchor(to,from.rect.center)
                if (b-a).dot(to.rect.center-from.rect.center)>1e-10 && !graph.nodes.contains(where:{$0.id != from.id && $0.id != to.id && DiagramOrthogonalRouter.crosses(a,b,$0.rect)}){
                    return .init(nodes:[.init(point:a),.init(point:b)],closed:false)
                }
            }
            for pad in [nominal,0]{
                let boxes=graph.nodes.map{n->GeometryRect in let r=n.rect;return .init(x:r.x-pad,y:r.y-pad,width:r.width+2*pad,height:r.height+2*pad)}
                func ports(_ n:GeometryDiagramNode)throws->[DiagramOrthogonalRouter.Port]{
                    let index=graph.nodes.firstIndex(where:{$0.id==n.id})!,r=boxes[index],c=n.rect.center
                    return try dirs.enumerated().compactMap{i,d in
                        let p=try anchor(n,c+d),q:GeometryPoint
                        switch i{case 0:q = .init(x:r.x+r.width,y:c.y);case 1:q = .init(x:r.x,y:c.y);case 2:q = .init(x:c.x,y:r.y+r.height);default:q = .init(x:c.x,y:r.y)}
                        if boxes.indices.contains(where:{$0 != index && DiagramOrthogonalRouter.crosses(p,q,boxes[$0])}){return nil}
                        return .init(point:p,lead:q,axis:i/2)
                    }
                }
                if let result=try DiagramOrthogonalRouter.route(from:ports(from),to:ports(to),boxes:boxes,bend:nominal*2){return .init(nodes:result.map{.init(point:$0)},closed:false)}
            }
            throw DrawingGeometryError.invalid("No clear orthogonal route between these node ports")
        }
        let a=try anchor(from,to.rect.center),b=try anchor(to,from.rect.center);guard (a-b).length>1e-9 else{throw DrawingGeometryError.invalid("Touching nodes have no connector length")}
        let mid=(a+b)*0.5,h=abs(b.x-a.x)>=abs(b.y-a.y)
        switch edge.style{case "curve":return .init(nodes:[.init(point:a,outgoing:h ? .init(x:mid.x,y:a.y):.init(x:a.x,y:mid.y)),.init(point:b,incoming:h ? .init(x:mid.x,y:b.y):.init(x:b.x,y:mid.y))],closed:false)
        default:return .init(nodes:[.init(point:a),.init(point:b)],closed:false)}
    }
    public static func arrowheads(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge,size:Double=12,cornerRadius:Double?=nil)throws->[GeometryPath]{
        guard size.isFinite,size>0 else{throw DrawingGeometryError.invalid("Invalid arrow size")};return try arrowheads(path:connector(graph:graph,edge:edge,cornerRadius:cornerRadius),edge:edge,size:size)
    }
    public static func arrowheads(path:GeometryPath,edge:GeometryDiagramEdge,size:Double)throws->[GeometryPath]{
        guard size.isFinite,size>0 else{throw DrawingGeometryError.invalid("Invalid arrow size")};let p=try DrawingGeometry.flatten(path:path,tolerance:0.1)
        func arrow(_ tip:GeometryPoint,_ prev:GeometryPoint)->GeometryPath{let d=tip-prev,u=d*(1/d.length),n=GeometryPoint(x:-u.y,y:u.x),l=min(size,(p.last!-p[0]).length*0.35);return .init(nodes:[.init(point:tip-u*l+n*(l*0.45)),.init(point:tip),.init(point:tip-u*l-n*(l*0.45))],closed:false)}
        var r:[GeometryPath]=[];if edge.arrow=="start" || edge.arrow=="both"{r.append(arrow(p[0],p[1]))};if edge.arrow=="end" || edge.arrow=="both"{r.append(arrow(p.last!,p[p.count-2]))};return r
    }
}


// Rectilinear shortest path in physical document coordinates. Four shape ports
// per endpoint, conservative node envelopes, deterministic length+bend cost.
// Edge masks are built by rectangle difference updates (bounded to 128 nodes).
enum DiagramOrthogonalRouter {
    struct Port { let point: GeometryPoint; let lead: GeometryPoint; let axis: Int }
    private struct Step {let state:Int;let cost:Double
        func precedes(_ b:Self)->Bool {cost < b.cost || (cost == b.cost && state < b.state)}
    }
    private static let eps = 1e-10
    static func route(from: [Port], to: [Port], boxes:[GeometryRect], bend:Double) -> [GeometryPoint]? {
        guard !from.isEmpty && !to.isEmpty else{return nil}
        let ports=from+to
        let xs=Set(ports.map{$0.lead.x}+boxes.flatMap{[$0.x,$0.x+$0.width]}).sorted()
        let ys=Set(ports.map{$0.lead.y}+boxes.flatMap{[$0.y,$0.y+$0.height]}).sorted()
        let nx=xs.count,ny=ys.count,n=nx*ny,stride=nx+1
        guard n<=72000 else{return nil}
        let ix=Dictionary(uniqueKeysWithValues:xs.enumerated().map{($0.element,$0.offset)})
        let iy=Dictionary(uniqueKeysWithValues:ys.enumerated().map{($0.element,$0.offset)})
        func cell(_ p:GeometryPoint)->Int{iy[p.y]!*nx+ix[p.x]!}
        var h=[Int](repeating:0,count:stride*(ny+1)),v=h
        func block(_ d:inout[Int],_ x0:Int,_ y0:Int,_ x1:Int,_ y1:Int){
            guard x0<x1 && y0<y1 else{return}
            d[y0*stride+x0]+=1;d[y0*stride+x1]-=1;d[y1*stride+x0]-=1;d[y1*stride+x1]+=1
        }
        for r in boxes{
            let l=ix[r.x]!,t=iy[r.y]!,rr=ix[r.x+r.width]!,b=iy[r.y+r.height]!
            block(&h,l,t+1,rr,b);block(&v,l+1,t,rr,b)
        }
        func prefix(_ d:inout[Int]){for y in ys.indices {var row=0;for x in xs.indices {
            let i=y*stride+x;row+=d[i];d[i]=row + (y>0 ? d[i-stride]:0)
        }}}
        prefix(&h);prefix(&v)
        var costs=[Double](repeating:.infinity,count:n*2),prev=[Int](repeating:-1,count:n*2),heap=[Step]()
        func push(_ e:Step){var i=heap.count;heap.append(e);while i>0{let p=(i-1)/2;if !e.precedes(heap[p]){break};heap[i]=heap[p];i=p};heap[i]=e}
        func pop()->Step{let first=heap[0],tail=heap.removeLast();if !heap.isEmpty{var i=0
            while 2*i+1<heap.count{var c=2*i+1;if c+1<heap.count && heap[c+1].precedes(heap[c]){c+=1};if !heap[c].precedes(tail){break};heap[i]=heap[c];i=c};heap[i]=tail};return first}
        for (i,p) in from.enumerated(){let s=cell(p.lead)*2+p.axis,cost=(p.point-p.lead).length
            if cost<costs[s]{costs[s]=cost;prev[s] = -2-i;push(.init(state:s,cost:cost))}}
        let targets=Dictionary(grouping:to.indices,by:{cell(to[$0].lead)})
        var best=Double.infinity,last = -1,target = -1
        while !heap.isEmpty {
            let item=pop(),s=item.state,cost=item.cost
            if cost != costs[s]{continue};if cost>best+eps{break}
            let c=s/2,axis=s%2,x=c%nx,y=c/nx,k=y*stride+x
            for i in targets[c] ?? []{let p=to[i],total=cost+(p.point-p.lead).length+(axis==p.axis ? 0:bend)
                if total<best-eps{best=total;last=s;target=i}}
            func go(_ next:Int,_ a:Int,_ d:Double){let t=next*2+a,newCost=cost+d+(axis==a ? 0:bend)
                if newCost<costs[t]-eps{costs[t]=newCost;prev[t]=s;push(.init(state:t,cost:newCost))}}
            if x>0 && h[k-1]==0{go(c-1,0,xs[x]-xs[x-1])}
            if x+1<nx && h[k]==0{go(c+1,0,xs[x+1]-xs[x])}
            if y>0 && v[k-stride]==0{go(c-nx,1,ys[y]-ys[y-1])}
            if y+1<ny && v[k]==0{go(c+nx,1,ys[y+1]-ys[y])}
        }
        guard last>=0 else{return nil}
        var reverse=[to[target].point],s=last
        while s>=0{let c=s/2;reverse.append(.init(x:xs[c%nx],y:ys[c/nx]));s=prev[s]}
        reverse.append(from[-s-2].point)
        var out:[GeometryPoint]=[]
        for p in reverse.reversed(){if out.last==p{continue}
            if out.count>=2 {let a=out[out.count-2],b=out[out.count-1];if (a.x==b.x && b.x==p.x) || (a.y==b.y && b.y==p.y){out.removeLast()}}
            out.append(p)
        }
        return out.count>=2 ? out:nil
    }
    static func crosses(_ a:GeometryPoint,_ b:GeometryPoint,_ r:GeometryRect)->Bool {
        if a.x==b.x{return a.x>r.x+eps && a.x<r.x+r.width-eps && max(min(a.y,b.y),r.y)<min(max(a.y,b.y),r.y+r.height)-eps}
        return a.y>r.y+eps && a.y<r.y+r.height-eps && max(min(a.x,b.x),r.x)<min(max(a.x,b.x),r.x+r.width)-eps
    }
}

/// Bounded route geometry cache shared by repeated native displays/exports.
/// No text/paint data retained. Width/height + exact shape, port and edge inputs
/// are compared rather than trusting an integer digest to identify geometry.
public final class DiagramRouteCache:@unchecked Sendable {
    public final class Plan:Sendable {public let paths:[GeometryPath?];fileprivate init(_ paths:[GeometryPath?]){self.paths=paths}}
    private struct NodeKey:Equatable{let id:String;let rect:GeometryRect;let shape:String;let radius:Double}
    private struct EdgeKey:Equatable{let id:String;let from:String;let to:String;let style:String}
    private struct Key:Equatable{let nodes:[NodeKey];let edges:[EdgeKey];let width:Int;let height:Int;let radius:Double}
    private struct Entry{let key:Key;let plan:Plan;let anchors:Int}
    private let capacity:Int,anchorBudget:Int,lock=NSLock()
    private var entries=[Entry](),retained=0
    public init(capacity:Int=3,anchorBudget:Int=8192){self.capacity=min(16,max(1,capacity));self.anchorBudget=min(65536,max(1,anchorBudget))}
    private func take(_ key:Key)->Plan?{guard let at=entries.firstIndex(where:{$0.key==key})else{return nil};let e=entries.remove(at:at);entries.append(e);return e.plan}
    public func resolve(graph:GeometryDiagramGraph,width:Int,height:Int,radius:Double,radiusScale:Double=1)->Plan{
        guard graph.isValid(),width>0,height>0,radius.isFinite,radius>=0,radiusScale.isFinite,radiusScale>0 else{return Plan(Array(repeating:nil,count:graph.edges.count))}
        let key=Key(nodes:graph.nodes.map{.init(id:$0.id,rect:$0.rect,shape:$0.shape,radius:$0.paint?.cornerRadius.map{$0*radiusScale} ?? radius)},edges:graph.edges.map{.init(id:$0.id,from:$0.fromId,to:$0.toId,style:$0.style)},width:width,height:height,radius:radius)
        lock.lock();let cached=take(key);lock.unlock();if let cached{return cached}
        let plan=Plan(graph.edges.map{try? DrawingDiagramLayout.validatedConnector(graph:graph,edge:$0,cornerRadius:radius,radiusScale:radiusScale)})
        let n=plan.paths.reduce(0){$0+($1?.nodes.count ?? 0)}
        guard n<=anchorBudget,graph.nodes.count<=128,graph.edges.count<=512 else{return plan}
        lock.lock();defer{lock.unlock()};if let cached=take(key){return cached}
        while !entries.isEmpty && (entries.count>=capacity || retained+n>anchorBudget){retained-=entries.removeFirst().anchors}
        entries.append(.init(key:key,plan:plan,anchors:n));retained+=n;return plan
    }
}

/// Immutable, title-free shape and stroked-path hit regions, built off the touch thread.
/// Arrow wings are solid; dashed shafts use phase-continuous arc length and round caps.
public struct DiagramHitMap:Sendable {
    private struct Ink:Sendable{
        let id:String,points:[GeometryPoint],half:Double,on:Double,gap:Double
        let minX:Double,maxX:Double,minY:Double,maxY:Double
        init(_ id:String,_ points:[GeometryPoint],_ half:Double,_ on:Double=0,_ gap:Double=0){
            self.id=id;self.points=points;self.half=half;self.on=on;self.gap=gap
            minX=points.map(\.x).min()!;maxX=points.map(\.x).max()!;minY=points.map(\.y).min()!;maxY=points.map(\.y).max()!
        }
        func near(_ p:GeometryPoint,_ r:Double)->Bool{p.x>=minX-r && p.x<=maxX+r && p.y>=minY-r && p.y<=maxY+r}
        func inside(_ p:GeometryPoint)->Bool{
            guard near(p,half)else{return false};var fill=false
            for i in points.indices{let a=points[i],b=points[(i+1)%points.count],v=b-a
                let t=v.dot(v)>1e-18 ? max(0,min(1,(p-a).dot(v)/v.dot(v))):0
                if (p-(a+v*t)).length<=half{return true}
                if (a.y>p.y) != (b.y>p.y) && p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x{fill.toggle()}
            };return fill
        }
        func distance(_ p:GeometryPoint,_ slop:Double)->Double{
            guard near(p,half+slop)else{return .infinity};var best=Double.infinity,at=0.0
            for i in 1..<points.count{
                let a=points[i-1],delta=points[i]-a,len=delta.length;guard len>1e-9 else{continue}
                let unit=delta*(1/len),t=max(0,min(len,(p-a).dot(unit)))
                if on<=0{best=min(best,(p-(a+unit*t)).length)}
                else{let period=on+gap,center=floor((at+t)/period)
                    for d in -1...1{let start=(center+Double(d))*period-at,lo=max(0,start),hi=min(len,start+on)
                        if start+at >= -1e-8,hi>=lo{best=min(best,(p-(a+unit*max(lo,min(hi,t)))).length)}}}
                at+=len
            };return max(0,best-half)
        }
    }
    private let nodes:[Ink],edges:[Ink],routes:[String:GeometryPath]
    public func path(for edgeID:String)->GeometryPath?{routes[edgeID]}
    fileprivate init(cache:DiagramRouteCache,graph g:GeometryDiagramGraph,width:Int,height:Int,base:AdvancedDiagramStyle,scale:Double){
        guard g.isValid(),base.isValid,width>0,height>0,scale.isFinite,scale>0 else{nodes=[];edges=[];routes=[:];return}
        var nInk=[Ink](),eInk=[Ink](),geometry=[String:GeometryPath]();let r=base.cornerRadius*scale,routes=cache.resolve(graph:g,width:width,height:height,radius:r,radiusScale:scale)
        for n in g.nodes{let s=n.paint?.resolve(base) ?? base;guard s.opacity>0,
            let p=try? DrawingGeometry.flatten(path:DrawingDiagramLayout.nodePath(node:n,cornerRadius:r,radiusScale:scale),tolerance:0.15),p.count>=3 else{continue}
            nInk.append(.init(n.id,p,max(0.5,s.strokeWidth*scale)/2))}
        for (i,e) in g.edges.enumerated(){let s=e.paint?.resolve(base) ?? base;guard let path=routes.paths[i],s.opacity>0,
            let p=try? DrawingGeometry.flatten(path:path,tolerance:0.15),p.count>=2 else{continue}
            geometry[e.id]=path;let half=max(0.5,s.connectorWidth*scale)/2
            eInk.append(.init(e.id,p,half,e.style=="dashed" ? max(2,6*scale):0,max(2,4*scale)))
            for a in (try? DrawingDiagramLayout.arrowheads(path:path,edge:e,size:max(6,12*scale))) ?? []{eInk.append(.init(e.id,a.nodes.map(\.point),half))}
        };nodes=nInk;edges=eInk;self.routes=geometry
    }
    public func nodeAt(_ point:GeometryPoint)->String?{point.valid ? nodes.reversed().first{$0.inside(point)}?.id:nil}
    public func connectorAt(_ point:GeometryPoint,hitSlop:Double=8)->String?{
        guard point.valid,hitSlop.isFinite,hitSlop>=0 else{return nil}
        var best=Double.infinity,id:String?=nil
        for e in edges.reversed(){let d=e.distance(point,hitSlop);if d<=hitSlop,d<best-1e-8{best=d;id=e.id;if d==0{return id}}};return id
    }
}
extension DiagramRouteCache {
    public func prepareHitMap(graph:GeometryDiagramGraph,width:Int,height:Int,base:AdvancedDiagramStyle,radiusScale:Double=1)->DiagramHitMap{
        .init(cache:self,graph:graph,width:width,height:height,base:base,scale:radiusScale)
    }
    public func hitConnector(graph:GeometryDiagramGraph,width:Int,height:Int,point:GeometryPoint,base:AdvancedDiagramStyle,radiusScale:Double=1,hitSlop:Double=8)->String?{
        prepareHitMap(graph:graph,width:width,height:height,base:base,radiusScale:radiusScale).connectorAt(point,hitSlop:hitSlop)
    }
}
