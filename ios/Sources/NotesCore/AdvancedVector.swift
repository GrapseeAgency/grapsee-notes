import Foundation
public struct AdvancedVectorStyle:Codable,Equatable,Sendable{
    public var fillColor:String?;public var strokeColor:String?;public var strokeWidth:Double;public var opacity:Double;public var lineCap:String;public var lineJoin:String;public var dash:[Double];public var shapeLabel:String;public var fillOpacity:Double;public var strokeOpacity:Double;public var fillRule:String?
    public init(fillColor:String?=nil,strokeColor:String?="#748530",strokeWidth:Double=2,opacity:Double=1,lineCap:String="round",lineJoin:String="round",dash:[Double]=[],shapeLabel:String="Path",fillOpacity:Double=1,strokeOpacity:Double=1,fillRule:String?=nil){self.fillRule=fillRule;self.fillColor=fillColor;self.strokeColor=strokeColor;self.strokeWidth=strokeWidth;self.opacity=opacity;self.lineCap=lineCap;self.lineJoin=lineJoin;self.dash=dash;self.shapeLabel=shapeLabel;self.fillOpacity=fillOpacity;self.strokeOpacity=strokeOpacity}
    public var isValid:Bool{let color:(String)->Bool={s in s.count==7 && s.first=="#" && s.dropFirst().allSatisfy{$0.isHexDigit}};return (fillRule==nil || fillRule=="evenodd" || fillRule=="nonzero") && (fillColor.map(color) ?? true) && (strokeColor.map(color) ?? true) && (fillColor != nil || strokeColor != nil) && strokeWidth.isFinite && (0...512).contains(strokeWidth) && [opacity,fillOpacity,strokeOpacity].allSatisfy{$0.isFinite && (0...1).contains($0)} && ["round","butt","square"].contains(lineCap) && ["round","miter","bevel"].contains(lineJoin) && dash.count<=16 && dash.count%2==0 && dash.allSatisfy{$0.isFinite && (0.1...2048).contains($0)} && !shapeLabel.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && shapeLabel.count<=120}
}
public enum AdvancedVector{
    public static func bounds(_ region:GeometryRegion)throws->GeometryRect{let rects=try region.contours.map{try DrawingGeometry.bounds(path:$0)};guard let x=rects.map({$0.x}).min(),let y=rects.map({$0.y}).min()else{throw VectorError.invalid};return GeometryRect(x:x,y:y,width:rects.map{$0.x+$0.width}.max()!-x,height:rects.map{$0.y+$0.height}.max()!-y)}
    public enum VectorError:LocalizedError{case invalid;public var errorDescription:String?{"Vector geometry exceeds editable bounds."}}
    public static func normalized(_ region:GeometryRegion,width:Int,height:Int)throws->GeometryRegion{let r=GeometryRegion(contours:try region.contours.map{try DrawingGeometry.transform(path:$0,scaleX:1/Double(width),scaleY:1/Double(height))});guard r.isValid(normalized:true)else{throw VectorError.invalid};return r}
    public static func physical(_ region:GeometryRegion,width:Int,height:Int)throws->GeometryRegion{GeometryRegion(contours:try region.contours.map{try DrawingGeometry.transform(path:$0,scaleX:Double(width),scaleY:Double(height))})}
    public static func points(_ region:GeometryRegion)throws->[DrawingPoint]{let r=try bounds(region);func cl(_ v:Double)->Double{min(1,max(0,v))};return [DrawingPoint(x:cl(r.x),y:cl(r.y)),DrawingPoint(x:cl(r.x+r.width),y:cl(r.y+r.height))]}
    public static func mark(_ region:GeometryRegion,style:AdvancedVectorStyle)throws->DrawingObject{DrawingObject(kind:"path",toolId:"path.pen",points:try points(region),color:style.strokeColor ?? style.fillColor!,size:min(512,max(0.5,style.strokeWidth)),opacity:1,shape:"advanced-vector",vectorRegion:region,advancedVectorStyle:style)}
    public static func change(_ o:DrawingObject,region:GeometryRegion,style:AdvancedVectorStyle?=nil)throws->DrawingObject{guard let s=style ?? o.advancedVectorStyle else{throw VectorError.invalid};var v=o;v.points=try points(region);v.vectorRegion=region;v.advancedVectorStyle=s;v.color=s.strokeColor ?? s.fillColor!;v.size=min(512,max(0.5,s.strokeWidth));return v}
    public static func contours(_ region:GeometryRegion,width:Int,height:Int)throws->[([DrawingPoint],Bool)]{try physical(region,width:width,height:height).contours.map{p in (try DrawingGeometry.flatten(path:p,tolerance:0.5).map{DrawingPoint(x:$0.x/Double(width),y:$0.y/Double(height))},p.closed)}}
    public static func hit(_ region:GeometryRegion,style:AdvancedVectorStyle,p:DrawingPoint,width:Int,height:Int)->Bool{guard let paths=try? contours(region,width:width,height:height)else{return false}
        func winding(_ ps:[DrawingPoint])->Int{guard var a=ps.last else{return 0};var n=0
            for b in ps{let orient=(b.x-a.x)*(p.y-a.y)-(p.x-a.x)*(b.y-a.y)
                if a.y<=p.y && b.y>p.y && orient>0{n+=1}else if a.y>p.y && b.y<=p.y && orient<0{n-=1};a=b};return n}
        let wsum=paths.filter{$0.1}.reduce(0){$0+winding($1.0)}
        if style.fillColor != nil && style.fillOpacity>0 && (style.fillRule=="nonzero" ? wsum != 0:abs(wsum)%2==1){return true};guard style.strokeColor != nil,style.strokeOpacity>0,style.strokeWidth>0 else{return false};let limit=max(3,style.strokeWidth/2),w=Double(width),h=Double(height)
        func distance(_ a:DrawingPoint,_ b:DrawingPoint)->Double{let x=(b.x-a.x)*w,y=(b.y-a.y)*h,px=(p.x-a.x)*w,py=(p.y-a.y)*h,t=x*x+y*y==0 ? 0:min(1,max(0,(px*x+py*y)/(x*x+y*y)));return hypot(px-t*x,py-t*y)}
        for (points,closed) in paths where !points.isEmpty{let vertices=closed ? points+[points[0]]:points;for (a,b) in zip(vertices,vertices.dropFirst()) where distance(a,b)<=limit{return true}};return false
    }
}
public struct AdvancedAffine:Codable,Equatable,Sendable{
    public var a:Double;public var b:Double;public var c:Double;public var d:Double;public var tx:Double;public var ty:Double
    public init(a:Double=1,b:Double=0,c:Double=0,d:Double=1,tx:Double=0,ty:Double=0){self.a=a;self.b=b;self.c=c;self.d=d;self.tx=tx;self.ty=ty}
    public var isValid:Bool{[a,b,c,d].allSatisfy{$0.isFinite && abs($0)<=128} && [tx,ty].allSatisfy{$0.isFinite && abs($0)<=16} && abs(a*d-b*c)>=1e-6}
    public func map(_ p:DrawingPoint)->DrawingPoint{var q=p;q.x=a*p.x+c*p.y+tx;q.y=b*p.x+d*p.y+ty;return q}
    public func after(_ inner:AdvancedAffine)->AdvancedAffine{AdvancedAffine(a:a*inner.a+c*inner.b,b:b*inner.a+d*inner.b,c:a*inner.c+c*inner.d,d:b*inner.c+d*inner.d,tx:a*inner.tx+c*inner.ty+tx,ty:b*inner.tx+d*inner.ty+ty)}
    public func inverse()->AdvancedAffine?{let det=a*d-b*c;guard abs(det)>1e-6 else{return nil};return AdvancedAffine(a:d/det,b:-b/det,c:-c/det,d:a/det,tx:(c*ty-d*tx)/det,ty:(b*tx-a*ty)/det)}
    public static func physical(width:Int,height:Int,translation:GeometryPoint,scaleX:Double,scaleY:Double,rotation:Double,skewX:Double,skewY:Double,pivot:GeometryPoint)throws->AdvancedAffine{let theta=rotation*Double.pi/180,co=cos(theta),si=sin(theta),w=Double(width),h=Double(height);let a=co*scaleX-si*scaleY*skewY,b=si*scaleX+co*scaleY*skewY,c=co*scaleX*skewX-si*scaleY,d=si*scaleX*skewX+co*scaleY;let result=AdvancedAffine(a:a,b:b*w/h,c:c*h/w,d:d,tx:(pivot.x+translation.x-a*pivot.x-c*pivot.y)/w,ty:(pivot.y+translation.y-b*pivot.x-d*pivot.y)/h);guard result.isValid else{throw AdvancedVector.VectorError.invalid};return result}
}

