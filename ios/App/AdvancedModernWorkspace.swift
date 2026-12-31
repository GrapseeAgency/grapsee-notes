import Foundation
import SwiftUI

// Separate midnight-purple visual system for supplied references 15–18.
enum ModernStudioTheme {
    static let background=Color(red:0.035,green:0.035,blue:0.065)
    static let panel=Color(red:0.062,green:0.061,blue:0.10)
    static let raised=Color(red:0.091,green:0.090,blue:0.14)
    static let border=Color(red:0.25,green:0.23,blue:0.34)
    static let ink=Color(red:0.94,green:0.93,blue:0.98)
    static let secondary=Color(red:0.72,green:0.69,blue:0.83)
    static let accent=Color(red:0.65,green:0.37,blue:0.96)
    static let highlight=Color(red:0.87,green:0.72,blue:1)
}
/// Only active Paper advanced routes opt in. Legacy modern workspaces keep
/// their original midnight palette. These colours affect native chrome, not
/// artwork, stored brush ink, rendered image data or export.
struct ModernStudioAppearance:DynamicProperty{
    @Environment(\.advancedPaperLayerOverlay) var enabled
    @Environment(\.colorScheme) private var scheme
    var palette:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var background:Color{enabled ? palette.background:ModernStudioTheme.background}
    var panel:Color{enabled ? palette.surface:ModernStudioTheme.panel}
    var raised:Color{enabled ? palette.fill:ModernStudioTheme.raised}
    var border:Color{enabled ? palette.divider:ModernStudioTheme.border}
    var ink:Color{enabled ? palette.text:ModernStudioTheme.ink}
    var secondary:Color{enabled ? palette.secondary:ModernStudioTheme.secondary}
    var accent:Color{enabled ? palette.primaryFill:ModernStudioTheme.accent}
    var highlight:Color{enabled ? palette.action:ModernStudioTheme.highlight}
}
struct ModernStudioPlate:ViewModifier{
    var modern=ModernStudioAppearance()
    var selected=false
    var radius:CGFloat=12
    @ViewBuilder func body(content:Content)->some View{
        if modern.enabled{
            content.foregroundStyle(modern.ink)
                .background{RoundedRectangle(cornerRadius:radius).fill(selected ? modern.palette.tint:modern.panel)}
                .overlay{RoundedRectangle(cornerRadius:radius).strokeBorder(selected ? modern.highlight:modern.border,lineWidth:selected ? 1.2:0.7)}
        }else{
            let colors=selected ? [Color(red:0.36,green:0.20,blue:0.65),Color(red:0.19,green:0.11,blue:0.35)]:[modern.raised,modern.panel]
            content.background{RoundedRectangle(cornerRadius:radius).fill(LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing))}
                .overlay{RoundedRectangle(cornerRadius:radius).strokeBorder(selected ? modern.highlight:modern.border,lineWidth:selected ? 1.3:0.7)}
                .shadow(color:selected ? modern.accent.opacity(0.30):.clear,radius:4)
        }
    }
}
struct ModernStudioPanel<Content:View>:View{
    let metrics:AdvancedMetrics
    let id:String
    var padding:CGFloat=10
    private let content:Content
    init(metrics:AdvancedMetrics,id:String,padding:CGFloat=10,@ViewBuilder content:()->Content){self.metrics=metrics;self.id=id;self.padding=padding;self.content=content()}
    var body:some View{content.padding(max(5,metrics.x(padding))).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).modifier(ModernStudioPlate(radius:max(12,metrics.x(22)))).accessibilityElement(children:.contain).accessibilityIdentifier(id)}
}
struct ModernStudioButton:View{
    var modern=ModernStudioAppearance()
    let title:String
    var icon:String?=nil
    let metrics:AdvancedMetrics
    var selected=false
    let id:String
    var disabled=false
    let action:()->Void
    var body:some View{
        Button(action:action){HStack(spacing:5){if let icon{Image(systemName:icon).foregroundStyle(modern.highlight)};Text(title).font(.system(size:metrics.font(18,floor:11),weight:selected ? .semibold:.medium)).lineLimit(1).minimumScaleFactor(0.56)}.padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:modern.enabled ? max(44,metrics.hit(42)):metrics.hit(42)).modifier(ModernStudioPlate(selected:selected,radius:9)).contentShape(Rectangle())}
            .disabled(disabled).opacity(disabled ? 0.48:1).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
struct ModernStudioIcon:View{
    var modern=ModernStudioAppearance()
    let icon:String,label:String,id:String
    let metrics:AdvancedMetrics
    var selected=false,disabled=false
    let action:()->Void
    var body:some View{Button(action:action){Image(systemName:icon).font(.system(size:metrics.font(26,floor:16),weight:.medium)).foregroundStyle(modern.highlight).frame(width:modern.enabled ? max(44,metrics.hit(45)):metrics.hit(45),height:modern.enabled ? max(44,metrics.hit(43)):metrics.hit(43)).modifier(ModernStudioPlate(selected:selected,radius:10)).contentShape(Rectangle())}.disabled(disabled).opacity(disabled ? 0.45:1).accessibilityLabel(label).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])}
}
struct ModernStudioToggle:View{
    var modern=ModernStudioAppearance()
    let title:String
    @Binding var value:Bool
    let id:String
    var body:some View{Toggle(isOn:$value){Text(title).font(.system(size:13,weight:.medium)).lineLimit(2)}.tint(modern.accent).frame(minHeight:modern.enabled ? 44:nil).accessibilityIdentifier(id)}
}
struct ModernStudioValue:View{
    var modern=ModernStudioAppearance()
    let title:String
    @Binding var value:Double
    let range:ClosedRange<Double>
    let step:Double
    let metrics:AdvancedMetrics
    let id:String
    var scale=1.0
    var suffix="%"
    var body:some View{VStack(alignment:.leading,spacing:3){HStack{Text(title).font(.system(size:metrics.font(16,floor:11)));Spacer();Text(String(format:"%.1f",value*scale)+suffix).font(.system(size:metrics.font(16,floor:11),design:.monospaced)).accessibilityIdentifier(id+"-value")};Slider(value:$value,in:range,step:step).tint(modern.accent).frame(minHeight:modern.enabled ? 44:nil).accessibilityIdentifier(id)}}
}
struct ModernStudioMenu<Value:Hashable>:View{
    var modern=ModernStudioAppearance()
    let title:String
    let values:[Value]
    let selection:Value
    let label:(Value)->String
    let metrics:AdvancedMetrics
    let id:String
    let onPick:(Value)->Void
    var body:some View{Menu{ForEach(values,id:\.self){value in Button{onPick(value)}label:{if value==selection{Label(label(value),systemImage:"checkmark")}else{Text(label(value))}}}}label:{HStack{if !title.isEmpty{Text(title).foregroundStyle(modern.secondary)};Text(label(selection)).lineLimit(1).minimumScaleFactor(0.62);Spacer(minLength:2);Image(systemName:"chevron.down")}.font(.system(size:metrics.font(17,floor:11))).padding(7).frame(minHeight:modern.enabled ? max(44,metrics.hit(35)):metrics.hit(35)).modifier(ModernStudioPlate(radius:9)).contentShape(Rectangle())}.accessibilityIdentifier(id)}
}
struct ModernStudioRule:View{
    var modern=ModernStudioAppearance()
    var body:some View{Rectangle().fill(modern.border.opacity(0.7)).frame(height:0.6).accessibilityHidden(true)}}
