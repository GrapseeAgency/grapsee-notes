import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// The advanced workspace is a separate native landscape surface. All routes
// receive the *same* DrawingEngine; it never owns a second drawing or fake
// imported content. The approved portrait Studio remains a separate route.
@MainActor
struct AdvancedDrawingWorkspace: View {
    // Only reference pages with completed native components are exposed.
    // Later supplied pages are added in source milestones, never fake screens.
    nonisolated static let availablePages:[AdvancedDrawingPage]=[.brushLibrary,.brushEditor,.colourStudio,.layers,.selection,.shapes,.vectorPaths,.transform,.guides,.canvasPaper,.typography,.materials,.effects,.diagrams,.stylus,.animation,.importExport,.presets]
    @Binding var engine: DrawingEngine
    let page: AdvancedDrawingPage
    let onPageChange: (AdvancedDrawingPage) -> Void
    let onClose: () -> Void
    let onSave: () -> Void
    let hasChanges:Bool
    let onNativeImport:(String)->Void
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    private var paperLayers:Bool{paper && page == .layers}
    private var paperPalette:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var useCompactWorkspace=false
    @State private var compactScrollLocked=false
    private var activeLayout:AdvancedWorkspaceLayout?{
        guard let state=engine.document.advancedToolPresetState,let id=state.activeLayoutId,let layout=state.layoutPresets.first(where:{$0.id==id})?.layout,layout.routeId==page.rawValue else{return nil};return layout
    }
    private var visibility:AdvancedLayoutVisibility{
        guard let layout=activeLayout else{return .init()};return .init(left:layout.showLeftPanel,right:layout.showRightPanel,bottom:layout.showBottomBar,guides:layout.showGuides)
    }

