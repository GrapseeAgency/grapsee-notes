import Foundation
public enum AdvancedRasterWarp{
    private static let eps=1e-8
    private static func bounds(_ p:[UInt32],_ w:Int,_ h:Int,_ ow:Int,_ oh:Int)throws{guard (1...2048).contains(w),(1...2048).contains(h),(1...2048).contains(ow),(1...2048).contains(oh),p.count==w*h else{throw DrawingGeometryError.invalid("Warp requires a raster no larger than 2048 px per side")}}
    private static func target(_ p:GeometryPoint)->Bool{p.valid && abs(p.x)<=8192 && abs(p.y)<=8192}
    private static func sample(_ p:[UInt32],_ w:Int,_ h:Int,_ x:Double,_ y:Double)->UInt32{
        guard x.isFinite,y.isFinite,x >= -0.5000001,y >= -0.5000001,x<=Double(w)-0.4999999,y<=Double(h)-0.4999999 else{return 0}
        let px=min(Double(w-1),max(0,x)),py=min(Double(h-1),max(0,y)),ix=Int(floor(px)),iy=Int(floor(py)),jx=min(w-1,ix+1),jy=min(h-1,iy+1)
        if abs(px-px.rounded())<1e-7 && abs(py-py.rounded())<1e-7{return p[Int(py.rounded())*w+Int(px.rounded())]}
        let tx=px-Double(ix),ty=py-Double(iy),a=p[iy*w+ix],b=p[iy*w+jx],c=p[jy*w+ix],d=p[jy*w+jx]
        func channel(_ v:UInt32,_ s:Int)->Double{Double((v>>s)&255)}
        let aa=channel(a,24)*(1-tx)*(1-ty),ab=channel(b,24)*tx*(1-ty),ac=channel(c,24)*(1-tx)*ty,ad=channel(d,24)*tx*ty,alpha=aa+ab+ac+ad
        if alpha<=eps{return 0}
        func color(_ s:Int)->UInt32{let weighted=channel(a,s)*aa+channel(b,s)*ab+channel(c,s)*ac+channel(d,s)*ad;return UInt32(min(255,max(0,(weighted/alpha).rounded())))}
        let av=UInt32(min(255,max(0,alpha.rounded())));return (av<<24)|(color(16)<<16)|(color(8)<<8)|color(0)
    }
    private static func convex(_ q:[GeometryPoint])->Bool{guard q.count==4,q.allSatisfy(target)else{return false};return q.indices.allSatisfy{i in (q[(i+1)%4]-q[i]).cross(q[(i+2)%4]-q[(i+1)%4])>eps}}
    private static func inverseHomography(_ q:[GeometryPoint])throws->[Double]{
        let uv:[(Double,Double)]=[(0,0),(1,0),(1,1),(0,1)];var a=Array(repeating:Array(repeating:0.0,count:9),count:8)
        for i in 0..<4{let x=q[i].x,y=q[i].y,u=uv[i].0,v=uv[i].1;a[i*2]=[u,v,1,0,0,0,-x*u,-x*v,x];a[i*2+1]=[0,0,0,u,v,1,-y*u,-y*v,y]}
        for col in 0..<8{let pivot=(col..<8).max{abs(a[$0][col])<abs(a[$1][col])}!;guard abs(a[pivot][col])>1e-10 else{throw DrawingGeometryError.invalid("Projective quadrilateral is singular")};a.swapAt(pivot,col)
            let f=a[col][col];for j in col...8{a[col][j]/=f};for i in 0..<8 where i != col{let z=a[i][col];for j in col...8{a[i][j]-=z*a[col][j]}}}
        let f=a.map{$0[8]}
        let inv=[f[4]-f[5]*f[7],f[2]*f[7]-f[1],f[1]*f[5]-f[2]*f[4],f[5]*f[6]-f[3],f[0]-f[2]*f[6],f[2]*f[3]-f[0]*f[5],f[3]*f[7]-f[4]*f[6],f[1]*f[6]-f[0]*f[7],f[0]*f[4]-f[1]*f[3]]
        let det=f[0]*inv[0]+f[1]*inv[3]+f[2]*inv[6],norm=inv.map{abs($0)}.max()!
        guard det.isFinite,abs(det)>1e-10,norm.isFinite,norm>0 else{throw DrawingGeometryError.invalid("Projective coefficients overflow or singular")};return inv.map{$0/norm}
    }
    public static func perspective(pixels:[UInt32],width:Int,height:Int,quad:[GeometryPoint],outputWidth:Int?=nil,outputHeight:Int?=nil)throws->[UInt32]{
        let ow=outputWidth ?? width,oh=outputHeight ?? height;try bounds(pixels,width,height,ow,oh);guard convex(quad)else{throw DrawingGeometryError.invalid("Use four ordered convex corners TL, TR, BR, BL without crossing")}
        let h=try inverseHomography(quad);var result=Array(repeating:UInt32(0),count:ow*oh);let xs=quad.map(\.x),ys=quad.map(\.y)
        let minX=max(0,min(ow,Int(floor(xs.min()!)))),maxX=max(0,min(ow,Int(ceil(xs.max()!)))),minY=max(0,min(oh,Int(floor(ys.min()!)))),maxY=max(0,min(oh,Int(ceil(ys.max()!))))
        for y in minY..<maxY{for x in minX..<maxX{let px=Double(x)+0.5,py=Double(y)+0.5,den=h[6]*px+h[7]*py+h[8];if abs(den)<1e-12{continue}
            let u=(h[0]*px+h[1]*py+h[2])/den,v=(h[3]*px+h[4]*py+h[5])/den;if (-eps...1+eps).contains(u),(-eps...1+eps).contains(v){result[y*ow+x]=sample(pixels,width,height,u*Double(width)-0.5,v*Double(height)-0.5)}}};return result
    }
    private static func intersect(_ a:GeometryPoint,_ b:GeometryPoint,_ c:GeometryPoint,_ d:GeometryPoint)->Bool{
        let u=b-a,v=d-c,q=c-a,den=u.cross(v)
        if abs(den)>eps{let t=q.cross(v)/den,s=q.cross(u)/den;return (-eps...1+eps).contains(t) && (-eps...1+eps).contains(s)}
        if abs(q.cross(u))>eps{return false};let len=u.dot(u);if len<eps{return true};let s=q.dot(u)/len,t=(d-a).dot(u)/len;return max(min(s,t),0)<=min(max(s,t),1)+eps
    }
    public static func mesh(pixels:[UInt32],width:Int,height:Int,columns:Int,rows:Int,points:[GeometryPoint],outputWidth:Int?=nil,outputHeight:Int?=nil)throws->[UInt32]{
        let ow=outputWidth ?? width,oh=outputHeight ?? height;try bounds(pixels,width,height,ow,oh)
        guard (2...8).contains(columns),(2...8).contains(rows),points.count==columns*rows,points.allSatisfy(target)else{throw DrawingGeometryError.invalid("Mesh requires 2..8 by 2..8 control grid")}
        func pt(_ c:Int,_ r:Int)->GeometryPoint{points[r*columns+c]}
        var outer=(0..<columns).map{pt($0,0)};outer += (1..<rows).map{pt(columns-1,$0)};outer += stride(from:columns-2,through:0,by:-1).map{pt($0,rows-1)};if rows>2{outer += stride(from:rows-2,through:1,by:-1).map{pt(0,$0)}}
        for i in outer.indices where i+2<outer.count{for j in i+2..<outer.count{if i==0 && j==outer.count-1{continue};guard !intersect(outer[i],outer[(i+1)%outer.count],outer[j],outer[(j+1)%outer.count])else{throw DrawingGeometryError.invalid("Mesh perimeter crosses itself")}}}
        var result=Array(repeating:UInt32(0),count:ow*oh),work=0
        for row in 0..<(rows-1){for col in 0..<(columns-1){let a=pt(col,row),tr=pt(col+1,row),br=pt(col+1,row+1),bl=pt(col,row+1),q=[a,tr,br,bl]
            guard convex(q)else{throw DrawingGeometryError.invalid("Mesh cell folded or degenerate")};let b=tr-a,c=bl-a,d=br-tr-bl+a,xs=q.map(\.x),ys=q.map(\.y)
            let minX=max(0,min(ow,Int(floor(xs.min()!)))),maxX=max(0,min(ow,Int(ceil(xs.max()!)))),minY=max(0,min(oh,Int(floor(ys.min()!)))),maxY=max(0,min(oh,Int(ceil(ys.max()!))))
            work+=(maxX-minX)*(maxY-minY);guard work<=16*1024*1024 else{throw DrawingGeometryError.invalid("Mesh inverse sampling work exceeds bound")}
            let det=b.cross(c)
            for y in minY..<maxY{for x in minX..<maxX{let p=GeometryPoint(x:Double(x)+0.5,y:Double(y)+0.5);if q.indices.contains(where:{(q[($0+1)%4]-q[$0]).cross(p-q[$0]) < -eps}){continue}
                let z=p-a;var s=z.cross(c)/det,t=b.cross(z)/det
                for _ in 0..<12{let f=a+b*s+c*t+d*(s*t)-p;if f.length<1e-7{break};let du=b+d*t,dv=c+d*s,den=du.cross(dv);if abs(den)<eps{break};s-=f.cross(dv)/den;t-=du.cross(f)/den}
                let err=(a+b*s+c*t+d*(s*t)-p).length
                if err<=1e-4,(-eps...1+eps).contains(s),(-eps...1+eps).contains(t){let u=(Double(col)+s)/Double(columns-1),v=(Double(row)+t)/Double(rows-1);result[y*ow+x]=sample(pixels,width,height,u*Double(width)-0.5,v*Double(height)-0.5)}else{throw DrawingGeometryError.invalid("Mesh inverse did not converge; reduce distortion")}}}
        }};return result
    }
    public static func liquify(pixels:[UInt32],width:Int,height:Int,center:GeometryPoint,delta:GeometryPoint,radius:Double,strength:Double)throws->[UInt32]{
        try bounds(pixels,width,height,width,height);guard target(center),target(delta),radius.isFinite,(1...4096).contains(radius),strength.isFinite,(0...1).contains(strength),delta.length<=radius else{throw DrawingGeometryError.invalid("Liquify requires bounded radius, strength and drag distance")}
        if strength==0 || delta.length<eps{return pixels};var result=pixels
        let minX=max(0,min(width,Int(floor(center.x-radius)))),maxX=max(0,min(width,Int(ceil(center.x+radius)))),minY=max(0,min(height,Int(floor(center.y-radius)))),maxY=max(0,min(height,Int(ceil(center.y+radius))))
        for y in minY..<maxY{for x in minX..<maxX{let p=GeometryPoint(x:Double(x)+0.5,y:Double(y)+0.5),t=(p-center).length/radius;if t>=1{continue};let f=1-t*t,source=p-delta*(f*f*strength);result[y*width+x]=sample(pixels,width,height,source.x-0.5,source.y-0.5)}};return result
    }
}
