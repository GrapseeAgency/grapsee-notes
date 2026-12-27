import Foundation

/// Straight ARGB pixels, cropped to the connected region; holes remain
/// transparent. Render adapters encode this actual fill as an editable PNG.
public struct DrawingPixelRegion: Sendable {
    public let left:Int;public let top:Int;public let width:Int;public let height:Int;public let pixels:[UInt32]
}
public enum DrawingPixelTools {
    private static func channel(_ p:UInt32,_ shift:UInt32)->Int{Int((p>>shift)&255)}
    private static func same(_ a:UInt32,_ b:UInt32,_ tolerance:Int)->Bool{
        abs(channel(a,24)-channel(b,24))<=tolerance && abs(channel(a,16)-channel(b,16))<=tolerance &&
        abs(channel(a,8)-channel(b,8))<=tolerance && abs(channel(a,0)-channel(b,0))<=tolerance
    }
    public static func floodRegion(pixels:[UInt32],width:Int,height:Int,seedX:Int,seedY:Int,color:UInt32,tolerance:Int=18)->DrawingPixelRegion?{
        guard (1...2048).contains(width),(1...2048).contains(height),pixels.count==width*height,
          (0..<width).contains(seedX),(0..<height).contains(seedY),(0...64).contains(tolerance)else{return nil}
        let target=pixels[seedY*width+seedX]
        var seen=[UInt8](repeating:0,count:pixels.count),queue=[Int](repeating:0,count:pixels.count)
        var head=0,tail=0,left=seedX,right=seedX,top=seedY,bottom=seedY
        func enqueue(_ i:Int){
            if seen[i] != 0{return};seen[i]=1
            if same(pixels[i],target,tolerance){queue[tail]=i;tail+=1;seen[i]=2}
        }
        enqueue(seedY*width+seedX)
        while head<tail{
            let i=queue[head];head+=1;let x=i%width,y=i/width
            left=min(left,x);right=max(right,x);top=min(top,y);bottom=max(bottom,y)
            if x>0{enqueue(i-1)};if x+1<width{enqueue(i+1)}
            if y>0{enqueue(i-width)};if y+1<height{enqueue(i+width)}
        }
        guard tail>0 else{return nil}
        let w=right-left+1,h=bottom-top+1
        var out=[UInt32](repeating:0,count:w*h);let fill=color|0xff000000
        for i in 0..<tail{let p=queue[i];out[(p/width-top)*w+p%width-left]=fill}
        return DrawingPixelRegion(left:left,top:top,width:w,height:h,pixels:out)
    }
    private static func argb(_ a:Int,_ r:Int,_ g:Int,_ b:Int)->UInt32{
        func c(_ n:Int)->UInt32{UInt32(min(255,max(0,n)))}
        return (c(a)<<24)|(c(r)<<16)|(c(g)<<8)|c(b)
    }
    private static func mix(_ dst:UInt32,_ src:UInt32,_ t:Double)->UInt32{
        if t<=0{return dst}
        let da=Double(channel(dst,24))*(1-t),sa=Double(channel(src,24))*t,a=da+sa
        if a<0.5{return 0}
        func rgb(_ shift:UInt32)->Int{Int(((Double(channel(dst,shift))*da+Double(channel(src,shift))*sa)/a).rounded())}
        return argb(Int(a.rounded()),rgb(16),rgb(8),rgb(0))
    }
    @discardableResult public static func applyBlend(pixels:inout [UInt32],width:Int,height:Int,sourceWidth:Int,object o:DrawingObject)->Bool{
        guard (1...4096).contains(width),(1...4096).contains(height),(64...4096).contains(sourceWidth),
          pixels.count==width*height,o.kind=="blend",["pixel-smudge","pixel-blur"].contains(o.shape),
          !o.points.isEmpty,o.isValid,o.opacity>0 else{return false}
        let scale=Double(width)/Double(sourceWidth)
        func radius(_ p:DrawingPoint)->Double{max(1,o.size*scale*0.5*(0.28+0.72*p.pressure)*(1+p.tilt*0.35))}
        guard let maxRadius=o.points.map(radius).max(),let minX=o.points.map({$0.x}).min(),let maxX=o.points.map({$0.x}).max(),
          let minY=o.points.map({$0.y}).min(),let maxY=o.points.map({$0.y}).max()else{return false}
        let pad=Int(ceil(maxRadius*2+4))
        let x0=max(0,Int(floor(minX*Double(width-1)))-pad),y0=max(0,Int(floor(minY*Double(height-1)))-pad)
        let x1=min(width-1,Int(ceil(maxX*Double(width-1)))+pad),y1=min(height-1,Int(ceil(maxY*Double(height-1)))+pad)
        let cw=x1-x0+1,ch=y1-y0+1;guard cw>0,ch>0 else{return false}
        var before=[UInt32](repeating:0,count:cw*ch)
        for y in 0..<ch{let first=(y+y0)*width+x0;before.replaceSubrange(y*cw..<(y+1)*cw,with:pixels[first..<first+cw])}
        func sample(_ x:Int,_ y:Int)->UInt32{before[(min(y1,max(y0,y))-y0)*cw+min(x1,max(x0,x))-x0]}
        func blur(_ x:Int,_ y:Int,_ d:Int)->UInt32{
            let a=sample(x,y),b=sample(x-d,y),c=sample(x+d,y),e=sample(x,y-d),f=sample(x,y+d)
            let aa=channel(a,24),ba=channel(b,24),ca=channel(c,24),ea=channel(e,24),fa=channel(f,24)
            let total=aa+ba+ca+ea+fa;if total==0{return 0}
            func rgb(_ s:UInt32)->Int{
                let first=channel(a,s)*aa+channel(b,s)*ba
                let second=channel(c,s)*ca+channel(e,s)*ea+channel(f,s)*fa
                return (first+second+total/2)/total
            }
            return argb((total+2)/5,rgb(16),rgb(8),rgb(0))
        }
        func px(_ p:DrawingPoint)->Double{p.x*Double(width-1)}
        func py(_ p:DrawingPoint)->Double{p.y*Double(height-1)}
        var total=0.0
        if o.points.count>1{for i in 1..<o.points.count{total+=hypot(px(o.points[i])-px(o.points[i-1]),py(o.points[i])-py(o.points[i-1]))}}
        let maximumDabs=min(4096,max(2,Int(18_000_000/max(4,Double.pi*maxRadius*maxRadius))))
        let step=max(max(1,maxRadius*0.38),total/Double(maximumDabs))
        var changed=false
        var previous:DrawingPoint?
        func dab(_ p:DrawingPoint){
            let cx=px(p),cy=py(p),r=radius(p)
            let old=previous;previous=p
            let vx=old.map{cx-px($0)} ?? 0,vy=old.map{cy-py($0)} ?? 0
            let length=hypot(vx,vy)
            if o.shape=="pixel-smudge" && length<0.0001{return}
            let sx=length>0 ? vx/length*r*0.56:0,sy=length>0 ? vy/length*r*0.56:0
            let distance=max(1,Int((r*0.22).rounded()))
            let lx=max(0,min(width-1,Int(floor(cx-r)))),rx=max(0,min(width-1,Int(ceil(cx+r))))
            let ly=max(0,min(height-1,Int(floor(cy-r)))),ry=max(0,min(height-1,Int(ceil(cy+r))))
            let radius2=r*r
            for y in ly...ry{for x in lx...rx{
                let dx=Double(x)-cx,dy=Double(y)-cy,d2=(dx*dx+dy*dy)/radius2
                if d2>=1{continue}
                let t=(1-d2)*(1-d2)*o.opacity*0.82
                let source=o.shape=="pixel-blur" ? blur(x,y,distance):sample(Int((Double(x)-sx).rounded()),Int((Double(y)-sy).rounded()))
                let i=y*width+x,adjusted=mix(pixels[i],source,t)
                if adjusted != pixels[i]{pixels[i]=adjusted;changed=true}
            }}
        }
        dab(o.points[0]);var remaining=step
        if o.points.count>1{for i in 1..<o.points.count{
            let a=o.points[i-1],b=o.points[i],len=hypot(px(b)-px(a),py(b)-py(a))
            if len<=1e-8{continue}
            while remaining<=len{
                let t=remaining/len
                let p=DrawingPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t,pressure:a.pressure+(b.pressure-a.pressure)*t,tilt:a.tilt+(b.tilt-a.tilt)*t)
                dab(p);remaining+=step
            };remaining-=len
        }}
        if o.points.count>1 && previous != o.points.last{dab(o.points.last!)}
        return changed
    }
}

