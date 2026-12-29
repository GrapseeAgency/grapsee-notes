import Foundation
public struct AdvancedTextStyle:Codable,Equatable,Sendable{
    public var family:String;public var fontSize:Double;public var weight:Int;public var italic:Bool;public var underline:Bool;public var strike:Bool;public var alignment:String;public var lineHeight:Double;public var tracking:Double;public var letterCase:String;public var fillColor:String;public var fillOpacity:Double;public var strokeColor:String?;public var strokeWidth:Double;public var effect:String;public var effectColor:String;public var effectAmount:Double;public var warp:String;public var warpAmount:Double
    public init(family:String="cormorant-garamond",fontSize:Double=48,weight:Int=400,italic:Bool=false,underline:Bool=false,strike:Bool=false,alignment:String="left",lineHeight:Double=1.2,tracking:Double=0,letterCase:String="original",fillColor:String="#E2C48D",fillOpacity:Double=1,strokeColor:String?=nil,strokeWidth:Double=0,effect:String="none",effectColor:String="#221B16",effectAmount:Double=0,warp:String="none",warpAmount:Double=0){self.family=family;self.fontSize=fontSize;self.weight=weight;self.italic=italic;self.underline=underline;self.strike=strike;self.alignment=alignment;self.lineHeight=lineHeight;self.tracking=tracking;self.letterCase=letterCase;self.fillColor=fillColor;self.fillOpacity=fillOpacity;self.strokeColor=strokeColor;self.strokeWidth=strokeWidth;self.effect=effect;self.effectColor=effectColor;self.effectAmount=effectAmount;self.warp=warp;self.warpAmount=warpAmount}
    public var isValid:Bool{
        func color(_ s:String)->Bool{s.utf8.count==7 && s.first=="#" && s.dropFirst().unicodeScalars.allSatisfy{("0123456789ABCDEFabcdef").unicodeScalars.contains($0)}}
        return ["cormorant-garamond","fraunces","noto-serif-bengali","system-serif","system-sans","system-mono","caveat"].contains(family) && (0.5...512).contains(fontSize) && (family=="caveat" ? (weight==400 || weight==700) : (family=="cormorant-garamond" ? (300...700).contains(weight):(100...900).contains(weight))) && ["left","center","right"].contains(alignment) && (0.5...3).contains(lineHeight) && (-20...100).contains(tracking) && ["original","upper","lower","title"].contains(letterCase) && color(fillColor) && (0...1).contains(fillOpacity) && (strokeColor.map(color) ?? true) && (0...100).contains(strokeWidth) && ["none","shadow","glow","outline","emboss","texture"].contains(effect) && color(effectColor) && (0...1).contains(effectAmount) && ["none","arc","wave"].contains(warp) && (-1...1).contains(warpAmount)
    }
    public func rendered(_ text:String)->String{let locale=Locale(identifier:"en_US_POSIX");switch letterCase{case "upper":return text.uppercased(with:locale);case "lower":return text.lowercased(with:locale);case "title":return text.capitalized(with:locale);default:return text}}
}

/// Shared deterministic geometry, expressed in the actual renderer coordinate
/// unit. The amount is the *visible peak*, not the control point distance.
/// Both native renderers consume the same sampled baseline and physical length;
/// the original document stores editable Unicode and the independent style.
public enum AdvancedTypographyBaseline{
    public static let segmentCount=192
    public static func points(warp:String,amount:Double,fontSize:Double,left:Double,baseline:Double,width:Double)->[GeometryPoint]?{
        guard ["arc","wave"].contains(warp),amount.isFinite,(-1...1).contains(amount),abs(amount)>1e-5,fontSize.isFinite,fontSize>0,left.isFinite,baseline.isFinite,width.isFinite,width>0 else{return nil}
        let amplitude=fontSize*2*amount
        let result=(0...segmentCount).map{i -> GeometryPoint in
            let t=Double(i)/Double(segmentCount)
            let offset:Double=i==0||i==segmentCount ? 0 : (warp=="arc" ? 4*t*(1-t):sin(2*Double.pi*t))
            return .init(x:left+t*width,y:baseline-amplitude*offset)
        }
        return result.allSatisfy{$0.valid} ? result:nil
    }
    public struct Placement:Equatable,Sendable{
        public var point:GeometryPoint;public var angleRadians:Double
        public init(point:GeometryPoint,angleRadians:Double){self.point=point;self.angleRadians=angleRadians}
    }
    public static func distances(_ points:[GeometryPoint])->[Double]?{
        guard (2...100_000).contains(points.count),points.allSatisfy({$0.valid})else{return nil}
        var result=[0.0];result.reserveCapacity(points.count)
        for i in 1..<points.count{let a=points[i-1],b=points[i];result.append(result.last!+hypot(b.x-a.x,b.y-a.y))}
        guard let end=result.last,end.isFinite,end>1e-9 else{return nil};return result
    }
    public static func placement(points:[GeometryPoint],distances:[Double],distance:Double)->Placement?{
        guard points.count==distances.count,points.count>=2,distance.isFinite,distances.first==0,let end=distances.last,end.isFinite,end>0 else{return nil}
        let q=min(end,max(0,distance));var low=0,high=distances.count
        while low<high{let mid=(low+high)/2;if distances[mid]<q{low=mid+1}else{high=mid}}
        var i=min(points.count-1,max(1,low));while i<points.count-1 && distances[i]-distances[i-1]<=1e-9{i+=1};while i>1 && distances[i]-distances[i-1]<=1e-9{i-=1}
        let a=points[i-1],b=points[i],delta=distances[i]-distances[i-1];guard delta>1e-9 else{return nil}
        let t=min(1,max(0,(q-distances[i-1])/delta));return .init(point:.init(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t),angleRadians:atan2(b.y-a.y,b.x-a.x))
    }
}
