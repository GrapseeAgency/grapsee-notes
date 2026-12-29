#if DEBUG
import Foundation
import UIKit
import CryptoKit

/// Disposable, explicit native drawing test documents. No production fixture
/// paths, mock controls, whole-reference backgrounds, or fallback artwork.
enum PaperDrawingNativeFixture {
    static var requested:Bool{ProcessInfo.processInfo.arguments.contains("--paper-drawing-native-fixture")}
    private static var scenario:String{
        let prefix="--paper-drawing-scene="
        return ProcessInfo.processInfo.arguments.first(where:{$0.hasPrefix(prefix)}).map{String($0.dropFirst(prefix.count))} ?? "11.01"
    }
    static let now=ISO8601DateFormatter().date(from:"2026-12-28T22:00:00Z")!
    static let ids=(1...20).filter{$0 != 6}.map{String(format:"11.%02d",$0)}

    static func store()throws->FileNotesStore{
        precondition(requested)
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let directory=support.appendingPathComponent("GrapseePaperDrawingNative",isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let store=FileNotesStore(url:directory.appendingPathComponent("notes-v1.json"))
        // Keep successful real Saves when a test explicitly reopens the same
        // notebook. Missing or corrupt fixture input never touches user notes.
        if FileManager.default.fileExists(atPath:store.url.path){_ = try store.snapshot();return store}
        var book=NotesBook(store:store);try book.reload()
        _ = try book.save(id:nil,title:"Native drawing test notebook",body:"Disposable local creative workspace test.",now:now)
        return store
    }

    private enum Asset:String{
        case bird="paper-drawing-qa-bird"
        case text="paper-drawing-qa-text-scene"
        case animation="paper-drawing-qa-animation-scene"
        case transfer="paper-drawing-qa-transfer-scene"
        case cat="paper-drawing-qa-cat"
        var ext:String{self == .animation || self == .transfer ? "jpg":"png"}
        var sha:String{
            switch self{
            case .bird:return "cd65c7755f5344b97b0e63a701e858b84259e7c7fd7a9ac39e8441e89affa6c7"
            case .text:return "e06199fbc3f62dd9db32b434d4864d22172f21fc7fc7cc3e489480e6ccd26e68"
            case .animation:return "3fc6cc85e6f01e24cad470a69630bea0a4fcd23f57c356bdcce9d77484f91f7c"
            case .transfer:return "a9ac7bdb8943ea7e87488ad7a3553360a47ea8a3a709760624e7824e5a3ebc34"
            case .cat:return "1f3916d6c3e00db13aeef1daa9d5cf7697c658d25d1f9a8606e584de30c02a47"
            }
        }
    }
    private static func bytes(_ asset:Asset)throws->Data{
        guard let path=Bundle.main.url(forResource:asset.rawValue,withExtension:asset.ext)else{throw CocoaError(.fileNoSuchFile)}
        let bytes=try Data(contentsOf:path)
        let hash=SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
        guard hash==asset.sha,bytes.count<=2*1024*1024,UIImage(data:bytes)?.cgImage != nil else{throw CocoaError(.fileReadCorruptFile)}
        return bytes
    }
    private static func require(_ result:Bool)throws{guard result else{throw CocoaError(.fileReadCorruptFile)}}
    private static func image(_ asset:Asset,rect:GeometryRect = .init(x:0,y:0,width:1,height:1))throws->DrawingObject{
        DrawingObject(kind:"image",toolId:"import.image",points:[.init(x:rect.x,y:rect.y),.init(x:rect.x+rect.width,y:rect.y+rect.height)],
            imageBase64:try bytes(asset).base64EncodedString(),advancedAssetName:asset.rawValue,advancedAssetKind:asset.ext=="jpg" ? "jpeg":"png")
    }
    private static func p(_ x:Double,_ y:Double)->GeometryPoint{.init(x:(x-83)*2,y:(y-74)*2)}
    private static func path(_ engine:inout DrawingEngine,_ source:String,fill:String?,stroke:String?,width:Double,
                             matrix:[Double]=[1,0,0,1,0,0])throws{
        func mapped(_ value:GeometryPoint)->GeometryPoint{
            p(matrix[0]*value.x+matrix[2]*value.y+matrix[4],matrix[1]*value.x+matrix[3]*value.y+matrix[5])
        }
        let parsed=try EditableSvgCurves.parse(source)
        let contours=parsed.contours.map{contour in
            GeometryPath(nodes:contour.nodes.map{node in
                GeometryNode(point:mapped(node.point),incoming:node.incoming.map(mapped),outgoing:node.outgoing.map(mapped),mode:node.mode)
            },closed:contour.closed)
        }
        let style=AdvancedVectorStyle(fillColor:fill,strokeColor:stroke,strokeWidth:max(0.5,width*2*hypot(matrix[0],matrix[1])))
        try require(engine.insertAdvancedVector(.init(contours:contours),style:style))
    }
    private struct Cubic{
        let a:GeometryPoint,b:GeometryPoint,c:GeometryPoint,d:GeometryPoint
        func split(_ t:Double)->(Cubic,Cubic){
            func lerp(_ a:GeometryPoint,_ b:GeometryPoint)->GeometryPoint{
                .init(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t)
            }
            let p=lerp(a,b),q=lerp(b,c),r=lerp(c,d),s=lerp(p,q),u=lerp(q,r),v=lerp(s,u)
            return (.init(a:a,b:p,c:s,d:v),.init(a:v,b:u,c:r,d:d))
        }
    }
    private static func flower(_ engine:inout DrawingEngine)throws{
        let matrix:[Double]=[1.19,0,0,1.19,331,200]
        try path(&engine,"M0 12Q-12 57 -4 118",fill:nil,stroke:"#477B59",width:4.7,matrix:matrix)
        try path(&engine,"M-8 99Q-67 84 -76 41Q-29 44 -8 99Z M-6 90 Q8 41 69 52 Q51 85 -6 90Z",fill:"#71AF78",stroke:"#34684D",width:1.5,matrix:matrix)
        try path(&engine,"M-8 99L-64 53 M-6 90Q19 67 56 56",fill:nil,stroke:"#35745A",width:1.5,matrix:matrix)
        let cubic=Cubic(a:.init(x:0,y:0),b:.init(x:-64,y:-99),c:.init(x:64,y:-99),d:.init(x:0,y:0))
        let (a,rest)=cubic.split(1.0/3)
        let (b,c)=rest.split(0.5)
        let segments=[a,b,c]
        for i in 0...7{
            let angle=Double(i)*Double.pi/4,co=cos(angle)*1.19,si=sin(angle)*1.19
            func mapped(_ point:GeometryPoint)->GeometryPoint{p(co*point.x-si*point.y+331,si*point.x+co*point.y+200)}
            var nodes=segments.enumerated().map{index,segment in
                GeometryNode(point:mapped(segment.a),incoming:mapped(segments[(index+2)%3].c),outgoing:mapped(segment.b),mode:"smooth")
            }
            let closed=i != 0
            if !closed{var end=nodes[0];end.outgoing=nil;nodes[0].incoming=nil;nodes.append(end)}
            try require(engine.insertAdvancedVector(.init(contours:[.init(nodes:nodes,closed:closed)]),
                style:.init(fillColor:"#FFF4CE",strokeColor:"#DC9344",strokeWidth:3.1)))
            try path(&engine,"M0 -20 L0 -59",fill:nil,stroke:"#E8BE75",width:1,matrix:[co,si,-si,co,331,200])
        }
        let centre=p(331,200)
        let round=try DrawingGeometry.shape(id:"ellipse",rect:.init(x:centre.x-25,y:centre.y-25,width:50,height:50))
        try require(engine.insertAdvancedVector(.init(contours:[round]),style:.init(fillColor:"#F7B938",strokeColor:"#DC9344",strokeWidth:2.6)))
    }
    private static func graph(_ engine:inout DrawingEngine)throws{
        func node(_ id:String,_ title:String,_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ color:String,root:Bool=false)->GeometryDiagramNode{
            let point=p(x,y)
            return GeometryDiagramNode(id:id,title:title,rect:.init(x:point.x,y:point.y,width:w*2,height:h*2),
                paint:.init(fillColor:root ? color:"#FFFFFF",strokeColor:color,textColor:root ? "#FFFFFF":"#181434",cornerRadius:26,bold:true))
        }
        let nodes=[node("root","My notebook",260,185,148,50,"#6923DA",root:true),
            node("folders","Folders",111,112,114,42,"#507BBB"),node("checklists","Checklists",111,266,114,42,"#348A78"),
            node("templates","Templates",441,112,114,42,"#BE6D44"),node("sketches","Sketches",441,266,114,42,"#AC5894")]
        let colors=["#507BBB","#348A78","#BE6D44","#AC5894"]
        let edges=nodes.dropFirst().enumerated().map{index,node in
            GeometryDiagramEdge(id:"edge-"+String(index),fromId:"root",toId:node.id,style:"curve",arrow:"none",paint:.init(color:colors[index]))
        }
        // The reference is a mind map; preserve real manual node positions,
        // then the actual radial layout control may lay it out on demand.
        let graph=GeometryDiagramGraph(nodes:nodes,edges:edges,kind:"mind-map",rootId:"root")
        let style=AdvancedDiagramStyle(strokeWidth:2.8,fontSize:23,cornerRadius:26,fontFamily:"sans")
        try require(engine.setAdvancedDiagramGraph(graph,style:style))
    }
    private static func timeline(_ engine:inout DrawingEngine,asset:Asset)throws{
        for index in 0..<8{
            if index>0{try require(engine.addFrame("Frame \(index+1)"))}
            try require(engine.insertObjects([try image(asset)]))
            let start=index*1000/12,end=(index+1)*1000/12
            try require(engine.setFrameDuration(end-start))
        }
        try require(engine.selectFrame(engine.document.frames[3].id))
        var offset=0
        let clips=engine.document.frames.map{frame in
            defer{offset+=frame.durationMs}
            return AdvancedFrameClip(frameId:frame.id,startMs:offset,durationMs:frame.durationMs)
        }
        let scene=AdvancedAnimationScene(name:"A river in bloom",durationMs:offset,clips:clips)
        var animation=AdvancedAnimationState(scenes:[scene],activeSceneId:scene.id,fps:12,playheadMs:clips[3].startMs,onionPrevious:1,onionNext:0,onionOpacity:0.32)
        animation.loopPlayback=true
        try require(engine.setAdvancedAnimationState(animation))
    }
    private static func presets(_ engine:inout DrawingEngine)throws{
        func save(_ name:String,_ profile:String,_ ink:String,_ size:Double,_ opacity:Double)throws{
            try require(engine.selectAdvancedBrush(profile,includeColor:true))
            var settings=engine.advancedBrushState.selectedProfile.settings;settings.size=size;settings.opacity=opacity
            try require(engine.updateAdvancedBrushSettings(settings));engine.setBrush(color:ink)
            try require(engine.saveAdvancedBrush(name,asNew:true,includeColor:true))
        }
        try save("Botanical ink","advanced.paper-studio-pen","#1A8976",5,0.9)
        try save("Pencil study","advanced.studio-pencil","#4A4658",4,1)
        try save("Felt lettering","advanced.paper-felt-pen","#6923DA",7,0.9)
        try save("Dry charcoal","advanced.charcoal-stick","#181434",12,0.8)
        guard let botanical=engine.advancedBrushState.custom.first(where:{$0.name=="Botanical ink"}),
            botanical.presetColor=="#1A8976",botanical.sourceBrushId=="advanced.paper-studio-pen" else{throw CocoaError(.fileReadCorruptFile)}
        try require(engine.selectAdvancedBrush(botanical.id,includeColor:true))
    }

    static func drawing(base:DrawingDocument)throws->DrawingDocument{
        precondition(requested)
        let id=scenario
        guard ids.contains(id),base.isValid else{throw CocoaError(.fileReadCorruptFile)}
        var document=base
        if !["11.01","11.02","11.03","11.04","11.07","11.17","11.20"].contains(id){
            document.width=1004;document.height=564
        }
        if id=="11.12"{
            document.width=2400;document.height=1600;document.background="#FFF4D8";document.resolutionDpi=300;document.transparentPaper=false
        }
        if id=="11.18" || id=="11.19"{
            document.title="A river in bloom";document.width=1920;document.height=1080;document.background="#FFFFFF"
        }
        var engine=DrawingEngine(document:document.normalizedPaperSchema())
        // Reject a default-document fallback rather than letting a synthetic
        // fixture look like a successful native reference frame.
        guard engine.document.id==document.id else{throw CocoaError(.fileReadCorruptFile)}
        switch id{
        case "11.01","11.02","11.03","11.04","11.12","11.14":break
        case "11.05":try require(engine.insertObjects([try image(.bird)]))
        case "11.07":
            for color in ["#C7B9D5","#243A61","#F78579","#F2AF35","#46B4AF","#6923DA"]{try require(engine.setAdvancedForeground(color))}
        case "11.08":
            try path(&engine,"M335 110 L425 162 L425 267 L335 319 L245 267 L245 162Z",fill:"#EEE6FF",stroke:"#6923DA",width:2)
            try path(&engine,"M245 162L335 215L425 162 M335 215V319",fill:nil,stroke:"#6923DA",width:2)
            try path(&engine,"M335 110V215 M245 267L425 162 M245 162L425 267",fill:nil,stroke:"#6923DA",width:0.65)
            try require(engine.setAdvancedGuideState(.init(mode:"square",spacingX:42,spacingY:42,color:"#DFD9DF",opacity:1,gridSnap:true)))
        case "11.09":try flower(&engine)
        case "11.10":try require(engine.insertObjects([try image(.cat,rect:.init(x:0.247,y:0.18,width:0.506,height:0.646))]))
        case "11.11":
            try path(&engine,"M341 99L221 147.83116883116884 L221 255.46753246753246 L341 323Z",fill:"#EEE6FF",stroke:"#6923DA",width:2)
            try path(&engine,"M341 99L469 154.96279069767442 L469 245.6046511627907 L341 323Z",fill:"#D8C8FF",stroke:"#6923DA",width:2)
            try path(&engine,"M221 255.46753246753246 L359.7459554000875 229.59554000874505 L469 245.6046511627907",fill:nil,stroke:"#6923DA",width:1)
            let guides=AdvancedGuideState(mode:"perspective",spacingX:50,spacingY:50,color:"#B6B6E4",opacity:0.4,guideSnap:true,perspectiveKind:"two",
                vanishingPoints:[.init(x:27.0/502,y:119.0/282),.init(x:473.0/502,y:119.0/282)],horizon:true)
            try require(engine.setAdvancedGuideState(guides))
        case "11.13":
            try require(engine.insertObjects([try image(.text)]))
            try require(engine.insertAdvancedText("A river in bloom",at:.init(x:290,y:194),style:.init(family:"caveat",fontSize:51,weight:700,alignment:"center",fillColor:"#FFFFFF")))
        case "11.15":
            try require(engine.insertObjects([try image(.bird)]))
            try require(engine.setAdvancedImageEffects(.init(adjustments:.init(exposure:0.3,contrast:0.14,saturation:0.24,temperature:0.06))))
        case "11.16":try graph(&engine)
        case "11.17":
            var input=AdvancedInputSettings(pressureCurve:[0,0.68,0.87,1],tiltEnabled:true)
            input.pressureEnabled=true;input.palmRejection=true;input.pencilDoubleTap="eraser";input.drawingHand="right"
            try require(engine.setAdvancedInputSettings(input))
        case "11.18":try timeline(&engine,asset:.animation)
        case "11.19":try timeline(&engine,asset:.transfer)
        case "11.20":try presets(&engine)
        default:throw CocoaError(.fileReadCorruptFile)
        }
        let result=engine.document.normalizedPaperSchema()
        guard result.isValid,try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(result))==result else{throw CocoaError(.fileReadCorruptFile)}
        return result
    }
}
#endif
