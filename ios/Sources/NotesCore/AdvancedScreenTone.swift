import Foundation

/// Rotated amplitude-modulated screen in original paper-pixel coordinates; straight ARGB.
public struct AdvancedScreenTone:Codable,Equatable,Sendable {
    public var pattern:String;public var period,angle:Double;public var ink,paper:String;public var preserveInk:Bool
    public init(pattern:String="dots",period:Double=10,angle:Double=45,ink:String="#151515",paper:String="#FFFFFF",preserveInk:Bool=true){
        self.pattern=pattern;self.period=period;self.angle=angle;self.ink=ink;self.paper=paper;self.preserveInk=preserveInk
    }
    private static func rgb(_ s:String)->UInt32?{guard s.utf8.count==7,s.first=="#",s.dropFirst().utf8.allSatisfy({(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}) else{return nil};return UInt32(s.dropFirst(),radix:16)}
    public var isValid:Bool{["dots","lines","cross"].contains(pattern)&&(2...96).contains(period)&&(-180...180).contains(angle)&&Self.rgb(ink) != nil&&Self.rgb(paper) != nil}
    private static let dotRanks:[Double]=(0...2048).map{ index in
        let rr=Double(index)/4096
        if rr<=0.25{return .pi*rr}
        return max(0,min(1,Double.pi*rr-4*(rr*acos(0.5/sqrt(rr))-0.5*sqrt(rr-0.25))))
    }
    private static func rank(_ x:Double,_ y:Double,_ style:Int)->Double{
        let dx=abs(x-floor(x+0.5)),dy=abs(y-floor(y+0.5))
        if style==1{return 2*dy};if style==2{let v=1-2*min(dx,dy);return 1-v*v}
        return dotRanks[max(0,min(2048,Int(((dx*dx+dy*dy)*4096).rounded())))]
    }
    @discardableResult public func apply(pixels:inout [UInt32],width:Int,height:Int,sourceWidth:Int?=nil,amount:Double=1)->Bool{
        let sw=sourceWidth ?? width
        guard isValid,AdvancedEffectLimits.raster(width,height),pixels.count==width*height,(1...4096).contains(sw),(0...1).contains(amount),let ic=Self.rgb(ink),let pc=Self.rgb(paper) else{return false}
        if amount==0{return true}
        func ch(_ v:UInt32,_ s:Int)->Double{Double((v >> s)&255)}
        let ir=ch(ic,16),ig=ch(ic,8),ib=ch(ic,0),pr=ch(pc,16),pg=ch(pc,8),pb=ch(pc,0)
        let step=Double(sw)/Double(width)/period,theta=angle*Double.pi/180,co=cos(theta)*step,si=sin(theta)*step
        let style=pattern=="lines" ? 1:(pattern=="cross" ? 2:0),visibility=max(0,min(1,1/step-1))
        let du=[(-co-si)*0.25,(co-si)*0.25,(-co+si)*0.25,(co+si)*0.25]
        let dv=[(si-co)*0.25,(-si-co)*0.25,(si+co)*0.25,(-si+co)*0.25]
        for y in 0..<height{for x in 0..<width{
            let i=y*width+x,v=pixels[i];if v>>24==0{continue}
            let r=ch(v,16),g=ch(v,8),b=ch(v,0),light=(0.2126*r+0.7152*g+0.0722*b)/255
            let t=amount*(preserveInk ? max(0,min(1,(light-0.1)/0.12)):1);if t==0{continue}
            let density=max(0,min(1,1-light)),xx=Double(x)+0.5,yy=Double(y)+0.5,u=xx*co+yy*si,w = -xx*si+yy*co
            var covered=0.0
            if density>=1{covered=1}else if density>0 && visibility>0{for k in 0..<4 where Self.rank(u+du[k],w+dv[k],style)<density{covered+=0.25}}
            let k=density+(covered-density)*visibility
            func channel(_ old:Double,_ p:Double,_ ink:Double)->UInt32{UInt32(max(0,min(255,(old+(p+(ink-p)*k-old)*t).rounded())))}
            pixels[i]=(v&0xff000000)|(channel(r,pr,ir)<<16)|(channel(g,pg,ig)<<8)|channel(b,pb,ib)
        }}
        return true
    }
}
public enum AdvancedEffectLimits {
    public static func raster(_ w:Int,_ h:Int)->Bool{(1...4096).contains(w)&&(1...4096).contains(h)&&w*h<=4194304}
    public static func allows(_ w:Int,_ h:Int,_ stack:AdvancedEffectStack?)->Bool{raster(w,h)&&(max(w,h)<=2048 || stack?.effects.contains(where:{$0.effectId=="restore-learned" && $0.amount>0}) != true)}
    public static func layer(_ w:Int,_ h:Int,_ l:DrawingLayer)->Bool{(l.effect != "learned-denoise" || max(w,h)<=2048) && ((l.advancedMaterial==nil && l.advancedImageEffects==nil)||allows(w,h,l.advancedImageEffects))}
}
