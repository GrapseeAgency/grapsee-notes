import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// One real pending-navigation decision for the two static Paper workspaces.
// A proposal captures its exact current draft/document; a stale callback cannot
// commit or discard a different draft. No provider is installed by legacy pages.
@MainActor
struct PaperPreviewExitDecision {
    let title:String
    let message:String
    let canApply:Bool
    let canDiscard:Bool
    let showsApply:Bool
    let apply:()->Bool
    let discard:()->Bool
    let afterAction:()->Void
    init(title:String,message:String,canApply:Bool,canDiscard:Bool=true,showsApply:Bool=true,apply:@escaping()->Bool,discard:@escaping()->Bool,afterAction:@escaping()->Void={}){
        self.title=title;self.message=message;self.canApply=canApply;self.canDiscard=canDiscard;self.showsApply=showsApply
        self.apply=apply;self.discard=discard;self.afterAction=afterAction
    }
}

@MainActor
final class PaperPreviewExitGate:ObservableObject {
    @Published var presented=false
    @Published private(set) var title=""
    @Published private(set) var message=""
    @Published private(set) var canApply=false
    @Published private(set) var canDiscard=true
    @Published private(set) var showsApply=true
    var requestID:UUID?{pending?.id}
    var hasPending:Bool{pending != nil}
    private var owner:UUID?
    private var proposal:(()->PaperPreviewExitDecision?)?
    private struct Pending {
        let id=UUID()
        let owner:UUID
        let decision:PaperPreviewExitDecision
        let action:()->Void
    }
    private var pending:Pending?

