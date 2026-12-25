import SwiftUI

// Geometry follows the supplied 934 x 1684 light/dark artwork. Text, rows,
// icons, buttons, navigation and safe areas remain native and independently live.
private struct NotesPalette {
    let dark: Bool
    var prefix: String { dark ? "dark_" : "light_" }
    var background: Color { dark ? Color(red: 0.045, green: 0.075, blue: 0.12) : Color(red: 0.98, green: 0.94, blue: 0.90) }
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
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// The only scene raster is clean ornamental artwork. Adjacent source bands
/// are sampled from one image with shared edges; only the undecorated middle
/// flexes on taller devices, while the window and full lower panorama/desk
/// retain their proportions.
private struct IllustratedHomeScene: View {
    let asset: String
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let artwork = context.resolve(Image(asset))
            let scale = size.width / 934
            // Align the two joins to a physical pixel; antialiased clipping
            // cannot create a hairline between adjacent source bands.
            let topHeight = (520 * scale * displayScale).rounded() / displayScale
            let bottomHeight = (455 * scale * displayScale).rounded() / displayScale
            let middleHeight = size.height - topHeight - bottomHeight
            guard middleHeight > 0 else {
                // Exceptionally small proposals preserve original proportions
                // as well; never independently stretch the scene.
                let fit = min(size.width / 934, size.height / 1455)
                let fitted = CGSize(width: 934 * fit, height: 1455 * fit)
                context.draw(artwork, in: CGRect(x: (size.width - fitted.width) / 2,
                                                 y: (size.height - fitted.height) / 2,
                                                 width: fitted.width, height: fitted.height))
                return
            }
            let bands: [(sourceY: CGFloat, sourceHeight: CGFloat, y: CGFloat, height: CGFloat)] = [
                (0, 520, 0, topHeight),
                (520, 480, topHeight, middleHeight),
                (1000, 455, topHeight + middleHeight, bottomHeight)
            ]
            for band in bands {
                // Clip each draw to exact neighboring destination edges, not
                // independent faded images or separately scaled illustrations.
                var layer = context
                layer.clip(to: Path(CGRect(x: 0, y: band.y,
                                          width: size.width, height: band.height)),
                           style: FillStyle(antialiased: false))
                let sy = band.height / band.sourceHeight
                layer.draw(artwork, in: CGRect(x: 0, y: band.y - band.sourceY * sy,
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
        let gaps: [CGFloat] = [0, 18, 8, 2, 29, 14]
        var placements: [Placement] = []
        var bottom: CGFloat = 0
        for (index, child) in subviews.enumerated() {
            var y = bottom + (index < gaps.count ? gaps[index] * scale : 0)
            if index == 1 { y = max(y, (dark ? 325 : 341) * scale) }
            let isLast = index == subviews.count - 1
            let height: CGFloat? = isLast ? max(minimumLastHeight, targetHeight - y) : nil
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
                                ZStack {
                                    LinearGradient(colors: palette.dark
                                        ? [Color(red: 11.0/255, green: 21.0/255, blue: 34.0/255),
                                           Color(red: 13.0/255, green: 27.0/255, blue: 42.0/255),
                                           Color(red: 18.0/255, green: 37.0/255, blue: 53.0/255),
                                           Color(red: 41.0/255, green: 59.0/255, blue: 75.0/255)]
                                        : [Color(red: 246.0/255, green: 233.0/255, blue: 223.0/255),
                                           Color(red: 252.0/255, green: 243.0/255, blue: 235.0/255),
                                           Color(red: 249.0/255, green: 238.0/255, blue: 227.0/255),
                                           Color(red: 234.0/255, green: 220.0/255, blue: 199.0/255)],
                                        startPoint: .top, endPoint: .bottom)
                                    IllustratedHomeScene(asset: palette.prefix + "scene_main")
                                }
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
                    ? [Color.white.opacity(0.13), palette.surface.opacity(0.70)]
                    : [Color.white.opacity(0.95), palette.surface],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(Circle().stroke(palette.dark ? palette.outline : .white, lineWidth: 0.8))
            .shadow(color: .black.opacity(palette.dark ? 0.22 : 0.16), radius: 5, y: 3)
            .frame(width: max(44, diameter), height: max(44, diameter))
            .contentShape(Rectangle())
    }

    private func unavailableRound(_ icon: String, _ label: String, _ scale: CGFloat) -> some View {
        Button(action: {}) { roundIcon(icon, scale).opacity(0.77) }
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
                        ? [Color.white.opacity(0.08), palette.surface.opacity(0.78), palette.surface]
                        : [Color.white.opacity(0.95), palette.surface.opacity(0.90), Color(red: 0.94, green: 0.88, blue: 0.81)],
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
            .opacity(0.94)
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
        // No slots are fabricated or reserved for absent notes. Quick Access
        // immediately follows the actual zero/one/two/three-row content.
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
                ? [Color.white.opacity(0.07), palette.surface.opacity(0.83), palette.surface.opacity(0.91)]
                : [Color.white.opacity(0.91), palette.surface.opacity(0.85)],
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
        Button(action: {}) {
            ZStack(alignment: .top) {
                // This is the native card surface, drawn *behind* the
                // authentic artwork. No blur/filter/alpha fog is painted over it.
                ArchFrame().fill(LinearGradient(colors: palette.dark
                    ? [palette.surface.opacity(0.63), palette.surface.opacity(0.40), palette.surface.opacity(0.08)]
                    : [Color.white.opacity(0.56), palette.surface.opacity(0.37), palette.surface.opacity(0.09)],
                    startPoint: .top, endPoint: .bottom))
                if !dynamicType.isAccessibilitySize && textScale <= 1.15 {
                    Image(palette.prefix + "landscape" + String(index))
                        .resizable()
                        .scaledToFit()
                        .frame(width: max(1, cellWidth - 16 * scale))
                        .fixedSize(horizontal: false, vertical: true)
                        // Four source-aligned crop canvases share one skyline.
                        // Native scale and clip preserve natural artwork alpha.
                        .padding(.top, (palette.dark ? 143 : 151) * scale)
                        .accessibilityHidden(true)
                }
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
                        .font(font(22, scale, serif: true, weight: .semibold))
                        .minimumScaleFactor(0.72)
                        .lineLimit(1)
                    Text("—")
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
        .disabled(true)
        .accessibilityLabel(label + ", unavailable")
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
            unavailableTab("folder", "Folders", scale)
            unavailableTab("tag", "Tags", scale)
            unavailableTab("square.grid.2x2", "More", scale)
        }
        .padding(12 * scale)
        .frame(minHeight: 131 * scale)
        .background {
            Capsule().fill(LinearGradient(colors: palette.dark
                ? [Color(red: 0.19, green: 0.17, blue: 0.14).opacity(0.87), palette.surface.opacity(0.94), palette.background.opacity(0.92)]
                : [Color.white.opacity(0.95), palette.surface.opacity(0.93), Color(red: 0.95, green: 0.89, blue: 0.81).opacity(0.94)],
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
