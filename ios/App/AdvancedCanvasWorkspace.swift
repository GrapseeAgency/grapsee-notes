import Foundation
import SwiftUI
import UIKit

// Shared native drawing viewport and chrome for references 04–14. Only
// completed reference-specific pages are registered as landscape routes.
@MainActor
struct AdvancedCanvasWorkspace: View {
    @Binding var engine: DrawingEngine
    let page: AdvancedDrawingPage
    let metrics: AdvancedMetrics
    let onPageChange: (AdvancedDrawingPage)->Void
    let onClose: ()->Void
    let onSave: ()->Void
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    @Environment(\.paperPreviewExitGate) private var previewExitGate
    private var paperLayers:Bool{paper && page == .layers}
    private var paperChrome:Bool{paper && [.layers,.selection,.shapes,.vectorPaths,.transform,.guides,.canvasPaper,.typography,.materials,.effects,.diagrams].contains(page)}
    private var paperPalette:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var zoom=1.0
    @State private var pan=false
    @State private var focused=false
    @State private var options=false
    @State private var fitGeneration=0
    @State private var applyRequest=0

    var body:some View {
        ZStack{
            VStack(spacing:paperChrome ? 0:metrics.gap){
                if paperChrome{
                    paperLayerHeader
                    Rectangle().fill(paperPalette.divider).frame(height:0.7)
                }else{
                CanvasWorkspaceHeader(engine:$engine,zoom:$zoom,pan:$pan,focused:$focused,page:page,metrics:metrics,
                                      onPageChange:onPageChange,onClose:onClose,onSave:{if page == .transform && !focused{applyRequest+=1}else{onSave()}},onMore:showMoreTools,onFit:{fitGeneration &+= 1})
                }
                if focused {
                    AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics)
                        .padding(.horizontal,metrics.edge).frame(maxWidth:.infinity,maxHeight:.infinity)
                }else{
                    workspaceBody
                }
            }.padding(.bottom,paperChrome ? 0:metrics.edge)
            if options {
                ZStack{
                    Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{options=false}
                    VStack(alignment:.leading,spacing:8){
                        HStack{
                            Text("Drawing workspace").font(.system(size:21,weight:.semibold,design:.serif))
                            Spacer()
                            AdvancedIconButton(symbol:"xmark",label:"Close tools",id:"advanced-canvas-more-close",metrics:metrics){options=false}
                        }
                        AdvancedRule()
                        ScrollView{
                            VStack(spacing:6){
                                if let set=engine.document.advancedToolPresetState.flatMap({state in state.toolSets.first{$0.id==state.activeToolSetId}}){
                                    Text(set.name).font(.headline)
                                    ForEach(set.toolIds,id:\.self){id in if let tool=DrawingCatalog.find(id){AdvancedChip(title:tool.name,metrics:metrics,selected:engine.toolId==id,id:"advanced-pinned-tool-"+id){if ["stroke","erase","blend","pick","gradient","shape","path","select","transform","stamp","fill"].contains(tool.kind){_ = engine.selectTool(id);options=false}else if let route=AdvancedDrawingPage.forCategory(tool.categoryId){options=false;onPageChange(route)}}}}
                                    AdvancedChip(title:"Clear active tool set",symbol:"xmark",metrics:metrics,id:"advanced-pinned-tool-clear"){_ = engine.clearAdvancedToolSet()}
                                    AdvancedRule()
                                }
                                ForEach(AdvancedDrawingWorkspace.availablePages,id:\.rawValue){route in
                                    AdvancedChip(title:route.title,metrics:metrics,selected:route==page,id:"advanced-canvas-route-"+route.rawValue){options=false;onPageChange(route)}
                                }
                                AdvancedChip(title:"Save drawing",symbol:"checkmark",metrics:metrics,id:"advanced-canvas-more-save"){options=false;onSave()}
                            }
                        }
                    }.padding(16).frame(width:min(530,metrics.width*0.66),height:min(440,metrics.height*0.8))
                        .modifier(AdvancedPlate(radius:21)).accessibilityIdentifier("advanced-canvas-more-panel")
                }
            }
        }.environment(\.advancedViewportFitGeneration,fitGeneration)
    }

    private func protectingStaticPreview(_ action:@escaping()->Void){
        if let previewExitGate{previewExitGate.request(action)}else{action()}
    }
    private func showMoreTools(){protectingStaticPreview{options=true}}

    @ViewBuilder private var workspaceBody:some View{
        switch page {
        case .layers:
            AdvancedLayersWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        case .selection:
            AdvancedSelectionWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        case .shapes,.vectorPaths:
            AdvancedVectorWorkspace(engine:$engine,zoom:$zoom,pan:pan,page:page,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        case .transform:
            AdvancedTransformWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools,applyRequest:applyRequest)
        case .guides:
            AdvancedGuidesWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        case .typography:
            AdvancedTypographyWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        case .materials:
            AdvancedMaterialsWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        case .effects:
            AdvancedImageEffectsWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        case .diagrams:
            AdvancedDiagramsWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        case .canvasPaper:
            AdvancedPaperWorkspace(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onMore:showMoreTools)
        default:
            // Unregistered routes cannot enter here; close safely if a caller
            // supplies a later page before its real native component exists.
            Button(action:onClose){Label("Back to Drawing Studio",systemImage:"arrow.left").padding(14).modifier(AdvancedPlate(radius:12))}
        }
    }
}