    var body: some View {
        VStack(spacing:0){
            if activeLayout != nil{
                HStack{Text("Custom workspace layout").font(.caption).lineLimit(1);Spacer();Button("Restore default layout"){_ = engine.clearAdvancedLayoutPreset()}.font(.caption.weight(.semibold)).padding(6).modifier(AdvancedPlate(radius:7)) .accessibilityIdentifier("advanced-layout-restore")}.padding(5)
            }
        GeometryReader { geometry in
            if geometry.size.width < geometry.size.height {
                if useCompactWorkspace{compactWorkspace(geometry.size)}else{rotationWaiting}
            } else {
                let base: CGFloat = referenceWidth(page)
                // Paper Layers has responsive native columns and a
                // scrolling header; fit the real landscape safe viewport.
                // Other workspaces retain their existing minimum-width path.
                let usableWidth = paperLayers ? geometry.size.width : max(geometry.size.width, 790)
                let metrics = AdvancedMetrics(width: usableWidth, height: geometry.size.height, reference: base)
                if usableWidth > geometry.size.width + 1 {
                    ScrollView(.horizontal, showsIndicators: true) {
                        workspacePage(metrics).frame(width: usableWidth, height: geometry.size.height)
                    }.accessibilityIdentifier("advanced-workspace-horizontal-scroll")
                } else {
                    workspacePage(metrics).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        }
        .environment(\.advancedLayoutVisibility,visibility)
        .background((paperLayers ? paperPalette.background:(page.modern ? ModernStudioTheme.background:AdvancedTheme.background)).ignoresSafeArea())
        .foregroundStyle(paperLayers ? paperPalette.text:AdvancedTheme.ink)
        .tint(paperLayers ? paperPalette.action:AdvancedTheme.olive)
        .environment(\.colorScheme, paperLayers ? scheme:.dark)
        .buttonStyle(AdvancedPress())
        .accessibilityIdentifier("advanced-workspace-" + page.rawValue)
    }

    private func referenceWidth(_ value:AdvancedDrawingPage)->CGFloat{
        switch value{
        case .colourStudio:return 1448
        case .layers,.shapes:return 1536
        default:return 1672
        }
    }

    @ViewBuilder private func workspacePage(_ metrics: AdvancedMetrics) -> some View {
        switch page {
        case .brushLibrary, .brushEditor:
            AdvancedBrushWorkspace(engine: $engine, page: page, metrics: metrics,
                                   onPageChange: onPageChange, onClose: onClose, onSave: onSave)
        case .colourStudio:
            AdvancedColourWorkspace(engine: $engine, metrics: metrics,
                                    onPageChange: onPageChange, onClose: onClose, onSave: onSave)
        case .layers,.selection,.shapes,.vectorPaths,.transform,.guides,.canvasPaper,.typography,.materials,.effects,.diagrams:
            AdvancedCanvasWorkspace(engine:$engine,page:page,metrics:metrics,onPageChange:onPageChange,onClose:onClose,onSave:onSave)
        case .stylus,.animation,.importExport,.presets:
            AdvancedModernWorkspace(engine:$engine,page:page,metrics:metrics,hasChanges:hasChanges,onPageChange:onPageChange,onClose:onClose,onSave:onSave,onNativeImport:onNativeImport)
        }
    }

    /// Explicit fallback for an actual portrait window refused landscape by iOS.
    /// It reuses the real workspace and engine, not an alternate mock interface.
    private func compactWorkspace(_ viewport:CGSize)->some View{
        let width=max(790,viewport.width)
        let height=max(560,min(840,viewport.height-52))
        let metrics=AdvancedMetrics(width:width,height:height,reference:referenceWidth(page))
        return ScrollViewReader{proxy in
            VStack(spacing:0){
                HStack(spacing:3){
                    Button(action:onClose){Image(systemName:"arrow.left").frame(width:40,height:42)}.accessibilityLabel("Back to Drawing Studio").accessibilityIdentifier("advanced-compact-back")
                    ForEach(["Tools","Canvas","Inspector"],id:\.self){target in
                        Button {
                            if UIAccessibility.isReduceMotionEnabled {proxy.scrollTo("compact-"+target,anchor:.center)}
                            else {withAnimation(.easeOut(duration:0.18)){proxy.scrollTo("compact-"+target,anchor:.center)}}
                        } label:{Image(systemName:target=="Tools" ? "paintbrush":target=="Canvas" ? "rectangle.inset.filled":"slider.horizontal.3").frame(width:42,height:42)}
                        .accessibilityLabel("Show "+target).accessibilityIdentifier("advanced-compact-jump-"+target.lowercased())
                    }
                    Spacer(minLength:1)
                    Button{compactScrollLocked.toggle()}label:{Image(systemName:compactScrollLocked ? "lock.fill":"lock.open").frame(width:42,height:42).modifier(AdvancedPlate(selected:compactScrollLocked,radius:7))}
                        .accessibilityLabel(compactScrollLocked ? "Unlock workspace scrolling":"Lock scrolling for drawing").accessibilityIdentifier("advanced-compact-lock-scroll").accessibilityAddTraits(compactScrollLocked ? .isSelected:[])
                    if paperLayers{
                        Button(action:onSave){
                            Text("Save").font(GrapseePaperTypography.font(12,bold:true)).foregroundStyle(paperPalette.onPrimary)
                                .frame(width:46,height:30).background(paperPalette.primaryFill,in:RoundedRectangle(cornerRadius:10))
                                .frame(minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-compact-save")
                    }
                    Button{useCompactWorkspace=false;compactScrollLocked=false}label:{Image(systemName:"iphone.landscape").frame(width:42,height:42)}
                        .accessibilityLabel("Return to rotation guidance").accessibilityIdentifier("advanced-compact-rotation-wait")
                }.padding(.horizontal,5).modifier(AdvancedPlate(radius:8))
                ScrollView([.horizontal,.vertical],showsIndicators:true){
                    workspacePage(metrics).frame(width:width,height:height)
                        .background{HStack(spacing:0){ForEach(["Tools","Canvas","Inspector"],id:\.self){target in Color.clear.frame(maxWidth:.infinity).id("compact-"+target)}}.accessibilityHidden(true)}
                        .background{CompactScrollGate(locked:compactScrollLocked).frame(width:1,height:1).allowsHitTesting(false)}
                }.accessibilityIdentifier("advanced-compact-workspace-scroll")
            }
        }

    }

    private var rotationWaiting: some View {
        VStack(spacing: 20) {
            AdvancedBrandLeaf().frame(width: 66, height: 66)
            Image(systemName: "iphone.landscape").font(.system(size: 48, weight: .light))
                .foregroundStyle(AdvancedTheme.glyph)
            Text("Drawing Studio workspace").font(.system(size: 24, weight: .semibold, design: .serif))
            Text("Rotate to landscape to work with the advanced tools.")
                .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(AdvancedTheme.secondary)
            Button{useCompactWorkspace=true;compactScrollLocked=false}label:{
                Label("Use compact workspace",systemImage:"rectangle.split.2x2").padding(14).modifier(AdvancedPlate(selected:true,radius:14))
            }.accessibilityIdentifier("advanced-rotation-compact")
            Text("If the system cannot rotate, scroll the same native tools and lock scrolling when drawing.").font(.caption).multilineTextAlignment(.center).foregroundStyle(AdvancedTheme.secondary)
            Button(action: onClose) {
                Label("Back to Drawing Studio", systemImage: "arrow.left").padding(14)
                    .modifier(AdvancedPlate(selected: false, radius: 14))
            }.accessibilityIdentifier("advanced-rotation-back")
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


/// Lock only the oversized workspace's pan recognizer. Environment scrollDisabled
/// would also disable every nested layer list and inspector, stranding short screens.
private struct CompactScrollGate:UIViewRepresentable {
    let locked:Bool
    final class Probe:UIView {
        weak var owned:UIScrollView?
        var desired=false,original=true
        override func didMoveToWindow(){super.didMoveToWindow();apply()}
        override func didMoveToSuperview(){super.didMoveToSuperview();apply()}
        func apply(){
            var candidate=superview
            while let view=candidate {
                if let scroll=view as? UIScrollView {
                    if owned !== scroll {releaseLock();if desired {owned=scroll;original=scroll.panGestureRecognizer.isEnabled}}
                    if desired {scroll.panGestureRecognizer.isEnabled=false} else {releaseLock()}
                    return
                }
                candidate=view.superview
            }
            releaseLock()
        }
        func releaseLock(){if let owned {owned.panGestureRecognizer.isEnabled=original};owned=nil}
    }
    func makeUIView(context:Context)->Probe{let p=Probe();p.isUserInteractionEnabled=false;p.isAccessibilityElement=false;return p}
    func updateUIView(_ probe:Probe,context:Context){probe.desired=locked;probe.apply();DispatchQueue.main.async{[weak probe] in probe?.apply()}}
    static func dismantleUIView(_ view:Probe,coordinator:()){view.releaseLock()}
}


struct AdvancedLayoutVisibility:Equatable{
    var left=true,right=true,bottom=true,guides=true
}
private struct AdvancedLayoutVisibilityKey:EnvironmentKey{
    static let defaultValue=AdvancedLayoutVisibility()
}
extension EnvironmentValues{
    var advancedLayoutVisibility:AdvancedLayoutVisibility{
        get{self[AdvancedLayoutVisibilityKey.self]}
        set{self[AdvancedLayoutVisibilityKey.self]=newValue}
    }
}

struct AdvancedMetrics {
    let width: CGFloat
    let height: CGFloat
    let reference: CGFloat
    var unit: CGFloat { width / reference }
    var compact: Bool { height < 490 || width < 920 }
    func x(_ px: CGFloat) -> CGFloat { px * unit }
    func font(_ px: CGFloat, floor: CGFloat = 11) -> CGFloat { max(floor, px * unit) }
    func hit(_ px: CGFloat = 48) -> CGFloat { max(compact ? 38 : 42, x(px)) }
    func panel(_ fraction: CGFloat, floor: CGFloat = 100) -> CGFloat { max(floor, width * fraction) }
    var gap: CGFloat { max(5, x(12)) }
    var edge: CGFloat { max(6, x(12)) }
}

enum AdvancedTheme {
    static let background = Color(red: 8.0/255, green: 15.0/255, blue: 14.0/255)
    static let panel = Color(red: 12.0/255, green: 20.0/255, blue: 17.0/255)
    static let raised = Color(red: 21.0/255, green: 29.0/255, blue: 24.0/255)
    static let paper = Color(red: 13.0/255, green: 20.0/255, blue: 20.0/255)
    static let ink = Color(red: 0.97, green: 0.93, blue: 0.84)
    static let secondary = Color(red: 0.80, green: 0.79, blue: 0.71)
    static let glyph = Color(red: 1, green: 0.91, blue: 0.65)
    static let border = Color(red: 0.43, green: 0.42, blue: 0.32)
    static let olive = Color(red: 0.63, green: 0.72, blue: 0.19)
    static let selectedBottom = Color(red: 0.19, green: 0.25, blue: 0.055)
    static func colour(_ hex: String) -> Color {
        let n = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xF4E9D2
        return Color(red: Double((n >> 16) & 255)/255,
                     green: Double((n >> 8) & 255)/255,
                     blue: Double(n & 255)/255)
    }
}

// Scoped to Grapsee Paper Layers' existing overlays. No other advanced
// workspace or legacy theme opts into these palette/target changes.
private struct AdvancedPaperLayerOverlayKey:EnvironmentKey{static let defaultValue=false}
extension EnvironmentValues{
    var advancedPaperLayerOverlay:Bool{
        get{self[AdvancedPaperLayerOverlayKey.self]}
        set{self[AdvancedPaperLayerOverlayKey.self]=newValue}
    }
}
struct AdvancedOverlayAppearance:DynamicProperty{
    @Environment(\.advancedPaperLayerOverlay) var enabled
    @Environment(\.colorScheme) private var scheme
    var palette:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var ink:Color{enabled ? palette.text:AdvancedTheme.ink}
    var glyph:Color{enabled ? palette.action:AdvancedTheme.glyph}
    var accent:Color{enabled ? palette.primaryFill:AdvancedTheme.olive}
    var divider:Color{enabled ? palette.divider:AdvancedTheme.border.opacity(0.68)}
}

struct AdvancedPlate: ViewModifier {
    var appearance=AdvancedOverlayAppearance()
    var selected = false
    var radius: CGFloat = 12
    var subtle = false
    var glow = false
    func body(content: Content) -> some View {
        let shades: [Color] = selected ?
            [Color(red: 0.37, green: 0.45, blue: 0.11), AdvancedTheme.selectedBottom, Color(red: 0.13, green: 0.18, blue: 0.04)] :
            [subtle ? AdvancedTheme.panel : AdvancedTheme.raised, AdvancedTheme.panel, AdvancedTheme.background]
        content.background {
            if appearance.enabled{
                RoundedRectangle(cornerRadius:radius).fill(selected ? appearance.palette.tint:appearance.palette.surface)
            }else{
                RoundedRectangle(cornerRadius: radius).fill(
                    LinearGradient(colors: shades, startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }.overlay {
            RoundedRectangle(cornerRadius: radius).strokeBorder(
                appearance.enabled ? (selected ? appearance.palette.action:appearance.palette.divider):
                    (selected ? AdvancedTheme.glyph : AdvancedTheme.border.opacity(subtle ? 0.68 : 0.9)),
                lineWidth: selected ? 1.15 : 0.7)
        }.shadow(color: !appearance.enabled && glow && selected ? AdvancedTheme.olive.opacity(0.27) : .clear, radius: 5)
    }
}

struct AdvancedPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
    }
}

struct AdvancedPanel<Content: View>: View {
    let metrics: AdvancedMetrics
    let id: String
    var padding: CGFloat = 10
    private let content: Content
    init(metrics:AdvancedMetrics,id:String,padding:CGFloat=10,@ViewBuilder content:()->Content){
        self.metrics=metrics;self.id=id;self.padding=padding;self.content=content()
    }
    var body: some View {
        content.padding(max(5, metrics.x(padding)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(AdvancedPlate(radius: max(11,metrics.x(20)), subtle: true))
            .accessibilityElement(children: .contain).accessibilityIdentifier(id)
    }
}

struct AdvancedBrandLeaf: View {
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            guard side > 0 else { return }
            let x = (size.width - side) / 2, y = (size.height - side) / 2
            var clipped = context
            clipped.clip(to: Path(CGRect(x:x,y:y,width:side,height:side)))
            // Original isolated leaf from the accepted shared artwork atlas.
            clipped.draw(clipped.resolve(Image("drawing_glyph_atlas")),
                         in: CGRect(x:x-3*side,y:y-3*side,width:6*side,height:6*side))
        }.accessibilityHidden(true)
    }
}

struct AdvancedTitle<Accessory: View>: View {
    let title: String
    var symbol: String? = nil
    let metrics: AdvancedMetrics
    private let accessory: Accessory
    init(title:String,symbol:String?=nil,metrics:AdvancedMetrics,@ViewBuilder accessory:()->Accessory){
        self.title=title;self.symbol=symbol;self.metrics=metrics;self.accessory=accessory()
    }
    var body: some View {
        HStack(spacing: metrics.x(12)) {
            if let symbol { Image(systemName: symbol).font(.system(size:metrics.font(24,floor:15))).foregroundStyle(AdvancedTheme.glyph) }
            Text(title).font(.system(size: metrics.font(21,floor:14),weight:.semibold,design:.serif))
                .lineLimit(1).minimumScaleFactor(0.68)
            Spacer(minLength: 3)
            accessory
        }.frame(minHeight: metrics.hit(40))
    }
}

struct AdvancedHeader<Trailing: View>: View {
    let title: String
    var symbol: String? = nil
    let metrics: AdvancedMetrics
    let onClose: () -> Void
    private let trailing: Trailing
    init(title:String,symbol:String?=nil,metrics:AdvancedMetrics,onClose:@escaping()->Void,@ViewBuilder trailing:()->Trailing){
        self.title=title;self.symbol=symbol;self.metrics=metrics;self.onClose=onClose;self.trailing=trailing()
    }
    var body: some View {
        HStack(spacing: max(9,metrics.x(18))) {
            AdvancedIconButton(symbol: "arrow.left", label: "Back to Drawing Studio", id: "advanced-header-back",
                               metrics: metrics, action: onClose)
            HStack(spacing: metrics.x(10)) {
                AdvancedBrandLeaf().frame(width: metrics.x(57),height: metrics.x(62))
                VStack(alignment: .leading,spacing: 1) {
                    Text("Grapsee Notes").font(.system(size:metrics.font(24,floor:14),weight:.semibold,design:.serif))
                    Text("Drawing Studio").font(.system(size:metrics.font(17,floor:10),design:.serif))
                }.lineLimit(1).minimumScaleFactor(0.7)
            }.frame(width: max(135,metrics.x(225)), alignment: .leading)
            Rectangle().fill(AdvancedTheme.glyph.opacity(0.7)).frame(width: 0.7,height: metrics.x(41))
            if let symbol { Image(systemName:symbol).font(.system(size:metrics.font(30,floor:18))).foregroundStyle(AdvancedTheme.glyph) }
            Text(title).font(.system(size:metrics.font(33,floor:18),weight:.semibold,design:.serif))
                .lineLimit(1).minimumScaleFactor(0.56).layoutPriority(1)
            Spacer(minLength: 3)
            trailing
        }.padding(.horizontal, max(10,metrics.x(25)))
            .frame(height: max(48,metrics.x(82)))
    }
}

struct AdvancedIconButton: View {
    var appearance=AdvancedOverlayAppearance()
    let symbol: String
    let label: String
    let id: String
    let metrics: AdvancedMetrics
    var selected = false
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName:symbol).font(.system(size:metrics.font(24,floor:16),weight:.medium))
                .foregroundStyle(appearance.glyph)
                .frame(width: max(33,metrics.x(48)), height:max(33,metrics.x(48)))
                .modifier(AdvancedPlate(selected:selected,radius:metrics.hit(50)/2,subtle:true,glow:selected))
                .frame(minWidth:appearance.enabled ? max(44,metrics.hit()):metrics.hit(),minHeight:appearance.enabled ? max(44,metrics.hit()):metrics.hit()).contentShape(Rectangle())
        }.disabled(disabled).opacity(disabled ? 0.48 : 1)
            .accessibilityIdentifier(id).accessibilityLabel(label)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AdvancedChip: View {
    var appearance=AdvancedOverlayAppearance()
    let title: String
    var symbol: String? = nil
    let metrics: AdvancedMetrics
    var selected = false
    var id = ""
    var minimum: CGFloat = 40
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: max(5,metrics.x(8))) {
                if let symbol { Image(systemName:symbol).font(.system(size:metrics.font(21,floor:14))) }
                Text(title).font(.system(size:metrics.font(17,floor:11),weight:selected ? .semibold:.regular,design:.serif))
                    .lineLimit(1).minimumScaleFactor(0.62)
            }.foregroundStyle(appearance.ink)
                .padding(.horizontal,max(5,metrics.x(13)))
                .frame(maxWidth:.infinity,minHeight:max(appearance.enabled ? 44:(metrics.compact ? 34:38),metrics.x(minimum)))
                .modifier(AdvancedPlate(selected:selected,radius:max(9,metrics.x(22)),subtle:true,glow:selected))
                .contentShape(Rectangle())
        }.accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
}

struct AdvancedRule: View {
    var appearance=AdvancedOverlayAppearance()
    var body: some View {
        Rectangle().fill(appearance.divider).frame(height:0.6).accessibilityHidden(true)
    }
}

struct AdvancedMenu<Value: Hashable>: View {
    var appearance=AdvancedOverlayAppearance()
    let title: String
    let values: [Value]
    let selected: Value
    let label: (Value) -> String
    let onPick: (Value) -> Void
    let metrics: AdvancedMetrics
    var id = ""
    var body: some View {
        Menu {
            ForEach(values,id:\.self) { value in
                Button { onPick(value) } label: {
                    if value == selected { Label(label(value),systemImage:"checkmark") }
                    else { Text(label(value)) }
                }
            }
        } label: {
            HStack(spacing:5) {
                Text(title.isEmpty ? label(selected) : title+": "+label(selected))
                    .font(.system(size:metrics.font(17,floor:11),design:.serif)).lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength:2)
                Image(systemName:"chevron.down").font(.system(size:metrics.font(13,floor:10),weight:.semibold))
            }.padding(.horizontal,8).frame(minHeight:appearance.enabled ? max(44,metrics.hit(38)):metrics.hit(38))
                .modifier(AdvancedPlate(radius:9,subtle:true)).contentShape(Rectangle())
        }.accessibilityIdentifier(id)
    }
}

struct AdvancedValueSlider: View {
    var appearance=AdvancedOverlayAppearance()
    let title: String
    @Binding var value: Double
    let bounds: ClosedRange<Double>
    let step: Double
    let metrics: AdvancedMetrics
    let id: String
    var displayScale: Double = 1
    var suffix = "%"
    var stacked = false
    var onEditingChanged:(Bool)->Void={_ in}

    private var reading: Binding<Double> {
        Binding(get: {value*displayScale}, set: {new in
            guard new.isFinite,displayScale != 0 else{return}
            value=min(bounds.upperBound,max(bounds.lowerBound,new/displayScale))
        })
    }
    var body: some View {
        if stacked {
            VStack(alignment:.leading,spacing:2) {
                HStack { titleView; Spacer(); numericView }
                track
            }
        } else {
            HStack(spacing: max(5,metrics.x(10))) {
                titleView.frame(width:max(63,metrics.x(108)),alignment:.leading)
                track
                numericView.frame(width:max(58,metrics.x(76)))
            }
        }
    }
    private var titleView: some View {
        Text(title).font(.system(size:metrics.font(17,floor:11),design:.serif)).lineLimit(1).minimumScaleFactor(0.65)
    }
    private var numericView: some View {
        HStack(spacing:2) {
            TextField(title,value:reading,format:.number.precision(.fractionLength(0...2)).grouping(.never))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .font(.system(size:metrics.font(16,floor:11),design:.serif))
                .foregroundStyle(appearance.ink)
                .accessibilityIdentifier(id+"-value")
            if !suffix.isEmpty { Text(suffix).font(.system(size:metrics.font(14,floor:10),design:.serif)) }
        }.padding(.horizontal,5).frame(width:max(54,metrics.x(74)),height:max(appearance.enabled ? 44:26,metrics.x(30)))
            .modifier(AdvancedPlate(radius:7,subtle:true))
    }
    private var track: some View {
        Slider(value:$value,in:bounds,step:step,onEditingChanged:onEditingChanged).tint(appearance.accent)
            .frame(minHeight:max(appearance.enabled ? 44:24,metrics.x(30))).contentShape(Rectangle())
            .accessibilityLabel(title).accessibilityIdentifier(id)
    }
}

struct AdvancedToggle: View {
    var appearance=AdvancedOverlayAppearance()
    let title: String
    @Binding var value: Bool
    let metrics: AdvancedMetrics
    let id: String
    var body: some View {
        Toggle(isOn:$value) {
            Text(title).font(.system(size:metrics.font(17,floor:11),design:.serif))
        }.tint(appearance.accent).frame(minHeight:appearance.enabled ? max(44,metrics.hit(40)):metrics.hit(40))
            .accessibilityIdentifier(id)
    }
}

struct AdvancedRail: View {
    let page: AdvancedDrawingPage
    let metrics: AdvancedMetrics
    let onPage: (AdvancedDrawingPage) -> Void
    let onClose: () -> Void
    var onEffects: (() -> Void)? = nil
    var onMore: (() -> Void)? = nil
    var onPalettes: (() -> Void)? = nil
    var selectedOverride: String? = nil
    private struct Item: Identifiable {
        let id: String, title: String, icon: String
        let destination: AdvancedDrawingPage?
    }
    private var items:[Item] {[
        .init(id:"canvas",title:"Canvas",icon:"pencil",destination:nil),
        .init(id:"brushes",title:"Brushes",icon:"paintbrush.pointed",destination:.brushLibrary),
        .init(id:"layers",title:"Layers",icon:"square.3.layers.3d",destination:.layers),
        .init(id:"colour",title:"Colour",icon:"paintpalette",destination:.colourStudio),
        .init(id:"palettes",title:"Palettes",icon:"square.grid.2x2",destination:.colourStudio),
        .init(id:"shapes",title:"Shapes",icon:"square.on.circle",destination:.shapes),
        .init(id:"selection",title:"Selection",icon:"square.dashed",destination:.selection),
        .init(id:"transform",title:"Transform",icon:"arrow.up.and.down.and.arrow.left.and.right",destination:.transform),
        .init(id:"guides",title:"Guides",icon:"ruler",destination:.guides),
        .init(id:"text",title:"Text",icon:"textformat",destination:.typography),
        .init(id:"effects",title:"Effects",icon:"wand.and.stars",destination:nil),
        .init(id:"more",title:"More",icon:"ellipsis",destination:nil)
    ]}
    var body: some View {
        AdvancedPanel(metrics:metrics,id:"advanced-navigation-rail",padding:6) {
            ScrollView(.vertical,showsIndicators:false) {
                VStack(spacing: 2) {
                    ForEach(items) { item in railItem(item) }
                    Image("advanced_colour_rail_foliage").resizable().scaledToFit()
                        .frame(height:metrics.x(172)).accessibilityHidden(true).allowsHitTesting(false)
                }
            }
        }
    }
    private func railItem(_ item:Item)->some View {
        let selected: Bool = selectedOverride.map{$0==item.id} ?? (item.destination == page && item.id != "palettes")
        return Button {
            if item.id=="palettes",let onPalettes {onPalettes()}
            else if let destination=item.destination { onPage(destination) }
            else if item.id=="canvas" { onClose() }
            else if item.id=="effects" { onEffects?() }
            else { onMore?() }
        } label: {
            HStack(spacing:max(6,metrics.x(14))) {
                Image(systemName:item.icon).font(.system(size:metrics.font(25,floor:16))).foregroundStyle(AdvancedTheme.glyph)
                Text(item.title).font(.system(size:metrics.font(18,floor:11),design:.serif))
                    .lineLimit(1).minimumScaleFactor(0.58)
                Spacer(minLength:0)
            }.padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:metrics.hit(58))
                .background {
                    if selected { Color.clear.modifier(AdvancedPlate(selected:true,radius:10,glow:true)) }
                }.contentShape(Rectangle())
        }.disabled((item.id=="effects" && onEffects == nil) || (item.id=="more" && onMore == nil))
            .accessibilityIdentifier("advanced-rail-"+item.id).accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityHint(item.destination.map{AdvancedDrawingWorkspace.availablePages.contains($0) ? "Open advanced workspace":"Open the existing Drawing Studio tool"} ?? "")
    }
}

struct AdvancedDataFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json,.data] }
    let data: Data
    init(_ data: Data) { self.data=data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes=configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data=bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}
