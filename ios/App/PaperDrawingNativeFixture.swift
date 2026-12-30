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
    private static var warpIdentityVariant:Bool{ProcessInfo.processInfo.arguments.contains("--paper-drawing-warp-identity-fixture")}
    static let now=ISO8601DateFormatter().date(from:"2026-12-28T22:00:00Z")!
    static let ids=(1...20).filter{$0 != 6}.map{String(format:"11.%02d",$0)}

    static func store()throws->FileNotesStore{
        precondition(requested)
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let directory=support.appendingPathComponent(warpIdentityVariant ? "GrapseePaperDrawingWarpIdentity":"GrapseePaperDrawingNative",isDirectory:true)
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
    private static func flower(_ engine:inout DrawingEngine,dark:Bool)throws{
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
            let nodes=segments.enumerated().map{index,segment in
                GeometryNode(point:mapped(segment.a),incoming:mapped(segments[(index+2)%3].c),outgoing:mapped(segment.b),mode:"smooth")
            }
            try require(engine.insertAdvancedVector(.init(contours:[.init(nodes:nodes,closed:true)]),
                style:.init(fillColor:"#FFF4CE",strokeColor:"#DC9344",strokeWidth:3.094)))
            try path(&engine,"M0 -20 L0 -59",fill:nil,stroke:"#E8BE75",width:1,matrix:[co,si,-si,co,331,200])
        }
        let centre=p(331,200),radius=20.0*1.19*2
        let round=try DrawingGeometry.shape(id:"ellipse",rect:.init(x:centre.x-radius,y:centre.y-radius,width:radius*2,height:radius*2))
        try require(engine.insertAdvancedVector(.init(contours:[round]),style:.init(fillColor:"#FFBA2D",strokeColor:"#DC8737",strokeWidth:1.6*1.19*2)))
        // An independent actual open editable outline follows the filled
        // upper petal. De Casteljau split preserves the cubic and gives its
        // shared midpoint true mirrored tangent handles. No painted nodes.
        let (left,right)=cubic.split(0.5)
        func top(_ value:GeometryPoint)->GeometryPoint{p(value.x*1.19+331,value.y*1.19+200)}
        let overlay=GeometryPath(nodes:[
            GeometryNode(point:top(left.a),outgoing:top(left.b)),
            GeometryNode(point:top(right.a),incoming:top(left.c),outgoing:top(right.b),mode:"symmetric"),
            GeometryNode(point:top(right.d),incoming:top(right.c))
        ],closed:false)
        try require(engine.insertAdvancedVector(.init(contours:[overlay]),
            style:.init(fillColor:nil,strokeColor:dark ? "#7639E6":"#6A23DA",strokeWidth:2.0*1.19*2)))
        try require(engine.setAdvancedGuideState(.init(mode:"none",snapObjects:false)))
    }
    private static func graph(_ engine:inout DrawingEngine,dark:Bool)throws{
        // Theme-specific paints belong only to this explicit disposable
        // reference document. Ordinary saved graph paints are never recoloured.
        let leafFill=dark ? "#1C1B30":"#FFFFFF",leafText=dark ? "#F9F7FF":"#181434"
        func node(_ id:String,_ title:String,_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ color:String,root:Bool=false)->GeometryDiagramNode{
            let point=p(x,y)
            return GeometryDiagramNode(id:id,title:title,rect:.init(x:point.x,y:point.y,width:w*2,height:h*2),
                paint:.init(fillColor:root ? color:leafFill,strokeColor:color,textColor:root ? "#FFFFFF":leafText,cornerRadius:26,bold:true))
        }
        let nodes=[node("root","My notebook",260,185,148,50,dark ? "#7639E6":"#6A23DA",root:true),
            node("folders","Folders",111,112,114,42,"#507BBB"),node("checklists","Checklists",111,266,114,42,"#348A78"),
            node("templates","Templates",441,112,114,42,"#BE6D44"),node("sketches","Sketches",441,266,114,42,"#AC5894")]
        let colors=["#507BBB","#348A78","#BE6D44","#AC5894"]
        let edges=nodes.dropFirst().enumerated().map{index,node in
            GeometryDiagramEdge(id:"edge-"+String(index),fromId:"root",toId:node.id,style:"curve",arrow:"none",paint:.init(color:colors[index]))
        }
        // The reference is a mind map; preserve real manual node positions,
        // then the actual radial layout control may lay it out on demand.
        let graph=GeometryDiagramGraph(nodes:nodes,edges:edges,kind:"mind-map",rootId:"root")
        let style=AdvancedDiagramStyle(fillColor:"#9360ED",textColor:"#FFFFFF",strokeWidth:2.8,fontSize:23,cornerRadius:26,fontFamily:"sans")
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
    /// Explicit independent native preview-identity test only. These are
    /// two genuinely different editable frames using the validated original
    /// artwork bytes. Keep the drawing's active frame at Bird while a user
    /// seeks Cat on the timeline, so animation export must use the playhead.
    private static func identityTimeline(_ engine:inout DrawingEngine)throws{
        try require(engine.setFrameName("Bird study"))
        try require(engine.insertObjects([try image(.bird)]))
        try require(engine.setFrameDuration(250))
        try require(engine.addFrame("Cat study"))
        try require(engine.insertObjects([try image(.cat,rect:.init(x:0.22,y:0.14,width:0.56,height:0.72))]))
        try require(engine.setFrameDuration(250))
        let frames=engine.document.frames
        guard frames.count==2 else{throw CocoaError(.fileReadCorruptFile)}
        try require(engine.selectFrame(frames[0].id))
        let clips=[AdvancedFrameClip(frameId:frames[0].id,startMs:0,durationMs:250),
            AdvancedFrameClip(frameId:frames[1].id,startMs:250,durationMs:250)]
        let scene=AdvancedAnimationScene(name:"Distinct frame identity",durationMs:500,clips:clips)
        let animation=AdvancedAnimationState(scenes:[scene],activeSceneId:scene.id,fps:12,playheadMs:0,
            onionPrevious:0,onionNext:0,onionOpacity:0.32,loopPlayback:true)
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
        guard !ProcessInfo.processInfo.arguments.contains("--paper-drawing-image-operation-fixture") || id=="11.15" else{
            throw CocoaError(.fileReadCorruptFile)
        }
        let identityVariant=ProcessInfo.processInfo.arguments.contains("--paper-drawing-animation-identity-fixture")
        guard !identityVariant || id=="11.18" else{throw CocoaError(.fileReadCorruptFile)}
        guard !warpIdentityVariant || id=="11.10" else{throw CocoaError(.fileReadCorruptFile)}
        var document=base
        // The DEBUG fixture receives the actual Paper new drawing default
        // generated by the active native appearance, never recolours user art.
        let dark=base.background.uppercased()=="#191827"
        if !["11.01","11.02","11.03","11.04","11.07","11.17","11.20"].contains(id){
            document.width=1004;document.height=564
        }
        if ["11.08","11.09","11.11","11.16"].contains(id){document.background=dark ? "#1C1B30":"#FFFFFF"}
        if id=="11.12"{
            document.width=2400;document.height=1600;document.background="#FFF7E2";document.resolutionDpi=300;document.transparentPaper=false
            document.paperTexture=true;document.advancedPaperSurface=AdvancedPaperSurface.textured.rawValue
        }
        if id=="11.18" || id=="11.19"{
            document.title=identityVariant ? "Distinct frame identity":"A river in bloom"
            document.width=1920;document.height=1080;document.background="#FFFFFF"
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
            let ink=dark ? "#BA9CFF":"#6923DA"
            try path(&engine,"M335 110 L425 162 L425 267 L335 319 L245 267 L245 162Z",fill:dark ? "#342554":"#EEE6FF",stroke:ink,width:2)
            try path(&engine,"M245 162L335 215L425 162 M335 215V319",fill:nil,stroke:ink,width:2)
            try path(&engine,"M335 110V215 M245 267L425 162 M245 162L425 267",fill:nil,stroke:ink,width:0.65)
            try require(engine.setAdvancedGuideState(.init(mode:"square",spacingX:42,spacingY:42,color:dark ? "#36344C":"#DFD9DF",opacity:1,gridSnap:true)))
        case "11.09":try flower(&engine,dark:dark)
        case "11.10":
            if warpIdentityVariant{
                // Independent two editable source objects, real original media
                // and nonoverlapping hit regions. Ordinary reference untouched.
                try require(engine.insertObjects([
                    try image(.bird,rect:.init(x:0.04,y:0.20,width:0.42,height:0.60)),
                    try image(.cat,rect:.init(x:0.54,y:0.20,width:0.42,height:0.60))
                ]))
            }else{try require(engine.insertObjects([try image(.cat,rect:.init(x:0.247,y:0.18,width:0.506,height:0.646))]))}
        case "11.11":
            let ink=dark ? "#BA9CFF":"#6923DA"
            try path(&engine,"M341 99L221 147.83116883116884 L221 255.46753246753246 L341 323Z",fill:dark ? "#342554":"#EEE6FF",stroke:ink,width:2)
            try path(&engine,"M341 99L469 154.96279069767442 L469 245.6046511627907 L341 323Z",fill:dark ? "#563894":"#D8C8FF",stroke:ink,width:2)
            try path(&engine,"M221 255.46753246753246 L359.7459554000875 229.59554000874505 L469 245.6046511627907",fill:nil,stroke:ink,width:1)
            let guides=AdvancedGuideState(mode:"perspective",spacingX:50,spacingY:50,color:dark ? "#646492":"#B6B6E4",opacity:0.4,guideSnap:true,perspectiveKind:"two",
                vanishingPoints:[.init(x:27.0/502,y:119.0/282),.init(x:473.0/502,y:119.0/282)],horizon:true)
            try require(engine.setAdvancedGuideState(guides))
        case "11.13":
            try require(engine.insertObjects([try image(.text)]))
            // Actual centered editable native lettering. The measured
            // baseline offset uses the bundled Caveat Bold glyph bounds;
            // scale/rotation are real editable object affine, not raster art.
            let anchor=GeometryPoint(x:(325+16.8*0.06196-83)*2,y:(176+16.8*0.998079-74)*2)
            let rotation=atan2(-0.06196,0.998079)*180/Double.pi
            try require(engine.insertAdvancedText("A river in bloom",at:anchor,
                style:.init(family:"caveat",fontSize:51,weight:700,alignment:"center",tracking:-1.785,fillColor:"#FFFDF4")))
            try require(engine.transformAdvancedSelection(scaleX:2,scaleY:2,rotation:rotation,pivot:anchor))
        case "11.15":
            // Additional native operation proof only, never canonical.
            // Both image sources are existing authorized actual DEBUG art
            // with distinct verified decoded bytes and dimensions.
            if ProcessInfo.processInfo.arguments.contains("--paper-drawing-image-operation-fixture"){
                let bird=try image(.bird),cat=try image(.cat,rect:.init(x:0.64,y:0.58,width:0.26,height:0.31))
                try require(engine.insertObjects([bird,cat]))
            }else{
                try require(engine.insertObjects([try image(.bird)]))
            }
            try require(engine.setAdvancedImageEffects(.init(adjustments:.init(exposure:0.3,contrast:0.14,saturation:0.24,temperature:0.06))))
        case "11.16":try graph(&engine,dark:dark)
        case "11.17":
            var input=AdvancedInputSettings(pressureCurve:[0,0.68,0.87,1],tiltEnabled:true)
            input.pressureEnabled=true;input.palmRejection=true;input.pencilDoubleTap="eraser";input.drawingHand="right"
            try require(engine.setAdvancedInputSettings(input))
        case "11.18":
            if identityVariant{try identityTimeline(&engine)}
            else{try timeline(&engine,asset:.animation)}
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
