import Foundation

/// Straight ARGB pixels, cropped to the connected region; holes remain
/// transparent. Render adapters encode this actual fill as an editable PNG.
public struct DrawingPixelRegion: Sendable {
    public let left:Int;public let top:Int;public let width:Int;public let height:Int;public let pixels:[UInt32]
}
public struct DrawingRasterSelection:Equatable,Sendable{
    public let width:Int;public let height:Int;public let pixels:[UInt32]
    public init(width:Int,height:Int,pixels:[UInt32]){self.width=width;self.height=height;self.pixels=pixels}
    public var isBinary:Bool{pixels.allSatisfy{$0==0||$0==0xffffffff}}
    public var isValid:Bool{DrawingEditRaster.fits(width,height)&&pixels.count==width*height&&pixels.contains{$0 != 0}&&pixels.allSatisfy{$0==0||($0>>24 != 0 && ($0&0xffffff)==0xffffff)}}
}
public struct DrawingPixelLift:Sendable{
    public let left:Int;public let top:Int;public let width:Int;public let height:Int;public let image:[UInt32];public let cut:[UInt32]
}
/// Same bounded editing budget on Android and iOS. Never scale a live edit to preview dimensions.
public enum DrawingEditRaster {
    public static let maximumPixels=4_194_304,maximumSide=4096
    public static func fits(_ w:Int,_ h:Int)->Bool{(1...maximumSide).contains(w)&&(1...maximumSide).contains(h)&&w*h<=maximumPixels}
    public static func dimensions(_ encoded:String)->(width:Int,height:Int)?{
        guard encoded.hasPrefix("iVBORw0KGgo"),DrawingObject.validImage(encoded),let data=Data(base64Encoded:String(encoded.prefix(32))),data.count>=24 else{return nil}
        func read(_ i:Int)->Int{(0..<4).reduce(0){($0<<8)|Int(data[i+$1])}}
        return (read(16),read(20))
    }
    public static func composeMask(selection:DrawingRasterSelection,mode:String,prior:[UInt32]?=nil,priorWidth:Int?=nil,priorHeight:Int?=nil,polygon:[DrawingPoint]=[],invert:Bool=false)->[UInt32]?{
        let w=selection.width,h=selection.height,pw=priorWidth ?? w,ph=priorHeight ?? h
        guard selection.isValid,["replace","add","subtract","intersect"].contains(mode),prior==nil || (fits(pw,ph)&&prior?.count==pw*ph) else{return nil}
        let clip=polygon.isEmpty ? nil:(AdvancedSelection.shape(width:w,height:h,mode:"polygon",points:polygon)?.pixels ?? [UInt32](repeating:0,count:w*h))
        let hasPrior=prior != nil || clip != nil
        var out=[UInt32](repeating:0,count:w*h)
        for i in out.indices{
            let x=i%w,y=i/w,a=(prior?[((2*y+1)*ph/(2*h))*pw+(2*x+1)*pw/(2*w)] ?? 0xffffffff)>>24
            let old=hasPrior ? (a*((clip?[i] ?? 0xffffffff)>>24)+127)/255:(mode=="subtract" ? 255:0)
            let incoming=selection.pixels[i]>>24,b=invert ? 255-incoming:incoming
            let v:UInt32
            switch mode{case "replace":v=b;case "add":v=max(old,b);case "subtract":v=(old*(255-b)+127)/255;default:v=hasPrior ? (old*b+127)/255:b}
            out[i]=v==0 ? 0:(v<<24)|0xffffff
        }
        return out
    }
}
public enum DrawingPixelTools {
    private static func channel(_ p:UInt32,_ shift:UInt32)->Int{Int((p>>shift)&255)}
    private static func same(_ a:UInt32,_ b:UInt32,_ tolerance:Int)->Bool{
        abs(channel(a,24)-channel(b,24))<=tolerance && abs(channel(a,16)-channel(b,16))<=tolerance &&
        abs(channel(a,8)-channel(b,8))<=tolerance && abs(channel(a,0)-channel(b,0))<=tolerance
    }
    public static func floodRegion(pixels:[UInt32],width:Int,height:Int,seedX:Int,seedY:Int,color:UInt32,tolerance:Int=18)->DrawingPixelRegion?{
        guard DrawingEditRaster.fits(width,height),pixels.count==width*height,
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
    public static func selectRegion(pixels:[UInt32],width:Int,height:Int,seedX:Int,seedY:Int,tolerance:Int=18)->DrawingRasterSelection?{
        guard let crop=floodRegion(pixels:pixels,width:width,height:height,seedX:seedX,seedY:seedY,color:0xffffffff,tolerance:tolerance)else{return nil}
        var out=[UInt32](repeating:0,count:width*height)
        for y in 0..<crop.height{let first=(crop.top+y)*width+crop.left;out.replaceSubrange(first..<first+crop.width,with:crop.pixels[y*crop.width..<(y+1)*crop.width])}
        return DrawingRasterSelection(width:width,height:height,pixels:out)
    }
    public static func liftRegion(source:[UInt32],width:Int,height:Int,selection:DrawingRasterSelection,visible:[UInt32]?=nil)->DrawingPixelLift?{
        guard DrawingEditRaster.fits(width,height),source.count==width*height,selection.isValid,
          visible==nil || visible?.count==source.count else{return nil}
        func coverage(_ x:Int,_ y:Int)->UInt32{
            let sx=min(selection.width-1,(2*x+1)*selection.width/(2*width))
            let sy=min(selection.height-1,(2*y+1)*selection.height/(2*height))
            let i=y*width+x
            return source[i]>>24 != 0 && (visible.map{$0[i]>>24 != 0} ?? true) ? selection.pixels[sy*selection.width+sx]>>24:0
        }
        var left=width,right = -1,top=height,bottom = -1
        for y in 0..<height{for x in 0..<width where coverage(x,y)>0{left=min(left,x);right=max(right,x);top=min(top,y);bottom=max(bottom,y)}}
        guard right>=left,bottom>=top else{return nil}
        let w=right-left+1,h=bottom-top+1
        var image=[UInt32](repeating:0,count:w*h),cut=[UInt32](repeating:0,count:w*h)
        for y in 0..<h{for x in 0..<w where coverage(x+left,y+top)>0{
            let i=y*w+x,p=source[(y+top)*width+x+left],v=coverage(x+left,y+top),a=((p>>24)*v+127)/255
            image[i]=a==0 ? 0:(a<<24)|(p&0xffffff);cut[i]=(v<<24)|0xffffff
        }}
        return DrawingPixelLift(left:left,top:top,width:w,height:h,image:image,cut:cut)
    }
    public static func refineSelection(_ selection:DrawingRasterSelection,radius:Int)->DrawingRasterSelection?{
        guard selection.isValid,(-24...24).contains(radius)else{return nil}
        if radius==0{return selection}
        let w=selection.width,h=selection.height,r=abs(radius),grow=radius>0,d=2*r+1
        var temp=[UInt8](repeating:0,count:w*h),out=[UInt32](repeating:0,count:w*h)
        func present(_ value:UInt32)->Int{value != 0 ? 1:0}
        for y in 0..<h{
            let row=y*w;var sum=0
            for x in 0...min(r,w-1){sum+=present(selection.pixels[row+x])}
            for x in 0..<w{
                temp[row+x]=(grow ? sum>0:sum==d) ? 1:0
                if x-r>=0{sum-=present(selection.pixels[row+x-r])}
                if x+r+1<w{sum+=present(selection.pixels[row+x+r+1])}
            }
        }
        for x in 0..<w{
            var sum=0;for y in 0...min(r,h-1){sum+=Int(temp[y*w+x])}
            for y in 0..<h{
                if grow ? sum>0:sum==d{out[y*w+x]=0xffffffff}
                if y-r>=0{sum-=Int(temp[(y-r)*w+x])}
                if y+r+1<h{sum+=Int(temp[(y+r+1)*w+x])}
            }
        }
        guard out.contains(where:{$0 != 0})else{return nil}
        return DrawingRasterSelection(width:w,height:h,pixels:out)
    }
    @discardableResult public static func applyTone(pixels:inout [UInt32],effect:String,amount:Double=1)->Bool{
        guard !pixels.isEmpty,amount.isFinite,amount>0,amount<=1,["grayscale","sepia","brightness","contrast","autoTone"].contains(effect)else{return false}
        func luma(_ p:UInt32)->Int{(54*channel(p,16)+183*channel(p,8)+19*channel(p,0)+128)/256}
        var low=0,high=255
        if effect=="autoTone"{
            var hist=[Int](repeating:0,count:256),n=0
            for p in pixels where channel(p,24)>0{hist[luma(p)]+=1;n+=1}
            guard n>0 else{return false}
            let trim=n/100;var sum=0
            for i in 0...255{sum+=hist[i];if sum>trim{low=i;break}}
            sum=0;for i in stride(from:255,through:0,by:-1){sum+=hist[i];if sum>trim{high=i;break}}
            guard high-low>=12 else{return false}
        }
        var changed=false
        for i in pixels.indices{
            let p=pixels[i],a=channel(p,24);if a==0{continue}
            let r=channel(p,16),g=channel(p,8),b=channel(p,0),next:UInt32
            switch effect{
            case "grayscale":let y=luma(p);next=argb(a,y,y,y)
            case "sepia":
                let sr=(393*r+769*g+189*b+500)/1000
                let sg=(349*r+686*g+168*b+500)/1000
                let sb=(272*r+534*g+131*b+500)/1000
                next=argb(a,sr,sg,sb)
            case "brightness":next=argb(a,r+25,g+25,b+25)
            case "contrast":next=argb(a,(r-128)*5/4+128,(g-128)*5/4+128,(b-128)*5/4+128)
            default:let delta=min(255,max(0,(luma(p)-low)*255/(high-low)))-luma(p);next=argb(a,r+delta,g+delta,b+delta)
            }
            let adjusted=amount==1 ? next:mix(p,next,amount)
            if adjusted != p{pixels[i]=adjusted;changed=true}
        }
        return changed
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
          pixels.count==width*height,o.kind=="blend",["pixel-smudge","pixel-blur","pixel-mix"].contains(o.shape),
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
            let distance=max(1,Int((r*(o.toolId=="blend.blur" ? 0.48:0.22)).rounded()))
            let lx=max(0,min(width-1,Int(floor(cx-r)))),rx=max(0,min(width-1,Int(ceil(cx+r))))
            let ly=max(0,min(height-1,Int(floor(cy-r)))),ry=max(0,min(height-1,Int(ceil(cy+r))))
            let radius2=r*r
            for y in ly...ry{for x in lx...rx{
                let dx=Double(x)-cx,dy=Double(y)-cy,d2=(dx*dx+dy*dy)/radius2
                if d2>=1{continue}
                let t=(1-d2)*(1-d2)*o.opacity*0.82
                let shifted=sample(Int((Double(x)-sx).rounded()),Int((Double(y)-sy).rounded()))
                let source=o.shape=="pixel-blur" ? blur(x,y,distance):(o.shape=="pixel-mix" ? mix(blur(x,y,distance),shifted,0.65):shifted)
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