/// Session-local Pen input. Physical canvas pixels, not screen pixels.
/// Placing or dragging anchors changes this draft only. Finishing inserts
/// exactly one ordinary editable cubic path into the drawing's Undo history.
public struct VectorPenDraft: Equatable, Sendable {
    public private(set) var nodes: [GeometryNode] = []
    public init() {}
    public static func anchor(at point: GeometryPoint, draggedTo end: GeometryPoint,
                              pixelsPerDocumentPixel scale: Double) -> GeometryNode? {
        guard scale.isFinite, scale > 0, point.valid, end.valid else { return nil }
        let delta = end - point
        guard delta.length * scale >= 4 else { return GeometryNode(point: point) }
        return GeometryNode(point: point, incoming: point - delta, outgoing: end, mode: "symmetric")
    }
    public mutating func append(_ node: GeometryNode, width: Int, height: Int) -> Bool {
        guard width > 0, height > 0, nodes.count < 2048, node.isValid(),
              (0...Double(width)).contains(node.point.x), (0...Double(height)).contains(node.point.y),
              [node.incoming,node.outgoing].compactMap({$0}).allSatisfy({
                  (-2...3).contains($0.x / Double(width)) && (-2...3).contains($0.y / Double(height))
              }), nodes.last.map({($0.point - node.point).length > 0.00001}) ?? true else { return false }
        nodes.append(node); return true
    }
    public mutating func removeLast() { if !nodes.isEmpty { nodes.removeLast() } }
    public func path(closed: Bool) -> GeometryPath? {
        let p = GeometryPath(nodes: nodes, closed: closed)
        guard p.isValid() else { return nil }; return p
    }
}

