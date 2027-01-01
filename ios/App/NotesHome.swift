import SwiftUI
import Combine
import PhotosUI
import UIKit

// Geometry follows the supplied 934 x 1684 light/dark artwork. Text, rows,
// icons, buttons, navigation and safe areas remain native and independently live.
private struct NotesPalette {
    let dark: Bool
    var prefix: String { dark ? "dark_" : "light_" }
    var background: Color { dark ? Color(red: 0.045, green: 0.075, blue: 0.12) : Color(red: 0.98, green: 0.94, blue: 0.90) }
    var ground: Color { dark ? Color(red: 17.0/255, green: 30.0/255, blue: 43.0/255) : Color(red: 248.0/255, green: 238.0/255, blue: 229.0/255) }
    var surface: Color { dark ? Color(red: 0.07, green: 0.11, blue: 0.16) : Color(red: 0.99, green: 0.95, blue: 0.90) }
    var title: Color { dark ? Color(red: 1, green: 0.94, blue: 0.84) : Color(red: 0.20, green: 0.15, blue: 0.08) }
    var ink: Color { dark ? Color(red: 0.99, green: 0.96, blue: 0.91) : Color(red: 0.08, green: 0.08, blue: 0.07) }
    var gold: Color { dark ? Color(red: 1, green: 0.80, blue: 0.48) : Color(red: 0.62, green: 0.37, blue: 0.05) }
    var outline: Color { dark ? Color(red: 0.47, green: 0.36, blue: 0.25) : Color(red: 0.93, green: 0.64, blue: 0.21) }
    var rowBorder: Color { dark ? Color.white.opacity(0.17) : Color.white.opacity(0.93) }
}

private struct ArchFrame: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width / 2, rect.height)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: radius))
        let k: CGFloat = 0.55228475
        path.addCurve(to: CGPoint(x: rect.midX, y: 0),
                      control1: CGPoint(x: 0, y: radius * (1 - k)),
                      control2: CGPoint(x: rect.midX - radius * k, y: 0))
        path.addCurve(to: CGPoint(x: rect.maxX, y: radius),
                      control1: CGPoint(x: rect.midX + radius * k, y: 0),
                      control2: CGPoint(x: rect.maxX, y: radius * (1 - k)))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// Compact, hand-drawn reference paths. All four are native vector shapes.
private enum HomeGlyphKind { case draw, scan, collections, bloom }

private struct HomeGlyph: Shape {
    let kind: HomeGlyphKind

    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch kind {
        case .draw:
            p.move(to: CGPoint(x: 2.5, y: 11.5))
            p.addCurve(to: CGPoint(x: 17, y: 3.4),
                       control1: CGPoint(x: 9, y: 5.6), control2: CGPoint(x: 15.9, y: 0.8))
            p.addCurve(to: CGPoint(x: 13, y: 12.7),
                       control1: CGPoint(x: 20, y: 6.2), control2: CGPoint(x: 14.7, y: 10.1))
            p.addCurve(to: CGPoint(x: 15.2, y: 21),
                       control1: CGPoint(x: 9, y: 18.2), control2: CGPoint(x: 10.2, y: 23.8))
            p.addCurve(to: CGPoint(x: 22, y: 13.9),
                       control1: CGPoint(x: 17.5, y: 19.4), control2: CGPoint(x: 19.8, y: 16.5))
        case .scan:
            p.move(to: CGPoint(x: 8.1, y: 3))
            p.addLine(to: CGPoint(x: 5.2, y: 3)); p.addQuadCurve(to: CGPoint(x: 3, y: 5.2), control: CGPoint(x: 3, y: 3))
            p.addLine(to: CGPoint(x: 3, y: 8.1))
            p.move(to: CGPoint(x: 15.9, y: 3)); p.addLine(to: CGPoint(x: 18.8, y: 3))
            p.addQuadCurve(to: CGPoint(x: 21, y: 5.2), control: CGPoint(x: 21, y: 3)); p.addLine(to: CGPoint(x: 21, y: 8.1))
            p.move(to: CGPoint(x: 3, y: 15.9)); p.addLine(to: CGPoint(x: 3, y: 18.8))
            p.addQuadCurve(to: CGPoint(x: 5.2, y: 21), control: CGPoint(x: 3, y: 21)); p.addLine(to: CGPoint(x: 8.1, y: 21))
            p.move(to: CGPoint(x: 21, y: 15.9)); p.addLine(to: CGPoint(x: 21, y: 18.8))
            p.addQuadCurve(to: CGPoint(x: 18.8, y: 21), control: CGPoint(x: 21, y: 21)); p.addLine(to: CGPoint(x: 15.9, y: 21))
            p.move(to: CGPoint(x: 6.8, y: 12)); p.addLine(to: CGPoint(x: 17.2, y: 12))
        case .collections:
            p.move(to: CGPoint(x: 12, y: 2.5)); p.addLine(to: CGPoint(x: 22, y: 8))
            p.addLine(to: CGPoint(x: 12, y: 13.5)); p.addLine(to: CGPoint(x: 2, y: 8))
            p.closeSubpath()
            p.move(to: CGPoint(x: 2.4, y: 15)); p.addLine(to: CGPoint(x: 12, y: 20.8))
            p.addLine(to: CGPoint(x: 21.6, y: 15))
        case .bloom:
            for center in [CGPoint(x: 12, y: 5.6), CGPoint(x: 18.4, y: 12),
                           CGPoint(x: 12, y: 18.4), CGPoint(x: 5.6, y: 12)] {
                let x = center.x, y = center.y
                p.move(to: CGPoint(x: x, y: y - 4.3))
                p.addQuadCurve(to: CGPoint(x: x + 4.3, y: y), control: CGPoint(x: x + 3.8, y: y - 3.8))
                p.addQuadCurve(to: CGPoint(x: x, y: y + 4.3), control: CGPoint(x: x + 3.8, y: y + 3.8))
                p.addQuadCurve(to: CGPoint(x: x - 4.3, y: y), control: CGPoint(x: x - 3.8, y: y + 3.8))
                p.addQuadCurve(to: CGPoint(x: x, y: y - 4.3), control: CGPoint(x: x - 3.8, y: y - 3.8))
                p.closeSubpath()
            }
        }
        return p.applying(CGAffineTransform(a: rect.width / 24, b: 0, c: 0,
                                            d: rect.height / 24, tx: rect.minX, ty: rect.minY))
    }
}

private struct NotesPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// One continuous UI-free illustration. There is no native cream/navy veil,
/// replacement backdrop, separate landscape tiles, or other image underlay.
/// Adjoining source bands cover the canvas, preserving the window and desk.
private struct IllustratedHomeScene: View {
    let asset: String
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let artwork = context.resolve(Image(asset))
            let scale = size.width / 934
            let fit = min(scale, size.height / 1455)
            func pixel(_ value: CGFloat) -> CGFloat {
                (value * displayScale).rounded() / displayScale
            }
            let a = pixel(520 * fit)
            let c = pixel(size.height - 155 * fit)
            let b = pixel(c - 110 * fit)
            let source: [CGFloat] = [0, 520, 1190, 1300, 1455]
            let dest: [CGFloat] = [0, a, b, c, size.height]
            for index in 0..<4 {
                let height = dest[index+1] - dest[index]
                guard height > 0 else { continue }
                var layer = context
                layer.clip(to: Path(CGRect(x: 0, y: dest[index],
                                          width: size.width, height: height)),
                           style: FillStyle(antialiased: false))
                let sy = height / (source[index+1] - source[index])
                layer.draw(artwork, in: CGRect(x: 0, y: dest[index] - source[index] * sy,
                                               width: size.width, height: 1455 * sy))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Content-driven native vertical flow. The hero retains its width-based
/// reference anchor, but after that each section follows the measured preceding
/// section. The arch bodies keep their width-derived reference proportions;
/// any surplus height belongs to the unframed illustration before the anchored
/// desk, never to a reserved block for notes which do not exist.
private struct HomeFlowLayout: Layout {
    let width: CGFloat
    let targetHeight: CGFloat
    let minimumLastHeight: CGFloat
    let dark: Bool

    private struct Placement {
        let y: CGFloat
        let height: CGFloat?
    }

    private func plan(_ subviews: Subviews) -> (placements: [Placement], height: CGFloat) {
        let scale = width / 934
        // Heading has a real 44pt native action; tiny external gaps keep its
        // visible title compact without sacrificing that action's hit area.
        let surplus = max(0, targetHeight - 1455 * scale)
        let gaps: [CGFloat] = [0, 18, 8, 2, 29, 14]
        let flex: [CGFloat] = [0, 0, 0.16, 0.07, 0.32, 0.07]
        var placements: [Placement] = []
        var bottom: CGFloat = 0
        for (index, child) in subviews.enumerated() {
            var y = bottom + (index < gaps.count ? gaps[index] * scale + surplus * flex[index] : 0)
            if index == 1 { y = max(y, (dark ? 325 : 341) * scale + surplus * 0.16) }
            let isLast = index == subviews.count - 1
            if isLast, index > 0 {
                // The real notes retain their intrinsic measured space. Move
                // only the Quick Access heading and deck together to register
                // with the width-proportional skyline and desk. If content
                // needs more space the natural flow scrolls without overlap.
                let alignedY = max(y, targetHeight - minimumLastHeight)
                let shift = alignedY - y
                let heading = placements[index - 1]
                placements[index - 1] = Placement(y: heading.y + shift, height: heading.height)
                y = alignedY
            }
            let height: CGFloat? = isLast ? minimumLastHeight : nil
            let measured = child.sizeThatFits(ProposedViewSize(width: width, height: height))
            placements.append(Placement(y: y, height: height))
            bottom = y + measured.height
        }
        return (placements, max(targetHeight, bottom))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: width, height: plan(subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = plan(subviews)
        for (index, child) in subviews.enumerated() {
            let item = layout.placements[index]
            child.place(at: CGPoint(x: bounds.minX, y: bounds.minY + item.y),
                        anchor: .topLeading, proposal: ProposedViewSize(width: width, height: item.height))
        }
    }
}

private struct RecentStackFrames: PreferenceKey {
    static let defaultValue:[Int:CGRect]=[:]
    static func reduce(value:inout [Int:CGRect],nextValue:()->[Int:CGRect]){
        value.merge(nextValue(),uniquingKeysWith:{_,new in new})
    }
}

struct NotesHome: View {
    let notes: [Note]
    var pinnedNotes: [Note] = []
    var paperRecentNotes: [Note] = []
    var openPinned: () -> Void = {}
    var onPin: (Note) -> Void = { _ in }
    var onFavorite: (Note) -> Void = { _ in }
    var onArchive: (Note) -> Void = { _ in }
    let newNote: () -> Void
    let checklist: () -> Void
    let scan: () -> Void
    let draw: () -> Void
    let open: (Note) -> Void
    let search: () -> Void
    let viewAll: () -> Void
    let delete: (Note) -> Void
    let folders: () -> Void
    let folderCount: Int
    let tagCount: Int
    let collectionCount: Int
    let archiveCount: Int
    let tags: () -> Void
    let collections: () -> Void
    let archive: () -> Void
    let more: () -> Void
    var createPage:(()->Void)?=nil
    var notifications:(()->Void)?=nil
    @AppStorage("grapsee.profile.name") private var paperProfileName=""

    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1.0
    @State private var recentVisibleStack = 0
    // New preference meaning: every real recent note is visible by default.
    @SceneStorage("notes.home.recentCompact.v2") private var recentCompact=false

    private var palette: NotesPalette { NotesPalette(dark: scheme == .dark) }

    @ViewBuilder var body: some View {
        if paper { paperHome } else { legacyHome }
    }

    private var legacyHome: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width, 520)
            let scale = width / 934
            let topInset = geometry.safeAreaInsets.top
            let bottomInset = geometry.safeAreaInsets.bottom
            ZStack {
                palette.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    GeometryReader { viewport in
                        let target = viewport.size.height
                        let archUnits: CGFloat = palette.dark ? 325 : 315
                        let minimumLastHeight = dynamicType.isAccessibilitySize
                            ? (2 * archUnits * textScale + 142) * scale : 392 * scale
                        ScrollViewReader{homeReader in
                        ScrollView {
                            HomeFlowLayout(width: width, targetHeight: target,
                                           minimumLastHeight: minimumLastHeight, dark: palette.dark) {
                                header(scale, topInset)
                                composer(scale)
                                recentHeading(scale)
                                recentRows(scale,homeReader:homeReader).id("home-recent-anchor")
                                quickHeading(scale)
                                quickCards(scale, minimumLastHeight)
                            }
                            .background {
                                IllustratedHomeScene(asset: palette.prefix + "scene_main")
                                .accessibilityHidden(true)
                                .allowsHitTesting(false)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.hidden)
                        }
                    }
                    bottomBar(scale)
                        .padding(.top, 3 * scale)
                        .padding(.bottom, max(bottomInset + 6 * scale, 50 * scale))
                        .frame(width: width)
                        .background {
                            Image(palette.prefix + "scene_footer")
                                .resizable()
                                .accessibilityHidden(true)
                                .allowsHitTesting(false)
                        }
                }
                .ignoresSafeArea(.container, edges: .vertical)
                .buttonStyle(NotesPress())
            }
        }
        // Do not apply a root identifier: SwiftUI may propagate it to native child buttons.
    }

    private func font(_ size: CGFloat, _ scale: CGFloat, serif: Bool = false, weight: Font.Weight = .regular) -> Font {
        .system(size: size * scale * textScale, weight: weight, design: serif ? .serif : .default)
    }

    private func header(_ scale: CGFloat, _ topInset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14 * scale) {
            HStack(alignment: .top, spacing: (palette.dark ? 22 : 15) * scale) {
                Image(palette.prefix + "leaf")
                    .resizable().scaledToFit()
                    .frame(width: (palette.dark ? 67 : 83) * scale,
                           height: (palette.dark ? 94 : 111) * scale)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: -7 * scale) {
                    Text("Grapsee")
                        .font(font(31, scale, serif: palette.dark, weight: .medium))
                    Text("Notes")
                        .font(font(71, scale, serif: true, weight: .regular))
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 10 * scale)
                if !dynamicType.isAccessibilitySize { headerControls(scale) }
            }
            if dynamicType.isAccessibilitySize { headerControls(scale) }
            Text("Capture ideas, organise your thoughts,\nget things done.")
                .font(font(20, scale))
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(palette.ink)
                .padding(.top, 5 * scale)
            Rectangle()
                .fill(LinearGradient(colors: [palette.gold, palette.gold.opacity(0.62)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 62 * scale, height: 4 * scale)
                .accessibilityHidden(true)
        }
        .padding(.leading, 94 * scale)
        .padding(.trailing, 61 * scale)
        .padding(.top, max(topInset + 10 * scale, (palette.dark ? 95 : 105) * scale))
        .padding(.bottom, 8 * scale)
        .foregroundStyle(palette.title)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func headerControls(_ scale: CGFloat) -> some View {
        HStack(spacing: 14 * scale) {
            Button(action: search) { roundIcon("magnifyingglass", scale) }
                .accessibilityLabel("Search notes")
                .accessibilityIdentifier("search-notes")
            unavailableRound("bell", "Notifications", scale)
        }
    }

    private func roundIcon(_ image: String, _ scale: CGFloat) -> some View {
        let diameter = (palette.dark ? 64 : 74) * scale
        return Image(systemName: image)
            .font(.system(size: 32 * scale, weight: .medium))
            .foregroundStyle(palette.ink)
            .frame(width: diameter, height: diameter)
            .background {
                Circle().fill(LinearGradient(colors: palette.dark
                    ? [Color(red: 0.17, green: 0.22, blue: 0.28).opacity(0.54), palette.surface.opacity(0.54)]
                    : [Color.white.opacity(0.82), palette.surface.opacity(0.79)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(Circle().stroke(palette.dark ? palette.outline : .white, lineWidth: 0.8))
            .shadow(color: .black.opacity(palette.dark ? 0.22 : 0.16), radius: 5, y: 3)
            .frame(width: max(44, diameter), height: max(44, diameter))
            .contentShape(Rectangle())
    }

    private func unavailableRound(_ icon: String, _ label: String, _ scale: CGFloat) -> some View {
        Button(action: {}) { roundIcon(icon, scale) }
            .disabled(true)
            .accessibilityLabel(label + ", unavailable")
            .accessibilityHint("Not available in this version")
    }

    private func composer(_ scale: CGFloat) -> some View {
        Group {
            if dynamicType.isAccessibilitySize {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    newCard(scale)
                    composerAction("checkmark.square", "Checklist", scale, action:checklist)
                    composerAction("viewfinder", "Scan", scale, action:scan)
                    composerAction("signature", "Draw", scale, action:draw)
                }
            } else {
                HStack(alignment: .center, spacing: (palette.dark ? 24 : 19) * scale) {
                    newCard(scale)
                        .frame(width: (palette.dark ? 216 : 226) * scale)
                    composerAction("checkmark.square", "Checklist", scale, action:checklist)
                    composerAction("viewfinder", "Scan", scale, action:scan)
                    composerAction("signature", "Draw", scale, action:draw)
                }
            }
        }
        .padding(.horizontal, 92 * scale)
    }

    private func gildedMaterial<S: InsettableShape>(_ shape: S, _ scale: CGFloat, bright: Bool) -> some View {
        let colors: [Color]
        let reflection: Color
        if palette.dark {
            // Direct sampled reference tones: silver-bronze top/mid, warmer
            // right shoulder and an illuminated cream lower edge.
            colors = bright
                ? [Color(red: 0.682, green: 0.635, blue: 0.604), // #aea29a
                   Color(red: 0.647, green: 0.596, blue: 0.569), // #a59891
                   Color(red: 0.812, green: 0.694, blue: 0.596), // #cfb198
                   Color(red: 1, green: 0.953, blue: 0.839)]   // #fff3d6
                : [Color(red: 0.39, green: 0.30, blue: 0.22),
                   Color(red: 0.23, green: 0.19, blue: 0.16),
                   Color(red: 0.62, green: 0.41, blue: 0.22)]
            reflection = bright
                ? Color(red: 1, green: 0.953, blue: 0.839).opacity(0.76)
                : Color(red: 1, green: 0.74, blue: 0.38).opacity(0.72)
        } else {
            colors = bright
                ? [Color(red: 0.831, green: 0.757, blue: 0.518), // #d4c184
                   Color(red: 0.416, green: 0.408, blue: 0.20),  // #6a6833
                   Color(red: 0.541, green: 0.486, blue: 0.149)] // #8a7c26
                : [Color(red: 0.73, green: 0.66, blue: 0.34),
                   Color(red: 0.34, green: 0.38, blue: 0.15),
                   Color(red: 0.22, green: 0.25, blue: 0.10)]
            reflection = Color(red: 1, green: 0.96, blue: 0.73).opacity(bright ? 0.37 : 0.48)
        }
        let rim = LinearGradient(colors: [Color.white.opacity(0.95), palette.gold,
                                         palette.outline, palette.gold, Color.white.opacity(0.95)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing)
        return shape
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.fill(RadialGradient(colors: [Color.white.opacity(palette.dark ? 0.20 : 0.16), .clear],
                                               center: .topTrailing, startRadius: 0, endRadius: 105 * scale)))
            .overlay(shape.fill(RadialGradient(colors: [reflection, .clear],
                                               center: palette.dark ? .bottomTrailing : .topLeading,
                                               startRadius: 0, endRadius: (bright ? 125 : 100) * scale)))
            .overlay(shape.strokeBorder(rim, lineWidth: max(0.9, 4.4 * scale)))
            .overlay(shape.inset(by: 6 * scale)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.95), palette.outline.opacity(0.45), Color.white.opacity(0.78)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing),
                              lineWidth: max(0.6, 1.5 * scale)))
            .overlay(shape.inset(by: 10 * scale)
                .strokeBorder(palette.outline.opacity(0.32), lineWidth: max(0.5, 0.8 * scale)))
            .shadow(color: palette.gold.opacity(palette.dark ? 0.51 : 0.29),
                    radius: 12 * scale, y: 5 * scale)
            .shadow(color: .black.opacity(palette.dark ? 0.32 : 0.17),
                    radius: 14 * scale, y: 10 * scale)
    }

    private func newCard(_ scale: CGFloat) -> some View {
        Button(action: newNote) {
            VStack(spacing: 8 * scale) {
                Image(palette.prefix + "compose_leaf")
                    .resizable().scaledToFit()
                    .frame(width: 69 * scale, height: 81 * scale)
                    .accessibilityHidden(true)
                Text("New Note")
                    .font(font(28, scale, serif: true, weight: .semibold))
                    .foregroundStyle(palette.dark ? Color(red: 0.15, green: 0.09, blue: 0.04) : .white)
            }
            .frame(maxWidth: .infinity, minHeight: (palette.dark ? 171 : 178) * scale)
            .background {
                gildedMaterial(RoundedRectangle(cornerRadius: 53 * scale), scale, bright: true)
            }
            .overlay(alignment: palette.dark ? .topLeading : .topTrailing) {
                Image(palette.prefix + "compose_blossom")
                    .resizable().scaledToFit()
                    .frame(width: 93 * scale, height: 75 * scale)
                    .offset(x: palette.dark ? -14 * scale : 12 * scale, y: -19 * scale)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 53 * scale))
        }
        .accessibilityIdentifier("new-note")
    }

