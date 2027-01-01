import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum GuideWorkspaceTab:String,CaseIterable,Identifiable{
    case grid,perspective,ruler,measure
    var id:String{rawValue}
    var title:String{switch self{case .grid:return "Grid & Guides";case .perspective:return "Perspective";case .ruler:return "Ruler";case .measure:return "Measure"}}
}
private struct GuideSetupFile:FileDocument {
    static var readableContentTypes:[UTType]{[.json]}
    var data:Data
    init(data:Data){self.data=data}
    init(configuration:ReadConfiguration)throws{guard let d=configuration.file.regularFileContents,d.count<=256*1024 else{throw CocoaError(.fileReadCorruptFile)};data=d}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:data)}
}

/// Reference 09. All guide spacing and projection values are document pixels;
/// vanishing point persistence uses normalized coordinates. No guide is artwork.
@MainActor
struct AdvancedGuidesWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.grapseePaperEnabled) private var paperEnabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var paperGuideDraft:AdvancedGuideState?
    @State private var paperGuideExpected:AdvancedGuideState?
    @State private var paperGuideDocumentID:String?
    @State private var paperGuideMore=false
    @State private var paperGuideRulers=false
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    @State private var tab:GuideWorkspaceTab = .grid
    @State private var guideMenu=false
    @State private var rulers=true
    @State private var measureAX=0.0
    @State private var measureAY=0.0
    @State private var measureBX=100.0
    @State private var measureBY=100.0
    @State private var guideFile:GuideSetupFile?
    @State private var importing=false
    @State private var exporting=false
    @State private var busy=false
    @State private var message=""
    @State private var selectedVanishingIndex=0
    @State private var presetFamily="Perspective Templates"
    private var state:AdvancedGuideState{engine.document.advancedGuideState ?? AdvancedGuideState(mode:"none")}
    private var document:DrawingDocument{engine.document}
    private var frame:DrawingFrame{document.activeFrame}
    private var layer:DrawingLayer{document.activeLayer}
    private var paper:GeometryRect{GeometryRect(x:0,y:0,width:Double(document.width),height:Double(document.height))}
    private let gridTypes=["square","rectangular","isometric","custom"]
    private let perspectiveKinds=["one","two","three","curved"]
    var body:some View{
        ZStack{
            if paperEnabled{paperGuidesWorkspace}
            else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(86))}
                    canvasPanel.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(337));layerPanel.frame(width:metrics.x(270))}
                }.frame(maxHeight:.infinity)
                if layout.bottom{footer}
            }.padding(.horizontal,metrics.edge)
            }
            if busy{Color.black.opacity(0.24).ignoresSafeArea();ProgressView("Reading guide setup…").padding(13).modifier(AdvancedPlate(radius:15))}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(9).modifier(AdvancedPlate(radius:12)).padding(8).accessibilityIdentifier("advanced-guides-feedback")}.allowsHitTesting(false)}
        }
        .onAppear{if paperEnabled{resetPaperGuideDraft()}}
        .onChange(of:engine.document.id){_ in if paperEnabled{resetPaperGuideDraft()}}
        .onChange(of:engine.document.advancedGuideState){value in
            guard paperEnabled,value != paperGuideExpected else{return}
            if paperGuideDraft != paperGuideExpected{toast("Guide setup changed. Review the current guide before applying another draft.")}
            resetPaperGuideDraft()
        }
        .onDisappear{engine.clearAdvancedMeasurement()}
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]){result in readSetup(result)}
        .fileExporter(isPresented:$exporting,document:guideFile,contentType:.json,defaultFilename:"Grapsee-Guide-Setup"){result in
            if case .success = result{toast("Guide setup exported")};guideFile=nil
        }
    }

    private var actualPaperGuideDraft:AdvancedGuideState{
        paperGuideDraft ?? state
    }
    private func resetPaperGuideDraft(){
        paperGuideExpected=document.advancedGuideState;paperGuideDocumentID=document.id
        var draft=state
        if draft.mode=="none"{
            draft.mode="perspective";draft.perspectiveKind="two";draft.vanishingPoints=defaultVanishing("two")
            draft.opacity=0.4;draft.guideSnap=true;draft.horizon=true
            draft.color=p.dark ? "#BA9CFF":"#6923DA"
        }
        paperGuideDraft=draft
    }
    private func editPaperGuide(_ edit:(inout AdvancedGuideState)->Void){
        var candidate=actualPaperGuideDraft;edit(&candidate)
        guard candidate.isValid() else{toast("Invalid guide geometry");return}
        paperGuideDraft=candidate
    }
    private func applyPaperGuides(){
        guard paperGuideDocumentID==document.id,paperGuideExpected==document.advancedGuideState else{
            resetPaperGuideDraft();toast("The current drawing's guides changed. Review the new settings.");return
        }
        let candidate=actualPaperGuideDraft
        if candidate==document.advancedGuideState{toast("These guides are already active.");return}
        if engine.setAdvancedGuideState(candidate){paperGuideExpected=candidate;paperGuideDraft=candidate;toast("Guides applied to this drawing.")}
        else{toast(engine.lastError ?? "Guide setup could not be applied")}
    }
    private var paperGuidesWorkspace:some View{
        PaperAdvancedColumns(engine:$engine,page:.guides,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,center:{
            if paperGuideRulers{
                AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,rulers:rulers).padding(.horizontal,14).padding(.vertical,10)
            }else{
                PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:false,overlayContent:{projection in
                    AnyView(PaperGuideDraftOverlay(state:actualPaperGuideDraft,projection:projection,onMove:{index,point in
                        editPaperGuide{value in if value.vanishingPoints.indices.contains(index){value.vanishingPoints[index]=point}}
                    }))
                })
            }
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:6){
                    PaperAdvancedSegments(items:[false,true],selection:paperGuideRulers,title:{$0 ? "Rulers":"Perspective"},
                        id:{$0 ? "advanced-guides-tab-ruler":"advanced-guides-tab-perspective"},choose:{paperGuideRulers=$0})
                    if paperGuideRulers{rulerControls;measureControls}
                    else{paperPerspectiveInputs}
                    DisclosureGroup(isExpanded:$paperGuideMore){
                        gridControls
                        perspectiveControls
                        assistControls
                        layerPanel.frame(minHeight:220)
                        footer
                    }label:{PaperCopy(value:"More guide controls",size:12,bold:true,color:p.secondary).frame(minHeight:44)}
                        .accessibilityIdentifier("paper-guides-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-guides-inspector")
        })
    }
    private var paperPerspectiveInputs:some View{
        // In the actual ordinary short landscape inspector, four 9pt
        // noninteractive gaps leave Set guides 5.7pt below the viewport.
        // Save 12pt here without shrinking any real 44pt action; retain
        // the normal roomy/large-type and scrollable disclosure layouts.
        let spacing:CGFloat=metrics.height<410 && dynamicTypeSize <= .large ? 6:9
        return VStack(alignment:.leading,spacing:spacing){
            PaperAdvancedMenu(title:"Guide",items:perspectiveKinds,selection:actualPaperGuideDraft.perspectiveKind,label:{kind in kind=="one" ? "One-point":kind=="two" ? "Two-point":kind=="three" ? "Three-point":"Curved"},
                id:"paper-guides-perspective-kind",choose:{kind in
                    editPaperGuide{$0.mode="perspective";$0.perspectiveKind=kind;$0.vanishingPoints=defaultVanishing(kind)}
                })
            PaperAdvancedSlider(title:"Grid opacity",value:Binding(get:{actualPaperGuideDraft.opacity},set:{value in editPaperGuide{$0.opacity=value}}),
                range:0...1,id:"advanced-guides-opacity")
            PaperAdvancedToggle(title:"Snap to guides",value:Binding(get:{actualPaperGuideDraft.guideSnap},set:{value in editPaperGuide{$0.guideSnap=value}}),
                id:"advanced-guides-snap-guide")
            PaperAdvancedToggle(title:"Show horizon",value:Binding(get:{actualPaperGuideDraft.horizon},set:{value in editPaperGuide{$0.horizon=value}}),
                id:"advanced-guides-horizon")
            PaperAdvancedPrimary(title:"Set guides",id:"paper-guides-apply"){applyPaperGuides()}
        }
    }
    private var rail:[CanvasRailAction]{[
        CanvasRailAction(id:"select",title:"Select",icon:"square.dashed",action:{onPageChange(.selection)}),
        CanvasRailAction(id:"brush",title:"Brush",icon:"paintbrush",selected:true,action:{onPageChange(.brushLibrary)}),
        CanvasRailAction(id:"eraser",title:"Eraser",icon:"eraser",action:{_ = engine.selectTool("erase.hard")}),
        CanvasRailAction(id:"blend",title:"Blend",icon:"drop",action:{_ = engine.selectTool("blend.smudge")}),
        CanvasRailAction(id:"fill",title:"Fill",icon:"paintbucket",action:{_ = engine.selectTool("fill.solid")}),
        CanvasRailAction(id:"text",title:"Text",icon:"textformat",action:{onPageChange(.typography)}),
        CanvasRailAction(id:"shapes",title:"Shapes",icon:"square.on.circle",action:{onPageChange(.shapes)}),
        CanvasRailAction(id:"paths",title:"Paths",icon:"point.topleft.down.curvedto.point.bottomright.up",action:{onPageChange(.vectorPaths)}),
        CanvasRailAction(id:"materials",title:"Materials",icon:"leaf",action:{onPageChange(.materials)}),
        CanvasRailAction(id:"import",title:"Import",icon:"photo",action:{onPageChange(.importExport)})
    ]}
    private var canvasPanel:some View{
        ZStack(alignment:.topLeading){
            AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,rulers:rulers)
            VStack(alignment:.leading,spacing:5){
                AdvancedIconButton(symbol:"ruler",label:"Open guide controls",id:"advanced-guides-canvas-menu",metrics:metrics,selected:guideMenu){guideMenu.toggle()}
                if guideMenu{
                    VStack(alignment:.leading,spacing:3){
                        canvasTool("Ruler","ruler",selected:tab == .ruler){tab = .ruler;rulers.toggle()}
                        canvasTool("Grid","square.grid.3x3",selected:state.mode=="square"){setGrid("square")}
                        canvasTool("Perspective","cube",selected:state.mode=="perspective"){setPerspective(state.perspectiveKind)}
                        canvasTool("Guides","line.3.horizontal.decrease",selected:tab == .grid){tab = .grid}
                        canvasTool("Isometric","cube",selected:state.mode=="isometric"){setGrid("isometric")}
                        canvasTool("Symmetry","arrow.left.and.right",selected:state.symmetry != "none"){tab = .grid;update{$0.symmetry=$0.symmetry=="none" ? "vertical":"none"}}
                        canvasTool("Measurement","ruler",selected:tab == .measure){tab = .measure;_ = engine.beginAdvancedMeasurement()}
                    }.padding(6).modifier(AdvancedPlate(radius:14))
                }
            }.padding(.leading,metrics.x(65)).padding(.top,metrics.x(55))
        }
    }
    private func canvasTool(_ title:String,_ symbol:String,selected:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){HStack{Image(systemName:symbol).foregroundStyle(AdvancedTheme.glyph);Text(title).font(.system(size:metrics.font(16,floor:11),design:.serif));Spacer(minLength:0)}.padding(5).frame(minHeight:metrics.hit(38)).background{if selected{Color.clear.modifier(AdvancedPlate(selected:true,radius:7))}}.contentShape(Rectangle())}
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-guides-inspector",padding:10){
            VStack(spacing:4){
                HStack(spacing:2){ForEach(GuideWorkspaceTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-guides-tab-"+item.rawValue){tab=item;if item == .measure{_ = engine.beginAdvancedMeasurement()}else{engine.clearAdvancedMeasurement()}}}}
                AdvancedRule()
                ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:metrics.gap){
                    switch tab{
                    case .grid:gridControls;perspectiveControls;assistControls
                    case .perspective:perspectiveControls;assistControls
                    case .ruler:rulerControls
                    case .measure:measureControls
                    }
                }.padding(.vertical,3)}
            }
        }
    }
    private var gridControls:some View{
        VStack(alignment:.leading,spacing:6){
            AdvancedTitle(title:"Grid Settings",metrics:metrics){AdvancedIconButton(symbol:"eye.slash",label:"Hide guides",id:"advanced-guides-hide",metrics:metrics){update{$0.mode="none"}}}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:4),spacing:3){
                ForEach(gridTypes,id:\.self){kind in
                    Button{setGrid(kind)}label:{
                        VStack(spacing:2){GuideMiniature(state:gridPreview(kind)).frame(height:metrics.hit(38));Text(kind.capitalized).font(.system(size:metrics.font(14,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.52)}.frame(maxWidth:.infinity).padding(4).modifier(AdvancedPlate(selected:state.mode==kind,radius:9,subtle:true))
                    }.accessibilityIdentifier("advanced-guides-grid-"+kind)
                }
            }
            AdvancedValueSlider(title:"Spacing X",value:Binding(get:{state.spacingX},set:{value in update{$0.spacingX=value;if $0.mode=="square"{$0.spacingY=value}}}),bounds:8...512,step:1,metrics:metrics,id:"advanced-guides-spacing-x",suffix:"px")
            if state.mode=="rectangular" || state.mode=="custom"{AdvancedValueSlider(title:"Spacing Y",value:Binding(get:{state.spacingY},set:{value in update{$0.spacingY=value}}),bounds:8...512,step:1,metrics:metrics,id:"advanced-guides-spacing-y",suffix:"px")}
            AdvancedValueSlider(title:"Divisions",value:Binding(get:{Double(state.divisions)},set:{value in update{$0.divisions=Int(value)}}),bounds:1...32,step:1,metrics:metrics,id:"advanced-guides-divisions",suffix:"")
            ColorPicker("Colour",selection:Binding(get:{AdvancedTheme.colour(state.color)},set:{value in if let v=hex(value){update{$0.color=v}}}),supportsOpacity:false).accessibilityIdentifier("advanced-guides-colour")
            AdvancedValueSlider(title:"Opacity",value:Binding(get:{state.opacity},set:{value in update{$0.opacity=value}}),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-guides-opacity",displayScale:100)
        }
    }
    private var perspectiveControls:some View{
        VStack(alignment:.leading,spacing:6){
            AdvancedRule()
            AdvancedTitle(title:"Perspective Guide",metrics:metrics){EmptyView()}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:4),spacing:3){ForEach(perspectiveKinds,id:\.self){kind in
                Button{setPerspective(kind)}label:{
                    VStack(spacing:2){GuideMiniature(state:perspectivePreview(kind)).frame(height:metrics.hit(43));Text(perspectiveTitle(kind)).font(.system(size:metrics.font(15,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.6)}.padding(3).modifier(AdvancedPlate(selected:state.mode=="perspective" && state.perspectiveKind==kind,radius:9,subtle:true))
                }.accessibilityIdentifier("advanced-guides-perspective-"+kind)
            }}
            if state.vanishingPoints.count>1{AdvancedMenu(title:"Vanishing Point",values:Array(state.vanishingPoints.indices),selected:min(selectedVanishingIndex,state.vanishingPoints.count-1),label:{"\($0+1)"},onPick:{selectedVanishingIndex=$0},metrics:metrics,id:"advanced-guides-vanishing-index")}
            HStack(spacing:3){
                number("X",value:vanishingBinding(axis:"x"),suffix:"px",id:"advanced-guides-vanishing-x")
                number("Y",value:vanishingBinding(axis:"y"),suffix:"px",id:"advanced-guides-vanishing-y")
                AdvancedIconButton(symbol:"scope",label:"Centre vanishing point",id:"advanced-guides-vanishing-center",metrics:metrics){update{$0.vanishingPoints[min(selectedVanishingIndex,$0.vanishingPoints.count-1)]=GeometryPoint(x:0.5,y:0.5)}}
            }
            AdvancedToggle(title:"Horizon Line",value:Binding(get:{state.horizon},set:{value in update{$0.horizon=value}}),metrics:metrics,id:"advanced-guides-horizon")
            AdvancedValueSlider(title:"Angle",value:Binding(get:{state.horizonAngle},set:{value in update{$0.horizonAngle=value}}),bounds:-45...45,step:1,metrics:metrics,id:"advanced-guides-angle",suffix:"°")
            AdvancedValueSlider(title:"Depth divisions",value:Binding(get:{Double(state.perspectiveDivisions)},set:{value in update{$0.perspectiveDivisions=Int(value)}}),bounds:2...32,step:1,metrics:metrics,id:"advanced-guides-perspective-divisions",suffix:"")
        }
    }
    private var assistControls:some View{
        VStack(alignment:.leading,spacing:5){
            AdvancedRule()
            AdvancedTitle(title:"Guides & Assist",metrics:metrics){EmptyView()}
            AdvancedToggle(title:"Smart Guides",value:Binding(get:{state.smartSnap},set:{value in update{$0.smartSnap=value}}),metrics:metrics,id:"advanced-guides-smart")
            AdvancedToggle(title:"Snap to Grid",value:Binding(get:{state.gridSnap},set:{value in update{$0.gridSnap=value}}),metrics:metrics,id:"advanced-guides-snap-grid")
            AdvancedToggle(title:"Snap to Guides",value:Binding(get:{state.guideSnap},set:{value in update{$0.guideSnap=value}}),metrics:metrics,id:"advanced-guides-snap-guide")
            AdvancedMenu(title:"Symmetry",values:["none","horizontal","vertical","both"],selected:state.symmetry,label:{$0.capitalized},onPick:{value in update{$0.symmetry=value}},metrics:metrics,id:"advanced-guides-symmetry")
            AdvancedToggle(title:"Snap to objects",value:Binding(get:{state.snapObjects==true},set:{value in update{$0.snapObjects=value}}),metrics:metrics,id:"advanced-guides-snap-objects")
            AdvancedToggle(title:"Dynamic Perspective",value:Binding(get:{state.dynamicPerspective==true},set:{value in update{$0.dynamicPerspective=value}}),metrics:metrics,id:"advanced-guides-dynamic-perspective")
            Text("Dynamic perspective uses the selected vanishing guide to constrain actual strokes. Edit the coordinates to recompute the guide.").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
        }
    }
    private var rulerControls:some View{
        VStack(alignment:.leading,spacing:8){
            AdvancedTitle(title:"Ruler",metrics:metrics){EmptyView()}
            AdvancedToggle(title:"Visible rulers",value:$rulers,metrics:metrics,id:"advanced-guides-rulers-visible")
            AdvancedChip(title:"Fit Document (exact rulers)",symbol:"arrow.down.right.and.arrow.up.left",metrics:metrics,id:"advanced-guides-rulers-fit"){zoom=1;rulers=true}
            Text("Ruler values are real document pixel coordinates at Fit. Zoom and pan do not invent ruler values.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            measureControls
        }
    }
    private var measureControls:some View{
        VStack(alignment:.leading,spacing:6){
            AdvancedTitle(title:"Measure",metrics:metrics){EmptyView()}
            AdvancedChip(title:"Measure on Canvas",symbol:"ruler",metrics:metrics,selected:engine.advancedMeasurementActive,id:"advanced-guides-measure-canvas"){_ = engine.beginAdvancedMeasurement()}
            AdvancedChip(title:"Clear Measurement",symbol:"xmark",metrics:metrics,id:"advanced-guides-measure-clear"){engine.clearAdvancedMeasurement()}
            if let result=engine.advancedMeasurement{VStack(alignment:.leading,spacing:4){Text("Canvas length \(format(result.length)) \(state.measurementUnit)").font(.headline);Text("ΔX \(format(result.dx)) · ΔY \(format(result.dy)) · Angle \(format(result.angle))°").font(.caption)}.padding(6).modifier(AdvancedPlate(radius:8)).accessibilityIdentifier("advanced-guides-canvas-measure-result")}
            Text("Drag on the canvas or enter exact document endpoints in pixels; distance and angles use the actual geometry kernel.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            HStack(spacing:3){number("A X",value:$measureAX,suffix:"px",id:"advanced-guides-measure-ax");number("A Y",value:$measureAY,suffix:"px",id:"advanced-guides-measure-ay")}
            HStack(spacing:3){number("B X",value:$measureBX,suffix:"px",id:"advanced-guides-measure-bx");number("B Y",value:$measureBY,suffix:"px",id:"advanced-guides-measure-by")}
            AdvancedMenu(title:"Units",values:["px","mm","cm","m","in","pt"],selected:state.measurementUnit,label:{$0},onPick:{value in update{$0.measurementUnit=value}},metrics:metrics,id:"advanced-guides-measure-unit")
            number("Scale",value:Binding(get:{state.measurementScale},set:{value in update{$0.measurementScale=value}}),suffix:"×",id:"advanced-guides-measure-scale")
            if let result=try? DrawingTechnicalGuides.measure(a:GeometryPoint(x:measureAX,y:measureAY),b:GeometryPoint(x:measureBX,y:measureBY),dpi:Double(document.resolutionDpi ?? 300),unit:state.measurementUnit,scale:state.measurementScale){
                VStack(alignment:.leading,spacing:4){
                    Text("Length \(format(result.length)) \(state.measurementUnit)").font(.headline)
                    Text("ΔX \(format(result.dx)) · ΔY \(format(result.dy)) \(state.measurementUnit)")
                    Text("Angle \(format(result.angle))°")
                }.padding(7).modifier(AdvancedPlate(radius:9,subtle:true)).accessibilityIdentifier("advanced-guides-measure-result")
            }else{Text("Enter valid finite measurements and scale").font(.caption).foregroundStyle(AdvancedTheme.secondary)}
        }
    }
    private var layerPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-guides-layer-panel",padding:9){
            VStack(spacing:4){
                AdvancedTitle(title:"Layers",metrics:metrics){Text("\(frame.layers.count)").font(.caption);AdvancedIconButton(symbol:"plus",label:"Add layer",id:"advanced-guides-add-layer",metrics:metrics){if !engine.addLayer(){toast(engine.lastError ?? "Layer unavailable")}}}
                AdvancedRule()
                ScrollView(.vertical,showsIndicators:true){
                    VStack(alignment:.leading,spacing:5){
                        ForEach(Array(frame.layers.reversed())){item in layerRow(item)}
                        AdvancedRule()
                        AdvancedTitle(title:"Layer Properties",metrics:metrics){EmptyView()}
                        AdvancedValueSlider(title:"Opacity",value:Binding(get:{layer.opacity},set:{value in if !engine.setLayer(layer.id,opacity:value){toast("Opacity unavailable")}}),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-guides-layer-opacity",displayScale:100)
                        AdvancedMenu(title:"Blend",values:["normal","multiply","screen","overlay","darken","lighten"],selected:layer.blendMode,label:{$0.capitalized},onPick:{value in if !engine.setLayer(layer.id,blendMode:value){toast("Blend unavailable")}},metrics:metrics,id:"advanced-guides-layer-blend")
                        AdvancedRule()
                        AdvancedTitle(title:"Presets",metrics:metrics){EmptyView()}
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:3),spacing:5){
                            ForEach(["Architecture","Interior","Landscape","Cityscape","Isometric","Custom"],id:\.self){name in
                                Button{applyPreset(name)}label:{VStack(spacing:3){GuideMiniature(state:preset(name)).frame(height:max(42,metrics.x(64))).modifier(AdvancedPlate(radius:8));Text(name).font(.system(size:metrics.font(14,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.55)}}.accessibilityIdentifier("advanced-guides-preset-"+name.lowercased())
                            }
                        }
                    }
                }
            }
        }
    }
    private func layerRow(_ item:DrawingLayer)->some View{
        HStack(spacing:4){
            Button{if !engine.setLayer(item.id,visible:!item.visible){toast("Layer visibility unavailable")}}label:{Image(systemName:item.visible ? "eye":"eye.slash").foregroundStyle(AdvancedTheme.glyph).frame(width:24,height:32)}.accessibilityIdentifier("advanced-guides-layer-visible-"+item.id)
            Button{if !engine.selectLayer(item.id){toast("Layer unavailable")}}label:{
                HStack(spacing:3){AdvancedLayerThumbnail(document:document,layer:item).frame(width:max(31,metrics.x(57)),height:max(30,metrics.x(43)));Text(item.name).font(.caption).lineLimit(1);Spacer(minLength:1);if item.locked{Image(systemName:"lock.fill")}}
            }.accessibilityIdentifier("advanced-guides-layer-"+item.id)
        }.padding(4).modifier(AdvancedPlate(selected:document.activeLayerId==item.id,radius:8,subtle:true))
    }
    private var footer:some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:4){
                ForEach(["Perspective Templates","Grid Presets","Guide Presets"],id:\.self){name in
                    CanvasFooterAction(title:name,icon:name=="Perspective Templates" ? "cube":name=="Grid Presets" ? "square.grid.3x3":"scope",id:"advanced-guides-footer-"+name.lowercased().replacingOccurrences(of:" ",with:"-"),metrics:metrics,selected:presetFamily==name){presetFamily=name;tab=name=="Perspective Templates" ? .perspective:.grid}
                }
                Rectangle().fill(AdvancedTheme.border).frame(width:0.6,height:metrics.x(57))
                ForEach(presetFamily=="Perspective Templates" ? ["one","two","three","curved"]:["square","rectangular","isometric","custom"],id:\.self){kind in
                    Button{if perspectiveKinds.contains(kind){setPerspective(kind)}else{setGrid(kind)}}label:{GuideMiniature(state:perspectiveKinds.contains(kind) ? perspectivePreview(kind):gridPreview(kind)).frame(width:max(38,metrics.x(64)),height:max(38,metrics.x(58))).modifier(AdvancedPlate(radius:8))}.accessibilityLabel(kind).accessibilityIdentifier("advanced-guides-footer-preset-"+kind)
                }
                AdvancedIconButton(symbol:"plus",label:"Configure custom guide",id:"advanced-guides-footer-custom",metrics:metrics){setGrid("custom")}
                Rectangle().fill(AdvancedTheme.border).frame(width:0.6,height:metrics.x(57))
                CanvasFooterAction(title:"Clear Guides",icon:"eraser",id:"advanced-guides-clear",metrics:metrics){if !engine.clearAdvancedGuideState(){toast(engine.lastError ?? "Guide could not be cleared")}}
                CanvasFooterAction(title:"Import Guide",icon:"square.and.arrow.up",id:"advanced-guides-import",metrics:metrics){importing=true}
                CanvasFooterAction(title:"Export Setup",icon:"square.and.arrow.down",id:"advanced-guides-export",metrics:metrics){exportSetup()}
            }.padding(5)
        }.frame(height:max(54,metrics.x(93))).modifier(AdvancedPlate(radius:metrics.x(25),subtle:true)).accessibilityIdentifier("advanced-guides-footer")
    }
    private func number(_ title:String,value:Binding<Double>,suffix:String,id:String)->some View{
        HStack(spacing:3){Text(title).font(.caption2);TextField(title,value:value,format:.number.precision(.fractionLength(0...2)).grouping(.never)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier(id);Text(suffix).font(.caption2)}.padding(5).modifier(AdvancedPlate(radius:8,subtle:true))
    }
    private func update(_ mutate:(inout AdvancedGuideState)->Void){var next=state;mutate(&next);if !engine.setAdvancedGuideState(next){toast(engine.lastError ?? "Guide setup is invalid or too dense")}}
    private func setGrid(_ kind:String){update{$0.mode=kind;if kind=="square"{$0.spacingY=$0.spacingX}};tab = .grid}
    private func setPerspective(_ kind:String){update{$0.mode="perspective";$0.perspectiveKind=kind;$0.vanishingPoints=defaultVanishing(kind)};selectedVanishingIndex=0;tab = .perspective}
    private func defaultVanishing(_ kind:String)->[GeometryPoint]{switch kind{case "two":return [.init(x:0.20,y:0.5),.init(x:0.80,y:0.5)];case "three":return [.init(x:0.15,y:0.55),.init(x:0.85,y:0.55),.init(x:0.5,y:-0.4)];default:return [.init(x:0.5,y:0.5)]}}
    private func vanishingBinding(axis:String)->Binding<Double>{Binding(get:{
        guard !state.vanishingPoints.isEmpty else{return 0}
        let point=state.vanishingPoints[min(selectedVanishingIndex,state.vanishingPoints.count-1)]
        return axis=="x" ? point.x*Double(document.width):point.y*Double(document.height)
    },set:{value in
        guard value.isFinite else{return};update{next in
            guard !next.vanishingPoints.isEmpty else{return};let index=min(selectedVanishingIndex,next.vanishingPoints.count-1)
            if axis=="x"{next.vanishingPoints[index].x=value/Double(document.width)}else{next.vanishingPoints[index].y=value/Double(document.height)}
        }
    })}
    private func gridPreview(_ kind:String)->AdvancedGuideState{var copy=state;copy.mode=kind;copy.spacingX=64;copy.spacingY=kind=="rectangular" ? 40:64;copy.divisions=1;return copy}
    private func perspectivePreview(_ kind:String)->AdvancedGuideState{var copy=state;copy.mode="perspective";copy.perspectiveKind=kind;copy.vanishingPoints=defaultVanishing(kind);copy.perspectiveDivisions=5;return copy}
    private func preset(_ name:String)->AdvancedGuideState{
        switch name{case "Architecture":return perspectivePreview("two");case "Interior":return perspectivePreview("one");case "Landscape":var value=perspectivePreview("one");value.vanishingPoints=[.init(x:0.5,y:0.66)];return value;case "Cityscape":return perspectivePreview("three");case "Isometric":return gridPreview("isometric");default:return gridPreview("custom")}
    }
    private func applyPreset(_ name:String){if engine.setAdvancedGuideState(preset(name)){tab=state.mode=="perspective" ? .perspective:.grid;selectedVanishingIndex=0}else{toast(engine.lastError ?? "Guide preset unavailable")}}
    private func exportSetup(){let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys,.prettyPrinted];do{guideFile=GuideSetupFile(data:try encoder.encode(state));exporting=true}catch{toast("Guide setup could not be encoded")}}
    private func readSetup(_ result:Result<URL,Error>){
        guard case .success(let url)=result else{return};let snapshot=engine.document;busy=true
        Task{@MainActor in
            defer{busy=false}
            do{let next=try await Task.detached(priority:.userInitiated){
                let permitted=url.startAccessingSecurityScopedResource();defer{if permitted{url.stopAccessingSecurityScopedResource()}}
                let values=try url.resourceValues(forKeys:[.fileSizeKey]);guard let size=values.fileSize,(1...256*1024).contains(size)else{throw CocoaError(.fileReadCorruptFile)}
                let bytes=try Data(contentsOf:url,options:.mappedIfSafe);guard bytes.count<=256*1024 else{throw CocoaError(.fileReadCorruptFile)}
                return try JSONDecoder().decode(AdvancedGuideState.self,from:bytes)
            }.value
            guard engine.document==snapshot else{toast("Drawing changed while importing. Try again.");return}
            if engine.setAdvancedGuideState(next){selectedVanishingIndex=0;toast("Guide setup imported")}else{toast(engine.lastError ?? "Invalid guide setup")}
            }catch{toast("The selected file is not a valid Grapsee guide setup")}
        }
    }
    private func hex(_ color:Color)->String?{var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0;guard UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a),r.isFinite,g.isFinite,b.isFinite else{return nil};return String(format:"#%02X%02X%02X",Int((min(1,max(0,r))*255).rounded()),Int((min(1,max(0,g))*255).rounded()),Int((min(1,max(0,b))*255).rounded()))}
    private func perspectiveTitle(_ kind:String)->String{switch kind{case "one":return "1-Point";case "two":return "2-Point";case "three":return "3-Point";default:return "Curved"}}
    private func format(_ value:Double)->String{String(format:"%.2f",value)}
    private func toast(_ text:String){message=text;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==text{message=""}}}
}

