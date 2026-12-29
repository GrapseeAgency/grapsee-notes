import Foundation
import SwiftUI
import UIKit

/// Reference 08: real physical-pixel affine operations and editable vector bend.
/// Inputs are drafts until Apply; Undo remains the document's real history.
@MainActor
struct AdvancedTransformWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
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
    @State private var warpImage:UIImage?
    @State private var warpObjectId:String?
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
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(86));modePanel.frame(width:metrics.x(205))}
                    AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics,rulers:false).frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(435))}
                }.frame(maxHeight:.infinity)
                footer
            }.padding(.horizontal,metrics.edge)
            if confirmWholeLayer{wholeLayerConfirmation}
            if warpBusy{Color.black.opacity(0.28).ignoresSafeArea();ProgressView("Deforming actual image pixels…").padding(13).modifier(AdvancedPlate(radius:13))}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(10).modifier(AdvancedPlate(radius:12)).padding(8).accessibilityIdentifier("advanced-transform-feedback")}.allowsHitTesting(false)}
        }.onAppear{_ = engine.selectTool("transform.move");syncPivot();loadWarpSource()}
            .onChange(of:engine.selection){_ in syncPivot();loadWarpSource()}
            .onChange(of:mode){_ in loadWarpSource()}
            .onChange(of:applyRequest){_ in applyDraft()}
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
                                mode=item.id;resetInputs();_ = engine.selectTool("transform.move")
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
            if let warpImage,warpWidth>0,warpHeight>0{
                Text("Edit the selected source image's real pixel coordinates. Output keeps its editable bounds.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                if mode=="mesh"{
                    HStack(spacing:4){AdvancedMenu(title:"Columns",values:Array(2...8),selected:warpColumns,label:{String($0)},onPick:{warpColumns=$0;resetWarpPoints()},metrics:metrics,id:"advanced-transform-mesh-columns");AdvancedMenu(title:"Rows",values:Array(2...8),selected:warpRows,label:{String($0)},onPick:{warpRows=$0;resetWarpPoints()},metrics:metrics,id:"advanced-transform-mesh-rows")}
                }
                WarpControlPad(image:warpImage,width:warpWidth,height:warpHeight,mode:mode,points:$warpPoints,columns:warpColumns,rows:warpRows,center:$liquifyCenter,delta:$liquifyDelta,radius:liquifyRadius).frame(height:max(105,metrics.x(176))).modifier(AdvancedPlate(radius:10,subtle:true)).accessibilityIdentifier("advanced-transform-warp-pad")
                if mode=="liquify" {
                    Text("Drag the brush centre to push actual pixels; the radius bounds the local deformation.").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
                    AdvancedValueSlider(title:"Radius",value:$liquifyRadius,bounds:1...max(24,Double(max(warpWidth,warpHeight))),step:1,metrics:metrics,id:"advanced-transform-liquify-radius",suffix:"px")
                    AdvancedValueSlider(title:"Strength",value:$liquifyStrength,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-transform-liquify-strength",displayScale:100)
                }else{
                    Text(mode=="mesh" ? "Drag grid nodes; folded cells are rejected.":"Drag the four ordered corner handles; crossing corners are rejected.").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
                }
                HStack(spacing:4){AdvancedChip(title:"Reset Warp Controls",symbol:"arrow.counterclockwise",metrics:metrics,id:"advanced-transform-warp-reset"){resetWarpPoints()};AdvancedChip(title:"Apply Warp",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-transform-warp-apply"){applyWarp()}.disabled(warpBusy)}
            }else{
                Text("Select one editable raster image (up to 2048 px per side), or lift a pixel selection first. Other artwork is untouched.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                AdvancedChip(title:"Select / Lift Pixels",symbol:"square.dashed",metrics:metrics,id:"advanced-transform-raster-select"){onPageChange(.selection)}
                AdvancedChip(title:"Import Image",symbol:"photo",metrics:metrics,id:"advanced-transform-raster-import"){onPageChange(.importExport)}
            }
        }
    }
    private func loadWarpSource(){
        guard ["distort","perspective","mesh","liquify"].contains(mode)else{return}
        let snapshot=engine.document,ids=engine.selection,modeAtStart=mode
        guard ids.count==1,let id=ids.first,let item=snapshot.activeLayer.objects.first(where:{$0.id==id && $0.kind=="image" && $0.shape != "region-cut"}),let base64=item.imageBase64 else{warpImage=nil;warpObjectId=nil;return}
        Task{@MainActor in
            do{
                let result=try await Task.detached(priority:.utility){let dimensions=try AdvancedRasterWarpMedia.dimensions(document:snapshot,objectId:id);guard let bytes=Data(base64Encoded:base64)else{throw CocoaError(.fileReadCorruptFile)};return (dimensions.width,dimensions.height,bytes)}.value
                guard engine.document==snapshot,engine.selection==ids,mode==modeAtStart else{return}
                warpWidth=result.0;warpHeight=result.1;warpImage=UIImage(data:result.2);warpObjectId=id;resetWarpPoints()
            }catch{warpImage=nil;warpObjectId=nil;toast((error as? LocalizedError)?.errorDescription ?? "Raster image unavailable")}
        }
    }
    private func resetWarpPoints(){
        let w=Double(warpWidth),h=Double(warpHeight)
        if mode=="mesh"{warpPoints=(0..<(warpRows*warpColumns)).map{index in GeometryPoint(x:w*Double(index%warpColumns)/Double(warpColumns-1),y:h*Double(index/warpColumns)/Double(warpRows-1))}}
        else{warpPoints=[.init(x:0,y:0),.init(x:w,y:0),.init(x:w,y:h),.init(x:0,y:h)]}
        liquifyCenter=GeometryPoint(x:w/2,y:h/2);liquifyDelta=GeometryPoint(x:0,y:0);liquifyRadius=max(1,min(64,w/3,h/3))
    }
    private func applyWarp(){
        guard !warpBusy,let id=warpObjectId,engine.selection==Set([id])else{toast("Select exactly one editable image");return}
        let snapshot=engine.document,selected=engine.selection,mode=mode,points=warpPoints,columns=warpColumns,rows=warpRows,center=liquifyCenter,delta=liquifyDelta,radius=liquifyRadius,strength=liquifyStrength
        warpBusy=true
        Task{@MainActor in
            defer{warpBusy=false}
            do{let result=try await Task.detached(priority:.userInitiated){try AdvancedRasterWarpMedia.prepare(document:snapshot,objectId:id,mode:mode,points:mode=="liquify" ? []:points,columns:columns,rows:rows,center:center,delta:delta,radius:radius,strength:strength)}.value
                guard engine.document==snapshot,engine.selection==selected else{toast("Artwork changed during warp; try again");return}
                if engine.commitAdvancedRasterWarp(result){toast("Actual raster warp applied. Undo is available.");loadWarpSource()}else{toast(engine.lastError ?? "Warp could not be committed")}
            }catch{toast((error as? LocalizedError)?.errorDescription ?? "Raster warp could not be applied")}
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
        if engine.transformAdvancedSelection(translation:GeometryPoint(x:dx,y:dy),scaleX:scaleX/100,scaleY:scaleY/100,rotation:angle,skewX:skewX,skewY:skewY,pivot:GeometryPoint(x:pivotX,y:pivotY)){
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