private struct AdvancedViewportFitKey:EnvironmentKey{static let defaultValue=0}
extension EnvironmentValues {
    var advancedViewportFitGeneration:Int{get{self[AdvancedViewportFitKey.self]}set{self[AdvancedViewportFitKey.self]=newValue}}
}

@MainActor
struct CanvasWorkspaceHeader:View {
    @Binding var engine:DrawingEngine
    @Binding var zoom:Double
    @Binding var pan:Bool
    @Binding var focused:Bool
    let page:AdvancedDrawingPage
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onSave:()->Void
    let onMore:()->Void
    let onFit:()->Void
    private var title:String {
        switch page{
        case .layers:return "11.06 Layers & Compositing"
        case .selection:return "11.07 Select & Mask"
        case .shapes:return "11.08 Shapes & Geometry"
        case .vectorPaths:return "11.09 Vector Paths"
        case .transform:return "11.10 Transform"
        case .guides:return "11.11 Rulers, Grids & Perspective"
        case .canvasPaper:return "11.12 — Canvas & Paper Settings"
        case .typography:return "11.13 — Text & Calligraphy Studio"
        case .materials:return "11.14 Materials, Textures & Stamps"
        case .effects:return "11.15 Image Editing & Effects"
        case .diagrams:return "11.16 Diagrams & Mind Maps"
        default:return page.title
        }
    }
    private var icon:String {
        switch page{
        case .layers:return "square.3.layers.3d"
        case .selection:return "square.dashed"
        case .shapes:return "square.on.circle"
        case .vectorPaths:return "point.topleft.down.curvedto.point.bottomright.up"
        case .transform:return "arrow.up.and.down.and.arrow.left.and.right"
        case .guides:return "square.grid.3x3"
        case .canvasPaper:return "doc"
        case .typography:return "textformat"
        default:return "paintbrush"
        }
    }
    var body:some View {
        AdvancedHeader(title:title,symbol:icon,metrics:metrics,onClose:onClose){
            ScrollView(.horizontal,showsIndicators:false){headerControls}
                .frame(maxWidth:metrics.width*0.54)
                .accessibilityIdentifier("advanced-canvas-header-controls")
        }
    }
    private var headerControls:some View{
        HStack(spacing:max(2,metrics.x(7))){
                AdvancedIconButton(symbol:"arrow.uturn.backward",label:"Undo drawing",id:"advanced-canvas-undo",metrics:metrics,disabled:!engine.canUndo){engine.undo()}
                AdvancedIconButton(symbol:"arrow.uturn.forward",label:"Redo drawing",id:"advanced-canvas-redo",metrics:metrics,disabled:!engine.canRedo){engine.redo()}
                zoomMenu
                AdvancedIconButton(symbol:focused ? "arrow.down.right.and.arrow.up.left":"viewfinder",label:focused ? "Return to tools":"Focus canvas",id:"advanced-canvas-focus",metrics:metrics,selected:focused){focused.toggle()}
                AdvancedIconButton(symbol:"hand.raised",label:"Pan canvas",id:"advanced-canvas-pan",metrics:metrics,selected:pan){pan.toggle()}
                AdvancedIconButton(symbol:"square.3.layers.3d",label:"Layers",id:"advanced-canvas-layers",metrics:metrics,selected:page == .layers){onPageChange(.layers)}
                AdvancedIconButton(symbol:"square.grid.2x2",label:"Guides and grids",id:"advanced-canvas-guides",metrics:metrics,selected:page == .guides){onPageChange(.guides)}
                AdvancedIconButton(symbol:"ellipsis",label:"Workspace tools",id:"advanced-canvas-more",metrics:metrics,action:onMore)
                AdvancedChip(title:page == .selection ? "Done":page == .transform && !focused ? "Apply":"Save",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-canvas-save"){
                    if page == .selection{onClose()}else{onSave()}
                }.frame(width:max(66,metrics.x(112)))
        }
    }
    private var zoomMenu:some View{
        Menu {
            ForEach([0.25,0.5,0.75,1.0,1.28,1.5,2,3,4],id:\.self){factor in
                Button("\(Int(factor*100))%"){zoom=factor}
            }
            Button("Fit canvas"){zoom=1;pan=false;onFit()}
        }label:{
            HStack(spacing:3){
                Image(systemName:"magnifyingglass").foregroundStyle(AdvancedTheme.glyph)
                Text("\(Int((zoom*100).rounded()))%").font(.system(size:metrics.font(17,floor:11),design:.serif))
                Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold))
            }.padding(.horizontal,5).frame(minWidth:max(60,metrics.x(112)),minHeight:metrics.hit(42))
                .modifier(AdvancedPlate(radius:18,subtle:true))
        }.accessibilityIdentifier("advanced-canvas-zoom").accessibilityLabel("Zoom \(Int((zoom*100).rounded())) percent")
    }
}