    private func composerIcon(_ icon: String, _ scale: CGFloat) -> some View {
        Group {
            if icon == "signature" || icon == "viewfinder" {
                HomeGlyph(kind: icon == "signature" ? .draw : .scan)
                    .stroke(style: StrokeStyle(lineWidth: max(1.2, 3.5 * scale), lineCap: .round, lineJoin: .round))
                    .frame(width: 45 * scale, height: 45 * scale)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 39 * scale, weight: .regular))
                    .frame(width: 45 * scale, height: 45 * scale)
            }
        }
        .foregroundStyle(palette.dark ? palette.gold : palette.title)
        .accessibilityHidden(true)
    }

    private func composerAction(_ icon: String, _ label: String, _ scale: CGFloat, action: (() -> Void)? = nil) -> some View {
        Button(action: {action?()}) {
            VStack(spacing: 13 * scale) {
                composerIcon(icon, scale)
                Text(label)
                    .font(font(22, scale, serif: palette.dark, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: max(44, (palette.dark ? 134 : 151) * scale))
            .background {
                RoundedRectangle(cornerRadius: 35 * scale)
                    .fill(LinearGradient(colors: palette.dark
                        ? [Color(red: 0.14, green: 0.19, blue: 0.25).opacity(0.39), palette.surface.opacity(0.45), palette.surface.opacity(0.53)]
                        : [Color(red: 1.0, green: 0.97, blue: 0.93).opacity(0.98), palette.surface.opacity(0.97), Color(red: 0.97, green: 0.93, blue: 0.89).opacity(0.96)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(RoundedRectangle(cornerRadius: 35 * scale)
                .stroke(LinearGradient(colors: [palette.dark ? .white.opacity(0.30) : .white,
                                                palette.outline.opacity(0.60), palette.dark ? palette.gold.opacity(0.32) : .white],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.9))
            .overlay(RoundedRectangle(cornerRadius: 35 * scale)
                .inset(by: 3 * scale)
                .stroke(LinearGradient(colors: [.white.opacity(palette.dark ? 0.10 : 0.45), .clear],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.6))
            .shadow(color: .black.opacity(palette.dark ? 0.25 : 0.16), radius: 8 * scale, y: 7 * scale)
        }
        .disabled(action == nil)
        .accessibilityLabel(action == nil ? label + ", unavailable" : label)
        .accessibilityHint(action == nil ? "Not available in this version" : label=="Scan" ? "Create a note and open the document scanner" : label=="Draw" ? "Open a blank editable drawing" : "Create a checklist note")
        .accessibilityIdentifier("home-"+label.lowercased())
    }

    private func recentHeading(_ scale: CGFloat) -> some View {
        HStack(spacing: 13 * scale) {
            Image(systemName: "book")
                .foregroundStyle(palette.gold)
                .font(.system(size: 35 * scale, weight: .medium))
                .accessibilityHidden(true)
            Text("Recent Notes")
                .font(font(37, scale, serif: true, weight: palette.dark ? .medium : .semibold))
                .tracking(0)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            Button(action: viewAll) {
                HStack(spacing: 10 * scale) {
                    Text("View All").font(font(21, scale, serif: palette.dark))
                    Image(systemName: "arrow.right").font(.system(size: 23 * scale))
                }
                .frame(minHeight: 44)
            }
            .accessibilityIdentifier("view-all-notes")
        }
        .foregroundStyle(palette.title)
        .padding(.horizontal, 77 * scale)
    }

    private func timeline(_ scale: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(palette.gold)
            .overlay(RoundedRectangle(cornerRadius: 1).stroke(palette.title.opacity(0.7), lineWidth: 0.5))
            .rotationEffect(.degrees(45))
            .frame(width: 11 * scale, height: 11 * scale)
            .frame(width: 27 * scale, height: 110 * scale)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func recentRows(_ scale: CGFloat,homeReader:ScrollViewProxy) -> some View {
        let recent=Array(notes.prefix(8))
        if recent.count<=3{recentPage(recent,offset:0,scale:scale)}
        else if !recentCompact{
            VStack(spacing:6*scale){
                HStack{
                    Text("All \(recent.count) recent notes")
                        .font(.system(size:max(13,24*scale),weight:.medium)).foregroundStyle(palette.title).accessibilityIdentifier("home-recent-all-count")
                    Spacer(minLength:4)
                    recentModeButton(expanded:true,count:recent.count,id:"home-recent-collapse-top"){
                        changeRecentMode(false,reader:homeReader)
                    }
                }.padding(.leading,89*scale).padding(.trailing,77*scale)
                recentPage(recent,offset:0,scale:scale)
                recentModeButton(expanded:true,count:recent.count,id:"home-recent-collapse-bottom"){
                    changeRecentMode(false,reader:homeReader)
                }
            }
        }else{
            recentStrip(recent,scale:scale,homeReader:homeReader)
        }
    }

    private func changeRecentMode(_ expanded:Bool,reader:ScrollViewProxy){
        recentVisibleStack=0
        recentCompact = !expanded
        // The same Home vertical viewport brings the section start back
        // into view even when the user collapses from the eighth real card.
        DispatchQueue.main.async{
            withAnimation(reduceMotion ? nil:.easeInOut(duration:0.24)){
                reader.scrollTo("home-recent-anchor",anchor:.top)
            }
        }
    }

    private func recentModeButton(expanded:Bool,count:Int,id:String,action:@escaping ()->Void)->some View{
        Button(action:action){
            HStack(spacing:5){
                Image(systemName:expanded ? "arrow.left.and.right":"list.bullet").font(.system(size:15,weight:.medium))
                Text(expanded ? "Swipe view":"Show all \(count) notes").font(.system(size:13,weight:.medium))
                    .fixedSize(horizontal:false,vertical:true)
            }.foregroundStyle(palette.title)
                .padding(.horizontal,9).padding(.vertical,5)
                .background(Capsule().fill(palette.surface.opacity(0.88)))
                .overlay(Capsule().stroke(palette.outline,lineWidth:0.8))
                .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(expanded ? "Switch to horizontal swipe view":"Show all \(count) notes").accessibilityIdentifier(id)
    }

    // Actual continuous scrolling and next-card peek. No page-snap or
    // unmarked gesture hides the rest of the owner's recent notes.
    private func recentStrip(_ recent:[Note],scale:CGFloat,homeReader:ScrollViewProxy)->some View{
        let stacks=(recent.count+2)/3
        let current=min(max(0,recentVisibleStack),stacks-1)
        return ScrollViewReader{reader in
            VStack(spacing:0){
                ScrollView(.horizontal,showsIndicators:true){
                    HStack(alignment:.top,spacing:17*scale){
                        ForEach(0..<stacks,id:\.self){index in
                            let offset=index*3
                            recentPage(Array(recent.dropFirst(offset).prefix(3)),offset:offset,scale:scale,outerPadding:false)
                                .frame(width:768*scale,alignment:.topLeading)
                                .background{
                                    GeometryReader{proxy in
                                        Color.clear.preference(key:RecentStackFrames.self,
                                            value:[index:proxy.frame(in:.named("recent-notes-strip"))])
                                    }
                                }
                                .id(index)
                        }
                    }
                    .padding(.leading,89*scale).padding(.trailing,77*scale)
                    .fixedSize(horizontal:false,vertical:true)
                }
                .coordinateSpace(name:"recent-notes-strip")
                .fixedSize(horizontal:false,vertical:true)
                .accessibilityIdentifier("home-recent-strip")
                .accessibilityHint("Scroll horizontally to browse all \(recent.count) recent notes")
                .onPreferenceChange(RecentStackFrames.self){frames in
                    let viewport=CGRect(x:0,y:0,width:934*scale,height:10000)
                    func overlap(_ frame:CGRect)->CGFloat{
                        let cut=frame.intersection(viewport)
                        return cut.isNull ? 0:max(0,cut.width)
                    }
                    let visible=frames.max{lhs,rhs in
                        let a=overlap(lhs.value),b=overlap(rhs.value)
                        return a==b ? lhs.key>rhs.key:a<b
                    }?.key
                    if let visible,visible != recentVisibleStack{recentVisibleStack=visible}
                }
                .onChange(of:recent.first?.id){_ in
                    recentVisibleStack=0
                    reader.scrollTo(0,anchor:.center)
                }
                HStack{
                    recentScrollArrow(next:false,enabled:current>0,identifier:"home-recent-previous"){
                        withAnimation(reduceMotion ? nil:.easeInOut(duration:0.24)){reader.scrollTo(max(0,current-1),anchor:.center)}
                    }
                    Spacer(minLength:4)
                    VStack(spacing:2){
                        Text("\(current*3+1)–\(min(recent.count,current*3+3)) of \(recent.count)")
                            .font(.system(size:max(13,22*scale),weight:.medium))
                            .accessibilityIdentifier("home-recent-range")
                        recentModeButton(expanded:false,count:recent.count,id:"home-recent-show-all"){
                            changeRecentMode(true,reader:homeReader)
                        }
                    }.foregroundStyle(palette.title).multilineTextAlignment(.center)
                    Spacer(minLength:4)
                    recentScrollArrow(next:true,enabled:current<stacks-1,identifier:"home-recent-next"){
                        withAnimation(reduceMotion ? nil:.easeInOut(duration:0.24)){reader.scrollTo(min(stacks-1,current+1),anchor:.center)}
                    }
                }
                .padding(.leading,89*scale).padding(.trailing,77*scale)
            }
        }
    }

    private func recentScrollArrow(next:Bool,enabled:Bool,identifier:String,action:@escaping ()->Void)->some View{
        Button(action:action){
            Image(systemName:next ? "chevron.right":"chevron.left")
                .font(.system(size:17,weight:.semibold))
                .foregroundStyle(enabled ? palette.gold:palette.title.opacity(0.36))
                .frame(width:34,height:34)
                .background(Circle().fill(palette.surface.opacity(0.88)))
                .overlay(Circle().stroke(palette.outline.opacity(enabled ? 0.9:0.35),lineWidth:1))
                .frame(width:44,height:44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(next ? "Next recent notes":"Previous recent notes")
        .accessibilityIdentifier(identifier)
    }

    private func recentPage(_ recent:[Note],offset:Int,scale:CGFloat,outerPadding:Bool=true)->some View{
        VStack(spacing:10*scale){
            if recent.isEmpty{
                HStack(spacing:24*scale){timeline(scale);emptyRow(scale)}
            }else{
                ForEach(Array(recent.enumerated()),id:\.element.id){slot,note in
                    HStack(spacing:24*scale){
                        timeline(scale)
                        noteRow(note,1+(offset+slot)%3,scale)
                    }
                }
            }
        }
        .padding(.leading,outerPadding ? 12*scale:0)
        .padding(.horizontal,outerPadding ? 77*scale:0)
        .background(alignment:.leading){
            Rectangle()
                .fill(LinearGradient(colors:[palette.gold.opacity(0.77),palette.gold.opacity(0.48)],startPoint:.top,endPoint:.bottom))
                .frame(width:0.7).offset(x:(outerPadding ? 102.5:13.5)*scale)
                .accessibilityHidden(true).allowsHitTesting(false)
        }
    }

    private func emptyRow(_ scale: CGFloat) -> some View {
        HStack(spacing: 20 * scale) {
            RoundedRectangle(cornerRadius: 23 * scale)
                .fill(LinearGradient(colors: [palette.gold.opacity(0.13), palette.surface],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    Image(systemName: "book")
                        .font(.system(size: 36 * scale, weight: .medium))
                        .foregroundStyle(palette.gold)
                }
                .frame(width: 157 * scale, height: 98 * scale)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6 * scale) {
                Text("No notes yet")
                    .font(font(25, scale, serif: !palette.dark, weight: .bold))
                    .foregroundStyle(palette.ink)
                Text("Write your first note.")
                    .font(font(19, scale))
                    .foregroundStyle(palette.ink.opacity(0.90))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: newNote) {
                Image(systemName: "plus")
                    .font(.system(size: 27 * scale, weight: .medium))
                    .foregroundStyle(palette.gold)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Create your first note")
            .accessibilityIdentifier("empty-notes-create")
        }
        .padding(7 * scale)
        .frame(minHeight: 110 * scale)
        .background { rowMaterial(scale) }
    }

    private func rowMaterial(_ scale: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 29 * scale)
            .fill(LinearGradient(colors: palette.dark
                ? [Color(red: 0.14, green: 0.18, blue: 0.23).opacity(0.39), palette.surface.opacity(0.45), palette.surface.opacity(0.53)]
                : [Color(red: 1.0, green: 0.97, blue: 0.93).opacity(0.98), palette.surface.opacity(0.97)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 29 * scale).stroke(palette.rowBorder, lineWidth: 0.8))
            .shadow(color: .black.opacity(palette.dark ? 0.11 : 0.13), radius: 7 * scale, y: 4 * scale)
    }

    private func noteRow(_ note: Note, _ slot: Int, _ scale: CGFloat) -> some View {
        HStack(spacing: 10 * scale) {
            Button {
                open(note)
            } label: {
                HStack(spacing: 20 * scale) {
                    // A selected cover is tied to this note, while existing
                    // automatic Home covers retain the accepted slot art.
                    NotesCoverArtwork(custom:note.customCover,asset:palette.prefix + (note.artworkIndex.map{"expand_thumb_"+String($0)} ?? "thumb"+String(slot)),paperIndex:note.paperCoverIndex,hidden:note.hideCover==true)
                        .frame(width: 157 * scale, height: 98 * scale)
                        .clipShape(RoundedRectangle(cornerRadius: 23 * scale))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3 * scale) {
                        Text(note.displayTitle)
                            .font(font(25, scale, serif: !palette.dark, weight: .bold))
                            .tracking(0)
                            .lineSpacing(0)
                            .foregroundStyle(palette.ink)
                            .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                        if !visibleNoteBody(note).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(visibleNoteBody(note))
                                .font(font(19, scale))
                                .tracking(0)
                                .lineSpacing(0)
                                .foregroundStyle(palette.ink)
                                .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                        }
                        HStack(spacing: 8 * scale) {
                            Image(systemName: "doc.text")
                                .accessibilityHidden(true)
                            Text(timestamp(note.updatedAt))
                        }
                        .font(font(18, scale))
                        .tracking(0)
                        .lineSpacing(0)
                        .foregroundStyle(palette.ink.opacity(0.91))
                        .lineLimit(dynamicType.isAccessibilitySize ? 2 : 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .padding(.vertical, 5 * scale)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("note-" + note.id.uuidString)

            Menu {
                Button { open(note) } label:{Label("Open note",systemImage:"doc.text.magnifyingglass")}
                Button(role:.destructive) { delete(note) } label:{Label("Delete note",systemImage:"trash")}
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 26 * scale, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Actions for " + note.displayTitle)
        }
        .padding(.horizontal, 7 * scale)
        .background { rowMaterial(scale) }
    }

    private func timestamp(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return "Today, " + date.formatted(date: .omitted, time: .shortened)
        }
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday, " + date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func quickHeading(_ scale: CGFloat) -> some View {
        HStack(spacing: 13 * scale) {
            HomeGlyph(kind: .bloom)
                .fill(LinearGradient(colors: [palette.gold, palette.outline],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 36 * scale, height: 36 * scale)
                .accessibilityHidden(true)
            Text("Quick Access")
                .font(font(37, scale, serif: true, weight: .semibold))
                .foregroundStyle(palette.title)
                .accessibilityAddTraits(.isHeader)
            Rectangle()
                .fill(LinearGradient(colors: [palette.gold.opacity(0.8), .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 0.8)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 78 * scale)
    }

    private func quickCards(_ scale: CGFloat, _ minimumHeight: CGFloat) -> some View {
        let columnCount = dynamicType.isAccessibilitySize ? 2 : 4
        let cellWidth = (934 - 2 * 78 - CGFloat(columnCount - 1) * 17) * scale / CGFloat(columnCount)
        let columns = Array(repeating: GridItem(.fixed(cellWidth), spacing: 17 * scale), count: columnCount)
        let archUnits: CGFloat = palette.dark ? 325 : 315
        // A tall viewport must not elongate these four native controls.
        // Accessibility may enlarge the text's own two-column card layout;
        // normal portrait geometry is identical regardless of how many notes exist.
        let archHeight = archUnits * scale * (dynamicType.isAccessibilitySize ? textScale : 1)
        return GeometryReader { _ in
            ZStack(alignment: .bottomTrailing) {
                LazyVGrid(columns: columns, spacing: 12 * scale) {
                    accessCard("folder", "Folders", 1, scale, cellWidth, archHeight)
                    accessCard("tag", "Tags", 2, scale, cellWidth, archHeight)
                    accessCard("square.stack", "Collections", 3, scale, cellWidth, archHeight)
                    accessCard("archivebox", "Archive", 4, scale, cellWidth, archHeight)
                }
                .padding(.horizontal, 78 * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                floatingNewNote(scale)
                    .padding(.trailing, 64 * scale)
                    .padding(.bottom, 48 * scale)
            }
        }
        .frame(minHeight: minimumHeight)
    }

    private func accessCard(_ icon: String, _ label: String, _ index: Int, _ scale: CGFloat, _ cellWidth: CGFloat, _ archHeight: CGFloat) -> some View {
        Button(action: { switch index { case 1: folders(); case 2: tags(); case 3: collections(); default: archive() } }) {
            ZStack(alignment: .top) {
                // Only the real native icons, labels and thin outline on top
                // of the continuous scene. The panorama is never another card.
                VStack(spacing: 8 * scale) {
                    Group {
                        if index == 3 {
                            HomeGlyph(kind: .collections)
                                .stroke(style: StrokeStyle(lineWidth: max(1.2, 3.5 * scale), lineCap: .round, lineJoin: .round))
                                .frame(width: 43 * scale, height: 43 * scale)
                        } else {
                            Image(systemName: icon)
                                .font(.system(size: 39 * scale, weight: .regular))
                                .frame(width: 43 * scale, height: 43 * scale)
                        }
                    }
                    .foregroundStyle(palette.dark ? palette.gold : palette.title)
                    .accessibilityHidden(true)
                    Text(label)
                        .font(font(23, scale, serif: palette.dark, weight: .medium))
                        .minimumScaleFactor(0.72)
                        .lineLimit(1)
                    Text(String([folderCount, tagCount, collectionCount, archiveCount][index-1]))
                        .font(font(20, scale))
                }
                .foregroundStyle(palette.ink)
                .padding(.top, 40 * scale)
                .padding(.horizontal, 3 * scale)
                // Fade only the native frame's metallic stroke toward the
                // desk, never the illustration image beneath it.
                ArchFrame().stroke(LinearGradient(stops: [
                    .init(color: palette.outline, location: 0),
                    .init(color: palette.outline, location: 0.72),
                    .init(color: palette.outline.opacity(0.18), location: 0.92),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                ArchFrame().stroke(LinearGradient(stops: [
                    .init(color: palette.outline.opacity(0.48), location: 0),
                    .init(color: palette.outline.opacity(0.48), location: 0.70),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                    .padding(6 * scale)
            }
            .frame(width: cellWidth, height: archHeight)
            .clipShape(ArchFrame())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier("quick-" + label.lowercased())
    }

    private func floatingNewNote(_ scale: CGFloat) -> some View {
        Button(action: newNote) {
            Image(systemName: "plus")
                .font(.system(size: 50 * scale, weight: .light))
                .foregroundStyle(palette.dark ? palette.title : .white)
                .frame(width: max(44, 126 * scale), height: max(44, 126 * scale))
                .background { gildedMaterial(Circle(), scale, bright: false) }
        }
        .accessibilityLabel("Create a new note")
        .accessibilityIdentifier("floating-new-note")
    }

    private func bottomBar(_ scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            tabLabel(palette.dark ? "house" : "house.fill", "Notes", selected: true, scale)
                .accessibilityAddTraits(.isSelected)
            Button(action: folders) {
                tabLabel("folder", "Folders", selected: false, scale).contentShape(Rectangle())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Folders")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("folders-tab")
            Button(action: tags) { tabLabel("tag", "Tags", selected: false, scale) }.accessibilityLabel("Tags").accessibilityIdentifier("tags-tab")
            Button(action: more) { tabLabel("square.grid.2x2", "More", selected: false, scale) }.accessibilityLabel("More").accessibilityIdentifier("more-tab")
        }
        .padding(12 * scale)
        .frame(minHeight: 131 * scale)
        .background {
            Capsule().fill(LinearGradient(colors: palette.dark
                ? [Color(red: 0.19, green: 0.17, blue: 0.14), palette.surface, palette.background]
                : [Color.white, palette.surface, Color(red: 0.95, green: 0.89, blue: 0.81)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(Capsule().stroke(LinearGradient(colors: [Color.white.opacity(0.85), palette.gold, palette.outline, palette.gold],
                                                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
        .overlay(Capsule().stroke(palette.dark ? palette.outline : .white, lineWidth: 0.8).padding(4 * scale))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 4)
        .padding(.horizontal, 64 * scale)
    }

    private func tabLabel(_ icon: String, _ title: String, selected: Bool, _ scale: CGFloat) -> some View {
        VStack(spacing: 10 * scale) {
            Image(systemName: icon)
                .font(.system(size: 35 * scale, weight: .regular))
            Text(title)
                .font(font(22, scale, serif: palette.dark, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.74)
        }
        .frame(maxWidth: .infinity, minHeight: max(44, 104 * scale))
        .foregroundStyle(selected ? (palette.dark ? palette.title : .white) : palette.ink)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 46 * scale)
                    .fill(LinearGradient(colors: palette.dark
                        ? [Color(red: 0.21, green: 0.20, blue: 0.17), Color(red: 0.11, green: 0.10, blue: 0.09)]
                        : [Color(red: 0.73, green: 0.73, blue: 0.46), Color(red: 0.55, green: 0.56, blue: 0.27)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 46 * scale)
                        .fill(RadialGradient(colors: [(palette.dark ? Color(red: 1, green: 0.66, blue: 0.26) : Color.white).opacity(0.73), .clear],
                                             center: palette.dark ? .bottomTrailing : .topLeading,
                                             startRadius: 0, endRadius: 105 * scale)))
                    .overlay(RoundedRectangle(cornerRadius: 46 * scale)
                        .stroke(LinearGradient(colors: [.white.opacity(0.72), palette.outline.opacity(0.20), palette.gold.opacity(0.85)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
                    .shadow(color: palette.gold.opacity(palette.dark ? 0.27 : 0.18), radius: 5 * scale, y: 2 * scale)
            }
        }
    }

    private func unavailableTab(_ icon: String, _ label: String, _ scale: CGFloat) -> some View {
        Button(action: {}) { tabLabel(icon, label, selected: false, scale).opacity(0.78) }
            .disabled(true)
            .accessibilityLabel(label + ", unavailable")
    }
}

// Text-free ornament cells. The original soft bevels and gold highlights are
// carried by the skin, not by flattening a screen underneath invisible buttons.
private enum FolderFinish {
    case rail, activeTab, activeChip, chip, add, back, search, options
    var tile: CGRect {
        switch self {
        case .rail: return CGRect(x:0,y:0,width:820,height:138)
        case .activeTab: return CGRect(x:0,y:142,width:196,height:112)
        case .activeChip: return CGRect(x:200,y:142,width:216,height:76)
        case .chip: return CGRect(x:420,y:142,width:190,height:74)
        case .add: return CGRect(x:614,y:142,width:132,height:132)
        case .back: return CGRect(x:0,y:278,width:70,height:70)
        case .search: return CGRect(x:74,y:278,width:70,height:70)
        case .options: return CGRect(x:148,y:278,width:70,height:70)
        }
    }
}

private struct FolderOrnament: View {
    let asset: String
    let finish: FolderFinish
    var body: some View {
        Canvas { context, size in
            let r=finish.tile
            let sx=size.width/r.width, sy=size.height/r.height
            var layer=context
            layer.clip(to: Path(CGRect(origin:.zero,size:size)),style:FillStyle(antialiased:false))
            layer.draw(context.resolve(Image(asset)),in:CGRect(x:-r.minX*sx,y:-r.minY*sy,width:824*sx,height:366*sy))
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

private struct FolderScene: View {
    let asset: String
    @Environment(\.displayScale) private var pixels
    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let art=context.resolve(Image(asset))
            let widthScale=size.width/934
            let fit=min(widthScale,size.height/1684)
            // Move the intact desk, flowers and books slightly higher on tall
            // phones. The window and native rail do not move.
            let lift=min(42*fit,max(0,size.height-1684*widthScale)*0.24)
            func pixel(_ y:CGFloat)->CGFloat { (y*pixels).rounded()/pixels }
            let src:[CGFloat]=[0,330,1180,1480,1684]
            let dst:[CGFloat]=[0,pixel(330*fit),pixel(size.height-504*fit-lift),
                pixel(size.height-204*fit-lift),size.height]
            for i in 0..<4 {
                let h=dst[i+1]-dst[i]
                guard h>0 else { continue }
                var layer=context
                layer.clip(to:Path(CGRect(x:0,y:dst[i],width:size.width,height:h)),style:FillStyle(antialiased:false))
                let sy=h/(src[i+1]-src[i])
                layer.draw(art,in:CGRect(x:0,y:dst[i]-src[i]*sy,width:size.width,height:1684*sy))
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// Reference Folders artwork is UI-free; all text, controls, filters and rows
/// are native and derived from the local notebook.
struct NotesFoldersView: View {
    let folders: [NoteFolder]
    let notes: [Note]
    let goHome: () -> Void
    let goNotesRoot: () -> Void
    let goFoldersRoot: () -> Void
    let detailBackToCaller: Bool
    let open: (Note) -> Void
    let newNote: (String) -> Void
    let createFolder: () -> Void
    var createChildFolder:(String)->Void={_ in}
    var checklistHere:(String)->Void={_ in}
    var scanHere:(String)->Void={_ in}
    var onPinNote:(Note)->Void={_ in}
    var onFavoriteNote:(Note)->Void={_ in}
    var onArchiveNote:(Note)->Void={_ in}
    var onDeleteNote:(Note)->Void={_ in}
    var onUpdateFolder:(NoteFolder,String,Bool) async throws->Void={_,_,_ in}
    var appearanceSnapshot:NotesSnapshot?=nil
    var onUpdateFolderAppearance:((NoteFolder,NotesSnapshot,PaperFolderDraftChoice) async throws->Void)?=nil
    var createMenu: () -> Void = {}
    var checklist: () -> Void = {}
    var scan: () -> Void = {}
    var draw: () -> Void = {}
    var globalSearch: () -> Void = {}
    var createPage:(()->Void)?=nil
    var notifications:(()->Void)?=nil
    let tags: () -> Void
    let more: () -> Void
    @Binding var active: String?
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1
    @State private var filter = "all"
    @State private var search = false
    @State private var query = ""
    @State private var sorted = false
    @State private var paperFolderOptionsOwner:UUID?
    @State private var paperFolderOptionsPresented=false
    @State private var detailSorted = false
    @State private var paperFolderGrid=false
    @AppStorage("grapsee.paper.defaultGrid") private var paperDefaultGrid=false
    @State private var paperFolderTrail:[String]=[]
    @State private var paperVisibleNote:UUID?
    @State private var paperFolderHeadingVisible=true
    @State private var paperRenameFolder:NoteFolder?
    @State private var paperAppearanceRequest:PaperFolderAppearanceRequest?
    @State private var paperRenameName=""
    @State private var paperFolderFeedback:String?
    @State private var paperFolderBusy=false
    @FocusState private var folderSearchFocused: Bool
    @State private var options = false

    private var p: NotesPalette { NotesPalette(dark: scheme == .dark) }
    private var current: NoteFolder? { folders.first { $0.id == active } }
    private var visible: [NoteFolder] {
        let source=paper ? orderedChildFolders(folders,parentId:nil,alphabetical:sorted):folders
        let term=paper ? query.trimmingCharacters(in:.whitespacesAndNewlines):query
        let rows = source.filter { (filter == "all" || $0.id == filter) &&
            (term.isEmpty || $0.name.localizedCaseInsensitiveContains(term)) }
        return !paper && sorted ? rows.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } : rows
    }
    private func back() {
        if search {folderSearchFocused=false;query="";search=false}
        else if options {options=false}
        else if active != nil {
            if paper,let previous=paperFolderTrail.popLast(){active=previous;query="";search=false;paperVisibleNote=nil;paperFolderHeadingVisible=true}
            else if detailBackToCaller {goHome()}
            else {active=nil;query="";search=false;detailSorted=false}
        }
        else {goHome()}
    }
    private func font(_ value: CGFloat, _ s: CGFloat, serif: Bool = false) -> Font {
        serif ? Font.custom("Georgia", fixedSize:value*s*textScale) : Font.system(size:value*s*textScale)
    }

    private var ampleText: Bool { textScale > 1.20 }
    private func ornament(_ finish:FolderFinish) -> some View {
        FolderOrnament(asset:p.prefix+"folder_finishes",finish:finish)
    }
    private func round(_ finish:FolderFinish, _ label:String, _ s:CGFloat,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            ornament(finish).frame(width:69*s,height:69*s)
                .shadow(color:.black.opacity(p.dark ? 0.08 : 0.14),radius:4*s,y:4*s)
                .frame(width:85*s,height:max(44,82*s)).contentShape(Rectangle())
        }.accessibilityLabel(label)
    }
    var body: some View {
        Group{
            if paper{
                if let current{paperFolderDetail(current)}else{paperLibrary}
            }else{legacyLibrary}
        }.sheet(item:$paperAppearanceRequest){request in
            PaperFolderAppearanceEditor(request:request,close:{
                if paperAppearanceRequest?.id==request.id{paperAppearanceRequest=nil}
            },apply:{choice in
                guard paperAppearanceRequest?.id==request.id,let onUpdateFolderAppearance else{throw NotesError.changedOnDisk}
                try await onUpdateFolderAppearance(request.folder,request.snapshot,choice)
            })
        }
    }
    private func openFolderAppearance(_ folder:NoteFolder,snapshot:NotesSnapshot?){
        guard let snapshot,onUpdateFolderAppearance != nil,appearanceSnapshot==snapshot,
              snapshot.folders.first(where:{$0.id==folder.id})==folder,
              paperAppearanceRequest==nil,!paperFolderBusy else{return}
        paperAppearanceRequest=PaperFolderAppearanceRequest(folder:folder,snapshot:snapshot)
    }

    private var legacyLibrary: some View {
        GeometryReader { safe in
            GeometryReader { g in
                let width=min(g.size.width,520)
                let s=width/934
                let top=max(0,safe.safeAreaInsets.top-110*s)
                let railBottom=max(72*s,safe.safeAreaInsets.bottom+5*s)
                let railHeight=ampleText ? max(137*s,84*textScale) : 137*s
                ZStack(alignment:.bottom) {
                    FolderScene(asset:p.prefix+"folders_scene")
                    ScrollView {
                        VStack(spacing:0) {
                            header(s)
                            if options {
                                HStack {
                                    if let folder=current {
                                        Button{detailSorted.toggle();options=false}label:{Label(detailSorted ? "Most recent":"Sort by title",systemImage:detailSorted ? "clock":"arrow.up.arrow.down")}
                                        Spacer()
                                        Button{options=false;newNote(folder.id)}label:{Label("New note",systemImage:"square.and.pencil")}
                                    } else {
                                        Button{sorted.toggle();options=false}label:{Label(sorted ? "Original order":"Sort by name",systemImage:"arrow.up.arrow.down")}
                                        Spacer()
                                        Button{options=false;createFolder()}label:{Label("New folder",systemImage:"folder.badge.plus")}
                                    }
                                }.font(font(24,s)).padding(.horizontal,65*s)
                            }
                            if search {
                                TextField(current == nil ? "Find a folder" : "Search notes",text:$query)
                                    .focused($folderSearchFocused).submitLabel(.search).onSubmit{folderSearchFocused=false}.textFieldStyle(.roundedBorder).padding(.horizontal,65*s).accessibilityIdentifier(current==nil ? "folder-search-input":"folder-note-search-input")
                            }
                            if let current { detailRows(current,s) } else {
                                chips(s).padding(.bottom,(p.dark ? 36 : 34)*s)
                                ForEach(visible) { folder in folderRow(folder,s) }
                                if visible.isEmpty { Text("No matching folders.").padding() }
                            }
                        }.padding(.top,top).padding(.bottom,max(420*s,railHeight+railBottom+62))
                    }.scrollDismissesKeyboard(.interactively).frame(maxWidth:.infinity,maxHeight:.infinity)
                    HStack {
                        Spacer(minLength:0)
                        Button {
                            folderSearchFocused=false;if let current {newNote(current.id)} else {createFolder()}
                        } label: {
                            ornament(.add).frame(width:132*s,height:132*s)
                                .shadow(color:(p.dark ? p.gold : .black).opacity(0.24),radius:6*s,y:5*s)
                                .contentShape(Circle())
                        }.accessibilityLabel(current == nil ? "Create folder" : "Create note")
                    }.padding(.trailing,69*s).padding(.bottom,max(326*s,railBottom+railHeight+36*s))
                    rail(s,railHeight).padding(.bottom,railBottom)
                }.frame(width:width,height:g.size.height).frame(maxWidth:.infinity)
            }.ignoresSafeArea(.container,edges:.vertical)
        }.foregroundStyle(p.ink).buttonStyle(.plain)
    }

    private func title(_ s:CGFloat)->some View {
        Text(current?.name ?? "Folders").font(font(71,s,serif:true))
            .foregroundStyle(p.dark ? Color(red:0.97,green:0.90,blue:0.81) : Color(red:0.20,green:0.21,blue:0.08))
            .lineLimit(ampleText ? nil : 1).accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("folder-page-title")
    }
    private func brand(_ s:CGFloat)->some View {
        HStack(spacing:5*s) {
            Image(p.prefix+"leaf").resizable().scaledToFit()
                .frame(width:57*s,height:57*s).accessibilityHidden(true)
            Text("Grapsee Notes").font(font(33,s,serif:true))
        }
    }
    private var subtitle:String {current == nil ? "Organise your notes into meaningful spaces." : "Notes in this folder."}
    @ViewBuilder private func header(_ s:CGFloat)->some View {
        if ampleText {
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    round(.back,"Back",s,back); Spacer()
                    searchControl(s); optionsControl(s)
                }
                brand(s); title(s); Text(subtitle).font(font(24,s))
            }.padding(.horizontal,60*s).padding(.top,100*s).padding(.bottom,20*s)
        } else {
            ZStack(alignment:.topLeading) {
                Color.clear
                round(.back,"Back",s,back).position(x:94*s,y:(p.dark ? 120 : 130)*s)
                searchControl(s).position(x:752*s,y:(p.dark ? 119 : 115)*s)
                optionsControl(s).position(x:839*s,y:(p.dark ? 119 : 115)*s)
                brand(s).offset(x:159*s,y:91*s)
                title(s).frame(width:530*s,alignment:.leading).offset(x:158*s,y:143*s)
                Text(subtitle).font(font(24,s)).offset(x:86*s,y:231*s)
                HStack(spacing:0) {
                    Rectangle().fill(p.gold)
                    Rectangle().fill(p.gold).frame(width:8*s,height:8*s).rotationEffect(.degrees(45))
                    Rectangle().fill(LinearGradient(colors:[p.gold,.clear],startPoint:.leading,endPoint:.trailing)).frame(width:36*s)
                }.frame(width:110*s,height:3*s).offset(x:86*s,y:281*s).accessibilityHidden(true)
            }.frame(height:(p.dark ? 333 : 335)*s)
        }
    }
    private func searchControl(_ s:CGFloat)->some View {
        round(.search,current == nil ? "Search folders" : "Search notes",s) {search.toggle();query="";folderSearchFocused=search}
    }
    private func optionsControl(_ s:CGFloat)->some View {
        round(.options,current == nil ? "Folder options" : "Note options",s) {folderSearchFocused=false;options.toggle()}
    }

    private func chips(_ s:CGFloat)->some View {
        let all=chip("all","All Folders","folder",214,s), personal=chip("personal","Personal","person",189,s)
        let work=chip("work","Work","briefcase",173,s), study=chip("study","Study","book",178,s)
        return Group {
            if ampleText {
                VStack(spacing:8) { HStack {all;personal}; HStack {work;study} }
            } else {
                HStack(spacing:17*s) {all;personal;work;study}
            }
        }.padding(.horizontal,60*s)
    }
    private func chip(_ id:String,_ label:String,_ icon:String,_ units:CGFloat,_ s:CGFloat)->some View {
        let chosen=filter==id
        return Button {filter=id} label: {
            HStack(spacing:8*s) {
                Image(systemName:icon).font(.system(size:32*s,weight:.regular))
                    .foregroundStyle(chosen && !p.dark ? Color.white : (p.dark ? p.gold : p.title))
                Text(label).font(font(24,s,serif:p.dark))
                    .foregroundStyle(chosen && !p.dark ? Color.white : p.ink).lineLimit(ampleText ? nil : 1)
            }.frame(width:ampleText ? nil : units*s)
                .frame(maxWidth:ampleText ? .infinity : nil,minHeight:ampleText ? 48*textScale : (p.dark ? 76 : 71)*s)
                .background {ornament(chosen ? .activeChip : .chip)}
                .contentShape(Capsule())
        }.accessibilityLabel(label).accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private static let folderArtworkPalette:[(hex:UInt32,name:String)] = [
        (0x7a854b,"olive"),(0xb8bca4,"sage"),(0x89a4a7,"blue gray"),(0xc9977b,"terracotta"),
        (0xd4aa62,"gold"),(0xb2a2bd,"lavender"),(0xd1a0a1,"rose")]
    private static let folderArtworkSymbols=["folder","book","leaf","laptopcomputer","square.3.layers.3d","leaf.arrow.circlepath","lightbulb","star","mountain.2","photo","graduationcap","briefcase","heart","ellipsis"]

    private func folderArtworkColorIndex(_ folder:NoteFolder)->Int{min(max(0,folder.color),Self.folderArtworkPalette.count-1)}
    private func folderArtworkSymbolIndex(_ folder:NoteFolder)->Int{min(max(0,folder.icon),Self.folderArtworkSymbols.count-1)}
    private func folderArtworkAccessibilityValue(_ folder:NoteFolder)->String{
        let colorIndex=folderArtworkColorIndex(folder),iconIndex=folderArtworkSymbolIndex(folder)
        let color=Self.folderArtworkPalette[colorIndex]
        let colorValue="Folder color "+String(colorIndex+1)+", "+color.name+(colorIndex==folder.color ? "":" (displayed fallback)")
        let iconValue="icon "+Self.folderArtworkSymbols[iconIndex]+(iconIndex==folder.icon ? "":" (displayed fallback)")
        let coverValue=(0..<4).contains(folder.cover) ? "Cover "+String(folder.cover+1):(folder.cover<0 ? "No cover":"Saved cover unavailable")
        return colorValue+"; "+iconValue+"; "+coverValue
    }

    @ViewBuilder private func folderArt(_ folder:NoteFolder,_ s:CGFloat)->some View {
        if folder.paperIllustration != nil || folder.customCover != nil{
            PaperFolderArtwork(folder:folder,dark:p.dark).frame(width:132*s,height:98*s)
        }else if NoteFolder.starters.contains(where: { $0.id == folder.id }) &&
            (!paper || (folder.cover < 0 && folder.color==0 && folder.icon==0)) {
            Image(p.prefix+"folder_"+String(folder.art)).resizable().scaledToFit()
                .frame(width:132*s,height:98*s).offset(x:(p.dark ? 1 : 3)*s,y:(p.dark ? 5 : 0)*s).accessibilityHidden(true)
        } else {
            let value=Self.folderArtworkPalette[folderArtworkColorIndex(folder)].hex
            let tone=Color(red:Double((value>>16)&255)/255,green:Double((value>>8)&255)/255,blue:Double(value&255)/255)
            ZStack {
                Image(systemName:"folder.fill").resizable().scaledToFit().foregroundStyle(tone).frame(width:130*s,height:93*s)
                if (0..<4).contains(folder.cover) {
                    Image(p.prefix+"expand_cover_"+String(folder.cover)).resizable().scaledToFill()
                        .frame(width:78*s,height:55*s).clipShape(RoundedRectangle(cornerRadius:8*s))
                }
                Image(systemName:Self.folderArtworkSymbols[folderArtworkSymbolIndex(folder)])
                    .font(.system(size:34*s,weight:.medium))
                    .foregroundStyle(Color.white).shadow(color:.black.opacity(0.65),radius:2)
            }.frame(width:132*s,height:98*s).offset(x:(p.dark ? 1 : 3)*s,y:(p.dark ? 5 : 0)*s).accessibilityHidden(true)
        }
    }
    private func folderRow(_ folder:NoteFolder,_ s:CGFloat)->some View {
        let count=notes.filter {$0.folderId==folder.id}.count
        let noteCount=String(count)+(count==1 ? " note" : " notes")
        return VStack(spacing:0) {
            Button {folderSearchFocused=false;active=folder.id;query="";search=false;options=false;detailSorted=false} label: {
                HStack(spacing:0) {
                    folderArt(folder,s)
                    VStack(alignment:.leading,spacing:4*s) {
                        Text(folder.name).font(font(36,s,serif:true)).lineLimit(2)
                        HStack(spacing:13*s) {
                            Image(systemName:"doc.text").font(.system(size:25*s)).foregroundStyle(p.title)
                            Text(noteCount).font(font(25,s))
                        }
                    }.padding(.leading,35*s)
                    Spacer(minLength:2*s)
                    Image(systemName:"chevron.right").font(.system(size:24*s,weight:.medium))
                        .foregroundStyle(p.dark ? p.gold : p.title)
                }.padding(.leading,35*s).padding(.trailing,29*s)
                    .frame(maxWidth:.infinity,minHeight:(p.dark ? 117 : 126)*s,alignment:.leading)
                    .background {
                        if p.dark {
                            RoundedRectangle(cornerRadius:28*s)
                                .fill(LinearGradient(colors:[Color(red:0.067,green:0.11,blue:0.15).opacity(0.82),
                                    Color(red:0.09,green:0.14,blue:0.19).opacity(0.72)],startPoint:.top,endPoint:.bottom))
                                .overlay(RoundedRectangle(cornerRadius:28*s).strokeBorder(Color.white.opacity(0.14),lineWidth:s))
                        }
                    }.contentShape(Rectangle())
            }.accessibilityLabel("Folder "+folder.name+", "+noteCount)
                .contextMenu{
                    if onUpdateFolderAppearance != nil{
                        Button("Appearance"){openFolderAppearance(folder,snapshot:appearanceSnapshot)}
                            .accessibilityIdentifier("paper-folder-appearance-"+folder.id)
                    }
                }
            if !p.dark {Rectangle().fill(p.outline.opacity(0.25)).frame(height:s)}
        }.padding(.horizontal,63*s).padding(.bottom,(p.dark ? 10 : 2)*s)
    }

    private func detailRows(_ folder:NoteFolder,_ s:CGFloat) -> some View {
        let term=Data(query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping.utf8)
        func matches(_ value:String)->Bool{term.isEmpty||Data(value.lowercased().precomposedStringWithCanonicalMapping.utf8).range(of:term) != nil}
        let matching=notes.filter { $0.folderId==folder.id && !$0.archived && (matches($0.displayTitle)||matches(searchableNoteText($0))) }
        let rows=detailSorted ? matching.sorted{
            let order=$0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle)
            return order == .orderedSame ? $0.id.uuidString<$1.id.uuidString : order == .orderedAscending
        } : matching.sorted{$0.updatedAt==$1.updatedAt ? $0.id.uuidString<$1.id.uuidString : $0.updatedAt>$1.updatedAt}
        return VStack(alignment:.leading,spacing:12) {
            if rows.isEmpty { Text(query.isEmpty ? "No notes in this folder yet." : "No matching notes.").font(font(26,s)) }
            ForEach(rows) { note in
                Button {folderSearchFocused=false;open(note)} label: {
                    HStack(alignment:.center,spacing:10){
                        if note.customCover != nil || note.artworkIndex != nil || note.paperCoverIndex != nil{
                            NotesCoverArtwork(custom:note.customCover,asset:p.prefix+"expand_thumb_"+String(note.artworkIndex ?? 0),paperIndex:note.paperCoverIndex,hidden:note.hideCover==true)
                                .frame(width:158*s,height:97*s).clipShape(RoundedRectangle(cornerRadius:15*s)).accessibilityHidden(true)
                        }
                        VStack(alignment:.leading){
                            Text(note.displayTitle).font(font(34,s,serif:true))
                            Text(visibleNoteBody(note)).font(font(24,s)).lineLimit(2)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
                }
            }
        }.padding(.horizontal,65*s)
    }

    private func rail(_ s:CGFloat,_ height:CGFloat)->some View {
        HStack(spacing:0) {
            railItem("house","Notes",false,s,goNotesRoot)
            railItem("folder.fill","Folders",true,s,{folderSearchFocused=false; if detailBackToCaller {goFoldersRoot()} else {active=nil;query="";search=false;options=false;detailSorted=false}})
            railItem("tag","Tags",false,s,tags).accessibilityIdentifier("tags-tab")
            railItem("square.grid.2x2","More",false,s,more).accessibilityIdentifier("more-tab")
        }.padding(.horizontal,20*s).padding(.vertical,12*s).frame(height:height)
            .background {ornament(.rail).shadow(color:.black.opacity(0.18),radius:6*s,y:4*s)}
            .padding(.horizontal,58*s)
    }
    private func railItem(_ icon:String,_ label:String,_ selected:Bool,_ s:CGFloat,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            VStack(spacing:8*s) {
                Image(systemName:icon).font(.system(size:39*s,weight:.regular))
                    .foregroundStyle((selected || p.dark) ? Color(red:1,green:0.85,blue:0.62) : p.title)
                Text(label).font(font(23,s,serif:p.dark)).lineLimit(2)
                    .foregroundStyle(selected && !p.dark ? .white : p.ink)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .background {if selected {ornament(.activeTab)}}
                .contentShape(Capsule())
        }.accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected : [])
    }

}

// Grapsee Paper Phase 1. The artwork is isolated from the handover; layout,
// content and controls remain native. Legacy screens above are not removed.
struct PaperNoteArtwork:View {
    let note:Note
    let dark:Bool
    var forceCover=false
    @AppStorage("grapsee.paper.showCovers") private var showCovers=true
    static let addedCovers=["paper_p5_thumb","paper_p6","paper_p7","paper_p4_thumb","paper_p8","paper_book0l","paper_book1l","paper_p2","paper_p3","paper_p11","paper_p9","paper_p10","paper_p12"]
    static func asset(index:Int,dark:Bool)->String?{
        guard addedCovers.indices.contains(index) else{return nil}
        if index==5{return dark ? "paper_book0d":"paper_book0l"}
        if index==6{return dark ? "paper_book1d":"paper_book1l"}
        return addedCovers[index]
    }
    var body:some View{
        let suffix=dark ? "d":"l"
        let automatic=["paper_p2","paper_p3","paper_book0"+suffix,"paper_book1"+suffix][note.resolvedArtworkIndex%4]
        let explicit=note.paperCoverIndex.flatMap{Self.asset(index:$0,dark:dark)}
        let legacy=note.artworkIndex.map{(dark ? "dark_":"light_")+"expand_thumb_"+String($0)}
        if note.hideCover==true{Color.clear.accessibilityHidden(true)}
        else if showCovers || forceCover{
            NotesCoverArtwork(custom:note.customCover,asset:explicit ?? legacy ?? automatic).accessibilityHidden(true)
        }else{
            let p=GrapseePaperPalette(dark:dark)
            ZStack{p.fill;GrapseePaperIcon(name:"FileText",size:28,color:p.secondary)}.accessibilityHidden(true)
        }
    }
}

/// Immutable rendered owner: appearance edits never rebuild unrelated folder
/// metadata or overwrite a newer notebook snapshot.
private struct PaperFolderAppearanceRequest:Identifiable{
    let id=UUID()
    let folder:NoteFolder
    let snapshot:NotesSnapshot
}

private struct PaperFolderAppearanceEditor:View{
    let request:PaperFolderAppearanceRequest
    let close:()->Void
    let apply:(PaperFolderDraftChoice) async throws->Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice:PaperFolderDraftChoice
    @State private var active=false
    @State private var busy=false
    @State private var feedback:String?
    @State private var catalogueOwner:UUID?
    @State private var photo:PhotosPickerItem?
    @State private var photoOwner:UUID?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var dark:Bool{scheme == .dark}
    private var pending:NoteFolder{
        request.folder.withAppearance(color:choice.color,icon:choice.icon,cover:choice.legacyCover,
            paperIllustration:choice.illustration,customCover:choice.custom,catalogArtworkID:choice.catalogArtworkID,
            catalogArtworkSHA256:choice.catalogArtworkSHA256)
    }
    private var plain:Bool{choice.illustration == nil || choice.illustration == -1}
    private var hasAutomaticArtwork:Bool{PaperFolderArtwork.defaultIllustrations[request.folder.id] != nil}
    private var automatic:Bool{hasAutomaticArtwork && choice.illustration==nil && choice.custom==nil && choice.legacyCover == -1}
    private var noArtwork:Bool{(choice.illustration == -1 || (!hasAutomaticArtwork && choice.illustration==nil)) && choice.custom==nil && choice.legacyCover == -1}
    init(request:PaperFolderAppearanceRequest,close:@escaping()->Void,apply:@escaping(PaperFolderDraftChoice) async throws->Void){
        self.request=request;self.close=close;self.apply=apply
        let folder=request.folder
        _choice=State(initialValue:PaperFolderDraftChoice(illustration:folder.paperIllustration,color:folder.color,
            icon:folder.icon,legacyCover:folder.cover,custom:folder.customCover,
            catalogArtworkID:folder.catalogArtworkID,catalogArtworkSHA256:folder.catalogArtworkSHA256))
    }
    var body:some View{
        VStack(spacing:0){
            HStack{
                Button{guard active,!busy else{return};active=false;close()}label:{
                    GrapseePaperIcon(name:"X",size:21,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Cancel appearance").accessibilityIdentifier("paper-folder-appearance-cancel").disabled(busy)
                Spacer();PaperCopy(value:"Folder appearance",size:17.2,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                Spacer();Color.clear.frame(width:44,height:44).accessibilityHidden(true)
            }.padding(.horizontal,8)
            ScrollView{
                VStack(alignment:.leading,spacing:15){
                    VStack(spacing:6){
                        PaperFolderArtwork(folder:pending,dark:dark,forceIllustrations:true).frame(width:180,height:148)
                        PaperCopy(value:request.folder.name,size:18,bold:true,color:p.text)
                        PaperCopy(value:status,size:13,color:p.secondary).accessibilityIdentifier("paper-folder-appearance-status")
                    }.frame(maxWidth:.infinity).accessibilityElement(children:.contain).accessibilityIdentifier("paper-folder-appearance-preview")
                    HStack(spacing:9){
                        if hasAutomaticArtwork{
                            choiceButton("Automatic",icon:"RotateCw",selected:automatic,id:"paper-folder-appearance-automatic"){clearArtwork(illustration:nil)}
                        }
                        choiceButton("Remove artwork",icon:"X",selected:noArtwork,id:"paper-folder-appearance-none"){
                            clearArtwork(illustration:hasAutomaticArtwork ? -1:nil)
                        }
                    }
                    PaperCopy(value:"Illustrated covers",size:16,bold:true,color:p.text)
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:typeSize.isAccessibilitySize ? 2:3),spacing:9){
                        ForEach(0..<9){index in
                            Button{clearArtwork(illustration:index)}label:{
                                Image("paper_f"+String(index)).resizable().scaledToFit().padding(7)
                                    .frame(maxWidth:.infinity,minHeight:78,maxHeight:105)
                                    .background(choice.illustration==index ? p.tint:p.fill,in:RoundedRectangle(cornerRadius:12))
                                    .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(choice.illustration==index ? p.action:Color.clear,lineWidth:1.5))
                                    .contentShape(Rectangle())
                            }.accessibilityLabel("Illustrated cover \(index+1)")
                                .accessibilityIdentifier("paper-folder-appearance-cover-\(index)")
                                .accessibilityAddTraits(choice.illustration==index ? .isSelected:[])
                        }
                    }
                    choiceButton("Installed folder artwork",icon:"Folder",selected:choice.hasCatalogueArtwork,id:"paper-folder-appearance-catalogue"){
                        catalogueOwner=UUID()
                    }
                    PaperCopy(value:"Folder colour",size:16,bold:true,color:p.text)
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:48),spacing:7)],spacing:7){
                        ForEach(PaperFolderArtwork.colors.indices,id:\.self){index in
                            let hex=PaperFolderArtwork.colors[index]
                            let color=Color(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)
                            Button{choice.color=index;feedback=nil}label:{
                                Circle().fill(color).frame(width:30,height:30)
                                    .overlay{if choice.color==index{GrapseePaperIcon(name:"Check",size:14,color:.white)}}
                                    .frame(minWidth:48,minHeight:48).contentShape(Rectangle())
                            }.accessibilityLabel("Folder color \(index+1)").accessibilityIdentifier("paper-folder-appearance-color-\(index)")
                                .accessibilityAddTraits(choice.color==index ? .isSelected:[])
                        }
                    }
                    PaperCopy(value:"Folder icon",size:16,bold:true,color:p.text)
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:48),spacing:7)],spacing:7){
                        ForEach(PaperFolderArtwork.symbols.indices,id:\.self){index in
                            Button{choice.icon=index;feedback=nil}label:{
                                Image(systemName:PaperFolderArtwork.symbols[index]).font(.system(size:20))
                                    .foregroundStyle(choice.icon==index ? p.action:p.secondary)
                                    .frame(minWidth:48,minHeight:48).frame(maxWidth:.infinity)
                                    .background(choice.icon==index ? p.tint:p.fill,in:RoundedRectangle(cornerRadius:9)).contentShape(Rectangle())
                            }.accessibilityLabel(PaperFolderArtwork.symbols[index]).accessibilityIdentifier("paper-folder-appearance-icon-\(index)")
                                .accessibilityAddTraits(choice.icon==index ? .isSelected:[])
                        }
                    }
                    if !PaperFolderArtwork.colors.indices.contains(choice.color) || !PaperFolderArtwork.symbols.indices.contains(choice.icon){
                        PaperCopy(value:"The saved color or icon has no distinct artwork here. It stays unchanged unless you select a new one.",size:12,color:p.secondary)
                    }
                    if !plain || choice.hasCatalogueArtwork{
                        PaperCopy(value:"Folder color and icon are used when artwork is not shown.",size:12,color:p.secondary)
                    }
                    PaperCopy(value:"Legacy covers",size:16,bold:true,color:p.text)
                    ScrollView(.horizontal,showsIndicators:false){
                        HStack(spacing:8){ForEach(0..<4){index in
                            Button{clearArtwork(illustration:nil);choice.legacyCover=index}label:{
                                Image((dark ? "dark_":"light_")+"expand_cover_"+String(index)).resizable().scaledToFill()
                                    .frame(width:64,height:64).clipped().clipShape(RoundedRectangle(cornerRadius:9))
                                    .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(choice.legacyCover==index && choice.custom==nil ? p.action:Color.clear,lineWidth:2))
                                    .contentShape(Rectangle())
                            }.accessibilityLabel("Cover \(index+1)").accessibilityIdentifier("paper-folder-appearance-legacy-\(index)")
                                .accessibilityAddTraits(choice.legacyCover==index && choice.custom==nil ? .isSelected:[])
                        }}
                    }
                    PhotosPicker(selection:$photo,matching:.images){
                        HStack{
                            GrapseePaperIcon(name:"ImagePlus",size:20,color:p.action)
                            PaperCopy(value:"Choose a photo",size:14,bold:true,color:p.action)
                            Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                        }.frame(minHeight:48).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-folder-appearance-photo")
                    if photoOwner != nil{ProgressView("Importing selected photo…")}
                    if let feedback{PaperCopy(value:feedback,size:13,color:p.destructive).accessibilityIdentifier("paper-folder-appearance-error")}
                }.padding(.horizontal,22).padding(.vertical,12).disabled(busy || photoOwner != nil)
            }.scrollIndicators(.hidden)
            Button(action:save){
                Group{
                    if busy{ProgressView("Applying appearance…").tint(.white).foregroundStyle(.white)}
                    else{PaperCopy(value:"Apply",size:16,bold:true,color:.white)}
                }.frame(maxWidth:.infinity,minHeight:49).background(p.action,in:RoundedRectangle(cornerRadius:13)).contentShape(Rectangle())
            }.padding(.horizontal,22).padding(.vertical,8).disabled(busy || photoOwner != nil || pending==request.folder)
                .accessibilityIdentifier("paper-folder-appearance-apply")
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .accessibilityElement(children:.contain).accessibilityIdentifier("paper-folder-appearance-editor")
            .onAppear{active=true}
            .onDisappear{active=false;photoOwner=nil;catalogueOwner=nil}
            .interactiveDismissDisabled(busy || photoOwner != nil)
            .sheet(isPresented:Binding(get:{catalogueOwner != nil},set:{if !$0{catalogueOwner=nil}})){
                if let owner=catalogueOwner{
                    PaperCatalogueCoverPicker(role:"folder",close:{if catalogueOwner==owner{catalogueOwner=nil}},choose:{cover,entry in
                        guard active,!busy,catalogueOwner==owner else{return "The appearance editor changed. Open it again."}
                        choice.setCatalogue(cover,entry);catalogueOwner=nil;feedback=nil;return nil
                    })
                }
            }
            .onChange(of:photo){item in
                guard active,!busy,let item else{return}
                let owner=UUID();photoOwner=owner;feedback=nil
                Task{@MainActor in
                    defer{if photoOwner==owner{photoOwner=nil;photo=nil}}
                    do{
                        guard let picked=try await item.loadTransferable(type:PaperFolderPickedPhoto.self) else{throw NotesError.invalidMetadata}
                        guard active,photoOwner==owner,!busy else{return}
                        choice.custom=picked.cover;choice.illustration=nil;choice.legacyCover = -1;choice.clearCatalogue()
                    }catch{if photoOwner==owner{feedback="The photo could not be imported. Your folder has not changed."}}
                }
            }
    }
    private var status:String{
        if choice.hasCatalogueArtwork{return "Catalogue folder artwork"}
        if choice.custom != nil{return "Custom photo"}
        if let i=choice.illustration,i>=0{return "Illustrated cover \(i+1)"}
        if noArtwork{return "No artwork"}
        if choice.legacyCover>=0{return "Legacy cover \(choice.legacyCover+1)"}
        return hasAutomaticArtwork ? "Automatic":"No artwork"
    }
    private func clearArtwork(illustration:Int?){
        guard active,!busy else{return}
        choice.illustration=illustration;choice.custom=nil;choice.legacyCover = -1;choice.clearCatalogue();feedback=nil
    }
    private func choiceButton(_ title:String,icon:String,selected:Bool,id:String,action:@escaping()->Void)->some View{
        Button(action:action){
            HStack(spacing:7){
                GrapseePaperIcon(name:icon,size:18,color:selected ? p.action:p.secondary)
                PaperCopy(value:title,size:13,bold:true,color:selected ? p.action:p.text).multilineTextAlignment(.leading)
                Spacer(minLength:0)
            }.padding(.horizontal,8).frame(maxWidth:.infinity,minHeight:48).background(selected ? p.tint:p.fill,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
        }.accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func save(){
        guard active,!busy,photoOwner==nil,pending != request.folder else{return}
        let expected=choice;busy=true;feedback=nil
        Task{@MainActor in
            defer{busy=false}
            do{try await apply(expected);guard active else{return};active=false;close()}
            catch{if active{feedback="The folder changed or could not be saved. Your pending choices are not applied. Cancel and reopen to check the latest folder."}}
        }
    }
}

struct PaperFolderArtwork:View{
    @AppStorage("grapsee.paper.showIllustrations") private var showIllustrations=true
    static let defaultIllustrations:[String:Int]=["work":0,"personal":1,"journal":2,"ideas":3,"study":4,"travel":5,"projects":6,"reading":7]
    static let colors:[UInt32]=[0x7a854b,0xb8bca4,0x89a4a7,0xc9977b,0xd4aa62,0xb2a2bd,0xd1a0a1]
    static let symbols=["folder","book","leaf","laptopcomputer","square.3.layers.3d","leaf.arrow.circlepath","lightbulb","star","mountain.2","photo","graduationcap","briefcase","heart","ellipsis"]
    let illustration:Int?
    let color:Int
    let icon:Int
    let legacyCover:Int
    let custom:NoteCoverImage?
    let catalogArtwork:Bool
    let dark:Bool
    let forceIllustrations:Bool
    static func illustration(for folder:NoteFolder)->Int?{
        if let explicit=folder.paperIllustration{return (0..<9).contains(explicit) ? explicit:nil}
        if folder.cover<0 && folder.color==0 && folder.icon==0 && folder.customCover==nil{return defaultIllustrations[folder.id]}
        return nil
    }
    init(folder:NoteFolder,dark:Bool,forceIllustrations:Bool=false){
        illustration=Self.illustration(for:folder);color=folder.color;icon=folder.icon;legacyCover=folder.cover;custom=folder.customCover;catalogArtwork=folder.hasCatalogArtwork;self.dark=dark;self.forceIllustrations=forceIllustrations
    }
    init(illustration:Int?,color:Int=0,icon:Int=0,legacyCover:Int = -1,custom:NoteCoverImage?=nil,catalogArtwork:Bool=false,dark:Bool,forceIllustrations:Bool=false){
        self.illustration=illustration;self.color=color;self.icon=icon;self.legacyCover=legacyCover;self.custom=custom;self.catalogArtwork=catalogArtwork;self.dark=dark;self.forceIllustrations=forceIllustrations
    }
    var body:some View{
        if catalogArtwork,(showIllustrations || forceIllustrations),let custom{
            CustomCoverThumbnail(cover:custom,fit:true).accessibilityHidden(true)
        }else if let illustration,(0..<9).contains(illustration),custom==nil,(showIllustrations || forceIllustrations){
            Image("paper_f"+String(illustration)).resizable().scaledToFit()
                .opacity(dark ? 0.93:1).accessibilityHidden(true)
        }else{
            GeometryReader{geo in
                let value=Self.colors[min(max(0,color),Self.colors.count-1)]
                let tone=Color(red:Double((value>>16)&255)/255,green:Double((value>>8)&255)/255,blue:Double(value&255)/255)
                let width=min(geo.size.width,geo.size.height*1.18)
                let height=min(geo.size.height,width/1.18)
                ZStack{
                    Image(systemName:"folder.fill").resizable().scaledToFit().foregroundStyle(tone)
                    if !catalogArtwork && (custom != nil || (0..<4).contains(legacyCover)){
                        NotesCoverArtwork(custom:custom,asset:(dark ? "dark_":"light_")+"expand_cover_"+String(max(0,legacyCover)))
                            .frame(width:width*0.68,height:height*0.58).clipShape(RoundedRectangle(cornerRadius:width*0.05))
                    }
                    Image(systemName:Self.symbols[min(max(0,icon),Self.symbols.count-1)])
                        .font(.system(size:max(14,width*0.25),weight:.medium))
                        .foregroundStyle(.white).shadow(color:.black.opacity(0.5),radius:1.5)
                }.frame(width:width,height:height).frame(maxWidth:.infinity,maxHeight:.infinity)
            }.accessibilityHidden(true)
        }
    }
}

func paperNotebookDate(_ date:Date)->String{
    var now=Date(),calendar=Calendar.current
    let formatter=DateFormatter()
    #if DEBUG
    if PaperBatchDFixture.requested || PaperBatchCFixture.requested || PaperBatchBFixture.requested || PaperBatchAFixture.requested || PaperPhase1Fixture.requested{
        if PaperBatchDFixture.requested{now=PaperBatchDFixture.now}
        else if PaperBatchCFixture.requested{now=PaperBatchCFixture.now}
        else if PaperBatchBFixture.requested{now=PaperBatchBFixture.now}
        else if PaperBatchAFixture.requested{now=PaperBatchAFixture.now}
        else{now=PaperPhase1Fixture.now}
        calendar.timeZone=TimeZone(secondsFromGMT:0)!
        formatter.locale=Locale(identifier:"en_US");formatter.timeZone=calendar.timeZone
    }
    #endif
    formatter.timeStyle = .short
    let hour=formatter.string(from:date)
    if calendar.isDate(date,inSameDayAs:now){return "Today, "+hour}
    if let yesterday=calendar.date(byAdding:.day,value:-1,to:now),calendar.isDate(date,inSameDayAs:yesterday){return "Yesterday, "+hour}
    let days=calendar.dateComponents([.day],from:calendar.startOfDay(for:date),to:calendar.startOfDay(for:now)).day ?? 99
    formatter.timeStyle = .none
    formatter.dateFormat=(2...4).contains(days) ? "EEEE":"d MMMM"
    return formatter.string(from:date)+", "+hour
}

private struct PaperFolderScrollFrames:PreferenceKey{
    static var defaultValue:[UUID:CGRect]=[:]
    static func reduce(value:inout [UUID:CGRect],nextValue:()->[UUID:CGRect]){value.merge(nextValue()){_,new in new}}
}
private struct PaperFolderHeadingFrame:PreferenceKey{
    static var defaultValue:CGRect?=nil
    static func reduce(value:inout CGRect?,nextValue:()->CGRect?){if let next=nextValue(){value=next}}
}
struct PaperCopy: View {
    let value:String
    let size:CGFloat
    var bold=false
    let color:Color
    var body:some View {
        Text(value).font(GrapseePaperTypography.font(size,bold:bold))
            .tracking(GrapseePaperTypography.tracking(size,bold:bold)).foregroundStyle(color)
    }
}
struct PaperRibbon:Shape {
    func path(in r:CGRect)->Path{
        Path{p in
            p.move(to:CGPoint(x:r.minX,y:r.minY))
            p.addLine(to:CGPoint(x:r.maxX,y:r.minY))
            p.addLine(to:CGPoint(x:r.maxX,y:r.maxY))
            p.addLine(to:CGPoint(x:r.midX,y:r.maxY-4))
            p.addLine(to:CGPoint(x:r.minX,y:r.maxY))
            p.closeSubpath()
        }
    }
}
func paperDots(_ color:Color)->some View {
    GrapseePaperIcon(name:"Ellipsis",size:20,color:color)
}
struct PaperHomeArt:View {
    let name:String
    let dark:Bool
    @AppStorage("grapsee.paper.showIllustrations") private var showIllustrations=true
    var body:some View {
        Group{
            if showIllustrations || !["sleeping_kitten","greeting_stroke"].contains(name){
                Image("paper_home_"+name+"_"+(dark ? "d":"l")).resizable().scaledToFit()
            }else{Color.clear}
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
struct PaperIllustration:View{
    let name:String
    var forceVisible=false
    @AppStorage("grapsee.paper.showIllustrations") private var showIllustrations=true
    var body:some View{
        Group{if showIllustrations || forceVisible{Image(name).resizable().scaledToFit()}else{Color.clear}}
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}
struct PaperNavigationRail:View {
    let p:GrapseePaperPalette
    let selected:String
    var useHomeMarks:Bool=false
    var createPage:(()->Void)?=nil
    let notes:()->Void
    let folders:()->Void
    let tags:()->Void
    let more:()->Void
    let newNote:()->Void
    let checklist:()->Void
    let scan:()->Void
    let draw:()->Void
    var body:some View {
        VStack(spacing:0) {
            Rectangle().fill(p.divider).frame(height:0.7)
            HStack(spacing:0) {
                tab("Notes","FileText","notes-tab",notes)
                tab("Folders","Folder","folders-tab",folders)
                if let createPage{
                    Button(action:createPage){
                        PaperHomeArt(name:"create",dark:p.dark)
                            .frame(maxWidth:44.44).frame(height:47.11)
                            .frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
                    }.accessibilityLabel("Create").accessibilityIdentifier("paper-tab-create")
                }else{
                Menu {
                    Button("New note",action:newNote)
                    Button("Checklist",action:checklist)
                    Button("Scan",action:scan)
                    Button("Draw",action:draw)
                } label: {
                    PaperHomeArt(name:"create",dark:p.dark)
                        .frame(maxWidth:44.44).frame(height:47.11)
                        .frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
                }.accessibilityLabel("Create").accessibilityIdentifier("paper-tab-create")
                }
                tab("Tags","Tag","tags-tab",tags)
                tab("More","LayoutGrid","more-tab",more)
            }.padding(.vertical,2).padding(.horizontal,9)
        }.background(p.background.ignoresSafeArea(edges:.bottom)).buttonStyle(.plain)
    }
    private func tab(_ name:String,_ icon:String,_ id:String,_ action:@escaping()->Void)->some View {
        Button(action:action){
            VStack(spacing:3){
                // Same supplied selected Notes mark in its actual section;
                // all other navigation glyphs and the native hit stay intact.
                if useHomeMarks || (name=="Notes" && selected==name){
                    PaperHomeArt(name:name=="Notes" ? "notes_current":name=="Folders" ? "folder_tab":name=="Tags" ? "tag_tab":"more_tab",dark:p.dark)
                        .frame(maxWidth:name=="Notes" ? 29.33:name=="Folders" ? 30.22:name=="Tags" ? 34.67:36.44)
                        .frame(height:24)
                }else{
                    GrapseePaperIcon(name:icon,size:22,color:selected==name ? p.action:p.text,navigation:true,fill:selected==name ? p.tint:nil)
                }
                PaperCopy(value:name,size:11.5,bold:selected==name,color:selected==name ? p.action:p.secondary)
            }.frame(maxWidth:.infinity,minHeight:48)
                .background {Rectangle().fill(Color.clear)}
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityIdentifier(id)
            .accessibilityAddTraits(selected==name ? .isSelected:[])
    }
}
/// Private, real reminder receipts and pending requests, not a mock inbox.
/// Note titles are resolved only from the currently available local notebook.
struct PaperReminderCenter:View{
    let context:PaperReminderUIContext
    let close:()->Void
    let open:(UUID)->Void
    var dedicated=false
    var settings:(()->Void)?=nil
    @Environment(\.colorScheme) private var scheme
    @State private var rows:[PaperReminder]=[]
    @State private var loading=false
    @State private var workingID:UUID?
    @State private var error:String?
    @State private var editing:PaperReminder?
    @State private var snoozing:PaperReminder?
    @State private var retryOwner=UUID()
    @State private var retryTask:Task<Void,Never>?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        VStack(spacing:8){
            if dedicated{
                HStack{
                    Button(action:close){GrapseePaperIcon(name:"ChevronLeft",size:23,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
                        .accessibilityIdentifier("paper-notifications-close").accessibilityLabel("Back")
                    Spacer()
                    PaperCopy(value:"Notifications",size:17.2,bold:true,color:p.text)
                    Spacer()
                    if let settings{Button(action:settings){GrapseePaperIcon(name:"Settings2",size:20,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}.accessibilityLabel("Notification settings")}
                }.padding(.horizontal,8)
                HStack{
                    VStack(alignment:.leading,spacing:7){
                        PaperCopy(value:String(rows.filter(\.hasUnread).count)+" unread",size:12.8,color:p.secondary)
                        PaperCopy(value:"Updates",size:29,bold:true,color:p.text)
                    }
                    Spacer()
                    PaperIllustration(name:"paper_k7").frame(width:107,height:88)
                }.padding(.horizontal,22).padding(.top,12)
            }else{
            HStack{
                GrapseePaperIcon(name:"Bell",size:24,color:p.action)
                Text("Notifications").font(GrapseePaperTypography.font(22,bold:true)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action:close){
                    GrapseePaperIcon(name:"X",size:18,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Close notifications").accessibilityIdentifier("paper-notifications-close")
            }.padding(.horizontal,20).padding(.top,10)
            }
            Text("Local note reminders. No note text leaves this device.")
                .font(GrapseePaperTypography.font(14)).foregroundStyle(p.secondary).frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,22)
            if let error{
                Text(error).font(.subheadline).foregroundStyle(p.destructive).padding(.horizontal,20)
                    .accessibilityIdentifier("paper-notifications-feedback")
                Button("Refresh"){Task{@MainActor in await refresh()}}
                    .frame(minHeight:44).disabled(loading || workingID != nil)
            }
            ScrollView{
                LazyVStack(alignment:.leading,spacing:10){
                    if loading && rows.isEmpty{ProgressView("Checking local reminders…")}
                    else if rows.isEmpty && error==nil{
                        VStack(spacing:10){
                            GrapseePaperIcon(name:"Bell",size:32,color:p.muted)
                            Text("No reminders yet").font(GrapseePaperTypography.font(18,bold:true))
                            Text("Set a reminder while writing a note. Save the note to schedule it.")
                                .font(GrapseePaperTypography.font(14)).foregroundStyle(p.secondary).multilineTextAlignment(.center)
                        }.frame(maxWidth:.infinity).padding(.vertical,40).accessibilityIdentifier("paper-notifications-empty")
                    }
                    if dedicated && !rows.isEmpty{
                        HStack{
                            PaperCopy(value:"Today",size:18,bold:true,color:p.text)
                            Spacer()
                            Button{acknowledgeAll()}label:{
                                PaperCopy(value:"Mark all read",size:13,bold:true,color:p.action)
                                    .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                            }.disabled(workingID != nil || !rows.contains(where:{ $0.hasUnread }))
                                .accessibilityIdentifier("paper-notifications-mark-all")
                        }
                        ForEach(rows.filter{Calendar.current.isDateInToday(PaperReminderPresentation.eventDate($0))}){reminderRow($0)}
                        if rows.contains(where:{Calendar.current.isDateInYesterday(PaperReminderPresentation.eventDate($0))}){
                            PaperCopy(value:"Yesterday",size:18,bold:true,color:p.text)
                            ForEach(rows.filter{Calendar.current.isDateInYesterday(PaperReminderPresentation.eventDate($0))}){reminderRow($0)}
                        }
                        let other=rows.filter{!Calendar.current.isDateInToday(PaperReminderPresentation.eventDate($0)) && !Calendar.current.isDateInYesterday(PaperReminderPresentation.eventDate($0))}
                        if !other.isEmpty{
                            PaperCopy(value:"Other reminders",size:18,bold:true,color:p.text)
                            ForEach(other){reminderRow($0)}
                        }
                    }else{ForEach(rows){row in reminderRow(row)}}
                }.padding(20)
            }.refreshable{await refresh()}
        }.foregroundStyle(p.text).background(p.background.ignoresSafeArea()).tint(p.action)
            .buttonStyle(.plain).presentationDetents([.medium,.large])
            .interactiveDismissDisabled(workingID != nil)
            .task{await refresh()}
            .onDisappear{if retryTask != nil{retryTask?.cancel();retryTask=nil;retryOwner=UUID();workingID=nil}}
            .onReceive(NotificationCenter.default.publisher(for:PaperReminderService.remindersChanged)){_ in
                if workingID==nil{Task{@MainActor in await refresh()}}
            }
            .confirmationDialog("Snooze this reminder",isPresented:Binding(get:{snoozing != nil},set:{if !$0{snoozing=nil}}),titleVisibility:.visible){
                if let reminder=snoozing{
                    Button("5 minutes"){snoozing=nil;snooze(reminder,minutes:5)}
                    Button("15 minutes"){snoozing=nil;snooze(reminder,minutes:15)}
                    Button("1 hour"){snoozing=nil;snooze(reminder,minutes:60)}
                }
                Button("Cancel",role:.cancel){snoozing=nil}
            }message:{Text("This creates one local follow-up alert without changing the regular reminder schedule.")}
            .sheet(item:$editing,onDismiss:{Task{@MainActor in await refresh()}}){reminder in
                if let noteID=reminder.noteID{
                    PaperReminderDraftSheet(service:context.service,draftID:noteID,savedNoteID:noteID,onChanged:{_ in})
                }
            }
    }
    private func reminderRow(_ reminder:PaperReminder)->some View{
        let title=reminder.noteID.flatMap(context.noteTitle)
        return VStack(alignment:.leading,spacing:6){
            HStack(alignment:.top,spacing:10){
                GrapseePaperIcon(name:"Bell",size:19,color:reminder.hasUnread ? p.action:p.secondary)
                    .frame(width:32,height:32)
                VStack(alignment:.leading,spacing:3){
                    Text(title ?? "Saved note").font(GrapseePaperTypography.font(16,bold:true)).fixedSize(horizontal:false,vertical:true)
                    Text(PaperReminderPresentation.date(reminder.nextDueAt ?? reminder.dueAt,zoneID:reminder.zoneID)).font(.subheadline).foregroundStyle(p.secondary)
                    if reminder.repeatMode != .once || reminder.alertMinutes>0{
                        Text(PaperReminderPresentation.repeatLabel(reminder.repeatMode)+" · "+PaperReminderPresentation.alertLabel(reminder.alertMinutes)).font(.footnote).foregroundStyle(p.secondary)
                    }
                    if let deliveredAt=reminder.lastDeliveredAt{
                        Text("Last delivered "+PaperReminderPresentation.date(deliveredAt,zoneID:reminder.zoneID)).font(.footnote).foregroundStyle(p.secondary)
                    }
                    if let snoozedUntil=reminder.snoozedUntil,let status=reminder.snoozeStatus{
                        Text(status == .scheduled ? "Snoozed until "+PaperReminderPresentation.date(snoozedUntil,zoneID:reminder.zoneID):"Snooze: "+status.displayLabel)
                            .font(.footnote).foregroundStyle(status == .failed ? p.destructive:p.secondary)
                            .accessibilityIdentifier("paper-notification-snooze-status-"+reminder.id.uuidString)
                    }
                    Text(PaperReminderPresentation.status(reminder))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(reminder.status == .failed || reminder.status == .expired ? p.destructive:p.secondary)
                        .accessibilityIdentifier("paper-notification-status-"+reminder.id.uuidString)
                    if let failure=reminder.failure{
                        Text(failure).font(.footnote).foregroundStyle(p.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                }
                Spacer(minLength:0)
                if reminder.hasUnread{
                    Circle().fill(p.primaryFill).frame(width:8,height:8).accessibilityLabel("Unread")
                }
            }
            if workingID==reminder.id{ProgressView("Updating reminder…")}
            ViewThatFits(in:.horizontal){
                HStack(spacing:8){reminderActions(reminder,title:title)}
                VStack(alignment:.leading,spacing:4){reminderActions(reminder,title:title)}
            }
        }.padding(14).background(p.surface,in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(p.divider,lineWidth:0.7))
            .accessibilityElement(children:.contain).accessibilityIdentifier("paper-notification-"+reminder.id.uuidString)
    }
    @ViewBuilder private func reminderActions(_ reminder:PaperReminder,title:String?)->some View{
        if let noteID=reminder.noteID,title != nil{
            Button("Open note"){open(noteID)}.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                .disabled(workingID != nil).accessibilityIdentifier("paper-notification-open-"+reminder.id.uuidString)
            Button("Change time"){editing=reminder}
                .frame(minWidth:44,minHeight:44).contentShape(Rectangle()).disabled(workingID != nil)
                .accessibilityIdentifier("paper-notification-change-"+reminder.id.uuidString)
            if reminder.status == .delivered || reminder.lastDeliveredAt != nil{
                Button("Snooze"){snoozing=reminder}.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    .disabled(workingID != nil).accessibilityIdentifier("paper-notification-snooze-"+reminder.id.uuidString)
            }
        }
        if reminder.status == .failed && reminder.plan.next(after:Date()) != nil{
            let owner=retryOwner
            Button("Retry"){retry(reminder,owner:owner)}.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                .disabled(workingID != nil).accessibilityIdentifier("paper-notification-retry-"+reminder.id.uuidString)
        }
        if reminder.hasUnread{
            Button("Mark read"){acknowledge(reminder)}.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                .disabled(workingID != nil).accessibilityIdentifier("paper-notification-read-"+reminder.id.uuidString)
        }
        Button(reminder.status == .delivered ? "Remove":"Cancel",role:.destructive){cancel(reminder)}
            .foregroundStyle(p.destructive).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
            .disabled(workingID != nil).accessibilityIdentifier("paper-notification-cancel-"+reminder.id.uuidString)
    }
    private func refresh()async{
        guard !loading else{return}
        loading=true
        defer{loading=false}
        do{
            let current=try await context.service.list()
            rows=current.filter{$0.noteID != nil && $0.status != .canceled}
            error=nil
        }catch{self.error="Reminders could not be refreshed. The last known status is shown."}
    }
    private func retry(_ reminder:PaperReminder,owner:UUID){
        guard retryOwner==owner,workingID==nil else{return}
        workingID=reminder.id;error=nil
        retryTask=Task{@MainActor in
            defer{if retryOwner==owner{workingID=nil;retryTask=nil}}
            do{
                // Permission is requested only from this explicit re-schedule action.
                let permitted=try await context.service.requestPermission()
                guard retryOwner==owner,!Task.isCancelled else{return}
                guard permitted else{error="Notifications are not allowed. Enable them in Settings and try again.";return}
                let result=try await context.service.retry(id:reminder.id,expectedGeneration:reminder.generation)
                guard retryOwner==owner,!Task.isCancelled else{return}
                await refresh()
                guard retryOwner==owner,!Task.isCancelled else{return}
                if result.status != .scheduled{error=result.failure ?? result.status.displayLabel}
            }catch{
                guard retryOwner==owner,!Task.isCancelled else{return}
                self.error=(error as? LocalizedError)?.errorDescription ?? "The reminder could not be scheduled."
            }
        }
    }
    private func snooze(_ reminder:PaperReminder,minutes:Int){
        guard workingID==nil,[5,15,60].contains(minutes)else{return}
        let until=Date().addingTimeInterval(Double(minutes)*60)
        workingID=reminder.id;error=nil
        Task{@MainActor in
            defer{workingID=nil}
            do{
                // This is an explicit follow-up alert, not a replacement or
                // automatic permission request. Service verifies the exact row.
                _ = try? await context.service.requestPermission()
                let outcome=try await context.service.snooze(id:reminder.id,expectedGeneration:reminder.receiptGeneration,until:until,expected:reminder,checkExpected:true)
                await refresh()
                if outcome.snoozeStatus != .scheduled{
                    error="The snooze alert was retained but scheduling could not be confirmed. Your regular reminder is unchanged."
                }
            }catch{self.error=(error as? LocalizedError)?.errorDescription ?? "Snooze could not be verified.";await refresh()}
        }
    }
    private func cancel(_ reminder:PaperReminder){
        guard workingID==nil else{return}
        workingID=reminder.id;error=nil
        Task{@MainActor in
            defer{workingID=nil}
            do{try await context.service.cancel(id:reminder.id,expected:reminder,checkExpected:true);await refresh()}
            catch{self.error="Cancellation could not be verified. Refresh to check the current status."}
        }
    }
    private func acknowledgeAll(){
        let unread=rows.filter(\.hasUnread)
        guard workingID==nil,let first=unread.first else{return}
        workingID=first.id;error=nil
        Task{@MainActor in
            defer{workingID=nil}
            do{
                for row in unread{try context.service.acknowledge(id:row.id,expectedGeneration:row.receiptGeneration,expectedDeliveredAt:row.lastDeliveredAt)}
                await refresh()
            }catch{self.error="Some reminders could not be marked read. Refresh to review current status.";await refresh()}
        }
    }
    private func acknowledge(_ reminder:PaperReminder){
        guard workingID==nil else{return}
        workingID=reminder.id;error=nil
        Task{@MainActor in
            defer{workingID=nil}
            do{try context.service.acknowledge(id:reminder.id,expectedGeneration:reminder.receiptGeneration,expectedDeliveredAt:reminder.lastDeliveredAt);await refresh()}
            catch{self.error="The reminder could not be marked read."}
        }
    }
}

struct PaperBrand:View {
    let title:String
    let p:GrapseePaperPalette
    let dark:Bool
    let search:()->Void
    var notifications:(()->Void)?=nil
    var searchID="search-notes"
    @Environment(\.paperReminderUI) private var reminderUI
    @Environment(\.scenePhase) private var scenePhase
    @State private var notificationInfo=false
    @State private var unread=false
    @State private var selectedNote:UUID?
    var body:some View {
        HStack(spacing:4){
            PaperHomeArt(name:"feather",dark:dark).frame(width:36.89,height:35.11)
            PaperCopy(value:title,size:16.7,bold:true,color:p.text).lineLimit(2).layoutPriority(1)
            Spacer(minLength:0)
            HStack(spacing:0){
            Button(action:search){PaperHomeArt(name:"search",dark:dark).frame(width:28.44,height:27.56).frame(width:44,height:44).contentShape(Rectangle())}
                .accessibilityLabel("Search notes").accessibilityIdentifier(searchID)
            Button{if let notifications{notifications()}else{reminderUI?.panelVisibility(true);notificationInfo=true}}label:{
                Group{
                    if unread{PaperHomeArt(name:"bell_with_unread",dark:dark).frame(width:24,height:24)}
                    else{GrapseePaperIcon(name:"Bell",size:22,color:p.text)}
                }.frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Notifications").accessibilityValue(unread ? "Unread reminders":"")
                .accessibilityHint("Opens private local reminder status").accessibilityIdentifier("paper-notifications")
            }
        }.buttonStyle(.plain).padding(.leading,15).padding(.trailing,6)
            .task{await refreshUnread()}
            .onChange(of:scenePhase){phase in if phase == .active{Task{@MainActor in await refreshUnread()}}}
            .onReceive(NotificationCenter.default.publisher(for:PaperReminderService.remindersChanged)){_ in
                Task{@MainActor in await refreshUnread()}
            }
            .sheet(isPresented:$notificationInfo,onDismiss:{
                reminderUI?.panelVisibility(false)
                if let id=selectedNote{selectedNote=nil;reminderUI?.openNote(id)}
                Task{@MainActor in await refreshUnread()}
            }){
                if let reminderUI{
                    PaperReminderCenter(context:reminderUI,close:{notificationInfo=false},open:{id in
                        selectedNote=id;notificationInfo=false
                    })
                }else{
                    VStack(spacing:16){
                        Text("Local reminders unavailable").font(.headline)
                        Text("The notebook could not provide the reminder store. No requests were changed.")
                        Button("Close"){notificationInfo=false}.frame(minHeight:44)
                    }.padding(22)
                }
            }
    }
    private func refreshUnread()async{
        guard let reminderUI else{unread=false;return}
        do{
            let current=try await reminderUI.service.list()
            unread=current.contains{row in
                row.hasUnread && row.noteID.flatMap(reminderUI.noteTitle) != nil
            }
        }catch{unread=false}
    }
}

// These pure presentation helpers keep the actual Home and the Appearance
// miniature on exactly the same real notebook data, date and profile semantics.
// Bounded, deterministic ranking mirrors the legacy recent-home query
// while keeping Pinned separate from the eight scrollable recent notes.
func paperRankedNotes(_ notes:[Note],pinned:Bool,limit:Int)->[Note]{
    guard limit>0 else{return []}
    var best:[Note]=[];best.reserveCapacity(limit)
    func before(_ a:Note,_ b:Note)->Bool{
        a.updatedAt==b.updatedAt ? a.id.uuidString<b.id.uuidString:a.updatedAt>b.updatedAt
    }
    for note in notes where note.pinned==pinned && !note.archived{
        let index=best.firstIndex{before(note,$0)} ?? best.count
        if index<limit{
            best.insert(note,at:index)
            if best.count>limit{best.removeLast()}
        }
    }
    return best
}

private func paperHomeClock()->(date:Date,fixture:Bool){
    #if DEBUG
    if PaperBatchDFixture.requested{return (PaperBatchDFixture.now,true)}
    if PaperBatchCFixture.requested{return (PaperBatchCFixture.now,true)}
    if PaperBatchBFixture.requested{return (PaperBatchBFixture.now,true)}
    if PaperBatchAFixture.requested{return (PaperBatchAFixture.now,true)}
    if PaperPhase1Fixture.requested{return (PaperPhase1Fixture.now,true)}
    #endif
    return (Date(),false)
}
func paperHomeDisplayDate()->String{
    let clock=paperHomeClock(),formatter=DateFormatter()
    formatter.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
    if clock.fixture{
        formatter.locale=Locale(identifier:"en_GB")
        formatter.timeZone=TimeZone(secondsFromGMT:0)
        formatter.dateFormat="EEEE, d MMMM"
    }
    return formatter.string(from:clock.date)
}
func paperHomeDisplayGreeting(_ storedName:String)->String{
    let name=storedName.trimmingCharacters(in:.whitespacesAndNewlines)
    if !name.isEmpty{return "Hello, "+name}
    #if DEBUG
    if PaperBatchDFixture.requested{return "Hello, "+PaperBatchDFixture.displayName}
    if PaperPhase1Fixture.requested{return "Hello, "+PaperPhase1Fixture.displayName}
    #endif
    return "Hello"
}
func paperHomeTimestamp(_ date:Date)->String{
    let clock=paperHomeClock()
    var calendar=Calendar.current
    let time=DateFormatter()
    if clock.fixture{
        calendar.timeZone=TimeZone(secondsFromGMT:0)!
        time.locale=Locale(identifier:"en_US")
        time.timeZone=calendar.timeZone
    }
    time.timeStyle = .short
    if calendar.isDate(date,inSameDayAs:clock.date){return "Today, "+time.string(from:date)}
    if let yesterday=calendar.date(byAdding:.day,value:-1,to:clock.date),calendar.isDate(date,inSameDayAs:yesterday){return "Yesterday, "+time.string(from:date)}
    if clock.fixture{
        // The actual timestamp, in the fixed fixture's calendar, not the host timezone.
        time.dateStyle = .medium;return time.string(from:date)
    }
    return date.formatted(date:.abbreviated,time:.shortened)
}

extension NotesHome {
    private var paperPalette:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var paperDark:Bool{scheme == .dark}
    private var paperDate:String{paperHomeDisplayDate()}
    private var paperGreetingText:String{paperHomeDisplayGreeting(paperProfileName)}
    private func paperTimestamp(_ date:Date)->String{paperHomeTimestamp(date)}
    private var paperRecents:[Note]{
        let filtered=paperRecentNotes.filter{!$0.pinned && !$0.archived}
        return recentCompact ? Array(filtered.prefix(2)):filtered
    }
    private var paperHome:some View {
        let p=paperPalette
        return GeometryReader{viewport in
            let fixedShortcuts = !dynamicType.isAccessibilitySize && viewport.size.width>=350 && viewport.size.height>=690
            VStack(spacing:0){
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        PaperBrand(title:"Grapsee Notes",p:p,dark:paperDark,search:search,notifications:notifications)
                        paperGreeting(p).padding(.top,2).padding(.horizontal,22)
                        paperQuickActions(p).padding(.top,3).padding(.horizontal,20)
                        Rectangle().fill(p.divider).frame(height:0.7).padding(.horizontal,21).padding(.top,7)
                        paperPinned(p).padding(.horizontal,27).padding(.top,4)
                        paperRecent(p).padding(.horizontal,23).padding(.top,4)
                        if !fixedShortcuts{
                            paperShortcuts(p).padding(.horizontal,23).padding(.top,4).padding(.bottom,2)
                        }
                    }.frame(maxWidth:560)
                    .frame(maxWidth:.infinity)
                }.scrollIndicators(.hidden)
                // Keep the four live shortcuts above the navigation rail on
                // ordinary portrait iPhones. At compact/accessibility sizes
                // they remain in the same genuine scrolling content instead.
                if fixedShortcuts{
                    paperShortcuts(p).padding(.horizontal,23).padding(.bottom,2)
                        .frame(maxWidth:560).frame(maxWidth:.infinity)
                        .background(p.background)
                }
                PaperNavigationRail(p:p,selected:"Notes",useHomeMarks:true,createPage:createPage,notes:{},folders:folders,tags:tags,more:more,
                                    newNote:newNote,checklist:checklist,scan:scan,draw:draw)
            }
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
    }
    private func paperGreeting(_ p:GrapseePaperPalette)->some View {
        HStack(alignment:.center,spacing:8){
            VStack(alignment:.leading,spacing:4){
                PaperCopy(value:paperDate,size:12.5,color:p.secondary)
                PaperCopy(value:paperGreetingText,size:29,bold:true,color:p.text)
                    .accessibilityAddTraits(.isHeader)
                    .overlay(alignment:.bottomTrailing){
                        PaperHomeArt(name:"greeting_stroke",dark:paperDark)
                            .frame(maxWidth:92.89).frame(height:9.33).offset(y:8)
                    }.padding(.bottom,9.33)
            }.frame(maxWidth:.infinity,alignment:.leading)
            PaperHomeArt(name:"sleeping_kitten",dark:paperDark).frame(width:133.33,height:86.67)
        }.frame(minHeight:87)
    }
    private func paperQuickActions(_ p:GrapseePaperPalette)->some View{
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:dynamicType.isAccessibilitySize ? 2:4),spacing:7){
            paperQuick("New Note","new_note","new-note",p,artWidth:67.56,artHeight:49.78,newNote)
            paperQuick("Checklist","checklist","home-checklist",p,artWidth:56.89,artHeight:49.78,checklist)
            paperQuick("Scan","scan","home-scan",p,artWidth:49.33,artHeight:49.78,scan)
            paperQuick("Draw","draw","home-draw",p,artWidth:73.33,artHeight:50.22,draw)
        }
    }
    private func paperQuick(_ label:String,_ image:String,_ identifier:String,_ p:GrapseePaperPalette,artWidth:CGFloat,artHeight:CGFloat,_ action:@escaping()->Void)->some View{
        Button(action:action){
            VStack(spacing:1){
                // Width is bounded by the real grid cell on compact phones.
                PaperHomeArt(name:image,dark:paperDark).frame(maxWidth:artWidth).frame(height:artHeight)
                    .frame(height:50.22)
                PaperCopy(value:label,size:11.8,bold:true,color:p.text).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity,minHeight:58).contentShape(Rectangle())
        }.accessibilityLabel(label).accessibilityIdentifier(identifier)
    }
    private func paperNoteCover(_ note:Note)->some View{
        PaperNoteArtwork(note:note,dark:paperDark)
    }
    private func paperNoteMenu(_ note:Note,_ p:GrapseePaperPalette)->some View {
        Menu {
            Button("Open"){open(note)}
            Button(note.pinned ? "Unpin":"Pin"){onPin(note)}
            Button(note.favorite ? "Remove favorite":"Favorite"){onFavorite(note)}
            Button("Archive"){onArchive(note)}
            Button("Delete",role:.destructive){delete(note)}
        }label:{
            paperDots(p.text).frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel("Options for "+note.displayTitle)
    }
    private func paperPinned(_ p:GrapseePaperPalette)->some View{
        VStack(alignment:.leading,spacing:1){
            HStack {
                PaperHomeArt(name:"pin",dark:paperDark).frame(width:25.78,height:28.89)
                PaperCopy(value:"Pinned",size:18,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                Spacer(minLength:0)
                Button(action:openPinned){
                    HStack(spacing:4){PaperCopy(value:"View all",size:12.5,bold:true,color:p.action);GrapseePaperIcon(name:"ChevronRight",size:16,color:p.action)}
                        .frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-pinned-view-all")
            }
            if pinnedNotes.isEmpty {
                PaperCopy(value:"Pin a note to keep it here.",size:13,color:p.secondary).padding(.vertical,12)
            }else{
                let count=dynamicType.isAccessibilitySize ? 1:2
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:20,alignment:.topLeading),count:count),alignment:.leading,spacing:8){
                    ForEach(Array(pinnedNotes.prefix(2))){note in
                        VStack(alignment:.leading,spacing:2){
                            Button{open(note)}label:{
                                ZStack(alignment:.bottomLeading){
                                    PaperRibbon().fill(note.resolvedArtworkIndex%2==0 ? Color(red:0.67,green:0.42,blue:0.80):Color(red:0.99,green:0.72,blue:0.16))
                                        .frame(width:9,height:13).offset(x:12,y:11)
                                    paperNoteCover(note)
                                        .aspectRatio(160.0/177.0,contentMode:.fit).clipped()
                                }.padding(.bottom,12)
                            }.accessibilityLabel(note.displayTitle).accessibilityIdentifier("note-"+note.id.uuidString)
                            HStack(spacing:1){
                                Button{open(note)}label:{
                                    VStack(alignment:.leading,spacing:1){
                                        PaperCopy(value:note.displayTitle,size:dynamicType.isAccessibilitySize ? 14.4:13.2,bold:true,color:p.text)
                                            .lineLimit(dynamicType.isAccessibilitySize ? nil:2).fixedSize(horizontal:false,vertical:true)
                                        PaperCopy(value:paperTimestamp(note.updatedAt),size:11.7,color:p.secondary)
                                    }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                                        .contentShape(Rectangle())
                                }
                                paperNoteMenu(note,p)
                            }.padding(.top,-3)
                        }
                    }
                }
            }
        }
    }
    private func paperRecent(_ p:GrapseePaperPalette)->some View{
        VStack(alignment:.leading,spacing:2){
            HStack{
                PaperCopy(value:"Recent Notes",size:18,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    Button("Show all recent notes"){recentCompact=false}
                    Button("Show compact list"){recentCompact=true}
                    Button("View all notes",action:viewAll)
                }label:{PaperHomeArt(name:"view_filter",dark:paperDark).frame(width:24,height:20.44).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityLabel("Recent notes view").accessibilityIdentifier("view-all-notes")
            }
            if paperRecents.isEmpty{
                PaperCopy(value:"Your recent notes will appear here.",size:13,color:p.secondary).padding(.vertical,12)
                Button("Write a note",action:newNote).foregroundStyle(p.action).frame(minHeight:44).accessibilityIdentifier("empty-notes-create")
            }else{
                if dynamicType.isAccessibilitySize{paperRecentRows(p)}
                else{
                    ScrollView(.vertical,showsIndicators:paperRecents.count>2){
                        VStack(spacing:1){paperRecentRows(p)}
                    }.frame(height:CGFloat(min(paperRecents.count,2))*52)
                        .accessibilityIdentifier("home-recent-strip")
                }
            }
        }.accessibilityElement(children:.contain).accessibilityIdentifier("home-recent-anchor")
    }
    private func paperRecentRows(_ p:GrapseePaperPalette)->some View{
                ForEach(Array(paperRecents.enumerated()),id:\.element.id){index,note in
                    HStack(spacing:12){
                        Button{open(note)}label:{
                            HStack(spacing:13){
                                paperNoteCover(note).frame(width:55,height:44).clipShape(RoundedRectangle(cornerRadius:10))
                                VStack(alignment:.leading,spacing:3){
                                    PaperCopy(value:note.displayTitle,size:14.8,bold:true,color:p.text)
                                    PaperCopy(value:paperTimestamp(note.updatedAt),size:12.3,color:p.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.frame(minHeight:dynamicType.isAccessibilitySize ? 50:48).contentShape(Rectangle())
                        }.accessibilityIdentifier("note-"+note.id.uuidString)
                        paperNoteMenu(note,p)
                    }
                    if index+1<paperRecents.count{Rectangle().fill(p.divider).frame(height:0.7).padding(.leading,68)}
                }
    }
    private func paperShortcuts(_ p:GrapseePaperPalette)->some View{
        VStack(spacing:5){
            Rectangle().fill(p.divider).frame(height:0.7)
            HStack(spacing:0){
                paperShortcut("Folders","folders",p,folders)
                paperShortcut("Tags","tags",p,tags)
                paperShortcut("Collections","collections",p,collections)
                paperShortcut("Archive","archive",p,archive)
            }
        }
    }
    private func paperShortcut(_ label:String,_ image:String,_ p:GrapseePaperPalette,_ action:@escaping()->Void)->some View {
        Button(action:action){
            VStack(spacing:4){
                PaperHomeArt(name:image,dark:paperDark)
                    .frame(maxWidth:image=="folders" ? 32:image=="tags" ? 34.22:image=="collections" ? 36:35.56)
                    .frame(height:27.56)
                PaperCopy(value:label,size:11.4,color:p.text).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
        }.accessibilityLabel(label).accessibilityIdentifier("quick-"+label.lowercased())
    }
}
extension NotesFoldersView {
    private var paperDark:Bool{scheme == .dark}
    private var paperPalette:GrapseePaperPalette{.init(dark:paperDark)}
    private var paperLibrary:some View{
        let palette=paperPalette
        let folderIDs=Set(folders.map(\.id))
        let activeNoteCount=notes.filter{note in
            !note.archived && (note.folderId.map{folderIDs.contains($0)} ?? false)
        }.count
        return GeometryReader{viewport in
            let artHeight:CGFloat=viewport.size.height<790 && !ampleText ? 122:125
            let rowGap:CGFloat=viewport.size.height<790 && !ampleText ? 6:8
            VStack(spacing:0){
            ScrollView{
                VStack(alignment:.leading,spacing:0){
                    PaperBrand(title:"Grapsee Folders",p:palette,dark:paperDark,search:{folderSearchFocused=false;globalSearch()},notifications:notifications)
                    HStack(spacing:8){
                        VStack(alignment:.leading,spacing:6){
                            PaperCopy(value:"\(folders.count) folders · \(activeNoteCount) notes",size:12.5,color:palette.secondary)
                            PaperCopy(value:"My folders",size:29,bold:true,color:palette.text)
                                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("folder-page-title")
                                .overlay(alignment:.bottomTrailing){
                                    PaperHomeArt(name:"greeting_stroke",dark:paperDark)
                                        .frame(maxWidth:79).frame(height:8).offset(y:7)
                                }.padding(.bottom,8)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        PaperIllustration(name:"paper_k0").frame(width:107,height:88).accessibilityHidden(true)
                    }.padding(.top,0).padding(.horizontal,22)
                    Rectangle().fill(palette.divider).frame(height:0.7).padding(.horizontal,22).padding(.top,4)
                    HStack{
                        PaperCopy(value:"All folders",size:18,bold:true,color:palette.text)
                        Spacer()
                        paperFolderLibraryOptions(palette)
                        Button(action:createFolder){
                            GrapseePaperIcon(name:"FolderPlus",size:23,color:palette.action).frame(width:44,height:44).contentShape(Rectangle())
                        }.accessibilityLabel("Create folder").accessibilityIdentifier("paper-folder-create")
                    }.padding(.leading,22).padding(.trailing,13).padding(.top,4)
                    if search{paperFolderLibrarySearch(palette).padding(.horizontal,22).padding(.top,4).padding(.bottom,3)}
                    if visible.isEmpty {
                        PaperCopy(value:query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "No folders yet.":"No matching folders",size:13,color:palette.secondary).padding(22)
                    }
                    else{
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:21),count:ampleText ? 1:2),alignment:.leading,spacing:rowGap){
                            ForEach(visible){folder in paperFolderCell(folder,palette,artHeight:artHeight)}
                        }.padding(.horizontal,24).padding(.top,4).padding(.bottom,4)
                    }
                }.frame(maxWidth:560).frame(maxWidth:.infinity)
            }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            PaperNavigationRail(p:palette,selected:"Folders",createPage:createPage,notes:goNotesRoot,folders:goFoldersRoot,tags:tags,more:more,
                                newNote:createMenu,checklist:checklist,scan:scan,draw:draw)
            }
        }.background(palette.background.ignoresSafeArea()).buttonStyle(.plain)
            .onDisappear{paperFolderOptionsPresented=false;paperFolderOptionsOwner=nil}
    }
    private func paperFolderLibraryOptions(_ palette:GrapseePaperPalette)->some View{
        let renderedOwner=paperFolderOptionsOwner
        return Button{
            guard paper,current==nil,paperFolderOptionsOwner==nil else{return}
            paperFolderOptionsOwner=UUID();paperFolderOptionsPresented=true
        }label:{
            GrapseePaperIcon(name:"ArrowDownWideNarrow",size:22,color:sorted || search ? palette.action:palette.secondary)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel("Folder sort and search").accessibilityValue(sorted ? "Name A–Z":"Original order")
            .accessibilityIdentifier("paper-folder-library-options")
            .popover(isPresented:Binding(
                get:{paperFolderOptionsPresented && renderedOwner != nil && paperFolderOptionsOwner==renderedOwner},
                set:{shown in
                    if !shown,let renderedOwner,paperFolderOptionsOwner==renderedOwner{
                        paperFolderOptionsPresented=false;paperFolderOptionsOwner=nil
                    }
                }),attachmentAnchor:.rect(.bounds),arrowEdge:.top){
                if let owner=renderedOwner,paperFolderOptionsOwner==owner{
                    if #available(iOS 16.4,*){paperFolderLibraryChoices(palette,owner:owner).presentationCompactAdaptation(.popover)}
                    else{paperFolderLibraryChoices(palette,owner:owner).presentationDetents([.medium])}
                }
            }
    }
    private func paperFolderLibraryChoices(_ palette:GrapseePaperPalette,owner:UUID)->some View{
        VStack(spacing:0){
            paperFolderLibraryChoice("Original order",id:"paper-folder-sort-original",selected: !sorted,palette:palette,owner:owner){sorted=false}
            Rectangle().fill(palette.divider).frame(height:0.7)
            paperFolderLibraryChoice("Name A–Z",id:"paper-folder-sort-name",selected:sorted,palette:palette,owner:owner){sorted=true}
            Rectangle().fill(palette.divider).frame(height:0.7)
            paperFolderLibraryChoice(search ? "Hide folder search":"Find folders",id:"paper-folder-find-folders",glyph:"Search",palette:palette,owner:owner){
                if search{paperCloseFolderLibrarySearch()}
                else{search=true;folderSearchFocused=true}
            }
        }.padding(.horizontal,14).padding(.vertical,5).frame(minWidth:220)
            .foregroundStyle(palette.text).background(palette.surface).buttonStyle(.plain)
    }
    private func paperFolderLibraryChoice(_ title:String,id:String,selected:Bool=false,glyph:String?=nil,
                                         palette:GrapseePaperPalette,owner:UUID,action:@escaping()->Void)->some View{
        Button{
            guard paper,current==nil,paperFolderOptionsPresented,paperFolderOptionsOwner==owner else{return}
            paperFolderOptionsPresented=false;paperFolderOptionsOwner=nil
            action()
        }label:{
            HStack{
                PaperCopy(value:title,size:15,color:palette.text)
                Spacer()
                if selected{GrapseePaperIcon(name:"Check",size:17,color:palette.action).accessibilityHidden(true)}
                else if let glyph{GrapseePaperIcon(name:glyph,size:17,color:palette.secondary).accessibilityHidden(true)}
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func paperCloseFolderLibrarySearch(){
        folderSearchFocused=false;query="";search=false
    }
    private func paperFolderLibrarySearch(_ palette:GrapseePaperPalette)->some View{
        HStack(spacing:8){
            GrapseePaperIcon(name:"Search",size:18,color:palette.secondary)
            TextField("Find folders",text:$query).font(GrapseePaperTypography.font(14))
                .focused($folderSearchFocused).submitLabel(.search).onSubmit{folderSearchFocused=false}
                .frame(minHeight:44).accessibilityIdentifier("paper-folder-library-search-input")
            if !query.isEmpty{
                Button{query=""}label:{
                    GrapseePaperIcon(name:"CircleX",size:18,color:palette.secondary).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Clear folder search").accessibilityIdentifier("paper-folder-library-search-clear")
            }
            Button(action:paperCloseFolderLibrarySearch){
                GrapseePaperIcon(name:"X",size:18,color:palette.secondary).frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Close folder search").accessibilityIdentifier("paper-folder-library-search-close")
        }.padding(.leading,12).background(palette.fill,in:RoundedRectangle(cornerRadius:14))
    }
    private func paperOpenFolder(_ folder:NoteFolder){
        if let active,active != folder.id{paperFolderTrail.append(active)}
        else if active==nil{paperFolderTrail=[]}
        folderSearchFocused=false;active=folder.id;query="";search=false;options=false;detailSorted=false;paperFolderGrid=paperDefaultGrid;paperVisibleNote=nil;paperFolderHeadingVisible=true
    }
    private func paperFolderNotes(_ folder:NoteFolder)->[Note]{
        let term=Data(query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping.utf8)
        func matches(_ text:String)->Bool{term.isEmpty || Data(text.lowercased().precomposedStringWithCanonicalMapping.utf8).range(of:term) != nil}
        let actual=notes.filter{$0.folderId==folder.id && !$0.archived && (matches($0.title) || matches(searchableNoteText($0)))}
        return actual.sorted{a,b in
            if detailSorted{
                let order=a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle)
                return order == .orderedSame ? a.id.uuidString<b.id.uuidString:order == .orderedAscending
            }
            return a.updatedAt==b.updatedAt ? a.id.uuidString<b.id.uuidString:a.updatedAt>b.updatedAt
        }
    }
    private func paperFolderDetail(_ folder:NoteFolder)->some View{
        let p=paperPalette,rows=paperFolderNotes(folder)
        let count=notes.filter{$0.folderId==folder.id && !$0.archived}.count
        let children=orderedChildFolders(folders,parentId:folder.id)
        return GeometryReader{viewport in
            let compact=viewport.size.height<780 && !ampleText
            VStack(spacing:0){
                ZStack{
                    PaperCopy(value:"Folder",size:17.2,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                    HStack(spacing:0){
                        Button(action:back){GrapseePaperIcon(name:"ChevronLeft",size:22,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
                            .accessibilityLabel("Back").accessibilityIdentifier("paper-folder-back")
                        Spacer()
                        Button{search.toggle();folderSearchFocused=search;if !search{query=""}}label:{
                            GrapseePaperIcon(name:search ? "X":"Search",size:22,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                        }.accessibilityLabel(search ? "Close folder search":"Search this folder").accessibilityIdentifier("paper-folder-search")
                        Menu{
                            Button("New note here"){newNote(folder.id)}
                            Button("Create subfolder"){createChildFolder(folder.id)}
                            Button(folder.pinned ? "Unpin folder":"Pin to top"){paperUpdateFolder(folder,name:folder.name,pinned:!folder.pinned)}
                            Button("Rename folder"){paperRenameName=folder.name;paperRenameFolder=folder}
                            if onUpdateFolderAppearance != nil{
                                Button("Appearance"){openFolderAppearance(folder,snapshot:appearanceSnapshot)}
                                    .accessibilityIdentifier("paper-folder-appearance")
                            }
                        }label:{paperDots(p.text).frame(width:44,height:44).contentShape(Rectangle())}
                            .accessibilityLabel("Folder options").accessibilityIdentifier("paper-folder-detail-options")
                    }
                }.padding(.horizontal,8).frame(minHeight:44)
                ScrollViewReader{proxy in
                    ScrollView{
                        VStack(alignment:.leading,spacing:0){
                            HStack(spacing:18){
                                PaperFolderArtwork(folder:folder,dark:paperDark).frame(width:91,height:79)
                                VStack(alignment:.leading,spacing:8){
                                    PaperCopy(value:folder.name,size:28,bold:true,color:p.text).accessibilityIdentifier("folder-page-title")
                                        .background(GeometryReader{g in
                                            Color.clear.preference(key:PaperFolderHeadingFrame.self,value:g.frame(in:.named("paper-folder-scroll")))
                                        })
                                    PaperCopy(value:"\(count) "+(count==1 ? "note":"notes"),size:13,color:p.secondary)
                                };Spacer(minLength:0)
                            }.padding(.top,compact ? 8:16).padding(.bottom,compact ? 14:24)
                                .id("paper-folder-heading")
                            if search{
                                HStack(spacing:8){
                                    GrapseePaperIcon(name:"Search",size:18,color:p.secondary)
                                    TextField("Search this folder",text:$query).focused($folderSearchFocused).submitLabel(.search)
                                        .onSubmit{folderSearchFocused=false}.accessibilityIdentifier("paper-folder-search-input")
                                    if !query.isEmpty{Button{query=""}label:{GrapseePaperIcon(name:"X",size:18,color:p.secondary).frame(width:44,height:44).contentShape(Rectangle())}.accessibilityLabel("Clear search")}
                                }.padding(.leading,14).padding(.trailing,2).frame(minHeight:44).background(p.fill,in:RoundedRectangle(cornerRadius:14)).padding(.bottom,8)
                            }
                            Rectangle().fill(p.divider).frame(height:0.7)
                            HStack(spacing:0){
                                Menu{
                                    Button("Last edited"){detailSorted=false}
                                    Button("Title A–Z"){detailSorted=true}
                                }label:{
                                    HStack(spacing:8){
                                        GrapseePaperIcon(name:"ArrowDownWideNarrow",size:20,color:p.secondary)
                                        PaperCopy(value:detailSorted ? "Title A–Z":"Last edited",size:13,bold:true,color:p.secondary)
                                        GrapseePaperIcon(name:"ChevronDown",size:13,color:p.secondary)
                                    }.frame(minHeight:44).contentShape(Rectangle())
                                }.accessibilityLabel("Sort notes").accessibilityValue(detailSorted ? "Title A to Z":"Last edited")
                                    .accessibilityIdentifier("paper-folder-note-sort")
                                Spacer()
                                paperFolderViewButton("LayoutGrid","Grid view",selected:paperFolderGrid){
                                    guard !paperFolderGrid else{return}
                                    let heading=paperFolderHeadingVisible,anchor=paperVisibleNote
                                    paperFolderGrid=true
                                    DispatchQueue.main.async{
                                        guard active==folder.id,paperFolderGrid else{return}
                                        if heading{proxy.scrollTo("paper-folder-heading",anchor:.top)}
                                        else if let anchor{proxy.scrollTo(anchor,anchor:.top)}
                                    }
                                }
                                paperFolderViewButton("List","List view",selected:!paperFolderGrid){
                                    guard paperFolderGrid else{return}
                                    let heading=paperFolderHeadingVisible,anchor=paperVisibleNote
                                    paperFolderGrid=false
                                    DispatchQueue.main.async{
                                        guard active==folder.id,!paperFolderGrid else{return}
                                        if heading{proxy.scrollTo("paper-folder-heading",anchor:.top)}
                                        else if let anchor{proxy.scrollTo(anchor,anchor:.top)}
                                    }
                                }
                            }.padding(.top,compact ? 3:6)
                            if !children.isEmpty{
                                PaperCopy(value:"Subfolders",size:16,bold:true,color:p.text).padding(.vertical,8)
                                ForEach(children){child in
                                    Button{paperOpenFolder(child)}label:{
                                        HStack(spacing:12){
                                            PaperFolderArtwork(folder:child,dark:paperDark).frame(width:53,height:46)
                                            PaperCopy(value:child.name,size:14,bold:true,color:p.text)
                                            Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                                        }.frame(minHeight:52).contentShape(Rectangle())
                                    }.accessibilityIdentifier("paper-subfolder-"+child.id)
                                }
                            }
                            if rows.isEmpty{
                                PaperCopy(value:query.isEmpty ? "No notes in this folder yet.":"No matching notes.",size:14,color:p.secondary)
                                    .padding(.vertical,32)
                            }else if paperFolderGrid{
                                let columnCount=ampleText ? 1:2
                                // Match the actual grid proposal, including both real insets.
                                // A wide source image must never dictate the card hit width.
                                let columnWidth=max(44,(min(viewport.size.width,560)-52-CGFloat(columnCount-1)*20)/CGFloat(columnCount))
                                LazyVGrid(columns:Array(repeating:GridItem(.fixed(columnWidth),spacing:20),count:columnCount),alignment:.leading,spacing:compact ? 14:22){
                                    ForEach(rows){note in
                                        paperFolderGridCell(note,p,width:columnWidth).id(note.id)
                                            .background(GeometryReader{g in Color.clear.preference(key:PaperFolderScrollFrames.self,value:[note.id:g.frame(in:.named("paper-folder-scroll"))])})
                                    }
                                }.padding(.top,7).padding(.horizontal,4)
                            }else{
                                LazyVStack(spacing:0){
                                    ForEach(rows){note in
                                        paperFolderNoteRow(note,p,compact:compact).id(note.id)
                                            .background(GeometryReader{g in Color.clear.preference(key:PaperFolderScrollFrames.self,value:[note.id:g.frame(in:.named("paper-folder-scroll"))])})
                                    }
                                }.padding(.top,4)
                            }
                        }.padding(.horizontal,22).padding(.bottom,12).frame(maxWidth:560).frame(maxWidth:.infinity)
                    }.coordinateSpace(name:"paper-folder-scroll").scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
                        .accessibilityIdentifier(paperFolderGrid ? "paper-folder-grid":"paper-folder-list")
                        .onPreferenceChange(PaperFolderHeadingFrame.self){frame in
                            paperFolderHeadingVisible=frame.map{$0.minY >= -0.5 && $0.maxY <= viewport.size.height-90} ?? false
                        }
                        .onPreferenceChange(PaperFolderScrollFrames.self){frames in
                            if let first=frames.filter({$0.value.maxY>0 && $0.value.minY<viewport.size.height-90}).min(by:{$0.value.minY<$1.value.minY})?.key{
                                if paperVisibleNote != first{paperVisibleNote=first}
                            }
                        }
                }
                PaperNavigationRail(p:p,selected:"Folders",createPage:createPage,notes:goNotesRoot,folders:goFoldersRoot,tags:tags,more:more,
                    newNote:{newNote(folder.id)},checklist:{checklistHere(folder.id)},scan:{scanHere(folder.id)},draw:draw)
            }.disabled(paperFolderBusy).overlay{
                if paperFolderBusy{ProgressView("Updating folder…").padding(12).background(p.surface,in:Capsule())}
                else if let feedback=paperFolderFeedback{
                    NotesDecisionCard(title:"Folder update unavailable",message:feedback,confirm:"OK",action:{paperFolderFeedback=nil},dismiss:{paperFolderFeedback=nil})
                }
            }
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .sheet(item:$paperRenameFolder){item in
                VStack(alignment:.leading,spacing:16){
                    PaperCopy(value:"Rename folder",size:20,bold:true,color:p.text)
                    TextField("Folder name",text:$paperRenameName).textFieldStyle(.roundedBorder).accessibilityIdentifier("paper-folder-rename-input")
                    HStack{
                        Button("Cancel"){paperRenameFolder=nil}.frame(minHeight:44).disabled(paperFolderBusy)
                        Spacer()
                        Button("Save"){paperUpdateFolder(item,name:paperRenameName,pinned:item.pinned)}.frame(minHeight:44).disabled(paperFolderBusy)
                    }
                    if let feedback=paperFolderFeedback{Text(feedback).foregroundStyle(p.destructive)}
                }.padding(24).foregroundStyle(p.text).background(p.background.ignoresSafeArea()).presentationDetents([.medium])
                    .interactiveDismissDisabled(paperFolderBusy)
            }
    }
    private func paperUpdateFolder(_ folder:NoteFolder,name:String,pinned:Bool){
        guard !paperFolderBusy else{return}
        paperFolderBusy=true;paperFolderFeedback=nil
        Task{@MainActor in
            defer{paperFolderBusy=false}
            do{try await onUpdateFolder(folder,name,pinned);paperRenameFolder=nil}
            catch{paperFolderFeedback="The folder could not be updated. Your saved folder remains unchanged."}
        }
    }
    private func paperFolderViewButton(_ icon:String,_ label:String,selected:Bool,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:icon,size:20,color:selected ? paperPalette.action:paperPalette.muted)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityIdentifier(label=="Grid view" ? "paper-folder-view-grid":"paper-folder-view-list")
    }
    private func paperFolderNoteMenu(_ note:Note,_ p:GrapseePaperPalette)->some View{
        Menu{
            Button("Open note"){open(note)}
            Button(note.pinned ? "Unpin":"Pin"){onPinNote(note)}
            Button(note.favorite ? "Remove favorite":"Favorite"){onFavoriteNote(note)}
            Button("Archive"){onArchiveNote(note)}
            Button("Delete",role:.destructive){onDeleteNote(note)}
        }label:{paperDots(p.text).frame(width:44,height:44).contentShape(Rectangle())}
            .accessibilityLabel("Options for "+note.displayTitle)
    }
    private func paperFolderNoteRow(_ note:Note,_ p:GrapseePaperPalette,compact:Bool)->some View{
        VStack(spacing:0){
            HStack(spacing:13){
                Button{folderSearchFocused=false;open(note)}label:{
                    HStack(spacing:14){
                        PaperNoteArtwork(note:note,dark:paperDark).frame(width:55,height:44).clipShape(RoundedRectangle(cornerRadius:10))
                        VStack(alignment:.leading,spacing:4){
                            PaperCopy(value:note.displayTitle,size:14.8,bold:true,color:p.text).lineLimit(2)
                            PaperCopy(value:paperNotebookDate(note.updatedAt),size:12.3,color:p.secondary)
                        };Spacer(minLength:0)
                    }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-folder-note-"+note.id.uuidString)
                paperFolderNoteMenu(note,p)
            }.frame(minHeight:compact ? 73:87)
            Rectangle().fill(p.divider).frame(height:0.7).padding(.leading,69)
        }
    }
    private func paperFolderGridCell(_ note:Note,_ p:GrapseePaperPalette,width:CGFloat)->some View{
        VStack(alignment:.leading,spacing:2){
            Button{open(note)}label:{
                PaperNoteArtwork(note:note,dark:paperDark)
                    .frame(width:width,height:width*177.0/160.0).clipped().clipShape(RoundedRectangle(cornerRadius:11))
                    .contentShape(Rectangle())
                    .overlay(alignment:.leading){Rectangle().fill(Color.black.opacity(0.14)).frame(width:2).padding(.leading,11)}
            }.accessibilityLabel(note.displayTitle).accessibilityIdentifier("paper-folder-note-"+note.id.uuidString)
            PaperRibbon().fill(p.action.opacity(0.65)).frame(width:10,height:12).padding(.leading,10)
            HStack(spacing:0){
                Button{open(note)}label:{
                    VStack(alignment:.leading,spacing:3){
                        PaperCopy(value:note.displayTitle,size:14.4,bold:true,color:p.text).lineLimit(2)
                        PaperCopy(value:paperNotebookDate(note.updatedAt),size:11.7,color:p.secondary)
                    }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }
                paperFolderNoteMenu(note,p)
            }
        }.frame(width:width,alignment:.leading)
    }
    private func paperFolderCell(_ folder:NoteFolder,_ p:GrapseePaperPalette,artHeight:CGFloat)->some View{
        let folderCount=notes.filter{$0.folderId==folder.id && !$0.archived}.count
        let illustration=PaperFolderArtwork.illustration(for:folder)
        let appearance=folder.hasCatalogArtwork ? "Catalogue folder artwork":folder.customCover != nil ? "Custom photo":
            (illustration.map{folder.paperIllustration != nil ? "Illustrated cover "+String($0+1):"Illustrated stationery"} ?? folderArtworkAccessibilityValue(folder))
        return VStack(alignment:.leading,spacing:0){
            Button{paperOpenFolder(folder)}label:{
                PaperFolderArtwork(folder:folder,dark:paperDark).frame(maxWidth:163).frame(height:artHeight)
                    .contentShape(Rectangle())
            }.accessibilityLabel("Folder "+folder.name+", "+String(folderCount)+" notes")
                .accessibilityIdentifier("paper-folder-"+folder.id).accessibilityValue(appearance)
            HStack(spacing:0){
                Button{paperOpenFolder(folder)}label:{
                    VStack(alignment:.leading,spacing:1){
                        PaperCopy(value:folder.name,size:15,bold:true,color:p.text).lineLimit(2)
                        PaperCopy(value:"\(folderCount) "+(folderCount==1 ? "note":"notes"),size:12.3,color:p.secondary)
                    }.padding(.leading,8)
                        .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }
                Menu {
                    Button("Open folder"){paperOpenFolder(folder)}
                    Button("New note here"){newNote(folder.id)}
                    if onUpdateFolderAppearance != nil{
                        Button("Appearance"){openFolderAppearance(folder,snapshot:appearanceSnapshot)}
                            .accessibilityIdentifier("paper-folder-appearance-"+folder.id)
                    }
                }label:{paperDots(p.text).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityLabel("Options for "+folder.name)
            }

        }
    }
}