/// Native guide icon preview derived from the same actual construction geometry.

private struct PaperGuideDraftOverlay:View{
    let state:AdvancedGuideState
    let projection:DrawingRulerProjection?
    let onMove:(Int,GeometryPoint)->Void
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var moving:Int?
    var body:some View{
        Canvas{context,_ in
            guard let projection else{return}
            let box=GeometryRect(x:0,y:0,width:Double(projection.pageWidth),height:Double(projection.pageHeight))
            if state.mode=="perspective",
               let grid=try? DrawingTechnicalGuides.grid(rect:box,type:"square",spacingX:max(8,state.spacingX),spacingY:max(8,state.spacingX),divisions:1){
                for item in grid{context.stroke(projection.paperPath(item),with:.color(p.divider.opacity(0.65)),lineWidth:0.5)}
            }
            if let paths=try? state.paths(width:projection.pageWidth,height:projection.pageHeight){
                for item in paths{context.stroke(projection.paperPath(item),with:.color(AdvancedTheme.colour(state.color).opacity(state.opacity)),lineWidth:0.7)}
            }
            if state.mode=="perspective"{
                for point in state.vanishingPoints{
                    let world=GeometryPoint(x:point.x*box.width,y:point.y*box.height)
                    let screen=projection.paperScreen(world)
                    let ring=CGRect(x:screen.x-6,y:screen.y-6,width:12,height:12)
                    var cross=Path();cross.move(to:CGPoint(x:screen.x-11,y:screen.y));cross.addLine(to:CGPoint(x:screen.x+11,y:screen.y))
                    cross.move(to:CGPoint(x:screen.x,y:screen.y-11));cross.addLine(to:CGPoint(x:screen.x,y:screen.y+11))
                    context.stroke(cross,with:.color(p.action),lineWidth:1);context.stroke(Path(ellipseIn:ring),with:.color(p.action),lineWidth:1.6)
                }
            }
        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{drag in
            guard let projection,state.mode=="perspective" else{return}
            if moving==nil{
                let candidates=state.vanishingPoints.enumerated().map{offset,point in
                    (offset,projection.paperScreen(.init(x:point.x*Double(projection.pageWidth),y:point.y*Double(projection.pageHeight))))
                }
                if let hit=candidates.min(by:{hypot($0.1.x-drag.startLocation.x,$0.1.y-drag.startLocation.y)<hypot($1.1.x-drag.startLocation.x,$1.1.y-drag.startLocation.y)}),
                   hypot(hit.1.x-drag.startLocation.x,hit.1.y-drag.startLocation.y)<=22{moving=hit.0}
            }
            guard let moving else{return}
            let world=projection.paperDocument(drag.location)
            onMove(moving,GeometryPoint(x:max(-2,min(3,world.x/Double(projection.pageWidth))),y:max(-2,min(3,world.y/Double(projection.pageHeight)))))
        }.onEnded{_ in moving=nil})
            .accessibilityLabel("Live perspective guide draft. Drag an actual vanishing point.").accessibilityIdentifier("paper-guide-draft")
    }
}
private struct GuideMiniature:View{
    let state:AdvancedGuideState
    var body:some View{
        Canvas{context,size in
            let rect=GeometryRect(x:0,y:0,width:200,height:120)
            let lines:[GeometryPath]
            if state.mode=="perspective"{
                lines=(try? DrawingTechnicalGuides.perspective(rect:rect,kind:state.perspectiveKind,vanishingPoints:state.vanishingPoints.map{GeometryPoint(x:$0.x*200,y:$0.y*120)},divisions:5,horizon:state.horizon,angle:state.horizonAngle)) ?? []
            }else{
                lines=(try? DrawingTechnicalGuides.grid(rect:rect,type:state.mode=="none" ? "square":state.mode,spacingX:40,spacingY:state.mode=="rectangular" ? 26:40)) ?? []
            }
            var path=Path()
            for line in lines{
                guard let first=line.nodes.first else{continue}
                path.move(to:CGPoint(x:first.point.x/200*size.width,y:first.point.y/120*size.height))
                for item in line.nodes.dropFirst(){path.addLine(to:CGPoint(x:item.point.x/200*size.width,y:item.point.y/120*size.height))}
            }
            context.stroke(path,with:.color(AdvancedTheme.glyph.opacity(0.85)),lineWidth:0.8)
        }.background(AdvancedTheme.paper).clipShape(RoundedRectangle(cornerRadius:5)).accessibilityHidden(true)
    }
}