@MainActor
struct AdvancedCanvasPaper:View{
    @Binding var engine:DrawingEngine
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    @State private var rulerProjection:DrawingRulerProjection?
    var rulers=false
    var diagramEditing=false
    var diagramControls:NativeDiagramControls?=nil
    var vectorControls:NativeVectorControls?=nil
    @Environment(\.advancedLayoutVisibility) private var layout
    var body:some View {
        GeometryReader{geometry in
            let rulerWidth:CGFloat=rulers && layout.guides ? max(23,metrics.x(49)):0
            let rulerHeight:CGFloat=rulers && layout.guides ? max(19,metrics.x(42)):0
            ZStack(alignment:.topLeading){
                if rulers && layout.guides {
                    NativeDocumentRulers(document:engine.document,projection:rulerProjection,rulerWidth:rulerWidth,rulerHeight:rulerHeight)
                        .accessibilityHidden(true)
                }
                DrawingCanvas(engine:$engine,zoom:$zoom,pan:pan,showAdvancedGuides:layout.guides,diagramEditing:diagramEditing,diagramControls:diagramControls,vectorControls:vectorControls,onViewport:(rulers && layout.guides) ? {rulerProjection=$0}:nil)
                    .background(AdvancedTheme.colour(engine.document.background))
                    .clipShape(RoundedRectangle(cornerRadius:max(10,metrics.x(20))))
                    .overlay(RoundedRectangle(cornerRadius:max(10,metrics.x(20))).strokeBorder(AdvancedTheme.ink.opacity(0.7),lineWidth:0.7))
                    .padding(.leading,rulerWidth).padding(.top,rulerHeight)
            }.frame(width:geometry.size.width,height:geometry.size.height)
        }.modifier(AdvancedPlate(radius:metrics.x(20),subtle:true))
            .accessibilityIdentifier("advanced-native-drawing-canvas")
    }
}

