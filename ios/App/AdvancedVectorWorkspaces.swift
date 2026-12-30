import Foundation
import SwiftUI
import UIKit

private enum VectorWorkspaceTab:String,CaseIterable,Identifiable{
    case path,shape,style,geometry,advanced,effects
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
}

/// Reference 06 & 07. New geometry is constructed from explicit user inputs;
/// the artwork canvas is the same document editor, never a reference bitmap.
@MainActor
struct AdvancedVectorWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var paperMoreGeometry=false
    @State private var paperSnapGrid=true
    @State private var paperSnapPoints=true
    @State private var paperProjection:DrawingRulerProjection?
    @Binding var zoom:Double
    let pan:Bool
    let page:AdvancedDrawingPage
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    @State private var tab:VectorWorkspaceTab = .shape
    @State private var shape="rectangle"
    @State private var category="Shapes"
    @State private var x=120.0
    @State private var y=120.0
    @State private var w=400.0
    @State private var h=300.0
    @State private var rotation=0.0
    @State private var sides=6
    @State private var radius=20.0
    @State private var innerRatio=0.48
    @State private var lockAspect=false
    @State private var aspect=4.0/3
    @State private var fillEnabled=false
    @State private var strokeEnabled=true
    @State private var fillColor="#748530"
    @State private var strokeColor="#F0E4C4"
    @State private var strokeWidth=3.0
    @State private var opacity=1.0
    @State private var fillOpacity=1.0
    @State private var strokeOpacity=1.0
    @State private var lineCap="round"
    @State private var lineJoin="round"
    @State private var dashStyle="Solid"
    @State private var nodeIndex=0
    @State private var contourIndex=0
    @State private var nodeX=0.0
    @State private var nodeY=0.0
    @State private var handleX=0.0
    @State private var handleY=0.0
    @State private var handleIncoming=true
    @State private var pathOffset=10.0
    @State private var tolerance=1.0
    @State private var multiSelect=false
    @State private var message=""
    @State private var pen:VectorPenDraft?
    @State private var penContext: String?

    private var vectorPage:Bool{page == .vectorPaths}
    private var objects:[DrawingObject]{engine.document.activeLayer.objects.filter{engine.advancedVectorRegion($0.id) != nil}}
    private var selected:[DrawingObject]{objects.filter{engine.selection.contains($0.id)}}
    private var active:DrawingObject?{selected.last}
    private var region:GeometryRegion?{active.flatMap{engine.advancedVectorRegion($0.id)}}
    private var contour:GeometryPath?{region.flatMap{$0.contours.indices.contains(contourIndex) ? $0.contours[contourIndex]:nil}}
    private var node:GeometryNode?{contour.flatMap{$0.nodes.indices.contains(nodeIndex) ? $0.nodes[nodeIndex]:nil}}
    private var tabs:[VectorWorkspaceTab]{vectorPage ? [.path,.shape,.style,.effects]:[.shape,.style,.geometry,.advanced]}
    private var draftStyle:AdvancedVectorStyle{
        let dash:[Double] = dashStyle=="Dashed" ? [12,7]:dashStyle=="Dotted" ? [2,5]:[]
        return AdvancedVectorStyle(fillColor:fillEnabled ? fillColor:nil,strokeColor:strokeEnabled ? strokeColor:nil,strokeWidth:strokeWidth,opacity:opacity,lineCap:lineCap,lineJoin:lineJoin,dash:dash,shapeLabel:pretty(shape),fillOpacity:fillOpacity,strokeOpacity:strokeOpacity)
    }
    private var draftPath:GeometryPath?{
        let rect=paper && !vectorPage ? paperDraftRect:GeometryRect(x:x,y:y,width:w,height:h)
        guard let p=try? DrawingGeometry.shape(id:shape,rect:rect,sides:sides,innerRatio:innerRatio,radius:radius) else{return nil}
        return try? DrawingGeometry.transform(path:p,rotation:rotation,origin:rect.center)
    }
    private var shapeGroups:[String:[String]]{[
        "Shapes":["rectangle","rounded-rectangle","circle","ellipse","triangle","diamond","heart","cloud","crescent"],
        "Lines":["line","arrow","double-arrow","arc","curve"],
        "Polygons":["pentagon","hexagon","octagon","polygon"],
        "Stars":["star","burst"],"Curves":["curve","arc","heart","cloud","crescent"],"Custom":["polygon","star","rounded-rectangle"]
    ]}
    var body:some View{
        ZStack{
            if paper{paperVectorWorkspace}
            else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(76));if vectorPage{objectPanel.frame(width:metrics.x(225))}}
                    canvasPanel.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(vectorPage ? 420:475))}
                }.frame(maxHeight:.infinity)
                if layout.bottom{if vectorPage{vectorFooter}else{shapeFooter}}
            }.padding(.horizontal,metrics.edge)
            }
            if !message.isEmpty{
                VStack{Spacer();Text(message).padding(9).modifier(AdvancedPlate(radius:12)).padding(8).accessibilityIdentifier("advanced-vector-feedback")}.allowsHitTesting(false)
            }
        }.onAppear{
            tab=vectorPage ? .path:.shape;setInitialDraft()
            // A fresh Paper path workspace first picks editable artwork.
            // Keep any existing selection and never draw inherited ink as a
            // side effect of touching a path before its node handles exist.
            if paper && vectorPage && engine.toolId != "select.rect"{_ = engine.selectTool("select.rect")}
            if paper && !vectorPage && selected.isEmpty{
                shape="hexagon";sides=6;strokeWidth=2;fillEnabled=true;fillOpacity=0.12
                let dw=Double(engine.document.width),dh=Double(engine.document.height)
                w=dw*0.36;h=dh*0.74;x=(dw-w)/2;y=(dh-h)/2
            }
            syncSelection()
        }
            .onChange(of:engine.selection){_ in syncSelection()}
            .onChange(of:contourIndex){_ in nodeIndex=0;syncNode()}
            .onChange(of:nodeIndex){_ in syncNode()}
    }

    private var paperStep:Double{
        let value=engine.document.advancedGuideState?.spacingX ?? 48
        return min(256,max(8,value))
    }
    private var paperDraftRect:GeometryRect{
        guard paperSnapGrid else{return GeometryRect(x:x,y:y,width:w,height:h)}
        let step=paperStep
        func snap(_ v:Double)->Double{(v/step).rounded()*step}
        return GeometryRect(x:snap(x),y:snap(y),width:max(step,snap(w)),height:max(step,snap(h)))
    }
    private var paperVectorWorkspace:some View{
        PaperAdvancedColumns(engine:$engine,page:page,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,
            center:{
                if vectorPage{
                    PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:layout.guides,vectorControls:vectorControls,onViewport:{paperProjection=$0})
                        .onChange(of:documentContext){_ in pen=nil;penContext=nil}
                }else{
                    PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:layout.guides,onViewport:{paperProjection=$0},overlayContent:{projection in
                        AnyView(PaperShapeDraftOverlay(path:draftPath,projection:projection,fillColor:fillEnabled ? AdvancedTheme.colour(fillColor).opacity(fillOpacity):nil,
                            strokeColor:strokeEnabled ? AdvancedTheme.colour(strokeColor).opacity(strokeOpacity):p.action,strokeWidth:strokeWidth,
                            showGrid:paperSnapGrid && engine.document.advancedGuideState?.mode != "square",gridSpacing:paperStep,x:$x,y:$y,width:$w,height:$h))
                    })
                }
            },inspector:{
                ScrollView(.vertical,showsIndicators:false){
                    VStack(alignment:.leading,spacing:5){
                        if vectorPage{paperPathInspector}else{paperShapeInspector}
                    }.padding(.horizontal,18).padding(.vertical,15)
                }.accessibilityIdentifier("advanced-vector-inspector")
            })
    }
    private var paperShapeInspector:some View{
        VStack(alignment:.leading,spacing:6){
            HStack{
                PaperCopy(value:"Shape",size:17,bold:true,color:p.text)
                Spacer()
                Button{paperMoreGeometry=true}label:{GrapseePaperIcon(name:"Plus",size:20,color:p.action).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityLabel("More shape geometry").accessibilityIdentifier("paper-shape-add-options")
            }
            ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:0){
                    ForEach(["rectangle","circle","triangle","hexagon","star"],id:\.self){id in
                        let glyph=id=="rectangle" ? "Square":id=="circle" ? "Circle":id=="triangle" ? "Triangle":id=="hexagon" ? "Hexagon":"Star"
                        Button{shape=id;if id=="hexagon"{sides=6};if id=="triangle"{sides=3}}label:{
                            GrapseePaperIcon(name:glyph,size:21,color:shape==id ? p.action:p.text)
                                .frame(width:38,height:37).background(shape==id ? p.tint:Color.clear,in:RoundedRectangle(cornerRadius:11))
                                .frame(width:44,height:44).contentShape(Rectangle())
                        }.accessibilityLabel(pretty(id)).accessibilityIdentifier("advanced-shape-card-"+id)
                            .accessibilityAddTraits(shape==id ? .isSelected:[])
                    }
                }
            }
            PaperAdvancedMenu(title:"Sides",items:Array(3...32),selection:sides,label:{String($0)},id:"paper-shape-sides",choose:{value in
                sides=value
                if shape != "star" && shape != "burst"{shape=value==6 ? "hexagon":value==3 ? "triangle":"polygon"}
            })
            PaperAdvancedSlider(title:"Stroke width",value:$strokeWidth,range:0.5...100,step:0.5,scale:1,suffix:" px",id:"advanced-vector-stroke-width")
            PaperAdvancedToggle(title:"Snap to grid",value:$paperSnapGrid,id:"paper-shape-snap-grid")
            PaperAdvancedPrimary(title:"Insert shape",id:"advanced-shape-insert",disabled:draftPath==nil || engine.document.activeLayer.locked || !engine.document.activeLayer.visible){insertDraft()}
            DisclosureGroup(isExpanded:$paperMoreGeometry){
                shapeInputs
                geometryInputs
                advancedInputs
                shapeFooter
            }label:{PaperCopy(value:"More shapes & geometry",size:12.5,bold:true,color:p.secondary).frame(minHeight:44)}
                .accessibilityIdentifier("paper-shape-more")
        }
    }
    private var paperPathInspector:some View{
        VStack(alignment:.leading,spacing:5){
            PaperAdvancedSegments(items:[VectorWorkspaceTab.path,.style],selection:tab,title:{$0.title},
                id:{"advanced-vector-tab-"+$0.rawValue},choose:{tab=$0})
            if tab == .style{styleInputs}
            else if let node,let contour,pen==nil{
                PaperAdvancedMenu(title:"Node type",items:["corner","smooth"],selection:node.mode=="corner" ? "corner":"smooth",
                    label:pretty,id:"paper-vector-node-type",choose:{mode in mutatePath{try DrawingGeometry.convertNode(path:$0,index:nodeIndex,mode:mode)}})
                PaperAdvancedMenu(title:"Handles",items:["corner","smooth","symmetric"],selection:node.mode,
                    label:{mode in mode=="symmetric" ? "Mirrored":mode=="smooth" ? "Aligned":"Independent"},id:"paper-vector-handles",
                    choose:{mode in mutatePath{try DrawingGeometry.convertNode(path:$0,index:nodeIndex,mode:mode)}})
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:0){
                        paperPathIcon("Plus","Add node","advanced-vector-add-node"){mutatePath{try DrawingGeometry.insertNode(path:$0,segment:min(nodeIndex,$0.nodes.count-($0.closed ? 1:2)))}}
                        paperPathIcon("Minus","Remove node","advanced-vector-remove-node"){mutatePath{try DrawingGeometry.removeNode(path:$0,index:nodeIndex)}}
                        paperPathIcon("Scissors","Break contour","advanced-vector-break"){breakContour()}
                        paperPathIcon("Link2","Join contours","advanced-vector-join"){joinContours()}
                        paperPathIcon("FlipHorizontal2","Reverse contour","advanced-vector-reverse"){mutatePath{try DrawingGeometry.reverse(path:$0)}}
                    }
                }
                PaperAdvancedToggle(title:"Snap to points",value:$paperSnapPoints,id:"paper-vector-snap-points")
                PaperAdvancedPrimary(title:contour.closed ? "Open path":"Close path",id:"advanced-vector-path-closed",disabled:contour.nodes.count<3 || engine.document.activeLayer.locked){
                    mutatePath{value in var next=value;next.closed.toggle();return next}
                }
            }else{penTools}
            DisclosureGroup(isExpanded:$paperMoreGeometry){
                objectPanel.frame(minHeight:160)
                if tab == .path{pathInputs}
                advancedInputs
                vectorFooter
            }label:{PaperCopy(value:"More path controls",size:12.5,bold:true,color:p.secondary).frame(minHeight:44)}
                .accessibilityIdentifier("paper-vector-more")
        }
    }
    private func paperPathIcon(_ glyph:String,_ label:String,_ id:String,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:glyph,size:18,color:p.text).frame(width:36,height:34).background(p.fill,in:RoundedRectangle(cornerRadius:10))
                .frame(width:44,height:44).contentShape(Rectangle())
        }.disabled(engine.document.activeLayer.locked).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private func snapVectorPoint(_ point:GeometryPoint,excluding:Int)->GeometryPoint{
        let tolerance=10/max(0.01,paperProjection?.pointsPerPixel ?? 0.5)
        var candidates:[GeometryPoint]=[]
        for object in objects{
            guard let region=engine.advancedVectorRegion(object.id) else{continue}
            for (contourOffset,contour) in region.contours.enumerated(){
                for (offset,node) in contour.nodes.enumerated(){
                    if object.id==active?.id && contourOffset==contourIndex && offset==excluding{continue}
                    candidates.append(node.point)
                }
            }
        }
        guard let nearest=candidates.min(by:{($0-point).length<($1-point).length}),(nearest-point).length<=tolerance else{return point}
        return nearest
    }

    private var rail:[CanvasRailAction]{[
        CanvasRailAction(id:"brush",title:"Brush",icon:"paintbrush",action:{onPageChange(.brushLibrary)}),
        CanvasRailAction(id:"erase",title:"Eraser",icon:"eraser",action:{_ = engine.selectTool("erase.hard")}),
        CanvasRailAction(id:"blend",title:"Blend",icon:"drop",action:{_ = engine.selectTool("blend.smudge")}),
        CanvasRailAction(id:"select",title:"Select",icon:"square.dashed",action:{_ = engine.selectTool("select.rect")}),
        CanvasRailAction(id:"shapes",title:"Shapes",icon:"square.on.circle",selected:!vectorPage,action:{onPageChange(.shapes)}),
        CanvasRailAction(id:"paths",title:"Paths",icon:"point.topleft.down.curvedto.point.bottomright.up",selected:vectorPage,action:{onPageChange(.vectorPaths)}),
        CanvasRailAction(id:"text",title:"Text",icon:"textformat",action:{onPageChange(.typography)}),
        CanvasRailAction(id:"colour",title:"Colour",icon:"paintpalette",action:{onPageChange(.colourStudio)}),
        CanvasRailAction(id:"layers",title:"Layers",icon:"square.3.layers.3d",action:{onPageChange(.layers)}),
        CanvasRailAction(id:"transform",title:"Transform",icon:"arrow.up.and.down.and.arrow.left.and.right",action:{onPageChange(.transform)}),
        CanvasRailAction(id:"guides",title:"Guides",icon:"ruler",action:{onPageChange(.guides)})
    ]}
    private var canvasPanel:some View{
        AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,rulers:false,vectorControls:vectorControls)
            .onChange(of:documentContext){_ in pen=nil;penContext=nil}
    }
    private var documentContext:String{
        let d=engine.document;return [d.id,d.activeFrameId,d.activeLayerId,String(d.width),String(d.height)].joined(separator:"/")
    }
    private var vectorControls:NativeVectorControls?{
        guard vectorPage, tab == .path else{return nil}
        if let pen,penContext==documentContext{
            return NativeVectorControls(sourceID:documentContext+"/pen",path:nil,nodeIndex:0,draft:pen.nodes,
                onSelect:{_ in},onMove:{_,_,_ in},onAdd:{node in
                    guard self.penContext==self.documentContext,var value=self.pen else{return}
                    var anchored=node
                    if paper && paperSnapPoints{
                        let snapped=snapVectorPoint(node.point,excluding:-1),delta=snapped-node.point
                        anchored.point=snapped;anchored.incoming=node.incoming.map{$0+delta};anchored.outgoing=node.outgoing.map{$0+delta}
                    }
                    if value.append(anchored,width:engine.document.width,height:engine.document.height){self.pen=value}
                    else{toast("Anchor overlaps the last point, exceeds the limit, or is outside the paper")}
                },onClose:{finishPen(true)},appearanceColor:paper ? UIColor(p.action):nil,nodeFill:paper ? UIColor(p.surface):nil)
        }
        guard let contour,let active else{return nil}
        return NativeVectorControls(sourceID:documentContext+"/"+active.id+"/\(contourIndex)",path:contour,nodeIndex:nodeIndex,draft:nil,
            onSelect:{index in nodeIndex=index;syncNode()},onMove:{index,point,handle in
                nodeIndex=index
                let target=paper && paperSnapPoints && handle==nil ? snapVectorPoint(point,excluding:index):point
                if let handle{mutatePath{p in try DrawingGeometry.setHandle(path:p,index:index,incoming:handle,point:target,mode:p.nodes[index].mode)}}
                else{mutatePath{try DrawingGeometry.moveNode(path:$0,index:index,point:target)}}
            },onAdd:{_ in},onClose:{},appearanceColor:paper ? UIColor(p.action):nil,nodeFill:paper ? UIColor(p.surface):nil)
    }
    private func beginPen(){
        guard !engine.document.activeLayer.locked,engine.document.activeLayer.visible else{toast("Select a visible, unlocked layer");return}
        tab = .path
        if pen==nil || penContext != documentContext{pen=VectorPenDraft();penContext=documentContext}
    }
    private func finishPen(_ closed:Bool){
        guard let pen,penContext==documentContext,let path=pen.path(closed:closed) else{toast(closed ? "Place at least three anchors to close":"Place at least two anchors to finish");return}
        var style=draftStyle;style.shapeLabel="Pen Path"
        if !closed && style.strokeColor==nil{toast("Enable a visible stroke for an open path");return}
        guard engine.insertAdvancedVector(GeometryRegion(contours:[path]),style:style) else{toast(engine.lastError ?? "Could not add this path");return}
        self.pen=nil;penContext=nil;syncSelection()
    }
    @ViewBuilder private var penTools:some View{
        if let pen{
            Text("\(pen.nodes.count) pen anchors · Tap for a corner, drag for a curve. Tap the first anchor to close.")
                .font(.caption).accessibilityIdentifier("advanced-vector-pen-summary")
            HStack{AdvancedChip(title:"Finish Open",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-vector-pen-finish"){finishPen(false)}.disabled(pen.nodes.count<2)
                AdvancedChip(title:"Close Path",symbol:"point.3.connected.trianglepath.dotted",metrics:metrics,id:"advanced-vector-pen-close"){finishPen(true)}.disabled(pen.nodes.count<3)}
            HStack{AdvancedChip(title:"Undo Anchor",symbol:"arrow.uturn.backward",metrics:metrics,id:"advanced-vector-pen-remove"){self.pen?.removeLast()}.disabled(pen.nodes.isEmpty)
                AdvancedChip(title:"Cancel Draft",symbol:"xmark",metrics:metrics,id:"advanced-vector-pen-cancel"){self.pen=nil;penContext=nil}}
            styleInputs
        }else{AdvancedChip(title:"Draw with Pen",symbol:"pencil.tip",metrics:metrics,id:"advanced-vector-pen-start"){beginPen()}}
    }
    private var objectPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-vector-object-panel",padding:10){
            VStack(spacing:metrics.gap){
                AdvancedTitle(title:"Paths & Objects",symbol:"square.3.layers.3d",metrics:metrics){Text("\(objects.count)").font(.caption)}
                AdvancedToggle(title:"Select multiple",value:$multiSelect,metrics:metrics,id:"advanced-vector-multi-select")
                ScrollView{
                    LazyVStack(spacing:4){
                        ForEach(Array(objects.reversed())){object in
                            Button{
                                apply(engine.selectAdvancedVector(object.id,additive:multiSelect),"Path could not be selected")
                                syncSelection()
                            }label:{
                                HStack(spacing:5){
                                    VectorRegionPreview(region:engine.advancedVectorRegion(object.id),fill:object.advancedVectorStyle?.fillColor,stroke:object.advancedVectorStyle?.strokeColor).frame(width:36,height:36)
                                    VStack(alignment:.leading,spacing:3){
                                        Text(object.advancedVectorStyle?.shapeLabel ?? "Path").font(.system(size:metrics.font(17,floor:11),design:.serif)).lineLimit(1)
                                        Text("\(engine.advancedVectorRegion(object.id)?.contours.reduce(0){$0+$1.nodes.count} ?? 0) nodes").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
                                    }
                                    Spacer(minLength:0)
                                    if engine.selection.contains(object.id){Image(systemName:"checkmark.circle.fill").foregroundStyle(AdvancedTheme.glyph)}
                                }.padding(5).modifier(AdvancedPlate(selected:engine.selection.contains(object.id),radius:9,subtle:true))
                            }.accessibilityIdentifier("advanced-vector-object-"+object.id)
                                .accessibilityAddTraits(paper && engine.selection.contains(object.id) ? .isSelected:[])
                        }
                        if objects.isEmpty{Text("No vector paths yet. Add a shape or path to this layer.").font(.caption).foregroundStyle(AdvancedTheme.secondary).padding(6)}
                    }
                }
                AdvancedChip(title:"Add a path",symbol:"plus",metrics:metrics,selected:true,id:"advanced-vector-create-open"){beginPen()}
                AdvancedChip(title:"Clear selection",symbol:"xmark",metrics:metrics,id:"advanced-vector-clear-selection"){engine.clearSelection();syncSelection()}
            }
        }
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-vector-inspector",padding:12){
            VStack(spacing:5){
                AdvancedTitle(title:vectorPage ? "Vector Paths":"Shapes & Geometry",symbol:vectorPage ? "point.topleft.down.curvedto.point.bottomright.up":"square.on.circle",metrics:metrics){
                    AdvancedIconButton(symbol:"xmark",label:"Back to Drawing Studio",id:"advanced-vector-back",metrics:metrics,action:onClose)
                }
                HStack(spacing:2){
                    ForEach(tabs){item in AdvancedChip(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-vector-tab-"+item.rawValue){tab=item}}
                }
                ScrollView(.vertical,showsIndicators:true){
                    VStack(alignment:.leading,spacing:metrics.gap){
                        switch tab{
                        case .shape:shapeInputs
                        case .style:styleInputs
                        case .path:pathInputs
                        case .geometry:geometryInputs
                        case .advanced,.effects:advancedInputs
                        }
                    }.padding(.vertical,4)
                }
            }
        }
    }
    private var shapeInputs:some View{
        VStack(alignment:.leading,spacing:7){
            AdvancedMenu(title:"Shape",values:["rectangle","rounded-rectangle","circle","ellipse","triangle","diamond","pentagon","hexagon","octagon","polygon","star","burst","cloud","heart","crescent","line","arrow","double-arrow","curve","arc"],selected:shape,label:pretty,onPick:{shape=$0},metrics:metrics,id:"advanced-shape-kind")
            VectorRegionPreview(region:draftPath.map{GeometryRegion(contours:[$0])},fill:fillEnabled ? fillColor:nil,stroke:strokeEnabled ? strokeColor:nil).frame(height:max(62,metrics.x(95))).modifier(AdvancedPlate(radius:9,subtle:true))
            geometryFields
            if ["polygon","star","burst"].contains(shape){
                AdvancedValueSlider(title:"Sides",value:Binding(get:{Double(sides)},set:{sides=Int($0)}),bounds:3...32,step:1,metrics:metrics,id:"advanced-shape-sides",suffix:"")
            }
            if ["star","burst"].contains(shape){AdvancedValueSlider(title:"Inner ratio",value:$innerRatio,bounds:0.05...0.95,step:0.01,metrics:metrics,id:"advanced-shape-inner-ratio",displayScale:100)}
            if shape=="rounded-rectangle"{AdvancedValueSlider(title:"Corner radius",value:$radius,bounds:0...2048,step:1,metrics:metrics,id:"advanced-shape-radius",suffix:"px")}
            AdvancedChip(title:"Insert Shape",symbol:"plus",metrics:metrics,selected:true,id:"advanced-shape-insert"){insertDraft()}
            if active != nil{
                AdvancedChip(title:"Replace Selected Geometry",symbol:"checkmark",metrics:metrics,id:"advanced-shape-replace"){replaceGeometry()}
            }
            styleInputs
        }
    }
    private var geometryFields:some View{
        VStack(spacing:4){
            HStack(spacing:4){number("X",$x,id:"advanced-shape-x");number("Y",$y,id:"advanced-shape-y")}
            HStack(spacing:4){number("W",widthBinding,id:"advanced-shape-width");number("H",heightBinding,id:"advanced-shape-height")}
            AdvancedToggle(title:"Lock aspect",value:Binding(get:{lockAspect},set:{value in lockAspect=value;if h>0,w>0{aspect=w/h}}),metrics:metrics,id:"advanced-shape-lock-ratio")
            AdvancedValueSlider(title:"Rotation",value:$rotation,bounds:-180...180,step:1,metrics:metrics,id:"advanced-shape-rotation",suffix:"°")
        }
    }
    private var widthBinding:Binding<Double>{Binding(get:{w},set:{value in w=value;if lockAspect,aspect>0,value.isFinite{h=value/aspect}})}
    private var heightBinding:Binding<Double>{Binding(get:{h},set:{value in h=value;if lockAspect,value.isFinite{w=value*aspect}})}
    private func number(_ label:String,_ value:Binding<Double>,id:String)->some View{
        HStack(spacing:3){
            Text(label).font(.caption).foregroundStyle(AdvancedTheme.secondary)
            TextField(label,value:value,format:.number.precision(.fractionLength(0...2)).grouping(.never)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier(id)
            Text("px").font(.caption2)
        }.padding(6).modifier(AdvancedPlate(radius:8,subtle:true))
    }
    private var styleInputs:some View{
        VStack(alignment:.leading,spacing:6){
            Text("Appearance").font(.system(size:metrics.font(22,floor:15),weight:.semibold,design:.serif))
            AdvancedToggle(title:"Fill",value:$fillEnabled,metrics:metrics,id:"advanced-vector-fill-enabled")
            if fillEnabled{ColorPicker("Fill colour",selection:colourBinding($fillColor),supportsOpacity:false).accessibilityIdentifier("advanced-vector-fill-colour");AdvancedValueSlider(title:"Fill opacity",value:$fillOpacity,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-vector-fill-opacity",displayScale:100)}
            AdvancedToggle(title:"Stroke",value:$strokeEnabled,metrics:metrics,id:"advanced-vector-stroke-enabled")
            if strokeEnabled{
                ColorPicker("Stroke colour",selection:colourBinding($strokeColor),supportsOpacity:false).accessibilityIdentifier("advanced-vector-stroke-colour")
                AdvancedValueSlider(title:"Stroke opacity",value:$strokeOpacity,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-vector-stroke-opacity",displayScale:100)
                AdvancedValueSlider(title:"Width",value:$strokeWidth,bounds:0.5...100,step:0.5,metrics:metrics,id:"advanced-vector-stroke-width",suffix:"px")
                AdvancedMenu(title:"Cap",values:["butt","round","square"],selected:lineCap,label:pretty,onPick:{lineCap=$0},metrics:metrics,id:"advanced-vector-line-cap")
                AdvancedMenu(title:"Join",values:["miter","round","bevel"],selected:lineJoin,label:pretty,onPick:{lineJoin=$0},metrics:metrics,id:"advanced-vector-line-join")
                AdvancedMenu(title:"Stroke",values:["Solid","Dashed","Dotted"],selected:dashStyle,label:{$0},onPick:{dashStyle=$0},metrics:metrics,id:"advanced-vector-dash-style")
            }
            AdvancedValueSlider(title:"Opacity",value:$opacity,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-vector-opacity",displayScale:100)
            if active != nil && pen==nil{AdvancedChip(title:"Apply Style",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-vector-style-apply"){applyStyle()}}
        }.padding(6).modifier(AdvancedPlate(radius:10,subtle:true))
    }
    private var pathInputs:some View{
        VStack(alignment:.leading,spacing:7){
            penTools
            if pen==nil,let contour,let region{
                Text("\(region.contours.count) contours · \(contour.nodes.count) nodes").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                AdvancedMenu(title:"Contour",values:Array(region.contours.indices),selected:contourIndex,label:{"\($0+1)"},onPick:{contourIndex=$0;nodeIndex=0;syncNode()},metrics:metrics,id:"advanced-vector-contour")
                AdvancedToggle(title:"Closed path",value:Binding(get:{contour.closed},set:{closed in mutatePath{p in var q=p;q.closed=closed;return q}}),metrics:metrics,id:"advanced-vector-path-closed")
                AdvancedMenu(title:"Node",values:Array(contour.nodes.indices),selected:nodeIndex,label:{"Node \($0+1)"},onPick:{nodeIndex=$0;syncNode()},metrics:metrics,id:"advanced-vector-node")
                HStack(spacing:4){number("X",$nodeX,id:"advanced-vector-node-x");number("Y",$nodeY,id:"advanced-vector-node-y")}
                AdvancedChip(title:"Move Node",symbol:"arrow.up.and.down.and.arrow.left.and.right",metrics:metrics,id:"advanced-vector-move-node"){mutatePath{try DrawingGeometry.moveNode(path:$0,index:nodeIndex,point:GeometryPoint(x:nodeX,y:nodeY))}}
                HStack(spacing:4){
                    AdvancedChip(title:"Add Node",symbol:"plus",metrics:metrics,id:"advanced-vector-add-node"){mutatePath{try DrawingGeometry.insertNode(path:$0,segment:min(nodeIndex,$0.nodes.count-($0.closed ? 1:2)))}}
                    AdvancedChip(title:"Remove",symbol:"minus",metrics:metrics,id:"advanced-vector-remove-node"){mutatePath{try DrawingGeometry.removeNode(path:$0,index:nodeIndex)}}
                }
                Text("Node Type").font(.headline)
                HStack(spacing:3){ForEach(["corner","smooth","symmetric"],id:\.self){mode in
                    AdvancedChip(title:pretty(mode),metrics:metrics,selected:node?.mode==mode,id:"advanced-vector-node-"+mode){mutatePath{try DrawingGeometry.convertNode(path:$0,index:nodeIndex,mode:mode)}}
                }}
                AdvancedToggle(title:"Incoming handle",value:Binding(get:{handleIncoming},set:{handleIncoming=$0;syncHandle()}),metrics:metrics,id:"advanced-vector-handle-incoming")
                HStack(spacing:4){number("X",$handleX,id:"advanced-vector-handle-x");number("Y",$handleY,id:"advanced-vector-handle-y")}
                AdvancedChip(title:"Apply Handle",symbol:"point.topleft.down.curvedto.point.bottomright.up",metrics:metrics,id:"advanced-vector-handle-apply"){
                    mutatePath{try DrawingGeometry.setHandle(path:$0,index:nodeIndex,incoming:handleIncoming,point:GeometryPoint(x:handleX,y:handleY),mode:node?.mode ?? "corner")}
                }
                HStack(spacing:3){
                    AdvancedChip(title:"Break",symbol:"scissors",metrics:metrics,id:"advanced-vector-break"){breakContour()}
                    AdvancedChip(title:"Reverse",symbol:"arrow.left.arrow.right",metrics:metrics,id:"advanced-vector-reverse"){mutatePath{try DrawingGeometry.reverse(path:$0)}}
                }
                AdvancedChip(title:"Join Open Contours",symbol:"link",metrics:metrics,id:"advanced-vector-join"){joinContours()}
                styleInputs
            }else if pen==nil{
                Text("Choose an actual path in this layer, or insert a new editable path.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                AdvancedChip(title:"New Editable Path",symbol:"plus",metrics:metrics,selected:true,id:"advanced-vector-new-path"){beginPen()}
            }
        }
    }
    private var geometryInputs:some View{
        VStack(alignment:.leading,spacing:6){
            geometryFields
            AdvancedChip(title:"Insert Shape",symbol:"plus",metrics:metrics,selected:true,id:"advanced-shape-geometry-insert"){insertDraft()}
            AdvancedChip(title:"Apply to Existing Path",symbol:"checkmark",metrics:metrics,id:"advanced-shape-geometry-apply"){transformExistingGeometry()}
            AdvancedRule()
            AdvancedChip(title:"Align & Distribute",symbol:"align.horizontal.center",metrics:metrics,id:"advanced-shape-align"){onPageChange(.transform)}
            AdvancedChip(title:"Snapping & Measurements",symbol:"ruler",metrics:metrics,id:"advanced-shape-guides"){onPageChange(.guides)}
        }
    }
    private var advancedInputs:some View{
        VStack(alignment:.leading,spacing:7){
            Text("Boolean Operations").font(.headline)
            Text("Select exactly two closed vector paths in this layer.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            booleanButtons
            AdvancedRule()
            AdvancedValueSlider(title:"Path offset",value:$pathOffset,bounds:-200...200,step:1,metrics:metrics,id:"advanced-vector-offset",suffix:"px")
            AdvancedChip(title:"Apply Offset",symbol:"square.dashed.inset.filled",metrics:metrics,id:"advanced-vector-apply-offset"){
                guard let active else{toast("Select a closed path first");return};apply(engine.offsetAdvancedVector(active.id,distance:pathOffset),"Offset cannot be applied to this contour")
            }
            AdvancedValueSlider(title:"Tolerance",value:$tolerance,bounds:0.1...20,step:0.1,metrics:metrics,id:"advanced-vector-simplify-tolerance",suffix:"px")
            AdvancedChip(title:"Simplify",symbol:"line.3.horizontal.decrease",metrics:metrics,id:"advanced-vector-simplify"){mutatePath{try DrawingGeometry.simplify(path:$0,tolerance:tolerance)}}
            AdvancedChip(title:"Smooth",symbol:"waveform.path",metrics:metrics,id:"advanced-vector-smooth"){mutatePath{try DrawingGeometry.smooth(path:$0)}}
            AdvancedChip(title:"Convert / Edit as Path",symbol:"point.topleft.down.curvedto.point.bottomright.up",metrics:metrics,id:"advanced-shape-to-path"){onPageChange(.vectorPaths)}
        }
    }
    private var booleanButtons:some View{
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:3){
            ForEach(["union","subtract","intersect","exclude","divide"],id:\.self){operation in
                AdvancedChip(title:pretty(operation),symbol:"square.on.circle",metrics:metrics,id:"advanced-vector-boolean-"+operation){
                    apply(engine.combineAdvancedVectors(selected.map(\.id),operation:operation),"Select compatible closed paths for this operation")
                }
            }
        }
    }
    private var shapeFooter:some View{
        VStack(spacing:4){
            HStack(spacing:3){
                ForEach(["Shapes","Lines","Polygons","Stars","Curves","Custom"],id:\.self){name in
                    AdvancedChip(title:name,metrics:metrics,selected:category==name,id:"advanced-shape-category-"+name.lowercased()){category=name}
                }
            }
            HStack(spacing:5){
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:5){
                        ForEach(shapeGroups[category] ?? [],id:\.self){id in
                            Button{shape=id;tab = .shape}label:{
                                VStack(spacing:2){
                                    VectorRegionPreview(region:preview(id),fill:nil,stroke:"#F4E9C5").frame(width:metrics.hit(50),height:metrics.hit(40))
                                    Text(pretty(id)).font(.system(size:metrics.font(15,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.65)
                                }.frame(width:max(57,metrics.x(104))).padding(3).modifier(AdvancedPlate(selected:shape==id,radius:9,subtle:true))
                            }.accessibilityIdentifier("advanced-shape-card-"+id)
                        }
                    }
                }
                AdvancedChip(title:"Insert",symbol:"plus",metrics:metrics,selected:true,id:"advanced-shape-footer-insert"){insertDraft()}.frame(width:max(80,metrics.x(120)))
                AdvancedChip(title:"Edit Path",symbol:"point.topleft.down.curvedto.point.bottomright.up",metrics:metrics,id:"advanced-shape-footer-path"){onPageChange(.vectorPaths)}.frame(width:max(80,metrics.x(130)))
            }
        }.padding(6).modifier(AdvancedPlate(radius:15,subtle:true)).accessibilityIdentifier("advanced-shape-gallery")
    }
    private var vectorFooter:some View{
        CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange,showFrames:false){
            HStack(spacing:3){
                CanvasFooterAction(title:"Pen",icon:"pencil.tip",id:"advanced-vector-footer-pen",metrics:metrics,selected:pen != nil){beginPen()}
                CanvasFooterAction(title:"Edit Nodes",icon:"point.topleft.down.curvedto.point.bottomright.up",id:"advanced-vector-footer-edit",metrics:metrics,selected:tab == .path){tab = .path}
                CanvasFooterAction(title:"Simplify",icon:"line.3.horizontal.decrease",id:"advanced-vector-footer-simplify",metrics:metrics){tab = .effects;mutatePath{try DrawingGeometry.simplify(path:$0,tolerance:tolerance)}}
                CanvasFooterAction(title:"Smooth",icon:"waveform.path",id:"advanced-vector-footer-smooth",metrics:metrics){mutatePath{try DrawingGeometry.smooth(path:$0)}}
                CanvasFooterAction(title:"Offset",icon:"square.dashed",id:"advanced-vector-footer-offset",metrics:metrics){tab = .effects}
                CanvasFooterAction(title:"Boolean",icon:"square.on.circle",id:"advanced-vector-footer-boolean",metrics:metrics){tab = .effects}
                CanvasFooterAction(title:"Shapes",icon:"square.on.circle",id:"advanced-vector-footer-shapes",metrics:metrics){onPageChange(.shapes)}
                CanvasFooterAction(title:"Transform",icon:"arrow.up.and.down.and.arrow.left.and.right",id:"advanced-vector-footer-transform",metrics:metrics){onPageChange(.transform)}
            }
        }
    }
    private func preview(_ id:String)->GeometryRegion?{
        guard let p=try? DrawingGeometry.shape(id:id,rect:GeometryRect(x:0,y:0,width:100,height:80),sides:6,radius:14)else{return nil}
        return GeometryRegion(contours:[p])
    }
    private func setInitialDraft(){
        let dw=Double(engine.document.width),dh=Double(engine.document.height)
        w=dw*0.45;h=dh*0.31;x=(dw-w)/2;y=(dh-h)/2;aspect=w/h;fillColor=engine.brush.color;strokeColor=engine.brush.color
    }
    private func insertDraft(){
        guard let draftPath,fillEnabled || strokeEnabled else{toast("Enter valid shape dimensions and enable fill or stroke");return}
        apply(engine.insertAdvancedVector(GeometryRegion(contours:[draftPath]),style:draftStyle),"Shape could not be inserted")
        syncSelection()
    }
    private func replaceGeometry(){
        guard let active,let draftPath else{toast("Select a vector path and enter valid geometry");return}
        apply(engine.updateAdvancedVector(active.id,region:GeometryRegion(contours:[draftPath]),style:draftStyle),"Geometry could not be applied")
    }
    private func transformExistingGeometry(){
        guard let active,let region,let old=try? AdvancedVector.bounds(region),old.width>0.0001,old.height>0.0001,w>0,h>0,[x,y,w,h,rotation].allSatisfy(\.isFinite)else{toast("Choose a path with real width and height");return}
        do{
            let next=GeometryRegion(contours:try region.contours.map{path in
                let scaled=try DrawingGeometry.transform(path:path,translation:GeometryPoint(x:x-old.x,y:y-old.y),scaleX:w/old.width,scaleY:h/old.height,origin:GeometryPoint(x:old.x,y:old.y))
                return try DrawingGeometry.transform(path:scaled,rotation:rotation,origin:GeometryPoint(x:x+w/2,y:y+h/2))
            })
            if engine.updateAdvancedVector(active.id,region:next){syncSelection()}else{toast(engine.lastError ?? "Geometry could not be applied")}
        }catch{toast(error.localizedDescription)}
    }
    private func applyStyle(){
        guard let active,let region,fillEnabled || strokeEnabled else{toast("Select a path and enable fill or stroke");return}
        var updated=draftStyle;updated.shapeLabel=active.advancedVectorStyle?.shapeLabel ?? "Path"
        apply(engine.updateAdvancedVector(active.id,region:region,style:updated),"Style could not be applied")
    }
    private func syncSelection(){
        guard let active,let region=engine.advancedVectorRegion(active.id) else{return}
        let style=active.advancedVectorStyle ?? AdvancedVectorStyle(fillColor:active.shape=="svg-fill" ? active.color:nil,strokeColor:active.shape=="svg-fill" ? nil:active.color,strokeWidth:active.size,opacity:active.opacity)
        if let bounds=try? AdvancedVector.bounds(region){x=bounds.x;y=bounds.y;w=max(0.01,bounds.width);h=max(0.01,bounds.height);aspect=w/h;rotation=0}
        contourIndex=min(contourIndex,max(0,region.contours.count-1));nodeIndex=0
        fillEnabled=style.fillColor != nil;strokeEnabled=style.strokeColor != nil
        if let c=style.fillColor{fillColor=c};if let c=style.strokeColor{strokeColor=c}
        strokeWidth=style.strokeWidth;opacity=style.opacity;fillOpacity=style.fillOpacity;strokeOpacity=style.strokeOpacity;lineCap=style.lineCap;lineJoin=style.lineJoin;dashStyle=style.dash.isEmpty ? "Solid":(style.dash.first ?? 0)<4 ? "Dotted":"Dashed"
        syncNode()
    }
    private func syncNode(){guard let node else{return};nodeX=node.point.x;nodeY=node.point.y;syncHandle()}
    private func syncHandle(){guard let node else{return};let point=(handleIncoming ? node.incoming:node.outgoing) ?? node.point;handleX=point.x;handleY=point.y}
    private func mutatePath(_ operation:(GeometryPath)throws->GeometryPath){
        guard let active,var region,region.contours.indices.contains(contourIndex) else{toast("Select a path first");return}
        do{
            region.contours[contourIndex]=try operation(region.contours[contourIndex]);guard engine.updateAdvancedVector(active.id,region:region) else{toast(engine.lastError ?? "Path edit could not be applied");return}
            nodeIndex=min(nodeIndex,max(0,region.contours[contourIndex].nodes.count-1));syncNode()
        }catch{toast((error as? LocalizedError)?.errorDescription ?? "Path geometry was rejected")}
    }
    private func breakContour(){
        guard let active,var region,let contour else{toast("Select a path first");return}
        do{let parts=try DrawingGeometry.breakPath(path:contour,index:nodeIndex);region.contours.replaceSubrange(contourIndex...contourIndex,with:parts)
            if engine.updateAdvancedVector(active.id,region:region){nodeIndex=0;syncNode()}else{toast(engine.lastError ?? "Path break could not be applied")}
        }catch{toast((error as? LocalizedError)?.errorDescription ?? "Cannot break path here")}
    }
    private func joinContours(){
        if selected.count==2 {apply(engine.joinAdvancedVectors(selected.map(\.id)),"Two open paths could not be joined");syncSelection();return}
        guard let active,var region,region.contours.indices.contains(contourIndex),let other=region.contours.indices.first(where:{$0 != contourIndex && !region.contours[$0].closed}) else{toast("Select a path containing two open contours");return}
        do{let joined=try DrawingGeometry.joinPaths(a:region.contours[contourIndex],b:region.contours[other]);let first=min(contourIndex,other),last=max(contourIndex,other);region.contours.remove(at:last);region.contours[first]=joined
            if engine.updateAdvancedVector(active.id,region:region){contourIndex=first;nodeIndex=0;syncNode()}else{toast(engine.lastError ?? "Paths could not be joined")}
        }catch{toast((error as? LocalizedError)?.errorDescription ?? "Cannot join paths")}
    }
    private func colourBinding(_ value:Binding<String>)->Binding<Color>{
        Binding(get:{AdvancedTheme.colour(value.wrappedValue)},set:{color in
            var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
            guard UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a),r.isFinite,g.isFinite,b.isFinite else{return}
            value.wrappedValue=String(format:"#%02X%02X%02X",Int((min(1,max(0,r))*255).rounded()),Int((min(1,max(0,g))*255).rounded()),Int((min(1,max(0,b))*255).rounded()))
        })
    }
    private func pretty(_ id:String)->String{id.replacingOccurrences(of:"-",with:" ").capitalized}
    private func apply(_ success:Bool,_ failure:String){if !success{toast(engine.lastError ?? failure)}}
    private func toast(_ text:String){message=text;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==text{message=""}}}
}


/// Draft geometry over the actual native paper, projected through the same
/// native world transform. Drag body to move or a vertex to resize the real
/// insertion draft. Nothing is inserted into the document before Insert.
private struct PaperShapeDraftOverlay:View{
    let path:GeometryPath?
    let projection:DrawingRulerProjection?
    let fillColor:Color?
    let strokeColor:Color
    let strokeWidth:Double
    let showGrid:Bool
    let gridSpacing:Double
    @Binding var x:Double
    @Binding var y:Double
    @Binding var width:Double
    @Binding var height:Double
    @Environment(\.colorScheme) private var scheme
    @State private var initial:(GeometryRect,GeometryPoint,Bool)?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        Canvas{context,_ in
            guard let projection else{return}
            if showGrid,gridSpacing.isFinite,gridSpacing>0{
                var guides=Path()
                let rows=min(512,Int(Double(projection.pageHeight)/gridSpacing)),cols=min(512,Int(Double(projection.pageWidth)/gridSpacing))
                for i in 0...cols{
                    let x=Double(i)*gridSpacing
                    guides.move(to:projection.paperScreen(.init(x:x,y:0)));guides.addLine(to:projection.paperScreen(.init(x:x,y:Double(projection.pageHeight))))
                }
                for i in 0...rows{
                    let y=Double(i)*gridSpacing
                    guides.move(to:projection.paperScreen(.init(x:0,y:y)));guides.addLine(to:projection.paperScreen(.init(x:Double(projection.pageWidth),y:y)))
                }
                context.stroke(guides,with:.color(p.divider),lineWidth:0.55)
            }
            guard let path else{return}
            let curve=projection.paperPath(path)
            if let fillColor{context.fill(curve,with:.color(fillColor))}
            context.stroke(curve,with:.color(strokeColor),lineWidth:max(1.5,CGFloat(strokeWidth*projection.pointsPerPixel)))
            if path.closed,path.nodes.count>=3,path.nodes.count<=8,let bounds=try? DrawingGeometry.bounds(path:path){
                var rays=Path()
                for node in path.nodes{rays.move(to:projection.paperScreen(bounds.center));rays.addLine(to:projection.paperScreen(node.point))}
                context.stroke(rays,with:.color(p.action.opacity(0.6)),lineWidth:0.65)
            }
            for node in path.nodes{
                let point=projection.paperScreen(node.point),rect=CGRect(x:point.x-4.5,y:point.y-4.5,width:9,height:9)
                context.fill(Path(ellipseIn:rect),with:.color(p.surface));context.stroke(Path(ellipseIn:rect),with:.color(p.action),lineWidth:1.4)
            }
        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:2).onChanged{drag in
            guard let projection,let path else{return}
            if initial==nil{
                let world=projection.paperDocument(drag.startLocation)
                let handle=path.nodes.contains{hypot(projection.paperScreen($0.point).x-drag.startLocation.x,projection.paperScreen($0.point).y-drag.startLocation.y)<=22}
                initial=(GeometryRect(x:x,y:y,width:width,height:height),world,handle)
            }
            guard let initial else{return}
            let next=projection.paperDocument(drag.location)
            if initial.2{
                let center=initial.0.center,base=max(1,(initial.1-center).length),ratio=max(0.1,min(5,(next-center).length/base))
                width=min(Double(projection.pageWidth)*2,max(1,initial.0.width*ratio))
                height=min(Double(projection.pageHeight)*2,max(1,initial.0.height*ratio))
                x=center.x-width/2;y=center.y-height/2
            }else{
                x=max(-Double(projection.pageWidth),min(Double(projection.pageWidth),initial.0.x+next.x-initial.1.x))
                y=max(-Double(projection.pageHeight),min(Double(projection.pageHeight),initial.0.y+next.y-initial.1.y))
            }
        }.onEnded{_ in initial=nil})
        .accessibilityLabel("Editable shape draft. Drag to move; drag a vertex to resize.")
        .accessibilityIdentifier("paper-shape-draft")
        .accessibilityAdjustableAction{direction in
            switch direction{
            case .increment:width=max(1,width+gridSpacing);height=max(1,height+gridSpacing)
            case .decrement:width=max(1,width-gridSpacing);height=max(1,height-gridSpacing)
            @unknown default:break
            }
        }
    }
}

/// Preview of the real vector contour, preserving its Bézier handles. This
/// simple preview does not alter the drawing and is not seeded artwork.
struct VectorRegionPreview:View{
    let region:GeometryRegion?
    let fill:String?
    let stroke:String?
    var body:some View{
        Canvas{context,size in
            guard let region,size.width>12,size.height>12 else{return}
            let bounds=region.contours.compactMap{try? DrawingGeometry.bounds(path:$0)}
            guard let x=bounds.map(\.x).min(),let y=bounds.map(\.y).min(),let maxX=bounds.map({$0.x+$0.width}).max(),let maxY=bounds.map({$0.y+$0.height}).max()else{return}
            let w=max(1,maxX-x),h=max(1,maxY-y),scale=min((Double(size.width)-12)/w,(Double(size.height)-12)/h)
            let ox=(Double(size.width)-w*scale)/2,oy=(Double(size.height)-h*scale)/2
            func project(_ p:GeometryPoint)->CGPoint{CGPoint(x:ox+(p.x-x)*scale,y:oy+(p.y-y)*scale)}
            var path=Path()
            for contour in region.contours{
                guard let first=contour.nodes.first else{continue}
                path.move(to:project(first.point))
                for i in 1..<contour.nodes.count{
                    let a=contour.nodes[i-1],b=contour.nodes[i]
                    path.addCurve(to:project(b.point),control1:project(a.outgoing ?? a.point),control2:project(b.incoming ?? b.point))
                }
                if contour.closed,let last=contour.nodes.last{path.addCurve(to:project(first.point),control1:project(last.outgoing ?? last.point),control2:project(first.incoming ?? first.point));path.closeSubpath()}
            }
            if let fill{context.fill(path,with:.color(AdvancedTheme.colour(fill)),style:FillStyle(eoFill:true))}
            if let stroke{context.stroke(path,with:.color(AdvancedTheme.colour(stroke)),style:StrokeStyle(lineWidth:1.6,lineCap:.round,lineJoin:.round))}
        }.accessibilityHidden(true)
    }
}

/// The UIKit canvas projects both the original artwork and these controls with
/// the very same fit/zoom/pan/rotation. Touches come through its inverse mapping.
/// Controls are not rasterized into thumbnails, exports, or the document.
struct NativeVectorGesture {
    enum Kind { case place, close, edit(Int,Bool?) }
    let kind:Kind
    let sourceID:String
    let originalPath:GeometryPath?
    let draftCount:Int?
    let start:GeometryPoint
    let startTarget:GeometryPoint
    var end:GeometryPoint
    let scale:Double
    var target:GeometryPoint{startTarget+(end-start)}
    var moved:Bool{(end-start).length*scale>=2}
}

@MainActor struct NativeVectorControls {
    let sourceID:String
    let path:GeometryPath?
    let nodeIndex:Int
    let draft:[GeometryNode]?
    let onSelect:(Int)->Void
    let onMove:(Int,GeometryPoint,Bool?)->Void
    let onAdd:(GeometryNode)->Void
    let onClose:()->Void
    var appearanceColor:UIColor?=nil
    var nodeFill:UIColor?=nil

    func start(at p:GeometryPoint,scale:Double)->NativeVectorGesture?{
        guard scale.isFinite,scale>0 else{return nil}
        func result(_ kind:NativeVectorGesture.Kind,_ anchor:GeometryPoint)->NativeVectorGesture{
            NativeVectorGesture(kind:kind,sourceID:sourceID,originalPath:path,draftCount:draft?.count,start:p,startTarget:anchor,end:p,scale:scale)
        }
        if let draft{
            if draft.count>=3,let first=draft.first,(first.point-p).length*scale<=12{return result(.close,first.point)}
            return result(.place,p)
        }
        guard let path else{return nil}
        var candidates:[(Int,Bool?,GeometryPoint)]=[]
        if path.nodes.indices.contains(nodeIndex){
            let n=path.nodes[nodeIndex]
            if let h=n.incoming{candidates.append((nodeIndex,true,h))}
            if let h=n.outgoing{candidates.append((nodeIndex,false,h))}
        }
        candidates.append(contentsOf:path.nodes.enumerated().map{($0.offset,nil,$0.element.point)})
        guard let best=candidates.min(by:{($0.2-p).length<($1.2-p).length}),(best.2-p).length*scale<=22 else{return nil}
        return result(.edit(best.0,best.1),best.2)
    }
    func finish(_ g:NativeVectorGesture){
        switch g.kind{
        case .place:if let n=VectorPenDraft.anchor(at:g.start,draggedTo:g.end,pixelsPerDocumentPixel:g.scale){onAdd(n)}
        case .close:if !g.moved{onClose()}
        case .edit(let index,let handle):if g.moved{onMove(index,g.target,handle)}
        }
    }
    func draw(in ctx:CGContext,scale:Double,gesture:NativeVectorGesture?){
        guard scale>0,scale.isFinite else{return}
        let unit=CGFloat(1/scale),accent=appearanceColor ?? UIColor(red:0.91,green:0.78,blue:0.37,alpha:1),ink=nodeFill ?? UIColor(red:0.14,green:0.18,blue:0.16,alpha:1)
        var nodes=draft ?? path?.nodes ?? []
        var selected=nodeIndex
        var closed=path?.closed ?? false
        if let g=gesture,g.sourceID==sourceID{
            switch g.kind{
            case .place:
                if let n=VectorPenDraft.anchor(at:g.start,draggedTo:g.end,pixelsPerDocumentPixel:g.scale){nodes.append(n);selected=nodes.count-1}
            case .close:closed=true
            case .edit(let i,let h):
                if let path,path.nodes.indices.contains(i),g.moved{
                    let next:GeometryPath?
                    if let h{next=try? DrawingGeometry.setHandle(path:path,index:i,incoming:h,point:g.target,mode:path.nodes[i].mode)}
                    else{next=try? DrawingGeometry.moveNode(path:path,index:i,point:g.target)}
                    if let next{nodes=next.nodes};selected=i
                }
            }
        }else if draft != nil{selected=nodes.count-1}
        guard let first=nodes.first else{return}
        func cg(_ p:GeometryPoint)->CGPoint{CGPoint(x:p.x,y:p.y)}
        ctx.saveGState();defer{ctx.restoreGState()}
        ctx.setLineDash(phase:0,lengths:[]);ctx.setLineWidth(unit*1.5);ctx.setLineCap(.round)
        ctx.setStrokeColor(accent.cgColor)
        if draft != nil || gesture?.moved==true || appearanceColor != nil {
            let preview=CGMutablePath();preview.move(to:cg(first.point))
            for (a,b) in zip(nodes,nodes.dropFirst()){preview.addCurve(to:cg(b.point),control1:cg(a.outgoing ?? a.point),control2:cg(b.incoming ?? b.point))}
            if closed,let last=nodes.last{preview.addCurve(to:cg(first.point),control1:cg(last.outgoing ?? last.point),control2:cg(first.incoming ?? first.point));preview.closeSubpath()}
            ctx.addPath(preview);ctx.strokePath()
        }
        for (i,n) in nodes.enumerated(){
            let p=cg(n.point),chosen=i==selected
            if chosen{
                for h in [n.incoming,n.outgoing].compactMap({$0}){
                    let q=cg(h);ctx.move(to:p);ctx.addLine(to:q);ctx.strokePath()
                    let r=unit*4,rect=CGRect(x:q.x-r,y:q.y-r,width:r*2,height:r*2)
                    ctx.setFillColor(ink.cgColor);ctx.fillEllipse(in:rect);ctx.strokeEllipse(in:rect)
                }
            }
            let r=unit*(chosen ? 5:3.5),rect=CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2)
            ctx.setFillColor((chosen ? accent:ink).cgColor)
            if appearanceColor != nil || draft != nil && i==0{ctx.fillEllipse(in:rect);ctx.strokeEllipse(in:rect)}else{ctx.fill(rect);ctx.stroke(rect)}
        }
    }
}
