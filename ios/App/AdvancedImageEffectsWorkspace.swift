import Foundation
import SwiftUI
import UIKit

private enum ImageStudioTab:String,CaseIterable,Identifiable{
    case adjust,effects,filters,ai
    var id:String{rawValue}
    var title:String{self == .ai ? "AI Tools":rawValue.capitalized}
}

/// Reference 13. Adjustments and filters are actual ordered, editable layer
/// effects. Preview tiles render real current artwork, not stock images.
@MainActor
struct AdvancedImageEffectsWorkspace:View{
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
    @State private var tab:ImageStudioTab = .adjust
    @State private var category="enhance"
    @State private var footerCategory="all"
    @State private var search=""
    @State private var draft=AdvancedEffectStack()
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
    @State private var operationPreview:UIImage?
    @State private var operationWidth=0
    @State private var operationHeight=0
    @State private var effectCenterX=0.0
    @State private var effectCenterY=0.0
    @State private var effectRadius=24.0
    @State private var effectStrength=0.65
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
        }.onAppear{sync();cropW=Double(document.width);cropH=Double(document.height)}.onChange(of:layer.id){_ in sync()}.onChange(of:layer.advancedImageEffects){_ in sync()}
    }
    private var paperEffectsPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.effects,onPage:onPageChange,onClose:onClose,onMore:onMore,showLeft:layout.left,showRight:layout.right,center:{
            PaperBeforeAfterPreview(document:document,draft:draft)
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:0){
                    PaperAdvancedSegments(items:[ImageStudioTab.adjust,.effects],selection:tab == .adjust ? .adjust:.effects,
                        title:{$0.title},id:{"advanced-effects-tab-"+$0.rawValue},choose:{tab=$0})
                    if tab == .adjust{
                        paperAdjustment("Exposure",\.exposure,range:-3...3,step:0.05,scale:10,id:"exposure")
                        paperAdjustment("Contrast",\.contrast,id:"contrast")
                        paperAdjustment("Saturation",\.saturation,id:"saturation")
                        paperAdjustment("Warmth",\.temperature,id:"temperature")
                        PaperAdvancedPrimary(title:"Apply changes",id:"advanced-effects-adjust-apply",disabled:layer.locked || busy){commitDraft()}
                    }else{effectControls}
                    DisclosureGroup(isExpanded:$paperMore){
                        libraryPanel.frame(minHeight:160)
                        inspector.frame(minHeight:280)
                        layerPanel
                        if layout.bottom{footer}
                    }label:{PaperCopy(value:"More image tools",size:13,bold:true,color:p.secondary).frame(minHeight:44)}
                    .accessibilityIdentifier("paper-effects-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-effects-inspector")
        })
    }
    private func paperAdjustment(_ title:String,_ path:WritableKeyPath<AdvancedImageAdjustments,Double>,range:ClosedRange<Double> = -1...1,step:Double=0.01,scale:Double=100,id:String)->some View{
        let number=draft.adjustments[keyPath:path]
        let value=scale==10 ? String(format:"%+.1f",number):String(format:"%+.0f",number*scale)
        return VStack(alignment:.leading,spacing:0){
            HStack{PaperCopy(value:title,size:13,color:p.text);Spacer();PaperCopy(value:value,size:12.2,bold:true,color:p.action)}
            Slider(value:Binding(get:{draft.adjustments[keyPath:path]},set:{draft.adjustments[keyPath:path]=$0}),in:range,step:step)
                .tint(p.primaryFill).frame(minHeight:44).accessibilityLabel(title).accessibilityValue(value)
                .accessibilityIdentifier("advanced-effects-adjust-"+id)
        }
    }
    private var rail:[CanvasRailAction]{[
        .init(id:"select",title:"Select",icon:"square.dashed",action:{onPageChange(.selection)}),.init(id:"brush",title:"Brush",icon:"paintbrush",action:{onPageChange(.brushLibrary)}),.init(id:"eraser",title:"Eraser",icon:"eraser",action:{_ = engine.selectTool("erase.hard")}),.init(id:"smudge",title:"Smudge",icon:"scribble.variable",action:{useTool("blend.smudge")}),.init(id:"blur",title:"Blur",icon:"drop",action:{useTool("blend.blur")}),.init(id:"dodge",title:"Dodge",icon:"sun.max",action:{beginOperation("dodge")}),.init(id:"burn",title:"Burn",icon:"flame",action:{beginOperation("burn")}),.init(id:"effects",title:"Effects",icon:"sparkles",selected:tab == .effects,action:{tab = .effects}),.init(id:"tune",title:"Tune",icon:"slider.horizontal.3",selected:tab == .adjust,action:{tab = .adjust}),.init(id:"crop",title:"Crop",icon:"crop",action:{beginOperation("crop")}),.init(id:"text",title:"Text",icon:"textformat",action:{onPageChange(.typography)})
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
        return Button{category=id;tab=id=="ai-assist" ? .ai:id=="enhance" ? .adjust:.effects}label:{HStack(spacing:7){Image(systemName:categoryIcon(id)).font(.system(size:metrics.font(31,floor:19))).foregroundStyle(AdvancedTheme.glyph).frame(width:max(30,metrics.x(54)));VStack(alignment:.leading,spacing:3){Text(pretty(id)).font(.system(size:metrics.font(20,floor:13),weight:.semibold,design:.serif));Text(names).font(.system(size:metrics.font(14,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.6)};Spacer(minLength:1);Image(systemName:"chevron.right").font(.caption)}.padding(7).frame(minHeight:metrics.hit(63)).modifier(AdvancedPlate(selected:category==id,radius:9,subtle:true)).contentShape(Rectangle())}.accessibilityIdentifier("advanced-effects-category-"+id)
    }
    private var inspector:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-effects-inspector",padding:10){VStack(spacing:4){HStack(spacing:2){ForEach(ImageStudioTab.allCases){item in AdvancedChip(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-effects-tab-"+item.rawValue){tab=item}}};AdvancedRule();ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:6){switch tab{case .adjust:adjustControls;case .effects:effectControls;case .filters:filterControls;case .ai:aiControls}}}}}
    }
    private var adjustControls:some View{
        VStack(alignment:.leading,spacing:5){AdvancedTitle(title:"Image Adjustments",metrics:metrics){EmptyView()}
            adjust("Exposure",\.exposure,bounds:-3...3,step:0.05,scale:1,suffix:" EV",id:"exposure")
            adjust("Contrast",\.contrast,id:"contrast");adjust("Highlights",\.highlights,id:"highlights");adjust("Shadows",\.shadows,id:"shadows");adjust("Saturation",\.saturation,id:"saturation");adjust("Temperature",\.temperature,id:"temperature");adjust("Tint",\.tint,id:"tint");adjust("Clarity",\.clarity,id:"clarity");adjust("Detail",\.detail,id:"detail")
            HStack(spacing:4){AdvancedChip(title:"Apply",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-effects-adjust-apply"){commitDraft()};AdvancedChip(title:"Reset Adjustments",symbol:"arrow.counterclockwise",metrics:metrics,id:"advanced-effects-adjust-reset"){draft.adjustments=AdvancedImageAdjustments();commitDraft()}}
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
        VStack(alignment:.leading,spacing:6){AdvancedTitle(title:"Offline Tools",metrics:metrics){EmptyView()};Text("Learned Restore uses the existing on-device denoise model trained on synthetic illustrations. Upscale and Remove are deterministic pixel algorithms, not generative AI.").font(.caption).foregroundStyle(AdvancedTheme.secondary);AdvancedChip(title:"Learned Denoise Restore",symbol:"sparkles",metrics:metrics,id:"advanced-effects-learned-restore"){addEffect("restore-learned");tab = .effects;category="ai-assist"};AdvancedChip(title:"Upscale 2×",symbol:"arrow.up.left.and.arrow.down.right",metrics:metrics,id:"advanced-effects-upscale"){beginOperation("upscale")};AdvancedChip(title:"Remove Selected Region",symbol:"eraser",metrics:metrics,id:"advanced-effects-remove-selected"){beginOperation("remove")};AdvancedChip(title:"Select area",symbol:"square.dashed",metrics:metrics,id:"advanced-effects-select-area"){onPageChange(.selection)}}
    }
    private var layerPanel:some View{
        AdvancedPanel(metrics:metrics,id:"advanced-effects-layer-panel",padding:10){VStack(spacing:5){HStack{Text("Layers").font(.headline);Spacer();AdvancedIconButton(symbol:"plus",label:"Add layer",id:"advanced-effects-layer-add",metrics:metrics){if !engine.addLayer(){toast(engine.lastError ?? "Layer limit reached")}};AdvancedIconButton(symbol:"doc.on.doc",label:"Duplicate layer",id:"advanced-effects-layer-duplicate",metrics:metrics){if !engine.duplicateLayer(){toast(engine.lastError ?? "Layer could not be duplicated")}};AdvancedIconButton(symbol:"trash",label:"Delete layer",id:"advanced-effects-layer-delete",metrics:metrics,disabled:document.activeFrame.layers.count<=1 || layer.locked){confirmRemoveLayer=true};AdvancedIconButton(symbol:"ellipsis",label:"More layer controls",id:"advanced-effects-layer-more",metrics:metrics){onPageChange(.layers)}};AdvancedRule();ScrollView(.vertical,showsIndicators:true){VStack(spacing:4){ForEach(Array(document.activeFrame.layers.reversed())){item in layerRow(item)}}}}}
    }
    private func layerRow(_ item:DrawingLayer)->some View{
        HStack(spacing:4){Button{if !engine.setLayer(item.id,visible:!item.visible){toast("Visibility unavailable")}}label:{Image(systemName:item.visible ? "eye":"eye.slash").foregroundStyle(AdvancedTheme.glyph).frame(width:24,height:32)}.accessibilityIdentifier("advanced-effects-layer-visible-"+item.id);Button{if !engine.selectLayer(item.id){toast("Layer unavailable")}}label:{HStack{AdvancedLayerThumbnail(document:document,layer:item).frame(width:max(32,metrics.x(61)),height:35);Text(item.name).font(.caption).lineLimit(1);Spacer(minLength:2);if item.locked{Image(systemName:"lock.fill")}}}.accessibilityIdentifier("advanced-effects-layer-"+item.id);AdvancedMenu(title:"",values:["normal","multiply","screen","overlay","darken","lighten"],selected:item.blendMode,label:{$0.capitalized},onPick:{mode in if !engine.setLayer(item.id,blendMode:mode){toast("Blend unavailable")}},metrics:metrics,id:"advanced-effects-layer-blend-"+item.id).frame(width:max(60,metrics.x(117)));Text("\(Int((item.opacity*100).rounded()))%").font(.caption2)}.padding(4).modifier(AdvancedPlate(selected:layer.id==item.id,radius:8,subtle:true))
    }
    private var footer:some View{
        CanvasFooterStrip(engine:$engine,metrics:metrics,onPageChange:onPageChange){HStack(spacing:3){ForEach(["all","light","colour","film","texture","artistic","nature","frame"],id:\.self){item in CanvasFooterAction(title:pretty(item),icon:categoryIcon(item),id:"advanced-effects-footer-"+item,metrics:metrics,selected:footerCategory==item){footerCategory=item;category=footerMapping(item);tab=item=="all" || item=="colour" ? .filters:.effects}};Rectangle().fill(AdvancedTheme.border).frame(width:0.6,height:metrics.x(49));ForEach(["original","vivid","cinematic","warm","moody","pastel"],id:\.self){id in filterTile(id).frame(width:max(54,metrics.x(92)))}}}
    }
    private func filterTile(_ id:String)->some View{
        Button{draft=AdvancedEffectStack();if id != "original"{draft.effects=[AdvancedImageEffect(effectId:id)]};commitDraft()}label:{VStack(spacing:2){FilterPreview(document:document,effectId:id).frame(height:max(36,metrics.x(57))).modifier(AdvancedPlate(selected:id=="original" ? layer.advancedImageEffects==nil:layer.advancedImageEffects?.effects.contains{$0.effectId==id}==true,radius:7));Text(pretty(id)).font(.system(size:metrics.font(15,floor:10),design:.serif)).lineLimit(1)}.padding(3)}.accessibilityIdentifier("advanced-effects-filter-"+id)
    }
    private var deleteLayerOverlay:some View{ZStack{Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{confirmRemoveLayer=false};VStack(spacing:8){Text("Delete active layer?").font(.headline);Text("Its artwork and effects will be removed. Undo is available.").font(.caption);AdvancedChip(title:"Delete Layer",symbol:"trash",metrics:metrics,selected:true,id:"advanced-effects-layer-delete-confirm"){confirmRemoveLayer=false;if !engine.removeLayer(layer.id){toast(engine.lastError ?? "Layer could not be deleted")}};AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-effects-layer-delete-cancel"){confirmRemoveLayer=false}}.padding(16).frame(width:min(390,metrics.width*0.58)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private func operationOverlay(_ value:String)->some View{
        ZStack{
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture{if !busy{operation=nil}}
            VStack(alignment:.leading,spacing:8){
                HStack{Text(operationTitle(value)).font(.headline);Spacer();AdvancedIconButton(symbol:"xmark",label:"Close operation",id:"advanced-effects-operation-close",metrics:metrics){if !busy{operation=nil}}}
                ScrollView{VStack(alignment:.leading,spacing:7){
                    Text("Choose an actual source image. Other editable artwork remains unchanged. Each pixel operation is one undoable edit.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
                    if !editableImages.isEmpty{
                        AdvancedMenu(title:"Image",values:editableImages.map(\.id),selected:operationImageId ?? editableImages[0].id,label:{id in if let image=editableImages.first(where:{$0.id==id}){return image.advancedAssetName ?? "Image "+String(id.prefix(8))};return "Image"},onPick:{operationImageId=$0;loadOperationImage()},metrics:metrics,id:"advanced-effects-operation-image")
                    }
                    if let operationPreview{
                        ImageOperationPad(image:operationPreview,width:operationWidth,height:operationHeight,centerX:$effectCenterX,centerY:$effectCenterY,radius:effectRadius,interactive:value=="dodge" || value=="burn").frame(height:max(80,metrics.x(138))).modifier(AdvancedPlate(radius:9,subtle:true))
                        Text("Source: \(operationWidth) × \(operationHeight) px").font(.caption)
                        if value=="crop"{HStack{field("X",$cropX,id:"advanced-image-crop-x");field("Y",$cropY,id:"advanced-image-crop-y")};HStack{field("Width",$cropW,id:"advanced-image-crop-width");field("Height",$cropH,id:"advanced-image-crop-height")}}
                        if value=="dodge" || value=="burn"{HStack{field("Centre X",$effectCenterX,id:"advanced-image-local-x");field("Centre Y",$effectCenterY,id:"advanced-image-local-y")};AdvancedValueSlider(title:"Radius",value:$effectRadius,bounds:1...max(24,Double(max(operationWidth,operationHeight))),step:1,metrics:metrics,id:"advanced-image-local-radius",suffix:"px");AdvancedValueSlider(title:"Strength",value:$effectStrength,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-image-local-strength",displayScale:100)}
                        if value=="upscale"{Text("Output: \(operationWidth*2) × \(operationHeight*2) actual pixels; interpolation does not invent scene detail.").font(.caption2)}
                        if value=="remove"{Text(engine.rasterSelection==nil ? "Select a real pixel region first.":"Selected area will be repaired using the deterministic local algorithm, not generative AI.").font(.caption)}
                        AdvancedChip(title:"Apply "+operationTitle(value),symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-effects-operation-apply"){performImageOperation(value)}.disabled(busy || (value=="remove" && engine.rasterSelection==nil))
                    }else{Text("Select or import a supported raster image on this layer.").font(.caption).foregroundStyle(AdvancedTheme.secondary)}
                    AdvancedChip(title:"Choose selection",symbol:"square.dashed",metrics:metrics,id:"advanced-effects-operation-select"){operation=nil;onPageChange(.selection)}
                    AdvancedChip(title:"Import image",symbol:"photo",metrics:metrics,id:"advanced-effects-operation-import"){operation=nil;onPageChange(.importExport)}
                }}
            }.padding(16).frame(width:min(460,metrics.width*0.62),height:min(450,metrics.height*0.82)).modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)
        }
    }
    private func operationTitle(_ value:String)->String{switch value{case "crop":return "Crop";case "upscale":return "Upscale 2×";case "remove":return "Remove selected region";case "dodge":return "Dodge";case "burn":return "Burn";default:return "Restore"}}
    private func beginOperation(_ value:String){operation=value;operationImageId=editableImages.first(where:{engine.selection.contains($0.id)})?.id ?? editableImages.last?.id;loadOperationImage()}
    private func loadOperationImage(){
        guard let id=operationImageId,let object=editableImages.first(where:{$0.id==id}),let base64=object.imageBase64 else{operationPreview=nil;return}
        let snapshot=document
        Task{@MainActor in do{
            let result=try await Task.detached(priority:.utility){let d=try AdvancedImageMedia.dimensions(document:snapshot,objectId:id);guard let bytes=Data(base64Encoded:base64)else{throw CocoaError(.fileReadCorruptFile)};return (d.width,d.height,bytes)}.value
            guard document==snapshot,operationImageId==id else{return};operationWidth=result.0;operationHeight=result.1;operationPreview=UIImage(data:result.2);cropX=0;cropY=0;cropW=Double(result.0);cropH=Double(result.1);effectCenterX=Double(result.0)/2;effectCenterY=Double(result.1)/2;effectRadius=max(1,min(64,Double(min(result.0,result.1))/3))
        }catch{operationPreview=nil;toast((error as? LocalizedError)?.errorDescription ?? "Image could not be decoded")}}
    }
    private func performImageOperation(_ value:String){
        guard !busy,let id=operationImageId else{return};let snapshot=document,selection=engine.rasterSelection
        let rect=GeometryRect(x:cropX,y:cropY,width:cropW,height:cropH),center=GeometryPoint(x:effectCenterX,y:effectCenterY),radius=effectRadius,strength=effectStrength
        busy=true
        Task{@MainActor in defer{busy=false};do{
            let result=try await Task.detached(priority:.userInitiated){try AdvancedImageMedia.prepare(document:snapshot,objectId:id,operation:value,cropRect:value=="crop" ? rect:nil,selection:selection,center:center,radius:radius,strength:strength)}.value
            guard document==snapshot,engine.rasterSelection==selection,operationImageId==id else{toast("Artwork or selection changed; try again");return}
            if engine.commitAdvancedImageOperation(result){operation=nil;toast("Actual image operation applied. Undo is available.")}else{toast(engine.lastError ?? "Image operation could not be committed")}
        }catch{toast((error as? LocalizedError)?.errorDescription ?? "Image operation could not be applied")}}
    }
    private func field(_ title:String,_ value:Binding<Double>,id:String)->some View{HStack{Text(title).font(.caption);TextField(title,value:value,format:.number.precision(.fractionLength(0...1))).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier(id)}.padding(5).modifier(AdvancedPlate(radius:8,subtle:true))}
    private func sync(){draft=layer.advancedImageEffects ?? AdvancedEffectStack()}
    private func addEffect(_ id:String){guard draft.effects.count<12,AdvancedImageCatalog.effect(id) != nil else{toast("Stack limit reached or effect unavailable");return};draft.effects.append(AdvancedImageEffect(effectId:id));toast("Effect added to draft; Apply to keep it")}
    private func commitDraft(){if engine.setAdvancedImageEffects(draft.isIdentity ? nil:draft){toast("Effect stack applied. Undo is available.")}else{toast(engine.lastError ?? "Effect stack could not be applied")}}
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
    }.accessibilityIdentifier("advanced-effects-operation-preview")}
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
    private struct Key:Equatable{let doc:DrawingDocument;let draft:AdvancedEffectStack}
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
            let requested=key
            do{
                try await Task.sleep(nanoseconds:110_000_000)
                try Task.checkCancellation()
                let result=try await Task.detached(priority:.utility){
                    // Direct preview copies may preserve the real locked layer;
                    // rendering does not commit user history or change its lock.
                    var originalDoc=requested.doc,editedDoc=requested.doc
                    guard let f=originalDoc.frames.firstIndex(where:{$0.id==originalDoc.activeFrameId}),
                        let l=originalDoc.frames[f].layers.firstIndex(where:{$0.id==originalDoc.activeLayer.id}) else{throw CocoaError(.fileReadCorruptFile)}
                    originalDoc.frames[f].layers[l].advancedImageEffects=nil
                    editedDoc.frames[f].layers[l].advancedImageEffects=requested.draft.isIdentity ? nil:requested.draft
                    return (try DrawingStudioRenderer.framePreviewData(document:originalDoc,frameId:originalDoc.activeFrameId,maximumSide:768),
                        try DrawingStudioRenderer.framePreviewData(document:editedDoc,frameId:editedDoc.activeFrameId,maximumSide:768))
                }.value
                guard !Task.isCancelled else{return}
                original=UIImage(data:result.0);edited=UIImage(data:result.1);failed=original==nil || edited==nil;displayed=requested
            }catch{
                guard !Task.isCancelled else{return}
                original=nil;edited=nil;failed=true;displayed=requested
            }
        }.accessibilityIdentifier("paper-effects-before-after")
    }
    private func tag(_ value:String)->some View{
        Text(value).font(GrapseePaperTypography.font(11.5,bold:true)).foregroundStyle(.white)
            .padding(.horizontal,10).padding(.vertical,5).background(Color.black.opacity(0.65),in:RoundedRectangle(cornerRadius:9))
    }
}
