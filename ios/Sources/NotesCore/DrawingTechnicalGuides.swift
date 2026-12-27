import Foundation
public struct GeometryRulerTick:Equatable,Sendable{
    public let position:Double;public let value:Double;public let major:Bool
    public init(position:Double,value:Double,major:Bool){self.position=position;self.value=value;self.major=major}
}
public enum DrawingTechnicalGuides{
    private static let eps=1e-8
    private static func line(_ a:GeometryPoint,_ b:GeometryPoint)->GeometryPath{.init(nodes:[.init(point:a),.init(point:b)],closed:false)}
    private static func check(_ r:GeometryRect)throws{guard r.valid,r.width>0,r.height>0 else{throw DrawingGeometryError.invalid("Invalid guide bounds")}}
    private static func clip(_ r:GeometryRect,_ o:GeometryPoint,_ d:GeometryPoint,_ ray:Bool=false)->GeometryPath?{
        var lo=ray ? 0.0:-Double.infinity,hi=Double.infinity
        func bound(_ v:Double,_ delta:Double,_ m:Double,_ M:Double)->Bool{if abs(delta)<eps{return (m-eps...M+eps).contains(v)};let a=(m-v)/delta,b=(M-v)/delta;lo=max(lo,min(a,b));hi=min(hi,max(a,b));return hi-lo>eps}
        guard bound(o.x,d.x,r.x,r.x+r.width),bound(o.y,d.y,r.y,r.y+r.height),lo.isFinite,hi.isFinite else{return nil};return line(o+d*lo,o+d*hi)
    }
    public static func grid(rect:GeometryRect,type:String,spacingX:Double,spacingY:Double?=nil,divisions:Int=1)throws->[GeometryPath]{
        try check(rect);let syInput=spacingY ?? spacingX
        guard ["square","rectangular","isometric","custom"].contains(type),spacingX.isFinite,syInput.isFinite,spacingX>0,syInput>0,(1...32).contains(divisions)else{throw DrawingGeometryError.invalid("Invalid grid spacing or divisions")}
        let sx=spacingX/Double(divisions),sy=(type=="square" ? spacingX:syInput)/Double(divisions);var lines:[GeometryPath]=[]
        if type=="isometric"{let center=rect.center,extent=hypot(rect.width,rect.height)/2
            let size=ceil(extent/sx);guard size.isFinite,size<=512 else{throw DrawingGeometryError.invalid("Grid too dense; increase spacing")};let count=Int(size)
            for a in [Double.pi/6,Double.pi/2,5*Double.pi/6]{let d=GeometryPoint(x:cos(a),y:sin(a)),n=GeometryPoint(x:-d.y,y:d.x);for i in -count...count{if let l=clip(rect,center+n*(Double(i)*sx),d){lines.append(l)}}}
        }else{let nx=floor(rect.width/sx),ny=floor(rect.height/sy);guard nx.isFinite,ny.isFinite,nx+ny<=2046 else{throw DrawingGeometryError.invalid("Grid too dense; increase spacing")}
            for i in 0...Int(nx){let x=rect.x+Double(i)*sx;lines.append(line(.init(x:x,y:rect.y),.init(x:x,y:rect.y+rect.height)))}
            for i in 0...Int(ny){let y=rect.y+Double(i)*sy;lines.append(line(.init(x:rect.x,y:y),.init(x:rect.x+rect.width,y:y)))}}
        guard lines.count<=2048 else{throw DrawingGeometryError.invalid("Grid line limit exceeded")};return lines
    }
    public static func perspective(rect:GeometryRect,kind:String,vanishingPoints:[GeometryPoint],divisions:Int=8,horizon:Bool=true,angle:Double=0)throws->[GeometryPath]{
        try check(rect);let count:Int
        switch kind{case "one","1-point","curved":count=1;case "two","2-point":count=2;case "three","3-point":count=3;default:throw DrawingGeometryError.invalid("Unknown perspective")}
        guard vanishingPoints.count==count,vanishingPoints.allSatisfy(\.valid),Set(vanishingPoints).count==count,(2...32).contains(divisions),angle.isFinite else{throw DrawingGeometryError.invalid("Invalid perspective")}
        var lines:[GeometryPath]=[],perimeter:[GeometryPoint]=[],seen=Set<GeometryPoint>()
        let theta=angle*Double.pi/180,w=rect.width,h=rect.height
        for i in 0...divisions{let t=Double(i)/Double(divisions)
            let p:[GeometryPoint]=[.init(x:rect.x+t*w,y:rect.y),.init(x:rect.x+t*w,y:rect.y+h),.init(x:rect.x,y:rect.y+t*h),.init(x:rect.x+w,y:rect.y+t*h)]
            for v in p where seen.insert(v).inserted{perimeter.append(v)}}
        for v in vanishingPoints{for p in perimeter{let d=p-v;if d.length<eps{continue}
            if kind=="curved"{let normal=GeometryPoint(x:-d.y,y:d.x)*(0.24*(d.x*d.y>=0 ? 1:-1)),control=(v+p)*0.5+normal;var prev=v
                for i in 1...24{let t=Double(i)/24,one=1-t,q=v*(one*one)+control*(2*one*t)+p*(t*t);if let l=clipSegment(rect,prev,q){lines.append(l)};prev=q}}
            else if let l=clip(rect,v,d,true){lines.append(l)}}}
        if horizon{let center=vanishingPoints[0],d:GeometryPoint
            if count>1{let delta=vanishingPoints[1]-center,t=atan2(delta.y,delta.x)+theta;d=GeometryPoint(x:cos(t),y:sin(t))}else{d=GeometryPoint(x:cos(theta),y:sin(theta))}
            if let l=clip(rect,center,d){lines.append(l)}}
        if count==1 && kind != "curved"{let v=vanishingPoints[0],d=GeometryPoint(x:cos(theta),y:sin(theta)),n=GeometryPoint(x:-d.y,y:d.x)
            let corners:[GeometryPoint]=[.init(x:rect.x,y:rect.y),.init(x:rect.x+w,y:rect.y),.init(x:rect.x,y:rect.y+h),.init(x:rect.x+w,y:rect.y+h)]
            let depths=corners.map{($0-v).dot(n)};for extent in [depths.min()!,depths.max()!]{for i in 1...divisions{if let l=clip(rect,v+n*(extent/Double(i)),d){lines.append(l)}}}}
        guard lines.count<=4096 else{throw DrawingGeometryError.invalid("Perspective guide exceeds line limit")};return lines.reduce(into:[]){if !$0.contains($1){$0.append($1)}}
    }
    private static func clipSegment(_ r:GeometryRect,_ a:GeometryPoint,_ b:GeometryPoint)->GeometryPath?{
        let d=b-a;guard d.length>=eps,let ray=clip(r,a,d,true)else{return nil}
        let v=ray.nodes[0].point,w=ray.nodes[1].point,den=d.dot(d),lo=min(1,max(0,(v-a).dot(d)/den)),hi=min(1,max(0,(w-a).dot(d)/den));return hi-lo>eps ? line(a+d*lo,a+d*hi):nil
    }
    public static func snap(point:GeometryPoint,guides:[GeometryPath],tolerance:Double)throws->GeometryPoint{
        guard point.valid,tolerance.isFinite,tolerance>=0,guides.count<=4096 else{throw DrawingGeometryError.invalid("Invalid snap")};var best=point,distance=tolerance*tolerance,processed=0
        for path in guides{let p=try DrawingGeometry.flatten(path:path,tolerance:0.2);for i in 0..<max(0,p.count-(path.closed ? 0:1)){
            processed+=1;guard processed<=32768 else{throw DrawingGeometryError.invalid("Guide snapping complexity exceeds bound")}
            let a=p[i],b=p[(i+1)%p.count],v=b-a,n=v.dot(v),q=n<=eps*eps ? a:a+v*min(1,max(0,(point-a).dot(v)/n)),e=point-q,ds=e.dot(e);if ds<distance{distance=ds;best=q}}};return best
    }
    public static func snapGrid(point:GeometryPoint,origin:GeometryPoint,spacingX:Double,spacingY:Double?=nil,divisions:Int=1,tolerance:Double)throws->GeometryPoint{
        let syInput=spacingY ?? spacingX;guard point.valid,origin.valid,spacingX.isFinite,syInput.isFinite,spacingX>0,syInput>0,(1...32).contains(divisions),tolerance.isFinite,tolerance>=0 else{throw DrawingGeometryError.invalid("Invalid grid snap")}
        let sx=spacingX/Double(divisions),sy=syInput/Double(divisions),q=GeometryPoint(x:origin.x+((point.x-origin.x)/sx).rounded()*sx,y:origin.y+((point.y-origin.y)/sy).rounded()*sy)
        return q.valid && (q-point).length<=tolerance ? q:point
    }
    public static func smartSnap(point:GeometryPoint,guides:[GeometryPath],tolerance:Double)throws->GeometryPoint{
        guard point.valid,tolerance.isFinite,tolerance>=0,guides.count<=4096 else{throw DrawingGeometryError.invalid("Invalid smart snap")}
        struct Candidate{let a:GeometryPoint;let b:GeometryPoint;let d:Double};var candidates:[Candidate]=[],processed=0
        for path in guides{let p=try DrawingGeometry.flatten(path:path,tolerance:0.2);for i in 0..<max(0,p.count-(path.closed ? 0:1)){
            processed+=1;guard processed<=32768 else{throw DrawingGeometryError.invalid("Guide snapping complexity exceeds bound")};let a=p[i],b=p[(i+1)%p.count],d=DrawingGeometry.distanceToSegment(p:point,a:a,b:b);if d<=tolerance{candidates.append(.init(a:a,b:b,d:d))}}}
        let nearest=Array(candidates.sorted{$0.d<$1.d}.prefix(64));var best:GeometryPoint?=nil,bestDistance=tolerance
        for i in nearest.indices{for j in i+1..<nearest.count{let a=nearest[i],b=nearest[j],u=a.b-a.a,v=b.b-b.a,den=u.cross(v);if abs(den)<=eps*max(1,u.length*v.length){continue}
            let d=b.a-a.a,s=d.cross(v)/den,t=d.cross(u)/den;if !(-eps...1+eps).contains(s) || !(-eps...1+eps).contains(t){continue}
            let q=a.a+u*s,distance=(q-point).length;if distance<=bestDistance{best=q;bestDistance=distance}}}
        if let best{return best};return try snap(point:point,guides:guides,tolerance:tolerance)
    }
    public static func reflect(point:GeometryPoint,origin:GeometryPoint,angle:Double)throws->GeometryPoint{
        guard point.valid,origin.valid,angle.isFinite else{throw DrawingGeometryError.invalid("Invalid symmetry axis")};let a=angle*Double.pi/180,axis=GeometryPoint(x:cos(a),y:sin(a)),d=point-origin;return origin+axis*(2*d.dot(axis))-d
    }
    public static func rulerTicks(length:Double,dpi:Double,unit:String,majorStep:Double,minorDivisions:Int=5,scale:Double=1)throws->[GeometryRulerTick]{
        guard length.isFinite,length>0,length<=1e6,majorStep.isFinite,majorStep>0,(1...20).contains(minorDivisions)else{throw DrawingGeometryError.invalid("Invalid ruler interval")}
        let step=majorStep/Double(minorDivisions),px=try convert(value:step,from:unit,to:"px",dpi:dpi,scale:scale),count=floor(length/px)
        guard px.isFinite,px>0,count.isFinite,count<=2048 else{throw DrawingGeometryError.invalid("Ruler tick limit exceeded")}
        return (0...Int(count)).map{.init(position:Double($0)*px,value:Double($0)*step,major:$0%minorDivisions==0)}
    }
    public static func convert(value:Double,from:String,to:String,dpi:Double,scale:Double=1)throws->Double{
        guard value.isFinite,dpi.isFinite,(1...2400).contains(dpi),scale.isFinite,(1e-6...1e6).contains(scale)else{throw DrawingGeometryError.invalid("Invalid DPI or scale")}
        func inches(_ u:String)throws->Double{switch u{case "px":return scale/dpi;case "mm":return 1/25.4;case "cm":return 1/2.54;case "m":return 100/2.54;case "in":return 1;case "pt":return 1/72;default:throw DrawingGeometryError.invalid("Unsupported unit")}}
        let r=try value*inches(from)/inches(to);guard r.isFinite else{throw DrawingGeometryError.invalid("Measurement overflow")};return r
    }
    public static func measure(a:GeometryPoint,b:GeometryPoint,dpi:Double,unit:String="px",scale:Double=1)throws->GeometryMeasurement{
        guard a.valid,b.valid else{throw DrawingGeometryError.invalid("Invalid measurement")};let d=b-a
        return try .init(length:convert(value:d.length,from:"px",to:unit,dpi:dpi,scale:scale),dx:convert(value:d.x,from:"px",to:unit,dpi:dpi,scale:scale),dy:convert(value:d.y,from:"px",to:unit,dpi:dpi,scale:scale),angle:atan2(d.y,d.x)*180/Double.pi)
    }
}

