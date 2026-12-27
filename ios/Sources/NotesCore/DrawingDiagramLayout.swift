import Foundation
public struct GeometryDiagramNode:Codable,Equatable,Sendable{
    public var id:String;public var title:String;public var rect:GeometryRect;public var shape:String
    public init(id:String,title:String,rect:GeometryRect,shape:String="rounded-rectangle"){self.id=id;self.title=title;self.rect=rect;self.shape=shape}
}
public struct GeometryDiagramEdge:Codable,Equatable,Sendable{
    public var id:String;public var fromId:String;public var toId:String;public var style:String;public var arrow:String
    public init(id:String,fromId:String,toId:String,style:String="curve",arrow:String="end"){self.id=id;self.fromId=fromId;self.toId=toId;self.style=style;self.arrow=arrow}
}
public struct GeometryDiagramGraph:Codable,Equatable,Sendable{
    public var nodes:[GeometryDiagramNode];public var edges:[GeometryDiagramEdge];public var kind:String;public var rootId:String?
    public init(nodes:[GeometryDiagramNode],edges:[GeometryDiagramEdge],kind:String="mind-map",rootId:String?=nil){self.nodes=nodes;self.edges=edges;self.kind=kind;self.rootId=rootId}
    public func isValid(normalized:Bool=false)->Bool{
        let ids=Set(nodes.map(\.id));guard DrawingDiagramLayout.kinds.contains(kind),(1...128).contains(nodes.count),edges.count<=512,ids.count==nodes.count,rootId==nil || ids.contains(rootId!),Set(edges.map(\.id)).count==edges.count else{return false}
        for n in nodes{let r=n.rect;guard (1...120).contains(n.id.utf16.count),n.title.utf16.count<=500,r.valid,r.width>0,r.height>0,DrawingDiagramLayout.shapes.contains(n.shape)else{return false};if normalized && (!(-2...3).contains(r.x) || !(-2...3).contains(r.y) || r.x+r.width>3 || r.y+r.height>3){return false}}
        for e in edges{guard (1...120).contains(e.id.utf16.count),ids.contains(e.fromId),ids.contains(e.toId),e.fromId != e.toId,DrawingDiagramLayout.styles.contains(e.style),["none","start","end","both"].contains(e.arrow)else{return false}};return true
    }
}
public enum DrawingDiagramLayout{
    public static let kinds:Set<String>=["mind-map","flowchart","org-chart","concept-map","uml","timeline","process-flow","venn","fishbone","matrix"]
    public static let shapes:Set<String>=["rounded-rectangle","rectangle","ellipse","circle","ribbon","cloud","diamond"]
    public static let styles:Set<String>=["straight","curve","elbow","dashed","arrow"]
    private static func validate(_ g:GeometryDiagramGraph)throws{guard g.isValid()else{throw DrawingGeometryError.invalid("Invalid graph, missing endpoint or diagram limit")}}
    private static func overlap(_ a:GeometryRect,_ b:GeometryRect)->Bool{a.x<b.x+b.width-1e-6 && a.x+a.width>b.x+1e-6 && a.y<b.y+b.height-1e-6 && a.y+a.height>b.y+1e-6}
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
    public static func nodePath(node:GeometryDiagramNode,cornerRadius:Double?=nil)throws->GeometryPath {
        let r=node.rect;guard r.valid,r.width>0,r.height>0,cornerRadius.map{$0.isFinite && $0>=0} ?? true else{throw DrawingGeometryError.invalid("Invalid node geometry")}
        if node.shape=="ribbon" {
            func p(_ x:Double,_ y:Double)->GeometryNode{.init(point:.init(x:r.x+r.width*x,y:r.y+r.height*y))}
            return .init(nodes:[p(0,0),p(1,0),p(0.92,0.5),p(1,1),p(0,1),p(0.08,0.5)])
        }
        return try DrawingGeometry.shape(id:node.shape=="rounded-rectangle" && cornerRadius==0 ? "rectangle":node.shape,rect:r,radius:cornerRadius ?? 0)
    }
    public static func connector(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge,cornerRadius:Double?=nil)throws->GeometryPath{
        try validate(graph);guard graph.edges.contains(edge)else{throw DrawingGeometryError.invalid("Connector is not in graph")}
        let from=graph.nodes.first{$0.id==edge.fromId}!,to=graph.nodes.first{$0.id==edge.toId}!
        func anchor(_ n:GeometryDiagramNode,_ toward:GeometryPoint)throws->GeometryPoint{
            let c=n.rect.center,d=toward-c;guard d.length>1e-9 else{throw DrawingGeometryError.invalid("Coincident centers")}
            let p=try DrawingGeometry.flatten(path:nodePath(node:n,cornerRadius:cornerRadius),tolerance:0.1);var best=Double.infinity
            for i in p.indices{let a=p[i],v=p[(i+1)%p.count]-a,den=d.cross(v);if abs(den)<1e-9{continue}
                let t=(a-c).cross(v)/den,u=(a-c).cross(d)/den
                if t>1e-9 && (-1e-8...1.00000001).contains(u){best=min(best,t)}}
            guard best.isFinite else{throw DrawingGeometryError.invalid("Cannot attach connector to node boundary")};return c+d*best
        }
        let a=try anchor(from,to.rect.center),b=try anchor(to,from.rect.center);guard (a-b).length>1e-9 else{throw DrawingGeometryError.invalid("Touching nodes have no connector length")}
        let mid=(a+b)*0.5,h=abs(b.x-a.x)>=abs(b.y-a.y)
        switch edge.style{case "curve":return .init(nodes:[.init(point:a,outgoing:h ? .init(x:mid.x,y:a.y):.init(x:a.x,y:mid.y)),.init(point:b,incoming:h ? .init(x:mid.x,y:b.y):.init(x:b.x,y:mid.y))],closed:false)
        case "elbow":let p=h ? [a,.init(x:mid.x,y:a.y),.init(x:mid.x,y:b.y),b]:[a,.init(x:a.x,y:mid.y),.init(x:b.x,y:mid.y),b];var seen=Set<GeometryPoint>();return .init(nodes:p.filter{seen.insert($0).inserted}.map{.init(point:$0)},closed:false)
        default:return .init(nodes:[.init(point:a),.init(point:b)],closed:false)}
    }
    public static func arrowheads(graph:GeometryDiagramGraph,edge:GeometryDiagramEdge,size:Double=12,cornerRadius:Double?=nil)throws->[GeometryPath]{
        guard size.isFinite,size>0 else{throw DrawingGeometryError.invalid("Invalid arrow size")};let p=try DrawingGeometry.flatten(path:connector(graph:graph,edge:edge,cornerRadius:cornerRadius),tolerance:0.1)
        func arrow(_ tip:GeometryPoint,_ prev:GeometryPoint)->GeometryPath{let d=tip-prev,u=d*(1/d.length),n=GeometryPoint(x:-u.y,y:u.x),l=min(size,(p.last!-p[0]).length*0.35);return .init(nodes:[.init(point:tip-u*l+n*(l*0.45)),.init(point:tip),.init(point:tip-u*l-n*(l*0.45))],closed:false)}
        var r:[GeometryPath]=[];if edge.arrow=="start" || edge.arrow=="both"{r.append(arrow(p[0],p[1]))};if edge.arrow=="end" || edge.arrow=="both"{r.append(arrow(p.last!,p[p.count-2]))};return r
    }
}