/// Both axes read the native canvas's current world-to-screen transform.
private struct NativeDocumentRulers:View {
    let document:DrawingDocument
    let projection:DrawingRulerProjection?
    let rulerWidth:CGFloat,rulerHeight:CGFloat
    var body:some View {
        Canvas {context,size in
            guard let projection else{return}
            let state=document.advancedGuideState ?? AdvancedGuideState(),unit=state.measurementUnit
            var ticks=Path()
            for horizontal in [true,false] {
                let span=horizontal ? size.width-rulerWidth:size.height-rulerHeight
                guard let edge=projection.edge(horizontal:horizontal,span:Double(span),dpi:Double(document.resolutionDpi ?? 300),unit:unit,scale:state.measurementScale) else{continue}
                for tick in edge.ticks {
                    let position=CGFloat(tick.position),len:CGFloat=tick.major ? 9:4
                    let a=horizontal ? CGPoint(x:rulerWidth+position,y:rulerHeight-1):CGPoint(x:rulerWidth-1,y:rulerHeight+position)
                    let b=horizontal ? CGPoint(x:a.x,y:a.y-len):CGPoint(x:a.x-len,y:a.y)
                    ticks.move(to:a);ticks.addLine(to:b)
                    if tick.major {
                        let text=String(format:"%.5g",locale:Locale(identifier:"en_US_POSIX"),tick.value)
                        let at=horizontal ? CGPoint(x:a.x,y:rulerHeight/3):CGPoint(x:rulerWidth*0.33,y:a.y)
                        context.draw(Text(text).font(.system(size:8)).foregroundColor(AdvancedTheme.ink),at:at)
                    }
                }
                if horizontal {context.draw(Text("\(edge.axis)·\(unit)").font(.system(size:7,weight:.semibold)).foregroundColor(AdvancedTheme.glyph),at:CGPoint(x:rulerWidth/2,y:rulerHeight/2))}
            }
            context.stroke(ticks,with:.color(AdvancedTheme.glyph.opacity(0.76)),lineWidth:0.55)
        }
    }
}


struct CanvasRailAction:Identifiable {
    let id:String
    let title:String
    let icon:String
    var selected:Bool=false
    let action:()->Void
}
struct CanvasWorkspaceRail:View{
    let metrics:AdvancedMetrics
    let items:[CanvasRailAction]
    let onMore:()->Void
    var body:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-workspace-tool-rail",padding:5){
            ScrollView(.vertical,showsIndicators:false){
                VStack(spacing:2){
                    ForEach(items){item in
                        Button(action:item.action){
                            VStack(spacing:3){
                                CanvasRailGlyph(id:item.id,fallback:item.icon).frame(width:metrics.font(28,floor:17),height:metrics.font(28,floor:17))
                                Text(item.title).font(.system(size:metrics.font(16,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.54)
                            }.frame(maxWidth:.infinity,minHeight:metrics.hit(64))
                                .background{
                                    if item.selected{Color.clear.modifier(AdvancedPlate(selected:true,radius:12,glow:true))}
                                }.contentShape(Rectangle())
                        }.accessibilityIdentifier("advanced-tool-"+item.id).accessibilityLabel(item.title)
                            .accessibilityAddTraits(item.selected ? .isSelected:[])
                    }
                    AdvancedIconButton(symbol:"ellipsis",label:"More workspace tools",id:"advanced-tool-more",metrics:metrics,action:onMore)
                }
            }
        }
    }
}

// Same isolated original control glyphs as approved portrait, not a screen crop.
private struct CanvasRailGlyph:View{
    let id:String
    let fallback:String
    private var index:Int?{["pencil":22,"brush":23,"ink":24,"eraser":25,"blend":26,"shapes":27,"select":28,"layers":29,"colour":30,"guides":31,"text":32,"transform":33,"import":34,"fill":35][id]}
    var body:some View{
        if let index{
            Canvas{context,size in
                let side=min(size.width,size.height)
                let x=(size.width-side)/2,y=(size.height-side)/2
                var clipped=context
                clipped.clip(to:Path(CGRect(x:x,y:y,width:side,height:side)))
                clipped.draw(clipped.resolve(Image("drawing_reference_controls")),in:CGRect(x:x-CGFloat(index%7)*side,y:y-CGFloat(index/7)*side,width:7*side,height:6*side))
            }.accessibilityHidden(true)
        }else{
            Image(systemName:fallback).resizable().scaledToFit().foregroundStyle(AdvancedTheme.glyph).accessibilityHidden(true)
        }
    }
}

