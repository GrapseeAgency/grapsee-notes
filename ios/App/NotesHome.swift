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
            ZStack {
                palette.background.ignoresSafeArea()
                Image(palette.prefix + "header")
                    .resizable().aspectRatio(contentMode: .fill)
                    .frame(width: width, height: 330 * scale)
                    .clipped()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea(.container, edges: .top)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                VStack(spacing: 0) {
                    GeometryReader { viewport in
                        let surplus = dynamicType.isAccessibilitySize ? 0 :
                            max(0, viewport.size.height - 1360 * scale)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                header(scale, geometry.safeAreaInsets.top)
                                composer(scale)
                                    .padding(.top, 12 * scale + surplus * 0.05)
                                recent(scale, surplus)
                                    .padding(.top, 23 * scale + surplus * 0.08)
                                quickAccess(scale, surplus)
                                    .padding(.top, 26 * scale + surplus * 0.08)
                                Spacer(minLength: 0)
                                desk(scale)
                                    .padding(.top, -68 * scale)
                            }
                            .frame(width: width)
                            .frame(minHeight: viewport.size.height, alignment: .top)
                            .background(alignment: .top) {
                                GeometryReader { content in
                                    Image(palette.prefix + "middle")
                                        .resizable()
                                        .frame(width: width,
                                               height: max(1, content.size.height - 340 * scale))
                                        .offset(y: 202 * scale)
                                        .accessibilityHidden(true)
                                        .allowsHitTesting(false)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.hidden)
                    }
                    bottomBar(scale)
                        .padding(.top, 3 * scale)
                        .padding(.bottom, 6 * scale)
                        .frame(width: width)
                }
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
            HStack(alignment: .top, spacing: 15 * scale) {
                Image(palette.prefix + "leaf")
                    .resizable().scaledToFit()
                    .frame(width: 83 * scale, height: 111 * scale)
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
        .padding(.horizontal, 94 * scale)
        .padding(.top, 10 * scale)
        .foregroundStyle(palette.title)
        .frame(maxWidth: .infinity, minHeight: 220 * scale, alignment: .topLeading)
        .background(alignment: .topLeading) {
            Image(palette.prefix + "header")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 934 * scale, height: 330 * scale)
                .clipped()
                .offset(y: -topInset)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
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
                HStack(alignment: .center, spacing: 18 * scale) {
                    newCard(scale)
                        .frame(width: 222 * scale)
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
            colors = bright
                ? [Color(red: 0.51, green: 0.43, blue: 0.36),
                   Color(red: 0.83, green: 0.72, blue: 0.59),
                   Color(red: 0.97, green: 0.89, blue: 0.77)]
                : [Color(red: 0.17, green: 0.16, blue: 0.16),
                   Color(red: 0.30, green: 0.23, blue: 0.19),
                   Color(red: 0.62, green: 0.41, blue: 0.22)]
            reflection = bright ? Color.white.opacity(0.78) : Color(red: 1, green: 0.74, blue: 0.38).opacity(0.68)
        } else {
            colors = [Color(red: 0.85, green: 0.85, blue: 0.51),
                      Color(red: 0.55, green: 0.59, blue: 0.27),
                      Color(red: 0.31, green: 0.36, blue: 0.13)]
            reflection = Color(red: 0.98, green: 0.97, blue: 0.72).opacity(0.72)
        }
        let rim = LinearGradient(colors: [Color.white.opacity(0.95), palette.gold,
                                         palette.outline, palette.gold, Color.white.opacity(0.95)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing)
        return shape
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.fill(RadialGradient(colors: [reflection, .clear],
                                               center: palette.dark ? .bottomTrailing : .topLeading,
                                               startRadius: 0, endRadius: 155 * scale)))
            .overlay(shape.strokeBorder(rim, lineWidth: max(1, 5 * scale)))
            .overlay(shape.inset(by: 7 * scale)
                .strokeBorder(Color.white.opacity(0.76), lineWidth: max(0.6, 2 * scale)))
            .overlay(shape.inset(by: 11 * scale)
                .strokeBorder(palette.outline.opacity(0.44), lineWidth: max(0.5, 1 * scale)))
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
            .frame(maxWidth: .infinity, minHeight: 167 * scale)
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
            .frame(maxWidth: .infinity, minHeight: max(44, 135 * scale))
            .background {
                RoundedRectangle(cornerRadius: 35 * scale)
                    .fill(LinearGradient(colors: palette.dark
                        ? [Color.white.opacity(0.08), palette.surface.opacity(0.78), palette.surface]
                        : [Color.white.opacity(0.95), palette.surface.opacity(0.90), Color(red: 0.94, green: 0.88, blue: 0.81)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(RoundedRectangle(cornerRadius: 35 * scale)
                .stroke(palette.dark ? palette.outline : .white, lineWidth: 0.9))
            .shadow(color: .black.opacity(palette.dark ? 0.24 : 0.14), radius: 8 * scale, y: 7 * scale)
            .opacity(0.94)
        }
        .disabled(true)
        .accessibilityLabel(label + ", unavailable")
    }

    private func recent(_ scale: CGFloat, _ surplus: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            HStack(spacing: 13 * scale) {
                Image(systemName: "book")
                    .foregroundStyle(palette.gold)
                    .font(.system(size: 35 * scale, weight: .medium))
                    .accessibilityHidden(true)
                Text("Recent Notes")
                    .font(font(37, scale, serif: true, weight: .semibold))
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
            if notes.isEmpty {
                VStack(spacing: 11 * scale) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 37 * scale))
                        .foregroundStyle(palette.gold)
                    Text("No notes yet")
                        .font(font(28, scale, serif: true, weight: .semibold))
                    Text("Write your first note.")
                        .font(font(20, scale))
                    Button("New Note", action: newNote)
                        .font(font(23, scale, weight: .semibold))
                        .frame(minHeight: 44)
                        .foregroundStyle(palette.gold)
                }
                .foregroundStyle(palette.ink)
                .frame(maxWidth: .infinity, minHeight: 335 * scale + surplus * 0.22)
                .background {
                    RoundedRectangle(cornerRadius: 32 * scale)
                        .fill(LinearGradient(colors: [palette.surface.opacity(0.62), palette.surface.opacity(0.91)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay(RoundedRectangle(cornerRadius: 32 * scale).stroke(palette.rowBorder, lineWidth: 1))
                .shadow(color: .black.opacity(palette.dark ? 0.15 : 0.10), radius: 9 * scale, y: 5 * scale)
                .padding(.leading, 52 * scale)
            } else {
                VStack(spacing: 10 * scale) {
                    ForEach(Array(notes.prefix(3))) { note in
                        HStack(spacing: 24 * scale) {
                            ZStack {
                                Rectangle().fill(palette.gold.opacity(0.75))
                                    .frame(width: 0.75)
                                RoundedRectangle(cornerRadius: 1)
                                    .fill(palette.gold)
                                    .overlay(RoundedRectangle(cornerRadius: 1).stroke(palette.title.opacity(0.7), lineWidth: 0.5))
                                    .rotationEffect(.degrees(45))
                                    .frame(width: 11 * scale, height: 11 * scale)
                            }
                            .frame(width: 27 * scale)
                            .accessibilityHidden(true)
                            noteRow(note, (notes.firstIndex(where: { $0.id == note.id }) ?? 0) + 1, scale)
                        }
                    }
                }
                .padding(.leading, 12 * scale)
                .frame(minHeight: 335 * scale + surplus * 0.22, alignment: .top)
            }
        }
        .padding(.horizontal, 77 * scale)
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
                    VStack(alignment: .leading, spacing: 4 * scale) {
                        Text(note.displayTitle)
                            .font(font(25, scale, serif: !palette.dark, weight: .bold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                        if !note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(note.body)
                                .font(font(19, scale))
                                .foregroundStyle(palette.ink)
                                .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                        }
                        HStack(spacing: 8 * scale) {
                            Image(systemName: "doc.text")
                                .accessibilityHidden(true)
                            Text(timestamp(note.updatedAt))
                        }
                        .font(font(18, scale))
                        .foregroundStyle(palette.ink.opacity(0.91))
                        .lineLimit(dynamicType.isAccessibilitySize ? 2 : 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .padding(.vertical, 6 * scale)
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
        .background {
            RoundedRectangle(cornerRadius: 29 * scale)
                .fill(LinearGradient(colors: [palette.surface.opacity(0.85), palette.surface.opacity(0.96)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: 29 * scale).stroke(palette.rowBorder, lineWidth: 1))
        .shadow(color: .black.opacity(palette.dark ? 0.07 : 0.12), radius: 6 * scale, y: 4 * scale)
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

    private func quickAccess(_ scale: CGFloat, _ surplus: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16 * scale) {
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
            let columnCount = dynamicType.isAccessibilitySize ? 2 : 4
            let cellWidth = (934 - 2 * 78 - CGFloat(columnCount - 1) * 17) * scale / CGFloat(columnCount)
            let columns = Array(repeating: GridItem(.fixed(cellWidth), spacing: 17 * scale),
                                count: columnCount)
            LazyVGrid(columns: columns, spacing: 12 * scale) {
                accessCard("folder", "Folders", 1, scale, surplus, cellWidth)
                accessCard("tag", "Tags", 2, scale, surplus, cellWidth)
                accessCard("square.stack", "Collections", 3, scale, surplus, cellWidth)
                accessCard("archivebox", "Archive", 4, scale, surplus, cellWidth)
            }
        }
        .padding(.horizontal, 78 * scale)
    }

    private func accessCard(_ icon: String, _ label: String, _ index: Int, _ scale: CGFloat, _ surplus: CGFloat, _ cellWidth: CGFloat) -> some View {
        Button(action: {}) {
            ZStack(alignment: .top) {
                ArchFrame().fill(LinearGradient(colors: palette.dark
                    ? [palette.surface.opacity(0.45), Color(red: 0.16, green: 0.22, blue: 0.30).opacity(0.8)]
                    : [Color.white.opacity(0.5), palette.surface.opacity(0.70)],
                    startPoint: .top, endPoint: .bottom))
                VStack {
                    Spacer(minLength: 0)
                    Image(palette.prefix + "landscape" + String(index))
                        .resizable().scaledToFill()
                        .frame(width: cellWidth, height: 145 * scale + surplus * 0.30)
                        .clipped()
                        .mask(LinearGradient(colors: [.clear, .white, .white], startPoint: .top, endPoint: .bottom))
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
                ArchFrame().stroke(palette.outline, lineWidth: 1)
                ArchFrame().stroke(palette.outline.opacity(0.37), lineWidth: 1)
                    .padding(6 * scale)
            }
            .frame(width: cellWidth)
            .frame(minHeight: 283 * scale * (dynamicType.isAccessibilitySize ? textScale : 1) + surplus * 0.57)
            .clipShape(ArchFrame())
            .opacity(0.95)
        }
        .disabled(true)
        .accessibilityLabel(label + ", unavailable")
    }

    private func desk(_ scale: CGFloat) -> some View {
        ZStack(alignment: .trailing) {
            Image(palette.prefix + "desk")
                .resizable()
                .scaledToFill()
                .frame(width: 934 * scale, height: 205 * scale)
                .clipped()
                .accessibilityHidden(true)
            Button(action: newNote) {
                Image(systemName: "plus")
                    .font(.system(size: 50 * scale, weight: .light))
                    .foregroundStyle(palette.dark ? palette.title : .white)
                    .frame(width: max(44, 126 * scale), height: max(44, 126 * scale))
                    .background { gildedMaterial(Circle(), scale, bright: false) }
            }
            .padding(.trailing, 64 * scale)
            .padding(.bottom, 48 * scale)
            .accessibilityLabel("Create a new note")
            .accessibilityIdentifier("floating-new-note")
        }
        .frame(height: 205 * scale)
    }

    private func bottomBar(_ scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            tabLabel("house.fill", "Notes", selected: true, scale)
                .accessibilityAddTraits(.isSelected)
            unavailableTab("folder", "Folders", scale)
            unavailableTab("tag", "Tags", scale)
            unavailableTab("square.grid.2x2", "More", scale)
        }
        .padding(12 * scale)
        .frame(minHeight: 131 * scale)
        .background {
            Capsule().fill(LinearGradient(colors: palette.dark
                ? [Color(red: 0.18, green: 0.17, blue: 0.16), palette.surface, palette.background]
                : [Color.white.opacity(0.97), palette.surface, Color(red: 0.95, green: 0.89, blue: 0.81)],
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
                gildedMaterial(RoundedRectangle(cornerRadius: 46 * scale), scale, bright: false)
            }
        }
    }

    private func unavailableTab(_ icon: String, _ label: String, _ scale: CGFloat) -> some View {
        Button(action: {}) { tabLabel(icon, label, selected: false, scale).opacity(0.78) }
            .disabled(true)
            .accessibilityLabel(label + ", unavailable")
    }
}