public struct DrawingBrushProfile: Sendable {
    public let style:String;public let width:Double;public let minPressure:Double;public let pressureExponent:Double
    public let tiltWidth:Double;public let alpha:Double;public let grainCount:Int;public let grainSize:Double
    public init(_ style:String,_ width:Double,_ minPressure:Double,_ pressureExponent:Double,_ tiltWidth:Double,_ alpha:Double,_ grainCount:Int=0,_ grainSize:Double=0){
        self.style=style;self.width=width;self.minPressure=minPressure;self.pressureExponent=pressureExponent
        self.tiltWidth=tiltWidth;self.alpha=alpha;self.grainCount=grainCount;self.grainSize=grainSize
    }
}
public enum DrawingBrushProfiles {
    private static let profiles:[String:DrawingBrushProfile]=[
        "pencil.graphite":DrawingBrushProfile("grain",1.03,0.20,0.85,0.48,0.86,27,0.08),
        "pencil.mechanical":DrawingBrushProfile("solid",0.56,0.70,0.65,0.04,1.0),
        "pencil.sketch":DrawingBrushProfile("grain",0.85,0.15,0.80,0.40,0.67,13,0.12),
        "pencil.charcoal":DrawingBrushProfile("grain",1.75,0.36,0.80,0.90,0.68,36,0.17),
        "ink.fine":DrawingBrushProfile("solid",0.60,0.85,0.55,0.03,1.0),
        "ink.dip":DrawingBrushProfile("solid",0.90,0.14,1.45,0.15,1.0),
        "ink.calligraphy":DrawingBrushProfile("nib",1.06,0.36,0.90,0.16,1.0),
        "ink.brush":DrawingBrushProfile("taper",1.25,0.10,1.25,0.28,0.98),
        "paint.watercolour":DrawingBrushProfile("wash",1.46,0.42,0.80,0.45,0.17),
        "paint.oil":DrawingBrushProfile("bristle",1.35,0.48,0.8,0.34,0.88,11,0.12),
        "paint.gouache":DrawingBrushProfile("matte",1.16,0.40,0.8,0.22,0.78),
        "paint.acrylic":DrawingBrushProfile("acrylic",1.0,0.56,0.82,0.10,0.98),
        "texture.grain":DrawingBrushProfile("grain",1.23,0.28,0.75,0.4,0.73,33,0.065),
        "texture.canvas":DrawingBrushProfile("hatch",1.22,0.30,0.85,0.4,0.78,19,0.095),
        "texture.chalk":DrawingBrushProfile("grain",1.48,0.30,0.85,0.60,0.65,25,0.18),
        "texture.paper":DrawingBrushProfile("grain",1.15,0.26,0.85,0.35,0.66,9,0.20),
        "texture.fabric":DrawingBrushProfile("thread",1.33,0.35,0.8,0.65,0.73,14,0.09)
    ]
    public static func profile(_ id:String)->DrawingBrushProfile{profiles[id] ?? DrawingBrushProfile("solid",1,0.24,1,0.60,1)}
}
