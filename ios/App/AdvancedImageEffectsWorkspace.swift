import Foundation
import SwiftUI
import UIKit

private enum ImageStudioTab:String,CaseIterable,Identifiable{
    case adjust,effects,filters,ai
    var id:String{rawValue}
    var title:String{self == .ai ? "AI Tools":rawValue.capitalized}
}

// Shared exact existing visible and accessibility signed reading for
// the four genuine pending layer-effect fields.
private func paperEffectAdjustmentReading(_ value:Double,scale:Double)->String{
    scale==10 ? String(format:"%+.1f",value):String(format:"%+.0f",value*scale)
}

// The four genuinely native sliders retain an exact rendered owner throughout
// a drag. A same-ID return, committed stack change or route/tab reset is a
// new incarnation, not authority for an older retained native callback.
private struct PaperEffectAdjustmentSource:Equatable{
    let documentID:String
    let frameID:String
    let layerID:String
    let committed:AdvancedEffectStack?
    init(document:DrawingDocument){
        documentID=document.id;frameID=document.activeFrameId;layerID=document.activeLayerId
        committed=document.activeLayer.advancedImageEffects
    }
}
private struct PaperEffectAdjustmentOwner:Equatable{
    let source:PaperEffectAdjustmentSource
    let incarnation:UUID
    init(source:PaperEffectAdjustmentSource,incarnation:UUID=UUID()){
        self.source=source;self.incarnation=incarnation
    }
    func allows(current:Self?,actual:PaperEffectAdjustmentSource,active:Bool,adjusting:Bool,blocked:Bool)->Bool{
        active && adjusting && !blocked && current==self && actual==source
    }
}

