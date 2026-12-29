import SwiftUI
import UIKit
import CoreText

/// Grapsee Paper semantic sRGB colours. User artwork and existing document ink are never recoloured.
struct GrapseePaperPalette {
    let dark: Bool

    private func srgb(_ light: UInt32, _ darkValue: UInt32) -> Color {
        let value = dark ? darkValue : light
        return Color(.sRGB,
            red: Double((value >> 24) & 255) / 255,
            green: Double((value >> 16) & 255) / 255,
            blue: Double((value >> 8) & 255) / 255,
            opacity: Double(value & 255) / 255)
    }

    var text: Color { srgb(0x181434FF, 0xF9F7FFFF) }
    var secondary: Color { srgb(0x625C6CFF, 0xC4C0D2FF) }
    var muted: Color { srgb(0x88818FFF, 0xA29CB8FF) }
    var background: Color { srgb(0xFEFAF7FF, 0x121121FF) }
    var surface: Color { srgb(0xFFFFFFFF, 0x1C1B30FF) }
    var fill: Color { srgb(0xF2EEF1FF, 0x232139FF) }
    var divider: Color { srgb(0xDFD9DFFF, 0x36344CFF) }
    var action: Color { srgb(0x6923DAFF, 0xBA9CFFFF) }
    var primaryFill: Color { srgb(0x6A23DAFF, 0x7639E6FF) }
    var tint: Color { srgb(0xEEE6FFFF, 0x342554FF) }
    var destructive: Color { srgb(0xC04552FF, 0xFF969BFF) }
    var mint: Color { srgb(0x1A8976FF, 0x74D8BCFF) }
    var amber: Color { srgb(0xFFBA10FF, 0xFFCE56FF) }
    var blue: Color { srgb(0x3979BAFF, 0x93C4FFFF) }
    var onPrimary: Color { srgb(0xFFFFFFFF, 0xFFFFFFFF) }
    var selectedSegment: Color { srgb(0xFFFFFFFF, 0x41355EFF) }
    var shadow: Color { srgb(0x39224628, 0x00000065) }
    var heroStroke: Color { srgb(0xFFC41AFF, 0xFFC41AFF) }
    var ink: Color { text }
    var accent: Color { action }
    var outline: Color { divider }
}

/// Reference geometry on an adaptive native viewport; system insets are separate.
enum GrapseePaperMetrics {
    static let portraitWidth: CGFloat = 396
    static let landscapeWidth: CGFloat = 880
    static let inset: CGFloat = 22
    static let fieldWidth: CGFloat = 352
    static let fieldHeight: CGFloat = 44
    static let fieldRadius: CGFloat = 14
    static let primaryHeight: CGFloat = 49
    static let primaryRadius: CGFloat = 15
    static let saveWidth: CGFloat = 54
    static let saveHeight: CGFloat = 34
    static let saveRadius: CGFloat = 12
    static let defaultIcon: CGFloat = 20
    static let tabIcon: CGFloat = 22
    static let rule: CGFloat = 0.7
    static let segmentHeight: CGFloat = 40
    static let segmentRadius: CGFloat = 13
    static let recentThumbWidth: CGFloat = 55
    static let recentThumbHeight: CGFloat = 44
    static let recentThumbRadius: CGFloat = 10
    static let bookWidth: CGFloat = 160
    static let bookHeight: CGFloat = 177
}

/// The supplied static DM Sans faces and the reference tracking at each size.
enum GrapseePaperTypography {
    private static let registerFonts: Void = {
        for filename in ["DMSans_400Regular", "DMSans_700Bold"] {
            guard let url = Bundle.main.url(forResource: filename, withExtension: "ttf", subdirectory: "PaperFonts") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    private static func name(bold: Bool) -> String {
        _ = registerFonts
        return bold ? "DMSans-Bold" : "DMSans-Regular"
    }

    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        let postScriptName = name(bold: bold)
        // Font.custom supports Dynamic Type; UIKit text fields may use uiFont below.
        if UIFont(name: postScriptName, size: size) != nil {
            return .custom(postScriptName, size: size, relativeTo: .body)
        }
        return .system(size: size, weight: bold ? .bold : .regular)
    }

    static func uiFont(_ size: CGFloat, bold: Bool = false) -> UIFont {
        UIFont(name: name(bold: bold), size: size) ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    static func tracking(_ size: CGFloat, bold: Bool = false) -> CGFloat {
        size * (size >= 23 ? -0.035 : bold ? -0.022 : -0.012)
    }
}

private let paperNavigationIcons: Set<String> = ["FileText", "Folder", "Tag", "LayoutGrid"]
private let paperFillIcons = paperNavigationIcons.union(["Star"])

/// The licensed SVG utility shape is rendered as a template vector in the native asset catalogue.
/// The reference tabs use a separate 1.75 stroke version and optional independent fill.
struct GrapseePaperIcon: View {
    let name: String
    let size: CGFloat
    let color: Color
    var navigation: Bool = false
    var fill: Color? = nil

    private var asset: String {
        let standard = "paper_icon_" + name.lowercased()
        let actual = navigation && paperNavigationIcons.contains(name) ? standard + "_nav" : standard
        return UIImage(named: actual) == nil ? "paper_icon_circlehelp" : actual
    }

    var body: some View {
        ZStack {
            if let fill = fill, paperFillIcons.contains(name) {
                Image("paper_icon_" + name.lowercased() + "_fill")
                    .renderingMode(.template).resizable().scaledToFit().foregroundStyle(fill)
            }
            Image(asset).renderingMode(.template).resizable().scaledToFit().foregroundStyle(color)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true) // Native labelled containing control provides the action/state.
    }
}
