import AppKit
import SwiftUI

extension ShapeStyle where Self == Color {
    static var brand: Color { Palette.brand }
    static var brandSoft: Color { Palette.brandSoft }
    static var canvas: Color { Palette.canvas }
    static var panel: Color { Palette.panel }
    static var safe: Color { Palette.safe }
    static var caution: Color { Palette.caution }
    static var critical: Color { Palette.critical }
}

extension Font {
    static let technical = Font.caption.monospaced()
}

extension View {
    func prominent() -> some View {
        buttonStyle(.borderedProminent).tint(.brand)
    }

    func card(cornerRadius: CGFloat = 10) -> some View {
        background(.panel, in: .rect(cornerRadius: cornerRadius))
            .overlay { RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.separator.opacity(0.6)) }
    }
}

private enum Palette {
    static let brand = adaptive(light: 0x6D28D9, dark: 0x8B5CF6)
    static let brandSoft = adaptive(light: 0x7C3AED, dark: 0xA78BFA)
    static let canvas = adaptive(light: 0xF8FAFC, dark: 0x0B0D14)
    static let panel = adaptive(light: 0xFFFFFF, dark: 0x131620)
    static let safe = adaptive(light: 0x047857, dark: 0x10B981)
    static let caution = adaptive(light: 0xB45309, dark: 0xF59E0B)
    static let critical = adaptive(light: 0xDC2626, dark: 0xEF4444)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        let (light, dark) = (color(light), color(dark))
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    private static func color(_ value: UInt32) -> NSColor {
        func component(_ shift: UInt32) -> CGFloat { CGFloat(value >> shift & 0xFF) / 255 }
        return NSColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: 1)
    }
}
