import SwiftUI
import AppKit
import PantallasKit

/// Colors of the plan canvas (design tokens `plane`, `grid`, `grid-major`).
enum PlanStyle {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    static let plane = dynamic(0xF2F2F7, 0x1C1C1E)
    static let grid = Color.primary.opacity(0.06)
    static let gridMajor = Color.primary.opacity(0.11)

    /// Deterministic tint per area, from its id.
    static func areaTint(_ id: String) -> Color {
        let palette: [Color] = [.accentColor, Theme.source(1), Theme.source(2), Theme.source(3), .green, .pink]
        let hash = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[hash % palette.count]
    }
}

/// A TV on the plan: 96x72 pt, colored by the source it shows (design component "Pantalla en plano").
struct PlanTile: View {
    let item: ScreenItem
    let selected: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10).fill(fill)
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(iconColor)
                Spacer(minLength: 0)
                Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                HStack(spacing: 4) {
                    Circle().fill(dot).frame(width: 6, height: 6)
                    Text(item.status.label).font(.system(size: 9)).lineLimit(1)
                }
            }
            .padding(8)
            .foregroundStyle(textColor)
            .frame(width: PlanGeometry.tvWidth, height: PlanGeometry.tvHeight, alignment: .topLeading)
            badge.frame(width: PlanGeometry.tvWidth, height: PlanGeometry.tvHeight, alignment: .topTrailing).padding(5)
        }
        .frame(width: PlanGeometry.tvWidth, height: PlanGeometry.tvHeight)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3))
        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(item.status.label), fuente \(item.source?.name ?? "sin fuente")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var fill: AnyShapeStyle {
        switch item.status {
        case .noSignal: AnyShapeStyle(Theme.thumbDark)
        case .disconnected, .rebooting: AnyShapeStyle(Theme.thumbOff)
        default: AnyShapeStyle(Theme.sourceGradient(item.source?.colorIndex ?? 1))
        }
    }

    private var symbol: String {
        switch item.status {
        case .disconnected: "wifi.slash"
        case .rebooting: "arrow.triangle.2.circlepath"
        default: "tv"
        }
    }

    private var iconColor: Color {
        switch item.status {
        case .noSignal: .orange
        case .disconnected, .rebooting: .secondary
        default: .white.opacity(0.9)
        }
    }

    private var textColor: Color {
        switch item.status {
        case .disconnected, .rebooting: .primary
        default: .white
        }
    }

    private var dot: Color {
        switch item.status {
        case .online: .green
        case .noSignal: .orange
        case .disconnected, .error, .noResponse: .red
        case .rebooting, .changing: .gray
        }
    }

    @ViewBuilder private var badge: some View {
        if selected {
            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18).background(Color.accentColor, in: Circle())
        } else if item.status == .changing {
            ProgressView().controlSize(.mini).frame(width: 18, height: 18).background(.white.opacity(0.95), in: Circle())
        } else if item.status == .error || item.status == .noResponse {
            Image(systemName: "exclamationmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18).background(Color.red, in: Circle())
        }
    }
}

/// The 24 pt grid (design tokens `grid` / `grid-major`; major every 4 cells).
struct PlanGrid: View {
    var body: some View {
        Canvas { context, size in
            let cell = PlanGeometry.cellSize
            var minor = Path(), major = Path()
            for i in 0...Int(size.width / cell) {
                let x = Double(i) * cell
                if i % 4 == 0 { major.move(to: CGPoint(x: x, y: 0)); major.addLine(to: CGPoint(x: x, y: size.height)) }
                else { minor.move(to: CGPoint(x: x, y: 0)); minor.addLine(to: CGPoint(x: x, y: size.height)) }
            }
            for j in 0...Int(size.height / cell) {
                let y = Double(j) * cell
                if j % 4 == 0 { major.move(to: CGPoint(x: 0, y: y)); major.addLine(to: CGPoint(x: size.width, y: y)) }
                else { minor.move(to: CGPoint(x: 0, y: y)); minor.addLine(to: CGPoint(x: size.width, y: y)) }
            }
            context.stroke(minor, with: .color(PlanStyle.grid), lineWidth: 0.5)
            context.stroke(major, with: .color(PlanStyle.gridMajor), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
