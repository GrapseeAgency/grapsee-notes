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
                if palette.dark {
                    LinearGradient(colors: [palette.background, Color(red: 0.085, green: 0.13, blue: 0.19), palette.background],
                                   startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                }
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            header(scale)
                            composer(scale)
                                .padding(.top, 12 * scale)
                            recent(scale)
                                .padding(.top, 23 * scale)
                            quickAccess(scale)
                                .padding(.top, 26 * scale)
                            desk(scale)
                                .padding(.top, -68 * scale)
                        }
                        .padding(.bottom, 4 * scale)
                        .frame(width: width)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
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

    private func header(_ scale: CGFloat) -> some View {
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
                .offset(y: -34 * scale)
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
        Image(systemName: image)
            .font(.system(size: max(17, 33 * scale), weight: .regular))
            .foregroundStyle(palette.ink)
            .frame(width: max(44, 76 * scale), height: max(44, 76 * scale))
            .background(palette.surface.opacity(0.83), in: Circle())
            .overlay(Circle().stroke(palette.dark ? palette.outline : .white, lineWidth: 1))
            .shadow(color: .black.opacity(palette.dark ? 0.16 : 0.11), radius: 4, y: 3)
            .contentShape(Circle())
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

    private func newCard(_ scale: CGFloat) -> some View {
        Button(action: newNote) {
            VStack(spacing: 8 * scale) {
                Image(palette.prefix + "compose_leaf")
                    .resizable().scaledToFit()
                    .frame(width: 69 * scale, height: 81 * scale)
                    .accessibilityHidden(true)
                Text("New Note")
                    .font(font(27, scale, serif: true, weight: .semibold))
                    .foregroundStyle(palette.dark ? Color(red: 0.15, green: 0.09, blue: 0.04) : .white)
            }
            .frame(maxWidth: .infinity, minHeight: 167 * scale)
            .background {
                RoundedRectangle(cornerRadius: 58 * scale)
                    .fill(LinearGradient(colors: palette.dark
                        ? [Color(red: 0.39, green: 0.32, blue: 0.25), Color(red: 0.98, green: 0.84, blue: 0.64), Color(red: 0.96, green: 0.90, blue: 0.78)]
                        : [Color(red: 0.86, green: 0.85, blue: 0.50), Color(red: 0.42, green: 0.47, blue: 0.18), Color(red: 0.26, green: 0.32, blue: 0.12)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 58 * scale)
                    .stroke(palette.gold, lineWidth: 2.5)
                RoundedRectangle(cornerRadius: 54 * scale)
                    .stroke(Color.white.opacity(0.87), lineWidth: 1)
                    .padding(5 * scale)
            }
            .shadow(color: palette.gold.opacity(0.4), radius: 10 * scale, y: 4 * scale)
            .contentShape(RoundedRectangle(cornerRadius: 58 * scale))
        }
        .accessibilityIdentifier("new-note")
    }

    private func unavailableComposer(_ icon: String, _ label: String, _ scale: CGFloat) -> some View {
        Button(action: {}) {
            VStack(spacing: 13 * scale) {
                Image(systemName: icon)
                    .font(.system(size: 39 * scale, weight: .regular))
                    .foregroundStyle(palette.dark ? palette.gold : palette.title)
                Text(label)
                    .font(font(22, scale, serif: palette.dark, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: max(44, 135 * scale))
            .background(palette.surface.opacity(palette.dark ? 0.77 : 0.84),
                        in: RoundedRectangle(cornerRadius: 35 * scale))
            .overlay(RoundedRectangle(cornerRadius: 35 * scale).stroke(palette.dark ? palette.outline : .white, lineWidth: 1))
            .opacity(0.82)
        }
        .disabled(true)
        .accessibilityLabel(label + ", unavailable")
    }

    private func recent(_ scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            HStack(spacing: 13 * scale) {
                Image(systemName: "book")
                    .foregroundStyle(palette.gold)
                    .font(.system(size: 35 * scale, weight: .medium))
                    .accessibilityHidden(true)
                Text("Recent Notes")
                    .font(font(35, scale, serif: true, weight: .semibold))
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
                .frame(maxWidth: .infinity, minHeight: 335 * scale)
                .background(palette.surface.opacity(0.68), in: RoundedRectangle(cornerRadius: 32 * scale))
                .overlay(RoundedRectangle(cornerRadius: 32 * scale).stroke(palette.rowBorder, lineWidth: 1))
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
                            noteRow(note, scale)
                        }
                    }
                }
                .padding(.leading, 12 * scale)
            }
        }
        .padding(.horizontal, 77 * scale)
    }

    private func noteRow(_ note: Note, _ scale: CGFloat) -> some View {
        HStack(spacing: 10 * scale) {
            Button {
                open(note)
            } label: {
                HStack(spacing: 20 * scale) {
                    Image(palette.prefix + "thumb" + String(Int(note.id.uuid.0) % 3 + 1))
                        .resizable().scaledToFill()
                        .frame(width: 157 * scale, height: 98 * scale)
                        .clipShape(RoundedRectangle(cornerRadius: 23 * scale))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4 * scale) {
                        Text(note.displayTitle)
                            .font(font(24, scale, serif: !palette.dark, weight: .semibold))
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
        .background(palette.surface.opacity(palette.dark ? 0.79 : 0.82),
                    in: RoundedRectangle(cornerRadius: 29 * scale))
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

    private func quickAccess(_ scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16 * scale) {
            HStack(spacing: 13 * scale) {
                Image(systemName: "suit.diamond.fill")
                    .font(.system(size: 28 * scale))
                    .foregroundStyle(palette.gold)
                    .accessibilityHidden(true)
                Text("Quick Access")
                    .font(font(35, scale, serif: true, weight: .semibold))
                    .foregroundStyle(palette.title)
                    .accessibilityAddTraits(.isHeader)
                Rectangle()
                    .fill(LinearGradient(colors: [palette.gold.opacity(0.8), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 0.8)
                    .accessibilityHidden(true)
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 17 * scale),
                                count: dynamicType.isAccessibilitySize ? 2 : 4)
            LazyVGrid(columns: columns, spacing: 12 * scale) {
                accessCard("folder", "Folders", 1, scale)
                accessCard("tag", "Tags", 2, scale)
                accessCard("square.stack", "Collections", 3, scale)
                accessCard("archivebox", "Archive", 4, scale)
            }
        }
        .padding(.horizontal, 78 * scale)
    }

    private func accessCard(_ icon: String, _ label: String, _ index: Int, _ scale: CGFloat) -> some View {
        Button(action: {}) {
            ZStack(alignment: .top) {
                ArchFrame().fill(palette.surface.opacity(0.58))
                VStack {
                    Spacer(minLength: 0)
                    Image(palette.prefix + "landscape" + String(index))
                        .resizable().scaledToFill()
                        .frame(height: 145 * scale)
                        .clipped()
                        .mask(LinearGradient(colors: [.clear, .white, .white], startPoint: .top, endPoint: .bottom))
                        .accessibilityHidden(true)
                }
                VStack(spacing: 8 * scale) {
                    Image(systemName: icon)
                        .font(.system(size: 39 * scale, weight: .regular))
                        .foregroundStyle(palette.dark ? palette.gold : palette.title)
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
            .frame(minHeight: 283 * scale * (dynamicType.isAccessibilitySize ? textScale : 1))
            .clipShape(ArchFrame())
            .opacity(0.85)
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
                    .background {
                        Circle().fill(LinearGradient(colors: palette.dark
                            ? [Color(red: 0.92, green: 0.70, blue: 0.43), Color(red: 0.36, green: 0.25, blue: 0.17)]
                            : [Color(red: 0.76, green: 0.74, blue: 0.39), Color(red: 0.30, green: 0.35, blue: 0.13)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    .overlay(Circle().stroke(palette.gold, lineWidth: 2.5))
                    .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 0.9).padding(5 * scale))
                    .shadow(color: palette.gold.opacity(0.48), radius: 6, y: 3)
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
        .background(palette.surface.opacity(0.96), in: Capsule())
        .overlay(Capsule().stroke(palette.gold, lineWidth: 1.5))
        .overlay(Capsule().stroke(palette.dark ? palette.outline : .white, lineWidth: 1).padding(4 * scale))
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
                        ? [palette.outline.opacity(0.42), palette.gold.opacity(0.62)]
                        : [Color(red: 0.78, green: 0.78, blue: 0.45), Color(red: 0.53, green: 0.57, blue: 0.22)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 46 * scale)
                        .stroke(palette.dark ? palette.gold.opacity(0.6) : .white.opacity(0.86), lineWidth: 1))
            }
        }
    }

    private func unavailableTab(_ icon: String, _ label: String, _ scale: CGFloat) -> some View {
        Button(action: {}) { tabLabel(icon, label, selected: false, scale).opacity(0.78) }
            .disabled(true)
            .accessibilityLabel(label + ", unavailable")
    }
}
