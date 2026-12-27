import Foundation
public struct AdvancedDiagramStyle:Codable,Equatable,Sendable{
    public var fillColor:String;public var strokeColor:String;public var textColor:String
    public var strokeWidth:Double;public var fontSize:Double;public var opacity:Double;public var cornerRadius:Double
    public var fontFamily:String;public var bold:Bool;public var italic:Bool;public var underline:Bool;public var textAlign:String
    public var connectorWidth:Double;public var shadow:Bool
    public init(fillColor:String="#E8E1C9",strokeColor:String="#6B794D",textColor:String="#263324",strokeWidth:Double=2,fontSize:Double=24,opacity:Double=1,cornerRadius:Double=12,fontFamily:String="serif",bold:Bool=false,italic:Bool=false,underline:Bool=false,textAlign:String="center",connectorWidth:Double=2.5,shadow:Bool=false){
        self.fillColor=fillColor;self.strokeColor=strokeColor;self.textColor=textColor;self.strokeWidth=strokeWidth;self.fontSize=fontSize;self.opacity=opacity;self.cornerRadius=cornerRadius;self.fontFamily=fontFamily;self.bold=bold;self.italic=italic;self.underline=underline;self.textAlign=textAlign;self.connectorWidth=connectorWidth;self.shadow=shadow
    }
    public var isValid:Bool{
        func color(_ s:String)->Bool{s.utf8.count==7 && s.first=="#" && s.dropFirst().unicodeScalars.allSatisfy{"0123456789ABCDEFabcdef".unicodeScalars.contains($0)}}
        return [fillColor,strokeColor,textColor].allSatisfy(color) && (0.5...128).contains(strokeWidth) && (6...256).contains(fontSize) && (0...1).contains(opacity) && (0...512).contains(cornerRadius) && ["serif","sans","mono","system","Fraunces","fraunces","cormorant-garamond","system-serif","system-sans","system-mono"].contains(fontFamily) && ["left","center","right"].contains(textAlign) && (0.5...128).contains(connectorWidth)
    }
    private enum CodingKeys:String,CodingKey{case fillColor,strokeColor,textColor,strokeWidth,fontSize,opacity,cornerRadius,fontFamily,bold,italic,underline,textAlign,connectorWidth,shadow}
    public init(from decoder:Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self)
        self.init(fillColor:try c.decode(String.self,forKey:.fillColor),strokeColor:try c.decode(String.self,forKey:.strokeColor),textColor:try c.decode(String.self,forKey:.textColor),strokeWidth:try c.decode(Double.self,forKey:.strokeWidth),fontSize:try c.decode(Double.self,forKey:.fontSize),opacity:try c.decode(Double.self,forKey:.opacity),cornerRadius:try c.decode(Double.self,forKey:.cornerRadius),fontFamily:try c.decodeIfPresent(String.self,forKey:.fontFamily) ?? "serif",bold:try c.decodeIfPresent(Bool.self,forKey:.bold) ?? false,italic:try c.decodeIfPresent(Bool.self,forKey:.italic) ?? false,underline:try c.decodeIfPresent(Bool.self,forKey:.underline) ?? false,textAlign:try c.decodeIfPresent(String.self,forKey:.textAlign) ?? "center",connectorWidth:try c.decodeIfPresent(Double.self,forKey:.connectorWidth) ?? 2.5,shadow:try c.decodeIfPresent(Bool.self,forKey:.shadow) ?? false)
        guard isValid else{throw DrawingGeometryError.invalid("Invalid diagram style")}
    }
}
public enum AdvancedDiagramState{
    public static func normalized(graph:GeometryDiagramGraph,width:Int,height:Int)throws->GeometryDiagramGraph{
        guard graph.isValid(),(1...4096).contains(width),(1...4096).contains(height)else{throw DrawingGeometryError.invalid("Invalid diagram or paper")}
        let w=Double(width),h=Double(height);var g=graph
        g.nodes=graph.nodes.map{n in var v=n;let r=n.rect;v.rect = .init(x:r.x/w,y:r.y/h,width:r.width/w,height:r.height/h);return v}
        guard g.isValid(normalized:true)else{throw DrawingGeometryError.invalid("Diagram exceeds normalized geometry bounds")};return g
    }
    public static func physical(graph:GeometryDiagramGraph,width:Int,height:Int)throws->GeometryDiagramGraph{
        guard graph.isValid(normalized:true),(1...4096).contains(width),(1...4096).contains(height)else{throw DrawingGeometryError.invalid("Invalid normalized diagram or paper")}
        let w=Double(width),h=Double(height);var g=graph;g.nodes=graph.nodes.map{n in var v=n;let r=n.rect;v.rect = .init(x:r.x*w,y:r.y*h,width:r.width*w,height:r.height*h);return v};return g
    }
}
