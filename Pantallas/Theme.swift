import SwiftUI
import AppKit

/// Design tokens (light / dark), documented in DESIGN.md. System colors are used where the design matches them.
enum Theme {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    static let content = dynamic(0xFFFFFF, 0x2B2B2B)
    static let separator = Color.primary.opacity(0.10)
    static let control = Color.primary.opacity(0.06)
    static let control2 = Color.primary.opacity(0.09)
    static let thumbDark = dynamic(0x1C1C1E, 0x111113)
    static let thumbOff = dynamic(0xE5E5EA, 0x3A3A3C)

    /// src1...src3 of the design; index comes from `SourceRecord.colorIndex`.
    static func source(_ index: Int) -> Color {
        switch index {
        case 1: dynamic(0x5856D6, 0x5E5CE6)
        case 2: dynamic(0x30B0C7, 0x40C8E0)
        default: dynamic(0xFF9F0A, 0xFFB340)
        }
    }

    static func sourceGradient(_ index: Int) -> LinearGradient {
        let base = source(index)
        return LinearGradient(colors: [base, base.mix(with: .black, by: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

func pluralScreens(_ count: Int) -> String { count == 1 ? "1 pantalla" : "\(count) pantallas" }
