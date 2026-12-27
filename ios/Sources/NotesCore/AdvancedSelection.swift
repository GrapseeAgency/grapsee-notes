import Foundation
public struct AdvancedSelectionSettings:Equatable,Sendable{
    public var mode:String;public var combine:String;public var tolerance:Int;public var feather:Double
    public init(mode:String="rectangle",combine:String="replace",tolerance:Int=24,feather:Double=0){self.mode=mode;self.combine=combine;self.tolerance=tolerance;self.feather=feather}
    public var isValid:Bool{["rectangle","ellipse","freehand","polygon","magic","colour-range","subject","quick"].contains(mode) && ["replace","add","subtract","intersect"].contains(combine) && (0...64).contains(tolerance) && feather.isFinite && (0...64).contains(feather)}
}
public enum AdvancedSelection{
    private static func alpha(_ p:UInt32)->Int{Int(p>>24)}
    private static func pixel(_ a:Int)->UInt32{a<=0 ? 0:(UInt32(min(a,255))<<24)|0xffffff}
    private static func bounds(_ w:Int,_ h:Int)->Bool{(1...2048).contains(w)&&(1...2048).contains(h)}
    private static func result(_ p:[UInt32],_ w:Int,_ h:Int)->DrawingRasterSelection?{let v=DrawingRasterSelection(width:w,height:h,pixels:p);return v.isValid ? v:nil}
    private static func difference(_ a:UInt32,_ b:UInt32,_ channel:Int)->Int{abs(Int((a>>UInt32(8*channel))&255)-Int((b>>UInt32(8*channel))&255))}
    private static func similar(_ a:UInt32,_ b:UInt32,_ t:Int)->Bool{(0...3).allSatisfy{difference(a,b,$0)<=t}}
    public static func shape(width:Int,height:Int,mode:String,points:[DrawingPoint])->DrawingRasterSelection?{
        guard bounds(width,height),points.count>=2,points.allSatisfy({$0.isValid})else{return nil};var out=[UInt32](repeating:0,count:width*height);let a=points.first!,b=points.last!,w=Double(width),h=Double(height)
        let left=min(a.x,b.x)*w,right=max(a.x,b.x)*w,top=min(a.y,b.y)*h,bottom=max(a.y,b.y)*h
        if mode=="rectangle"||mode=="ellipse"{guard right-left>=0.5,bottom-top>=0.5 else{return nil};let cx=(left+right)/2,cy=(top+bottom)/2,rx=(right-left)/2,ry=(bottom-top)/2
            for y in max(0,Int(floor(top)))..<min(height,Int(ceil(bottom))){for x in max(0,Int(floor(left)))..<min(width,Int(ceil(right))){let px=Double(x)+0.5,py=Double(y)+0.5,dx=(px-cx)/rx,dy=(py-cy)/ry;if px>=left && px<=right && py>=top && py<=bottom && (mode=="rectangle" || dx*dx+dy*dy<=1){out[y*width+x]=0xffffffff}}}
        }else if ["polygon","freehand"].contains(mode){guard points.count>=3 else{return nil};let count=min(points.count,512);let ps=(0..<count).map{points[$0*(points.count-1)/(count-1)]}
            for y in 0..<height{let py=(Double(y)+0.5)/h;var spans:[Double]=[];for i in ps.indices{let p=ps[i],q=ps[(i+1)%ps.count];if (p.y>py) != (q.y>py){spans.append((p.x+(py-p.y)*(q.x-p.x)/(q.y-p.y))*w)}};spans.sort();var i=0;while i+1<spans.count{let start=min(width,max(0,Int(ceil(spans[i]-0.5)))),end=min(width,max(0,Int(ceil(spans[i+1]-0.5))));if end>start{for x in start..<end{out[y*width+x]=0xffffffff}};i+=2}}
        }else{return nil};return result(out,width,height)
    }
    public static func pixels(source:[UInt32],width:Int,height:Int,settings:AdvancedSelectionSettings,points:[DrawingPoint])->DrawingRasterSelection?{
        guard bounds(width,height),source.count==width*height,settings.isValid,!points.isEmpty,points.allSatisfy({$0.isValid})else{return nil}
        func x(_ p:DrawingPoint)->Int{min(width-1,max(0,Int((p.x*Double(width-1)).rounded())))}
        func y(_ p:DrawingPoint)->Int{min(height-1,max(0,Int((p.y*Double(height-1)).rounded())))}
        var out=[UInt32](repeating:0,count:source.count)
        switch settings.mode{
        case "magic":return DrawingPixelTools.selectRegion(pixels:source,width:width,height:height,seedX:x(points.last!),seedY:y(points.last!),tolerance:settings.tolerance)
        case "colour-range":let target=source[y(points.last!)*width+x(points.last!)];for i in source.indices where similar(source[i],target,settings.tolerance){out[i]=0xffffffff}
        case "quick":let n=min(12,points.count);var seeds=Set<Int>();for i in 0..<n{let p=points[n==1 ? 0:i*(points.count-1)/(n-1)],seed=y(p)*width+x(p);guard seeds.insert(seed).inserted,out[seed]==0 else{continue};if let candidate=DrawingPixelTools.selectRegion(pixels:source,width:width,height:height,seedX:seed%width,seedY:seed/width,tolerance:settings.tolerance){for j in out.indices where candidate.pixels[j] != 0{out[j]=0xffffffff}}}
        case "subject":if source.contains(where:{alpha($0)<16}){for i in source.indices{out[i]=pixel(alpha(source[i]))}}else{
            var seen=[Bool](repeating:false,count:source.count),queue=[Int](repeating:0,count:source.count),origin=[UInt32](repeating:0,count:source.count),head=0,tail=0;let corners=[source[0],source[width-1],source[(height-1)*width],source.last!]
            func enqueue(_ i:Int,_ target:UInt32){if !seen[i] && similar(source[i],target,settings.tolerance){seen[i]=true;queue[tail]=i;origin[tail]=target;tail+=1}}
            func seed(_ i:Int){let target=corners.min{a,b in (0...3).reduce(0){$0+difference(source[i],a,$1)} < (0...3).reduce(0){$0+difference(source[i],b,$1)}}!;enqueue(i,target)}
            for ix in 0..<width{seed(ix);seed((height-1)*width+ix)};for iy in 0..<height{seed(iy*width);seed(iy*width+width-1)};while head<tail{let i=queue[head],target=origin[head];head+=1;let ix=i%width,iy=i/width;if ix>0{enqueue(i-1,target)};if ix+1<width{enqueue(i+1,target)};if iy>0{enqueue(i-width,target)};if iy+1<height{enqueue(i+width,target)}};for i in out.indices where !seen[i]{out[i]=0xffffffff}
        }
        default:return nil
        };return result(out,width,height)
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