    func register(owner:UUID,proposal:@escaping()->PaperPreviewExitDecision?){
        if self.owner != owner{stay()}
        self.owner=owner;self.proposal=proposal
    }
    func unregister(owner:UUID){
        guard self.owner==owner else{return}
        self.owner=nil;proposal=nil;stay()
    }
    func request(_ action:@escaping()->Void){
        guard pending==nil else{return}
        guard let owner,let decision=proposal?() else{action();return}
        pending=Pending(owner:owner,decision:decision,action:action)
        title=decision.title;message=decision.message;canApply=decision.canApply;canDiscard=decision.canDiscard;showsApply=decision.showsApply;presented=true
    }
    // Refresh readiness only for this still-presented proposal. The original
    // exact apply/discard closure remains the final change/identity guard.
    func refresh(owner:UUID){
        guard presented,let request=pending,request.owner==owner,self.owner==owner else{return}
        let latest=proposal?()
        if !request.decision.canDiscard{
            // A completed/failed pixel operation clears its progress-only
            // decision, but never executes the earlier rejected navigation.
            if latest?.canDiscard != false{stay()}
            return
        }
        canApply=latest?.canApply ?? false
    }
    func stay(){pending=nil;presented=false}
    func stay(requestID:UUID?){guard let requestID,pending?.id==requestID else{return};stay()}
    func nativeDismissed(requestID:UUID?){
        guard let requestID,pending?.id==requestID else{return}
        // Preserve the existing native action/dismiss ordering. The actual
        // rendered onChange below clears only this exact proposal.
        presented=false
    }
    func finish(requestID:UUID?,apply:Bool){
        guard let requestID,let request=pending,request.id==requestID,request.owner==owner else{return}
        let accepted=apply ? (showsApply && canApply && request.decision.apply()):(canDiscard && request.decision.discard())
        stay(requestID:requestID)
        if accepted{
            request.action()
            // Apply and a deferred Undo may coalesce into the same SwiftUI
            // observed model keys. Synchronize the original live owner from
            // the actual final engine, not from the intermediate committed draft.
            if owner==request.owner{request.decision.afterAction()}
        }
    }
}
private struct PaperPreviewExitGateKey:EnvironmentKey{static let defaultValue:PaperPreviewExitGate?=nil}
extension EnvironmentValues{
    var paperPreviewExitGate:PaperPreviewExitGate?{
        get{self[PaperPreviewExitGateKey.self]}
        set{self[PaperPreviewExitGateKey.self]=newValue}
    }
}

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
    private var paperWorkspace:Bool{paper && [.layers,.brushLibrary,.brushEditor,.selection,.colourStudio,.shapes,.vectorPaths,.transform,.guides,.canvasPaper,.typography,.materials,.effects,.diagrams,.stylus,.animation,.importExport,.presets].contains(page)}
    private var paperPalette:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @StateObject private var previewExitGate=PaperPreviewExitGate()
    @State private var useCompactWorkspace=false
    @State private var compactScrollLocked=false
    @State private var compactPanes=Set<String>()
    private var activeLayout:AdvancedWorkspaceLayout?{
        guard let state=engine.document.advancedToolPresetState,let id=state.activeLayoutId,let layout=state.layoutPresets.first(where:{$0.id==id})?.layout,layout.routeId==page.rawValue else{return nil};return layout
    }
    private var visibility:AdvancedLayoutVisibility{
        guard let layout=activeLayout else{return .init()};return .init(left:layout.showLeftPanel,right:layout.showRightPanel,bottom:layout.showBottomBar,guides:layout.showGuides)
    }

    var body: some View {
        let requestID=previewExitGate.requestID
        return VStack(spacing:0){
            if activeLayout != nil{
                HStack{Text("Custom workspace layout").font(.caption).lineLimit(1);Spacer();Button("Restore default layout"){protectingPaperPreview{_ = engine.clearAdvancedLayoutPreset()}}.font(.caption.weight(.semibold)).padding(6).modifier(AdvancedPlate(radius:7)) .accessibilityIdentifier("advanced-layout-restore")}.padding(5)
            }
        GeometryReader { geometry in
            if geometry.size.width < geometry.size.height {
                if useCompactWorkspace{compactWorkspace(geometry.size)}else{rotationWaiting}
            } else {
                let base: CGFloat = referenceWidth(page)
                // Paper Layers has responsive native columns and a
                // scrolling header; fit the real landscape safe viewport.
                // Other workspaces retain their existing minimum-width path.
                let usableWidth = paperWorkspace ? geometry.size.width : max(geometry.size.width, 790)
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
        .background((paperWorkspace ? paperPalette.background:(page.modern ? ModernStudioTheme.background:AdvancedTheme.background)).ignoresSafeArea())
        .foregroundStyle(paperWorkspace ? paperPalette.text:AdvancedTheme.ink)
        .tint(paperWorkspace ? paperPalette.action:AdvancedTheme.olive)
        .environment(\.colorScheme, paperWorkspace ? scheme:.dark)
        .environment(\.advancedPaperLayerOverlay,paperWorkspace)
        .environment(\.paperPreviewExitGate,paperWorkspace ? previewExitGate:nil)
        .buttonStyle(AdvancedPress())
        // The route is a real accessible container. Preserve the native
        // identities of its Back, Save, inspector and canvas descendants.
        .accessibilityElement(children:.contain)
        .accessibilityIdentifier("advanced-workspace-" + page.rawValue)
        .confirmationDialog(previewExitGate.title,isPresented:Binding(get:{previewExitGate.presented && previewExitGate.requestID==requestID},set:{shown in if !shown{previewExitGate.nativeDismissed(requestID:requestID)}}),titleVisibility:.visible){
            if previewExitGate.canDiscard{
                if previewExitGate.showsApply{
                    Button("Apply & continue"){previewExitGate.finish(requestID:requestID,apply:true)}.disabled(!previewExitGate.canApply)
                        .accessibilityIdentifier("paper-preview-apply-continue")
                }
                Button("Discard preview",role:.destructive){previewExitGate.finish(requestID:requestID,apply:false)}
                    .accessibilityIdentifier("paper-preview-discard")
            }
            Button("Stay here",role:.cancel){previewExitGate.stay(requestID:requestID)}
                .accessibilityIdentifier("paper-preview-stay")
        }message:{Text(previewExitGate.message)}
        .onChange(of:previewExitGate.presented){shown in
            if !shown && !previewExitGate.presented{previewExitGate.stay(requestID:requestID)}
        }
    }

    private func referenceWidth(_ value:AdvancedDrawingPage)->CGFloat{
        switch value{
        case .colourStudio:return 1448
        case .layers,.shapes:return 1536
        default:return 1672
        }
    }

    private func protectingPaperPreview(_ action:@escaping()->Void){
        if paperWorkspace{previewExitGate.request(action)}else{action()}
    }
    private func openWorkspacePage(_ destination:AdvancedDrawingPage){
        protectingPaperPreview{onPageChange(destination)}
    }
    private func closeWorkspace(){protectingPaperPreview(onClose)}
    private func saveWorkspace(){protectingPaperPreview(onSave)}

    @ViewBuilder private func workspacePage(_ metrics: AdvancedMetrics) -> some View {
        switch page {
        case .brushLibrary, .brushEditor:
            AdvancedBrushWorkspace(engine: $engine, page: page, metrics: metrics,
                                   onPageChange: openWorkspacePage, onClose: closeWorkspace, onSave: saveWorkspace)
        case .colourStudio:
            AdvancedColourWorkspace(engine: $engine, metrics: metrics,
                                    onPageChange: openWorkspacePage, onClose: closeWorkspace, onSave: saveWorkspace)
        case .layers,.selection,.shapes,.vectorPaths,.transform,.guides,.canvasPaper,.typography,.materials,.effects,.diagrams:
            AdvancedCanvasWorkspace(engine:$engine,page:page,metrics:metrics,onPageChange:openWorkspacePage,onClose:closeWorkspace,onSave:saveWorkspace)
        case .stylus,.animation,.importExport,.presets:
            AdvancedModernWorkspace(engine:$engine,page:page,metrics:metrics,hasChanges:hasChanges,onPageChange:openWorkspacePage,onClose:closeWorkspace,onSave:saveWorkspace,onNativeImport:onNativeImport)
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
                compactHeader(proxy)
                ScrollView([.horizontal,.vertical],showsIndicators:true){
                    workspacePage(metrics).frame(width:width,height:height)
                        .environment(\.advancedCompactPaneAnchors,true)
                        .onPreferenceChange(AdvancedCompactPanePreference.self){compactPanes=$0}
                        .background{compactFallbackAnchors(width:width).accessibilityHidden(true)}
                        .background{CompactScrollGate(locked:compactScrollLocked).frame(width:1,height:1).allowsHitTesting(false)}
                }.accessibilityIdentifier("advanced-compact-workspace-scroll")
            }
        }.onDisappear{compactPanes=[]}

    }

    private func compactCanJump(_ target:String)->Bool{
        if !compactPanes.isEmpty{return compactPanes.contains(target)}
        // Detailed/legacy layouts retain their existing fallback sections.
        // Custom layout presets never pretend a hidden panel is present.
        if target=="Tools"{return visibility.left}
        if target=="Inspector"{return visibility.right}
        return true
    }
    private func compactJump(_ target:String,proxy:ScrollViewProxy){
        guard compactCanJump(target) else{return}
        let destination=(compactPanes.contains(target) ? "compact-pane-":"compact-fallback-")+target
        if UIAccessibility.isReduceMotionEnabled{proxy.scrollTo(destination,anchor:.center)}
        else{withAnimation(.easeOut(duration:0.18)){proxy.scrollTo(destination,anchor:.center)}}
    }
    private func compactIcon(_ glyph:String)->some View{
        Image(systemName:glyph).frame(width:44,height:44).contentShape(Rectangle())
    }
    private func compactHeader(_ proxy:ScrollViewProxy)->some View{
        HStack(spacing:0){
            Button(action:closeWorkspace){compactIcon("arrow.left")}
                .accessibilityLabel("Back to Drawing Studio").accessibilityIdentifier("advanced-compact-back")
            // Pin Back and the actual Save. On narrow portrait windows only
            // the middle controls scroll; no overlapping or sub-44pt targets.
            ScrollView(.horizontal,showsIndicators:true){
                HStack(spacing:2){
                    ForEach(["Tools","Canvas","Inspector"],id:\.self){target in
                        Button{compactJump(target,proxy:proxy)}label:{
                            compactIcon(target=="Tools" ? "paintbrush":target=="Canvas" ? "rectangle.inset.filled":"slider.horizontal.3")
                        }.disabled(!compactCanJump(target)).accessibilityLabel("Show "+target)
                            .accessibilityIdentifier("advanced-compact-jump-"+target.lowercased())
                    }
                    Button{compactScrollLocked.toggle()}label:{
                        compactIcon(compactScrollLocked ? "lock.fill":"lock.open")
                            .modifier(AdvancedPlate(selected:compactScrollLocked,radius:7))
                    }.accessibilityLabel(compactScrollLocked ? "Unlock workspace scrolling":"Lock scrolling for drawing")
                        .accessibilityIdentifier("advanced-compact-lock-scroll").accessibilityAddTraits(compactScrollLocked ? .isSelected:[])
                    Button{protectingPaperPreview{useCompactWorkspace=false;compactScrollLocked=false;compactPanes=[]}}label:{compactIcon("iphone.landscape")}
                        .accessibilityLabel("Return to rotation guidance").accessibilityIdentifier("advanced-compact-rotation-wait")
                }.padding(.horizontal,2)
            }.frame(minHeight:44).accessibilityIdentifier("advanced-compact-header-scroll")
            if paperWorkspace{
                Button(action:saveWorkspace){
                    Text("Save").font(GrapseePaperTypography.font(12,bold:true)).foregroundStyle(paperPalette.onPrimary)
                        .frame(width:46,height:30).background(paperPalette.primaryFill,in:RoundedRectangle(cornerRadius:10))
                        .frame(width:50,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Save drawing").accessibilityIdentifier("paper-compact-save")
            }
        }.padding(.horizontal,5).modifier(AdvancedPlate(radius:8))
    }
    private func compactFallbackAnchors(width:CGFloat)->some View{
        // Detailed/legacy layouts that do not publish genuine Paper pane
        // anchors retain their actual historical left-to-right pane order.
        // A normal mirrored Paper layout uses its real pane IDs instead.
        let mirror=paperWorkspace && !compactPanes.isEmpty && engine.document.advancedInputSettings?.drawingHand=="left"
        let order=mirror ? ["Inspector","Canvas","Tools"]:["Tools","Canvas","Inspector"]
        let rail:CGFloat=visibility.left ? (page == .layers ? 57:58):0
        let standard=max(206,min(270,width*0.307))
        let inspector:CGFloat=visibility.right ? (page == .layers ? max(238,width*0.305):page == .colourStudio ? max(standard,270):standard):0
        func paneWidth(_ pane:String)->CGFloat{
            if !paperWorkspace{return width/3}
            if pane=="Tools"{return max(1,rail)}
            if pane=="Inspector"{return max(1,inspector)}
            return max(1,width-rail-inspector)
        }
        return HStack(spacing:0){
            ForEach(order,id:\.self){target in
                Color.clear.frame(width:paneWidth(target)).id("compact-fallback-"+target)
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
            Button(action: closeWorkspace) {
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


/// Paper landscape chrome used across the actual creative workspace routes.
/// The editor supplies its own real state/actions: zoom always controls the
/// displayed preview/canvas, Undo/Redo the actual corresponding history.
struct PaperAdvancedHeader:View{
    let title:String
    @Binding var zoom:Double
    @Binding var focus:Bool
    let canUndo:Bool
    let canRedo:Bool
    let undo:()->Void
    let redo:()->Void
    let onClose:()->Void
    let onLayers:()->Void
    let onExport:()->Void
    let onMore:()->Void
    let onSave:()->Void
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private func icon(_ glyph:String,_ label:String,_ id:String,disabled:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:glyph,size:20,color:disabled ? p.muted:p.text).frame(width:44,height:44).contentShape(Rectangle())
        }.disabled(disabled).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:0){
                icon("ChevronLeft","Back to Drawing Studio","paper-advanced-back",action:onClose)
                Image("paper_home_feather_"+(p.dark ? "d":"l")).resizable().scaledToFit().frame(width:30,height:29).padding(.trailing,7).accessibilityHidden(true)
                PaperCopy(value:title,size:17.5,bold:true,color:p.text).lineLimit(2).layoutPriority(1)
                Spacer(minLength:4)
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:0){
                        icon("Undo2","Undo","paper-advanced-undo",disabled:!canUndo,action:undo)
                        icon("Redo2","Redo","paper-advanced-redo",disabled:!canRedo,action:redo)
                        Rectangle().fill(p.divider).frame(width:0.7,height:25).padding(.horizontal,6)
                        Menu{
                            ForEach([0.25,0.5,0.75,1.0,1.5,2,3,4],id:\.self){value in Button("\(Int(value*100))%"){zoom=value}}
                            Button("Fit preview"){zoom=1}
                        }label:{
                            HStack(spacing:5){
                                GrapseePaperIcon(name:"ZoomIn",size:16,color:p.secondary)
                                PaperCopy(value:"\(Int((zoom*100).rounded()))%",size:12,bold:true,color:p.text)
                                GrapseePaperIcon(name:"ChevronDown",size:11,color:p.secondary)
                            }.padding(.horizontal,8).frame(height:32).background(p.fill,in:RoundedRectangle(cornerRadius:12))
                                .frame(minHeight:44).contentShape(Rectangle())
                        }.accessibilityLabel("Preview zoom").accessibilityValue("\(Int((zoom*100).rounded())) percent").accessibilityIdentifier("paper-advanced-zoom")
                        icon("Maximize","Focus preview","paper-advanced-focus"){focus.toggle()}
                        icon("Layers","Layers","paper-advanced-layers",action:onLayers)
                        icon("Share","Import and export","paper-advanced-export",action:onExport)
                        icon("Ellipsis","Workspace options","paper-advanced-more",action:onMore)
                    }
                }.frame(minWidth:44,maxWidth:400)
                Button(action:onSave){
                    PaperCopy(value:"Save",size:14,bold:true,color:p.onPrimary).frame(width:72,height:36)
                        .background(p.primaryFill,in:RoundedRectangle(cornerRadius:12)).frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityLabel("Save drawing").accessibilityIdentifier("paper-advanced-save")
            }.padding(.horizontal,12).frame(minHeight:54)
            Rectangle().fill(p.divider).frame(height:0.7)
        }.background(p.background)
    }
}

@MainActor
struct PaperAdvancedRail:View{
    @Binding var engine:DrawingEngine
    let page:AdvancedDrawingPage
    let onPage:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    init(engine:Binding<DrawingEngine>,page:AdvancedDrawingPage,onPage:@escaping(AdvancedDrawingPage)->Void,
         onClose:@escaping()->Void,onMore:@escaping()->Void){
        _engine=engine;self.page=page;self.onPage=onPage;self.onClose=onClose;self.onMore=onMore
    }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.paperPreviewExitGate) private var previewExitGate
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var active:String{
        switch page{
        case .brushLibrary,.brushEditor,.colourStudio,.materials,.stylus:return "brush"
        case .selection:return "select"
        case .effects,.transform:return "pointer"
        case .vectorPaths:return "vector"
        case .shapes:return "more"
        case .typography:return "text"
        default:return "more"
        }
    }
    private var items:[(String,String,String)]=[("pointer","MousePointer2","Canvas"),("brush","Brush","Brushes"),("eraser","Eraser","Eraser"),
        ("select","Lasso","Selection"),("vector","PenTool","Vector"),("text","Type","Text"),("more","LayoutGrid","More")]
    var body:some View{
        ScrollView(.vertical,showsIndicators:false){
            VStack(spacing:0){
                ForEach(items.indices,id:\.self){index in
                    let item=items[index],selected=item.0==active
                    Button{
                        switch item.0{
                        case "pointer":onClose()
                        case "brush":onPage(.brushLibrary)
                        case "eraser":
                            let eraseAndReturn={if engine.selectTool("erase.hard"){onClose()}}
                            if let previewExitGate{previewExitGate.request(eraseAndReturn)}else{eraseAndReturn()}
                        case "select":onPage(.selection)
                        case "vector":onPage(.vectorPaths)
                        case "text":onPage(.typography)
                        default:onMore()
                        }
                    }label:{
                        GrapseePaperIcon(name:item.1,size:20,color:selected ? p.action:p.text)
                            .frame(width:36,height:35).background(selected ? p.tint:Color.clear,in:RoundedRectangle(cornerRadius:12))
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-advanced-tool-"+item.0).accessibilityLabel(item.2).accessibilityAddTraits(selected ? .isSelected:[])
                }
            }.frame(maxWidth:.infinity).padding(.vertical,2)
        }.frame(width:58).background(p.background)
            .overlay(alignment:.trailing){Rectangle().fill(p.divider).frame(width:0.7)}
            .accessibilityIdentifier("paper-advanced-rail")
    }
}

private struct AdvancedCompactPaneAnchorsKey:EnvironmentKey{static let defaultValue=false}
extension EnvironmentValues{
    fileprivate var advancedCompactPaneAnchors:Bool{
        get{self[AdvancedCompactPaneAnchorsKey.self]}
        set{self[AdvancedCompactPaneAnchorsKey.self]=newValue}
    }
}
private struct AdvancedCompactPanePreference:PreferenceKey{
    static let defaultValue:Set<String>=[]
    static func reduce(value:inout Set<String>,nextValue:()->Set<String>){value.formUnion(nextValue())}
}
private struct AdvancedCompactPaneModifier:ViewModifier{
    @Environment(\.advancedCompactPaneAnchors) private var enabled
    let name:String
    @ViewBuilder func body(content:Content)->some View{
        if enabled{
            content.id("compact-pane-"+name).preference(key:AdvancedCompactPanePreference.self,value:[name])
        }else{content}
    }
}
extension View{
    /// A genuine visible pane, not an evenly divided invisible proxy.
    func advancedCompactPane(_ name:String)->some View{modifier(AdvancedCompactPaneModifier(name:name))}
}
/// Real adaptive three-column workspace. The actual inspector scrolls if the
/// native safe height cannot contain the 44pt control targets; no clipping.
@MainActor
struct PaperAdvancedColumns<Center:View,Inspector:View>:View{
    @Binding var engine:DrawingEngine
    let page:AdvancedDrawingPage
    let onPage:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onMore:()->Void
    var showLeft:Bool=true
    var showRight:Bool=true
    // A single workspace may need a larger real native inspector hit grid.
    // Preserve the standard geometry elsewhere and the compact scroll fallback.
    var preferredInspectorWidth:CGFloat?=nil
    @ViewBuilder var center:()->Center
    @ViewBuilder var inspector:()->Inspector
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var leftHanded:Bool{engine.document.advancedInputSettings?.drawingHand=="left"}
    private func rail(_ mirrored:Bool)->some View{
        PaperAdvancedRail(engine:$engine,page:page,onPage:onPage,onClose:onClose,onMore:onMore)
            .overlay(alignment:mirrored ? .leading:.trailing){Rectangle().fill(p.divider).frame(width:0.7)}
            .advancedCompactPane("Tools")
    }
    private func panel(_ geometry:GeometryProxy)->some View{
        let standard=max(206,min(270,geometry.size.width*0.307))
        // Retain at least 300pt in the center and the true 58pt rail.
        // When the system refuses a roomy landscape, the existing scrollable
        // inspector remains reachable without shrinking any touch targets.
        let roomy=geometry.size.width >= (preferredInspectorWidth ?? standard)+358
        let width=roomy ? max(standard,preferredInspectorWidth ?? standard):standard
        return inspector().frame(width:width,height:geometry.size.height).background(p.background)
            .advancedCompactPane("Inspector")
    }
    var body:some View{
        GeometryReader{geometry in
            HStack(spacing:0){
                if leftHanded{
                    if showRight{panel(geometry);Rectangle().fill(p.divider).frame(width:0.7)}
                    center().frame(maxWidth:.infinity,maxHeight:.infinity).background(p.fill).advancedCompactPane("Canvas")
                    if showLeft{rail(true)}
                }else{
                    if showLeft{rail(false)}
                    center().frame(maxWidth:.infinity,maxHeight:.infinity).background(p.fill).advancedCompactPane("Canvas")
                    if showRight{Rectangle().fill(p.divider).frame(width:0.7);panel(geometry)}
                }
            }
        }
    }
}

struct PaperAdvancedLiveCanvas:View{
    @Binding var engine:DrawingEngine
    @Binding var zoom:Double
    let pan:Bool
    var showGuides:Bool=true
    var diagramEditing:Bool=false
    var diagramControls:NativeDiagramControls?=nil
    var vectorControls:NativeVectorControls?=nil
    var textSelectionContour:Bool=false
    var onViewport:((DrawingRulerProjection)->Void)?=nil
    var overlayContent:((DrawingRulerProjection?)->AnyView)?=nil
    @State private var projection:DrawingRulerProjection?
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var textSelectionInk:UIColor?{
        guard textSelectionContour else{return nil}
        // Actual Paper selection-outline inks from the two approved modes.
        return p.dark ? UIColor(red:118.0/255,green:57.0/255,blue:230.0/255,alpha:1):
            UIColor(red:106.0/255,green:35.0/255,blue:218.0/255,alpha:1)
    }
    var body:some View{
        GeometryReader{geo in
            let aspect=CGFloat(engine.document.width)/CGFloat(max(1,engine.document.height))
            let insetX=min(25,max(6,geo.size.width*0.045))
            let insetY=min(18,max(5,geo.size.height*0.047))
            let availableWidth=max(1,geo.size.width-2*insetX),availableHeight=max(1,geo.size.height-2*insetY)
            let width=min(availableWidth,availableHeight*aspect),height=width/max(0.01,aspect)
            ZStack{
                DrawingCanvas(engine:$engine,zoom:$zoom,pan:pan,showAdvancedGuides:showGuides,diagramEditing:diagramEditing,
                    diagramControls:diagramControls,vectorControls:vectorControls,textSelectionInk:textSelectionInk,
                    onViewport:{value in projection=value;onViewport?(value)})
                if let overlayContent{overlayContent(projection)}
            }.frame(width:max(1,width),height:max(1,height)).clipShape(RoundedRectangle(cornerRadius:5))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background(p.fill)
            // Keep the actual canvas and interactive overlay as distinct AX
            // descendants; the outer workspace marker must not overwrite
            // their DrawingCanvas or real local-handle identifiers.
            .accessibilityElement(children:.contain)
            .accessibilityIdentifier("advanced-native-drawing-canvas")
    }
}

extension DrawingRulerProjection{
    /// The exact world-to-viewport projection provided by the native renderer.
    func paperScreen(_ point:GeometryPoint)->CGPoint{
        let dx=(point.x-Double(pageWidth)/2)*pointsPerPixel,dy=(point.y-Double(pageHeight)/2)*pointsPerPixel
        return CGPoint(x:center.x+cos(angle)*dx-sin(angle)*dy,y:center.y+sin(angle)*dx+cos(angle)*dy)
    }
    func paperDocument(_ point:CGPoint)->GeometryPoint{
        let x=Double(point.x)-center.x,y=Double(point.y)-center.y,scale=max(1e-8,pointsPerPixel)
        return GeometryPoint(x:Double(pageWidth)/2+(cos(angle)*x+sin(angle)*y)/scale,
            y:Double(pageHeight)/2+(-sin(angle)*x+cos(angle)*y)/scale)
    }
    func paperPath(_ contour:GeometryPath)->Path{
        var path=Path()
        guard let first=contour.nodes.first else{return path}
        path.move(to:paperScreen(first.point))
        for (a,b) in zip(contour.nodes,contour.nodes.dropFirst()){
            path.addCurve(to:paperScreen(b.point),control1:paperScreen(a.outgoing ?? a.point),control2:paperScreen(b.incoming ?? b.point))
        }
        if contour.closed,let last=contour.nodes.last{
            path.addCurve(to:paperScreen(first.point),control1:paperScreen(last.outgoing ?? last.point),control2:paperScreen(first.incoming ?? first.point))
            path.closeSubpath()
        }
        return path
    }
}
struct PaperAdvancedSegments<Item:Hashable>:View{
    let items:[Item]
    let selection:Item
    let title:(Item)->String
    let id:(Item)->String
    let choose:(Item)->Void
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        HStack(spacing:3){
            ForEach(items,id:\.self){value in
                Button{choose(value)}label:{
                    PaperCopy(value:title(value),size:13,bold:value==selection,color:value==selection ? p.action:p.secondary)
                        .frame(maxWidth:.infinity,minHeight:36)
                        .background(value==selection ? p.selectedSegment:Color.clear,in:RoundedRectangle(cornerRadius:11))
                        .frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier(id(value)).accessibilityAddTraits(value==selection ? .isSelected:[])
            }
        }.padding(3).background(p.fill,in:RoundedRectangle(cornerRadius:13))
    }
}

struct PaperAdvancedMenu<Item:Hashable>:View{
    let title:String
    let items:[Item]
    let selection:Item
    let label:(Item)->String
    let id:String
    let choose:(Item)->Void
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        Menu{
            ForEach(items,id:\.self){value in
                Button{choose(value)}label:{
                    if value==selection{Label(label(value),systemImage:"checkmark")}else{Text(label(value))}
                }
            }
        }label:{
            HStack{
                PaperCopy(value:title,size:13,color:p.text)
                Spacer(minLength:4)
                PaperCopy(value:label(selection),size:13,bold:true,color:p.secondary)
                GrapseePaperIcon(name:"ChevronDown",size:14,color:p.secondary)
            }.frame(minHeight:44).contentShape(Rectangle())
        }.accessibilityIdentifier(id).accessibilityLabel(title).accessibilityValue(label(selection))
    }
}
/// A real full-row Paper action owns the target. The unchanged native
/// switch remains the visual indicator of the same live binding, while
/// its intrinsic 31pt accessibility frame cannot steal the 44pt row hit.
/// Older/detail workspace toggles retain their original native behavior.
struct PaperAdvancedToggle:View{
    let title:String
    @Binding var value:Bool
    let id:String
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        Button{value.toggle()}label:{
            HStack(spacing:6){
                Text(title).font(GrapseePaperTypography.font(13)).foregroundStyle(p.text)
                Spacer(minLength:4)
                Toggle(title,isOn:$value).labelsHidden().tint(p.primaryFill)
                    .fixedSize(horizontal:true,vertical:true).allowsHitTesting(false).accessibilityHidden(true)
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(title).accessibilityValue(value ? "1":"0")
            .accessibilityAddTraits(value ? .isSelected:[])
            .accessibilityIdentifier(id)
    }
}
// The actual Paper native slider has a 44pt control, not a 31pt
// intrinsic SwiftUI Slider padded by a larger noninteractive wrapper.
// Keep the existing linear Double range, increment and visible reading.
private struct PaperAdvancedSliderScale{
    let range:ClosedRange<Double>
    let step:Double
    private var span:Double{range.upperBound-range.lowerBound}
    var usable:Bool{range.lowerBound.isFinite && range.upperBound.isFinite && span.isFinite && span>0 && step.isFinite && step>0}
    private func bounded(_ value:Double)->Double{min(range.upperBound,max(range.lowerBound,value))}
    func fraction(_ value:Double)->Float{
        guard usable,value.isFinite else{return 0}
        return Float(min(1,max(0,(bounded(value)-range.lowerBound)/span)))
    }
    func value(at fraction:Float)->Double?{
        guard usable,fraction.isFinite else{return nil}
        if fraction<=0{return range.lowerBound}
        if fraction>=1{return range.upperBound}
        let units=(span*Double(fraction)/step).rounded()
        guard units.isFinite else{return nil}
        return bounded(range.lowerBound+units*step)
    }
    func shifted(_ value:Double,direction:Int)->Double?{
        guard usable,value.isFinite,direction==1 || direction == -1 else{return nil}
        let units=(bounded(value)-range.lowerBound)/step
        guard units.isFinite else{return nil}
        // Move to the next real step in the requested direction, including
        // exact endpoints and valid stored values between two step ticks.
        let tick=direction==1 ? floor(units+1e-9)+1:ceil(units-1e-9)-1
        return bounded(range.lowerBound+tick*step)
    }
    static func reading(_ value:Double,scale:Double,suffix:String)->String{
        let displayed=(value*scale).rounded()
        guard displayed.isFinite,displayed>=Double(Int.min),displayed<Double(Int.max) else{return "Unavailable"}
        return String(Int(displayed))+suffix
    }
}

@MainActor private final class PaperAdvancedNativeSlider:UISlider{
    var didBegin:(()->Void)?
    var didEnd:((PaperAdvancedNativeSlider)->Void)?
    var didAdjust:((PaperAdvancedNativeSlider,Int)->Void)?
    private var expandedTracking=false
    override var intrinsicContentSize:CGSize{
        let natural=super.intrinsicContentSize
        return CGSize(width:natural.width,height:max(44,natural.height))
    }
    override var accessibilityFrame:CGRect{
        get{window==nil ? super.accessibilityFrame:UIAccessibility.convertToScreenCoordinates(bounds,in:self)}
        set{super.accessibilityFrame=newValue}
    }
    override func point(inside point:CGPoint,with event:UIEvent?)->Bool{
        isEnabled && bounds.contains(point)
    }
    override func beginTracking(_ touch:UITouch,with event:UIEvent?)->Bool{
        expandedTracking=false
        let point=touch.location(in:self)
        guard isEnabled,bounds.contains(point) else{return false}
        didBegin?()
        let track=trackRect(forBounds:bounds)
        if thumbRect(forBounds:bounds,trackRect:track,value:value).contains(point),
           super.beginTracking(touch,with:event){return true}
        expandedTracking=true;trackExpanded(point);return true
    }
    override func continueTracking(_ touch:UITouch,with event:UIEvent?)->Bool{
        guard isEnabled else{cancelTracking(with:event);return false}
        guard expandedTracking else{return super.continueTracking(touch,with:event)}
        trackExpanded(touch.location(in:self));return true
    }
    override func endTracking(_ touch:UITouch?,with event:UIEvent?){
        guard isEnabled else{cancelTracking(with:event);return}
        if expandedTracking{
            if let touch{trackExpanded(touch.location(in:self))}
            expandedTracking=false
        }else{super.endTracking(touch,with:event)}
        didEnd?(self)
    }
    override func cancelTracking(with event:UIEvent?){
        if expandedTracking{expandedTracking=false}else{super.cancelTracking(with:event)}
        didEnd?(self)
    }
    private func trackExpanded(_ point:CGPoint){
        let track=trackRect(forBounds:bounds)
        let first=thumbRect(forBounds:bounds,trackRect:track,value:minimumValue).midX
        let last=thumbRect(forBounds:bounds,trackRect:track,value:maximumValue).midX
        let span=last-first
        guard isEnabled,point.x.isFinite,span.isFinite,abs(span)>0.001 else{return}
        // The actual native thumb endpoints also preserve effective RTL.
        let next=Float(min(1,max(0,(point.x-first)/span)))
        if next != value{setValue(next,animated:false);sendActions(for:.valueChanged)}
    }
    override func accessibilityIncrement(){if isEnabled{didAdjust?(self,1)}}
    override func accessibilityDecrement(){if isEnabled{didAdjust?(self,-1)}}
}

@MainActor private struct PaperAdvancedNativeSliderControl:UIViewRepresentable{
    @Binding var value:Double
    let range:ClosedRange<Double>
    let step:Double
    let scale:Double
    let suffix:String
    let title:String
    let id:String
    let tint:UIColor
    var readingOverride:((Double)->String)?=nil
    @Environment(\.isEnabled) private var enabled

    fileprivate struct Configuration{
        let binding:Binding<Double>
        let mapping:PaperAdvancedSliderScale
        let scale:Double
        let suffix:String
        let readingOverride:((Double)->String)?
        func reading(_ value:Double)->String{
            readingOverride?(value) ?? PaperAdvancedSliderScale.reading(value,scale:scale,suffix:suffix)
        }
    }
    @MainActor final class Coordinator:NSObject{
        private var current:Configuration?
        private var tracking:Configuration?
        fileprivate func configure(_ value:Configuration,slider:PaperAdvancedNativeSlider){
            current=value
            if tracking==nil{render(value,on:slider)}
        }
        fileprivate func begin(){tracking=current}
        fileprivate func end(_ slider:PaperAdvancedNativeSlider){
            tracking=nil
            if let current{render(current,on:slider)}
        }
        private func render(_ config:Configuration,on slider:PaperAdvancedNativeSlider){
            let raw=config.binding.wrappedValue
            let fraction=config.mapping.fraction(raw)
            if abs(slider.value-fraction)>0.0000001{slider.setValue(fraction,animated:false)}
            slider.accessibilityValue=config.reading(raw)
        }
        @objc func changed(_ slider:PaperAdvancedNativeSlider){
            // Retain the rendered binding throughout the physical
            // gesture. The four measured workspace callers keep their
            // existing model/draft ownership and validation.
            guard slider.isEnabled,let config=tracking ?? current,
                  let next=config.mapping.value(at:slider.value) else{return}
            if next != config.binding.wrappedValue{config.binding.wrappedValue=next}
            render(config,on:slider)
        }
        fileprivate func adjust(_ slider:PaperAdvancedNativeSlider,direction:Int){
            guard slider.isEnabled,tracking==nil,let config=current,
                  let next=config.mapping.shifted(config.binding.wrappedValue,direction:direction) else{return}
            if next != config.binding.wrappedValue{config.binding.wrappedValue=next}
            render(config,on:slider)
        }
        fileprivate func cancel(){tracking=nil}
        fileprivate func invalidate(){tracking=nil;current=nil}
    }
    func makeCoordinator()->Coordinator{Coordinator()}
    func makeUIView(context:Context)->PaperAdvancedNativeSlider{
        let slider=PaperAdvancedNativeSlider(frame:.zero)
        slider.minimumValue=0;slider.maximumValue=1;slider.isContinuous=true;slider.isAccessibilityElement=true
        slider.isEnabled=false
        slider.accessibilityTraits.insert(.adjustable)
        let coordinator=context.coordinator
        slider.didBegin={[weak coordinator] in coordinator?.begin()}
        slider.didEnd={[weak coordinator] slider in coordinator?.end(slider)}
        slider.didAdjust={[weak coordinator] slider,direction in coordinator?.adjust(slider,direction:direction)}
        slider.addTarget(coordinator,action:#selector(Coordinator.changed(_:)),for:.valueChanged)
        return slider
    }
    func updateUIView(_ slider:PaperAdvancedNativeSlider,context:Context){
        let mapping=PaperAdvancedSliderScale(range:range,step:step)
        let active=enabled && mapping.usable
        if !active{
            slider.isEnabled=false
            if slider.isTracking{slider.cancelTracking(with:nil)}
            context.coordinator.cancel()
        }else{slider.isEnabled=true}
        slider.tintColor=tint;slider.minimumTrackTintColor=tint
        slider.accessibilityIdentifier=id;slider.accessibilityLabel=title
        context.coordinator.configure(Configuration(binding:$value,mapping:mapping,scale:scale,suffix:suffix,readingOverride:readingOverride),slider:slider)
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:PaperAdvancedNativeSlider,context:Context)->CGSize?{
        let intrinsic=uiView.intrinsicContentSize.width
        let ideal=intrinsic.isFinite ? max(44,intrinsic):44
        let proposed=proposal.width ?? ideal
        return CGSize(width:proposed.isFinite ? max(44,proposed):ideal,height:44)
    }
    static func dismantleUIView(_ slider:PaperAdvancedNativeSlider,coordinator:Coordinator){
        coordinator.invalidate()
        slider.didBegin=nil;slider.didEnd=nil;slider.didAdjust=nil
        slider.removeTarget(coordinator,action:#selector(Coordinator.changed(_:)),for:.valueChanged)
    }
}

// Only the four independently measured Effects adjustments call this
// native control. Preserve their existing exact signed display formatting,
// while G's four original native sliders keep the default integer reading.
@MainActor func paperNativeEffectAdjustmentSlider(value:Binding<Double>,range:ClosedRange<Double>,step:Double,title:String,id:String,tint:UIColor,reading:@escaping(Double)->String)->some View{
    PaperAdvancedNativeSliderControl(value:value,range:range,step:step,scale:1,suffix:"",title:title,id:id,tint:tint,readingOverride:reading)
        .frame(minHeight:44)
}

// A measured native slider captures its actual rendered scope. A fresh
// incarnation rejects an old callback even if the same source is selected
// again. The live view must also recheck its current scope before writing.
struct PaperMeasuredSliderLease<Scope:Equatable>:Equatable{
    let incarnation:UUID
    let scope:Scope
    func permits(_ current:Scope,incarnation:UUID,active:Bool)->Bool{
        active && self.incarnation==incarnation && scope==current
    }
}

struct PaperAdvancedSlider:View{
    let title:String
    @Binding var value:Double
    let range:ClosedRange<Double>
    var step:Double=0.01
    var scale:Double=100
    var suffix:String="%"
    let id:String
    var renderedNativeOwner:UUID?=nil
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var reading:String{"\(Int((value*scale).rounded()))"+suffix}
    // Only the four controls whose actual official native AX frames were
    // measured at 31pt opt into the new native target. Preserve every
    // other Paper slider exactly until its own measurement/owner review.
    private var measuredNativeTarget:Bool{
        ["advanced-vector-stroke-width","paper-transform-scale","advanced-transform-rotation","advanced-guides-opacity"].contains(id)
    }
    var body:some View{
        VStack(alignment:.leading,spacing:0){
            HStack{PaperCopy(value:title,size:13,color:p.text);Spacer();PaperCopy(value:reading,size:12.5,bold:true,color:p.action)}
            if measuredNativeTarget{
                PaperAdvancedNativeSliderControl(value:$value,range:range,step:step,scale:scale,suffix:suffix,title:title,id:id,tint:UIColor(p.primaryFill))
                    .frame(minHeight:44)
            }else if let renderedNativeOwner,[
                "advanced-brush-size","advanced-brush-opacity","advanced-brush-property-spacing",
                "advanced-brush-property-smoothing","paper-brush-taper","advanced-typography-size"
            ].contains(id){
                // These six actual measured targets alone use an owner-bound
                // native instance; cancellation/dismantle never retargets it.
                PaperAdvancedNativeSliderControl(value:$value,range:range,step:step,scale:scale,suffix:suffix,title:title,id:id,tint:UIColor(p.primaryFill))
                    .frame(minHeight:44).id(renderedNativeOwner)
            }else{
                Slider(value:$value,in:range,step:step).tint(p.primaryFill).frame(minHeight:44)
                    .accessibilityLabel(title).accessibilityValue(reading).accessibilityIdentifier(id)
            }
        }
    }
}
struct PaperAdvancedPrimary:View{
    let title:String
    let id:String
    var disabled=false
    let action:()->Void
    @Environment(\.colorScheme) private var scheme
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        Button(action:action){
            PaperCopy(value:title,size:14,bold:true,color:p.onPrimary).frame(maxWidth:.infinity,minHeight:39)
                .background(p.primaryFill,in:RoundedRectangle(cornerRadius:13)).frame(minHeight:44).contentShape(Rectangle())
        }.disabled(disabled).opacity(disabled ? 0.55:1).accessibilityIdentifier(id)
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
