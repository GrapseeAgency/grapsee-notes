import Foundation
import SwiftUI
import UIKit

/// Reference 08: real physical-pixel affine operations and editable vector bend.
/// Inputs are drafts until Apply; Undo remains the document's real history.
@MainActor
struct AdvancedTransformWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.paperPreviewExitGate) private var previewExitGate
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var paperAlign=false
    @State private var paperSnapCentre=true
    @State private var paperMoreTransform=false
    @State private var paperProjection:DrawingRulerProjection?
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    let applyRequest:Int
    @State private var mode="free"
    @State private var dx=0.0
    @State private var dy=0.0
    @State private var scaleX=100.0
    @State private var scaleY=100.0
    @State private var angle=0.0
    @State private var skewX=0.0
    @State private var skewY=0.0
    @State private var keepRatio=true
    @State private var pivot="center"
    @State private var pivotX=0.0
    @State private var pivotY=0.0
    @State private var bend=0.0
    @State private var bendAxis="horizontal"
    @State private var equalGaps=true
    @State private var message=""
    @State private var confirmWholeLayer=false
    // A ready warp belongs to the exact selected image, document and mode.
    // A same-ID pixel change (including Undo) is a different source.
    private struct WarpSourceRequest:Equatable,Sendable{
        let document:DrawingDocument
        let imageID:String
        let mode:String
    }
    @State private var warpLifecycleActive=false
    @State private var warpSourceGeneration=UUID()
    @State private var warpSourceRequest:WarpSourceRequest?
    @State private var warpLoadTask:Task<Void,Never>?
    @State private var warpLoading=false
    @State private var warpSourceError:String?
    @State private var warpImage:UIImage?
    @State private var warpApplyGeneration=UUID()
    @State private var warpApplyTask:Task<Void,Never>?
    @State private var warpExitOwner=UUID()
    @State private var warpWidth=0
    @State private var warpHeight=0
    @State private var warpPoints:[GeometryPoint]=[]
    @State private var warpColumns=3
    @State private var warpRows=3
    @State private var liquifyCenter=GeometryPoint(x:0,y:0)
    @State private var liquifyDelta=GeometryPoint(x:0,y:0)
    @State private var liquifyRadius=24.0
    @State private var liquifyStrength=0.8
    @State private var warpBusy=false
    private var bounds:GeometryRect?{engine.advancedSelectionBounds}
    private var hasSelection:Bool{bounds != nil && !engine.selection.isEmpty}
    private let modes:[(id:String,title:String,icon:String)]=[
        ("free","Free Transform","arrow.up.and.down.and.arrow.left.and.right"),("scale","Scale","arrow.up.left.and.arrow.down.right"),
        ("rotate","Rotate","rotate.right"),("skew","Skew","skew"),("distort","Distort","square.dashed"),
        ("perspective","Perspective","viewfinder"),("warp","Warp","waveform.path"),("mesh","Mesh Warp","square.grid.3x3"),("liquify","Liquify","drop")
    ]
    var body:some View{
        ZStack{
            if paper{paperTransformWorkspace}
            else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(86));modePanel.frame(width:metrics.x(205))}
                    AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,rulers:false).frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(435))}
                }.frame(maxHeight:.infinity)
                footer
            }.padding(.horizontal,metrics.edge)
            }
            if confirmWholeLayer{wholeLayerConfirmation}
            if warpBusy{Color.black.opacity(0.28).ignoresSafeArea();ProgressView("Deforming actual image pixels…").padding(13).modifier(AdvancedPlate(radius:13))}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(10).modifier(AdvancedPlate(radius:12)).padding(8).accessibilityIdentifier("advanced-transform-feedback")}.allowsHitTesting(false)}
        }.onAppear{
            warpLifecycleActive=true
            _ = engine.selectTool("transform.move");syncPivot();loadWarpSource(force:true)
            if paper{previewExitGate?.register(owner:warpExitOwner,proposal:warpExitDecision)}
        }.onDisappear{
            warpLifecycleActive=false
            previewExitGate?.unregister(owner:warpExitOwner)
            invalidateWarpSource()
            warpApplyGeneration=UUID();warpApplyTask?.cancel();warpApplyTask=nil;warpBusy=false
        }.onChange(of:engine.selection){_ in if paper{resetInputs()};syncPivot();loadWarpSource()}
            .onChange(of:engine.document){_ in loadWarpSource()}
            .onChange(of:mode){_ in loadWarpSource()}
            .onChange(of:warpBusy){_ in previewExitGate?.refresh(owner:warpExitOwner)}
            .onChange(of:applyRequest){_ in applyDraft()}
    }

    private var paperTransformWorkspace:some View{
        PaperAdvancedColumns(engine:$engine,page:.transform,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,center:{
            if let candidate=paperPreviewCandidate,let quad=paperTransformedBounds,let original=bounds,!paperAlign{
                PaperAdvancedLiveCanvas(engine:.constant(candidate),zoom:$zoom,pan:false,showGuides:false,
                    onViewport:{paperProjection=$0},overlayContent:{projection in
                        AnyView(PaperTransformDraftHandles(quad:quad,sourceBounds:original,pivot:GeometryPoint(x:pivotX,y:pivotY),projection:projection,
                            visibleCentreGuides:paperSnapCentre,dx:$dx,dy:$dy,scale:$scaleX,scaleY:$scaleY,angle:$angle,keepRatio:keepRatio))
                    })
            }else{
                PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:layout.guides,onViewport:{paperProjection=$0})
            }
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:7){
                    PaperAdvancedSegments(items:[false,true],selection:paperAlign,title:{$0 ? "Align":"Transform"},
                        id:{$0 ? "paper-transform-align":"paper-transform-mode"},choose:{paperAlign=$0})
                    if paperAlign{alignmentControls}
                    else{paperTransformInputs}
                    DisclosureGroup(isExpanded:$paperMoreTransform){
                        selectionReadout
                        if ["free","scale","rotate","skew"].contains(mode){affineControls}
                        else if mode=="warp"{bendControls}else{rasterWarpControls}
                        alignmentControls
                        pivotControls
                        snappingControls
                        footer
                    }label:{PaperCopy(value:"More transform controls",size:12,bold:true,color:p.secondary).frame(minHeight:44)}
                        .accessibilityIdentifier("paper-transform-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-transform-inspector")
        })
    }
    private var paperTransformInputs:some View{
        VStack(alignment:.leading,spacing:10){
            let selected=mode=="free" && keepRatio ? "uniform":mode
            PaperAdvancedMenu(title:"Mode",items:["uniform"]+modes.map(\.id),selection:selected,
                label:{value in value=="uniform" ? "Uniform":modes.first(where:{$0.id==value})?.title ?? value.capitalized},
                id:"paper-transform-transform-mode",choose:{value in
                    resetInputs();mode=value=="uniform" ? "free":value;keepRatio=value=="uniform";_ = engine.selectTool("transform.move");loadWarpSource()
                })
            if ["free","scale","rotate","skew"].contains(mode){
                PaperAdvancedSlider(title:"Scale",value:scaleXBinding,range:10...max(200,scaleX),step:1,scale:1,suffix:"%",id:"paper-transform-scale")
                if !keepRatio{
                    PaperAdvancedSlider(title:"Scale Y",value:scaleYBinding,range:10...max(200,scaleY),step:1,scale:1,suffix:"%",id:"paper-transform-scale-y")
                }
                PaperAdvancedSlider(title:"Rotation",value:$angle,range:-180...180,step:1,scale:1,suffix:"°",id:"advanced-transform-rotation")
                PaperAdvancedToggle(title:"Snap to centre",value:$paperSnapCentre,id:"paper-transform-snap-centre")
                PaperAdvancedPrimary(title:"Apply",id:"advanced-transform-apply",disabled:!hasSelection || engine.document.activeLayer.locked || paperPreviewCandidate==nil){applyDraft()}
            }else if mode=="warp"{bendControls}else{rasterWarpControls}
        }
    }
    /// The exact same affine transform used by Apply computes preview on a
    /// value copy only. The original document/history is untouched until Apply.
    private var paperTranslation:GeometryPoint{
        let request=GeometryPoint(x:dx,y:dy)
        guard paper,paperSnapCentre,let box=bounds else{return request}
        let pivot=GeometryPoint(x:pivotX,y:pivotY),v=box.center-pivot
        let a=angle*Double.pi/180,tx=(v.x+skewX*v.y)*scaleX/100,ty=(v.y+skewY*v.x)*scaleY/100
        let center=pivot+request+GeometryPoint(x:cos(a)*tx-sin(a)*ty,y:sin(a)*tx+cos(a)*ty)
        let target=GeometryPoint(x:Double(engine.document.width)/2,y:Double(engine.document.height)/2)
        let tolerance=10/max(0.01,paperProjection?.pointsPerPixel ?? 0.5)
        return request+GeometryPoint(x:abs(center.x-target.x)<=tolerance ? target.x-center.x:0,y:abs(center.y-target.y)<=tolerance ? target.y-center.y:0)
    }
    private var paperTransformedBounds:GeometryPath?{
        guard let box=bounds,box.width>0.001,box.height>0.001 else{return nil}
        let points=[GeometryPoint(x:box.x,y:box.y),.init(x:box.x+box.width,y:box.y),.init(x:box.x+box.width,y:box.y+box.height),.init(x:box.x,y:box.y+box.height)]
        let path=GeometryPath(nodes:points.map{.init(point:$0)},closed:true)
        return try? DrawingGeometry.transform(path:path,translation:paperTranslation,scaleX:scaleX/100,scaleY:scaleY/100,rotation:angle,
            origin:GeometryPoint(x:pivotX,y:pivotY),skewX:skewX,skewY:skewY)
    }
    private var paperPreviewCandidate:DrawingEngine?{
        guard hasSelection,["free","scale","rotate","skew"].contains(mode),paperTransformedBounds != nil,
              [dx,dy,scaleX,scaleY,angle,skewX,skewY,pivotX,pivotY].allSatisfy(\.isFinite) else{return nil}
        var candidate=engine
        let translation=paperTranslation
        if translation.length>0.000001 || scaleX != 100 || scaleY != 100 || angle != 0 || skewX != 0 || skewY != 0{
            guard candidate.transformAdvancedSelection(translation:translation,scaleX:scaleX/100,scaleY:scaleY/100,rotation:angle,
                skewX:skewX,skewY:skewY,pivot:GeometryPoint(x:pivotX,y:pivotY)) else{return nil}
        }
        candidate.clearSelection()
        return candidate
    }
    private var rail:[CanvasRailAction]{[
        CanvasRailAction(id:"select",title:"Select",icon:"square.dashed",action:{onPageChange(.selection)}),
        CanvasRailAction(id:"brush",title:"Brush",icon:"paintbrush",action:{onPageChange(.brushLibrary)}),
        CanvasRailAction(id:"eraser",title:"Eraser",icon:"eraser",action:{_ = engine.selectTool("erase.hard")}),
        CanvasRailAction(id:"shapes",title:"Shapes",icon:"square.on.circle",action:{onPageChange(.shapes)}),
        CanvasRailAction(id:"paths",title:"Paths",icon:"point.topleft.down.curvedto.point.bottomright.up",action:{onPageChange(.vectorPaths)}),
        CanvasRailAction(id:"transform",title:"Transform",icon:"arrow.up.and.down.and.arrow.left.and.right",selected:true,action:{_ = engine.selectTool("transform.move")}),
        CanvasRailAction(id:"guides",title:"Guides",icon:"ruler",action:{onPageChange(.guides)}),
        CanvasRailAction(id:"layers",title:"Layers",icon:"square.3.layers.3d",action:{onPageChange(.layers)}),
        CanvasRailAction(id:"text",title:"Text",icon:"textformat",action:{onPageChange(.typography)})
    ]}
    private var modePanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-transform-modes",padding:9){
            VStack(spacing:4){
                AdvancedTitle(title:"Transform",metrics:metrics){EmptyView()}
                ScrollView(.vertical,showsIndicators:true){
                    VStack(spacing:5){
                        ForEach(modes,id:\.id){item in
                            Button{
                                mode=item.id;resetInputs();_ = engine.selectTool("transform.move");loadWarpSource()
                            }label:{
                                HStack(spacing:5){Image(systemName:item.icon).foregroundStyle(AdvancedTheme.glyph);Text(item.title).font(.system(size:metrics.font(18,floor:11),design:.serif)).lineLimit(1).minimumScaleFactor(0.6);Spacer(minLength:2)}
                                    .padding(6).frame(minHeight:metrics.hit(55)).modifier(AdvancedPlate(selected:mode==item.id,radius:10,subtle:true))
                            }.accessibilityIdentifier("advanced-transform-mode-"+item.id).accessibilityAddTraits(mode==item.id ? .isSelected:[])
                        }
                    }
                }
                AdvancedChip(title:"Select All",symbol:"square.dashed",metrics:metrics,id:"advanced-transform-select-all"){engine.selectAll();syncPivot()}
                AdvancedChip(title:"Deselect",symbol:"xmark",metrics:metrics,id:"advanced-transform-deselect"){engine.clearSelection()}
            }
        }
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-transform-inspector",padding:12){
            VStack(spacing:6){
                AdvancedTitle(title:"Transform",symbol:"arrow.up.and.down.and.arrow.left.and.right",metrics:metrics){AdvancedIconButton(symbol:"xmark",label:"Back to Drawing Studio",id:"advanced-transform-close",metrics:metrics,action:onClose)}
                ScrollView(.vertical,showsIndicators:true){
                    VStack(alignment:.leading,spacing:metrics.gap){
                        selectionReadout
                        if ["free","scale","rotate","skew"].contains(mode){affineControls}
                        else if mode=="warp"{bendControls}
                        else{rasterWarpControls}
                        AdvancedRule()
                        alignmentControls
                        AdvancedRule()
                        pivotControls
                        AdvancedRule()
                        snappingControls
                    }
                }
            }
        }
    }
    private var selectionReadout:some View{
        VStack(alignment:.leading,spacing:3){
            Text("\(engine.selection.count) objects selected").font(.headline)
            if let bounds{
                Text("X \(format(bounds.x))  ·  Y \(format(bounds.y)) px").font(.caption)
                Text("W \(format(bounds.width))  ·  H \(format(bounds.height)) px").font(.caption)
            }else{
                Text("Tap artwork and drag with Free Transform, or select objects first.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            }
        }.accessibilityIdentifier("advanced-transform-selection-readout")
    }
    private var affineControls:some View{
        VStack(alignment:.leading,spacing:6){
            if mode=="free"{
                Text("Position adjustment").font(.headline)
                HStack(spacing:4){field("Δ X",$dx,suffix:"px",id:"advanced-transform-dx");field("Δ Y",$dy,suffix:"px",id:"advanced-transform-dy")}
            }
            if ["free","scale"].contains(mode){
                Text("Scale").font(.headline)
                HStack(spacing:4){field("X",scaleXBinding,suffix:"%",id:"advanced-transform-scale-x");field("Y",scaleYBinding,suffix:"%",id:"advanced-transform-scale-y")}
                AdvancedToggle(title:"Lock aspect ratio",value:Binding(get:{keepRatio},set:{value in keepRatio=value;if value{scaleY=scaleX}}),metrics:metrics,id:"advanced-transform-lock-aspect")
            }
            if ["free","rotate"].contains(mode){AdvancedValueSlider(title:"Rotate",value:$angle,bounds:-180...180,step:1,metrics:metrics,id:"advanced-transform-rotation",suffix:"°")}
            if ["free","skew"].contains(mode){
                AdvancedValueSlider(title:"Skew X",value:$skewX,bounds:-0.6...0.6,step:0.01,metrics:metrics,id:"advanced-transform-skew-x",displayScale:100)
                AdvancedValueSlider(title:"Skew Y",value:$skewY,bounds:-0.6...0.6,step:0.01,metrics:metrics,id:"advanced-transform-skew-y",displayScale:100)
            }
            AdvancedChip(title:"Apply Transform",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-transform-apply"){applyDraft()}.disabled(!hasSelection)
        }
    }
    private var scaleXBinding:Binding<Double>{Binding(get:{scaleX},set:{value in scaleX=value;if keepRatio{scaleY=value}})}
    private var scaleYBinding:Binding<Double>{Binding(get:{scaleY},set:{value in scaleY=value;if keepRatio{scaleX=value}})}
    private var bendControls:some View{
        VStack(alignment:.leading,spacing:7){
            Text("Vector Bend").font(.headline)
            Text("Nonlinear bow for selected editable strokes and paths; unsupported object types remain unchanged.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            AdvancedMenu(title:"Axis",values:["horizontal","vertical"],selected:bendAxis,label:{$0.capitalized},onPick:{bendAxis=$0},metrics:metrics,id:"advanced-transform-bend-axis")
            AdvancedValueSlider(title:"Amount",value:$bend,bounds:-0.3...0.3,step:0.01,metrics:metrics,id:"advanced-transform-bend-amount",displayScale:100)
            AdvancedChip(title:"Apply Bend",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-transform-bend-apply"){apply(engine.bendSelection(amount:bend,axis:bendAxis),"This artwork cannot be bent")}.disabled(!hasSelection)
        }
    }
    private var rasterWarpControls:some View{
        VStack(alignment:.leading,spacing:6){
            Text(modes.first{$0.id==mode}?.title ?? "Raster Warp").font(.headline)
            if let warpImage=currentWarpImage,warpWidth>0,warpHeight>0{
                Text("Edit the selected source image's real pixel coordinates. Output keeps its editable bounds.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                if mode=="mesh"{
                    HStack(spacing:4){AdvancedMenu(title:"Columns",values:Array(2...8),selected:warpColumns,label:{String($0)},onPick:{warpColumns=$0;resetWarpPoints()},metrics:metrics,id:"advanced-transform-mesh-columns");AdvancedMenu(title:"Rows",values:Array(2...8),selected:warpRows,label:{String($0)},onPick:{warpRows=$0;resetWarpPoints()},metrics:metrics,id:"advanced-transform-mesh-rows")}
                }
                WarpControlPad(image:warpImage,width:warpWidth,height:warpHeight,mode:mode,points:$warpPoints,columns:warpColumns,rows:warpRows,center:$liquifyCenter,delta:$liquifyDelta,radius:liquifyRadius)
                    .id(warpSourceGeneration)
                    .frame(height:max(105,metrics.x(176))).modifier(AdvancedPlate(radius:10,subtle:true))
                    .accessibilityElement(children:.ignore).accessibilityLabel("Raster warp source image")
                    .accessibilityValue(warpSourceDescription).accessibilityIdentifier("advanced-transform-warp-pad")
                if mode=="liquify" {
                    Text("Drag the brush centre to push actual pixels; the radius bounds the local deformation.").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
                    AdvancedValueSlider(title:"Radius",value:$liquifyRadius,bounds:1...max(24,Double(max(warpWidth,warpHeight))),step:1,metrics:metrics,id:"advanced-transform-liquify-radius",suffix:"px")
                    AdvancedValueSlider(title:"Strength",value:$liquifyStrength,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-transform-liquify-strength",displayScale:100)
                }else{
                    Text(mode=="mesh" ? "Drag grid nodes; folded cells are rejected.":"Drag the four ordered corner handles; crossing corners are rejected.").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
                }
                HStack(spacing:4){AdvancedChip(title:"Reset Warp Controls",symbol:"arrow.counterclockwise",metrics:metrics,id:"advanced-transform-warp-reset"){resetWarpPoints()};AdvancedChip(title:"Apply Warp",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-transform-warp-apply"){applyWarp()}.disabled(warpBusy)}
            }else{
                if let request=currentWarpRequest{
                    if warpSourceRequest != request || warpLoading{
                        ProgressView("Decoding selected image…").accessibilityIdentifier("advanced-transform-warp-loading")
                    }else{
                        Text(warpSourceError ?? "The selected image could not be decoded.")
                            .font(.caption).foregroundStyle(AdvancedTheme.secondary).accessibilityIdentifier("advanced-transform-warp-error")
                        AdvancedChip(title:"Reload selected image",symbol:"arrow.clockwise",metrics:metrics,id:"advanced-transform-warp-reload"){loadWarpSource(force:true)}.disabled(warpBusy)
                    }
                }
                Text("Select one editable raster image (up to 2048 px per side), or lift a pixel selection first. Other artwork is untouched.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                AdvancedChip(title:"Select / Lift Pixels",symbol:"square.dashed",metrics:metrics,id:"advanced-transform-raster-select"){onPageChange(.selection)}
                AdvancedChip(title:"Import Image",symbol:"photo",metrics:metrics,id:"advanced-transform-raster-import"){onPageChange(.importExport)}
            }
        }
    }
    private var currentWarpRequest:WarpSourceRequest?{
        guard warpLifecycleActive,["distort","perspective","mesh","liquify"].contains(mode),
              engine.selection.count==1,let id=engine.selection.first else{return nil}
        let snapshot=engine.document
        guard snapshot.activeLayer.objects.contains(where:{$0.id==id && $0.kind=="image" && $0.shape != "region-cut" && $0.objectVisible != false && $0.imageBase64 != nil}) else{return nil}
        return .init(document:snapshot,imageID:id,mode:mode)
    }
    private var currentWarpImage:UIImage?{
        guard !warpLoading,let current=currentWarpRequest,warpSourceRequest==current else{return nil}
        return warpImage
    }
    private var warpSourceDescription:String{
        guard let request=currentWarpRequest,currentWarpImage != nil,
              let source=request.document.activeLayer.objects.first(where:{$0.id==request.imageID}) else{return "Image not decoded"}
        let name=source.advancedAssetName ?? "Image "+String(source.id.prefix(8))
        let modeTitle=modes.first{$0.id==request.mode}?.title ?? request.mode
        return name+" · \(warpWidth) × \(warpHeight) px · "+modeTitle
    }
    private func invalidateWarpSource(){
        warpSourceGeneration=UUID();warpLoadTask?.cancel();warpLoadTask=nil
        warpSourceRequest=nil;warpLoading=false;warpSourceError=nil;warpImage=nil
        warpWidth=0;warpHeight=0;warpPoints=[]
    }
    private func loadWarpSource(force:Bool=false){
        let request=currentWarpRequest
        if !force,request==warpSourceRequest{return}
        invalidateWarpSource()
        guard let request else{return}
        let generation=warpSourceGeneration
        warpSourceRequest=request;warpLoading=true
        let worker:Task<(Int,Int,CGImage),Error> = Task.detached(priority:.utility){
            try Task.checkCancellation()
            let preview=try AdvancedRasterWarpMedia.preview(document:request.document,objectId:request.imageID)
            try Task.checkCancellation()
            return (preview.width,preview.height,preview.image)
        }
        warpLoadTask=Task{@MainActor in
            do{
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                guard !Task.isCancelled,warpSourceGeneration==generation,currentWarpRequest==request,warpSourceRequest==request else{return}
                guard result.2.width==result.0,result.2.height==result.1 else{throw CocoaError(.fileReadCorruptFile)}
                // Use the decoded raw source pixels, matching the actual warp kernel.
                warpWidth=result.0;warpHeight=result.1;warpImage=UIImage(cgImage:result.2)
                resetWarpPoints();warpLoading=false;warpLoadTask=nil
            }catch is CancellationError{return}
            catch{
                guard !Task.isCancelled,warpSourceGeneration==generation,currentWarpRequest==request,warpSourceRequest==request else{return}
                warpImage=nil;warpLoading=false;warpLoadTask=nil
                warpSourceError=(error as? LocalizedError)?.errorDescription ?? "The selected image could not be decoded."
            }
        }
    }
    private func warpExitDecision()->PaperPreviewExitDecision?{
        guard paper,warpBusy else{return nil}
        return .init(title:"Finishing raster warp",message:"The selected-image warp is processing. Wait for it to finish or fail before leaving this workspace.",canApply:false,canDiscard:false,apply:{false},discard:{false})
    }
    private func resetWarpPoints(){
        let w=Double(warpWidth),h=Double(warpHeight)
        if mode=="mesh"{warpPoints=(0..<(warpRows*warpColumns)).map{index in GeometryPoint(x:w*Double(index%warpColumns)/Double(warpColumns-1),y:h*Double(index/warpColumns)/Double(warpRows-1))}}
        else{warpPoints=[.init(x:0,y:0),.init(x:w,y:0),.init(x:w,y:h),.init(x:0,y:h)]}
        liquifyCenter=GeometryPoint(x:w/2,y:h/2);liquifyDelta=GeometryPoint(x:0,y:0);liquifyRadius=max(1,min(64,w/3,h/3))
    }
    private func applyWarp(){
        guard !warpBusy,let request=currentWarpRequest,currentWarpImage != nil,
              warpSourceRequest==request else{toast("Wait for the current selected image to decode before applying a warp");return}
        let sourceGeneration=warpSourceGeneration,operationGeneration=UUID()
        let points=warpPoints,columns=warpColumns,rows=warpRows,center=liquifyCenter,delta=liquifyDelta,radius=liquifyRadius,strength=liquifyStrength
        warpApplyGeneration=operationGeneration;warpBusy=true
        let worker:Task<AdvancedRasterWarpResult,Error> = Task.detached(priority:.userInitiated){
            try Task.checkCancellation()
            let result=try AdvancedRasterWarpMedia.prepare(document:request.document,objectId:request.imageID,mode:request.mode,points:request.mode=="liquify" ? []:points,columns:columns,rows:rows,center:center,delta:delta,radius:radius,strength:strength)
            try Task.checkCancellation()
            return result
        }
        warpApplyTask=Task{@MainActor in
            defer{
                if warpApplyGeneration==operationGeneration{warpBusy=false;warpApplyTask=nil}
            }
            do{
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                guard !Task.isCancelled,warpLifecycleActive,warpApplyGeneration==operationGeneration else{return}
                guard warpSourceGeneration==sourceGeneration,currentWarpRequest==request,warpSourceRequest==request else{
                    toast("Artwork or warp mode changed; no pixels were applied");return
                }
                if engine.commitAdvancedRasterWarp(result){toast("Actual raster warp applied. Undo is available.");loadWarpSource()}else{toast(engine.lastError ?? "Warp could not be committed")}
            }catch is CancellationError{return}
            catch{
                guard !Task.isCancelled,warpLifecycleActive,warpApplyGeneration==operationGeneration,
                      warpSourceGeneration==sourceGeneration,currentWarpRequest==request,warpSourceRequest==request else{return}
                toast((error as? LocalizedError)?.errorDescription ?? "Raster warp could not be applied")
            }
        }
    }
    private var alignmentControls:some View{
        VStack(alignment:.leading,spacing:5){
            Text("Alignment & Distribution").font(.headline)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:3){
                ForEach(["left","center-x","right","top","center-y","bottom"],id:\.self){value in
                    AdvancedChip(title:alignTitle(value),symbol:alignIcon(value),metrics:metrics,id:"advanced-transform-align-"+value){apply(engine.alignAdvancedSelection(value),"Select objects to align")}.disabled(!hasSelection)
                }
            }
            AdvancedToggle(title:"Equal gaps",value:$equalGaps,metrics:metrics,id:"advanced-transform-equal-gaps")
            HStack(spacing:3){
                AdvancedChip(title:"Horizontal",symbol:"arrow.left.arrow.right",metrics:metrics,id:"advanced-transform-distribute-horizontal"){apply(engine.distributeAdvancedSelection(axis:"horizontal",equalGaps:equalGaps),"At least three selected objects are required")}.disabled(engine.selection.count<3)
                AdvancedChip(title:"Vertical",symbol:"arrow.up.arrow.down",metrics:metrics,id:"advanced-transform-distribute-vertical"){apply(engine.distributeAdvancedSelection(axis:"vertical",equalGaps:equalGaps),"At least three selected objects are required")}.disabled(engine.selection.count<3)
            }
        }
    }
    private var pivotControls:some View{
        VStack(alignment:.leading,spacing:6){
            Text("Anchor / Pivot").font(.headline)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:2){
                ForEach(["top-left","top","top-right","left","center","right","bottom-left","bottom","bottom-right"],id:\.self){value in
                    Button{pivot=value;syncPivot()}label:{Image(systemName:pivot==value ? "circle.inset.filled":"circle").foregroundStyle(pivot==value ? AdvancedTheme.glyph:AdvancedTheme.secondary).frame(maxWidth:.infinity,minHeight:metrics.hit(32)).modifier(AdvancedPlate(selected:pivot==value,radius:6,subtle:true))}
                        .accessibilityLabel(value).accessibilityIdentifier("advanced-transform-pivot-"+value)
                }
            }
            AdvancedToggle(title:"Custom anchor",value:Binding(get:{pivot=="custom"},set:{custom in pivot=custom ? "custom":"center";if !custom{syncPivot()}}),metrics:metrics,id:"advanced-transform-pivot-custom")
            HStack(spacing:4){field("X",$pivotX,suffix:"px",id:"advanced-transform-pivot-x");field("Y",$pivotY,suffix:"px",id:"advanced-transform-pivot-y")}.disabled(pivot != "custom")
        }
    }
    private var snappingControls:some View{
        VStack(alignment:.leading,spacing:6){
            Text("Snapping & Guides").font(.headline)
            AdvancedToggle(title:"Snap to Grid",value:Binding(get:{engine.document.advancedGuideState?.gridSnap==true},set:{enabled in var state=engine.advancedGuideState;state.gridSnap=enabled;apply(engine.setAdvancedGuideState(state),"Grid snapping could not be changed")}),metrics:metrics,id:"advanced-transform-snap")
            AdvancedToggle(title:"Snap to Guides",value:Binding(get:{engine.document.advancedGuideState?.guideSnap==true},set:{enabled in var state=engine.advancedGuideState;state.guideSnap=enabled;apply(engine.setAdvancedGuideState(state),"Guide snapping could not be changed")}),metrics:metrics,id:"advanced-transform-snap-guides")
            AdvancedToggle(title:"Snap to Objects",value:Binding(get:{engine.document.advancedGuideState?.snapObjects==true},set:{enabled in var state=engine.advancedGuideState;state.snapObjects=enabled;apply(engine.setAdvancedGuideState(state),"Object snapping could not be changed")}),metrics:metrics,id:"advanced-transform-snap-objects")
            AdvancedChip(title:"Rulers & Precision Guides",symbol:"ruler",metrics:metrics,id:"advanced-transform-guides"){onPageChange(.guides)}
        }
    }
    private var footer:some View{
        CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange,showFrames:false){
            HStack(spacing:4){
                CanvasFooterAction(title:"Fit",icon:"arrow.down.right.and.arrow.up.left",id:"advanced-transform-fit",metrics:metrics,disabled:!hasSelection){fit(fill:false)}
                CanvasFooterAction(title:"Fill",icon:"arrow.up.left.and.arrow.down.right",id:"advanced-transform-fill",metrics:metrics,disabled:!hasSelection){fit(fill:true)}
                CanvasFooterAction(title:"Rotate 90°",icon:"rotate.right",id:"advanced-transform-rotate90",metrics:metrics,disabled:!hasSelection){immediate(angle:90)}
                CanvasFooterAction(title:"Rotate −90°",icon:"rotate.left",id:"advanced-transform-rotate-minus90",metrics:metrics,disabled:!hasSelection){immediate(angle:-90)}
                CanvasFooterAction(title:"Flip H",icon:"arrow.left.and.right.righttriangle.left.righttriangle.right",id:"advanced-transform-flip-h",metrics:metrics,disabled:!hasSelection){immediate(sx:-1)}
                CanvasFooterAction(title:"Flip V",icon:"arrow.up.and.down.righttriangle.up.righttriangle.down",id:"advanced-transform-flip-v",metrics:metrics,disabled:!hasSelection){immediate(sy:-1)}
                CanvasFooterAction(title:"Reset Controls",icon:"arrow.counterclockwise",id:"advanced-transform-reset",metrics:metrics){resetInputs();syncPivot();resetWarpPoints()}
                CanvasFooterAction(title:"Apply to Layer",icon:"square.3.layers.3d",id:"advanced-transform-whole-layer",metrics:metrics){confirmWholeLayer=true}
            }
        }
    }
    private var wholeLayerConfirmation:some View{
        ZStack{
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{confirmWholeLayer=false}
            VStack(spacing:8){
                Text("Transform entire active layer?").font(.headline)
                Text("Apply the current draft to all editable artwork on \(engine.document.activeLayer.name). Undo is available.").font(.caption)
                AdvancedChip(title:"Apply to Layer",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-transform-whole-layer-confirm"){
                    confirmWholeLayer=false;engine.selectAll();syncPivot();applyDraft()
                }
                AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-transform-whole-layer-cancel"){confirmWholeLayer=false}
            }.padding(15).frame(width:min(400,metrics.width*0.58)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)
        }
    }
    private func field(_ title:String,_ value:Binding<Double>,suffix:String,id:String)->some View{
        HStack(spacing:3){Text(title).font(.caption);TextField(title,value:value,format:.number.precision(.fractionLength(0...2)).grouping(.never)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier(id);Text(suffix).font(.caption2)}.padding(5).modifier(AdvancedPlate(radius:8,subtle:true))
    }
    private func syncPivot(){
        guard let b=bounds,pivot != "custom" else{return}
        let x=pivot.contains("left") || pivot=="left" ? b.x:pivot.contains("right") || pivot=="right" ? b.x+b.width:b.center.x
        let y=pivot.contains("top") ? b.y:pivot.contains("bottom") ? b.y+b.height:b.center.y
        pivotX=x;pivotY=y
    }
    private func resetInputs(){dx=0;dy=0;scaleX=100;scaleY=100;angle=0;skewX=0;skewY=0;bend=0}
    private func applyDraft(){
        guard hasSelection else{toast("Select artwork first");return}
        if mode=="warp"{if engine.bendSelection(amount:bend,axis:bendAxis){resetInputs()}else{toast(engine.lastError ?? "Vector Bend could not be applied")};return}
        if ["perspective","distort","mesh","liquify"].contains(mode){applyWarp();return}
        guard ["free","scale","rotate","skew"].contains(mode)else{toast("No transform mode selected");return}
        guard [dx,dy,scaleX,scaleY,angle,skewX,skewY,pivotX,pivotY].allSatisfy(\.isFinite),(10...800).contains(scaleX),(10...800).contains(scaleY)else{toast("Use finite scale values between 10% and 800%");return}
        if engine.transformAdvancedSelection(translation:paper ? paperTranslation:GeometryPoint(x:dx,y:dy),scaleX:scaleX/100,scaleY:scaleY/100,rotation:angle,skewX:skewX,skewY:skewY,pivot:GeometryPoint(x:pivotX,y:pivotY)){
            resetInputs();syncPivot();toast("Transform applied. Undo is available.")
        }else{toast(engine.lastError ?? "Transform could not be applied")}
    }
    private func immediate(sx:Double=1,sy:Double=1,angle:Double=0){
        if engine.transformAdvancedSelection(scaleX:sx,scaleY:sy,rotation:angle,pivot:GeometryPoint(x:pivotX,y:pivotY)){syncPivot()}else{toast(engine.lastError ?? "Transform could not be applied")}
    }
    private func fit(fill:Bool){
        guard let b=bounds,b.width>0.001,b.height>0.001 else{toast("Select artwork with nonzero width and height");return}
        let dw=Double(engine.document.width),dh=Double(engine.document.height)
        let sx=dw/b.width,sy=dh/b.height,scale=fill ? max(sx,sy):min(sx,sy)
        let target=GeometryPoint(x:dw/2,y:dh/2)
        if engine.transformAdvancedSelection(translation:target-b.center,scaleX:scale,scaleY:scale,pivot:b.center){syncPivot()}else{toast(engine.lastError ?? "Artwork cannot be fitted within the supported bounds")}
    }
    private func alignTitle(_ value:String)->String{switch value{case "center-x":return "Centre X";case "center-y":return "Centre Y";default:return value.capitalized}}
    private func alignIcon(_ value:String)->String{switch value{case "left":return "align.horizontal.left";case "right":return "align.horizontal.right";case "center-x":return "align.horizontal.center";case "top":return "align.vertical.top";case "bottom":return "align.vertical.bottom";default:return "align.vertical.center"}}
    private func format(_ value:Double)->String{String(format:"%.1f",value)}
    private func apply(_ success:Bool,_ failure:String){if !success{toast(engine.lastError ?? failure)}else{syncPivot()}}
    private func toast(_ text:String){message=text;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==text{message=""}}}
}


/// Genuine affine draft boundaries projected from the same native canvas.
/// Dragging uses the actual document transform parameters, with no history
/// mutation until the inspector's explicit Apply.
private struct PaperTransformDraftHandles:View{
    let quad:GeometryPath
    let sourceBounds:GeometryRect
    let pivot:GeometryPoint
    let projection:DrawingRulerProjection?
    let visibleCentreGuides:Bool
    @Binding var dx:Double
    @Binding var dy:Double
    @Binding var scale:Double
    @Binding var scaleY:Double
    @Binding var angle:Double
    let keepRatio:Bool
    @Environment(\.colorScheme) private var scheme
    @State private var initial:(String,GeometryPoint,Double,Double,Double,Double,Double)?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        Canvas{context,_ in
            guard let projection,quad.nodes.count==4 else{return}
            let points=quad.nodes.map{projection.paperScreen($0.point)},center=CGPoint(x:points.map(\.x).reduce(0,+)/4,y:points.map(\.y).reduce(0,+)/4)
            if visibleCentreGuides{
                var guides=Path()
                let cx=Double(projection.pageWidth)/2,cy=Double(projection.pageHeight)/2
                guides.move(to:projection.paperScreen(.init(x:cx,y:0)));guides.addLine(to:projection.paperScreen(.init(x:cx,y:Double(projection.pageHeight))))
                guides.move(to:projection.paperScreen(.init(x:0,y:cy)));guides.addLine(to:projection.paperScreen(.init(x:Double(projection.pageWidth),y:cy)))
                context.stroke(guides,with:.color(p.action.opacity(0.6)),lineWidth:0.8)
            }
            context.stroke(projection.paperPath(quad),with:.color(p.action),lineWidth:1.5)
            var handles=points
            for i in points.indices{let next=points[(i+1)%4];handles.append(CGPoint(x:(points[i].x+next.x)/2,y:(points[i].y+next.y)/2))}
            let top=handles[4],distance=max(1,hypot(top.x-center.x,top.y-center.y))
            let rotation=CGPoint(x:top.x+18*(top.x-center.x)/distance,y:top.y+18*(top.y-center.y)/distance)
            var arm=Path();arm.move(to:top);arm.addLine(to:rotation);context.stroke(arm,with:.color(p.action),lineWidth:1)
            handles.append(rotation)
            for point in handles{
                let rect=CGRect(x:point.x-4.5,y:point.y-4.5,width:9,height:9)
                context.fill(Path(ellipseIn:rect),with:.color(p.surface));context.stroke(Path(ellipseIn:rect),with:.color(p.action),lineWidth:1.4)
            }
        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:2).onChanged{drag in
            guard let projection,quad.nodes.count==4 else{return}
            if initial==nil{
                let points=quad.nodes.map{projection.paperScreen($0.point)}
                let center=CGPoint(x:points.map(\.x).reduce(0,+)/4,y:points.map(\.y).reduce(0,+)/4)
                let top=CGPoint(x:(points[0].x+points[1].x)/2,y:(points[0].y+points[1].y)/2),d=max(1,hypot(top.x-center.x,top.y-center.y))
                let turn=CGPoint(x:top.x+18*(top.x-center.x)/d,y:top.y+18*(top.y-center.y)/d)
                let corners=points.map{hypot($0.x-drag.startLocation.x,$0.y-drag.startLocation.y)}
                let edges=points.indices.map{index in let next=points[(index+1)%4];return CGPoint(x:(points[index].x+next.x)/2,y:(points[index].y+next.y)/2)}
                let edgeDistances=edges.map{hypot($0.x-drag.startLocation.x,$0.y-drag.startLocation.y)}
                let kind:String
                if hypot(turn.x-drag.startLocation.x,turn.y-drag.startLocation.y)<18{kind="rotate"}
                else if (corners.min() ?? 1000)<22{kind="scale"}
                else if let edge=edgeDistances.indices.min(by:{edgeDistances[$0]<edgeDistances[$1]}),edgeDistances[edge]<22{
                    kind=keepRatio ? "scale":(edge%2==0 ? "scale-y":"scale-x")
                }else{kind="move"}
                initial=(kind,projection.paperDocument(drag.startLocation),dx,dy,scale,scaleY,angle)
            }
            guard let initial else{return}
            let world=projection.paperDocument(drag.location),delta=world-initial.1
            switch initial.0{
            case "scale":
                let origin=sourceBounds.center+GeometryPoint(x:initial.2,y:initial.3)
                let ratio=max(0.1,min(8,(world-origin).length/max(0.001,(initial.1-origin).length)))
                scale=min(800,max(10,initial.4*ratio));if keepRatio{scaleY=scale}else{scaleY=min(800,max(10,initial.5*ratio))}
            case "scale-x","scale-y":
                let origin=sourceBounds.center+GeometryPoint(x:initial.2,y:initial.3)
                let radians=initial.6*Double.pi/180
                func local(_ point:GeometryPoint)->GeometryPoint{
                    let v=point-origin;return GeometryPoint(x:cos(radians)*v.x+sin(radians)*v.y,y:-sin(radians)*v.x+cos(radians)*v.y)
                }
                let old=local(initial.1),now=local(world)
                if initial.0=="scale-x"{scale=min(800,max(10,initial.4*abs(now.x)/max(0.001,abs(old.x))))}
                else{scaleY=min(800,max(10,initial.5*abs(now.y)/max(0.001,abs(old.y))))}
            case "rotate":
                let origin=pivot+GeometryPoint(x:initial.2,y:initial.3),before=initial.1-origin,after=world-origin
                let change=(atan2(after.y,after.x)-atan2(before.y,before.x))*180/Double.pi
                var next=(initial.6+change).truncatingRemainder(dividingBy:360)
                if next>180{next-=360}else if next < -180{next+=360};angle=next
            default:dx=initial.2+delta.x;dy=initial.3+delta.y
            }
        }.onEnded{_ in initial=nil})
        .accessibilityLabel("Transform draft. Drag to move, drag corner to scale, or rotation handle to rotate.")
        .accessibilityIdentifier("paper-transform-draft")
    }
}

/// Native controls over the chosen user's actual image; gestures edit the
/// precise source-space mesh or liquify vector used by the shared kernel.
private struct WarpControlPad:View{
    let image:UIImage,width:Int,height:Int,mode:String
    @Binding var points:[GeometryPoint]
    let columns:Int,rows:Int
    @Binding var center:GeometryPoint
    @Binding var delta:GeometryPoint
    let radius:Double
    @State private var dragging:Int?
    @State private var dragStart:GeometryPoint?
    var body:some View{GeometryReader{g in
        let scale=min(Double(g.size.width)/Double(max(1,width)),Double(g.size.height)/Double(max(1,height)))
        let ox=(Double(g.size.width)-Double(width)*scale)/2,oy=(Double(g.size.height)-Double(height)*scale)/2
        ZStack{
            Color.black.opacity(0.4)
            Image(uiImage:image).resizable().frame(width:CGFloat(Double(width)*scale),height:CGFloat(Double(height)*scale))
            Canvas{context,size in
                func screen(_ point:GeometryPoint)->CGPoint{CGPoint(x:ox+point.x*scale,y:oy+point.y*scale)}
                if mode=="liquify"{
                    let c=screen(center),end=screen(center+delta),r=radius*scale
                    context.stroke(Path(ellipseIn:CGRect(x:Double(c.x)-r,y:Double(c.y)-r,width:r*2,height:r*2)),with:.color(AdvancedTheme.glyph),lineWidth:1.1)
                    var line=Path();line.move(to:c);line.addLine(to:end);context.stroke(line,with:.color(AdvancedTheme.glyph),lineWidth:2)
                }else{
                    var grid=Path()
                    if mode=="mesh",points.count==columns*rows{for row in 0..<rows{for col in 0..<columns{let index=row*columns+col;if col+1<columns{grid.move(to:screen(points[index]));grid.addLine(to:screen(points[index+1]))};if row+1<rows{grid.move(to:screen(points[index]));grid.addLine(to:screen(points[index+columns]))}}}}
                    else if points.count==4{grid.move(to:screen(points[0]));for point in points.dropFirst(){grid.addLine(to:screen(point))};grid.closeSubpath()}
                    context.stroke(grid,with:.color(AdvancedTheme.glyph),lineWidth:1.2)
                    for point in points{let s=screen(point);context.fill(Path(roundedRect:CGRect(x:s.x-4,y:s.y-4,width:8,height:8),cornerRadius:2),with:.color(AdvancedTheme.glyph))}
                }
            }
        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{event in
            guard scale>0 else{return}
            func source(_ point:CGPoint)->GeometryPoint{GeometryPoint(x:min(Double(width),max(0,(Double(point.x)-ox)/scale)),y:min(Double(height),max(0,(Double(point.y)-oy)/scale)))}
            let p=source(event.location),start=source(event.startLocation)
            if mode=="liquify"{if dragStart==nil{dragStart=start;center=start};var d=p-center;if d.length>radius{d=d*(radius/d.length)};delta=d;return}
            if dragging==nil{dragging=points.indices.min{(points[$0]-start).length<(points[$1]-start).length}}
            if let dragging,points.indices.contains(dragging){points[dragging]=p}
        }.onEnded{_ in dragging=nil;dragStart=nil})
    }}
}