@MainActor
struct CanvasFooterStrip<Actions:View>:View{
    @Binding var engine:DrawingEngine
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let showFrames:Bool
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.paperPreviewExitGate) private var previewExitGate
    private let actions:Actions
    init(engine:Binding<DrawingEngine>,metrics:AdvancedMetrics,onPageChange:@escaping(AdvancedDrawingPage)->Void,showFrames:Bool=true,@ViewBuilder actions:()->Actions){
        _engine=engine;self.metrics=metrics;self.onPageChange=onPageChange;self.showFrames=showFrames;self.actions=actions()
    }
    @ViewBuilder var body:some View{
        if layout.bottom{
        HStack(spacing:5){
            if showFrames{
                Button{onPageChange(.animation)}label:{
                    FrameThumbnail(document:engine.document,frameId:engine.document.activeFrameId)
                        .frame(width:max(44,metrics.x(76)),height:max(37,metrics.x(62)))
                        .modifier(AdvancedPlate(selected:true,radius:9))
                }.accessibilityIdentifier("advanced-active-frame")
                AdvancedIconButton(symbol:"plus",label:"Add frame",id:"advanced-add-frame",metrics:metrics,disabled:engine.document.frames.count>=60){
                    let addFrame={if !engine.addFrame(){engine.reportError("The frame limit has been reached.")}}
                    if let previewExitGate{previewExitGate.request(addFrame)}else{addFrame()}
                }
                Rectangle().fill(AdvancedTheme.border).frame(width:0.6,height:metrics.x(48))
            }
            ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:3){actions}
            }
        }.padding(5).frame(height:max(53,metrics.x(87))).modifier(AdvancedPlate(radius:metrics.x(20),subtle:true))
            .accessibilityIdentifier("advanced-canvas-footer")
        }
    }
}