/// Reference 13. Adjustments and filters are actual ordered, editable layer
/// effects. Preview tiles render real current artwork, not stock images.
@MainActor
struct AdvancedImageEffectsWorkspace:View{
    @Binding var engine:DrawingEngine
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.paperPreviewExitGate) private var previewExitGate
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var paperMore=false
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @Environment(\.advancedLayoutVisibility) private var layout
    @Binding var zoom:Double
    let pan:Bool
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    @State private var tab:ImageStudioTab = .adjust
    @State private var category="enhance"
    @State private var footerCategory="all"
    @State private var search=""
    @State private var draft=AdvancedEffectStack()
    @State private var paperAdjustmentOwner:PaperEffectAdjustmentOwner?
    @State private var paperAdjustmentRouteActive=false
    @State private var previewExitOwner=UUID()
    @State private var message=""
    @State private var selectedEffectIndex:Int?
    @State private var confirmRemoveLayer=false
    @State private var operation:String?
    @State private var cropX=0.0
    @State private var cropY=0.0
    @State private var cropW=100.0
    @State private var cropH=100.0
    @State private var busy=false
    @State private var operationImageId:String?
    private struct OperationPreviewRequest:Equatable,Sendable{
        let document:DrawingDocument
        let imageID:String
        let operation:String
    }
    @State private var operationGeneration=UUID()
    @State private var operationLoadTask:Task<Void,Never>?
    @State private var operationPreviewRequest:OperationPreviewRequest?
    @State private var operationPreviewLoading=false
    @State private var operationPreviewError:String?
    @State private var operationPreview:UIImage?
    @State private var operationWidth=0
    @State private var operationHeight=0
    @State private var effectCenterX=0.0
    @State private var effectCenterY=0.0
    @State private var effectRadius=24.0
    @State private var effectStrength=0.65
    // Paper numeric inputs publish real parsed values on every edit. Invalid
    // partial text remains visible and blocks Apply instead of using an older
    // numeric value while the user is still typing.
    @State private var paperOperationText:[String:String]=[:]
    @State private var paperOperationInvalid=Set<String>()
    @FocusState private var paperOperationFocus:String?
    private var editableImages:[DrawingObject]{layer.objects.filter{$0.kind=="image" && $0.shape != "region-cut" && $0.imageBase64 != nil}}
    private var document:DrawingDocument{engine.document}
    private var layer:DrawingLayer{document.activeLayer}
    private var profiles:[AdvancedImageEffectProfile]{AdvancedImageCatalog.effects}
    private var visibleProfiles:[AdvancedImageEffectProfile]{profiles.filter{(category=="all" || $0.category==category) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search))}}
    var body:some View{
        ZStack{
            if paper{paperEffectsPage}else{
            VStack(spacing:metrics.gap){
                HStack(spacing:metrics.gap){
                    if layout.left{CanvasWorkspaceRail(metrics:metrics,items:rail,onMore:onMore).frame(width:metrics.x(86));libraryPanel.frame(width:metrics.x(308))}
                    AdvancedCanvasPaper(engine:$engine,zoom:$zoom,pan:pan,metrics:metrics).frame(maxWidth:.infinity,maxHeight:.infinity)
                    if layout.right{VStack(spacing:metrics.gap){inspector.frame(maxHeight:metrics.height*0.54);layerPanel}.frame(width:metrics.x(463))}
                }.frame(maxHeight:.infinity)
                footer
            }.padding(.horizontal,metrics.edge)
            }
            if confirmRemoveLayer{deleteLayerOverlay}
            if let operation{operationOverlay(operation)}
            if busy{Color.black.opacity(0.28).ignoresSafeArea();ProgressView("Processing actual pixels…").padding(14).modifier(AdvancedPlate(radius:15))}
            if !message.isEmpty{VStack{Spacer();Text(message).padding(9).modifier(AdvancedPlate(radius:12)).padding(8).accessibilityIdentifier("advanced-effects-feedback")}.allowsHitTesting(false)}
        }.onAppear{
            paperAdjustmentRouteActive=paper
            sync();cropW=Double(document.width);cropH=Double(document.height)
            if paper{previewExitGate?.register(owner:previewExitOwner,proposal:paperExitDecision)}
        }.onDisappear{
            paperAdjustmentRouteActive=false;paperAdjustmentOwner=nil
            previewExitGate?.unregister(owner:previewExitOwner);invalidateOperationPreview()
        }
         .onChange(of:layer.id){_ in observedEffectSourceChanged()}
         .onChange(of:layer.advancedImageEffects){_ in observedEffectSourceChanged()}
         .onChange(of:document.id){_ in if paper{observedEffectSourceChanged()}}
         .onChange(of:document.activeFrameId){_ in if paper{observedEffectSourceChanged()}}
         .onChange(of:busy){_ in previewExitGate?.refresh(owner:previewExitOwner)}
    }
    private var paperEffectsPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.effects,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,center:{
            PaperBeforeAfterPreview(document:document,draft:draft)
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:0){
                    PaperAdvancedSegments(items:[ImageStudioTab.adjust,.effects],selection:tab == .adjust ? .adjust:.effects,
                        title:{$0.title},id:{"advanced-effects-tab-"+$0.rawValue},choose:chooseStudioTab)
                    if tab == .adjust{
                        paperAdjustment("Exposure",\.exposure,range:-3...3,step:0.05,scale:10,id:"exposure")
                        paperAdjustment("Contrast",\.contrast,id:"contrast")
                        paperAdjustment("Saturation",\.saturation,id:"saturation")
                        paperAdjustment("Warmth",\.temperature,id:"temperature")
                        PaperAdvancedPrimary(title:"Apply changes",id:"advanced-effects-adjust-apply",disabled:!paperEffectCanApply){commitDraft()}
                    }else{effectControls}
                    // A real standalone disclosure header retains the 52pt
                    // prior hit row. Expanded operations are native siblings,
                    // so the header ID cannot overwrite their actual IDs.
                    Button{paperMore.toggle()}label:{
                        HStack{
                            PaperCopy(value:"More image tools",size:13,bold:true,color:p.secondary)
                            Spacer(minLength:4)
                            Image(systemName:paperMore ? "chevron.down":"chevron.right")
                                .font(.system(size:12,weight:.semibold)).foregroundStyle(p.action).accessibilityHidden(true)
                        }.frame(maxWidth:.infinity,minHeight:52,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("paper-effects-more")
                        .accessibilityLabel("More image tools").accessibilityValue(paperMore ? "Expanded":"Collapsed")
                    if paperMore{
                        VStack(alignment:.leading,spacing:8){
                            paperDetailedPixelTools
                            libraryPanel.frame(minHeight:160)
                            inspector.frame(minHeight:280)
                            layerPanel
                            if layout.bottom{footer}
                        }.padding(.top,8)
                    }
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-effects-inspector")
        })
    }
    // The canonical collapsed reference remains unchanged. These are the
    // original live pixel/brush operations formerly only in the legacy rail.
    private var paperDetailedPixelTools:some View{
        VStack(alignment:.leading,spacing:5){
            AdvancedTitle(title:"Image operations",metrics:metrics){EmptyView()}.accessibilityIdentifier("paper-effects-pixel-tools")
            AdvancedChip(title:"Crop image",symbol:"crop",metrics:metrics,id:"advanced-effects-crop",minimum:44){beginOperation("crop")}.disabled(busy)
            AdvancedChip(title:"Dodge",symbol:"sun.max",metrics:metrics,id:"advanced-effects-dodge",minimum:44){beginOperation("dodge")}.disabled(busy)
            AdvancedChip(title:"Burn",symbol:"flame",metrics:metrics,id:"advanced-effects-burn",minimum:44){beginOperation("burn")}.disabled(busy)
            AdvancedChip(title:"Smudge on canvas",symbol:"scribble.variable",metrics:metrics,id:"advanced-effects-smudge",minimum:44){selectPaperDrawingTool("blend.smudge")}.disabled(busy)
            AdvancedChip(title:"Blur on canvas",symbol:"drop",metrics:metrics,id:"advanced-effects-blur",minimum:44){selectPaperDrawingTool("blend.blur")}.disabled(busy)
        }
    }
    private func selectPaperDrawingTool(_ id:String){
        protectingEffectDraft{
            if engine.selectTool(id){onClose()}
            else{toast(engine.lastError ?? "This drawing tool is unavailable.")}
        }
    }
    private func paperAdjustment(_ title:String,_ path:WritableKeyPath<AdvancedImageAdjustments,Double>,range:ClosedRange<Double> = -1...1,step:Double=0.01,scale:Double=100,id:String)->some View{
        let number=draft.adjustments[keyPath:path]
        let value=paperEffectAdjustmentReading(number,scale:scale)
        let renderedOwner=paperAdjustmentOwner
        // Four 17pt labels plus the original reserved 44pt native rows
        // leave Apply 14.7pt past the actual ordinary short inspector.
        // Extend only each slider's OWN hit area behind its noninteractive
        // label by five points. Tracks and other controls cannot overlap;
        // preserve full readable labels, roomy/large-type layout and scroll.
        let spacing:CGFloat=metrics.height<410 && dynamicTypeSize <= .large ? -5:0
        return VStack(alignment:.leading,spacing:spacing){
            HStack{PaperCopy(value:title,size:13,color:p.text);Spacer();PaperCopy(value:value,size:12.2,bold:true,color:p.action)}
                .allowsHitTesting(false).zIndex(1)
            paperNativeEffectAdjustmentSlider(value:Binding(get:{
                allowsPaperAdjustment(renderedOwner) ? draft.adjustments[keyPath:path]:number
            },set:{next in
                guard allowsPaperAdjustment(renderedOwner) else{return}
                draft.adjustments[keyPath:path]=next
            }),range:range,step:step,title:title,id:"advanced-effects-adjust-"+id,tint:UIColor(p.primaryFill),
                reading:{paperEffectAdjustmentReading($0,scale:scale)})
                .disabled(!allowsPaperAdjustment(renderedOwner))
        }
    }
    private var rail:[CanvasRailAction]{[
        .init(id:"select",title:"Select",icon:"square.dashed",action:{onPageChange(.selection)}),.init(id:"brush",title:"Brush",icon:"paintbrush",action:{onPageChange(.brushLibrary)}),.init(id:"eraser",title:"Eraser",icon:"eraser",action:{_ = engine.selectTool("erase.hard")}),.init(id:"smudge",title:"Smudge",icon:"scribble.variable",action:{useTool("blend.smudge")}),.init(id:"blur",title:"Blur",icon:"drop",action:{useTool("blend.blur")}),.init(id:"dodge",title:"Dodge",icon:"sun.max",action:{beginOperation("dodge")}),.init(id:"burn",title:"Burn",icon:"flame",action:{beginOperation("burn")}),.init(id:"effects",title:"Effects",icon:"sparkles",selected:tab == .effects,action:{chooseStudioTab(.effects)}),.init(id:"tune",title:"Tune",icon:"slider.horizontal.3",selected:tab == .adjust,action:{chooseStudioTab(.adjust)}),.init(id:"crop",title:"Crop",icon:"crop",action:{beginOperation("crop")}),.init(id:"text",title:"Text",icon:"textformat",action:{onPageChange(.typography)})
    ]}
    private var libraryPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-effects-library",padding:10){
            VStack(alignment:.leading,spacing:6){
                AdvancedTitle(title:"Effects Library",metrics:metrics){Image(systemName:"magnifyingglass").foregroundStyle(AdvancedTheme.glyph)}
                TextField("Find effect",text:$search).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-effects-search")
                ScrollView(.vertical,showsIndicators:true){VStack(spacing:5){ForEach(AdvancedImageCatalog.categories,id:\.self){item in categoryRow(item)}}}
            }
        }
    }
    private func categoryRow(_ id:String)->some View{
        let names=profiles.filter{$0.category==id}.prefix(3).map(\.name).joined(separator:" · ")
        return Button{category=id;chooseStudioTab(id=="ai-assist" ? .ai:id=="enhance" ? .adjust:.effects)}label:{HStack(spacing:7){Image(systemName:categoryIcon(id)).font(.system(size:metrics.font(31,floor:19))).foregroundStyle(AdvancedTheme.glyph).frame(width:max(30,metrics.x(54)));VStack(alignment:.leading,spacing:3){Text(pretty(id)).font(.system(size:metrics.font(20,floor:13),weight:.semibold,design:.serif));Text(names).font(.system(size:metrics.font(14,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.6)};Spacer(minLength:1);Image(systemName:"chevron.right").font(.caption)}.padding(7).frame(minHeight:metrics.hit(63)).modifier(AdvancedPlate(selected:category==id,radius:9,subtle:true)).contentShape(Rectangle())}.accessibilityIdentifier("advanced-effects-category-"+id)
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-effects-inspector",padding:10){VStack(spacing:4){HStack(spacing:2){ForEach(ImageStudioTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-effects-tab-"+item.rawValue){chooseStudioTab(item)}}};AdvancedRule();ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:6){switch tab{case .adjust:adjustControls;case .effects:effectControls;case .filters:filterControls;case .ai:aiControls}}}}}
    }
    private var adjustControls:some View{
        VStack(alignment:.leading,spacing:5){AdvancedTitle(title:"Image Adjustments",metrics:metrics){EmptyView()}
            adjust("Exposure",\.exposure,bounds:-3...3,step:0.05,scale:1,suffix:" EV",id:"exposure")
            adjust("Contrast",\.contrast,id:"contrast");adjust("Highlights",\.highlights,id:"highlights");adjust("Shadows",\.shadows,id:"shadows");adjust("Saturation",\.saturation,id:"saturation");adjust("Temperature",\.temperature,id:"temperature");adjust("Tint",\.tint,id:"tint");adjust("Clarity",\.clarity,id:"clarity");adjust("Detail",\.detail,id:"detail")
            HStack(spacing:4){AdvancedChip(title:"Apply",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-effects-adjust-apply"){commitDraft()};AdvancedChip(title:"Reset Adjustments",symbol:"arrow.counterclockwise",metrics:metrics,id:"advanced-effects-adjust-reset"){invalidatePaperAdjustmentIncarnation();draft.adjustments=AdvancedImageAdjustments();commitDraft()}}
            Text(layer.advancedImageEffects==draft ? "Applied on current layer":"Adjustments are a preview draft. Apply to keep them.").font(.caption2).foregroundStyle(AdvancedTheme.secondary)
        }
    }
    private func adjust(_ label:String,_ path:WritableKeyPath<AdvancedImageAdjustments,Double>,bounds:ClosedRange<Double> = -1...1,step:Double=0.01,scale:Double=100,suffix:String="%",id:String)->some View{
        AdvancedValueSlider(title:label,value:Binding(get:{draft.adjustments[keyPath:path]},set:{draft.adjustments[keyPath:path]=$0}),bounds:bounds,step:step,metrics:metrics,id:"advanced-effects-adjust-"+id,displayScale:scale,suffix:suffix)
    }
    private var effectControls:some View{
        VStack(alignment:.leading,spacing:6){
            AdvancedTitle(title:"\(pretty(category)) Effects",metrics:metrics){Text("\(visibleProfiles.count)").font(.caption)}
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:4){ForEach(visibleProfiles,id:\.id){profile in AdvancedChip(title:profile.name,symbol:categoryIcon(profile.category),metrics:metrics,selected:draft.effects.contains{$0.effectId==profile.id},id:"advanced-effects-add-"+profile.id){addEffect(profile.id)}}}
            AdvancedRule();AdvancedTitle(title:"Applied order",metrics:metrics){Text("\(draft.effects.count)").font(.caption)}
            ForEach(draft.effects.indices,id:\.self){index in effectRow(index)}
            if draft.effects.isEmpty{Text("No effect layers in this stack").font(.caption).foregroundStyle(AdvancedTheme.secondary)}
            AdvancedChip(title:"Apply Effect Stack",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-effects-stack-apply"){commitDraft()}
            AdvancedChip(title:"Remove Effects",symbol:"xmark",metrics:metrics,id:"advanced-effects-stack-clear"){draft.effects=[];commitDraft()}
        }
    }
    private func effectRow(_ index:Int)->some View{
        let effect=draft.effects[index]
        return VStack(spacing:4){HStack(spacing:3){Text(AdvancedImageCatalog.effect(effect.effectId)?.name ?? pretty(effect.effectId)).font(.caption);Spacer(minLength:1);AdvancedIconButton(symbol:"arrow.up",label:"Move effect earlier",id:"advanced-effects-order-up-\(index)",metrics:metrics,disabled:index==0){if draft.effects.indices.contains(index-1){draft.effects.swapAt(index,index-1)}};AdvancedIconButton(symbol:"arrow.down",label:"Move effect later",id:"advanced-effects-order-down-\(index)",metrics:metrics,disabled:index+1>=draft.effects.count){if draft.effects.indices.contains(index+1){draft.effects.swapAt(index,index+1)}};AdvancedIconButton(symbol:"trash",label:"Remove effect",id:"advanced-effects-remove-\(index)",metrics:metrics){if draft.effects.indices.contains(index){draft.effects.remove(at:index)}}};AdvancedValueSlider(title:"Amount",value:Binding(get:{draft.effects.indices.contains(index) ? draft.effects[index].amount:0},set:{value in if draft.effects.indices.contains(index){draft.effects[index].amount=value}}),bounds:0...1,step:0.01,metrics:metrics,id:"advanced-effects-amount-\(index)",displayScale:100);if effect.effectId=="manga-screentone"{screenToneRow(index)}}.padding(5).modifier(AdvancedPlate(radius:8,subtle:true))
    }
    private func toneBinding<T>(_ i:Int,_ key:WritableKeyPath<AdvancedScreenTone,T>) -> Binding<T> {
        Binding(get:{
            guard draft.effects.indices.contains(i),draft.effects[i].effectId=="manga-screentone" else{return AdvancedScreenTone()[keyPath:key]}
            return (draft.effects[i].screenTone ?? AdvancedScreenTone())[keyPath:key]
        },set:{value in
            guard draft.effects.indices.contains(i),draft.effects[i].effectId=="manga-screentone" else{return}
            var settings=draft.effects[i].screenTone ?? AdvancedScreenTone();settings[keyPath:key]=value
            if settings.isValid {draft.effects[i].screenTone=settings}
        })
    }
    private func toneColour(_ title:String,_ colour:Binding<String>,id:String)->some View {
        ColorPicker(title,selection:Binding(get:{AdvancedTheme.colour(colour.wrappedValue)},set:{newValue in
            var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
            let ui=UIColor(newValue)
            if ui.getRed(&r,green:&g,blue:&b,alpha:&a) {
                let clamped:(CGFloat)->Int={max(0,min(255,Int(($0*255).rounded())))}
                if let hex=AdvancedColourMath.fromRGB(red:clamped(r),green:clamped(g),blue:clamped(b)) {colour.wrappedValue=hex}
            }
        }),supportsOpacity:false).font(.caption).accessibilityIdentifier(id)
    }
    private func screenToneRow(_ i:Int)->some View {
        let pattern=toneBinding(i,\.pattern)
        return VStack(alignment:.leading,spacing:6) {
            Text("Manga screen").font(.caption.bold())
            AdvancedMenu(title:"Pattern",values:["dots","lines","cross"],selected:pattern.wrappedValue,label:{$0.capitalized},onPick:{pattern.wrappedValue=$0},metrics:metrics,id:"advanced-tone-pattern-\(i)")
            AdvancedValueSlider(title:"Spacing",value:toneBinding(i,\.period),bounds:2...96,step:0.25,metrics:metrics,id:"advanced-tone-period-\(i)",suffix:" px",stacked:true)
            AdvancedValueSlider(title:"Angle",value:toneBinding(i,\.angle),bounds:-180...180,step:1,metrics:metrics,id:"advanced-tone-angle-\(i)",suffix:"°",stacked:true)
            toneColour("Screen ink",toneBinding(i,\.ink),id:"advanced-tone-ink-\(i)")
            toneColour("Paper colour",toneBinding(i,\.paper),id:"advanced-tone-paper-\(i)")
            AdvancedToggle(title:"Preserve dark line art",value:toneBinding(i,\.preserveInk),metrics:metrics,id:"advanced-tone-preserve-\(i)")
            Text("Spacing is measured in the original artwork’s pixels. Apply to the active layer; Undo restores it.").font(.caption2)
        }
    }

    private var filterControls:some View{
        VStack(alignment:.leading,spacing:6){AdvancedTitle(title:"Filters",metrics:metrics){EmptyView()};LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:4){ForEach(["original","vivid","cinematic","warm","moody","pastel"],id:\.self){id in filterTile(id)}};Text("Each preview renders the current drawing. Filters remain reversible layer settings.").font(.caption).foregroundStyle(AdvancedTheme.secondary)}
    }
    private var aiControls:some View{
        VStack(alignment:.leading,spacing:6){AdvancedTitle(title:"Offline Tools",metrics:metrics){EmptyView()};Text("Learned Restore uses the existing on-device denoise model trained on synthetic illustrations. Upscale and Remove are deterministic pixel algorithms, not generative AI.").font(.caption).foregroundStyle(AdvancedTheme.secondary);AdvancedChip(title:"Learned Denoise Restore",symbol:"sparkles",metrics:metrics,id:"advanced-effects-learned-restore"){addEffect("restore-learned");chooseStudioTab(.effects);category="ai-assist"};AdvancedChip(title:"Upscale 2×",symbol:"arrow.up.left.and.arrow.down.right",metrics:metrics,id:"advanced-effects-upscale"){beginOperation("upscale")};AdvancedChip(title:"Remove Selected Region",symbol:"eraser",metrics:metrics,id:"advanced-effects-remove-selected"){beginOperation("remove")};AdvancedChip(title:"Select area",symbol:"square.dashed",metrics:metrics,id:"advanced-effects-select-area"){onPageChange(.selection)}}
    }
    private var layerPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-effects-layer-panel",padding:10){VStack(spacing:5){HStack{Text("Layers").font(.headline);Spacer();AdvancedIconButton(symbol:"plus",label:"Add layer",id:"advanced-effects-layer-add",metrics:metrics){protectingEffectDraft{if engine.addLayer(){if paper{observedEffectSourceChanged()}}else{toast(engine.lastError ?? "Layer limit reached")}}};AdvancedIconButton(symbol:"doc.on.doc",label:"Duplicate layer",id:"advanced-effects-layer-duplicate",metrics:metrics){protectingEffectDraft{if engine.duplicateLayer(){if paper{observedEffectSourceChanged()}}else{toast(engine.lastError ?? "Layer could not be duplicated")}}};AdvancedIconButton(symbol:"trash",label:"Delete layer",id:"advanced-effects-layer-delete",metrics:metrics,disabled:document.activeFrame.layers.count<=1 || layer.locked){protectingEffectDraft{invalidatePaperAdjustmentIncarnation();confirmRemoveLayer=true}};AdvancedIconButton(symbol:"ellipsis",label:"More layer controls",id:"advanced-effects-layer-more",metrics:metrics){onPageChange(.layers)}};AdvancedRule();ScrollView(.vertical,showsIndicators:true){VStack(spacing:4){ForEach(Array(document.activeFrame.layers.reversed())){item in layerRow(item)}}}}}
    }
    private func layerRow(_ item:DrawingLayer)->some View{
        HStack(spacing:4){Button{if !engine.setLayer(item.id,visible:!item.visible){toast("Visibility unavailable")}}label:{Image(systemName:item.visible ? "eye":"eye.slash").foregroundStyle(AdvancedTheme.glyph).frame(width:24,height:32)}.accessibilityIdentifier("advanced-effects-layer-visible-"+item.id);Button{if !paper || item.id != layer.id{protectingEffectDraft{if engine.selectLayer(item.id){if paper{observedEffectSourceChanged()}}else{toast("Layer unavailable")}}}}label:{HStack{AdvancedLayerThumbnail(document:document,layer:item).frame(width:max(32,metrics.x(61)),height:35);Text(item.name).font(.caption).lineLimit(1);Spacer(minLength:2);if item.locked{Image(systemName:"lock.fill")}}}.accessibilityIdentifier("advanced-effects-layer-"+item.id);AdvancedMenu(title:"",values:["normal","multiply","screen","overlay","darken","lighten"],selected:item.blendMode,label:{$0.capitalized},onPick:{mode in if !engine.setLayer(item.id,blendMode:mode){toast("Blend unavailable")}},metrics:metrics,id:"advanced-effects-layer-blend-"+item.id).frame(width:max(60,metrics.x(117)));Text("\(Int((item.opacity*100).rounded()))%").font(.caption2)}.padding(4).modifier(AdvancedPlate(selected:layer.id==item.id,radius:8,subtle:true))
    }
    private var footer:some View{
        CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange){HStack(spacing:3){ForEach(["all","light","colour","film","texture","artistic","nature","frame"],id:\.self){item in CanvasFooterAction(title:pretty(item),icon:categoryIcon(item),id:"advanced-effects-footer-"+item,metrics:metrics,selected:footerCategory==item){footerCategory=item;category=footerMapping(item);chooseStudioTab(item=="all" || item=="colour" ? .filters:.effects)}};Rectangle().fill(AdvancedTheme.border).frame(width:0.6,height:metrics.x(49));ForEach(["original","vivid","cinematic","warm","moody","pastel"],id:\.self){id in filterTile(id).frame(width:max(54,metrics.x(92)))}}}
    }
    private func filterTile(_ id:String)->some View{
        Button{protectingEffectDraft{invalidatePaperAdjustmentIncarnation();draft=AdvancedEffectStack();if id != "original"{draft.effects=[AdvancedImageEffect(effectId:id)]};commitDraft()}}label:{VStack(spacing:2){FilterPreview(document:document,effectId:id).frame(height:max(36,metrics.x(57))).modifier(AdvancedPlate(selected:id=="original" ? layer.advancedImageEffects==nil:layer.advancedImageEffects?.effects.contains{$0.effectId==id}==true,radius:7));Text(pretty(id)).font(.system(size:metrics.font(15,floor:10),design:.serif)).lineLimit(1)}.padding(3)}.accessibilityIdentifier("advanced-effects-filter-"+id)
    }
    private var deleteLayerOverlay:some View{ZStack{Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{confirmRemoveLayer=false};VStack(spacing:8){Text("Delete active layer?").font(.headline);Text("Its artwork and effects will be removed. Undo is available.").font(.caption);AdvancedChip(title:"Delete Layer",symbol:"trash",metrics:metrics,selected:true,id:"advanced-effects-layer-delete-confirm"){confirmRemoveLayer=false;if engine.removeLayer(layer.id){if paper{observedEffectSourceChanged()}}else{toast(engine.lastError ?? "Layer could not be deleted")}};AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-effects-layer-delete-cancel"){confirmRemoveLayer=false}}.padding(16).frame(width:min(390,metrics.width*0.58)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private func operationOverlay(_ value:String)->some View{
        ZStack{
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{requestCloseOperation()}
            VStack(alignment:.leading,spacing:8){
                HStack{Text(operationTitle(value)).font(.headline);Spacer();AdvancedIconButton(symbol:"xmark",label:"Close operation",id:"advanced-effects-operation-close",metrics:metrics,disabled:busy){requestCloseOperation()}}
                ScrollView{VStack(alignment:.leading,spacing:7){
                    Text("Choose an actual source image. Other editable artwork remains unchanged. Each pixel operation is one undoable edit.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                    if !editableImages.isEmpty{
                        AdvancedMenu(title:"Image",values:editableImages.map(\.id),selected:operationImageId ?? editableImages[0].id,label:{operationSourceName($0)},onPick:{guard !busy else{return};operationImageId=$0;loadOperationImage()},metrics:metrics,id:"advanced-effects-operation-image").disabled(busy)
                    }
                    if let image=currentOperationPreview{
                        ImageOperationPad(image:image,width:operationWidth,height:operationHeight,centerX:operationCenterBinding($effectCenterX,id:"advanced-image-local-x"),centerY:operationCenterBinding($effectCenterY,id:"advanced-image-local-y"),radius:effectRadius,interactive:value=="dodge" || value=="burn").frame(height:max(80,metrics.x(138))).modifier(AdvancedPlate(radius:9,subtle:true))
                            .accessibilityElement(children:.ignore).accessibilityLabel("Selected image preview")
                            .accessibilityValue(operationPreviewDescription)
                            .accessibilityIdentifier("advanced-effects-operation-preview")
                        Text("Source: \(operationWidth) × \(operationHeight) px").font(.caption)
                            .accessibilityIdentifier("advanced-effects-operation-source-dimensions")
                        if paper && paperOperationFocus != nil{
                            HStack{Spacer();Button("Done",action:dismissPaperOperationKeyboard)
                                .font(GrapseePaperTypography.font(13,bold:true)).foregroundStyle(p.action)
                                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                                .accessibilityIdentifier("paper-effects-operation-keyboard-done")}
                        }
                        if value=="crop"{HStack{field("X",$cropX,id:"advanced-image-crop-x");field("Y",$cropY,id:"advanced-image-crop-y")};HStack{field("Width",$cropW,id:"advanced-image-crop-width");field("Height",$cropH,id:"advanced-image-crop-height")}}
                        if value=="dodge" || value=="burn"{HStack{field("Centre X",$effectCenterX,id:"advanced-image-local-x");field("Centre Y",$effectCenterY,id:"advanced-image-local-y")};AdvancedValueSlider(title:"Radius",value:$effectRadius,bounds:1...max(24,Double(max(operationWidth,operationHeight))),step:1,metrics:metrics,id:"advanced-image-local-radius",suffix:"px");AdvancedValueSlider(title:"Strength",value:$effectStrength,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-image-local-strength",displayScale:100)}
                        if value=="upscale"{Text("Output: \(operationWidth*2) × \(operationHeight*2) actual pixels; interpolation does not invent scene detail.").font(.caption2)}
                        if value=="remove"{Text(engine.rasterSelection==nil ? "Select a real pixel region first.":"Selected area will be repaired using the deterministic local algorithm, not generative AI.").font(.caption)}
                    }else{operationPreviewStatus}
                    if currentOperationRequest != nil{
                        if paper && !paperOperationInvalid.isEmpty{
                            PaperCopy(value:"Complete the current numeric fields before applying.",size:12,color:p.destructive)
                                .accessibilityIdentifier("paper-effects-operation-number-error")
                        }
                        AdvancedChip(title:"Apply "+operationTitle(value),symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-effects-operation-apply"){performImageOperation(value)}
                            .disabled(busy || currentOperationPreview==nil || (paper && !paperOperationInvalid.isEmpty) || (value=="remove" && engine.rasterSelection==nil))
                    }
                    AdvancedChip(title:"Choose selection",symbol:"square.dashed",metrics:metrics,id:"advanced-effects-operation-select"){leaveOperation(for:.selection)}.disabled(busy)
                    AdvancedChip(title:"Import image",symbol:"photo",metrics:metrics,id:"advanced-effects-operation-import"){leaveOperation(for:.importExport)}.disabled(busy)
                }}
            }.padding(16).frame(width:min(460,metrics.width*0.62),height:min(450,metrics.height*0.82)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)
        }
    }
    private func operationTitle(_ value:String)->String{switch value{case "crop":return "Crop";case "upscale":return "Upscale 2×";case "remove":return "Remove selected region";case "dodge":return "Dodge";case "burn":return "Burn";default:return "Restore"}}
    private func operationSourceName(_ id:String)->String{
        guard let image=editableImages.first(where:{$0.id==id}) else{return "Image"}
        return image.advancedAssetName ?? "Image "+String(id.prefix(8))
    }
    private var operationPreviewDescription:String{
        guard let request=currentOperationRequest,currentOperationPreview != nil else{return "Image not decoded"}
        return operationSourceName(request.imageID)+" · \(operationWidth) × \(operationHeight) px"
    }
    private var currentOperationRequest:OperationPreviewRequest?{
        guard let value=operation,let id=operationImageId,editableImages.contains(where:{$0.id==id}) else{return nil}
        return .init(document:document,imageID:id,operation:value)
    }
    private var currentOperationPreview:UIImage?{
        guard !operationPreviewLoading,let current=currentOperationRequest,operationPreviewRequest==current else{return nil}
        return operationPreview
    }
    @ViewBuilder private var operationPreviewStatus:some View{
        if let current=currentOperationRequest{
            if operationPreviewLoading && operationPreviewRequest==current{
                ProgressView("Decoding selected image…").accessibilityIdentifier("advanced-effects-operation-loading")
            }else{
                Text(operationPreviewRequest==current ? (operationPreviewError ?? "The selected image could not be decoded."):"The source image changed. Reload the current image before applying an operation.")
                    .font(.caption).foregroundStyle(AdvancedTheme.secondary).accessibilityIdentifier("advanced-effects-operation-error")
                AdvancedChip(title:"Reload selected image",symbol:"arrow.clockwise",metrics:metrics,id:"advanced-effects-operation-reload"){loadOperationImage()}.disabled(busy)
            }
        }else{
            Text("Select or import a supported raster image on this layer.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
        }
    }
    private func invalidateOperationPreview(){
        operationLoadTask?.cancel();operationLoadTask=nil;operationGeneration=UUID()
        operationPreviewRequest=nil;operationPreviewLoading=false;operationPreviewError=nil;operationPreview=nil
        operationWidth=0;operationHeight=0
        paperOperationText=[:];paperOperationInvalid=[];paperOperationFocus=nil
    }
    private func clearOperation(){invalidateOperationPreview();operation=nil;operationImageId=nil}
    private func requestCloseOperation(){guard !busy else{return};dismissPaperOperationKeyboard();clearOperation()}
    private func leaveOperation(for destination:AdvancedDrawingPage){
        guard !busy else{return}
        protectingEffectDraft{dismissPaperOperationKeyboard();clearOperation();onPageChange(destination)}
    }
    private func beginOperation(_ value:String){
        guard !busy else{return}
        invalidatePaperAdjustmentIncarnation()
        operation=value;operationImageId=editableImages.first(where:{engine.selection.contains($0.id)})?.id ?? editableImages.last?.id
        loadOperationImage()
    }
    private func loadOperationImage(){
        guard !busy else{return}
        dismissPaperOperationKeyboard();invalidateOperationPreview()
        guard let request=currentOperationRequest else{return}
        let generation=operationGeneration
        operationPreviewRequest=request;operationPreviewLoading=true
        let worker:Task<(Int,Int,CGImage),Error> = Task.detached(priority:.utility){
            try Task.checkCancellation()
            let preview=try AdvancedImageMedia.operationPreview(document:request.document,objectId:request.imageID,operation:request.operation)
            try Task.checkCancellation()
            return (preview.width,preview.height,preview.image)
        }
        operationLoadTask=Task{@MainActor in
            do{
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                guard !Task.isCancelled,operationGeneration==generation,currentOperationRequest==request,operationPreviewRequest==request else{return}
                let decoded=result.2
                guard decoded.width==result.0,decoded.height==result.1 else{throw CocoaError(.fileReadCorruptFile)}
                // Pixel operations use raw image coordinates, not EXIF display
                // rotation. Display the actual pixels already decoded off-main.
                operationWidth=result.0;operationHeight=result.1;operationPreview=UIImage(cgImage:decoded)
                cropX=0;cropY=0;cropW=Double(result.0);cropH=Double(result.1)
                effectCenterX=Double(result.0)/2;effectCenterY=Double(result.1)/2
                effectRadius=max(1,min(64,Double(min(result.0,result.1))/3))
                operationPreviewLoading=false;operationLoadTask=nil
            }catch is CancellationError{return}
            catch{
                guard !Task.isCancelled,operationGeneration==generation,currentOperationRequest==request,operationPreviewRequest==request else{return}
                operationPreview=nil;operationPreviewLoading=false;operationLoadTask=nil
                operationPreviewError=(error as? LocalizedError)?.errorDescription ?? "The selected image could not be decoded."
            }
        }
    }
    private func performImageOperation(_ value:String){
        guard !busy,let request=currentOperationRequest,request.operation==value,currentOperationPreview != nil,
            !paper || paperOperationInvalid.isEmpty else{return}
        dismissPaperOperationKeyboard()
        let snapshot=request.document,id=request.imageID,selection=engine.rasterSelection,generation=operationGeneration
        let rect=GeometryRect(x:cropX,y:cropY,width:cropW,height:cropH),center=GeometryPoint(x:effectCenterX,y:effectCenterY),radius=effectRadius,strength=effectStrength
        busy=true
        Task{@MainActor in defer{busy=false};do{
            let result=try await Task.detached(priority:.userInitiated){try AdvancedImageMedia.prepare(document:snapshot,objectId:id,operation:value,cropRect:value=="crop" ? rect:nil,selection:selection,center:center,radius:radius,strength:strength)}.value
            guard operationGeneration==generation,currentOperationRequest==request,operationPreviewRequest==request,
                document==snapshot,engine.rasterSelection==selection,operationImageId==id else{
                toast("Artwork, operation or selection changed; the pixels were not applied.");return
            }
            if engine.commitAdvancedImageOperation(result){clearOperation();toast("Actual image operation applied. Undo is available.")}
            else{toast(engine.lastError ?? "Image operation could not be committed")}
        }catch{if operationGeneration==generation{toast((error as? LocalizedError)?.errorDescription ?? "Image operation could not be applied")}}}
    }
    private func dismissPaperOperationKeyboard(){
        guard paper else{return}
        paperOperationFocus=nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
    }
    private func parsedOperationNumber(_ raw:String)->Double?{
        let decimal=Locale.current.decimalSeparator ?? "."
        var normalized=""
        for character in raw.trimmingCharacters(in:.whitespacesAndNewlines){
            if let digit=character.wholeNumberValue,(0...9).contains(digit){normalized.append(String(digit))}
            else if character=="." || String(character)==decimal{normalized.append(".")}
            else if character=="-" || character=="−"{normalized.append("-")}
            else if character=="+"{normalized.append("+")}
            else{return nil}
        }
        guard let value=Double(normalized),value.isFinite else{return nil}
        return value
    }
    private func operationNumberText(_ value:Double)->String{
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
    }
    private func operationCenterBinding(_ value:Binding<Double>,id:String)->Binding<Double>{
        guard paper else{return value}
        return Binding(get:{value.wrappedValue},set:{new in
            value.wrappedValue=new;paperOperationText.removeValue(forKey:id);paperOperationInvalid.remove(id)
        })
    }
    @ViewBuilder private func field(_ title:String,_ value:Binding<Double>,id:String)->some View{
        if paper{
            let editing=Binding<String>(get:{paperOperationText[id] ?? operationNumberText(value.wrappedValue)},set:{new in
                guard new.count<=24 else{return}
                paperOperationText[id]=new
                if let parsed=parsedOperationNumber(new){value.wrappedValue=parsed;paperOperationInvalid.remove(id)}
                else{paperOperationInvalid.insert(id)}
            })
            HStack(spacing:3){
                PaperCopy(value:title,size:12,color:p.text)
                TextField(title,text:editing).keyboardType(.numbersAndPunctuation)
                    .font(GrapseePaperTypography.font(13,bold:true)).multilineTextAlignment(.trailing)
                    .focused($paperOperationFocus,equals:id)
                    .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    .accessibilityLabel(title).accessibilityIdentifier(id)
            }.padding(.horizontal,5).background(p.fill,in:RoundedRectangle(cornerRadius:8))
        }else{
            HStack{Text(title).font(.caption);TextField(title,value:value,format:.number.precision(.fractionLength(0...1))).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier(id)}.padding(5).modifier(AdvancedPlate(radius:8,subtle:true))
        }
    }
    private var paperEffectCanApply:Bool{
        guard !busy, !AdvancedLayerTree.locked(layer,frame:document.activeFrame),
            AdvancedLayerTree.visible(layer,frame:document.activeFrame),draft.isValid else{return false}
        return draft.isIdentity || AdvancedEffectLimits.allows(document.width,document.height,draft)
    }
    private func protectingEffectDraft(_ action:@escaping()->Void){
        if paper,let previewExitGate{previewExitGate.request(action)}else{action()}
    }
    private func paperExitDecision()->PaperPreviewExitDecision?{
        guard paper else{return nil}
        if busy{
            return .init(title:"Finishing image operation",message:"The actual selected-image pixel operation is processing. Wait for it to finish or fail before leaving this workspace.",canApply:false,canDiscard:false,apply:{false},discard:{false})
        }
        guard draft != (layer.advancedImageEffects ?? AdvancedEffectStack()) else{return nil}
        let capturedDocument=document,capturedDraft=draft
        return .init(title:"Keep image adjustments?",message:"The changes to the current layer are a preview until applied.",canApply:paperEffectCanApply,apply:{
            guard document==capturedDocument,draft==capturedDraft,paperEffectCanApply else{toast("The layer or its proposed effects changed. Review the current artwork.");return false}
            return commitDraft()
        },discard:{
            guard document==capturedDocument,draft==capturedDraft,!busy else{toast("The layer or its proposed effects changed. Review the current artwork.");return false}
            sync();return true
        },afterAction:{
            guard paper,document.id==capturedDocument.id else{return}
            sync()
        })
    }
    private var paperEffectAdjustmentSource:PaperEffectAdjustmentSource{.init(document:document)}
    private func allowsPaperAdjustment(_ rendered:PaperEffectAdjustmentOwner?)->Bool{
        guard let rendered else{return false}
        return rendered.allows(current:paperAdjustmentOwner,actual:paperEffectAdjustmentSource,
            active:paper && paperAdjustmentRouteActive,adjusting:tab == .adjust,
            blocked:busy || operation != nil || confirmRemoveLayer || previewExitGate?.hasPending == true)
    }
    private func invalidatePaperAdjustmentIncarnation(){
        guard paper,let owner=paperAdjustmentOwner else{return}
        // Tab, modal and pending reset transitions invalidate the rendered
        // native owner synchronously without discarding any existing draft.
        paperAdjustmentOwner = .init(source:owner.source)
    }
    private func chooseStudioTab(_ next:ImageStudioTab){
        if tab != next{invalidatePaperAdjustmentIncarnation()}
        tab=next
    }
    private func observedEffectSourceChanged(){
        // A successful real layer selection already synchronizes immediately.
        // Avoid a second reset once SwiftUI observes that same source.
        if !paper || paperAdjustmentOwner?.source != paperEffectAdjustmentSource{sync()}
    }
    private func sync(){
        if paper{paperAdjustmentOwner = .init(source:paperEffectAdjustmentSource)}
        draft=layer.advancedImageEffects ?? AdvancedEffectStack()
    }
    private func addEffect(_ id:String){guard draft.effects.count<12,AdvancedImageCatalog.effect(id) != nil else{toast("Stack limit reached or effect unavailable");return};draft.effects.append(AdvancedImageEffect(effectId:id));toast("Effect added to draft; Apply to keep it")}
    @discardableResult private func commitDraft()->Bool{
        if paper && !paperEffectCanApply{toast("Show and unlock the active layer, and use effects supported by the canvas size.");return false}
        if engine.setAdvancedImageEffects(draft.isIdentity ? nil:draft){
            if paper{sync()}
            toast("Effect stack applied. Undo is available.");return true
        }
        toast(engine.lastError ?? "Effect stack could not be applied");return false
    }
    private func useTool(_ id:String){if !engine.selectTool(id){toast("This tool is not supported by the actual drawing engine")}}
    private func footerMapping(_ id:String)->String{switch id{case "light":return "lighting";case "colour":return "colour-grade";case "film":return "vintage";case "texture":return "artistic";default:return id}}
    private func categoryIcon(_ id:String)->String{switch id{case "enhance":return "leaf";case "colour-grade","colour":return "paintpalette";case "artistic":return "paintbrush";case "lighting","light":return "sun.max";case "atmosphere":return "cloud";case "vintage","film":return "camera";case "creative","ai-assist":return "sparkles";case "frame":return "square.inset.filled";case "texture":return "square.grid.3x3";case "nature":return "leaf";default:return "square.grid.2x2"}}
    private func pretty(_ value:String)->String{value.replacingOccurrences(of:"-",with:" ").capitalized}
    private func toast(_ value:String){message=value;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==value{message=""}}}
}

/// Actual bounded rendering of the current document with a temporary filter
/// copy. All user layer objects remain untouched until Apply.
@MainActor private struct FilterPreview:View{
    let document:DrawingDocument,effectId:String
    @State private var image:UIImage?
    @State private var failed=false
    private static let cache:NSCache<NSString,UIImage>={let c=NSCache<NSString,UIImage>();c.countLimit=36;return c}()
    private var key:PreviewKey{PreviewKey(document:document,effectId:effectId)}
    var body:some View{ZStack{AdvancedTheme.colour(document.background);if let image{Image(uiImage:image).resizable().scaledToFill()}else if failed{Image(systemName:"photo").foregroundStyle(AdvancedTheme.secondary)}}.clipped().clipShape(RoundedRectangle(cornerRadius:6)).task(id:key){
        let snapshot=document,id=effectId
        let data=try? await Task.detached(priority:.utility){
            var copy=DrawingEngine(document:snapshot);let stack=id=="original" ? nil:AdvancedEffectStack(effects:[AdvancedImageEffect(effectId:id)])
            guard copy.setAdvancedImageEffects(stack)else{return nil as Data?}
            return try DrawingStudioRenderer.framePreviewData(document:copy.document,frameId:copy.document.activeFrameId,maximumSide:160)
        }.value
        guard !Task.isCancelled else{return};image=data.flatMap{UIImage(data:$0)};failed=image==nil
    }.accessibilityHidden(true)}
    private struct PreviewKey:Equatable{let document:DrawingDocument,effectId:String}
}

private struct ImageOperationPad:View{
    let image:UIImage,width:Int,height:Int
    @Binding var centerX:Double
    @Binding var centerY:Double
    let radius:Double,interactive:Bool
    var body:some View{GeometryReader{g in
        let scale=min(Double(g.size.width)/Double(max(1,width)),Double(g.size.height)/Double(max(1,height))),ox=(Double(g.size.width)-Double(width)*scale)/2,oy=(Double(g.size.height)-Double(height)*scale)/2
        ZStack{Color.black.opacity(0.38);Image(uiImage:image).resizable().frame(width:CGFloat(Double(width)*scale),height:CGFloat(Double(height)*scale));if interactive{Canvas{context,size in let r=radius*scale;context.stroke(Path(ellipseIn:CGRect(x:ox+centerX*scale-r,y:oy+centerY*scale-r,width:2*r,height:2*r)),with:.color(AdvancedTheme.glyph),lineWidth:1.4)}}}.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{event in guard interactive,scale>0 else{return};centerX=min(Double(width),max(0,(Double(event.location.x)-ox)/scale));centerY=min(Double(height),max(0,(Double(event.location.y)-oy)/scale))})
    }}
}

/// Render both previews from the exact same frame and source artwork. The
/// candidate changes only the selected layer effect stack; never user bytes.
@MainActor
private struct PaperBeforeAfterPreview:View{
    let document:DrawingDocument
    let draft:AdvancedEffectStack
    @Environment(\.colorScheme) private var scheme
    @State private var original:UIImage?
    @State private var edited:UIImage?
    @State private var divider=0.5
    @State private var failed=false
    @State private var displayed:Key?
    @State private var renderGeneration=UUID()
    private struct Key:Equatable,Sendable{let doc:DrawingDocument;let draft:AdvancedEffectStack}
    private var key:Key{.init(doc:document,draft:draft)}
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        GeometryReader{geo in
            let aspect=CGFloat(document.width)/CGFloat(max(1,document.height))
            let width=min(max(1,geo.size.width-28),max(1,geo.size.height-12)*aspect)
            let height=width/max(0.01,aspect)
            ZStack{
                p.surface
                if displayed==key,let original,let edited{
                    Image(uiImage:edited).resizable().scaledToFit()
                    Image(uiImage:original).resizable().scaledToFit()
                        .mask(alignment:.leading){Rectangle().frame(width:width*divider)}
                    HStack{tag("Original");Spacer();tag("Edited")}.padding(12).frame(maxHeight:.infinity,alignment:.top).allowsHitTesting(false)
                    Rectangle().fill(Color.white).frame(width:1.4).position(x:width*divider,y:height/2).allowsHitTesting(false)
                    GrapseePaperIcon(name:"ChevronsLeftRight",size:15,color:p.text)
                        .frame(width:30,height:30).background(p.surface,in:Circle())
                        .frame(width:44,height:44).contentShape(Rectangle())
                        .position(x:width*divider,y:height/2)
                        .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("paper-effect-preview")).onChanged{value in
                            divider=max(0,min(1,value.location.x/max(1,width)))
                        })
                        .accessibilityLabel("Before and after split").accessibilityValue("\(Int(divider*100)) percent original")
                        .accessibilityAdjustableAction{direction in divider=max(0,min(1,divider+(direction == .increment ? 0.1:-0.1)))}
                        .accessibilityIdentifier("paper-effects-compare-divider")
                }else if failed && displayed==key{
                    PaperCopy(value:"The current artwork could not be rendered.",size:13,color:p.secondary)
                }else{
                    ProgressView("Rendering current artwork…").font(.caption)
                }
            }.frame(width:width,height:height).clipShape(RoundedRectangle(cornerRadius:5))
                .coordinateSpace(name:"paper-effect-preview")
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.task(id:key){
            guard !Task.isCancelled else{return}
            let requested=key,generation=UUID()
            renderGeneration=generation
            do{
                try await Task.sleep(nanoseconds:110_000_000)
                try Task.checkCancellation()
                let worker:Task<(CGImage,CGImage),Error> = Task.detached(priority:.utility){
                    try Task.checkCancellation()
                    // Direct preview copies may preserve the real locked layer;
                    // rendering does not commit user history or change its lock.
                    var originalDoc=requested.doc,editedDoc=requested.doc
                    guard let f=originalDoc.frames.firstIndex(where:{$0.id==originalDoc.activeFrameId}),
                        let l=originalDoc.frames[f].layers.firstIndex(where:{$0.id==originalDoc.activeLayer.id}) else{throw CocoaError(.fileReadCorruptFile)}
                    originalDoc.frames[f].layers[l].advancedImageEffects=nil
                    editedDoc.frames[f].layers[l].advancedImageEffects=requested.draft.isIdentity ? nil:requested.draft
                    let before=try DrawingStudioRenderer.framePreviewData(document:originalDoc,frameId:originalDoc.activeFrameId,maximumSide:768)
                    try Task.checkCancellation()
                    guard let beforePixels=PaperNativePreviewPixels.decode(before,maximumSide:768)else{throw CocoaError(.fileReadCorruptFile)}
                    try Task.checkCancellation()
                    let after=try DrawingStudioRenderer.framePreviewData(document:editedDoc,frameId:editedDoc.activeFrameId,maximumSide:768)
                    try Task.checkCancellation()
                    guard let afterPixels=PaperNativePreviewPixels.decode(after,maximumSide:768),
                        beforePixels.width==afterPixels.width,beforePixels.height==afterPixels.height else{throw CocoaError(.fileReadCorruptFile)}
                    try Task.checkCancellation()
                    return (beforePixels,afterPixels)
                }
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                guard !Task.isCancelled,renderGeneration==generation else{return}
                original=UIImage(cgImage:result.0);edited=UIImage(cgImage:result.1);failed=false;displayed=requested
            }catch{
                guard !Task.isCancelled,renderGeneration==generation else{return}
                original=nil;edited=nil;failed=true;displayed=requested
            }
        }.accessibilityElement(children:.contain)
            .accessibilityIdentifier("paper-effects-before-after")
    }
    private func tag(_ value:String)->some View{
        Text(value).font(GrapseePaperTypography.font(11.5,bold:true)).foregroundStyle(.white)
            .padding(.horizontal,10).padding(.vertical,5).background(Color.black.opacity(0.65),in:RoundedRectangle(cornerRadius:9))
    }
}
