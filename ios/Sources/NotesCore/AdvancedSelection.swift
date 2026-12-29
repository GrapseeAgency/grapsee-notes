import Foundation
public struct AdvancedSelectionSettings:Equatable,Sendable{
    public var mode:String;public var combine:String;public var tolerance:Int;public var feather:Double;public var antiAlias:Bool
    public init(mode:String="rectangle",combine:String="replace",tolerance:Int=24,feather:Double=0,antiAlias:Bool=false){self.mode=mode;self.combine=combine;self.tolerance=tolerance;self.feather=feather;self.antiAlias=antiAlias}
    public var isValid:Bool{["rectangle","ellipse","freehand","polygon","magic","colour-range","subject","quick"].contains(mode) && ["replace","add","subtract","intersect"].contains(combine) && (0...64).contains(tolerance) && feather.isFinite && (0...64).contains(feather)}
}
public enum AdvancedSelection{
    private static func alpha(_ p:UInt32)->Int{Int(p>>24)}
    private static func pixel(_ a:Int)->UInt32{a<=0 ? 0:(UInt32(min(a,255))<<24)|0xffffff}
    private static func bounds(_ w:Int,_ h:Int)->Bool{DrawingEditRaster.fits(w,h)}
    private static func result(_ p:[UInt32],_ w:Int,_ h:Int)->DrawingRasterSelection?{let v=DrawingRasterSelection(width:w,height:h,pixels:p);return v.isValid ? v:nil}
    private static func difference(_ a:UInt32,_ b:UInt32,_ channel:Int)->Int{abs(Int((a>>UInt32(8*channel))&255)-Int((b>>UInt32(8*channel))&255))}
    private static func similar(_ a:UInt32,_ b:UInt32,_ t:Int)->Bool{(0...3).allSatisfy{difference(a,b,$0)<=t}}
    public static func shape(width:Int,height:Int,mode:String,points:[DrawingPoint],antiAlias:Bool=false)->DrawingRasterSelection?{
        guard bounds(width,height),points.count>=2,points.allSatisfy({$0.isValid})else{return nil}
        if antiAlias{return smoothShape(width,height,mode,points)}
        var out=[UInt32](repeating:0,count:width*height);let a=points.first!,b=points.last!,w=Double(width),h=Double(height)
        let left=min(a.x,b.x)*w,right=max(a.x,b.x)*w,top=min(a.y,b.y)*h,bottom=max(a.y,b.y)*h
        if mode=="rectangle"||mode=="ellipse"{guard right-left>=0.5,bottom-top>=0.5 else{return nil};let cx=(left+right)/2,cy=(top+bottom)/2,rx=(right-left)/2,ry=(bottom-top)/2
            for y in max(0,Int(floor(top)))..<min(height,Int(ceil(bottom))){for x in max(0,Int(floor(left)))..<min(width,Int(ceil(right))){let px=Double(x)+0.5,py=Double(y)+0.5,dx=(px-cx)/rx,dy=(py-cy)/ry;if px>=left && px<=right && py>=top && py<=bottom && (mode=="rectangle" || dx*dx+dy*dy<=1){out[y*width+x]=0xffffffff}}}
        }else if ["polygon","freehand"].contains(mode){guard points.count>=3 else{return nil};let count=min(points.count,512);let ps=(0..<count).map{points[$0*(points.count-1)/(count-1)]}
            for y in 0..<height{let py=(Double(y)+0.5)/h;var spans:[Double]=[];for i in ps.indices{let p=ps[i],q=ps[(i+1)%ps.count];if (p.y>py) != (q.y>py){spans.append((p.x+(py-p.y)*(q.x-p.x)/(q.y-p.y))*w)}};spans.sort();var i=0;while i+1<spans.count{let start=min(width,max(0,Int(ceil(spans[i]-0.5)))),end=min(width,max(0,Int(ceil(spans[i+1]-0.5))));if end>start{for x in start..<end{out[y*width+x]=0xffffffff}};i+=2}}
        }else{return nil};return result(out,width,height)
    }
    /// Actual subpixel mathematical coverage, independent of feather.
    private static func smoothShape(_ w:Int,_ h:Int,_ mode:String,_ points:[DrawingPoint])->DrawingRasterSelection?{
        var out=[UInt32](repeating:0,count:w*h)
        func cover(_ v:Double)->UInt32{pixel(Int((min(1,max(0,v))*255).rounded()))}
        func overlap(_ a:Double,_ b:Double,_ x:Int)->Double{max(0,min(b,Double(x)+1)-max(a,Double(x)))}
        if mode=="rectangle" || mode=="ellipse"{
            let a=points.first!,b=points.last!
            let left=min(a.x,b.x)*Double(w),right=max(a.x,b.x)*Double(w),top=min(a.y,b.y)*Double(h),bottom=max(a.y,b.y)*Double(h)
            guard right-left>=0.5,bottom-top>=0.5 else{return nil}
            let cx=(left+right)/2,cy=(top+bottom)/2,rx=(right-left)/2,ry=(bottom-top)/2
            func ellipse(_ x:Double,_ y:Double)->Double{let a=(x-cx)/rx,b=(y-cy)/ry;return a*a+b*b}
            for y in max(0,Int(floor(top)))..<min(h,Int(ceil(bottom))){
                for x in max(0,Int(floor(left)))..<min(w,Int(ceil(right))){
                    let c:Double
                    if mode=="rectangle"{c=overlap(left,right,x)*overlap(top,bottom,y)}
                    else{
                        let xx=Double(x),yy=Double(y)
                        let nearX=min(xx+1,max(xx,cx)),nearY=min(yy+1,max(yy,cy))
                        let farX=abs(xx-cx)>abs(xx+1-cx) ? xx:xx+1
                        let farY=abs(yy-cy)>abs(yy+1-cy) ? yy:yy+1
                        if ellipse(farX,farY)<=1{c=1}
                        else if ellipse(nearX,nearY)>=1{c=0}
                        else{
                            var total=0
                            for sy in 0..<4{for sx in 0..<4{
                                if ellipse(xx+(Double(sx)+0.5)/4,yy+(Double(sy)+0.5)/4)<=1{total+=1}
                            }}
                            c=Double(total)/16
                        }
                    }
                    out[y*w+x]=cover(c)
                }
            }
        }else if mode=="freehand" || mode=="polygon"{
            guard points.count>=3 else{return nil}
            let count=min(512,points.count),ps=(0..<count).map{points[$0*(points.count-1)/(count-1)]}
            let top=max(0,Int(floor((ps.map(\.y).min() ?? 0)*Double(h))))
            let bottom=min(h,Int(ceil((ps.map(\.y).max() ?? 0)*Double(h))))
            guard top<=bottom else{return nil}
            for y in top..<bottom{
                var sums=[Double](repeating:0,count:w)
                for sy in 0..<4{
                    let py=(Double(y)+(Double(sy)+0.5)/4)/Double(h)
                    var spans=[Double]()
                    for j in ps.indices{
                        let p=ps[j],q=ps[(j+1)%ps.count]
                        if (p.y>py) != (q.y>py){spans.append((p.x+(py-p.y)*(q.x-p.x)/(q.y-p.y))*Double(w))}
                    }
                    spans.sort();var k=0
                    while k+1<spans.count{
                        let left=spans[k],right=spans[k+1]
                        let start=min(w,max(0,Int(floor(left)))),end=min(w,max(0,Int(ceil(right))))
                        if start<end{for x in start..<end{sums[x]+=overlap(left,right,x)*0.25}}
                        k+=2
                    }
                }
                for x in 0..<w{out[y*w+x]=cover(sums[x])}
            }
        }else{return nil}
        return result(out,w,h)
    }
    private static func antialiasRaster(_ mask:DrawingRasterSelection?)->DrawingRasterSelection?{
        guard let mask,mask.isBinary else{return mask}
        let w=mask.width,h=mask.height,p=mask.pixels
        var out=p
        func value(_ x:Int,_ y:Int)->Double{Double(alpha(p[min(h-1,max(0,y))*w+min(w-1,max(0,x))]))}
        for y in 0..<h{for x in 0..<w{
            let c=value(x,y)
            var homogeneous=true
            for dy in -1...1{for dx in -1...1 where value(x+dx,y+dy) != c{homogeneous=false}}
            if homogeneous{continue}
            var sum=0.0
            for sy in 0..<4{for sx in 0..<4{
                let px=Double(x)+(Double(sx)+0.5)/4-0.5,py=Double(y)+(Double(sy)+0.5)/4-0.5
                let ix=Int(floor(px)),iy=Int(floor(py)),u=px-Double(ix),v=py-Double(iy)
                let top=value(ix,iy)*(1-u)+value(ix+1,iy)*u
                let bottom=value(ix,iy+1)*(1-u)+value(ix+1,iy+1)*u
                sum+=top*(1-v)+bottom*v
            }}
            out[y*w+x]=pixel(Int((sum/16).rounded()))
        }}
        return result(out,w,h)
    }
    public static func pixels(source:[UInt32],width:Int,height:Int,settings:AdvancedSelectionSettings,points:[DrawingPoint])->DrawingRasterSelection?{
        guard bounds(width,height),source.count==width*height,settings.isValid,!points.isEmpty,points.allSatisfy({$0.isValid})else{return nil}
        func x(_ p:DrawingPoint)->Int{min(width-1,max(0,Int((p.x*Double(width-1)).rounded())))}
        func y(_ p:DrawingPoint)->Int{min(height-1,max(0,Int((p.y*Double(height-1)).rounded())))}
        func edge(_ mask:DrawingRasterSelection?)->DrawingRasterSelection?{settings.antiAlias ? antialiasRaster(mask):mask}
        if settings.mode=="subject"{return edge(try? foreground(source:source,width:width,height:height,point:points.last!,tolerance:settings.tolerance))}
        var out=[UInt32](repeating:0,count:source.count)
        switch settings.mode{
        case "magic":return edge(DrawingPixelTools.selectRegion(pixels:source,width:width,height:height,seedX:x(points.last!),seedY:y(points.last!),tolerance:settings.tolerance))
        case "colour-range":let target=source[y(points.last!)*width+x(points.last!)];for i in source.indices where similar(source[i],target,settings.tolerance){out[i]=0xffffffff}
        case "quick":let n=min(12,points.count);var seeds=Set<Int>();for i in 0..<n{let p=points[n==1 ? 0:i*(points.count-1)/(n-1)],seed=y(p)*width+x(p);guard seeds.insert(seed).inserted,out[seed]==0 else{continue};if let candidate=DrawingPixelTools.selectRegion(pixels:source,width:width,height:height,seedX:seed%width,seedY:seed/width,tolerance:settings.tolerance){for j in out.indices where candidate.pixels[j] != 0{out[j]=0xffffffff}}}
        default:return nil
        };return edge(result(out,width,height))
    }
    public enum ForegroundError:LocalizedError{
        case invalid,invisible,boundary,ambiguous,speck
        public var errorDescription:String?{
            switch self{
            case .invalid:return "Foreground selection requires a valid original-paper raster and tap within the pixel budget."
            case .invisible:return "Tap a visible interior pixel, not the transparent background."
            case .boundary:return "Tap inside the foreground, away from the paper boundary."
            case .ambiguous:return "No reliable edge separates this tap from the background. Use Quick Select or a manual outline."
            case .speck:return "Only an isolated colour speck could be identified. Tap a clearer foreground or use Quick Select."
            }
        }
    }
    /// Same original-pixel, user-seeded local segmentation on both hosts; no semantic model.
    public static func foreground(source:[UInt32],width:Int,height:Int,point:DrawingPoint,tolerance:Int)throws->DrawingRasterSelection{
        guard bounds(width,height),source.count==width*height,point.isValid,(0...64).contains(tolerance)else{throw ForegroundError.invalid}
        let w=width,h=height,px=min(w-1,max(0,Int((point.x*Double(w-1)).rounded()))),py=min(h-1,max(0,Int((point.y*Double(h-1)).rounded()))),seed=py*w+px
        guard alpha(source[seed])>=16 else{throw ForegroundError.invisible}
        if source.contains(where:{alpha($0)<16}),let island=alphaIsland(source,w,h,seed){
            switch island {
            case .mask(let mask):return DrawingRasterSelection(width:w,height:h,pixels:mask)
            case .plate(let x,let y,let rw,let rh,let varied):
                let local:[UInt32]?
                do {local=try edgeBasin(source,rw,rh,(py-y)*rw+px-x,tolerance,y*w+x,w)}
                catch {if varied{throw error};local=nil}
                var output=[UInt32](repeating:0,count:w*h)
                for j in 0..<rh {let dest=(y+j)*w+x;for i in 0..<rw{output[dest+i]=local?[j*rw+i] ?? 0xffffffff}}
                return DrawingRasterSelection(width:w,height:h,pixels:output)
            }
        }
        guard px>0,py>0,px<w-1,py<h-1 else{throw ForegroundError.boundary}
        return DrawingRasterSelection(width:w,height:h,pixels:try edgeBasin(source,w,h,seed,tolerance))
    }
    private enum Island {case mask([UInt32]);case plate(Int,Int,Int,Int,Bool)}
    private static func alphaIsland(_ source:[UInt32],_ w:Int,_ h:Int,_ seed:Int)->Island?{
        let n=source.count
        var out=[UInt32](repeating:0,count:n),queue=[Int32](repeating:0,count:n),head=0,tail=1,touchesBoundary=false
        var loX=w,loY=h,hiX=0,hiY=0,opaque=true,varied=false,hasFringe=false
        queue[0]=Int32(seed);out[seed]=pixel(alpha(source[seed]))
        func add(_ i:Int){if out[i]==0 && alpha(source[i])>=16{out[i]=pixel(alpha(source[i]));queue[tail]=Int32(i);tail+=1}}
        while head<tail{
            let i=Int(queue[head]),x=i%w,y=i/w;head+=1
            loX=min(loX,x);loY=min(loY,y);hiX=max(hiX,x);hiY=max(hiY,y)
            if alpha(source[i]) != 255{opaque=false}
            if !varied && delta(source[i],source[seed])>=8{varied=true}
            if x==0||x==w-1||y==0||y==h-1{touchesBoundary=true}
            if x>0{add(i-1)};if x+1<w{add(i+1)};if y>0{add(i-w)};if y+1<h{add(i+w)}
        }
        if touchesBoundary && tail*100>n*98{return nil}
        func fringe(_ i:Int){if out[i]==0{let a=alpha(source[i]);if (1...15).contains(a){out[i]=pixel(a);hasFringe=true}}}
        for j in 0..<tail{
            let i=Int(queue[j]),x=i%w,y=i/w
            if x>0{fringe(i-1)};if x+1<w{fringe(i+1)};if y>0{fringe(i-w)};if y+1<h{fringe(i+w)}
        }
        let rw=hiX-loX+1,rh=hiY-loY+1
        if opaque && !hasFringe && rw>=8 && rh>=8 && tail==rw*rh{return .plate(loX,loY,rw,rh,varied)}
        return .mask(out)
    }
    private static func delta(_ a:UInt32,_ b:UInt32)->Int{
        max(max(difference(a,b,2),difference(a,b,1)),max(difference(a,b,0),abs(alpha(a)-alpha(b))))
    }
    private static func smooth(_ source:[UInt32],_ w:Int,_ h:Int,_ offset:Int,_ stride:Int)->[UInt32]{
        var out=[UInt32](repeating:0,count:w*h)
        for i in out.indices{
            let x=i%w,y=i/w,p=offset+y*stride+x
            let a=source[p],l=source[x>0 ? p-1:p],r=source[x+1<w ? p+1:p],u=source[y>0 ? p-stride:p],d=source[y+1<h ? p+stride:p]
            if a==l && a==r && a==u && a==d{out[i]=a;continue}
            func channel(_ s:UInt32)->UInt32{
                let total=(a>>s&255)*4+(l>>s&255)+(r>>s&255)+(u>>s&255)+(d>>s&255)+4
                return (total/8)<<s
            }
            out[i]=channel(24)|channel(16)|channel(8)|channel(0)
        }
        return out
    }
    private static func edgeBasin(_ source:[UInt32],_ w:Int,_ h:Int,_ seed:Int,_ tolerance:Int,_ offset:Int=0,_ rowStride:Int?=nil)throws->[UInt32]{
        guard seed%w>0,seed%w<w-1,seed/w>0,seed/w<h-1 else{throw ForegroundError.boundary}
        let stride=rowStride ?? w,n=w*h,filtered=smooth(source,w,h,offset,stride)
        func raw(_ i:Int)->UInt32{source[stride==w ? offset+i : offset+(i/w)*stride+i%w]}
        func edge(_ i:Int,_ j:Int)->Int{filtered[i]==filtered[j] && raw(i)==raw(j) ? 0:(3*delta(filtered[i],filtered[j])+delta(raw(i),raw(j))+2)/4}
        // A bounded, intrusive minimax queue; no duplicate heap records on decrease-key.
        var cost=[Int16](repeating:256,count:n),next=[Int32](repeating:0,count:n),prev=[Int32](repeating:0,count:n),heads=[Int32](repeating:-1,count:256)
        func push(_ i:Int,_ v:Int){
            let old=Int(cost[i]);if old<0||old<=v{return}
            if old<256{
                let a=prev[i],b=next[i]
                if a<0{heads[old]=b}else{next[Int(a)]=b}
                if b>=0{prev[Int(b)]=a}
            }
            let first=heads[v];prev[i] = -1;next[i]=first;if first>=0{prev[Int(first)]=Int32(i)}
            heads[v]=Int32(i);cost[i]=Int16(v)
        }
        for x in 0..<w{push(x,0);push((h-1)*w+x,0)}
        for y in 0..<h{push(y*w,0);push(y*w+w-1,0)}
        var barrier = -1
        search: for level in 0...255{
            while heads[level]>=0{
                let i=Int(heads[level]),following=next[i];heads[level]=following;if following>=0{prev[Int(following)] = -1};cost[i] = -1
                if i==seed{barrier=level;break search}
                let x=i%w,y=i/w
                if x>0 && cost[i-1]>=0{push(i-1,max(level,edge(i,i-1)))}
                if x+1<w && cost[i+1]>=0{push(i+1,max(level,edge(i,i+1)))}
                if y>0 && cost[i-w]>=0{push(i-w,max(level,edge(i,i-w)))}
                if y+1<h && cost[i+w]>=0{push(i+w,max(level,edge(i,i+w)))}
            }
        }
        guard barrier>=3 else{throw ForegroundError.ambiguous}
        let limit=barrier-1,drift=max(8+2*tolerance,min(56,2*barrier+8)),tone=filtered[seed],originalTone=raw(seed)
        var out=[UInt32](repeating:0,count:n),head=0,tail=1;next[0]=Int32(seed);out[seed]=pixel(alpha(raw(seed)))
        // Reuse queue links as a foreground BFS queue and retain original alpha.
        func add(_ i:Int,_ j:Int){
            if out[j]==0 && alpha(raw(j))>=16 && edge(i,j)<=limit && (delta(tone,filtered[j])<=drift || delta(originalTone,raw(j))<=drift){
                out[j]=pixel(alpha(raw(j)));next[tail]=Int32(j);tail+=1
            }
        }
        while head<tail{
            let i=Int(next[head]),x=i%w,y=i/w;head+=1
            guard x>0,x<w-1,y>0,y<h-1 else{throw ForegroundError.ambiguous}
            add(i,i-1);add(i,i+1);add(i,i-w);add(i,i+w)
        }
        guard tail>=max(4,min(24,n/262144))else{throw ForegroundError.speck}
        return out
    }
    public static func combine(prior:DrawingRasterSelection?,next:DrawingRasterSelection,mode:String)->DrawingRasterSelection?{
        guard next.isValid,["replace","add","subtract","intersect"].contains(mode),prior?.isValid != false else{return nil};if mode=="replace" || (prior==nil && mode=="add"){return next};guard let prior else{return nil};let w=next.width,h=next.height;var out=[UInt32](repeating:0,count:w*h)
        for i in out.indices{let x=i%w,y=i/w,ix=min(prior.width-1,(2*x+1)*prior.width/(2*w)),iy=min(prior.height-1,(2*y+1)*prior.height/(2*h));let a=alpha(prior.pixels[iy*prior.width+ix]),b=alpha(next.pixels[i]);out[i]=pixel(mode=="add" ? max(a,b):mode=="subtract" ? (a*(255-b)+127)/255:(a*b+127)/255)};return result(out,w,h)
    }
    public enum SelectionError:LocalizedError{case invalid,initial,small;public var errorDescription:String?{switch self{case .invalid:return "Invalid selection settings.";case .initial:return "Make an initial selection first.";case .small:return "The selection is too small to feather."}}}
    public static func prepare(prior:DrawingRasterSelection?,candidate:DrawingRasterSelection,settings:AdvancedSelectionSettings)throws->DrawingRasterSelection?{
        guard candidate.isValid,settings.isValid else{throw SelectionError.invalid}
        guard prior != nil || !["subtract","intersect"].contains(settings.combine)else{throw SelectionError.initial}
        guard let soft=feather(candidate,radius:Int(settings.feather.rounded()))else{throw SelectionError.small}
        return combine(prior:prior,next:soft,mode:settings.combine)
    }
    public static func invert(_ v:DrawingRasterSelection)->DrawingRasterSelection?{v.isValid ? result(v.pixels.map{pixel(255-alpha($0))},v.width,v.height):nil}
    public static func feather(_ v:DrawingRasterSelection,radius:Int)->DrawingRasterSelection?{
        guard v.isValid,(0...64).contains(radius)else{return nil};if radius==0{return v};let w=v.width,h=v.height,d=2*radius+1;var temp=[Int](repeating:0,count:w*h),out=[UInt32](repeating:0,count:w*h)
        for y in 0..<h{let row=y*w;var sum=0;for x in 0...min(radius,w-1){sum+=alpha(v.pixels[row+x])};for x in 0..<w{temp[row+x]=(sum+d/2)/d;if x-radius>=0{sum-=alpha(v.pixels[row+x-radius])};if x+radius+1<w{sum+=alpha(v.pixels[row+x+radius+1])}}}
        for x in 0..<w{var sum=0;for y in 0...min(radius,h-1){sum+=temp[y*w+x]};for y in 0..<h{out[y*w+x]=pixel((sum+d/2)/d);if y-radius>=0{sum-=temp[(y-radius)*w+x]};if y+radius+1<h{sum+=temp[(y+radius+1)*w+x]}}};return result(out,w,h)
    }
    public static func expand(_ v:DrawingRasterSelection,radius:Int)->DrawingRasterSelection?{
        guard v.isValid,(-64...64).contains(radius)else{return nil};if radius==0{return v};let w=v.width,h=v.height,r=abs(radius),grow=radius>0;var temp=[Int](repeating:0,count:w*h),out=[UInt32](repeating:0,count:w*h)
        func line(_ input:[Int])->[Int]{let n=input.count;var deque=[Int](repeating:0,count:n+2*r+1),output=[Int](repeating:0,count:n),head=0,tail=0;func at(_ i:Int)->Int{i<0||i>=n ? 0:input[i]};for i in -r..<(n+r){let a=at(i);while head<tail && (grow ? at(deque[tail-1])<=a:at(deque[tail-1])>=a){tail-=1};deque[tail]=i;tail+=1;while head<tail && deque[head]<i-2*r{head+=1};if i>=r{output[i-r]=at(deque[head])}};return output}
        for y in 0..<h{let row=line((0..<w).map{alpha(v.pixels[y*w+$0])});for x in 0..<w{temp[y*w+x]=row[x]}};for x in 0..<w{let col=line((0..<h).map{temp[$0*w+x]});for y in 0..<h{out[y*w+x]=pixel(col[y])}};return result(out,w,h)
    }
}
