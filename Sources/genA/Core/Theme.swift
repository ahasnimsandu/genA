import SwiftUI
import AppKit

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case daylight, nocturne, system
    var id: String { rawValue }
    var label: String {
        switch self {
        case .daylight: return "Daylight"
        case .nocturne: return "Nocturne"
        case .system: return "Auto"
        }
    }
}

struct AccentOption: Identifiable, Hashable {
    let name: String
    let hex: String
    var id: String { name }
    var color: Color { Color(hex: hex) }

    static let all: [AccentOption] = [
        .init(name: "Clay", hex: "#D97757"),
        .init(name: "Rosin", hex: "#B4583F"),
        .init(name: "Sage", hex: "#7C8A6A"),
        .init(name: "Tide", hex: "#5D7F8C"),
        .init(name: "Iris", hex: "#8477A6"),
        .init(name: "Amber", hex: "#BC934E")
    ]
}

/// genA's design language: warm paper, quiet hairlines, a single confident accent.
/// Everything visual reads from this struct so the whole app recolours at once.
struct Theme {
    var dark: Bool = false
    var accentHex: String = "#D97757"
    var cornerRadius: CGFloat = 20
    var glass: Double = 0.72

    var accent: Color { Color(hex: accentHex) }
    var accentSoft: Color { accent.opacity(dark ? 0.20 : 0.13) }
    var accentGlow: Color { accent.opacity(dark ? 0.30 : 0.22) }

    var canvas: Color {
        dark ? Color(hex: "#151412") : Color(hex: "#F3F0E9")
    }
    var surface: Color {
        dark ? Color(hex: "#1C1B19") : Color(hex: "#FBFAF6")
    }
    var panel: Color {
        dark ? Color(hex: "#222120") : Color(hex: "#ECE8DF")
    }
    var panelDeep: Color {
        dark ? Color(hex: "#191817") : Color(hex: "#E5E0D5")
    }
    var ink: Color {
        dark ? Color(hex: "#F3EFE6") : Color(hex: "#211F1C")
    }
    var muted: Color {
        dark ? Color(hex: "#9B948A") : Color(hex: "#7A7469")
    }
    var hairline: Color { ink.opacity(dark ? 0.13 : 0.09) }
    var faint: Color { ink.opacity(dark ? 0.06 : 0.045) }
    var shadow: Color { Color.black.opacity(dark ? 0.55 : 0.14) }

    var serif: Font.Design { .serif }

    // MARK: Helpers

    static func rgba(from hex: String) -> (r: Double, g: Double, b: Double, a: Double) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count >= 6 else { return (0.85, 0.47, 0.34, 1) }
        var value: UInt64 = 0
        Scanner(string: String(s.prefix(8))).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        let a = s.count == 8 ? Double((value >> 24) & 0xFF) / 255 : 1
        return (r, g, b, a)
    }

    static func mix(_ hex: String, with other: String, amount: Double) -> String {
        let a = rgba(from: hex)
        let b = rgba(from: other)
        let t = min(max(amount, 0), 1)
        let r = a.r + (b.r - a.r) * t
        let g = a.g + (b.g - a.g) * t
        let bl = a.b + (b.b - a.b) * t
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(bl * 255))
    }
}

extension Color {
    init(hex: String) {
        let c = Theme.rgba(from: hex)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
}

extension NSColor {
    convenience init(hex: String) {
        let c = Theme.rgba(from: hex)
        self.init(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#D97757" }
        let r = Int((min(max(c.redComponent, 0), 1) * 255).rounded())
        let g = Int((min(max(c.greenComponent, 0), 1) * 255).rounded())
        let b = Int((min(max(c.blueComponent, 0), 1) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
