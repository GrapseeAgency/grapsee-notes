import Foundation

/// Strict, bounded offline geometry-only OBJ subset. No companion files,
/// network resources, texture references or scripts.
public enum AdvancedObjPreview {
    public enum PreviewError:LocalizedError{
        case invalid(String)
        public var errorDescription:String?{switch self{case .invalid(let message):return message}}
    }
    private struct V {
        let x,y,z:Double
        static func +(_ a:Self,_ b:Self)->Self{.init(x:a.x+b.x,y:a.y+b.y,z:a.z+b.z)}
        static func -(_ a:Self,_ b:Self)->Self{.init(x:a.x-b.x,y:a.y-b.y,z:a.z-b.z)}
        static func *(_ a:Self,_ b:Double)->Self{.init(x:a.x*b,y:a.y*b,z:a.z*b)}
        func dot(_ b:Self)->Double{x*b.x+y*b.y+z*b.z}
        func cross(_ b:Self)->Self{.init(x:y*b.z-z*b.y,y:z*b.x-x*b.z,z:x*b.y-y*b.x)}
        var length:Double{sqrt(dot(self))}
    }
    private struct T {let a,b,c:Int}
    private struct P {let x,y,z:Double}
    public struct Result:Equatable,Sendable{
        public let width,height:Int
        /// Straight ARGB, transparent background.
        public let pixels:[UInt32]
        public let vertexCount,triangleCount:Int
    }
    public static func render(_ data:Data,width:Int=640,height:Int=640,yaw:Double=35,pitch:Double=25)throws->Result{
        guard (1...4*1024*1024).contains(data.count),let source=String(data:data,encoding:.utf8),
              (64...1024).contains(width),(64...1024).contains(height),yaw.isFinite,pitch.isFinite,
              (-180...180).contains(yaw),(-89...89).contains(pitch) else{throw PreviewError.invalid("Choose a simple UTF-8 OBJ under 4 MiB and valid preview dimensions.")}
        var vertices:[V]=[],triangles:[T]=[]
        for (number,raw) in source.split(whereSeparator:\.isNewline).enumerated(){
            guard raw.utf8.count<=2048 else{throw PreviewError.invalid("OBJ line exceeds the supported limit.")}
            let line=raw.split(separator:"#",maxSplits:1,omittingEmptySubsequences:false).first ?? ""
            let fields=line.split(whereSeparator:\.isWhitespace)
            guard let command=fields.first else{continue}
            switch command{
            case "v":
                guard fields.count==4,vertices.count<8192,
                      let x=Double(fields[1]),let y=Double(fields[2]),let z=Double(fields[3]),
                      [x,y,z].allSatisfy({$0.isFinite&&abs($0)<=1_000_000}) else{throw PreviewError.invalid("Invalid or over-limit vertex at OBJ record \(number+1).")}
                vertices.append(.init(x:x,y:y,z:z))
            case "f":
                guard (4...33).contains(fields.count),vertices.count>=3 else{throw PreviewError.invalid("Use faces with 3–32 existing vertex indices.")}
                var indices:[Int]=[]
                for field in fields.dropFirst(){
                    guard let rawIndex=Int(field),rawIndex != 0,abs(Double(rawIndex))<=Double(vertices.count) else{throw PreviewError.invalid("Only bare positive or relative vertex indices are accepted. No UV/normal references.")}
                    let index=rawIndex>0 ? rawIndex-1:vertices.count+rawIndex
                    guard vertices.indices.contains(index)else{throw PreviewError.invalid("OBJ face references a missing vertex.")}
                    indices.append(index)
                }
                guard Set(indices).count==indices.count else{throw PreviewError.invalid("OBJ face contains repeated vertices.")}
                let original=indices.map{vertices[$0]},origin=original[0]
                let span=original.map{($0-origin).length}.max() ?? 0
                guard span>1e-10 else{throw PreviewError.invalid("Degenerate OBJ face.")}
                let points=original.map{($0-origin)*(1/span)}
                let base=points[1]-points[0]
                guard let normal=points.dropFirst(2).map({base.cross($0-points[0])}).first(where:{$0.length>1e-8})else{throw PreviewError.invalid("Collinear OBJ face.")}
                let n=normal*(1/normal.length)
                guard points.allSatisfy({abs(($0-points[0]).dot(n))<1e-5})else{throw PreviewError.invalid("Only planar OBJ faces are supported.")}
                // Every vertex must lie on the same inner side of every edge.
                var sign=0.0
                for i in points.indices{
                    let edge=points[(i+1)%points.count]-points[i]
                    guard edge.length>1e-8 else{throw PreviewError.invalid("Degenerate OBJ edge.")}
                    for j in points.indices where j != i && j != (i+1)%points.count{
                        let c=edge.cross(points[j]-points[i]).dot(n)
                        if abs(c)>1e-8{if sign==0{sign=c>0 ? 1:-1};guard sign*c>0 else{throw PreviewError.invalid("Only convex ordered OBJ polygons are supported.")}}
                    }
                }
                guard sign != 0,triangles.count+indices.count-2<=16384 else{throw PreviewError.invalid("OBJ triangle budget exceeded.")}
                for i in 1..<(indices.count-1){
                    let area=(points[i]-points[0]).cross(points[i+1]-points[0]).length
                    guard area>1e-10 else{throw PreviewError.invalid("OBJ face would produce a degenerate triangle.")}
                    triangles.append(.init(a:indices[0],b:indices[i],c:indices[i+1]))
                }
            default:
                throw PreviewError.invalid("Unsupported OBJ directive '\(String(command.prefix(20)))'. Export geometry-only vertices and faces without materials, textures or companion files.")
            }
        }
        guard vertices.count>=3,!triangles.isEmpty else{throw PreviewError.invalid("OBJ has no renderable faces.")}
        let used=Set(triangles.flatMap{[$0.a,$0.b,$0.c]})
        let bounds=used.map{vertices[$0]}
        guard let first=bounds.first else{throw PreviewError.invalid("OBJ has no renderable faces.")}
        var lo=first,hi=first
        for v in bounds{lo = .init(x:min(lo.x,v.x),y:min(lo.y,v.y),z:min(lo.z,v.z));hi = .init(x:max(hi.x,v.x),y:max(hi.y,v.y),z:max(hi.z,v.z))}
        let centre=(lo+hi)*0.5,span=max(hi.x-lo.x,hi.y-lo.y,hi.z-lo.z)
        guard span>1e-10 else{throw PreviewError.invalid("OBJ has no nonzero geometry.")}
        let a=yaw*Double.pi/180,b=pitch*Double.pi/180,ca=cos(a),sa=sin(a),cb=cos(b),sb=sin(b)
        let rotated=vertices.map{v->V in let q=(v-centre)*(1/span),x=q.x*ca+q.z*sa,z=q.z*ca-q.x*sa;return .init(x:x,y:q.y*cb-z*sb,z:q.y*sb+z*cb)}
        let projected=used.map{rotated[$0]}
        let minX=projected.map(\.x).min()!,maxX=projected.map(\.x).max()!,minY=projected.map(\.y).min()!,maxY=projected.map(\.y).max()!
        let extentX=maxX-minX,extentY=maxY-minY
        guard extentX>1e-7,extentY>1e-7 else{throw PreviewError.invalid("The selected viewing angle collapses the mesh.")}
        let scale=min((Double(width)-16)/extentX,(Double(height)-16)/extentY)
        let points=rotated.map{v in P(x:Double(width)/2+(v.x-(minX+maxX)/2)*scale,y:Double(height)/2-(v.y-(minY+maxY)/2)*scale,z:v.z)}
        var pixels=[UInt32](repeating:0,count:width*height),depth=[Double](repeating:-Double.infinity,count:width*height)
        var work=0
        for t in triangles{
            let p=points[t.a],q=points[t.b],r=points[t.c]
            let denominator=(q.y-r.y)*(p.x-r.x)+(r.x-q.x)*(p.y-r.y)
            if abs(denominator)<1e-9{continue}
            let x0=max(0,Int(floor(min(p.x,q.x,r.x)))),x1=min(width-1,Int(ceil(max(p.x,q.x,r.x))))
            let y0=max(0,Int(floor(min(p.y,q.y,r.y)))),y1=min(height-1,Int(ceil(max(p.y,q.y,r.y))))
            guard x0<=x1,y0<=y1 else{continue}
            work+=(x1-x0+1)*(y1-y0+1)
            guard work<=40_000_000 else{throw PreviewError.invalid("OBJ preview is too complex for the bounded offline renderer. Simplify geometry first.")}
            let normal=(rotated[t.b]-rotated[t.a]).cross(rotated[t.c]-rotated[t.a])
            let light=V(x:0.3,y:0.55,z:0.78)
            let shade=0.40+0.58*min(1,abs(normal.dot(light)/(normal.length*light.length)))
            let red=UInt32((222*shade).rounded()),green=UInt32((201*shade).rounded()),blue=UInt32((165*shade).rounded())
            let color:UInt32=0xff000000 | red<<16 | green<<8 | blue
            for y in y0...y1{let cy=Double(y)+0.5
                for x in x0...x1{let cx=Double(x)+0.5
                    let u=((q.y-r.y)*(cx-r.x)+(r.x-q.x)*(cy-r.y))/denominator
                    let v=((r.y-p.y)*(cx-r.x)+(p.x-r.x)*(cy-r.y))/denominator,w=1-u-v
                    guard u >= -1e-8,v >= -1e-8,w >= -1e-8 else{continue}
                    let z=u*p.z+v*q.z+w*r.z,i=y*width+x
                    if z>depth[i]{depth[i]=z;pixels[i]=color}
                }
            }
        }
        guard pixels.contains(where:{$0 != 0})else{throw PreviewError.invalid("OBJ has no visible projected surface.")}
        return .init(width:width,height:height,pixels:pixels,vertexCount:vertices.count,triangleCount:triangles.count)
    }
}
