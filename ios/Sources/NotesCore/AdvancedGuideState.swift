import Foundation
public struct AdvancedGuideState:Codable,Equatable,Sendable{
    public var mode:String;public var spacingX:Double;public var spacingY:Double;public var divisions:Int
    public var color:String;public var opacity:Double;public var gridSnap:Bool;public var guideSnap:Bool;public var smartSnap:Bool
    public var perspectiveKind:String;public var vanishingPoints:[GeometryPoint];public var perspectiveDivisions:Int
    public var horizon:Bool;public var horizonAngle:Double;public var symmetry:String;public var measurementUnit:String;public var measurementScale:Double;public var snapObjects:Bool?;public var dynamicPerspective:Bool?
    public init(mode:String="square",spacingX:Double=64,spacingY:Double=64,divisions:Int=1,color:String="#D8BE84",opacity:Double=0.35,gridSnap:Bool=false,guideSnap:Bool=false,smartSnap:Bool=false,perspectiveKind:String="one",vanishingPoints:[GeometryPoint]=[.init(x:0.5,y:0.5)],perspectiveDivisions:Int=8,horizon:Bool=true,horizonAngle:Double=0,symmetry:String="none",measurementUnit:String="px",measurementScale:Double=1,snapObjects:Bool?=nil,dynamicPerspective:Bool?=nil){
        self.mode=mode;self.spacingX=spacingX;self.spacingY=spacingY;self.divisions=divisions;self.color=color;self.opacity=opacity;self.gridSnap=gridSnap;self.guideSnap=guideSnap;self.smartSnap=smartSnap;self.perspectiveKind=perspectiveKind;self.vanishingPoints=vanishingPoints;self.perspectiveDivisions=perspectiveDivisions;self.horizon=horizon;self.horizonAngle=horizonAngle;self.symmetry=symmetry;self.measurementUnit=measurementUnit;self.measurementScale=measurementScale;self.snapObjects=snapObjects;self.dynamicPerspective=dynamicPerspective
    }
    public func isValid()->Bool{
        let count:Int;switch perspectiveKind{case "one","curved":count=1;case "two":count=2;case "three":count=3;default:return false}
        let validColor=color.utf8.count==7 && color.first=="#" && color.dropFirst().unicodeScalars.allSatisfy{("0123456789ABCDEFabcdef").unicodeScalars.contains($0)}
        return ["none","square","rectangular","isometric","custom","perspective"].contains(mode) && (1...4096).contains(spacingX) && (1...4096).contains(spacingY) && (1...32).contains(divisions) && validColor && (0...1).contains(opacity) && vanishingPoints.count==count && Set(vanishingPoints).count==count && vanishingPoints.allSatisfy{$0.valid && (-2...3).contains($0.x) && (-2...3).contains($0.y)} && (2...32).contains(perspectiveDivisions) && (-360...360).contains(horizonAngle) && ["none","horizontal","vertical","both"].contains(symmetry) && ["px","mm","cm","m","in","pt"].contains(measurementUnit) && (1e-6...1e6).contains(measurementScale)
    }
    private func paper(_ w:Int,_ h:Int)throws->GeometryRect{guard isValid(),(1...4096).contains(w),(1...4096).contains(h)else{throw DrawingGeometryError.invalid("Invalid guide setup or paper")};return .init(x:0,y:0,width:Double(w),height:Double(h))}
    private func line(_ a:GeometryPoint,_ b:GeometryPoint)->GeometryPath{.init(nodes:[.init(point:a),.init(point:b)],closed:false)}
    private func gridPaths(_ r:GeometryRect)throws->[GeometryPath]{if ["square","rectangular","isometric","custom"].contains(mode){return try DrawingTechnicalGuides.grid(rect:r,type:mode,spacingX:spacingX,spacingY:spacingY,divisions:divisions)};return []}
    private func constructionPaths(_ r:GeometryRect)throws->[GeometryPath]{
        var result:[GeometryPath]=[]
        if mode=="perspective"{result += try DrawingTechnicalGuides.perspective(rect:r,kind:perspectiveKind,vanishingPoints:vanishingPoints.map{.init(x:$0.x*r.width,y:$0.y*r.height)},divisions:perspectiveDivisions,horizon:horizon,angle:horizonAngle)}
        if symmetry=="horizontal" || symmetry=="both"{result.append(line(.init(x:0,y:r.height/2),.init(x:r.width,y:r.height/2)))}
        if symmetry=="vertical" || symmetry=="both"{result.append(line(.init(x:r.width/2,y:0),.init(x:r.width/2,y:r.height)))};return result
    }
    public func paths(width:Int,height:Int)throws->[GeometryPath]{let r=try paper(width,height),p=try gridPaths(r)+constructionPaths(r);guard p.count<=4096 else{throw DrawingGeometryError.invalid("Guide path limit exceeded")};return p}
    public func snap(point:GeometryPoint,width:Int,height:Int,tolerance:Double)throws->GeometryPoint{
        let r=try paper(width,height);guard point.valid,tolerance.isFinite,tolerance>=0 else{throw DrawingGeometryError.invalid("Invalid snap")};if !gridSnap && !guideSnap && !smartSnap{return point}
        func localGrid()throws->[GeometryPath]{
            if !["square","rectangular","custom"].contains(mode){return try gridPaths(r)}
            let sx=spacingX/Double(divisions),sy=(mode=="square" ? spacingX:spacingY)/Double(divisions),gx=(point.x/sx).rounded()*sx,gy=(point.y/sy).rounded()*sy;var lines:[GeometryPath]=[]
            for x in [gx-sx,gx,gx+sx] where (0...r.width).contains(x) && abs(x-point.x)<=tolerance{lines.append(line(.init(x:x,y:0),.init(x:x,y:r.height)))}
            for y in [gy-sy,gy,gy+sy] where (0...r.height).contains(y) && abs(y-point.y)<=tolerance{lines.append(line(.init(x:0,y:y),.init(x:r.width,y:y)))};return lines
        }
        let grid=gridSnap || smartSnap ? try localGrid():[],guides=guideSnap || smartSnap ? try constructionPaths(r):[]
        if smartSnap{return try DrawingTechnicalGuides.smartSnap(point:point,guides:grid+guides,tolerance:tolerance)}
        if gridSnap && ["square","rectangular","custom"].contains(mode){let q=try DrawingTechnicalGuides.snapGrid(point:point,origin:.init(x:0,y:0),spacingX:spacingX,spacingY:mode=="square" ? spacingX:spacingY,divisions:divisions,tolerance:tolerance);if q != point,(0...r.width).contains(q.x),(0...r.height).contains(q.y){return q}}
        if gridSnap && mode=="isometric"{return try DrawingTechnicalGuides.smartSnap(point:point,guides:grid+guides,tolerance:tolerance)};return try DrawingTechnicalGuides.snap(point:point,guides:grid+guides,tolerance:tolerance)
    }
    public func measurement(a:GeometryPoint,b:GeometryPoint,dpi:Double)throws->GeometryMeasurement{guard isValid()else{throw DrawingGeometryError.invalid("Invalid guide measurement")};return try DrawingTechnicalGuides.measure(a:a,b:b,dpi:dpi,unit:measurementUnit,scale:measurementScale)}
    public func mirrors(point:GeometryPoint,width:Int,height:Int)throws->[GeometryPoint]{let r=try paper(width,height);guard point.valid else{throw DrawingGeometryError.invalid("Invalid symmetry point")};var p=[point]
        if symmetry=="horizontal" || symmetry=="both"{p.append(.init(x:point.x,y:r.height-point.y))}
        if symmetry=="vertical" || symmetry=="both"{p.append(.init(x:r.width-point.x,y:point.y))}
        if symmetry=="both"{p.append(.init(x:r.width-point.x,y:r.height-point.y))};var seen=Set<GeometryPoint>();return p.filter{seen.insert($0).inserted}}
}