struct CanvasFooterAction:View{
    let title:String
    let icon:String
    let id:String
    let metrics:AdvancedMetrics
    var selected=false
    var disabled=false
    let action:()->Void
    var body:some View{
        Button(action:action){
            VStack(spacing:4){
                Image(systemName:icon).font(.system(size:metrics.font(27,floor:17))).foregroundStyle(AdvancedTheme.glyph)
                Text(title).font(.system(size:metrics.font(16,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.62)
            }.padding(.horizontal,6).frame(minWidth:max(58,metrics.x(92)),minHeight:metrics.hit(62))
                .background{if selected{Color.clear.modifier(AdvancedPlate(selected:true,radius:12))}}
                .contentShape(Rectangle())
        }.disabled(disabled).opacity(disabled ? 0.48:1)
            .accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
}

private struct FrameThumbnail:View{
    let document:DrawingDocument
    let frameId:String
    @State private var image:UIImage?
    var body:some View{
        ZStack{
            AdvancedTheme.paper
            if let image{Image(uiImage:image).resizable().scaledToFit().accessibilityHidden(true)}
        }.clipShape(RoundedRectangle(cornerRadius:5))
            .task(id:document){
                let snapshot=document,frame=frameId
                let data=try? await Task.detached(priority:.utility){
                    try DrawingStudioRenderer.framePreviewData(document:snapshot,frameId:frame,maximumSide:96)
                }.value
                guard !Task.isCancelled else{return}
                image=data.flatMap{UIImage(data:$0)}
            }
    }
}

/// Small actual isolated layer thumbnails; native renderer can bound output
/// cost independently of the document resolution. No reference art seeds.
struct AdvancedLayerThumbnail:View{
    let document:DrawingDocument
    let layer:DrawingLayer
    @State private var image:UIImage?
    var body:some View{
        ZStack{
            CheckerTile()
            if let image{Image(uiImage:image).resizable().scaledToFit()}
        }.clipShape(RoundedRectangle(cornerRadius:5)).accessibilityHidden(true)
            .task(id:layer){
                let snapshot=document,id=layer.id
                let data=try? await Task.detached(priority:.utility){
                    try DrawingStudioRenderer.layerThumbnailData(document:snapshot,layerId:id,maximumSide:96)
                }.value
                guard !Task.isCancelled else{return}
                image=data.flatMap{UIImage(data:$0)}
            }
    }
}
private struct CheckerTile:View{
    var body:some View{
        Canvas{context,size in
            let cell:CGFloat=5
            for x in stride(from:CGFloat.zero,to:size.width,by:cell){
                for y in stride(from:CGFloat.zero,to:size.height,by:cell){
                    let first=(Int(x/cell)+Int(y/cell))%2==0
                    context.fill(Path(CGRect(x:x,y:y,width:cell,height:cell)),with:.color(first ? .gray.opacity(0.55):.white.opacity(0.24)))
                }
            }
        }
    }
}

// Only 11.06 uses this header. The zoom, pan, focus, undo/redo, save and
// route transitions remain owned by the existing workspace model.
extension AdvancedCanvasWorkspace{
    private var paperTitle:String{
        switch page{
        case .layers:return "Layers & compositing"
        case .selection:return "Selection & masking"
        case .shapes:return "Shapes & geometry"
        case .vectorPaths:return "Vector path editor"
        case .transform:return "Transform & align"
        case .guides:return "Rulers, grids & perspective"
        case .canvasPaper:return "Canvas & paper"
        case .typography:return "Text & calligraphy"
        case .materials:return "Materials & stamps"
        case .effects:return "Image editing & effects"
        case .diagrams:return "Diagrams & mind maps"
        default:return page.title
        }
    }
    private func paperHeaderButton(_ name:String,_ label:String,_ id:String,disabled:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:name,size:20,color:disabled ? paperPalette.muted:paperPalette.text)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(disabled).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private var paperLayerHeader:some View{
        let p=paperPalette
        return HStack(spacing:0){
            paperHeaderButton("ChevronLeft","Back to Drawing Studio","advanced-canvas-back",action:onClose)
            Image("paper_home_feather_"+(scheme == .dark ? "d":"l")).resizable().scaledToFit()
                .frame(width:25,height:26).accessibilityHidden(true).padding(.horizontal,6)
            Text(paperTitle).font(GrapseePaperTypography.font(17.5,bold:true))
                .tracking(GrapseePaperTypography.tracking(17.5,bold:true)).foregroundStyle(p.text)
                .lineLimit(2).layoutPriority(1)
            Spacer(minLength:4)
            ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:0){
            paperHeaderButton("Undo2","Undo drawing","advanced-canvas-undo",disabled:!engine.canUndo){protectingStaticPreview{_ = engine.undo()}}
            paperHeaderButton("Redo2","Redo drawing","advanced-canvas-redo",disabled:!engine.canRedo){protectingStaticPreview{_ = engine.redo()}}
            Rectangle().fill(p.divider).frame(width:0.8,height:24).padding(.horizontal,6)
            Menu{
                ForEach([0.25,0.5,0.75,1.0,1.28,1.5,2,3,4],id:\.self){value in
                    Button("\(Int(value*100))%"){zoom=value}
                }
                Button("Fit canvas"){zoom=1;pan=false;fitGeneration &+= 1}
                Button(pan ? "Draw on canvas":"Pan canvas"){pan.toggle()}
            }label:{
                HStack(spacing:5){
                    GrapseePaperIcon(name:"ZoomIn",size:16,color:p.secondary)
                    Text("\(Int((zoom*100).rounded()))%").font(GrapseePaperTypography.font(12,bold:true)).foregroundStyle(p.text)
                    GrapseePaperIcon(name:"ChevronDown",size:11,color:p.secondary)
                }.padding(.horizontal,8).frame(height:32).background(p.fill,in:RoundedRectangle(cornerRadius:12))
                .frame(minHeight:44)
            }.accessibilityLabel("Zoom \(Int((zoom*100).rounded())) percent").accessibilityIdentifier("advanced-canvas-zoom")
            if focused{
                Button{focused=false}label:{
                    Image(systemName:"arrow.down.right.and.arrow.up.left").font(.system(size:20))
                        .foregroundStyle(p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Return to tools").accessibilityIdentifier("advanced-canvas-focus")
            }else{
                paperHeaderButton("Maximize","Focus canvas","advanced-canvas-focus"){protectingStaticPreview{focused=true}}
            }
            paperHeaderButton("Layers","Layers","advanced-canvas-layers"){focused=false;if page != .layers{onPageChange(.layers)}}
            paperHeaderButton("Share","Import and export","advanced-canvas-export"){onPageChange(.importExport)}
            Button(action:showMoreTools){
                GrapseePaperIcon(name:"Ellipsis",size:20,color:p.text)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Workspace tools").accessibilityIdentifier("advanced-canvas-more")
            }
            }.frame(minWidth:44,maxWidth:400)
                .accessibilityIdentifier("advanced-canvas-header-controls")
            Button(action:onSave){
                Text("Save").font(GrapseePaperTypography.font(14,bold:true)).foregroundStyle(p.onPrimary)
                    .frame(width:72,height:36).background(p.primaryFill,in:RoundedRectangle(cornerRadius:12))
                    .frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("advanced-canvas-save")
        }.padding(.horizontal,12).frame(minHeight:54).background(p.background).buttonStyle(.plain)
    }
}