struct ModernStudioSection<Content:View>:View{
    var modern=ModernStudioAppearance()
    let title:String
    var subtitle:String?=nil
    var icon:String?=nil
    let metrics:AdvancedMetrics
    private let content:Content
    init(title:String,subtitle:String?=nil,icon:String?=nil,metrics:AdvancedMetrics,@ViewBuilder content:()->Content){self.title=title;self.subtitle=subtitle;self.icon=icon;self.metrics=metrics;self.content=content()}
    var body:some View{VStack(alignment:.leading,spacing:7){HStack(alignment:.top,spacing:7){if let icon{Image(systemName:icon).font(.system(size:metrics.font(24,floor:16))).foregroundStyle(modern.highlight)};VStack(alignment:.leading,spacing:2){Text(title).font(.system(size:metrics.font(22,floor:14),weight:.semibold));if let subtitle{Text(subtitle).font(.system(size:metrics.font(16,floor:10))).foregroundStyle(modern.secondary)}};Spacer(minLength:0)};content}.padding(max(6,metrics.x(15))).frame(maxWidth:.infinity,alignment:.topLeading).modifier(ModernStudioPlate(radius:12))}
}
struct ModernStudioRailItem:Identifiable{let id:String,title:String,icon:String,page:AdvancedDrawingPage?}
struct ModernStudioRail:View{
    let page:AdvancedDrawingPage
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    private var items:[ModernStudioRailItem]{[
        .init(id:"canvas",title:"Canvas",icon:"photo",page:nil),.init(id:"tools",title:"Tools",icon:"paintbrush",page:.brushLibrary),.init(id:"vector",title:"Vector",icon:"point.topleft.down.curvedto.point.bottomright.up",page:.vectorPaths),.init(id:"layers",title:"Layers",icon:"square.3.layers.3d",page:.layers),.init(id:"assets",title:"Assets",icon:"folder",page:.materials),.init(id:"effects",title:"Effects",icon:"sparkles",page:.effects),.init(id:"animation",title:"Animation",icon:"film",page:.animation),.init(id:"export",title:"Import & Export",icon:"square.and.arrow.up",page:.importExport),.init(id:"presets",title:"Presets",icon:"paintpalette",page:.presets),.init(id:"settings",title:"Settings",icon:"gearshape",page:.stylus)
    ]}
    var body:some View{ScrollView(.vertical,showsIndicators:false){VStack(spacing:4){ForEach(items){item in Button{if let route=item.page{onPageChange(route)}else{onClose()}}label:{VStack(spacing:4){Image(systemName:item.icon).font(.system(size:metrics.font(28,floor:18)));Text(item.title).font(.system(size:metrics.font(16,floor:10),weight:.medium)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.69)}.frame(maxWidth:.infinity,minHeight:metrics.hit(65)).padding(3).background{if item.page==page{Color.clear.modifier(ModernStudioPlate(selected:true,radius:10))}}.contentShape(Rectangle())}.accessibilityIdentifier("advanced-modern-route-"+item.id).accessibilityAddTraits(item.page==page ? .isSelected:[])}}}}
}

