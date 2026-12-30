import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum DiagramWorkspaceTab:String,CaseIterable,Identifiable{
    case style,layout,data,export
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
}
enum DiagramCanvasElement:Equatable {case node(String),connector(String)}
struct NativeDiagramControls {
    let selection:DiagramCanvasElement?
    let select:(DiagramCanvasElement?)->Void
}

/// Both the rendered stroke and pointer hit map use the same physical graph
/// geometry. File export never sees the editor-only outlines.
struct NativeDiagramPickSource:Equatable,Sendable {
    let drawingID:String,frameID:String,layerID:String
    let width:Int,height:Int
    let graph:GeometryDiagramGraph
    let style:AdvancedDiagramStyle
    init?(_ document:DrawingDocument) {
        let layer=document.activeLayer
        guard layer.opacity>0,AdvancedLayerTree.visible(layer,frame:document.activeFrame),
              AdvancedLayerTree.ancestors(layer.folderId,folders:document.activeFrame.layerFolders ?? []).allSatisfy({$0.opacity>0}),
              let graph=layer.advancedDiagramGraph else{return nil}
        drawingID=document.id;frameID=document.activeFrameId;layerID=layer.id
        self.graph=graph;width=document.width;height=document.height;style=layer.advancedDiagramStyle ?? .init()
    }
    func prepare(_ cache:DiagramRouteCache)->DiagramHitMap? {
        guard let physical=try? AdvancedDiagramState.physical(graph:graph,width:width,height:height)else{return nil}
        return cache.prepareHitMap(graph:physical,width:width,height:height,base:style)
    }
}
private enum DiagramPaintTarget:String,CaseIterable {
    case diagram,node,connector
    var symbol:String { switch self { case .diagram:return "square.3.layers.3d"; case .node:return "square"; case .connector:return "link" } }
}

// Store only fields changed by the artist. Styles inherited from the graph
// remain live when its defaults change, including fields not shown in this panel.
struct DiagramInspectorPaintPatch {
    let original:AdvancedDiagramStyle
    let edited:AdvancedDiagramStyle
    let defaults:AdvancedDiagramStyle
    private func field<T:Equatable>(_ path:KeyPath<AdvancedDiagramStyle,T>,_ stored:T?)->T? {
        let value=edited[keyPath:path]
        guard original[keyPath:path] != value else{return stored}
        return value==defaults[keyPath:path] ? nil:value
    }
    func node(_ current:AdvancedDiagramNodePaint?)->AdvancedDiagramNodePaint? {
        var p=current ?? .init()
        p.fillColor=field(\.fillColor,p.fillColor);p.strokeColor=field(\.strokeColor,p.strokeColor)
        p.textColor=field(\.textColor,p.textColor);p.strokeWidth=field(\.strokeWidth,p.strokeWidth)
        p.fontSize=field(\.fontSize,p.fontSize);p.opacity=field(\.opacity,p.opacity)
        p.cornerRadius=field(\.cornerRadius,p.cornerRadius);p.fontFamily=field(\.fontFamily,p.fontFamily)
        p.bold=field(\.bold,p.bold);p.italic=field(\.italic,p.italic);p.underline=field(\.underline,p.underline)
        p.shadow=field(\.shadow,p.shadow);p.textAlign=field(\.textAlign,p.textAlign)
        return p.isEmpty ? nil:p
    }
    func edge(_ current:AdvancedDiagramEdgePaint?)->AdvancedDiagramEdgePaint? {
        var p=current ?? .init()
        p.color=field(\.strokeColor,p.color);p.width=field(\.connectorWidth,p.width);p.opacity=field(\.opacity,p.opacity)
        return p.isEmpty ? nil:p
    }
}
private struct DiagramFile:FileDocument{
    static var readableContentTypes:[UTType]{[.json]}
    let data:Data
    init(data:Data){self.data=data}
    init(configuration:ReadConfiguration)throws{guard let bytes=configuration.file.regularFileContents,(1...512*1024).contains(bytes.count)else{throw CocoaError(.fileReadCorruptFile)};data=bytes}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:data)}
}
private struct PortableDiagram:Codable,Sendable{let schema:Int;let graph:GeometryDiagramGraph;let style:AdvancedDiagramStyle;let width:Int;let height:Int}