public struct DrawingRulerProjection:Equatable,Sendable {
    public var center:GeometryPoint,pointsPerPixel:Double,angle:Double
    public var pageWidth:Int,pageHeight:Int
    public init(center:GeometryPoint,pointsPerPixel:Double,angle:Double,pageWidth:Int,pageHeight:Int){self.center=center;self.pointsPerPixel=pointsPerPixel;self.angle=angle;self.pageWidth=pageWidth;self.pageHeight=pageHeight}
    /// Values along a screen edge, in the physical paper coordinates actually under that edge.
    /// Under a quarter turn the horizontal ruler measures Y, not fictitious X.
    public func edge(horizontal:Bool,span:Double,dpi:Double,unit:String,scale:Double)->(axis:String,ticks:[GeometryRulerTick])? {
        guard center.valid,pointsPerPixel.isFinite,pointsPerPixel>0,angle.isFinite,span.isFinite,(1...16000).contains(span),(1...8192).contains(pageWidth),(1...8192).contains(pageHeight),
              let unitPerPixel=try? DrawingTechnicalGuides.convert(value:1,from:"px",to:unit,dpi:dpi,scale:scale),unitPerPixel>0 else{return nil}
        let c=cos(angle),s=sin(angle),dx=horizontal ? c:s,dy=horizontal ? -s:c,useX=abs(dx)>=abs(dy)
        let originX=Double(pageWidth)/2+(-c*center.x-s*center.y)/pointsPerPixel
        let originY=Double(pageHeight)/2+(s*center.x-c*center.y)/pointsPerPixel
        let from=(useX ? originX:originY)*unitPerPixel,rate=(useX ? dx:dy)*unitPerPixel/pointsPerPixel,end=from+rate*span
        let low=max(0,min(from,end)),high=min(Double(useX ? pageWidth:pageHeight)*unitPerPixel,max(from,end))
        guard low<=high else{return (useX ? "X":"Y",[])}
        let target=abs(rate)*58,base=pow(10,floor(log10(target))),m=target/base
        let major=(m<=1 ? 1.0:m<=2 ? 2.0:m<=5 ? 5.0:10.0)*base,step=major/5
        let first=ceil(low/step-1e-9),last=floor(high/step+1e-9)
        guard first.isFinite,last.isFinite,first>=0,last>=first,last-first<4096,last<Double(Int.max/2) else{return (useX ? "X":"Y",[])}
        let ticks=(Int(first)...Int(last)).map{n->GeometryRulerTick in
            let value=Double(n)*step
            return GeometryRulerTick(position:(value-from)/rate,value:value,major:n%5==0)
        }
        return (useX ? "X":"Y",ticks)
    }
}