@MainActor
struct AdvancedModernWorkspace:View{
    var modern=ModernStudioAppearance()
    @Binding var engine:DrawingEngine
    let page:AdvancedDrawingPage
    let metrics:AdvancedMetrics
    let hasChanges:Bool
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onSave:()->Void
    let onNativeImport:(String)->Void
    @Environment(\.advancedLayoutVisibility) private var layout
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.paperPreviewExitGate) private var previewExitGate
    @Environment(\.colorScheme) private var scheme
    @State private var paperZoom=1.0
    @State private var paperFocus=false
    @State private var paperMore=false
    @State private var presetRouteOwner=UUID()
    @State private var presetMoreOwner:UUID?
    @State private var presetMoreAction:(()->Void)?
    @State private var paperFullTools=false
    @State private var paperExportRequest=0
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var paperTitle:String{
        switch page{case .stylus:return "Stylus & gestures";case .animation:return "Animation & timeline";case .importExport:return "Import & export";case .presets:return "Custom tool presets";default:return page.title}
    }
    private var pageTitle:String{switch page{case .stylus:return "Stylus & Gesture Settings";case .animation:return "11.18 Animation & Timeline";case .importExport:return "11.19 Import & Export Studio";case .presets:return "11.20 Custom Tool Presets";default:return page.title}}
    var body:some View{
        Group{if paper{paperPage}else{legacyPage}}
            .onChange(of:page){_ in resetPresetRoute()}
            .onDisappear{resetPresetRoute()}
    }
    private func resetPresetRoute(){
        presetRouteOwner=UUID()
        if presetMoreOwner != nil{presetMoreOwner=nil;presetMoreAction=nil;paperMore=false}
    }
    private func currentPresetRoute(_ owner:UUID)->Bool{paper && page == .presets && presetRouteOwner==owner}
    private func presetRoute(_ owner:UUID,_ action:()->Void){
        if !paper || page != .presets || currentPresetRoute(owner){action()}
    }
    private var legacyPage:some View{
        VStack(spacing:metrics.gap){header;HStack(spacing:metrics.gap){if layout.left{ModernStudioRail(page:page,metrics:metrics,onPageChange:onPageChange,onClose:onClose).frame(width:max(66,metrics.x(99)))};pageBody.frame(maxWidth:.infinity,maxHeight:.infinity)}.padding(.horizontal,metrics.edge).frame(maxHeight:.infinity)}
            .padding(.bottom,metrics.edge).background(modern.background.ignoresSafeArea()).foregroundStyle(modern.ink).tint(modern.accent)
    }
    private var paperPage:some View{
        let owner=presetRouteOwner
        return VStack(spacing:0){
            PaperAdvancedHeader(title:paperTitle,zoom:$paperZoom,focus:$paperFocus,
                canUndo:engine.canUndo,canRedo:engine.canRedo,undo:{presetRoute(owner){protectPresetPreview{_ = engine.undo()}}},redo:{presetRoute(owner){protectPresetPreview{_ = engine.redo()}}},
                onClose:{presetRoute(owner,onClose)},onLayers:{presetRoute(owner){onPageChange(.layers)}},onExport:{presetRoute(owner){if page == .importExport{paperFocus=false;paperExportRequest+=1}else{onPageChange(.importExport)}}},onMore:{presetRoute(owner,openPaperMore)},onSave:{presetRoute(owner,onSave)})
            Group{if paperFullTools{PaperModernZoom(value:paperZoom){pageBody}}else{pageBody}}.frame(maxWidth:.infinity,maxHeight:.infinity)
                .environment(\.advancedLayoutVisibility,paperFocus ? .init(left:false,right:false,bottom:layout.bottom,guides:layout.guides):layout)
        }.background(p.background).sheet(isPresented:$paperMore,onDismiss:finishPresetMore){
            let owner=presetMoreOwner
            NavigationStack{
                ScrollView{
                    VStack(alignment:.leading,spacing:8){
                        Button(paperFullTools ? "Return to Paper layout":"Open full workspace tools"){
                            closePaperMore(owner:owner){protectPresetPreview{paperFullTools.toggle();paperFocus=false}}
                        }.frame(minHeight:44).accessibilityIdentifier("paper-modern-full-tools")
                        Button("Fit preview"){closePaperMore(owner:owner){paperZoom=1}}.frame(minHeight:44)
                        ForEach(AdvancedDrawingWorkspace.availablePages,id:\.rawValue){route in
                            Button(route.title){closePaperMore(owner:owner){onPageChange(route)}}.frame(minHeight:44)
                        }
                    }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
                }.navigationTitle("Drawing tools").navigationBarTitleDisplayMode(.inline)
                    .toolbar{ToolbarItem(placement:.cancellationAction){Button("Done"){closePaperMore(owner:owner)}}}
                    .background(p.background)
            }.tint(p.action)
        }
    }
    private func openPaperMore(){
        if paper,page == .presets{
            guard presetMoreOwner==nil else{return}
            presetMoreOwner=UUID();presetMoreAction=nil
        }
        paperMore=true
    }
    private func closePaperMore(owner:UUID?,action:(()->Void)?=nil){
        if paper,page == .presets{
            guard paperMore,let owner,presetMoreOwner==owner else{return}
            let routeOwner=presetRouteOwner
            presetMoreAction={guard currentPresetRoute(routeOwner) else{return};action?()};paperMore=false
        }else{paperMore=false;action?()}
    }
    private func finishPresetMore(){
        guard presetMoreOwner != nil else{return}
        let action=presetMoreAction;presetMoreOwner=nil;presetMoreAction=nil
        action?()
    }
    private func protectPresetPreview(_ action:@escaping()->Void){
        if paper,page == .presets,let previewExitGate{previewExitGate.request(action)}else{action()}
    }
    private var header:some View{
        HStack(spacing:metrics.gap){
            ModernStudioIcon(icon:"arrow.left",label:"Back to Drawing Studio",id:"advanced-header-back",metrics:metrics,action:onClose)
            AdvancedBrandLeaf().colorMultiply(modern.highlight).frame(width:max(25,metrics.x(47)),height:max(25,metrics.x(47)))
            Text("Grapsee Drawing Studio").font(.system(size:metrics.font(22,floor:13),weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.58)
            Rectangle().fill(modern.border).frame(width:0.7,height:metrics.x(40))
            Text(pageTitle).font(.system(size:metrics.font(27,floor:15),weight:.semibold)).lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
            Spacer(minLength:1)
            Label(hasChanges ? "Unsaved changes":"No unsaved changes",systemImage:hasChanges ? "circle.dashed":"checkmark.circle").font(.system(size:metrics.font(16,floor:10))).foregroundStyle(hasChanges ? modern.secondary:Color.green.opacity(0.78)).lineLimit(1).minimumScaleFactor(0.65).accessibilityIdentifier("advanced-modern-save-status")
            ModernStudioIcon(icon:"arrow.uturn.backward",label:"Undo drawing",id:"advanced-modern-undo",metrics:metrics,disabled:!engine.canUndo){engine.undo()}
            ModernStudioIcon(icon:"arrow.uturn.forward",label:"Redo drawing",id:"advanced-modern-redo",metrics:metrics,disabled:!engine.canRedo){engine.redo()}
            ModernStudioButton(title:page == .presets ? "Save All":"Save",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-modern-save",action:onSave).frame(width:max(66,metrics.x(115)))
        }.padding(.horizontal,max(10,metrics.x(18))).frame(height:max(48,metrics.x(68))).modifier(ModernStudioPlate(radius:14))
    }
    @ViewBuilder private var pageBody:some View{
        switch page{
        case .stylus:AdvancedStylusWorkspace(engine:$engine,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onPaperMore:{paperMore=true},paperZoom:paperZoom,paperFullTools:paperFullTools)
        case .animation:AdvancedAnimationWorkspace(engine:$engine,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onPaperMore:{paperMore=true},paperZoom:paperZoom,paperFullTools:paperFullTools)
        case .importExport:AdvancedImportExportWorkspace(engine:$engine,metrics:metrics,onPageChange:onPageChange,onNativeImport:onNativeImport,onClose:onClose,onPaperMore:{paperMore=true},paperZoom:paperZoom,paperFullTools:paperFullTools,paperExportRequest:paperExportRequest)
        case .presets:
            let owner=presetRouteOwner
            AdvancedPresetsWorkspace(engine:$engine,metrics:metrics,onPageChange:{route in presetRoute(owner){onPageChange(route)}},onSave:{presetRoute(owner,onSave)},onClose:{presetRoute(owner,onClose)},onPaperMore:{presetRoute(owner,openPaperMore)},paperZoom:paperZoom,paperFullTools:paperFullTools)
        default:ModernStudioButton(title:"Back to Drawing Studio",icon:"arrow.left",metrics:metrics,id:"advanced-modern-back",action:onClose)
        }
    }
}

/// A real preview zoom. At 100% the native controls occupy the reference-like
/// viewport; larger previews remain reachable through an explicit scroll area.
struct PaperModernZoom<Content:View>:View{
    let value:Double
    @ViewBuilder var content:()->Content
    var body:some View{
        GeometryReader{geo in
            let zoom=max(0.25,min(4,value))
            if zoom>1.001{
                ScrollView([.horizontal,.vertical],showsIndicators:true){
                    content().frame(width:geo.size.width*zoom,height:geo.size.height*zoom)
                }
            }else{
                content().frame(width:geo.size.width*zoom,height:geo.size.height*zoom)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }
}
