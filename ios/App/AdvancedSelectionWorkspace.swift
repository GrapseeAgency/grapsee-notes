import Foundation
import SwiftUI
import UIKit

private enum SelectionWorkspaceTab:String,CaseIterable,Identifiable {
    case selection,masking
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
}

/// Reference 05: selection and masks operate on the current editable canvas,
/// not a mock selection image. Expensive alpha preparation is off the UI thread
/// and commits only if the exact source document and selection still match.
@MainActor
struct AdvancedSelectionWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var paperMoreSelection=false
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    @State private var tab:SelectionWorkspaceTab = .selection
    @State private var feather=0.0
    @State private var expand=0.0
    @State private var message=""
    @State private var busy=false
    @State private var confirmClear=false
    private var settings:AdvancedSelectionSettings{engine.advancedSelectionSettings}
    private var raster:DrawingRasterSelection?{engine.rasterSelection}
    private var hasSelection:Bool{raster != nil || !engine.selection.isEmpty}
    private var hasMask:Bool{engine.document.activeLayer.rasterMaskBase64 != nil || !engine.document.activeLayer.mask.isEmpty}
    private let modes:[(id:String,title:String,symbol:String)]=[
        ("rectangle","Rectangle","rectangle.dashed"),("ellipse","Ellipse","circle.dashed"),
        ("freehand","Freehand","lasso"),("polygon","Polygon","pentagon"),
        ("magic","Magic Wand","wand.and.stars"),("colour-range","Colour Range","eyedropper.halffull"),
        ("subject","Subject edges","person.crop.square"),("quick","Quick Select","selection.pin.in.out")
    ]
    var body:some View{
        ZStack{
            if paper{paperSelectionPage}
            else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(85))}
                    VStack(spacing:metrics.gap){
                        AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                        if layout.bottom{quickRow}
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{inspector.frame(width:metrics.x(522))}
                }.frame(maxHeight:.infinity)
                footer
            }.padding(.horizontal,metrics.edge)
            }
            if busy{Color.black.opacity(0.25).ignoresSafeArea();ProgressView("Preparing real pixel selection…").padding(12).modifier(AdvancedPlate(radius:14)).accessibilityIdentifier("advanced-selection-busy")}
            if confirmClear{clearConfirmation}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(9).modifier(AdvancedPlate(radius:12)).padding(8).accessibilityIdentifier("advanced-selection-feedback")}.allowsHitTesting(false)}
        }.onAppear{if !engine.advancedSelectionActive{chooseMode(settings.mode)};if paper{feather=settings.feather}}
    }
    private var paperSelectionPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.selection,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,center:{
            PaperAdvancedLiveCanvas(engine:$engine,zoom:$zoom,pan:pan,showGuides:layout.guides)
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:2){
                    PaperAdvancedSegments(items:SelectionWorkspaceTab.allCases,selection:tab,title:{$0 == .selection ? "Select":"Mask"},
                        id:{"advanced-selection-tab-"+$0.rawValue},choose:{tab=$0})
                    if tab == .selection{paperSelectionControls}
                    else{
                        maskTools
                    }
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-selection-inspector")
        })
    }
    private var paperSelectionControls:some View{
        VStack(alignment:.leading,spacing:8){
            PaperAdvancedMenu(title:"Tool",items:modes.map(\.id),selection:settings.mode,
                label:{id in modes.first(where:{$0.id==id})?.title ?? id},id:"paper-selection-tool",choose:chooseMode)
            PaperAdvancedMenu(title:"Mode",items:["replace","add","subtract","intersect"],selection:settings.combine,
                label:{$0.capitalized},id:"paper-selection-mode",choose:{value in apply(engine.setAdvancedSelection(combine:value),"Selection mode could not be changed")})
            PaperAdvancedSlider(title:"Feather",value:Binding(get:{settings.feather},set:{value in
                feather=value;apply(engine.setAdvancedSelection(feather:value),"Feather could not be changed")
            }),range:0...64,step:1,scale:1,suffix:" px",id:"advanced-selection-feather")
                .accessibilityHint("Sets the edge softness of new selections")
            Toggle("Anti-alias",isOn:Binding(get:{settings.antiAlias},set:{value in apply(engine.setAdvancedSelection(antiAlias:value),"Anti-alias could not be changed")}))
                .font(GrapseePaperTypography.font(13)).tint(p.primaryFill).frame(minHeight:44)
                .accessibilityIdentifier("paper-selection-anti-alias").accessibilityHint("Sets geometric edge coverage for new selections")
            PaperAdvancedPrimary(title:"Create mask",id:"advanced-mask-create",disabled:!hasSelection || engine.document.activeLayer.locked){mask(mode:"replace")}
            DisclosureGroup(isExpanded:$paperMoreSelection){
                selectionTools
                quickRow
                if layout.bottom{footer}
            }label:{PaperCopy(value:"More selection tools",size:12.5,bold:true,color:p.secondary).frame(minHeight:44)}
                .accessibilityIdentifier("paper-selection-more")
        }
    }
    private var rail:[CanvasRailAction]{[
        CanvasRailAction(id:"brush",title:"Brush",icon:"paintbrush",action:{onPageChange(.brushLibrary)}),
        CanvasRailAction(id:"eraser",title:"Eraser",icon:"eraser",action:{_ = engine.selectTool("erase.hard")}),
        CanvasRailAction(id:"blend",title:"Blend",icon:"drop",action:{_ = engine.selectTool("blend.smudge")}),
        CanvasRailAction(id:"shapes",title:"Shapes",icon:"square.on.circle",action:{onPageChange(.shapes)}),
        CanvasRailAction(id:"text",title:"Text",icon:"textformat",action:{onPageChange(.typography)}),
        CanvasRailAction(id:"layers",title:"Layers",icon:"square.3.layers.3d",action:{onPageChange(.layers)}),
        CanvasRailAction(id:"select",title:"Select",icon:"square.dashed",selected:tab == .selection,action:{tab = .selection;chooseMode(settings.mode)}),
        CanvasRailAction(id:"mask",title:"Mask",icon:"circle.dashed",selected:tab == .masking,action:{tab = .masking}),
        CanvasRailAction(id:"colour",title:"Colour",icon:"paintpalette",action:{onPageChange(.colourStudio)})
    ]}
    private var quickRow:some View{
        HStack(spacing:4){
            AdvancedChip(title:"Select All",symbol:"square.dashed",metrics:metrics,id:"advanced-selection-select-all"){selectAllPixels()}
            AdvancedChip(title:"Inverse",symbol:"arrow.triangle.2.circlepath",metrics:metrics,id:"advanced-selection-invert-quick"){invert()}
            AdvancedChip(title:"Deselect",symbol:"xmark",metrics:metrics,id:"advanced-selection-clear-quick"){engine.clearSelection()}
            AdvancedChip(title:"Transform",symbol:"arrow.up.and.down.and.arrow.left.and.right",metrics:metrics,id:"advanced-selection-transform-quick"){transform()}
        }.padding(5).modifier(AdvancedPlate(radius:15,subtle:true))
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-selection-inspector",padding:12){
            VStack(spacing:5){
                AdvancedTitle(title:"Select & Mask",symbol:"square.dashed",metrics:metrics){
                    AdvancedIconButton(symbol:"xmark",label:"Back to Drawing Studio",id:"advanced-selection-close",metrics:metrics,action:onClose)
                }
                HStack(spacing:3){ForEach(SelectionWorkspaceTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-selection-tab-"+item.rawValue){tab=item}}}
                ScrollView(.vertical,showsIndicators:true){
                    VStack(alignment:.leading,spacing:metrics.gap){
                        if tab == .selection{selectionTools}else{maskTools}
                    }.padding(.vertical,5)
                }
            }
        }
    }
    private var selectionTools:some View{
        VStack(alignment:.leading,spacing:7){
            Text("Selection Tools").font(.system(size:metrics.font(22,floor:15),weight:.semibold,design:.serif))
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:4){
                ForEach(modes,id:\.id){item in
                    AdvancedChip(title:item.title,symbol:item.symbol,metrics:metrics,selected:settings.mode==item.id,id:"advanced-selection-mode-"+item.id){chooseMode(item.id)}
                }
            }
            Text("Subject: tap a foreground interior (local alpha and edges, not AI). Refine if needed. Quick Select uses scribble seeds. Tap the first polygon point to close.").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
            Text("Mode").font(.headline)
            HStack(spacing:2){
                ForEach(["replace","add","subtract","intersect"],id:\.self){mode in
                    AdvancedChip(title:mode.capitalized,metrics:metrics,selected:settings.combine==mode,id:"advanced-selection-combine-"+mode){
                        apply(engine.setAdvancedSelection(combine:mode),"Selection mode could not be changed")
                    }
                }
            }
            AdvancedValueSlider(title:"Tolerance",value:Binding(get:{Double(settings.tolerance)},set:{value in
                apply(engine.setAdvancedSelection(tolerance:Int(value)),"Tolerance could not be changed")
            }),bounds:0...64,step:1,metrics:metrics,id:"advanced-selection-tolerance",suffix:"")
            AdvancedRule()
            Text("Refine Selection").font(.headline)
            AdvancedValueSlider(title:"Feather",value:$feather,bounds:0...64,step:1,metrics:metrics,id:"advanced-selection-feather",suffix:"px")
            AdvancedValueSlider(title:"Expand / Contract",value:$expand,bounds:-64...64,step:1,metrics:metrics,id:"advanced-selection-expand",suffix:"px")
            AdvancedChip(title:"Refine Selected Pixels",symbol:"slider.horizontal.3",metrics:metrics,selected:true,id:"advanced-selection-refine"){refine()}.disabled(raster==nil)
            selectionStatus
            HStack(spacing:3){
                AdvancedChip(title:"Invert",symbol:"arrow.triangle.2.circlepath",metrics:metrics,id:"advanced-selection-invert"){invert()}
                AdvancedChip(title:"Clear",symbol:"xmark",metrics:metrics,id:"advanced-selection-clear"){engine.clearSelection()}
            }
            HStack(spacing:3){
                AdvancedChip(title:"Move / Scale",symbol:"arrow.up.and.down.and.arrow.left.and.right",metrics:metrics,id:"advanced-selection-transform"){transform()}.disabled(!hasSelection)
                AdvancedChip(title:"Delete",symbol:"trash",metrics:metrics,id:"advanced-selection-delete"){confirmClear=true}.disabled(!hasSelection)
            }
        }
    }
    private var selectionStatus:some View{
        VStack(alignment:.leading,spacing:2){
            if let raster{Text("Pixel selection · \(raster.width) × \(raster.height)").font(.caption)}
            else{Text("\(engine.selection.count) objects selected").font(.caption)}
            Text(engine.document.activeLayer.name).font(.caption2).foregroundStyle(AdvancedTheme.secondary)
        }.accessibilityIdentifier("advanced-selection-status")
    }
    private var maskTools:some View{
        VStack(alignment:.leading,spacing:7){
            Text("Layer Mask").font(.headline)
            HStack{Text(engine.document.activeLayer.name).font(.subheadline);Spacer();Label(hasMask ? "Mask active":"No mask",systemImage:hasMask ? "checkmark.circle.fill":"circle.dashed").font(.caption)}
            Text("Use the selected region to keep or hide pixels on the active layer. Editable artwork remains intact.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            selectionStatus
            AdvancedChip(title:"Create / Replace Mask",symbol:"circle.dashed",metrics:metrics,selected:true,id:"advanced-mask-create"){mask(mode:"replace")}.disabled(!hasSelection)
            AdvancedChip(title:"Add to Mask",symbol:"plus",metrics:metrics,id:"advanced-mask-add"){mask(mode:"add")}.disabled(raster==nil)
            AdvancedChip(title:"Subtract from Mask",symbol:"minus",metrics:metrics,id:"advanced-mask-subtract"){mask(mode:"subtract")}.disabled(raster==nil)
            AdvancedChip(title:"Intersect Mask",symbol:"square.on.circle",metrics:metrics,id:"advanced-mask-intersect"){mask(mode:"intersect")}.disabled(raster==nil)
            AdvancedRule()
            AdvancedValueSlider(title:"Feather",value:$feather,bounds:0...64,step:1,metrics:metrics,id:"advanced-mask-feather",suffix:"px")
            AdvancedValueSlider(title:"Expand / Contract",value:$expand,bounds:-64...64,step:1,metrics:metrics,id:"advanced-mask-expand",suffix:"px")
            AdvancedChip(title:"Refine Selection",symbol:"slider.horizontal.3",metrics:metrics,id:"advanced-mask-refine"){refine()}.disabled(raster==nil)
            AdvancedChip(title:"Clear Layer Mask",symbol:"trash",metrics:metrics,id:"advanced-mask-clear"){apply(engine.clearLayerMask(),"Mask could not be cleared")}.disabled(!hasMask)
            AdvancedChip(title:"Back to Selection",symbol:"square.dashed",metrics:metrics,id:"advanced-mask-selection"){tab = .selection}
        }
    }
    private var footer:some View{
        CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange){
            HStack(spacing:4){
                CanvasFooterAction(title:"Rectangle",icon:"rectangle.dashed",id:"advanced-selection-footer-rectangle",metrics:metrics,selected:settings.mode=="rectangle"){chooseMode("rectangle")}
                CanvasFooterAction(title:"Freehand",icon:"lasso",id:"advanced-selection-footer-freehand",metrics:metrics,selected:settings.mode=="freehand"){chooseMode("freehand")}
                CanvasFooterAction(title:"Magic Wand",icon:"wand.and.stars",id:"advanced-selection-footer-magic",metrics:metrics,selected:settings.mode=="magic"){chooseMode("magic")}
                CanvasFooterAction(title:"Add",icon:"plus",id:"advanced-selection-footer-add",metrics:metrics,selected:settings.combine=="add"){apply(engine.setAdvancedSelection(combine:"add"),"Selection mode could not change")}
                CanvasFooterAction(title:"Subtract",icon:"minus",id:"advanced-selection-footer-subtract",metrics:metrics,selected:settings.combine=="subtract"){apply(engine.setAdvancedSelection(combine:"subtract"),"Selection mode could not change")}
                CanvasFooterAction(title:"Feather",icon:"slider.horizontal.3",id:"advanced-selection-footer-feather",metrics:metrics){tab = .selection}
                CanvasFooterAction(title:"Mask",icon:"circle.dashed",id:"advanced-selection-footer-mask",metrics:metrics,selected:tab == .masking){tab = .masking}
                CanvasFooterAction(title:"Transform",icon:"arrow.up.and.down.and.arrow.left.and.right",id:"advanced-selection-footer-transform",metrics:metrics){transform()}
            }
        }
    }
    private var clearConfirmation:some View{
        ZStack{
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{confirmClear=false}
            VStack(spacing:9){
                Text("Remove selected artwork?").font(.headline)
                Text(raster != nil ? "The selected pixels will be hidden with an editable layer mask. Undo is available.":"The selected objects will be removed. Undo is available.").font(.caption)
                AdvancedChip(title:"Remove",symbol:"trash",metrics:metrics,selected:true,id:"advanced-selection-delete-confirm"){confirmClear=false;deleteSelected()}
                AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-selection-delete-cancel"){confirmClear=false}
            }.padding(16).frame(width:min(390,metrics.width*0.58)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)
        }
    }
    private func chooseMode(_ mode:String){
        apply(engine.setAdvancedSelection(mode:mode),"This selection mode is not available");tab = .selection
    }
    private func selectAllPixels(){
        guard engine.setAdvancedSelection(mode:"rectangle",combine:"replace",feather:0)else{toast("Selection settings unavailable");return}
        let snapshot=engine.document,options=engine.advancedSelectionSettings,prior=engine.rasterSelection;busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let result=try await Task.detached(priority:.userInitiated){try DrawingStudioRenderer.advancedSelection(document:snapshot,settings:options,points:[DrawingPoint(x:0,y:0),DrawingPoint(x:1,y:1)])}.value
                guard engine.document==snapshot,engine.rasterSelection==prior else{toast("Selection changed; try again");return}
                apply(engine.installAdvancedSelection(expected:prior,options:options,result:result),"Canvas could not be selected")
            }catch{toast((error as? LocalizedError)?.errorDescription ?? "Canvas selection failed")}
        }
    }
    private func invert(){
        guard raster != nil else{toast("Select a pixel region to invert");return}
        prepareRefinement{AdvancedSelection.invert($0)}
    }
    private func refine(){
        let radius=Int(expand),softness=Int(feather.rounded())
        prepareRefinement{current in
            guard let expanded=AdvancedSelection.expand(current,radius:radius)else{return nil}
            return AdvancedSelection.feather(expanded,radius:softness)
        }
    }
    private func prepareRefinement(_ operation:@escaping @Sendable(DrawingRasterSelection)->DrawingRasterSelection?){
        guard let current=raster else{toast("Select pixels first");return}
        let snapshot=engine.document,options=engine.advancedSelectionSettings;busy=true
        Task{@MainActor in
            defer{busy=false}
            let result=await Task.detached(priority:.userInitiated){operation(current)}.value
            guard engine.document==snapshot,engine.rasterSelection==current else{toast("Selection changed; try again");return}
            apply(engine.installAdvancedSelection(expected:current,options:options,result:result),"Selection could not be refined")
        }
    }
    private func transform(){
        guard let raster else{
            guard !engine.selection.isEmpty else{toast("Select artwork first");return}
            _=engine.selectTool("transform.move");onPageChange(.transform);return
        }
        let document=engine.document;busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let lift=try await Task.detached(priority:.userInitiated){try DrawingStudioRenderer.prepareRasterLift(document:document,selection:raster)}.value
                guard engine.document==document,engine.rasterSelection==raster else{toast("Selection changed; try again");return}
                if engine.liftRasterSelection(cutBase64:lift.cutBase64,imageBase64:lift.imageBase64,topLeft:lift.topLeft,bottomRight:lift.bottomRight){onPageChange(.transform)}else{toast(engine.lastError ?? "Selection could not be lifted")}
            }catch{toast((error as? LocalizedError)?.errorDescription ?? "Selected pixels could not be lifted")}
        }
    }
    private func deleteSelected(){
        guard let raster else{apply(engine.deleteSelection(),"Objects could not be removed");return}
        let document=engine.document;busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let mask=try await Task.detached(priority:.userInitiated){try DrawingStudioRenderer.advancedSelectionMaskPNG(raster,mode:"subtract",existingBase64:document.activeLayer.rasterMaskBase64,existingPolygon:document.activeLayer.mask)}.value
                guard engine.document==document,engine.rasterSelection==raster else{toast("Selection changed; try again");return}
                if engine.setLayerMaskFromAdvancedSelection(mask,replacePolygon:true){engine.clearSelection()}
                else{toast(engine.lastError ?? "Selected pixels could not be removed")}
            }catch{toast((error as? LocalizedError)?.errorDescription ?? "Mask preparation failed")}
        }
    }
    private func mask(mode:String){
        guard let raster else{
            guard mode=="replace" else{toast("Select pixels first");return}
            apply(engine.maskSelection(),"Selection could not make a layer mask");return
        }
        let document=engine.document;busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let mask=try await Task.detached(priority:.userInitiated){try DrawingStudioRenderer.advancedSelectionMaskPNG(raster,mode:mode,existingBase64:document.activeLayer.rasterMaskBase64,existingPolygon:document.activeLayer.mask)}.value
                guard engine.document==document,engine.rasterSelection==raster else{toast("Selection changed; try again");return}
                apply(engine.setLayerMaskFromAdvancedSelection(mask,replacePolygon:true),"Mask could not be updated")
            }catch{toast((error as? LocalizedError)?.errorDescription ?? "Mask could not be prepared")}
        }
    }
    private func apply(_ success:Bool,_ failure:String){if !success{toast(engine.lastError ?? failure)}}
    private func toast(_ text:String){message=text;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==text{message=""}}}
}
