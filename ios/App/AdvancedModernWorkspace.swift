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
struct ModernStudioPlate:ViewModifier{
    var selected=false
    var radius:CGFloat=12
    func body(content:Content)->some View{
        let colors=selected ? [Color(red:0.36,green:0.20,blue:0.65),Color(red:0.19,green:0.11,blue:0.35)]:[ModernStudioTheme.raised,ModernStudioTheme.panel]
        content.background{RoundedRectangle(cornerRadius:radius).fill(LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing))}
            .overlay{RoundedRectangle(cornerRadius:radius).strokeBorder(selected ? ModernStudioTheme.highlight:ModernStudioTheme.border,lineWidth:selected ? 1.3:0.7)}
            .shadow(color:selected ? ModernStudioTheme.accent.opacity(0.30):.clear,radius:4)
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
    let title:String
    var icon:String?=nil
    let metrics:AdvancedMetrics
    var selected=false
    let id:String
    var disabled=false
    let action:()->Void
    var body:some View{
        Button(action:action){HStack(spacing:5){if let icon{Image(systemName:icon).foregroundStyle(ModernStudioTheme.highlight)};Text(title).font(.system(size:metrics.font(18,floor:11),weight:selected ? .semibold:.medium)).lineLimit(1).minimumScaleFactor(0.56)}.padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:metrics.hit(42)).modifier(ModernStudioPlate(selected:selected,radius:9)).contentShape(Rectangle())}
            .disabled(disabled).opacity(disabled ? 0.48:1).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
struct ModernStudioIcon:View{
    let icon:String,label:String,id:String
    let metrics:AdvancedMetrics
    var selected=false,disabled=false
    let action:()->Void
    var body:some View{Button(action:action){Image(systemName:icon).font(.system(size:metrics.font(26,floor:16),weight:.medium)).foregroundStyle(ModernStudioTheme.highlight).frame(width:metrics.hit(45),height:metrics.hit(43)).modifier(ModernStudioPlate(selected:selected,radius:10)).contentShape(Rectangle())}.disabled(disabled).opacity(disabled ? 0.45:1).accessibilityLabel(label).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])}
}
struct ModernStudioToggle:View{
    let title:String
    @Binding var value:Bool
    let id:String
    var body:some View{Toggle(isOn:$value){Text(title).font(.system(size:13,weight:.medium)).lineLimit(2)}.tint(ModernStudioTheme.accent).accessibilityIdentifier(id)}
}
struct ModernStudioValue:View{
    let title:String
    @Binding var value:Double
    let range:ClosedRange<Double>
    let step:Double
    let metrics:AdvancedMetrics
    let id:String
    var scale=1.0
    var suffix="%"
    var body:some View{VStack(alignment:.leading,spacing:3){HStack{Text(title).font(.system(size:metrics.font(16,floor:11)));Spacer();Text(String(format:"%.1f",value*scale)+suffix).font(.system(size:metrics.font(16,floor:11),design:.monospaced)).accessibilityIdentifier(id+"-value")};Slider(value:$value,in:range,step:step).tint(ModernStudioTheme.accent).accessibilityIdentifier(id)}}
}
struct ModernStudioMenu<Value:Hashable>:View{
    let title:String
    let values:[Value]
    let selection:Value
    let label:(Value)->String
    let metrics:AdvancedMetrics
    let id:String
    let onPick:(Value)->Void
    var body:some View{Menu{ForEach(values,id:\.self){value in Button{onPick(value)}label:{if value==selection{Label(label(value),systemImage:"checkmark")}else{Text(label(value))}}}}label:{HStack{if !title.isEmpty{Text(title).foregroundStyle(ModernStudioTheme.secondary)};Text(label(selection)).lineLimit(1).minimumScaleFactor(0.62);Spacer(minLength:2);Image(systemName:"chevron.down")}.font(.system(size:metrics.font(17,floor:11))).padding(7).frame(minHeight:metrics.hit(35)).modifier(ModernStudioPlate(radius:9))}.accessibilityIdentifier(id)}
}
struct ModernStudioRule:View{var body:some View{Rectangle().fill(ModernStudioTheme.border.opacity(0.7)).frame(height:0.6).accessibilityHidden(true)}}
struct ModernStudioSection<Content:View>:View{
    let title:String
    var subtitle:String?=nil
    var icon:String?=nil
    let metrics:AdvancedMetrics
    private let content:Content
    init(title:String,subtitle:String?=nil,icon:String?=nil,metrics:AdvancedMetrics,@ViewBuilder content:()->Content){self.title=title;self.subtitle=subtitle;self.icon=icon;self.metrics=metrics;self.content=content()}
    var body:some View{VStack(alignment:.leading,spacing:7){HStack(alignment:.top,spacing:7){if let icon{Image(systemName:icon).font(.system(size:metrics.font(24,floor:16))).foregroundStyle(ModernStudioTheme.highlight)};VStack(alignment:.leading,spacing:2){Text(title).font(.system(size:metrics.font(22,floor:14),weight:.semibold));if let subtitle{Text(subtitle).font(.system(size:metrics.font(16,floor:10))).foregroundStyle(ModernStudioTheme.secondary)}};Spacer(minLength:0)};content}.padding(max(6,metrics.x(15))).frame(maxWidth:.infinity,alignment:.topLeading).modifier(ModernStudioPlate(radius:12))}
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
    @Binding var engine:DrawingEngine
    let page:AdvancedDrawingPage
    let metrics:AdvancedMetrics
    let hasChanges:Bool
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onSave:()->Void
    let onNativeImport:(String)->Void
    @Environment(\.advancedLayoutVisibility) private var layout
    private var pageTitle:String{switch page{case .stylus:return "Stylus & Gesture Settings";case .animation:return "11.18 Animation & Timeline";case .importExport:return "11.19 Import & Export Studio";case .presets:return "11.20 Custom Tool Presets";default:return page.title}}
    var body:some View{VStack(spacing:metrics.gap){header;HStack(spacing:metrics.gap){if layout.left{ModernStudioRail(page:page,metrics:metrics,onPageChange:onPageChange,onClose:onClose).frame(width:max(66,metrics.x(99)))};pageBody.frame(maxWidth:.infinity,maxHeight:.infinity)}.padding(.horizontal,metrics.edge).frame(maxHeight:.infinity)}.padding(.bottom,metrics.edge).background(ModernStudioTheme.background.ignoresSafeArea()).foregroundStyle(ModernStudioTheme.ink).tint(ModernStudioTheme.accent)}
    private var header:some View{
        HStack(spacing:metrics.gap){
            ModernStudioIcon(icon:"arrow.left",label:"Back to Drawing Studio",id:"advanced-header-back",metrics:metrics,action:onClose)
            AdvancedBrandLeaf().colorMultiply(ModernStudioTheme.highlight).frame(width:max(25,metrics.x(47)),height:max(25,metrics.x(47)))
            Text("Grapsee Drawing Studio").font(.system(size:metrics.font(22,floor:13),weight:.semibold,design:.serif)).lineLimit(1).minimumScaleFactor(0.58)
            Rectangle().fill(ModernStudioTheme.border).frame(width:0.7,height:metrics.x(40))
            Text(pageTitle).font(.system(size:metrics.font(27,floor:15),weight:.semibold)).lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
            Spacer(minLength:1)
            Label(hasChanges ? "Unsaved changes":"No unsaved changes",systemImage:hasChanges ? "circle.dashed":"checkmark.circle").font(.system(size:metrics.font(16,floor:10))).foregroundStyle(hasChanges ? ModernStudioTheme.secondary:Color.green.opacity(0.78)).lineLimit(1).minimumScaleFactor(0.65).accessibilityIdentifier("advanced-modern-save-status")
            ModernStudioIcon(icon:"arrow.uturn.backward",label:"Undo drawing",id:"advanced-modern-undo",metrics:metrics,disabled:!engine.canUndo){engine.undo()}
            ModernStudioIcon(icon:"arrow.uturn.forward",label:"Redo drawing",id:"advanced-modern-redo",metrics:metrics,disabled:!engine.canRedo){engine.redo()}
            ModernStudioButton(title:page == .presets ? "Save All":"Save",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-modern-save",action:onSave).frame(width:max(66,metrics.x(115)))
        }.padding(.horizontal,max(10,metrics.x(18))).frame(height:max(48,metrics.x(68))).modifier(ModernStudioPlate(radius:14))
    }
    @ViewBuilder private var pageBody:some View{switch page{case .stylus:AdvancedStylusWorkspace(engine:$engine,metrics:metrics);case .animation:AdvancedAnimationWorkspace(engine:$engine,metrics:metrics,onPageChange:onPageChange);case .importExport:AdvancedImportExportWorkspace(engine:$engine,metrics:metrics,onPageChange:onPageChange,onNativeImport:onNativeImport);case .presets:AdvancedPresetsWorkspace(engine:$engine,metrics:metrics,onPageChange:onPageChange,onSave:onSave);default:ModernStudioButton(title:"Back to Drawing Studio",icon:"arrow.left",metrics:metrics,id:"advanced-modern-back",action:onClose)}}
}
