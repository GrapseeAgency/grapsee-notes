import Foundation

public struct AdvancedBrushDab:Equatable,Sendable{
    public let x:Double;public let y:Double;public let diameter:Double;public let roundness:Double;public let angle:Double
    public let alpha:Double;public let variant:Int
}
public struct AdvancedBrushPreviewSample:Sendable{
    public let points:[DrawingPoint];public let sizeMultiplier:Double
    public init(points:[DrawingPoint],sizeMultiplier:Double=1){self.points=points;self.sizeMultiplier=sizeMultiplier}
}
public enum AdvancedBrushRaster{
    public static let tipSide=96,variants=8,maximumDabs=8192
    private static func clamp(_ v:Double,_ lo:Double=0,_ hi:Double=1)->Double{min(hi,max(lo,v))}
    private static func seed(_ value:String)->UInt64{
        var h:UInt64=2166136261
        for b in value.utf8{h=((h^UInt64(b))&*16777619)&0xffffffff}
        return h
    }
    private struct Random{
        var state:UInt64
        mutating func next()->Double{state=(state&*1664525&+1013904223)&0xffffffff;return Double(state)/4294967296.0}
    }
    private static func pressure(_ p:Double,_ curve:[Double])->Double{
        let t=clamp(p)*3,i=min(2,Int(floor(t)));let u=t-Double(i)
        return curve[i]+(curve[i+1]-curve[i])*u
    }
    public static func dabs(points:[DrawingPoint],paperWidth:Double,paperHeight:Double,size:Double,settings:AdvancedBrushSettings,strokeId:String)->[AdvancedBrushDab]{
        guard !points.isEmpty,points.count<=20000,settings.isValid,paperWidth.isFinite,paperHeight.isFinite,paperWidth>0,paperHeight>0,
          paperWidth<=8192,paperHeight<=8192,size.isFinite,(0.5...512).contains(size),points.allSatisfy({$0.isValid})else{return []}
        let count=min(8,max(1,Int(1+(settings.stabilization ?? 0)*7)))
        let samples:[DrawingPoint] = count==1 || points.count<3 ? points:points.enumerated().map{(i,p) in
            guard i>0,i<points.count-1 else{return p}
            let start=max(0,i-count+1);var sx=0.0,sy=0.0
            for j in start...i{sx+=points[j].x;sy+=points[j].y}
            var q=p;q.x=sx/Double(i-start+1);q.y=sy/Double(i-start+1);return q
        }
        func x(_ p:DrawingPoint)->Double{p.x*paperWidth}
        func y(_ p:DrawingPoint)->Double{p.y*paperHeight}
        var total=0.0
        for (a,b) in zip(samples,samples.dropFirst()){total+=hypot(x(b)-x(a),y(b)-y(a))}
        let nominal=max(0.45,size*settings.spacing),step=max(nominal,total/Double(maximumDabs-2))
        var rng=Random(state:seed(strokeId)),result:[AdvancedBrushDab]=[]
        result.reserveCapacity(min(maximumDabs,Int(total/step)+2))
        func speed(_ a:DrawingPoint,_ b:DrawingPoint,_ distance:Double)->Double{
            guard let start=a.elapsedMs,let end=b.elapsedMs,end>start else{return 0}
            return pow(clamp(distance/(end-start)/1.5),settings.speedCurve)
        }
        func taperFactor(_ distance:Double)->Double{
            let strength=settings.taper ?? 0
            if strength<=0 || total<=1e-8{return 1}
            let window=min(total*0.5,max(size*2,total*0.2))
            let q=clamp(min(distance,total-distance)/window)
            return max(0.08,1-strength*(1-q*q*(3-2*q)))
        }
        func dab(_ x:Double,_ y:Double,_ p:Double,_ t:Double,_ velocity:Double,_ direction:Double,_ travel:Double){
            guard result.count<maximumDabs else{return}
            let response=settings.pressureEnabled==false ? 1:pressure(p,settings.pressureCurve)
            let widthFactor=(1-settings.pressureSize)+settings.pressureSize*(0.12+0.88*response)
            let tiltFactor=1+settings.tiltSize*clamp(t)*0.85
            let speedFactor=1-settings.speedSize*velocity*0.72
            let randomSize=1+(rng.next()*2-1)*settings.jitter*0.48
            let diameter=clamp(size*widthFactor*tiltFactor*speedFactor*randomSize*taperFactor(travel),0.4,1024)
            let scatterAngle=rng.next()*2*Double.pi
            let scatterRadius=sqrt(rng.next())*diameter*settings.scatter*0.72
            let rotation=settings.rotateWithStroke ? direction:0
            let randomAngle=(rng.next()*2-1)*settings.jitter*130
            let angle=settings.angle+rotation+settings.tiltAngle*clamp(t)+randomAngle
            let force=(1-settings.pressureOpacity)+settings.pressureOpacity*(0.06+0.94*response)
            let alpha=clamp(settings.flow*force*(1-settings.speedOpacity*velocity*0.83)*(1-settings.tiltOpacity*clamp(t)*0.72))
            let variant=min(variants-1,max(0,Int(rng.next()*Double(variants))))
            result.append(AdvancedBrushDab(x:x+cos(scatterAngle)*scatterRadius,y:y+sin(scatterAngle)*scatterRadius,
              diameter:diameter,roundness:settings.roundness,angle:angle,alpha:alpha,variant:variant))
        }
        let first=samples[0]
        let firstDirection=samples.count>1 ? atan2(y(samples[1])-y(first),x(samples[1])-x(first))*180/Double.pi:0
        let firstSpeed=samples.count>1 ? speed(first,samples[1],hypot(x(samples[1])-x(first),y(samples[1])-y(first))):0
        dab(x(first),y(first),first.pressure,first.tilt,firstSpeed,firstDirection,0)
        var remaining=step,travelled=0.0
        for (a,b) in zip(samples,samples.dropFirst()){
            let dx=x(b)-x(a),dy=y(b)-y(a),distance=hypot(dx,dy)
            if distance<1e-8{continue}
            let direction=atan2(dy,dx)*180/Double.pi,velocity=speed(a,b,distance)
            while remaining<=distance && result.count<maximumDabs-1{
                let u=remaining/distance
                dab(x(a)+dx*u,y(a)+dy*u,a.pressure+(b.pressure-a.pressure)*u,a.tilt+(b.tilt-a.tilt)*u,velocity,direction,travelled+remaining)
                remaining+=step
            }
            remaining-=distance;travelled+=distance
            if result.count>=maximumDabs-1{break}
        }
        if samples.count>1,remaining<step-0.01,let b=samples.last{
            let a=samples[samples.count-2],distance=hypot(x(b)-x(a),y(b)-y(a))
            if distance>1e-8{dab(x(b),y(b),b.pressure,b.tilt,speed(a,b,distance),atan2(y(b)-y(a),x(b)-x(a))*180/Double.pi,total)}
        }
        return result
    }
    private static func noise(_ x:Int,_ y:Int,_ variant:Int)->Double{
        let a=Int64(x)&*374761393,b=Int64(y)&*668265263,c=Int64(variant)&*2246822519
        let v=(a&+b)&+c
        var h=UInt64(bitPattern:v)&0xffffffff
        h=((h^(h>>13))&*1274126177)&0xffffffff
        h=h^(h>>16);return Double(h&0xffff)/65535.0
    }
    public static func tipMask(settings:AdvancedBrushSettings,variant:Int=0,side:Int=tipSide)->[UInt8]{
        guard settings.isValid,(0..<variants).contains(variant),(16...128).contains(side)else{return []}
        var result=[UInt8](repeating:0,count:side*side)
        let resolution=Double(side)
        func edge(_ d:Double,_ hard:Double)->Double{
            let inner=clamp(hard,0,1-0.9/resolution)
            if d>=1{return 0};if d<=inner{return 1}
            let q=clamp((1-d)/(1-inner));return q*q*(3-2*q)
        }
        for y in 0..<side{for x in 0..<side{
            let px=(2*(Double(x)+0.5)/resolution-1)*(settings.flipX ? -1:1)
            let py=(2*(Double(y)+0.5)/resolution-1)*(settings.flipY ? -1:1)
            let radius=hypot(px,py),theta=atan2(py,px),d:Double
            switch settings.shape{
            case "square":d=max(abs(px),abs(py))
            case "diamond":d=abs(px)+abs(py)
            case "star":
                let sector=(theta+Double.pi/2+4*Double.pi).truncatingRemainder(dividingBy:2*Double.pi/5)
                let arc=abs(sector/(Double.pi/5)-1);d=radius/(0.49+0.51*arc)
            case "cloud":d=radius/(0.78+0.13*sin(theta*5+0.4)+0.07*cos(theta*9+Double(variant)*0.3))
            case "ring":d=abs(radius-0.68)/0.29
            case "leaf":d=hypot(px,py/(0.50*max(0.18,1-0.66*abs(px))))
            case "flower":d=radius/(0.70+0.28*cos(theta*5-Double.pi/2))
            case "cross":d=min(max(abs(px)/0.24,abs(py)),max(abs(px),abs(py)/0.24))
            default:d=radius
            }
            let hardness=settings.shape=="round-soft" ? settings.hardness*0.83:settings.hardness
            var a=settings.tipSource?.sample((px+1)*0.5,(py+1)*0.5,repeated:false) ?? edge(d,hardness)
            if a<=0{continue}
            if settings.tipSource != nil && a<1{a=pow(a,pow(2,1-2*settings.hardness))}
            let tx=Int(floor((px+1)*resolution*0.5/settings.textureScale))
            let ty=Int(floor((py+1)*resolution*0.5/settings.textureScale))
            let n=noise(tx,ty,variant)
            if settings.tipSource == nil && settings.shape=="grain"{a*=0.10+0.90*n*n}
            if settings.tipSource == nil && settings.shape=="speckle"{a*=n>0.74 ? 0.66+0.34*n:0}
            if settings.tipSource == nil && settings.shape=="bristle"{let strand=noise(0,ty/2,variant);a*=strand<0.18 ? 0.12:0.27+0.73*strand}
            if settings.tipSource == nil && settings.shape=="leaf"{a*=abs(py)<0.035 ? 0.58:0.82+0.18*n}
            if settings.grainStrength>0{let grain=0.11+0.89*noise(tx*3+1,ty*3+2,variant);a*=1-settings.grainStrength+settings.grainStrength*grain}
            if settings.textureEnabled{
                let texture:Double
                if let source=settings.textureSource{texture=source.sample((px+1)*0.5/settings.textureScale,(py+1)*0.5/settings.textureScale,repeated:true)}else{switch settings.textureKind{
                case "canvas":texture=0.22+0.78*(0.5+0.5*sin(Double(tx)*Double.pi/2))*(0.5+0.5*sin(Double(ty)*Double.pi/2))
                case "fabric":texture=0.27+0.73*(0.55+0.45*cos(Double(tx+ty)*Double.pi/3))*(0.55+0.45*cos(Double(tx-ty)*Double.pi/3))
                case "grain":texture=0.12+0.88*noise(tx/3,ty/3,variant+17)
                case "chalk":texture=noise(tx/2,ty/2,variant+31)>0.45 ? 0.88:0.18
                default:texture=0.45+0.38*noise(tx,ty,variant+11)+0.17*noise(tx/4,ty/4,variant+5)
                }
                }
                let f:Double
                switch settings.textureBlend{
                case "screen":f=0.72+0.28*texture
                case "overlay":f=texture<0.5 ? 0.24+texture*0.92:0.70+(texture-0.5)*0.60
                default:f=0.20+0.80*texture
                }
                a*=clamp(f)
            }
            result[y*side+x]=UInt8((clamp(a)*255).rounded())
        }}
        return result
    }
    public static func previewSamples(mode:String)->[AdvancedBrushPreviewSample]{
        func point(_ x:Double,_ y:Double,_ p:Double=1,_ tilt:Double=0,_ ms:Double=0)->DrawingPoint{
            DrawingPoint(x:x,y:y,pressure:p,tilt:tilt,elapsedMs:ms)
        }
        if mode=="tip"{return [AdvancedBrushPreviewSample(points:[point(0.5,0.5)])]}
        if mode=="library"{
            let thick=(0...36).map{i in let u=Double(i)/36;return point(0.10+0.78*u,0.22-0.13*sin(u*Double.pi*2),0.30+0.70*sin(u*Double.pi),0.15+u*0.55,Double(i)*16)}
            let fine=(0...24).map{i in let u=Double(i)/24;return point(0.12+0.76*u,0.48+0.04*sin(u*Double.pi*3),0.65,0.08,Double(i)*15)}
            let shade=(0...28).map{i in let u=Double(i)/28;return point(0.10+0.79*u,0.67-0.07*sin(u*Double.pi),0.67,0.83,Double(i)*18)}
            let hatches=(0...6).map{i in let u=Double(i)*0.09;return AdvancedBrushPreviewSample(points:[point(0.19+u,0.87,0.85,0.1,0),point(0.28+u,0.79,0.85,0.1,130)],sizeMultiplier:0.18)}
            return [AdvancedBrushPreviewSample(points:thick,sizeMultiplier:1.1),AdvancedBrushPreviewSample(points:fine,sizeMultiplier:0.19),
                AdvancedBrushPreviewSample(points:shade,sizeMultiplier:0.94)]+hatches
        }
        let points=(0...44).map{i->DrawingPoint in
            let u=Double(i)/44
            let pressure=["tilt","speed"].contains(mode) ? 0.78:0.14+0.86*pow(sin(u*Double.pi),0.7)
            let tilt=mode=="tilt" ? u:0.21
            let time=mode=="speed" ? 2200*u*u*u:16*Double(i)
            return point(0.08+0.84*u,0.61-0.23*sin(u*Double.pi*2),pressure,tilt,time)
        }
        return [AdvancedBrushPreviewSample(points:points)]
    }
}
