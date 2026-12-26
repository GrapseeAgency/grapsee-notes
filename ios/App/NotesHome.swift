import SwiftUI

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

struct NotesHome: View {
    let notes: [Note]
    let newNote: () -> Void
    let open: (Note) -> Void
    let search: () -> Void
    let viewAll: () -> Void
    let delete: (Note) -> Void
    let folders: () -> Void
    let folderCount: Int

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1.0

    private var palette: NotesPalette { NotesPalette(dark: scheme == .dark) }

    var body: some View {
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
                        ScrollView {
                            HomeFlowLayout(width: width, targetHeight: target,
                                           minimumLastHeight: minimumLastHeight, dark: palette.dark) {
                                header(scale, topInset)
                                composer(scale)
                                recentHeading(scale)
                                recentRows(scale)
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
        .accessibilityIdentifier("notes-home")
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
                    unavailableComposer("checkmark.square", "Checklist", scale)
                    unavailableComposer("viewfinder", "Scan", scale)
                    unavailableComposer("signature", "Draw", scale)
                }
            } else {
                HStack(alignment: .center, spacing: (palette.dark ? 24 : 19) * scale) {
                    newCard(scale)
                        .frame(width: (palette.dark ? 216 : 226) * scale)
                    unavailableComposer("checkmark.square", "Checklist", scale)
                    unavailableComposer("viewfinder", "Scan", scale)
                    unavailableComposer("signature", "Draw", scale)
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

    private func unavailableComposer(_ icon: String, _ label: String, _ scale: CGFloat) -> some View {
        Button(action: {}) {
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
        .disabled(true)
        .accessibilityLabel(label + ", unavailable")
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

    private func recentRows(_ scale: CGFloat) -> some View {
        VStack(spacing: 10 * scale) {
            if notes.isEmpty {
                HStack(spacing: 24 * scale) {
                    timeline(scale)
                    emptyRow(scale)
                }
            } else {
                ForEach(Array(notes.prefix(3))) { note in
                    HStack(spacing: 24 * scale) {
                        timeline(scale)
                        noteRow(note, (notes.firstIndex(where: { $0.id == note.id }) ?? 0) + 1, scale)
                    }
                }
            }
        }
        .padding(.leading, 12 * scale)
        .padding(.horizontal, 77 * scale)
        .background(alignment: .leading) {
            Rectangle()
                .fill(LinearGradient(colors: [palette.gold.opacity(0.77), palette.gold.opacity(0.48)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 0.7)
                .offset(x: 102.5 * scale)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        // No slots are fabricated or reserved for absent notes. The lower
        // ornament/control deck independently registers with the illustration.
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
                    Image(palette.prefix + "thumb" + String(slot))
                        .resizable().scaledToFill()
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
                        if !note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(note.body)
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
                Button("Open note") { open(note) }
                Button("Delete note", role: .destructive) { delete(note) }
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
        Button(action: { if index == 1 { folders() } }) {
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
                    Text(index == 1 ? String(folderCount) : "—")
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
        .disabled(index != 1)
        .accessibilityLabel(index == 1 ? label : label + ", unavailable")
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
            Button(action: folders) { tabLabel("folder", "Folders", selected: false, scale) }.accessibilityLabel("Folders").accessibilityIdentifier("folders-tab")
            unavailableTab("tag", "Tags", scale)
            unavailableTab("square.grid.2x2", "More", scale)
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

/// Reference Folders artwork is UI-free; all text, controls, filters and rows
/// are native and derived from the local notebook.
struct NotesFoldersView: View {
    let folders: [NoteFolder]
    let notes: [Note]
    let goHome: () -> Void
    let open: (Note) -> Void
    let newNote: (String) -> Void
    let createFolder: (String) throws -> Void
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1
    @State private var filter = "all"
    @State private var active: String?
    @State private var search = false
    @State private var query = ""
    @State private var sorted = false
    @State private var options = false
    @State private var creating = false
    @State private var name = ""
    @State private var error = false

    private var p: NotesPalette { NotesPalette(dark: scheme == .dark) }
    private var current: NoteFolder? { folders.first { $0.id == active } }
    private var visible: [NoteFolder] {
        let rows = folders.filter { (filter == "all" || $0.id == filter) &&
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
        return sorted ? rows.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } : rows
    }
    private func back() {
        if creating { creating = false }
        else if active != nil { active = nil; query = ""; search = false }
        else if search { query = ""; search = false }
        else { goHome() }
    }
    private func font(_ value: CGFloat, _ s: CGFloat, serif: Bool = false) -> Font {
        .system(size: value * s * textScale, weight: .regular, design: serif ? .serif : .default)
    }

    var body: some View {
        GeometryReader { g in
            let width = min(g.size.width, 520)
            let s = width / 934
            ZStack(alignment: .bottom) {
                Image(p.prefix + "folders_scene").resizable().frame(width: width, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
                    .offset(y: g.safeAreaInsets.bottom).ignoresSafeArea().accessibilityHidden(true)
                VStack(spacing: 0) {
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView {
                            VStack(spacing: 0) {
                                header(s)
                                if options && current == nil {
                                    HStack {
                                        Button(sorted ? "Original order" : "Sort by name") { sorted.toggle(); options = false }
                                        Spacer()
                                        Button("New folder") { name = ""; creating = true; options = false }
                                    }.font(font(24,s)).padding(.horizontal, 65*s)
                                }
                                if search {
                                    TextField(current == nil ? "Find a folder" : "Search notes", text: $query)
                                        .textFieldStyle(.roundedBorder).padding(.horizontal, 65*s)
                                }
                                if let current {
                                    detailRows(current, s)
                                } else {
                                    chips(s).padding(.bottom, 35*s)
                                    ForEach(visible) { folder in folderRow(folder,s) }
                                    if visible.isEmpty { Text("No matching folders.").padding() }
                                }
                            }
                            .padding(.bottom, 245*s)
                        }
                        Button {
                            if let current { newNote(current.id) } else { name = ""; creating = true; error = false }
                        } label: {
                            Image(systemName: "plus").font(.system(size: 49*s, weight: .light))
                                .foregroundStyle(p.dark ? p.title : .white)
                                .frame(width: max(44,132*s),height: max(44,132*s))
                                .background { selectedPlate(Circle(),s) }
                        }
                        .accessibilityLabel(current == nil ? "Create folder" : "Create note")
                        .padding(.trailing,67*s).padding(.bottom,107*s)
                    }
                    rail(s)
                        .padding(.bottom, 20*s)
                }
                .frame(width: width)
                if creating {
                    Color.black.opacity(0.40).ignoresSafeArea()
                    creation(s)
                }
            }
            .frame(maxWidth: .infinity,maxHeight: .infinity)
        }
        .foregroundStyle(p.ink)
        .buttonStyle(.plain)
    }

    private func header(_ s: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 2*s) {
                HStack(spacing: 8*s) {
                    Image(p.prefix + "leaf").resizable().scaledToFit().frame(width:61*s,height:61*s).accessibilityHidden(true)
                    Text("Grapsee Notes").font(font(33,s,serif:true))
                }.padding(.leading,74*s)
                Text(current?.name ?? "Folders").font(font(71,s,serif:true))
                    .foregroundStyle(p.title).padding(.leading,74*s).accessibilityAddTraits(.isHeader)
                Text(current == nil ? "Organise your notes into meaningful spaces." : "Notes in this folder.")
                    .font(font(25,s))
                Capsule().fill(LinearGradient(colors: [p.outline,p.gold,.clear],startPoint:.leading,endPoint:.trailing))
                    .frame(width:110*s,height:5*s).padding(.top,15*s)
            }
            .padding(.leading,86*s).padding(.trailing,65*s).padding(.top,32*s)
            HStack {
                round("arrow.left","Back",s,back)
                Spacer()
                round("magnifyingglass",current == nil ? "Search folders" : "Search notes",s) { search.toggle();query="" }
                round("ellipsis","Folder options",s) { options.toggle() }.disabled(current != nil)
            }.padding(.horizontal,58*s).padding(.top,22*s)
        }
        .frame(minHeight: 285*s, alignment:.topLeading)
    }

    private func round(_ image: String,_ label: String,_ s: CGFloat,_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName:image).font(.system(size:33*s,weight:.medium))
                .frame(width:max(44,70*s),height:max(44,70*s))
                .foregroundStyle(p.dark ? p.gold : p.title)
                .background(Circle().fill(p.surface.opacity(0.87)))
                .overlay(Circle().stroke(p.dark ? p.outline : .white,lineWidth:1))
                .shadow(color:.black.opacity(p.dark ? 0.12 : 0.17),radius:3,y:3)
        }.accessibilityLabel(label)
    }

    private func selectedPlate<S:Shape>(_ shape:S,_ s:CGFloat) -> some View {
        shape.fill(LinearGradient(colors:p.dark ? [Color(red:0.38,green:0.28,blue:0.16),Color(red:0.10,green:0.12,blue:0.14)] :
            [Color(red:0.67,green:0.65,blue:0.32),Color(red:0.28,green:0.33,blue:0.13)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(shape.stroke(LinearGradient(colors:[.white,p.gold,p.outline,p.gold],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1.4))
            .shadow(color:p.gold.opacity(0.32),radius:6*s,y:3*s)
    }

    private func chips(_ s: CGFloat) -> some View {
        HStack(spacing:15*s) {
            chip("all","All Folders","folder",s)
            chip("personal","Personal","person",s)
            chip("work","Work","briefcase",s)
            chip("study","Study","book",s)
        }.padding(.horizontal,63*s)
    }
    private func chip(_ id:String,_ label:String,_ icon:String,_ s:CGFloat) -> some View {
        Button { filter=id } label: {
            HStack(spacing:9*s) {
                Image(systemName:icon).font(.system(size:32*s))
                Text(label).font(font(24,s,serif:p.dark)).lineLimit(2).minimumScaleFactor(0.7)
            }.foregroundStyle(filter == id && !p.dark ? .white : p.ink)
                .frame(maxWidth:.infinity,minHeight:max(44,71*s))
                .background { if filter==id { selectedPlate(Capsule(),s) } else { Capsule().stroke(p.outline,lineWidth:1.0) } }
        }.accessibilityAddTraits(filter == id ? .isSelected : [])
    }

    private func folderRow(_ folder:NoteFolder,_ s:CGFloat) -> some View {
        let count=notes.filter { $0.folderId==folder.id }.count
        return VStack(spacing:0) {
            Button {
                active=folder.id;query="";search=false
            } label: {
                HStack(spacing:35*s) {
                    Image(p.prefix+"folder_"+String(folder.art)).resizable().scaledToFit()
                        .frame(width:132*s,height:98*s).accessibilityHidden(true)
                    VStack(alignment:.leading,spacing:8*s) {
                        Text(folder.name).font(font(36,s,serif:true)).lineLimit(2)
                        HStack(spacing:13*s) {
                            Image(systemName:"doc.text").font(.system(size:25*s)).foregroundStyle(p.dark ? p.title : p.gold)
                            Text(String(count)+(count==1 ? " note" : " notes")).font(font(25,s))
                        }
                    }
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.system(size:25*s,weight:.medium)).foregroundStyle(p.dark ? p.gold : p.title)
                }.padding(.leading,35*s).padding(.trailing,30*s).padding(.vertical,10*s)
                    .frame(minHeight:118*s)
                    .background { if p.dark { RoundedRectangle(cornerRadius:28*s).fill(p.surface.opacity(0.70))
                        .overlay(RoundedRectangle(cornerRadius:28*s).stroke(.white.opacity(0.15),lineWidth:0.8)) } }
            }.accessibilityLabel("Folder "+folder.name+", "+String(count)+(count==1 ? " note" : " notes"))
            if !p.dark { Rectangle().fill(p.outline.opacity(0.22)).frame(height:0.5) }
        }.padding(.horizontal,63*s).padding(.bottom,9*s)
    }

    private func detailRows(_ folder:NoteFolder,_ s:CGFloat) -> some View {
        let rows=notes.filter { $0.folderId==folder.id &&
            (query.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(query) || $0.body.localizedCaseInsensitiveContains(query)) }
            .sorted { $0.updatedAt > $1.updatedAt }
        return VStack(alignment:.leading,spacing:12) {
            if rows.isEmpty { Text("No notes in this folder yet.").font(font(26,s)) }
            ForEach(rows) { note in
                Button { open(note) } label: {
                    VStack(alignment:.leading) {
                        Text(note.displayTitle).font(font(34,s,serif:true))
                        Text(note.body).font(font(24,s)).lineLimit(2)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
                }
            }
        }.padding(.horizontal,65*s)
    }

    private func rail(_ s:CGFloat) -> some View {
        HStack(spacing:0) {
            railItem("house","Notes",false,s,goHome)
            railItem("folder.fill","Folders",true,s,{ active=nil;query="";search=false })
            railItem("tag","Tags",false,s,{}).disabled(true).accessibilityLabel("Tags, unavailable")
            railItem("square.grid.2x2","More",false,s,{}).disabled(true).accessibilityLabel("More, unavailable")
        }.padding(12*s).frame(minHeight:131*s)
            .background(Capsule().fill(p.surface.opacity(0.92)))
            .overlay(Capsule().stroke(LinearGradient(colors:[.white,p.gold,p.outline,p.gold],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1.5))
            .padding(.horizontal,58*s)
    }
    private func railItem(_ icon:String,_ label:String,_ selected:Bool,_ s:CGFloat,_ action:@escaping () -> Void) -> some View {
        Button(action:action) {
            VStack(spacing:8*s) {
                Image(systemName:icon).font(.system(size:39*s))
                Text(label).font(font(23,s,serif:p.dark))
            }.frame(maxWidth:.infinity,minHeight:max(44,108*s))
                .foregroundStyle(selected ? (p.dark ? p.title : .white) : p.ink)
                .background { if selected { selectedPlate(Capsule(),s) } }
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func creation(_ s:CGFloat) -> some View {
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        let valid = !clean.isEmpty && clean.utf16.count <= 120 && !folders.contains { $0.name.lowercased()==clean.lowercased() }
        return VStack(alignment:.leading,spacing:12) {
            Text("New folder").font(.title2)
            TextField("Folder name",text:$name).textFieldStyle(.roundedBorder)
            if !clean.isEmpty && !valid { Text("Choose a unique name up to 120 characters.").font(.footnote) }
            if error { Text("Couldn’t create the folder. Reload and try again.").font(.footnote) }
            HStack {
                Button("Cancel") { creating=false }
                Spacer()
                Button("Create") {
                    do { try createFolder(clean); creating=false;filter="all";query="" }
                    catch { self.error=true }
                }.disabled(!valid)
            }
        }.padding(22).background(p.surface,in:RoundedRectangle(cornerRadius:24)).padding(16)
    }
}