/// Reference 14. Layer-persisted, topology-aware editable graph with real
/// native connectors and node positions. No supplied example data is seeded.
@MainActor
struct AdvancedDiagramsWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    @State private var paperMore=false
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @Environment(\.advancedLayoutVisibility) private var layout
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    @State private var tab:DiagramWorkspaceTab = .style
    @State private var kind="mind-map"
    @State private var selectedNodeId:String?
    @State private var selectedEdgeId:String?
    @State private var nodeTitle=""
    @State private var shape="rounded-rectangle"
    @State private var newNodeShape="rounded-rectangle"
    @State private var nodeX=0.0
    @State private var nodeY=0.0
    @State private var nodeW=180.0
    @State private var nodeH=64.0
    @State private var connectorStyle="curve"
    @State private var connectorArrow="end"
    @State private var connectTo=""
    @State private var autoLayout=true
    @State private var smartConnect=true
    @State private var equalGaps=true
    @State private var gap=24.0
    @State private var editingGraph=true
    @State private var style=AdvancedDiagramStyle()
    @State private var paintTarget:DiagramPaintTarget = .diagram
    @State private var paintBaseline=AdvancedDiagramStyle()
    private var diagramStyle:AdvancedDiagramStyle { document.activeLayer.advancedDiagramStyle ?? .init() }
    private var savedPaint:AdvancedDiagramStyle {
        switch paintTarget {case .diagram:return diagramStyle
        case .node:return selectedNode?.paint?.resolve(diagramStyle) ?? diagramStyle
        case .connector:return selectedEdge?.paint?.resolve(diagramStyle) ?? diagramStyle}
    }
    private var isOverride:Bool {
        switch paintTarget {case .diagram:return false
        case .node:return selectedNode?.paint != nil;case .connector:return selectedEdge?.paint != nil}
    }
    @State private var message=""
    @State private var creatingNode=false
    private struct PaperBranchContext{
        let document:DrawingDocument
        let parentID:String?
        let smartConnect:Bool
        let kind,shape,connectorStyle,connectorArrow:String
        let gap:Double
        let style:AdvancedDiagramStyle
    }
    private enum PaperBranchFocus:Hashable{case title,width,height}
    @State private var paperBranchContext:PaperBranchContext?
    @State private var paperBranchFailure:String?
    @State private var paperBranchWidthText=""
    @State private var paperBranchHeightText=""
    @State private var paperBranchInvalid=Set<PaperBranchFocus>()
    @FocusState private var paperBranchFocus:PaperBranchFocus?
    @State private var confirmingRemove=false
    @State private var importing=false
    @State private var exporting=false
    @State private var file:DiagramFile?
    private var graph:GeometryDiagramGraph?{engine.advancedDiagramGraph}
    private var document:DrawingDocument{engine.document}
    private var selectedNode:GeometryDiagramNode?{graph?.nodes.first{$0.id==selectedNodeId}}
    private var selectedEdge:GeometryDiagramEdge?{graph?.edges.first{$0.id==selectedEdgeId}}
    private var paperRect:GeometryRect{GeometryRect(x:0,y:0,width:Double(document.width),height:Double(document.height))}
    private let kinds=["mind-map","flowchart","org-chart","concept-map","uml","timeline","process-flow","venn","fishbone","matrix"]
    var body:some View{
        ZStack{
            if paper{paperDiagramPage}else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(86));diagramTools.frame(width:metrics.x(235))}
                    canvasPanel.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(434))}
                }.frame(maxHeight:.infinity)
                footer
            }.padding(.horizontal,metrics.edge)
            }
            if creatingNode{nodeOverlay}
            if confirmingRemove{removeOverlay}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(10).modifier(AdvancedPlate(radius:11)).padding(8).accessibilityIdentifier("advanced-diagram-feedback")}.allowsHitTesting(false)}
        }.onAppear{syncGraph()}.onChange(of:document.activeLayerId){_ in syncGraph()}.onChange(of:graph){_ in reconcileSelection()}.onChange(of:savedPaint){_ in refreshPaint()}
            .onChange(of:nodeTitle){_ in if creatingNode{paperBranchFailure=nil}}
            .onChange(of:nodeW){_ in if creatingNode{paperBranchFailure=nil}}
            .onChange(of:nodeH){_ in if creatingNode{paperBranchFailure=nil}}
            .fileExporter(isPresented:$exporting,document:file,contentType:.json,defaultFilename:"Grapsee-Diagram"){result in if case .success = result{toast("Diagram exported as editable setup")};file=nil}
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json]){importGraph($0)}
    }
    private var paperDiagramPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.diagrams,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,center:{
            ZStack{
                PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:layout.guides,
                    diagramEditing:editingGraph && !pan,diagramControls:editingGraph ? diagramControls:nil)
                if graph==nil{Button("Add first node"){beginNode()}.font(GrapseePaperTypography.font(14,bold:true))
                    .padding(12).background(p.surface,in:RoundedRectangle(cornerRadius:12)).accessibilityIdentifier("paper-diagram-first-node")}
            }
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:1){
                    HStack{
                        Menu{
                            ForEach(kinds,id:\.self){value in Button(kindTitle(value)){selectKind(value)}}
                        }label:{
                            HStack(spacing:3){
                                PaperCopy(value:kindTitle(kind),size:16.5,bold:true,color:p.text)
                                GrapseePaperIcon(name:"ChevronDown",size:13,color:p.secondary)
                            }.frame(minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-diagram-kind").accessibilityLabel("Diagram type").accessibilityValue(kindTitle(kind))
                        Spacer()
                        Button{beginNode()}label:{GrapseePaperIcon(name:"Plus",size:19,color:p.action).frame(width:44,height:44).contentShape(Rectangle())}
                            .disabled(document.activeLayer.locked).accessibilityLabel("Add branch").accessibilityIdentifier("paper-diagram-add")
                    }
                    PaperAdvancedMenu(title:"Layout",items:[true,false],selection:autoLayout,
                        label:{$0 ? (kind=="mind-map" ? "Radial":"Automatic"):"Manual"},id:"paper-diagram-layout",choose:{value in
                            autoLayout=value;if value{layoutGraph()}
                        })
                    PaperAdvancedMenu(title:"Branches",items:["curve","straight","elbow","dashed","arrow"],selection:connectorStyle,
                        label:{$0=="curve" ? "Curved":$0.capitalized},id:"paper-diagram-branches",choose:paperConnectorStyle)
                    PaperAdvancedMenu(title:"Node shape",items:["rounded-rectangle","rectangle","ellipse","circle","ribbon","cloud","diamond"],
                        selection:selectedNode?.shape ?? newNodeShape,label:{$0=="rounded-rectangle" ? "Rounded":$0.capitalized},
                        id:"paper-diagram-shape",choose:{value in newNodeShape=value;if selectedNode != nil{shape=value;applyNodeShape()}})
                    HStack(spacing:0){
                        ForEach(["#6A23DA","#523DA8","#5B9EDB","#D98953"],id:\.self){color in
                            let selected=savedPaint.fillColor.uppercased()==color
                            Button{
                                guard graph != nil else{toast("Add a diagram node before changing its colour.");return}
                                if paintTarget == .connector{choosePaint(.diagram)}
                                style.fillColor=color;commitStyle()
                            }label:{
                                Circle().fill(AdvancedTheme.colour(color)).frame(width:28,height:28)
                                    .overlay{if selected{Circle().strokeBorder(p.text,lineWidth:1.5).padding(-3)}}
                                    .frame(width:44,height:44).contentShape(Rectangle())
                            }.disabled(document.activeLayer.locked).accessibilityLabel("Node colour "+color)
                                .accessibilityAddTraits(selected ? .isSelected:[]).accessibilityIdentifier("paper-diagram-color-"+String(color.dropFirst()))
                        }
                    }
                    PaperAdvancedPrimary(title:graph==nil ? "Add first node":"Add branch",id:"advanced-diagram-add-node",disabled:document.activeLayer.locked){beginNode()}
                    DisclosureGroup(isExpanded:$paperMore){
                        diagramTools.frame(minHeight:280)
                        inspector.frame(minHeight:280)
                        if layout.bottom{footer}
                    }label:{PaperCopy(value:"More diagram tools",size:13,bold:true,color:p.secondary).frame(minHeight:44)}
                    .accessibilityIdentifier("paper-diagram-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-diagram-inspector")
        })
    }
    private func paperConnectorStyle(_ value:String){
        connectorStyle=value
        guard var next=graph else{return}
        if let id=selectedEdgeId,let i=next.edges.firstIndex(where:{$0.id==id}){
            next.edges[i].style=value
        }else{
            for i in next.edges.indices{next.edges[i].style=value}
        }
        if !applyGraph(next,layout:false){connectorStyle=selectedEdge?.style ?? graph?.edges.first?.style ?? "curve"}
    }
    private var rail:[CanvasRailAction]{[
        .init(id:"select",title:"Select",icon:"square.dashed",selected:editingGraph,action:{editingGraph=true}),.init(id:"ink",title:"Pen",icon:"pencil.tip",action:{editingGraph=false;_ = engine.selectTool("ink.fine")}),.init(id:"brush",title:"Brush",icon:"paintbrush",action:{editingGraph=false;onPageChange(.brushLibrary)}),.init(id:"highlighter",title:"Highlighter",icon:"highlighter",action:{editingGraph=false;_ = engine.selectTool("paint.watercolour")}),.init(id:"eraser",title:"Eraser",icon:"eraser",action:{editingGraph=false;_ = engine.selectTool("erase.hard")}),.init(id:"shapes",title:"Shape",icon:"square.on.circle",action:{onPageChange(.shapes)}),.init(id:"diagram",title:"Diagram",icon:"point.3.connected.trianglepath.dotted",selected:true,action:{editingGraph=true;tab = .data}),.init(id:"text",title:"Text",icon:"textformat",action:{onPageChange(.typography)}),.init(id:"connector",title:"Connector",icon:"point.topleft.down.curvedto.point.bottomright.up",action:{tab = .style}),.init(id:"sticker",title:"Sticker",icon:"star",action:{onPageChange(.materials)}),.init(id:"import",title:"Import",icon:"photo",action:{onPageChange(.importExport)})
    ]}
    private var diagramTools:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-diagram-tools",padding:10){VStack(alignment:.leading,spacing:5){AdvancedTitle(title:"Diagram Tools",metrics:metrics){EmptyView()};AdvancedRule();ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:4){
            ForEach(kinds,id:\.self){item in Button{selectKind(item)}label:{HStack(spacing:7){Image(systemName:kindIcon(item)).foregroundStyle(AdvancedTheme.glyph);Text(kindTitle(item)).font(.system(size:metrics.font(18,floor:11),design:.serif)).lineLimit(1);Spacer(minLength:1)}.padding(6).frame(minHeight:metrics.hit(43)).background{if kind==item{Color.clear.modifier(AdvancedPlate(selected:true,radius:9,glow:true))}}.contentShape(Rectangle())}.accessibilityIdentifier("advanced-diagram-kind-"+item)}
            AdvancedRule();AdvancedTitle(title:"Smart Assist",metrics:metrics){EmptyView()};AdvancedToggle(title:"Auto Layout",value:$autoLayout,metrics:metrics,id:"advanced-diagram-auto-layout");AdvancedToggle(title:"Smart Connect",value:$smartConnect,metrics:metrics,id:"advanced-diagram-smart-connect");AdvancedToggle(title:"Equal gaps",value:$equalGaps,metrics:metrics,id:"advanced-diagram-equal-gaps")
            AdvancedChip(title:graph==nil ? "Create Diagram":"Add Node",symbol:"plus",metrics:metrics,selected:true,id:"advanced-diagram-add-node"){beginNode()}
        }}}}
    }
    private var canvasPanel:some View{
        ZStack(alignment:.topLeading){
            AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,diagramEditing:editingGraph && !pan,diagramControls:editingGraph ? diagramControls:nil)
            if graph==nil{VStack{Spacer();Text("Create your first diagram node. Existing artwork remains untouched.").font(.caption).padding(9).modifier(AdvancedPlate(radius:10));Spacer()}.frame(maxWidth:.infinity).allowsHitTesting(false)}
            else if editingGraph && pan{Text("Turn off Pan to move actual diagram nodes.").font(.caption).padding(6).modifier(AdvancedPlate(radius:8)).padding(8).allowsHitTesting(false)}

        }
    }
    private var diagramControls:NativeDiagramControls {
        let element:DiagramCanvasElement?
        switch paintTarget {case .node:element=selectedNodeId.map(DiagramCanvasElement.node)
        case .connector:element=selectedEdgeId.map(DiagramCanvasElement.connector);case .diagram:element=nil}
        return NativeDiagramControls(selection:element){pick in
            switch pick {case .node(let id):selectNode(id)
            case .connector(let id):if let edge=graph?.edges.first(where:{$0.id==id}){selectEdge(edge);tab = .style}
            case nil:selectedNodeId=nil;selectedEdgeId=nil;choosePaint(.diagram)}
        }
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-diagram-inspector",padding:10){VStack(spacing:5){HStack(spacing:2){ForEach(DiagramWorkspaceTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-diagram-tab-"+item.rawValue){tab=item}}};AdvancedRule();ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:metrics.gap){switch tab{case .style:targetPicker;if paintTarget != .connector{nodeStyle;textStyle};connectorControls;layerList;case .layout:layoutControls;case .data:dataControls;case .export:exportControls}}}}}
    }
    private var targetName:String {
        switch paintTarget {case .diagram:return "Diagram defaults"
        case .node:return selectedNode?.title ?? "No node selected"
        case .connector:return selectedEdge.map(edgeName) ?? "No connector selected"}
    }
    private var targetPicker:some View {
        VStack(alignment:.leading,spacing:5) {
            AdvancedTitle(title:"Style target",metrics:metrics){EmptyView()}
            HStack(spacing:3) {
                ForEach(DiagramPaintTarget.allCases,id:\.self){t in
                    AdvancedChip(title:t.rawValue.capitalized,symbol:t.symbol,metrics:metrics,selected:t==paintTarget,id:"advanced-diagram-target-"+t.rawValue){choosePaint(t)}
                        .disabled(t == .node && selectedNode==nil || t == .connector && selectedEdge==nil)
                }
            }
            Text(targetName).font(.caption.bold()).accessibilityIdentifier("advanced-diagram-paint-target")
            let resolved=savedPaint
            Text((paintTarget == .diagram ? "Defaults" : isOverride ? "Custom" : "Inherited") + " · " +
                 (paintTarget == .connector ? "Line " + resolved.strokeColor : "Fill " + resolved.fillColor) +
                 " · " + String(format:"%.0f%%",resolved.opacity*100)).font(.caption2)
                .accessibilityIdentifier("advanced-diagram-paint-current")
            if paintTarget != .diagram {
                AdvancedChip(title:"Restore inherited style",symbol:"arrow.uturn.backward",metrics:metrics,id:"advanced-diagram-paint-inherit"){resetPaint()}.disabled(!isOverride)
            }
        }
    }
    private func swatches(_ key:WritableKeyPath<AdvancedDiagramStyle,String>,prefix:String)->some View {
        let names=["Rust","Moss","Lapis","Plum"], colours=["#C75D38","#557D63","#4E6C9A","#673F80"]
        return HStack(spacing:3){ForEach(names.indices,id:\.self){index in
            let colour=colours[index], chosen=style[keyPath:key].uppercased()==colour
            Button {style[keyPath:key]=colour}label:{
                ZStack{RoundedRectangle(cornerRadius:7).fill(AdvancedTheme.colour(colour))
                    if chosen{Image(systemName:"checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(Color.white,Color.black.opacity(0.72))}}
                    .frame(maxWidth:.infinity).frame(height:metrics.hit(34)).contentShape(Rectangle())
            }.accessibilityLabel(names[index]+" "+prefix).accessibilityAddTraits(chosen ? .isSelected:[])
                .accessibilityIdentifier("advanced-diagram-"+prefix+"-"+names[index].lowercased())
        }}
    }
    private var nodeStyle:some View{
        VStack(alignment:.leading,spacing:6){AdvancedTitle(title:paintTarget == .node ? "Node Style":"Default Node Style",metrics:metrics){EmptyView()};Text(paintTarget == .node ? "Selected node shape":"Shape for new nodes").font(.caption2);LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:4),spacing:4){ForEach(["rounded-rectangle","rectangle","ribbon","cloud","ellipse","diamond"],id:\.self){value in let activeShape=paintTarget == .node ? shape:newNodeShape;Button{if paintTarget == .node{shape=value;applyNodeShape()}else{newNodeShape=value}}label:{DiagramShapePreview(shape:value).frame(height:metrics.hit(38)).modifier(AdvancedPlate(selected:activeShape==value,radius:8,glow:activeShape==value))}.accessibilityLabel(pretty(value)).accessibilityIdentifier("advanced-diagram-shape-"+value)}}
            HStack(spacing:4){ColorPicker("Fill",selection:colourBinding(\.fillColor),supportsOpacity:false).accessibilityIdentifier("advanced-diagram-fill");ColorPicker("Border",selection:colourBinding(\.strokeColor),supportsOpacity:false).accessibilityIdentifier("advanced-diagram-border")}
            swatches(\.fillColor,prefix:"fill")
            AdvancedValueSlider(title:"Border width",value:$style.strokeWidth,bounds:0.5...128,step:0.5,metrics:metrics,id:"advanced-diagram-border-width",suffix:"px")
            AdvancedValueSlider(title:"Corner Radius",value:$style.cornerRadius,bounds:0...64,step:1,metrics:metrics,id:"advanced-diagram-radius",suffix:"px")
            AdvancedToggle(title:"Shadow",value:$style.shadow,metrics:metrics,id:"advanced-diagram-shadow")
            AdvancedValueSlider(title:"Opacity",value:$style.opacity,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-diagram-opacity",displayScale:100)
            AdvancedChip(title:paintTarget == .node ? "Apply Node Style":"Apply Diagram Defaults",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-diagram-style-apply"){commitStyle()}
        }
    }
    private var textStyle:some View{
        VStack(alignment:.leading,spacing:6){AdvancedRule();AdvancedTitle(title:"Text Style",metrics:metrics){EmptyView()};AdvancedMenu(title:"Font",values:["serif","sans","mono","cormorant-garamond","fraunces"],selected:style.fontFamily,label:pretty,onPick:{style.fontFamily=$0},metrics:metrics,id:"advanced-diagram-text-font");AdvancedValueSlider(title:"Size",value:$style.fontSize,bounds:6...256,step:1,metrics:metrics,id:"advanced-diagram-text-size",suffix:"px");HStack(spacing:3){AdvancedChip(title:"B",metrics:metrics,selected:style.bold,id:"advanced-diagram-bold"){style.bold.toggle()};AdvancedChip(title:"I",metrics:metrics,selected:style.italic,id:"advanced-diagram-italic"){style.italic.toggle()};AdvancedChip(title:"U",metrics:metrics,selected:style.underline,id:"advanced-diagram-underline"){style.underline.toggle()};ColorPicker("Text",selection:colourBinding(\.textColor),supportsOpacity:false).labelsHidden().accessibilityIdentifier("advanced-diagram-text-colour")};HStack(spacing:3){ForEach(["left","center","right"],id:\.self){item in AdvancedChip(title:pretty(item),metrics:metrics,selected:style.textAlign==item,id:"advanced-diagram-text-align-"+item){style.textAlign=item}}};AdvancedChip(title:"Apply Text Style",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-diagram-text-apply"){commitStyle()}}
    }
    private var connectorControls:some View{
        VStack(alignment:.leading,spacing:6) {
            AdvancedRule();AdvancedTitle(title:"Connector",metrics:metrics){EmptyView()}
            if paintTarget != .node {
                ColorPicker(paintTarget == .connector ? "Line colour":"Default border & line",selection:colourBinding(\.strokeColor),supportsOpacity:false).accessibilityIdentifier("advanced-diagram-line-colour")
                swatches(\.strokeColor,prefix:"line")
                AdvancedValueSlider(title:"Line width",value:$style.connectorWidth,bounds:0.5...128,step:0.5,metrics:metrics,id:"advanced-diagram-connector-width",suffix:"px")
                if paintTarget == .connector {
                    AdvancedValueSlider(title:"Line opacity",value:$style.opacity,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-diagram-connector-opacity",displayScale:100)
                }
                AdvancedChip(title:paintTarget == .connector ? "Apply Connector Paint":"Apply Diagram Defaults",symbol:"checkmark",metrics:metrics,id:"advanced-diagram-connector-style-apply"){commitStyle()}
            }
            HStack(spacing:3){ForEach(["curve","elbow","dashed","straight"],id:\.self){item in AdvancedChip(title:pretty(item),symbol:item=="curve" ? "waveform.path":item=="elbow" ? "arrow.turn.up.right":"arrow.right",metrics:metrics,selected:connectorStyle==item,id:"advanced-diagram-connector-"+item){connectorStyle=item}}}
            AdvancedMenu(title:"Arrow",values:["none","start","end","both"],selected:connectorArrow,label:pretty,onPick:{connectorArrow=$0},metrics:metrics,id:"advanced-diagram-arrow")
            if paintTarget == .connector,selectedEdge != nil {
                AdvancedChip(title:"Apply Path & Arrow",symbol:"checkmark",metrics:metrics,id:"advanced-diagram-connector-apply"){editConnector()}
            }
            if let graph,let selectedNode {
                let options=graph.nodes.filter{$0.id != selectedNode.id}
                if !options.isEmpty {
                    AdvancedMenu(title:"Connect to",values:options.map(\.id),selected:options.contains(where:{$0.id==connectTo}) ? connectTo:options[0].id,label:{id in options.first{$0.id==id}?.title ?? "Node"},onPick:{connectTo=$0},metrics:metrics,id:"advanced-diagram-connect-target")
                    AdvancedChip(title:"Connect Nodes",symbol:"link",metrics:metrics,selected:true,id:"advanced-diagram-connect"){connectSelected(to:options.contains(where:{$0.id==connectTo}) ? connectTo:options[0].id)}
                }
            }
        }
    }
    private var layoutControls:some View{
        VStack(alignment:.leading,spacing:7){AdvancedTitle(title:"Diagram Layout",metrics:metrics){EmptyView()};AdvancedMenu(title:"Type",values:kinds,selected:kind,label:kindTitle,onPick:selectKind,metrics:metrics,id:"advanced-diagram-layout-kind");AdvancedValueSlider(title:"Spacing",value:$gap,bounds:4...200,step:1,metrics:metrics,id:"advanced-diagram-gap",suffix:"px");AdvancedChip(title:"Auto Layout",symbol:"point.3.connected.trianglepath.dotted",metrics:metrics,selected:true,id:"advanced-diagram-layout-apply"){layoutGraph()};Text("Align all diagram nodes using their actual geometry.").font(.caption);LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3),spacing:3){ForEach(["left","center-x","right","top","center-y","bottom"],id:\.self){item in AdvancedChip(title:pretty(item),metrics:metrics,id:"advanced-diagram-align-"+item){arrange(mode:item)}}};HStack{AdvancedChip(title:"Distribute H",symbol:"arrow.left.arrow.right",metrics:metrics,id:"advanced-diagram-distribute-horizontal"){distribute(axis:"horizontal")};AdvancedChip(title:"Distribute V",symbol:"arrow.up.arrow.down",metrics:metrics,id:"advanced-diagram-distribute-vertical"){distribute(axis:"vertical")}};AdvancedChip(title:"Node positions",symbol:"scope",metrics:metrics,id:"advanced-diagram-position-open"){tab = .data}}
    }
    private var dataControls:some View{
        VStack(alignment:.leading,spacing:6){AdvancedTitle(title:"Nodes · \(graph?.nodes.count ?? 0)",metrics:metrics){AdvancedIconButton(symbol:"plus",label:"Add node",id:"advanced-diagram-add-data",metrics:metrics){beginNode()}};ForEach(graph?.nodes ?? [],id:\.id){node in Button{selectNode(node.id)}label:{HStack{Image(systemName:"square.on.circle").foregroundStyle(AdvancedTheme.glyph);Text(node.title).font(.caption).lineLimit(1);Spacer();if selectedNodeId==node.id{Image(systemName:"checkmark")}}.padding(6).modifier(AdvancedPlate(selected:selectedNodeId==node.id,radius:8))}.accessibilityIdentifier("advanced-diagram-node-"+node.id)}
            if selectedNode != nil{TextField("Node title",text:$nodeTitle).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-diagram-node-title");HStack{field("X",$nodeX,id:"advanced-diagram-node-x");field("Y",$nodeY,id:"advanced-diagram-node-y")};HStack{field("W",$nodeW,id:"advanced-diagram-node-width");field("H",$nodeH,id:"advanced-diagram-node-height")};AdvancedChip(title:"Apply Node",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-diagram-node-update"){updateNode()};AdvancedChip(title:"Delete Node",symbol:"trash",metrics:metrics,id:"advanced-diagram-node-delete"){confirmingRemove=true}}
            AdvancedRule();AdvancedTitle(title:"Connectors · \(graph?.edges.count ?? 0)",metrics:metrics){EmptyView()};ForEach(graph?.edges ?? [],id:\.id){edge in Button{selectEdge(edge)}label:{HStack{Image(systemName:"link");Text(edgeName(edge)).font(.caption).lineLimit(1);Spacer();if selectedEdgeId==edge.id{Image(systemName:"checkmark")}}.padding(5).modifier(AdvancedPlate(selected:selectedEdgeId==edge.id,radius:8))}.accessibilityIdentifier("advanced-diagram-edge-"+edge.id)};if selectedEdge != nil{AdvancedChip(title:"Edit Connector",symbol:"link",metrics:metrics,id:"advanced-diagram-edge-edit"){choosePaint(.connector);tab = .style};AdvancedChip(title:"Remove Connector",symbol:"trash",metrics:metrics,id:"advanced-diagram-edge-delete"){removeEdge()}}
        }
    }
    private var layerList:some View{VStack(alignment:.leading,spacing:5){AdvancedRule();AdvancedTitle(title:"Layers",metrics:metrics){AdvancedIconButton(symbol:"plus",label:"Add layer",id:"advanced-diagram-layer-add",metrics:metrics){if !engine.addLayer(){toast(engine.lastError ?? "Layer limit reached")}}};ForEach(Array(document.activeFrame.layers.reversed())){layer in Button{if !engine.selectLayer(layer.id){toast("Layer unavailable")}}label:{HStack{Image(systemName:layer.advancedDiagramGraph == nil ? "square.3.layers.3d":"point.3.connected.trianglepath.dotted").foregroundStyle(AdvancedTheme.glyph);Text(layer.name).font(.caption).lineLimit(1);Spacer();if let graph=layer.advancedDiagramGraph{Text("\(graph.nodes.count) nodes").font(.caption2)};if layer.locked{Image(systemName:"lock.fill")}}.padding(5).modifier(AdvancedPlate(selected:layer.id==document.activeLayerId,radius:8))}.accessibilityIdentifier("advanced-diagram-layer-"+layer.id)};AdvancedChip(title:"Layer Compositing",symbol:"square.3.layers.3d",metrics:metrics,id:"advanced-diagram-open-layers"){onPageChange(.layers)}}}
    private var exportControls:some View{VStack(alignment:.leading,spacing:7){Text("Export actual graph and style as an editable Grapsee JSON setup, or use Import & Export Studio for rendering.").font(.caption);AdvancedChip(title:"Export Diagram Setup",symbol:"square.and.arrow.up",metrics:metrics,selected:true,id:"advanced-diagram-export-json"){exportGraph()}.disabled(graph==nil);AdvancedChip(title:"Import Diagram Setup",symbol:"square.and.arrow.down",metrics:metrics,id:"advanced-diagram-import-json"){importing=true};AdvancedChip(title:"Export Artwork",symbol:"square.and.arrow.up",metrics:metrics,id:"advanced-diagram-export-artwork"){onPageChange(.importExport)}}}
    private var footer:some View{CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange,showFrames:false){HStack(spacing:4){CanvasFooterAction(title:"Templates",icon:"book",id:"advanced-diagram-footer-templates",metrics:metrics,selected:tab == .layout){tab = .layout};CanvasFooterAction(title:"Elements",icon:"square.on.circle",id:"advanced-diagram-footer-elements",metrics:metrics){beginNode()};CanvasFooterAction(title:"Stickers",icon:"leaf",id:"advanced-diagram-footer-stickers",metrics:metrics){onPageChange(.materials)};CanvasFooterAction(title:"Icons",icon:"square.grid.2x2",id:"advanced-diagram-footer-icons",metrics:metrics){tab = .style};ForEach(["mind-map","flowchart","org-chart","timeline"],id:\.self){item in CanvasFooterAction(title:kindTitle(item),icon:kindIcon(item),id:"advanced-diagram-template-"+item,metrics:metrics,selected:kind==item){selectKind(item)}};AdvancedIconButton(symbol:"plus",label:"New diagram node",id:"advanced-diagram-footer-add",metrics:metrics){beginNode()};CanvasFooterAction(title:"Colour Palette",icon:"paintpalette",id:"advanced-diagram-footer-colour",metrics:metrics){onPageChange(.colourStudio)};CanvasFooterAction(title:"Materials",icon:"square.3.layers.3d",id:"advanced-diagram-footer-materials",metrics:metrics){onPageChange(.materials)};CanvasFooterAction(title:"Presets",icon:"star",id:"advanced-diagram-footer-presets",metrics:metrics){onPageChange(.presets)}}}}
    private var nodeOverlay:some View{
        ZStack{
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{cancelNode()}
            VStack(alignment:.leading,spacing:8){
                HStack{
                    Text(graph==nil ? "Create Diagram":"Add Node").font(.headline);Spacer()
                    AdvancedIconButton(symbol:"xmark",label:"Close",id:"advanced-diagram-node-overlay-close",metrics:metrics){cancelNode()}
                }
                if paper{
                    TextField("Node title",text:$nodeTitle).textFieldStyle(.roundedBorder)
                        .focused($paperBranchFocus,equals:.title).submitLabel(.done).onSubmit{dismissPaperBranchKeyboard()}
                        .frame(minHeight:44).contentShape(Rectangle()).accessibilityIdentifier("advanced-diagram-create-title")
                    HStack{
                        paperBranchNumberField("Width",value:$nodeW,text:$paperBranchWidthText,focus:.width,id:"advanced-diagram-create-width")
                        paperBranchNumberField("Height",value:$nodeH,text:$paperBranchHeightText,focus:.height,id:"advanced-diagram-create-height")
                    }
                    if paperBranchFocus != nil{
                        HStack{Spacer();Button("Done",action:dismissPaperBranchKeyboard)
                            .font(GrapseePaperTypography.font(13,bold:true)).foregroundStyle(p.action)
                            .frame(minWidth:44,minHeight:44).contentShape(Rectangle()).accessibilityIdentifier("paper-diagram-branch-keyboard-done")}
                    }
                    if !paperBranchSizesValid{
                        PaperCopy(value:"Enter a valid positive width and height.",size:13,color:p.destructive)
                            .fixedSize(horizontal:false,vertical:true).accessibilityIdentifier("paper-diagram-branch-size-error")
                    }
                    if let failure=paperBranchFailure{
                        PaperCopy(value:failure,size:13,color:p.destructive).fixedSize(horizontal:false,vertical:true)
                            .accessibilityIdentifier("paper-diagram-branch-error")
                    }
                }else{
                    TextField("Node title",text:$nodeTitle).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-diagram-create-title")
                    HStack{
                        field("Width",$nodeW,id:"advanced-diagram-create-width")
                        field("Height",$nodeH,id:"advanced-diagram-create-height")
                    }
                }
                AdvancedChip(title:"Create Node",symbol:"plus",metrics:metrics,selected:true,id:"advanced-diagram-node-create"){addNode()}
                    .disabled(paper && !paperBranchCanCreate)
            }.padding(16).frame(width:min(430,metrics.width*0.6)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)
        }
    }
    private var paperBranchSizesValid:Bool{
        paperBranchInvalid.isEmpty && nodeW.isFinite && nodeH.isFinite && nodeW>0 && nodeH>0
    }
    private var paperBranchCanCreate:Bool{
        let title=nodeTitle.trimmingCharacters(in:.whitespacesAndNewlines)
        return paperBranchSizesValid && !title.isEmpty && title.utf16.count<=500
    }
    private func paperBranchNumber(_ raw:String)->Double?{
        let separator=Locale.current.decimalSeparator ?? "."
        var normalized=""
        for character in raw.trimmingCharacters(in:.whitespacesAndNewlines){
            if let digit=character.wholeNumberValue,(0...9).contains(digit){normalized.append(String(digit))}
            else if character=="." || String(character)==separator{normalized.append(".")}
            else if character=="-" || character=="−"{normalized.append("-")}
            else if character=="+"{normalized.append("+")}
            else{return nil}
        }
        guard let number=Double(normalized),number.isFinite else{return nil}
        return number
    }
    private func paperBranchNumberField(_ title:String,value:Binding<Double>,text:Binding<String>,focus:PaperBranchFocus,id:String)->some View{
        let editing=Binding<String>(get:{text.wrappedValue},set:{new in
            guard new.count<=24 else{return}
            text.wrappedValue=new;paperBranchFailure=nil
            if let parsed=paperBranchNumber(new){value.wrappedValue=parsed;paperBranchInvalid.remove(focus)}
            else{paperBranchInvalid.insert(focus)}
        })
        return HStack(spacing:3){
            PaperCopy(value:title,size:12,color:p.text)
            TextField(title,text:editing).keyboardType(.numbersAndPunctuation)
                .font(GrapseePaperTypography.font(13,bold:true)).multilineTextAlignment(.trailing)
                .focused($paperBranchFocus,equals:focus).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                .accessibilityLabel(title).accessibilityIdentifier(id)
            PaperCopy(value:"px",size:11,color:p.secondary)
        }.padding(.horizontal,5).background(p.fill,in:RoundedRectangle(cornerRadius:8))
    }
    private func dismissPaperBranchKeyboard(){
        guard paper else{return}
        paperBranchFocus=nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
    }
    private func cancelNode(){
        if paper{
            dismissPaperBranchKeyboard();paperBranchContext=nil;paperBranchFailure=nil
            paperBranchWidthText="";paperBranchHeightText="";paperBranchInvalid=[]
        }
        creatingNode=false
    }
    private var removeOverlay:some View{ZStack{Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{confirmingRemove=false};VStack(spacing:8){Text("Remove this node and its attached connectors?").font(.headline);Text("Undo is available.").font(.caption);AdvancedChip(title:"Remove",symbol:"trash",metrics:metrics,selected:true,id:"advanced-diagram-node-delete-confirm"){confirmingRemove=false;removeNode()};AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-diagram-node-delete-cancel"){confirmingRemove=false}}.padding(15).frame(width:min(430,metrics.width*0.56)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private func syncGraph(){
        kind=graph?.kind ?? "mind-map";selectedNodeId=graph?.nodes.first?.id;selectedEdgeId=nil;connectorStyle=graph?.edges.first?.style ?? "curve"
        if let n=selectedNode{nodeFields(n)}
        choosePaint(.diagram)
    }
    private func nodeFields(_ n:GeometryDiagramNode) {
        nodeTitle=n.title;shape=n.shape;nodeX=n.rect.x;nodeY=n.rect.y;nodeW=n.rect.width;nodeH=n.rect.height
    }
    private func selectNode(_ id:String) {
        guard let n=graph?.nodes.first(where:{$0.id==id})else{return}
        selectedNodeId=id;selectedEdgeId=nil;nodeFields(n);choosePaint(.node)
    }
    private func selectEdge(_ e:GeometryDiagramEdge) {
        selectedEdgeId=e.id;connectorStyle=e.style;connectorArrow=e.arrow;choosePaint(.connector)
    }
    private func reconcileSelection() {
        if let n=selectedNode{if !creatingNode{nodeFields(n)}}else{selectedNodeId=nil}
        if let e=selectedEdge{connectorStyle=e.style;connectorArrow=e.arrow}else{selectedEdgeId=nil}
        if (paintTarget == .node && selectedNode==nil) || (paintTarget == .connector && selectedEdge==nil){choosePaint(.diagram)}
    }
    private func choosePaint(_ target:DiagramPaintTarget) {
        guard target != .node || selectedNode != nil, target != .connector || selectedEdge != nil else{return}
        paintTarget=target;refreshPaint()
    }
    private func refreshPaint(){let value=savedPaint;style=value;paintBaseline=value}
    private func selectKind(_ value:String){kind=value;guard var graph else{return};graph.kind=value;applyGraph(graph,layout:autoLayout)}
    private func beginNode(){
        nodeTitle="";nodeW=min(240,Double(document.width)*0.20);nodeH=min(100,Double(document.height)*0.086)
        if paper{
            let prior=graph
            let parent=selectedNodeId.flatMap{candidate in prior?.nodes.first(where:{$0.id==candidate})?.id} ?? prior?.rootId ?? prior?.nodes.first?.id
            paperBranchContext=PaperBranchContext(document:document,parentID:parent,smartConnect:smartConnect,kind:kind,shape:newNodeShape,
                connectorStyle:connectorStyle,connectorArrow:connectorArrow,gap:equalGaps ? gap:0,style:diagramStyle)
            paperBranchWidthText=nodeW.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
            paperBranchHeightText=nodeH.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
            nodeW=paperBranchNumber(paperBranchWidthText) ?? nodeW;nodeH=paperBranchNumber(paperBranchHeightText) ?? nodeH
            paperBranchInvalid=[];paperBranchFailure=nil
        }
        creatingNode=true
    }
    private func addNode(){
        let title=nodeTitle.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty,title.count<=500,nodeW.isFinite,nodeH.isFinite,nodeW>0,nodeH>0 else{
            if paper{paperBranchFailure="Enter a title and valid size."}else{toast("Enter a title and valid size")};return
        }
        let id=UUID().uuidString.lowercased()
        let x=max(0,(Double(document.width)-nodeW)/2),y=max(0,(Double(document.height)-nodeH)/2)
        let node=GeometryDiagramNode(id:id,title:title,rect:.init(x:x,y:y,width:nodeW,height:nodeH),shape:newNodeShape)
        if paper{
            guard paperBranchCanCreate else{return}
            dismissPaperBranchKeyboard()
            guard let context=paperBranchContext,context.document==document else{
                paperBranchFailure="The diagram or active layer changed. Close and reopen Add branch.";return
            }
            var placed=node;placed.shape=context.shape
            let edge:GeometryDiagramEdge?=context.smartConnect ? context.parentID.map{.init(id:UUID().uuidString.lowercased(),fromId:$0,toId:id,style:context.connectorStyle,arrow:context.connectorArrow)}:nil
            guard engine.appendPaperDiagramNode(placed,edge:edge,kind:context.kind,style:context.style,gap:context.gap)else{
                paperBranchFailure=engine.lastError ?? "Could not place the branch. Check the active layer and available space.";return
            }
            cancelNode();selectNode(id);tab = .data;return
        }
        // Retain the original legacy automatic-layout create flow.
        var next=graph ?? GeometryDiagramGraph(nodes:[],edges:[],kind:kind,rootId:id);next.nodes.append(node)
        if smartConnect,let selectedNodeId,selectedNodeId != id,next.nodes.contains(where:{$0.id==selectedNodeId}){
            next.edges.append(.init(id:UUID().uuidString.lowercased(),fromId:selectedNodeId,toId:id,style:connectorStyle,arrow:connectorArrow))
        }
        if applyGraph(next,layout:autoLayout){creatingNode=false;selectNode(id);tab = .data}
    }
    private func updateNode(){guard var next=graph,let id=selectedNodeId,let i=next.nodes.firstIndex(where:{$0.id==id})else{return};let title=nodeTitle.trimmingCharacters(in:.whitespacesAndNewlines);guard !title.isEmpty,[nodeX,nodeY,nodeW,nodeH].allSatisfy(\.isFinite),nodeW>0,nodeH>0 else{toast("Enter valid node geometry");return};next.nodes[i].title=title;next.nodes[i].rect = .init(x:nodeX,y:nodeY,width:nodeW,height:nodeH);next.nodes[i].shape=shape;if applyGraph(next,layout:false){selectNode(id)}}
    private func applyNodeShape(){guard var graph,let i=graph.nodes.firstIndex(where:{$0.id==selectedNodeId})else{return};graph.nodes[i].shape=shape;_ = applyGraph(graph,layout:false)}
    private func moveNode(_ id:String,rect:GeometryRect){guard let graph else{return};do{let next=try DrawingDiagramLayout.moveNode(graph:graph,id:id,rect:rect);if applyGraph(next,layout:false){selectNode(id)}}catch{toast(error.localizedDescription)}}
    private func connectSelected(to id:String){guard let graph,let from=selectedNodeId else{return};guard !graph.edges.contains(where:{$0.fromId==from && $0.toId==id})else{toast("Those nodes already have this connector");return};do{let edge=GeometryDiagramEdge(id:UUID().uuidString.lowercased(),fromId:from,toId:id,style:connectorStyle,arrow:connectorArrow);let next=try DrawingDiagramLayout.connect(graph:graph,edge:edge);if applyGraph(next,layout:autoLayout){selectEdge(edge)}}catch{toast(error.localizedDescription)}}
    private func editConnector(){guard var graph,let i=graph.edges.firstIndex(where:{$0.id==selectedEdgeId})else{return};graph.edges[i].style=connectorStyle;graph.edges[i].arrow=connectorArrow;_ = applyGraph(graph,layout:false)}
    private func removeEdge(){guard var graph,let id=selectedEdgeId else{return};graph.edges.removeAll{$0.id==id};if applyGraph(graph,layout:false){selectedEdgeId=nil}}
    private func removeNode(){guard let graph,let id=selectedNodeId else{return};if graph.nodes.count==1{if engine.setAdvancedDiagramGraph(nil){selectedNodeId=nil;toast("Diagram removed. Undo is available.")};return};do{let next=try DrawingDiagramLayout.removeNode(graph:graph,id:id);if applyGraph(next,layout:false){selectedNodeId=nil}}catch{toast(error.localizedDescription)}}
    private func layoutGraph(){if let graph{_ = applyGraph(graph,layout:true)}}
    private func arrange(mode:String){guard var graph else{return};do{let shifts=try DrawingGeometry.align(rects:graph.nodes.map(\.rect),mode:mode);for i in graph.nodes.indices{graph.nodes[i].rect.x+=shifts[i].x;graph.nodes[i].rect.y+=shifts[i].y};_ = applyGraph(graph,layout:false)}catch{toast(error.localizedDescription)}}
    private func distribute(axis:String){guard var graph else{return};do{let shifts=try DrawingGeometry.distribute(rects:graph.nodes.map(\.rect),axis:axis,equalGaps:equalGaps);for i in graph.nodes.indices{graph.nodes[i].rect.x+=shifts[i].x;graph.nodes[i].rect.y+=shifts[i].y};_ = applyGraph(graph,layout:false)}catch{toast(error.localizedDescription)}}
    @discardableResult private func applyGraph(_ value:GeometryDiagramGraph,layout:Bool)->Bool{do{let resolved=layout ? try DrawingDiagramLayout.layout(graph:value,rect:paperRect,gap:gap):value;guard engine.setAdvancedDiagramGraph(resolved,style:diagramStyle)else{toast(engine.lastError ?? "Diagram edit could not be applied");return false};return true}catch{toast(error.localizedDescription);return false}}
    private func commitStyle(){
        guard graph != nil else{toast("Create a diagram before applying a style");return}
        guard savedPaint==paintBaseline else{refreshPaint();toast("The style changed. Review its current values.");return}
        guard style != paintBaseline else{toast("No style changes");return}
        let patch=DiagramInspectorPaintPatch(original:paintBaseline,edited:style,defaults:diagramStyle)
        let applied:Bool
        switch paintTarget {
        case .diagram:applied=engine.setAdvancedDiagramStyle(style)
        case .node:
            guard let node=selectedNode else{return}
            let value=patch.node(node.paint);guard value != node.paint else{toast("No node style changes");return}
            applied=engine.setDiagramNodePaint(node.id,paint:value)
        case .connector:
            guard let edge=selectedEdge else{return}
            let value=patch.edge(edge.paint);guard value != edge.paint else{toast("No connector paint changes");return}
            applied=engine.setDiagramEdgePaint(edge.id,paint:value)
        }
        if applied{refreshPaint();toast("Style applied to "+targetName+". Undo is available.")}
        else{toast(engine.lastError ?? "Style could not be applied")}
    }
    private func resetPaint(){
        let applied:Bool
        switch paintTarget {
        case .diagram:return
        case .node:guard let node=selectedNode,node.paint != nil else{return};applied=engine.setDiagramNodePaint(node.id,paint:nil)
        case .connector:guard let edge=selectedEdge,edge.paint != nil else{return};applied=engine.setDiagramEdgePaint(edge.id,paint:nil)
        }
        if applied{refreshPaint();toast(targetName+" now inherits diagram defaults. Undo is available.")}
        else{toast(engine.lastError ?? "Could not restore inherited style")}
    }
    private func exportGraph(){guard let graph else{return};do{let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys,.prettyPrinted];file=DiagramFile(data:try encoder.encode(PortableDiagram(schema:1,graph:graph,style:diagramStyle,width:document.width,height:document.height)));exporting=true}catch{toast("Diagram setup could not be encoded")}}
    private func importGraph(_ result:Result<URL,Error>){guard case .success(let url)=result else{return};let snapshot=document;Task{@MainActor in do{let value=try await Task.detached(priority:.userInitiated){let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}};let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0;guard (1...512*1024).contains(size)else{throw CocoaError(.fileReadCorruptFile)};let bytes=try Data(contentsOf:url,options:.mappedIfSafe);guard bytes.count<=512*1024 else{throw CocoaError(.fileReadTooLarge)};return try JSONDecoder().decode(PortableDiagram.self,from:bytes)}.value;guard document==snapshot,value.schema==1,value.width>0,value.height>0 else{toast("Invalid or stale diagram setup");return};guard graph==nil else{toast("Choose an empty layer before importing a diagram setup");return};var next=value.graph;let sx=Double(document.width)/Double(value.width),sy=Double(document.height)/Double(value.height);for i in next.nodes.indices{next.nodes[i].rect.x*=sx;next.nodes[i].rect.y*=sy;next.nodes[i].rect.width*=sx;next.nodes[i].rect.height*=sy};if engine.setAdvancedDiagramGraph(next,style:value.style){syncGraph();toast("Editable diagram imported")}else{toast(engine.lastError ?? "Diagram setup invalid")}}catch{toast("Could not import a valid diagram setup")}}}
    private func field(_ title:String,_ value:Binding<Double>,id:String)->some View{HStack{Text(title).font(.caption);TextField(title,value:value,format:.number.precision(.fractionLength(0...2))).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier(id);Text("px").font(.caption2)}.padding(5).modifier(AdvancedPlate(radius:8,subtle:true))}
    private func colourBinding(_ path:WritableKeyPath<AdvancedDiagramStyle,String>)->Binding<Color>{Binding(get:{AdvancedTheme.colour(style[keyPath:path])},set:{value in var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0;guard UIColor(value).getRed(&r,green:&g,blue:&b,alpha:&a),r.isFinite,g.isFinite,b.isFinite else{return};style[keyPath:path]=String(format:"#%02X%02X%02X",Int((min(1,max(0,r))*255).rounded()),Int((min(1,max(0,g))*255).rounded()),Int((min(1,max(0,b))*255).rounded()))})}
    private func edgeName(_ edge:GeometryDiagramEdge)->String{(graph?.nodes.first{$0.id==edge.fromId}?.title ?? "Node")+" → "+(graph?.nodes.first{$0.id==edge.toId}?.title ?? "Node")}
    private func kindTitle(_ value:String)->String{switch value{case "uml":return "UML Diagram";case "venn":return "Venn Diagram";default:return pretty(value)}}
    private func kindIcon(_ value:String)->String{switch value{case "mind-map","concept-map":return "point.3.connected.trianglepath.dotted";case "flowchart","org-chart","process-flow":return "chart.bar.xaxis";case "timeline":return "point.topleft.down.curvedto.point.bottomright.up";case "venn":return "circle.lefthalf.filled";case "matrix","uml":return "square.grid.2x2";default:return "arrow.branch"}}
    private func pretty(_ value:String)->String{value.replacingOccurrences(of:"-",with:" ").capitalized}
    private func toast(_ value:String){message=value;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==value{message=""}}}
}
private struct DiagramShapePreview:View{
    let shape:String
    var body:some View{Canvas{context,size in let rect=CGRect(x:8,y:6,width:max(1,size.width-16),height:max(1,size.height-12));let path:Path
        switch shape{case "ellipse":path=Path(ellipseIn:rect);case "diamond":var p=Path();p.move(to:CGPoint(x:rect.midX,y:rect.minY));p.addLine(to:CGPoint(x:rect.maxX,y:rect.midY));p.addLine(to:CGPoint(x:rect.midX,y:rect.maxY));p.addLine(to:CGPoint(x:rect.minX,y:rect.midY));p.closeSubpath();path=p;case "rectangle":path=Path(rect);case "ribbon":var p=Path();let inset=rect.width*0.16;p.move(to:CGPoint(x:rect.minX,y:rect.minY));p.addLine(to:CGPoint(x:rect.maxX,y:rect.minY));p.addLine(to:CGPoint(x:rect.maxX-inset,y:rect.midY));p.addLine(to:CGPoint(x:rect.maxX,y:rect.maxY));p.addLine(to:CGPoint(x:rect.minX,y:rect.maxY));p.addLine(to:CGPoint(x:rect.minX+inset,y:rect.midY));p.closeSubpath();path=p;default:if let geometry=try? DrawingGeometry.shape(id:shape=="cloud" ? "cloud":"rounded-rectangle",rect:GeometryRect(x:Double(rect.minX),y:Double(rect.minY),width:Double(rect.width),height:Double(rect.height)),radius:8){var p=Path();for i in geometry.nodes.indices{let n=geometry.nodes[i];let point=CGPoint(x:n.point.x,y:n.point.y);if i==0{p.move(to:point)}else{p.addLine(to:point)}};p.closeSubpath();path=p}else{path=Path(roundedRect:rect,cornerRadius:7)}};context.fill(path,with:.color(AdvancedTheme.glyph.opacity(0.68)));context.stroke(path,with:.color(AdvancedTheme.glyph),lineWidth:1)}.accessibilityHidden(true)}
}
