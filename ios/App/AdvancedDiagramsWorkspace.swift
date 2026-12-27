import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum DiagramWorkspaceTab:String,CaseIterable,Identifiable{case style,layout,data,export;var id:String{rawValue};var title:String{rawValue.capitalized}}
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
    @State private var nodeX=0.0,nodeY=0.0,nodeW=180.0,nodeH=64.0
    @State private var connectorStyle="curve",connectorArrow="end",connectTo=""
    @State private var autoLayout=true,smartConnect=true,equalGaps=true
    @State private var gap=24.0
    @State private var editingGraph=true
    @State private var style=AdvancedDiagramStyle()
    @State private var message=""
    @State private var creatingNode=false
    @State private var confirmingRemove=false
    @State private var importing=false,exporting=false
    @State private var file:DiagramFile?
    private var graph:GeometryDiagramGraph?{engine.advancedDiagramGraph}
    private var document:DrawingDocument{engine.document}
    private var selectedNode:GeometryDiagramNode?{graph?.nodes.first{$0.id==selectedNodeId}}
    private var selectedEdge:GeometryDiagramEdge?{graph?.edges.first{$0.id==selectedEdgeId}}
    private var paperRect:GeometryRect{GeometryRect(x:0,y:0,width:Double(document.width),height:Double(document.height))}
    private let kinds=["mind-map","flowchart","org-chart","concept-map","uml","timeline","process-flow","venn","fishbone","matrix"]
    var body:some View{
        ZStack{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(86));diagramTools.frame(width:metrics.x(235))}
                    canvasPanel.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(434))}
                }.frame(maxHeight:.infinity)
                footer
            }.padding(.horizontal,metrics.edge)
            if creatingNode{nodeOverlay}
            if confirmingRemove{removeOverlay}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(10).modifier(AdvancedPlate(radius:11)).padding(8).accessibilityIdentifier("advanced-diagram-feedback")}.allowsHitTesting(false)}
        }.onAppear{syncGraph()}.onChange(of:document.activeLayerId){_ in syncGraph()}.onChange(of:graph){_ in if let id=selectedNodeId{if selectedNode==nil{selectedNodeId=nil}else{selectNode(id)}};if selectedEdgeId != nil && selectedEdge==nil{selectedEdgeId=nil}}
            .fileExporter(isPresented:$exporting,document:file,contentType:.json,defaultFilename:"Grapsee-Diagram"){result in if case .success = result{toast("Diagram exported as editable setup")};file=nil}
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json]){importGraph($0)}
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
            AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,diagramEditing:editingGraph && !pan,onDiagramNodeSelected:{id in
                if let id{selectNode(id)}else{selectedNodeId=nil}
            })
            // Visual selection uses the live native engine draft. The native
            // UIView alone receives node drag/touch and commits a single undo.
            if editingGraph,zoom==1,!pan,let stored=engine.displayDocument.activeLayer.advancedDiagramGraph,
               let preview=try? AdvancedDiagramState.physical(graph:stored,width:document.width,height:document.height),
               let node=preview.nodes.first(where:{$0.id==selectedNodeId}){
                DiagramSelectionOutline(rect:node.rect,documentWidth:document.width,documentHeight:document.height)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            if graph==nil{VStack{Spacer();Text("Create your first diagram node. Existing artwork remains untouched.").font(.caption).padding(9).modifier(AdvancedPlate(radius:10));Spacer()}.frame(maxWidth:.infinity).allowsHitTesting(false)}
            else if editingGraph && pan{Text("Turn off Pan to move actual diagram nodes.").font(.caption).padding(6).modifier(AdvancedPlate(radius:8)).padding(8).allowsHitTesting(false)}

        }
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-diagram-inspector",padding:10){VStack(spacing:5){HStack(spacing:2){ForEach(DiagramWorkspaceTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-diagram-tab-"+item.rawValue){tab=item}}};AdvancedRule();ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:metrics.gap){switch tab{case .style:nodeStyle;textStyle;connectorControls;layerList;case .layout:layoutControls;case .data:dataControls;case .export:exportControls}}}}}
    }
    private var nodeStyle:some View{
        VStack(alignment:.leading,spacing:6){AdvancedTitle(title:"Node Style",metrics:metrics){EmptyView()};LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:4),spacing:4){ForEach(["rounded-rectangle","rectangle","ribbon","cloud","ellipse","diamond"],id:\.self){value in Button{shape=value;if selectedNode != nil{applyNodeShape()}}label:{DiagramShapePreview(shape:value).frame(height:metrics.hit(38)).modifier(AdvancedPlate(selected:shape==value,radius:8,glow:shape==value))}.accessibilityLabel(pretty(value)).accessibilityIdentifier("advanced-diagram-shape-"+value)}}
            HStack(spacing:4){ColorPicker("Fill",selection:colourBinding(\.fillColor),supportsOpacity:false).accessibilityIdentifier("advanced-diagram-fill");ColorPicker("Border",selection:colourBinding(\.strokeColor),supportsOpacity:false).accessibilityIdentifier("advanced-diagram-border")}
            AdvancedValueSlider(title:"Border width",value:$style.strokeWidth,bounds:0.5...128,step:0.5,metrics:metrics,id:"advanced-diagram-border-width",suffix:"px")
            AdvancedValueSlider(title:"Corner Radius",value:$style.cornerRadius,bounds:0...64,step:1,metrics:metrics,id:"advanced-diagram-radius",suffix:"px")
            AdvancedToggle(title:"Shadow",value:$style.shadow,metrics:metrics,id:"advanced-diagram-shadow")
            AdvancedValueSlider(title:"Opacity",value:$style.opacity,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-diagram-opacity",displayScale:100)
            AdvancedChip(title:"Apply Node Style",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-diagram-style-apply"){commitStyle()}
        }
    }
    private var textStyle:some View{
        VStack(alignment:.leading,spacing:6){AdvancedRule();AdvancedTitle(title:"Text Style",metrics:metrics){EmptyView()};AdvancedMenu(title:"Font",values:["serif","sans","mono","cormorant-garamond","fraunces"],selected:style.fontFamily,label:pretty,onPick:{style.fontFamily=$0},metrics:metrics,id:"advanced-diagram-text-font");AdvancedValueSlider(title:"Size",value:$style.fontSize,bounds:6...256,step:1,metrics:metrics,id:"advanced-diagram-text-size",suffix:"px");HStack(spacing:3){AdvancedChip(title:"B",metrics:metrics,selected:style.bold,id:"advanced-diagram-bold"){style.bold.toggle()};AdvancedChip(title:"I",metrics:metrics,selected:style.italic,id:"advanced-diagram-italic"){style.italic.toggle()};AdvancedChip(title:"U",metrics:metrics,selected:style.underline,id:"advanced-diagram-underline"){style.underline.toggle()};ColorPicker("Text",selection:colourBinding(\.textColor),supportsOpacity:false).labelsHidden().accessibilityIdentifier("advanced-diagram-text-colour")};HStack(spacing:3){ForEach(["left","center","right"],id:\.self){item in AdvancedChip(title:pretty(item),metrics:metrics,selected:style.textAlign==item,id:"advanced-diagram-text-align-"+item){style.textAlign=item}}};AdvancedChip(title:"Apply Text Style",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-diagram-text-apply"){commitStyle()}}
    }
    private var connectorControls:some View{
        VStack(alignment:.leading,spacing:6){AdvancedRule();AdvancedTitle(title:"Connector",metrics:metrics){EmptyView()};HStack(spacing:3){ForEach(["curve","elbow","dashed","straight"],id:\.self){item in AdvancedChip(title:pretty(item),symbol:item=="curve" ? "waveform.path":item=="elbow" ? "arrow.turn.up.right":"arrow.right",metrics:metrics,selected:connectorStyle==item,id:"advanced-diagram-connector-"+item){connectorStyle=item}}};AdvancedValueSlider(title:"Line width",value:$style.connectorWidth,bounds:0.5...20,step:0.5,metrics:metrics,id:"advanced-diagram-connector-width",suffix:"px");AdvancedMenu(title:"Arrow",values:["none","start","end","both"],selected:connectorArrow,label:pretty,onPick:{connectorArrow=$0},metrics:metrics,id:"advanced-diagram-arrow");if selectedEdge != nil{AdvancedChip(title:"Apply Connector",symbol:"checkmark",metrics:metrics,id:"advanced-diagram-connector-apply"){editConnector()}};if let graph,let selectedNode{let options=graph.nodes.filter{$0.id != selectedNode.id};if !options.isEmpty{AdvancedMenu(title:"Connect to",values:options.map(\.id),selected:options.contains(where:{$0.id==connectTo}) ? connectTo:options[0].id,label:{id in options.first{$0.id==id}?.title ?? "Node"},onPick:{connectTo=$0},metrics:metrics,id:"advanced-diagram-connect-target");AdvancedChip(title:"Connect Nodes",symbol:"link",metrics:metrics,selected:true,id:"advanced-diagram-connect"){connectSelected(to:options.contains(where:{$0.id==connectTo}) ? connectTo:options[0].id)}}};AdvancedChip(title:"Apply Connector Width",symbol:"checkmark",metrics:metrics,id:"advanced-diagram-connector-style-apply"){commitStyle()}}
    }
    private var layoutControls:some View{
        VStack(alignment:.leading,spacing:7){AdvancedTitle(title:"Diagram Layout",metrics:metrics){EmptyView()};AdvancedMenu(title:"Type",values:kinds,selected:kind,label:kindTitle,onPick:selectKind,metrics:metrics,id:"advanced-diagram-layout-kind");AdvancedValueSlider(title:"Spacing",value:$gap,bounds:4...200,step:1,metrics:metrics,id:"advanced-diagram-gap",suffix:"px");AdvancedChip(title:"Auto Layout",symbol:"point.3.connected.trianglepath.dotted",metrics:metrics,selected:true,id:"advanced-diagram-layout-apply"){layoutGraph()};Text("Align all diagram nodes using their actual geometry.").font(.caption);LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3),spacing:3){ForEach(["left","center-x","right","top","center-y","bottom"],id:\.self){item in AdvancedChip(title:pretty(item),metrics:metrics,id:"advanced-diagram-align-"+item){arrange(mode:item)}}};HStack{AdvancedChip(title:"Distribute H",symbol:"arrow.left.arrow.right",metrics:metrics,id:"advanced-diagram-distribute-horizontal"){distribute(axis:"horizontal")};AdvancedChip(title:"Distribute V",symbol:"arrow.up.arrow.down",metrics:metrics,id:"advanced-diagram-distribute-vertical"){distribute(axis:"vertical")}};AdvancedChip(title:"Node positions",symbol:"scope",metrics:metrics,id:"advanced-diagram-position-open"){tab = .data}}
    }
    private var dataControls:some View{
        VStack(alignment:.leading,spacing:6){AdvancedTitle(title:"Nodes · \(graph?.nodes.count ?? 0)",metrics:metrics){AdvancedIconButton(symbol:"plus",label:"Add node",id:"advanced-diagram-add-data",metrics:metrics){beginNode()}};ForEach(graph?.nodes ?? [],id:\.id){node in Button{selectNode(node.id)}label:{HStack{Image(systemName:"square.on.circle").foregroundStyle(AdvancedTheme.glyph);Text(node.title).font(.caption).lineLimit(1);Spacer();if selectedNodeId==node.id{Image(systemName:"checkmark")}}.padding(6).modifier(AdvancedPlate(selected:selectedNodeId==node.id,radius:8))}.accessibilityIdentifier("advanced-diagram-node-"+node.id)}
            if selectedNode != nil{TextField("Node title",text:$nodeTitle).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-diagram-node-title");HStack{field("X",$nodeX,id:"advanced-diagram-node-x");field("Y",$nodeY,id:"advanced-diagram-node-y")};HStack{field("W",$nodeW,id:"advanced-diagram-node-width");field("H",$nodeH,id:"advanced-diagram-node-height")};AdvancedChip(title:"Apply Node",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-diagram-node-update"){updateNode()};AdvancedChip(title:"Delete Node",symbol:"trash",metrics:metrics,id:"advanced-diagram-node-delete"){confirmingRemove=true}}
            AdvancedRule();AdvancedTitle(title:"Connectors · \(graph?.edges.count ?? 0)",metrics:metrics){EmptyView()};ForEach(graph?.edges ?? [],id:\.id){edge in Button{selectedEdgeId=edge.id;connectorStyle=edge.style;connectorArrow=edge.arrow}label:{HStack{Image(systemName:"link");Text(edgeName(edge)).font(.caption).lineLimit(1);Spacer();if selectedEdgeId==edge.id{Image(systemName:"checkmark")}}.padding(5).modifier(AdvancedPlate(selected:selectedEdgeId==edge.id,radius:8))}.accessibilityIdentifier("advanced-diagram-edge-"+edge.id)};if selectedEdge != nil{AdvancedChip(title:"Edit Connector",symbol:"link",metrics:metrics,id:"advanced-diagram-edge-edit"){tab = .style};AdvancedChip(title:"Remove Connector",symbol:"trash",metrics:metrics,id:"advanced-diagram-edge-delete"){removeEdge()}}
        }
    }
    private var layerList:some View{VStack(alignment:.leading,spacing:5){AdvancedRule();AdvancedTitle(title:"Layers",metrics:metrics){AdvancedIconButton(symbol:"plus",label:"Add layer",id:"advanced-diagram-layer-add",metrics:metrics){if !engine.addLayer(){toast(engine.lastError ?? "Layer limit reached")}}};ForEach(Array(document.activeFrame.layers.reversed())){layer in Button{if !engine.selectLayer(layer.id){toast("Layer unavailable")}}label:{HStack{Image(systemName:layer.advancedDiagramGraph == nil ? "square.3.layers.3d":"point.3.connected.trianglepath.dotted").foregroundStyle(AdvancedTheme.glyph);Text(layer.name).font(.caption).lineLimit(1);Spacer();if let graph=layer.advancedDiagramGraph{Text("\(graph.nodes.count) nodes").font(.caption2)};if layer.locked{Image(systemName:"lock.fill")}}.padding(5).modifier(AdvancedPlate(selected:layer.id==document.activeLayerId,radius:8))}.accessibilityIdentifier("advanced-diagram-layer-"+layer.id)};AdvancedChip(title:"Layer Compositing",symbol:"square.3.layers.3d",metrics:metrics,id:"advanced-diagram-open-layers"){onPageChange(.layers)}}}
    private var exportControls:some View{VStack(alignment:.leading,spacing:7){Text("Export actual graph and style as an editable Grapsee JSON setup, or use Import & Export Studio for rendering.").font(.caption);AdvancedChip(title:"Export Diagram Setup",symbol:"square.and.arrow.up",metrics:metrics,selected:true,id:"advanced-diagram-export-json"){exportGraph()}.disabled(graph==nil);AdvancedChip(title:"Import Diagram Setup",symbol:"square.and.arrow.down",metrics:metrics,id:"advanced-diagram-import-json"){importing=true};AdvancedChip(title:"Export Artwork",symbol:"square.and.arrow.up",metrics:metrics,id:"advanced-diagram-export-artwork"){onPageChange(.importExport)}}}
    private var footer:some View{CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange,showFrames:false){HStack(spacing:4){CanvasFooterAction(title:"Templates",icon:"book",id:"advanced-diagram-footer-templates",metrics:metrics,selected:tab == .layout){tab = .layout};CanvasFooterAction(title:"Elements",icon:"square.on.circle",id:"advanced-diagram-footer-elements",metrics:metrics){beginNode()};CanvasFooterAction(title:"Stickers",icon:"leaf",id:"advanced-diagram-footer-stickers",metrics:metrics){onPageChange(.materials)};CanvasFooterAction(title:"Icons",icon:"square.grid.2x2",id:"advanced-diagram-footer-icons",metrics:metrics){tab = .style};ForEach(["mind-map","flowchart","org-chart","timeline"],id:\.self){item in CanvasFooterAction(title:kindTitle(item),icon:kindIcon(item),id:"advanced-diagram-template-"+item,metrics:metrics,selected:kind==item){selectKind(item)}};AdvancedIconButton(symbol:"plus",label:"New diagram node",id:"advanced-diagram-footer-add",metrics:metrics){beginNode()};CanvasFooterAction(title:"Colour Palette",icon:"paintpalette",id:"advanced-diagram-footer-colour",metrics:metrics){onPageChange(.colourStudio)};CanvasFooterAction(title:"Materials",icon:"square.3.layers.3d",id:"advanced-diagram-footer-materials",metrics:metrics){onPageChange(.materials)};CanvasFooterAction(title:"Presets",icon:"star",id:"advanced-diagram-footer-presets",metrics:metrics){onPageChange(.presets)}}}}
    private var nodeOverlay:some View{ZStack{Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{creatingNode=false};VStack(alignment:.leading,spacing:8){HStack{Text(graph==nil ? "Create Diagram":"Add Node").font(.headline);Spacer();AdvancedIconButton(symbol:"xmark",label:"Close",id:"advanced-diagram-node-overlay-close",metrics:metrics){creatingNode=false}};TextField("Node title",text:$nodeTitle).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-diagram-create-title");HStack{field("Width",$nodeW,id:"advanced-diagram-create-width");field("Height",$nodeH,id:"advanced-diagram-create-height")};AdvancedChip(title:"Create Node",symbol:"plus",metrics:metrics,selected:true,id:"advanced-diagram-node-create"){addNode()}}.padding(16).frame(width:min(430,metrics.width*0.6)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private var removeOverlay:some View{ZStack{Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{confirmingRemove=false};VStack(spacing:8){Text("Remove this node and its attached connectors?").font(.headline);Text("Undo is available.").font(.caption);AdvancedChip(title:"Remove",symbol:"trash",metrics:metrics,selected:true,id:"advanced-diagram-node-delete-confirm"){confirmingRemove=false;removeNode()};AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-diagram-node-delete-cancel"){confirmingRemove=false}}.padding(15).frame(width:min(430,metrics.width*0.56)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private func syncGraph(){style=document.activeLayer.advancedDiagramStyle ?? AdvancedDiagramStyle();kind=graph?.kind ?? "mind-map";selectedNodeId=nil;selectedEdgeId=nil;if let first=graph?.nodes.first{selectNode(first.id)}}
    private func selectNode(_ id:String){guard let n=graph?.nodes.first(where:{$0.id==id})else{return};selectedNodeId=id;nodeTitle=n.title;shape=n.shape;nodeX=n.rect.x;nodeY=n.rect.y;nodeW=n.rect.width;nodeH=n.rect.height}
    private func selectKind(_ value:String){kind=value;guard var graph else{return};graph.kind=value;applyGraph(graph,layout:autoLayout)}
    private func beginNode(){nodeTitle="";nodeW=min(240,Double(document.width)*0.20);nodeH=min(100,Double(document.height)*0.086);creatingNode=true}
    private func addNode(){let title=nodeTitle.trimmingCharacters(in:.whitespacesAndNewlines);guard !title.isEmpty,title.count<=500,nodeW.isFinite,nodeH.isFinite,nodeW>0,nodeH>0 else{toast("Enter a title and valid size");return};let id=UUID().uuidString.lowercased();let x=max(0,(Double(document.width)-nodeW)/2),y=max(0,(Double(document.height)-nodeH)/2);let node=GeometryDiagramNode(id:id,title:title,rect:.init(x:x,y:y,width:nodeW,height:nodeH),shape:shape);var next=graph ?? GeometryDiagramGraph(nodes:[],edges:[],kind:kind,rootId:id);next.nodes.append(node);if smartConnect,let selectedNodeId,selectedNodeId != id,next.nodes.contains(where:{$0.id==selectedNodeId}){next.edges.append(.init(id:UUID().uuidString.lowercased(),fromId:selectedNodeId,toId:id,style:connectorStyle,arrow:connectorArrow))};if applyGraph(next,layout:autoLayout){creatingNode=false;selectNode(id);tab = .data}}
    private func updateNode(){guard var next=graph,let id=selectedNodeId,let i=next.nodes.firstIndex(where:{$0.id==id})else{return};let title=nodeTitle.trimmingCharacters(in:.whitespacesAndNewlines);guard !title.isEmpty,[nodeX,nodeY,nodeW,nodeH].allSatisfy(\.isFinite),nodeW>0,nodeH>0 else{toast("Enter valid node geometry");return};next.nodes[i].title=title;next.nodes[i].rect = .init(x:nodeX,y:nodeY,width:nodeW,height:nodeH);next.nodes[i].shape=shape;if applyGraph(next,layout:false){selectNode(id)}}
    private func applyNodeShape(){guard var graph,let i=graph.nodes.firstIndex(where:{$0.id==selectedNodeId})else{return};graph.nodes[i].shape=shape;_ = applyGraph(graph,layout:false)}
    private func moveNode(_ id:String,rect:GeometryRect){guard let graph else{return};do{let next=try DrawingDiagramLayout.moveNode(graph:graph,id:id,rect:rect);if applyGraph(next,layout:false){selectNode(id)}}catch{toast(error.localizedDescription)}}
    private func connectSelected(to id:String){guard let graph,let from=selectedNodeId else{return};guard !graph.edges.contains(where:{$0.fromId==from && $0.toId==id})else{toast("Those nodes already have this connector");return};do{let edge=GeometryDiagramEdge(id:UUID().uuidString.lowercased(),fromId:from,toId:id,style:connectorStyle,arrow:connectorArrow);let next=try DrawingDiagramLayout.connect(graph:graph,edge:edge);if applyGraph(next,layout:autoLayout){selectedEdgeId=edge.id}}catch{toast(error.localizedDescription)}}
    private func editConnector(){guard var graph,let i=graph.edges.firstIndex(where:{$0.id==selectedEdgeId})else{return};graph.edges[i].style=connectorStyle;graph.edges[i].arrow=connectorArrow;_ = applyGraph(graph,layout:false)}
    private func removeEdge(){guard var graph,let id=selectedEdgeId else{return};graph.edges.removeAll{$0.id==id};if applyGraph(graph,layout:false){selectedEdgeId=nil}}
    private func removeNode(){guard let graph,let id=selectedNodeId else{return};if graph.nodes.count==1{if engine.setAdvancedDiagramGraph(nil){selectedNodeId=nil;toast("Diagram removed. Undo is available.")};return};do{let next=try DrawingDiagramLayout.removeNode(graph:graph,id:id);if applyGraph(next,layout:false){selectedNodeId=nil}}catch{toast(error.localizedDescription)}}
    private func layoutGraph(){if let graph{_ = applyGraph(graph,layout:true)}}
    private func arrange(mode:String){guard var graph else{return};do{let shifts=try DrawingGeometry.align(rects:graph.nodes.map(\.rect),mode:mode);for i in graph.nodes.indices{graph.nodes[i].rect.x+=shifts[i].x;graph.nodes[i].rect.y+=shifts[i].y};_ = applyGraph(graph,layout:false)}catch{toast(error.localizedDescription)}}
    private func distribute(axis:String){guard var graph else{return};do{let shifts=try DrawingGeometry.distribute(rects:graph.nodes.map(\.rect),axis:axis,equalGaps:equalGaps);for i in graph.nodes.indices{graph.nodes[i].rect.x+=shifts[i].x;graph.nodes[i].rect.y+=shifts[i].y};_ = applyGraph(graph,layout:false)}catch{toast(error.localizedDescription)}}
    @discardableResult private func applyGraph(_ value:GeometryDiagramGraph,layout:Bool)->Bool{do{let resolved=layout ? try DrawingDiagramLayout.layout(graph:value,rect:paperRect,gap:gap):value;guard engine.setAdvancedDiagramGraph(resolved,style:style)else{toast(engine.lastError ?? "Diagram edit could not be applied");return false};return true}catch{toast(error.localizedDescription);return false}}
    private func commitStyle(){if engine.setAdvancedDiagramStyle(style){toast("Diagram style applied. Undo is available")}else{toast(engine.lastError ?? "Diagram style could not be applied")}}
    private func exportGraph(){guard let graph else{return};do{let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys,.prettyPrinted];file=DiagramFile(data:try encoder.encode(PortableDiagram(schema:1,graph:graph,style:style,width:document.width,height:document.height)));exporting=true}catch{toast("Diagram setup could not be encoded")}}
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
private struct DiagramSelectionOutline:View{
    let rect:GeometryRect,documentWidth:Int,documentHeight:Int
    var body:some View{GeometryReader{g in
        let scale=min(Double(g.size.width)/Double(documentWidth),Double(g.size.height)/Double(documentHeight))
        let ox=(Double(g.size.width)-Double(documentWidth)*scale)/2,oy=(Double(g.size.height)-Double(documentHeight)*scale)/2
        Canvas{context,_ in
            let display=CGRect(x:ox+rect.x*scale,y:oy+rect.y*scale,width:rect.width*scale,height:rect.height*scale)
            context.stroke(Path(roundedRect:display.insetBy(dx:-3,dy:-3),cornerRadius:6),with:.color(AdvancedTheme.glyph),style:StrokeStyle(lineWidth:1.4,dash:[4,3]))
        }
    }}
}
