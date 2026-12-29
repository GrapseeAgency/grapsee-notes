import Foundation
public struct GeometryPoint: Codable,Equatable,Hashable,Sendable{
    public var x:Double;public var y:Double
    public init(x:Double,y:Double){self.x=x;self.y=y}
    public static func +(a:Self,b:Self)->Self{.init(x:a.x+b.x,y:a.y+b.y)}
    public static func -(a:Self,b:Self)->Self{.init(x:a.x-b.x,y:a.y-b.y)}
    public static func *(a:Self,b:Double)->Self{.init(x:a.x*b,y:a.y*b)}
    public var valid:Bool{x.isFinite && y.isFinite && abs(x)<=1e6 && abs(y)<=1e6}
    public var length:Double{hypot(x,y)}
    public func dot(_ p:Self)->Double{x*p.x+y*p.y}
    public func cross(_ p:Self)->Double{x*p.y-y*p.x}
}
public struct GeometryRect:Codable,Equatable,Sendable{
    public var x:Double;public var y:Double;public var width:Double;public var height:Double
    public init(x:Double,y:Double,width:Double,height:Double){self.x=x;self.y=y;self.width=width;self.height=height}
    public var center:GeometryPoint{.init(x:x+width/2,y:y+height/2)}
    public var valid:Bool{GeometryPoint(x:x,y:y).valid && GeometryPoint(x:x+width,y:y+height).valid && width>=0 && height>=0}
}
public struct GeometryNode:Codable,Equatable,Sendable{
    public var point:GeometryPoint;public var incoming:GeometryPoint?;public var outgoing:GeometryPoint?;public var mode:String
    public init(point:GeometryPoint,incoming:GeometryPoint?=nil,outgoing:GeometryPoint?=nil,mode:String="corner"){self.point=point;self.incoming=incoming;self.outgoing=outgoing;self.mode=mode}
    public func isValid(normalized:Bool=false)->Bool{
        func p(_ v:GeometryPoint?)->Bool{guard let v else{return true};return v.valid && (!normalized || ((-2...3).contains(v.x) && (-2...3).contains(v.y)))}
        return ["corner","smooth","symmetric"].contains(mode) && p(point) && p(incoming) && p(outgoing)
    }
}
public struct GeometryPath:Codable,Equatable,Sendable{
    public var nodes:[GeometryNode];public var closed:Bool
    public init(nodes:[GeometryNode],closed:Bool=true){self.nodes=nodes;self.closed=closed}
    public func isValid(normalized:Bool=false)->Bool{((closed ? 3:2)...2048).contains(nodes.count) && nodes.allSatisfy{$0.isValid(normalized:normalized)}}
}
public struct GeometryRegion:Codable,Equatable,Sendable{
    public var contours:[GeometryPath]
    public init(contours:[GeometryPath]){self.contours=contours}
    public func isValid(normalized:Bool=false)->Bool{(1...64).contains(contours.count) && contours.reduce(0){$0+$1.nodes.count}<=4096 && contours.allSatisfy{$0.isValid(normalized:normalized)}}
}
public struct GeometryMeasurement:Equatable,Sendable{
    public let length:Double;public let dx:Double;public let dy:Double;public let angle:Double
    public init(length:Double,dx:Double,dy:Double,angle:Double){self.length=length;self.dx=dx;self.dy=dy;self.angle=angle}
}
public enum DrawingGeometryError:LocalizedError{
    case invalid(String)
    public var errorDescription:String?{if case let .invalid(message)=self{return message};return nil}
}
public enum DrawingGeometry{
    private static let eps=1e-8
    public static let zero=GeometryPoint(x:0,y:0)
    private static func check(_ path:GeometryPath)throws{guard path.isValid()else{throw DrawingGeometryError.invalid("Invalid or oversized path")}}
    private static func lerp(_ a:GeometryPoint,_ b:GeometryPoint,_ t:Double)->GeometryPoint{a+(b-a)*t}
    private static func unit(_ v:GeometryPoint)->GeometryPoint{v.length>eps ? v*(1/v.length):zero}
    private static func near(_ a:GeometryPoint,_ b:GeometryPoint,_ e:Double=1e-8)->Bool{(a-b).length<=e}
    private static func poly(_ points:[GeometryPoint],_ closed:Bool=true)->GeometryPath{.init(nodes:points.map{.init(point:$0)},closed:closed)}
    public static func shape(id:String,rect:GeometryRect,sides:Int=6,innerRatio:Double=0.48,radius:Double=0)throws->GeometryPath{
        guard rect.valid,rect.width>eps,rect.height>eps,(3...64).contains(sides),(0.05...0.95).contains(innerRatio),radius.isFinite,radius>=0 else{throw DrawingGeometryError.invalid("Invalid shape geometry")}
        let x=rect.x,y=rect.y,w=rect.width,h=rect.height
        func p(_ u:Double,_ v:Double)->GeometryPoint{.init(x:x+u*w,y:y+v*h)}
        func q(_ u:Double,_ v:Double)->GeometryPoint{.init(x:u,y:v)}
        func coords(_ uv:(Double,Double)...)->[GeometryPoint]{uv.map{p($0.0,$0.1)}}
        func regular(_ n:Int,_ inner:Double=1)->GeometryPath{
            let count=inner<1 ? n*2:n
            return poly((0..<count).map{i in let a=2*Double.pi*Double(i)/Double(count)-Double.pi/2;let r=inner<1 && i%2==1 ? inner:1;return p(0.5+0.5*r*cos(a),0.5+0.5*r*sin(a))})
        }
        func ellipse(_ circle:Bool)->GeometryPath{
            let a=(circle ? min(w,h):w)/2,b=(circle ? min(w,h):h)/2,k=0.5522847498307936,c=rect.center
            func z(_ u:Double,_ v:Double)->GeometryPoint{c+q(u,v)}
            return .init(nodes:[.init(point:z(a,0),incoming:z(a,-b*k),outgoing:z(a,b*k),mode:"smooth"),.init(point:z(0,b),incoming:z(a*k,b),outgoing:z(-a*k,b),mode:"smooth"),.init(point:z(-a,0),incoming:z(-a,b*k),outgoing:z(-a,-b*k),mode:"smooth"),.init(point:z(0,-b),incoming:z(-a*k,-b),outgoing:z(a*k,-b),mode:"smooth")])
        }
        switch id{
        case "rectangle","rounded-rectangle":
            let r=id=="rounded-rectangle" ? min(radius==0 ? min(w,h)*0.18:radius,min(w,h)/2):0
            if r<=eps{return poly(coords((0,0),(1,0),(1,1),(0,1)))}
            let k=0.5522847498307936*r
            return .init(nodes:[.init(point:q(x+r,y),incoming:q(x+r-k,y)),.init(point:q(x+w-r,y),outgoing:q(x+w-r+k,y)),.init(point:q(x+w,y+r),incoming:q(x+w,y+r-k)),.init(point:q(x+w,y+h-r),outgoing:q(x+w,y+h-r+k)),.init(point:q(x+w-r,y+h),incoming:q(x+w-r+k,y+h)),.init(point:q(x+r,y+h),outgoing:q(x+r-k,y+h)),.init(point:q(x,y+h-r),incoming:q(x,y+h-r+k)),.init(point:q(x,y+r),outgoing:q(x,y+r-k))])
        case "circle":return ellipse(true)
        case "ellipse":return ellipse(false)
        case "triangle":return poly(coords((0.5,0),(1,1),(0,1)))
        case "diamond":return poly(coords((0.5,0),(1,0.5),(0.5,1),(0,0.5)))
        case "pentagon":return regular(5)
        case "hexagon":return regular(6)
        case "octagon":return regular(8)
        case "polygon":return regular(sides)
        case "star":return regular(min(32,max(3,sides)),innerRatio)
        case "burst":return regular(min(32,max(8,sides)),innerRatio)
        case "line":return poly(coords((0,0.5),(1,0.5)),false)
        case "arrow":return poly(coords((0,0.32),(0.65,0.32),(0.65,0),(1,0.5),(0.65,1),(0.65,0.68),(0,0.68)))
        case "double-arrow":return poly(coords((0,0.5),(0.23,0),(0.23,0.32),(0.77,0.32),(0.77,0),(1,0.5),(0.77,1),(0.77,0.68),(0.23,0.68),(0.23,1)))
        case "curve":return .init(nodes:[.init(point:p(0,0.75),outgoing:p(0.33,-0.1)),.init(point:p(1,0.25),incoming:p(0.67,1.1))],closed:false)
        case "arc":return .init(nodes:[.init(point:p(0,0.75),outgoing:p(0,0.1)),.init(point:p(1,0.75),incoming:p(1,0.1))],closed:false)
        case "heart":return .init(nodes:[.init(point:p(0.5,0.2),incoming:p(0.34,-0.12),outgoing:p(0.66,-0.12)),.init(point:p(0.99,0.36),incoming:p(0.99,0.02),outgoing:p(0.99,0.68),mode:"smooth"),.init(point:p(0.5,1),incoming:p(0.69,0.83),outgoing:p(0.31,0.83)),.init(point:p(0.01,0.36),incoming:p(0.01,0.68),outgoing:p(0.01,0.02),mode:"smooth")])
        case "cloud":
            let points=(0..<32).map{i->GeometryPoint in let a=2*Double.pi*Double(i)/32;let r=0.89+0.11*cos(8*a);return p(0.5+0.5*r*cos(a),0.5+0.45*r*sin(a))}
            return try smooth(path:poly(points))
        case "crescent":
            let a=acos(0.35)
            let outer=(0...32).map{i->GeometryPoint in let t=a+(2*Double.pi-2*a)*Double(i)/32;return p(0.5+0.48*cos(t),0.5+0.48*sin(t))}
            let inner=(1..<32).map{i->GeometryPoint in let t=Double.pi+a-2*a*Double(i)/32;return p(0.836+0.48*cos(t),0.5+0.48*sin(t))}
            return poly(outer+inner)
        default:throw DrawingGeometryError.invalid("Unknown shape: \(id)")
        }
    }
    private static func segment(_ path:GeometryPath,_ index:Int)throws->[GeometryPoint]{
        guard (0..<(path.nodes.count-(path.closed ? 0:1))).contains(index)else{throw DrawingGeometryError.invalid("Invalid segment")}
        let a=path.nodes[index],b=path.nodes[(index+1)%path.nodes.count];return [a.point,a.outgoing ?? a.point,b.incoming ?? b.point,b.point]
    }
    private static func split(_ c:[GeometryPoint],_ t:Double)->([GeometryPoint],[GeometryPoint]){
        let a=lerp(c[0],c[1],t),b=lerp(c[1],c[2],t),d=lerp(c[2],c[3],t)
        let e=lerp(a,b,t),f=lerp(b,d,t),q=lerp(e,f,t);return ([c[0],a,e,q],[q,f,d,c[3]])
    }
    public static func flatten(path:GeometryPath,tolerance:Double=0.35)throws->[GeometryPoint]{
        try check(path);guard tolerance.isFinite,tolerance>0 else{throw DrawingGeometryError.invalid("Tolerance must be positive")}
        var points=[path.nodes[0].point]
        func recurse(_ c:[GeometryPoint],_ depth:Int)throws{
            guard points.count<=8192 else{throw DrawingGeometryError.invalid("Flattened path exceeds 8192 points")}
            let chord=(c[3]-c[0]).length
            let net=(c[1]-c[0]).length+(c[2]-c[1]).length+(c[3]-c[2]).length
            let far=max(distanceToSegment(p:c[1],a:c[0],b:c[3]),distanceToSegment(p:c[2],a:c[0],b:c[3]))
            if depth>=18 || (net-chord<=tolerance*0.25 && far<=tolerance){if !near(points.last!,c[3]){points.append(c[3])}}
            else{let(l,r)=split(c,0.5);try recurse(l,depth+1);try recurse(r,depth+1)}
        }
        for i in 0..<(path.nodes.count-(path.closed ? 0:1)){try recurse(segment(path,i),0)}
        if path.closed,points.count>1,near(points[0],points.last!){points.removeLast()};return points
    }
    private static func project(_ p:GeometryPoint,_ a:GeometryPoint,_ b:GeometryPoint)->GeometryPoint{let v=b-a,d=v.dot(v);return d<eps*eps ? a:a+v*min(1,max(0,(p-a).dot(v)/d))}
    public static func distanceToSegment(p:GeometryPoint,a:GeometryPoint,b:GeometryPoint)->Double{(p-project(p,a,b)).length}
    private static func coefficients(_ c:[GeometryPoint])->[GeometryPoint]{let a=c[0],b=(c[1]-c[0])*3,d=(c[2]-c[1]*2+c[0])*3,e=c[3]-c[2]*3+c[1]*3-c[0];return [a,b,d,e]}
    public static func bounds(path:GeometryPath)throws->GeometryRect{
        try check(path);var points=path.nodes.map(\.point)
        func roots(_ a:Double,_ b:Double,_ c:Double)->[Double]{if abs(a)<eps{return abs(b)<eps ? []:[-c/b]};let d=b*b-4*a*c;if d<0{return []};return [(-b+sqrt(d))/(2*a),(-b-sqrt(d))/(2*a)]}
        for i in 0..<(path.nodes.count-(path.closed ? 0:1)){
            let q=coefficients(try segment(path,i)),ts=roots(3*q[3].x,2*q[2].x,q[1].x)+roots(3*q[3].y,2*q[2].y,q[1].y)
            for t in ts where t>0 && t<1{points.append(q[0]+q[1]*t+q[2]*(t*t)+q[3]*(t*t*t))}
        }
        let x=points.map(\.x).min()!,y=points.map(\.y).min()!;return .init(x:x,y:y,width:points.map(\.x).max()!-x,height:points.map(\.y).max()!-y)
    }
    public static func insertNode(path:GeometryPath,segment index:Int,t:Double=0.5)throws->GeometryPath{
        try check(path);guard t.isFinite,(0.000001...0.999999).contains(t),path.nodes.count<2048 else{throw DrawingGeometryError.invalid("Invalid subdivision")}
        let(l,r)=split(try segment(path,index),t);var nodes=path.nodes;let next=(index+1)%nodes.count
        nodes[index].outgoing=l[1];nodes[next].incoming=r[2];nodes.insert(.init(point:l[3],incoming:l[2],outgoing:r[1],mode:"smooth"),at:index+1);return .init(nodes:nodes,closed:path.closed)
    }
    public static func removeNode(path:GeometryPath,index:Int)throws->GeometryPath{
        try check(path);guard path.nodes.indices.contains(index),path.nodes.count>(path.closed ? 3:2)else{throw DrawingGeometryError.invalid("Cannot remove minimum path node")};var r=path;r.nodes.remove(at:index);return r
    }
    public static func moveNode(path:GeometryPath,index:Int,point:GeometryPoint)throws->GeometryPath{
        try check(path);guard path.nodes.indices.contains(index),point.valid else{throw DrawingGeometryError.invalid("Invalid node move")}
        var r=path;let n=path.nodes[index],d=point-n.point;r.nodes[index].point=point;r.nodes[index].incoming=n.incoming.map{$0+d};r.nodes[index].outgoing=n.outgoing.map{$0+d};return r
    }
    public static func setHandle(path:GeometryPath,index:Int,incoming:Bool,point:GeometryPoint,mode:String="corner")throws->GeometryPath{
        try check(path);guard path.nodes.indices.contains(index),point.valid,["corner","smooth","symmetric"].contains(mode)else{throw DrawingGeometryError.invalid("Invalid handle")}
        var r=path;let n=path.nodes[index],other=incoming ? n.outgoing:n.incoming,v=point-n.point
        let opposite:GeometryPoint?
        switch mode{case "symmetric":opposite=n.point-v;case "smooth":opposite=n.point-unit(v)*(other.map{($0-n.point).length} ?? v.length);default:opposite=other}
        r.nodes[index] = .init(point:n.point,incoming:incoming ? point:opposite,outgoing:incoming ? opposite:point,mode:mode);return r
    }
    private static func smoothNode(_ path:GeometryPath,_ index:Int,_ mode:String)->GeometryNode{
        let cur=path.nodes[index].point,a=index>0 ? path.nodes[index-1].point:(path.closed ? path.nodes.last!.point:cur),b=index<path.nodes.count-1 ? path.nodes[index+1].point:(path.closed ? path.nodes[0].point:cur)
        let l=(cur-a).length/3,r=(b-cur).length/3,d=unit(b-a),c=min(l,r)
        return .init(point:cur,incoming:l<=eps ? nil:cur-d*(mode=="symmetric" && r>eps ? c:l),outgoing:r<=eps ? nil:cur+d*(mode=="symmetric" && l>eps ? c:r),mode:mode)
    }
    public static func convertNode(path:GeometryPath,index:Int,mode:String)throws->GeometryPath{
        try check(path);guard path.nodes.indices.contains(index),["corner","smooth","symmetric"].contains(mode)else{throw DrawingGeometryError.invalid("Invalid conversion")}
        var r=path;r.nodes[index]=mode=="corner" ? .init(point:path.nodes[index].point):smoothNode(path,index,mode);return r
    }
    public static func smooth(path:GeometryPath)throws->GeometryPath{try check(path);return .init(nodes:path.nodes.indices.map{smoothNode(path,$0,"smooth")},closed:path.closed)}
    public static func reverse(path:GeometryPath)throws->GeometryPath{try check(path);return .init(nodes:path.nodes.reversed().map{.init(point:$0.point,incoming:$0.outgoing,outgoing:$0.incoming,mode:$0.mode)},closed:path.closed)}
    public static func breakPath(path:GeometryPath,index:Int)throws->[GeometryPath]{
        try check(path);guard path.nodes.indices.contains(index)else{throw DrawingGeometryError.invalid("Invalid break node")}
        if path.closed{guard path.nodes.count<2048 else{throw DrawingGeometryError.invalid("Path node limit exceeded")};var n=Array(path.nodes[index...])+Array(path.nodes[..<index])+[path.nodes[index]];n[0].incoming=nil;n[n.count-1].outgoing=nil;return [.init(nodes:n,closed:false)]}
        guard index>0,index<path.nodes.count-1 else{throw DrawingGeometryError.invalid("Break an open path at an interior node")}
        var a=Array(path.nodes[...index]),b=Array(path.nodes[index...]);a[a.count-1].outgoing=nil;b[0].incoming=nil;return [.init(nodes:a,closed:false),.init(nodes:b,closed:false)]
    }
    public static func joinPaths(a:GeometryPath,b:GeometryPath)throws->GeometryPath{
        try check(a);try check(b);guard !a.closed,!b.closed,a.nodes.count+b.nodes.count<=2048 else{throw DrawingGeometryError.invalid("Join requires two bounded open paths")}
        let ra=try reverse(path:a),rb=try reverse(path:b)
        let best=[(a,b),(ra,b),(a,rb),(ra,rb)].min{($0.0.nodes.last!.point-$0.1.nodes[0].point).length<($1.0.nodes.last!.point-$1.1.nodes[0].point).length}!
        var x=best.0.nodes;let y=best.1.nodes
        if near(x.last!.point,y[0].point){x[x.count-1].outgoing=y[0].outgoing;x.append(contentsOf:y.dropFirst())}else{x.append(contentsOf:y)};return .init(nodes:x,closed:false)
    }
    public static func simplify(path:GeometryPath,tolerance:Double)throws->GeometryPath{
        try check(path);guard tolerance.isFinite,tolerance>0 else{throw DrawingGeometryError.invalid("Invalid simplification tolerance")}
        let original=try flatten(path:path,tolerance:tolerance*0.2),minimum=path.closed ? 3:2
        guard original.count>=minimum else{throw DrawingGeometryError.invalid("Degenerate path")}
        func rdp(_ points:[GeometryPoint])->[GeometryPoint]{
            if points.count<=2{return points};var keep=Array(repeating:false,count:points.count);keep[0]=true;keep[points.count-1]=true;var stack=[(0,points.count-1)]
            while let(a,b)=stack.popLast(){var maxDist=tolerance,k:Int?=nil;if a+1<b{for i in a+1..<b{let d=distanceToSegment(p:points[i],a:points[a],b:points[b]);if d>maxDist{maxDist=d;k=i}}};if let k{keep[k]=true;stack.append((a,k));stack.append((k,b))}}
            return points.enumerated().compactMap{keep[$0.offset] ? $0.element:nil}
        }
        let result:[GeometryPoint]
        if path.closed{let k=original.indices.max{(original[$0]-original[0]).length<(original[$1]-original[0]).length}!;result=Array(rdp(Array(original[...k])).dropLast())+Array(rdp(Array(original[k...])+[original[0]]).dropLast())}else{result=rdp(original)}
        guard (minimum...2048).contains(result.count) else{throw DrawingGeometryError.invalid("Simplification would collapse or exceed path")};return poly(result,path.closed)
    }
    public static func transform(path:GeometryPath,translation:GeometryPoint=zero,scaleX:Double=1,scaleY:Double=1,rotation:Double=0,origin:GeometryPoint=zero,skewX:Double=0,skewY:Double=0)throws->GeometryPath{
        try check(path);guard translation.valid,origin.valid,[scaleX,scaleY,rotation,skewX,skewY].allSatisfy(\.isFinite),abs(scaleX)>eps,abs(scaleY)>eps,abs(1-skewX*skewY)>eps else{throw DrawingGeometryError.invalid("Singular transform")}
        let angle=rotation*Double.pi/180,c=cos(angle),s=sin(angle)
        func move(_ p:GeometryPoint)->GeometryPoint{let v=p-origin,x=(v.x+skewX*v.y)*scaleX,y=(v.y+skewY*v.x)*scaleY;return origin+translation+GeometryPoint(x:c*x-s*y,y:s*x+c*y)}
        let result=GeometryPath(nodes:path.nodes.map{.init(point:move($0.point),incoming:$0.incoming.map(move),outgoing:$0.outgoing.map(move),mode:$0.mode)},closed:path.closed);try check(result);return result
    }
    public static func signedArea(points:[GeometryPoint])->Double{points.indices.reduce(0){$0+points[$1].cross(points[($1+1)%points.count])}/2}
    public static func signedArea(path:GeometryPath)throws->Double{
        try check(path);guard path.closed else{throw DrawingGeometryError.invalid("Area requires closed path")};var sum=0.0
        for k in path.nodes.indices{let c=coefficients(try segment(path,k));for i in 0...3{for j in 1...3{sum += c[i].cross(c[j])*Double(j)/Double(i+j)}}};return sum/2
    }
    private static func contains(_ points:[GeometryPoint],_ p:GeometryPoint)->Bool{
        var inside=false;for i in points.indices{let a=points[i],b=points[(i+1)%points.count];if (a.y>p.y) != (b.y>p.y),p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x{inside.toggle()}};return inside
    }
    public static func contains(region:GeometryRegion,p:GeometryPoint,tolerance:Double=0.1)throws->Bool{
        guard region.isValid(),region.contours.allSatisfy(\.closed),p.valid else{throw DrawingGeometryError.invalid("Containment requires valid closed contours")}
        var included=false;for c in region.contours{if contains(try flatten(path:c,tolerance:tolerance),p){included.toggle()}};return included
    }
    public static func area(region:GeometryRegion,tolerance:Double=0.1)throws->Double{
        if region.contours.isEmpty{return 0}
        guard region.isValid(),region.contours.allSatisfy(\.closed)else{throw DrawingGeometryError.invalid("Area requires closed contours")}
        let contours=try region.contours.map{try flatten(path:$0,tolerance:tolerance)};var result=0.0
        for i in contours.indices{
            let c=contours[i],signed=try signedArea(path:region.contours[i]);guard c.count>=3,abs(signed)>eps else{throw DrawingGeometryError.invalid("Area requires nondegenerate contours")}
            let k=c.indices.max{(c[($0+1)%c.count]-c[$0]).length<(c[($1+1)%c.count]-c[$1]).length}!
            let a=c[k],b=c[(k+1)%c.count],d=b-a,normal=unit(GeometryPoint(x:-d.y,y:d.x))*(signed>0 ? 1:-1)
            let p=(a+b)*0.5+normal*min(d.length*1e-5,1e-4),depth=contours.indices.filter{$0 != i && contains(contours[$0],p)}.count
            result += abs(signed)*(depth%2==0 ? 1:-1)
        };return result
    }
    private struct Edge{let a:GeometryPoint;let b:GeometryPoint}
    private struct Key:Hashable{let x:Int64;let y:Int64}
    private struct Directed:Hashable{let a:Key;let b:Key}
    private static func intersection(_ a:Edge,_ b:Edge,_ ca:inout[Double],_ cb:inout[Double]){
        let u=a.b-a.a,v=b.b-b.a,d=b.a-a.a,den=u.cross(v),tol=eps*max(u.length*v.length,1)
        if abs(den)>tol{let s=d.cross(v)/den,t=d.cross(u)/den;if (-eps...1+eps).contains(s),(-eps...1+eps).contains(t){ca.append(min(1,max(0,s)));cb.append(min(1,max(0,t)))}}
        else if abs(d.cross(u))<=eps*max(u.length*max(d.length,1),1){let uu=u.dot(u),vv=v.dot(v);if uu<=eps*eps || vv<=eps*eps{return}
            for p in [b.a,b.b]{let t=(p-a.a).dot(u)/uu;if (-eps...1+eps).contains(t){ca.append(min(1,max(0,t)))}}
            for p in [a.a,a.b]{let t=(p-b.a).dot(v)/vv;if (-eps...1+eps).contains(t){cb.append(min(1,max(0,t)))}}}
    }
    public static func combine(a:GeometryRegion,b:GeometryRegion,operation:String,tolerance:Double=0.2)throws->[GeometryRegion]{
        guard a.isValid(),b.isValid(),a.contours.allSatisfy(\.closed),b.contours.allSatisfy(\.closed),(0.001...10).contains(tolerance),["union","subtract","intersect","exclude","divide"].contains(operation)else{throw DrawingGeometryError.invalid("Boolean requires bounded closed contours")}
        let pa=try a.contours.map{try flatten(path:$0,tolerance:tolerance)},pb=try b.contours.map{try flatten(path:$0,tolerance:tolerance)},all=pa+pb
        guard all.allSatisfy({$0.count>=3}),all.reduce(0,{$0+$1.count})<=1024 else{throw DrawingGeometryError.invalid("Boolean limit is 1024 flattened edges")}
        if operation=="divide"{let x=try combine(a:a,b:b,operation:"subtract",tolerance:tolerance),y=try combine(a:a,b:b,operation:"intersect",tolerance:tolerance),z=try combine(a:b,b:a,operation:"subtract",tolerance:tolerance);return x+y+z}
        var edges:[Edge]=[];for p in all{for i in p.indices{let q=p[(i+1)%p.count];if !near(p[i],q){edges.append(.init(a:p[i],b:q))}}}
        var cuts=Array(repeating:[0.0,1.0],count:edges.count)
        for i in edges.indices{for j in i+1..<edges.count{var c1=cuts[i],c2=cuts[j];intersection(edges[i],edges[j],&c1,&c2);cuts[i]=c1;cuts[j]=c2}}
        func included(_ p:GeometryPoint)->Bool{let ia=pa.filter{contains($0,p)}.count%2==1,ib=pb.filter{contains($0,p)}.count%2==1;switch operation{case "union":return ia || ib;case "subtract":return ia && !ib;case "intersect":return ia && ib;default:return ia != ib}}
        let snap=1e-6;func key(_ p:GeometryPoint)->Key{.init(x:Int64((p.x/snap).rounded()),y:Int64((p.y/snap).rounded()))}
        var vertices:[Key:GeometryPoint]=[:],boundary=Set<Directed>(),order:[Directed]=[],subedges=0
        for i in edges.indices{let e=edges[i];var ts:[Double]=[];for t in cuts[i].sorted(){if ts.isEmpty || t-ts.last!>eps{ts.append(t)}}
            for k in 0..<(ts.count-1){subedges+=1;guard subedges<=16384 else{throw DrawingGeometryError.invalid("Boolean intersection complexity exceeds bound")}
                let p=lerp(e.a,e.b,ts[k]),q=lerp(e.a,e.b,ts[k+1]),v=q-p;if v.length<=snap*4{continue}
                let mid=(p+q)*0.5,n=unit(GeometryPoint(x:-v.y,y:v.x)),shift=min(v.length*0.01,max(snap*6,tolerance*0.0001)),left=included(mid+n*shift),right=included(mid-n*shift)
                if left==right{continue};let s=key(left ? p:q),t=key(left ? q:p);if s==t{continue}
                if vertices[s]==nil{vertices[s]=left ? p:q};if vertices[t]==nil{vertices[t]=left ? q:p}
                if boundary.remove(Directed(a:t,b:s))==nil{let edge=Directed(a:s,b:t);if boundary.insert(edge).inserted{order.append(edge)}}}}
        var outgoing:[Key:[Key]]=[:];for e in order where boundary.contains(e){if !(outgoing[e.a] ?? []).contains(e.b){outgoing[e.a,default:[]].append(e.b)}}
        var contours:[GeometryPath]=[],cursor=0
        while !boundary.isEmpty{while cursor<order.count && !boundary.contains(order[cursor]){cursor+=1};guard cursor<order.count else{throw DrawingGeometryError.invalid("Boolean boundary order invalid")}
            let first=order[cursor];var keys=[first.a],last=first.a,cur=first.b
            boundary.remove(first);outgoing[last]?.removeAll{$0==cur}
            while cur != keys[0]{guard keys.count<=4096 else{throw DrawingGeometryError.invalid("Boolean contour exceeds path limit")}
                keys.append(cur);let prev=vertices[cur]!-vertices[last]!,candidates=(outgoing[cur] ?? []).filter{boundary.contains(Directed(a:cur,b:$0))}
                func angle(_ k:Key)->Double{let v=vertices[k]!-vertices[cur]!;return atan2(prev.cross(v),prev.dot(v))}
                guard let next=candidates.max(by:{angle($0)<angle($1)})else{throw DrawingGeometryError.invalid("Boolean boundary non-manifold near coincident geometry")}
                boundary.remove(Directed(a:cur,b:next));outgoing[cur]?.removeAll{$0==next};last=cur;cur=next}
            let p=keys.map{vertices[$0]!};let compact=p.indices.compactMap{i->GeometryPoint? in let v=p[i],u=v-p[(i+p.count-1)%p.count],w=p[(i+1)%p.count]-v;return abs(u.cross(w))>eps*max(u.length*w.length,1) || u.dot(w)<0 ? v:nil}
            if compact.count>=3,abs(signedArea(points:compact))>snap*snap{guard compact.count<=2048,contours.count<64 else{throw DrawingGeometryError.invalid("Boolean result too complex")};contours.append(poly(compact))}}
        if contours.isEmpty{return []};let result=GeometryRegion(contours:contours);guard result.isValid()else{throw DrawingGeometryError.invalid("Boolean result exceeds vector bounds")};return [result]
    }
    public static func offset(path:GeometryPath,distance:Double,miterLimit:Double=4)throws->GeometryPath{
        try check(path);guard distance.isFinite,(1...20).contains(miterLimit),abs(distance)<=1e5 else{throw DrawingGeometryError.invalid("Invalid offset")}
        if abs(distance)<eps{return path};let p=try flatten(path:path,tolerance:0.1),minimum=path.closed ? 3:2
        guard (minimum...1024).contains(p.count)else{throw DrawingGeometryError.invalid("Offset is bounded to 1024 flattened points")}
        let area=path.closed ? signedArea(points:p):0;guard !path.closed || abs(area)>eps else{throw DrawingGeometryError.invalid("Cannot offset degenerate closed path")}
        let sign=path.closed && area>0 ? -1.0:1.0
        func normal(_ a:GeometryPoint,_ b:GeometryPoint)->GeometryPoint{
            let u=unit(b-a)
            let scale:Double=distance*sign
            return GeometryPoint(x:(-u.y)*scale,y:u.x*scale)
        }
        var out:[GeometryPoint]=[]
        for i in p.indices{let cur=p[i];if !path.closed && i==0{out.append(cur+normal(cur,p[1]));continue};if !path.closed && i==p.count-1{out.append(cur+normal(p[i-1],cur));continue}
            let a=p[(i+p.count-1)%p.count],b=p[(i+1)%p.count],u=unit(cur-a),v=unit(b-cur),n1=normal(a,cur),n2=normal(cur,b),den=u.cross(v)
            let q=abs(den)>eps ? cur+n1+u*((n2-n1).cross(v)/den):cur+(n1+n2)*0.5
            if (q-cur).length<=abs(distance)*miterLimit{out.append(q)}else{out.append(cur+n1);out.append(cur+n2)}}
        guard (minimum...2048).contains(out.count),out.allSatisfy(\.valid)else{throw DrawingGeometryError.invalid("Offset exceeds bounds")}
        let n=out.count-(path.closed ? 0:1)
        for i in 0..<n where i+2<n{for j in i+2..<n{if path.closed && i==0 && j==n-1{continue};var a:[Double]=[],b:[Double]=[];intersection(Edge(a:out[i],b:out[(i+1)%out.count]),Edge(a:out[j],b:out[(j+1)%out.count]),&a,&b);guard a.isEmpty,b.isEmpty else{throw DrawingGeometryError.invalid("Offset would self-intersect; use smaller distance")}}}
        if path.closed{let next=signedArea(points:out);guard area*next>0,abs(next)>eps else{throw DrawingGeometryError.invalid("Offset collapses contour")}
            if distance<0{let fits=out.allSatisfy{v in contains(p,v) && p.indices.map{i in distanceToSegment(p:v,a:p[i],b:p[(i+1)%p.count])}.min()! >= abs(distance)-1e-5};guard abs(next)<abs(area),fits else{throw DrawingGeometryError.invalid("Inset would collapse contour")}}}
        return poly(out,path.closed)
    }
    public static func align(rects:[GeometryRect],mode:String)throws->[GeometryPoint]{
        guard !rects.isEmpty,rects.count<=4000,rects.allSatisfy(\.valid),["left","center-x","right","top","center-y","bottom"].contains(mode)else{throw DrawingGeometryError.invalid("Invalid alignment")}
        let left=rects.map(\.x).min()!,top=rects.map(\.y).min()!,right=rects.map{$0.x+$0.width}.max()!,bottom=rects.map{$0.y+$0.height}.max()!
        return rects.map{r in switch mode{case "left":return .init(x:left-r.x,y:0);case "center-x":return .init(x:(left+right)/2-r.center.x,y:0);case "right":return .init(x:right-r.x-r.width,y:0);case "top":return .init(x:0,y:top-r.y);case "center-y":return .init(x:0,y:(top+bottom)/2-r.center.y);default:return .init(x:0,y:bottom-r.y-r.height)}}
    }
    public static func distribute(rects:[GeometryRect],axis:String,equalGaps:Bool=true)throws->[GeometryPoint]{
        guard (2...4000).contains(rects.count),rects.allSatisfy(\.valid),["horizontal","vertical"].contains(axis)else{throw DrawingGeometryError.invalid("Invalid distribution")}
        let h=axis=="horizontal";func start(_ r:GeometryRect)->Double{h ? r.x:r.y};func size(_ r:GeometryRect)->Double{h ? r.width:r.height}
        let order=rects.indices.sorted{start(rects[$0])+size(rects[$0])/2<start(rects[$1])+size(rects[$1])/2},first=rects[order[0]],last=rects[order.last!]
        var result=Array(repeating:zero,count:rects.count);let gap=(start(last)+size(last)-start(first)-rects.reduce(0){$0+size($1)})/Double(rects.count-1),step=(start(last)+size(last)/2-start(first)-size(first)/2)/Double(rects.count-1)
        var cursor=start(first);for(k,i)in order.enumerated(){let r=rects[i],dest=equalGaps ? cursor:start(first)+size(first)/2+Double(k)*step-size(r)/2,d=dest-start(r);result[i]=h ? .init(x:d,y:0):.init(x:0,y:d);cursor+=size(r)+gap};return result
    }
}