// Editable SVG paths, not flattened samples. Quadratics use exact cubic
// degree elevation; elliptical arcs use at most 22.5° per fitted cubic span.
public enum EditableSvgCurves {
    public static func encode(_ paths:[GeometryPath],width:Double=1,height:Double=1)->String{
        func value(_ n:Double)->String{n==0 ? "0":String(n)}
        func pair(_ p:GeometryPoint)->String{value(p.x*width)+" "+value(p.y*height)}
        return paths.compactMap{p -> String? in
            guard p.isValid(),let first=p.nodes.first else{return nil}
            var d="M "+pair(first.point)
            for i in 0..<(p.closed ? p.nodes.count:p.nodes.count-1){
                let a=p.nodes[i],b=p.nodes[(i+1)%p.nodes.count]
                if a.outgoing != nil || b.incoming != nil{d+=" C "+pair(a.outgoing ?? a.point)+" "+pair(b.incoming ?? b.point)+" "+pair(b.point)}
                else if i+1<p.nodes.count{d+=" L "+pair(b.point)}
            };return d+(p.closed ? " Z":"")
        }.joined(separator:" ")
    }
    public static func ellipse(x:Double,y:Double,rx:Double,ry:Double)throws->GeometryRegion{
        guard rx>0,ry>0 else{throw AdvancedVector.VectorError.invalid}
        return try parse("M \(x+rx) \(y) A \(rx) \(ry) 0 1 1 \(x-rx) \(y) A \(rx) \(ry) 0 1 1 \(x+rx) \(y) Z")
    }
    public static func rectangle(x:Double,y:Double,width w:Double,height h:Double,rx rx0:Double=0,ry ry0:Double=0)throws->GeometryRegion{
        guard w>0,h>0,rx0>=0,ry0>=0 else{throw AdvancedVector.VectorError.invalid}
        let rx=min(w/2,rx0),ry=min(h/2,ry0)
        if rx==0 || ry==0{return try parse("M \(x) \(y) H \(x+w) V \(y+h) H \(x) Z")}
        let c="A \(rx) \(ry) 0 0 1 "
        return try parse("M \(x+rx) \(y) H \(x+w-rx) \(c)\(x+w) \(y+ry) V \(y+h-ry) \(c)\(x+w-rx) \(y+h) H \(x+rx) \(c)\(x) \(y+h-ry) V \(y+ry) \(c)\(x+rx) \(y) Z")
    }
    public static func parse(_ data:String)throws->GeometryRegion {
        let bytes=Array(data.utf8),bad=DrawingGeometryError.invalid("Invalid or oversized editable SVG path")
        guard !bytes.isEmpty,bytes.count<=200_000 else{throw bad}
        var i=0
        func skip(){while i<bytes.count && [9,10,13,32,44].contains(bytes[i]){i+=1}}
        func digit(_ b:UInt8)->Bool{b>=48 && b<=57}
        func value()throws->Double{
            skip();let begin=i
            if i<bytes.count && (bytes[i]==43 || bytes[i]==45){i+=1}
            var n=0
            while i<bytes.count && digit(bytes[i]){i+=1;n+=1}
            if i<bytes.count && bytes[i]==46{i+=1;while i<bytes.count && digit(bytes[i]){i+=1;n+=1}}
            guard n>0 else{throw bad}
            if i<bytes.count && (bytes[i]==101 || bytes[i]==69){i+=1
                if i<bytes.count && (bytes[i]==43 || bytes[i]==45){i+=1}
                let b=i;while i<bytes.count && digit(bytes[i]){i+=1};guard b<i else{throw bad}
            }
            guard let x=Double(String(decoding:bytes[begin..<i],as:UTF8.self)),x.isFinite,abs(x)<=1e6 else{throw bad};return x
        }
        func flag()throws->Bool{skip();guard i<bytes.count,bytes[i]==48 || bytes[i]==49 else{throw bad};defer{i+=1};return bytes[i]==49}
        var current=GeometryPoint(x:0,y:0),start=current,op:UInt8=0,begun=false
        var lastC:GeometryPoint?,lastQ:GeometryPoint?,contours=[GeometryPath](),nodes=[GeometryNode](),total=0,commands=0
        func append(_ n:GeometryNode)throws{total+=1;guard n.isValid(),nodes.count<2048,total<=4096 else{throw bad};nodes.append(n)}
        func flush(_ closed:Bool)throws{
            if nodes.count>=2{
                if closed && nodes.count>=3 && nodes[0].point==nodes.last!.point{let dup=nodes.removeLast();nodes[0].incoming=dup.incoming}
                var p=GeometryPath(nodes:nodes,closed:false)
                if closed && nodes.count==2{p=try DrawingGeometry.insertNode(path:p,segment:0,t:0.5)}
                p.closed=closed;guard contours.count<64 else{throw bad};contours.append(p)
            };nodes=[]
        }
        func xy(_ rel:Bool)throws->GeometryPoint{let p=try GeometryPoint(x:value(),y:value());return rel ? p+current:p}
        func anchor()throws{if nodes.isEmpty{start=current;try append(.init(point:current))}}
        func line(_ p:GeometryPoint)throws{try anchor();try append(.init(point:p));current=p}
        func cubic(_ a:GeometryPoint,_ b:GeometryPoint,_ p:GeometryPoint)throws{
            try anchor();nodes[nodes.count-1].outgoing=a;try append(.init(point:p,incoming:b));current=p
        }
        func arc(_ rx0:Double,_ ry0:Double,_ phi:Double,_ large:Bool,_ sweep:Bool,_ end:GeometryPoint)throws{
            guard rx0>=0,ry0>=0 else{throw bad};if current==end{return}
            if rx0==0 || ry0==0{try line(end);return}
            var rx=rx0,ry=ry0;let angle=phi.truncatingRemainder(dividingBy:360)*Double.pi/180,co=cos(angle),si=sin(angle)
            let d=(current-end)*0.5,x=co*d.x+si*d.y,y = -si*d.x+co*d.y,factor=hypot(x/rx,y/ry)
            guard factor.isFinite,factor>0 else{throw bad}
            if factor>1{rx*=factor;ry*=factor};let u=x/rx,v=y/ry,unit=u*u+v*v
            guard unit>0,unit.isFinite else{throw bad}
            let coeff=(large==sweep ? -1.0:1.0)*sqrt(max(0,(1-unit)/unit)),cxp=coeff*rx*v,cyp = -coeff*ry*u
            let mid=(current+end)*0.5,center=GeometryPoint(x:mid.x+co*cxp-si*cyp,y:mid.y+si*cxp+co*cyp)
            let u1=GeometryPoint(x:(x-cxp)/rx,y:(y-cyp)/ry),u2=GeometryPoint(x:(-x-cxp)/rx,y:(-y-cyp)/ry)
            let theta=atan2(u1.y,u1.x);var delta=atan2(u1.cross(u2),u1.dot(u2));if sweep && delta<0{delta+=2*Double.pi};if !sweep && delta>0{delta-=2*Double.pi}
            guard delta.isFinite else{throw bad}
            let steps=min(16,max(1,Int(ceil(abs(delta)/(Double.pi/8))))),dt=delta/Double(steps),k=4.0/3*tan(dt/4)
            func mapped(_ t:Double)->GeometryPoint{.init(x:center.x+co*rx*cos(t)-si*ry*sin(t),y:center.y+si*rx*cos(t)+co*ry*sin(t))}
            func tangent(_ t:Double)->GeometryPoint{.init(x: -co*rx*sin(t)-si*ry*cos(t),y: -si*rx*sin(t)+co*ry*cos(t))}
            for j in 0..<steps{let t=theta+Double(j)*dt,next=t+dt,p=j==steps-1 ? end:mapped(next)
                try cubic(current+tangent(t)*k,p-tangent(next)*k,p)}
        }
        while true{
            skip();if i>=bytes.count{break}
            let b=bytes[i];if (65...90).contains(b) || (97...122).contains(b){op=b;i+=1}else if op==0 || op==90 || op==122{throw bad}
            commands+=1;guard commands<=8192 else{throw bad};let rel=op>=97,cmd=rel ? op-32:op
            guard begun || cmd==77 else{throw bad};var nextC:GeometryPoint?,nextQ:GeometryPoint?
            switch cmd {
            case 77:let p=try xy(rel);try flush(false);current=p;start=p;try append(.init(point:p));begun=true;op=rel ? 108:76
            case 76:try line(xy(rel))
            case 72:try line(.init(x:value()+(rel ? current.x:0),y:current.y))
            case 86:try line(.init(x:current.x,y:value()+(rel ? current.y:0)))
            case 67:let a=try xy(rel),b=try xy(rel),p=try xy(rel);try cubic(a,b,p);nextC=b
            case 83:let a=lastC.map{current*2-$0} ?? current,b=try xy(rel),p=try xy(rel);try cubic(a,b,p);nextC=b
            case 81,84:let q=try cmd==81 ? xy(rel):(lastQ.map{current*2-$0} ?? current),p=try xy(rel)
                try cubic(current+(q-current)*(2.0/3.0),p+(q-p)*(2.0/3.0),p);nextQ=q
            case 65:let rx=try value(),ry=try value(),phi=try value(),lg=try flag(),sw=try flag();try arc(rx,ry,phi,lg,sw,xy(rel))
            case 90:try flush(true);current=start
            default:throw bad
            };lastC=nextC;lastQ=nextQ
        }
        try flush(false);let r=GeometryRegion(contours:contours);guard r.isValid()else{throw bad};return r
    }
}
