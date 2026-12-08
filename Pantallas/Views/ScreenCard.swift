import SwiftUI
import PantallasKit

struct ScreenCard: View {
    let item: ScreenItem
    let selected: Bool
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                Text(item.location.isEmpty ? "Sin ubicación" : item.location)
                    .font(.system(size: 12)).foregroundStyle(item.location.isEmpty ? .tertiary : .secondary).lineLimit(1)
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 8) {
                SourceChip(source: item.source)
                StatusLabel(status: item.status)
            }
            .padding(.horizontal, 4)
            if item.status == .noResponse { errorRow }
        }
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 12, trailing: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.content, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Color.accentColor : Theme.separator,
                                                                  lineWidth: selected ? 2 : 1))
        .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name), \(item.location.isEmpty ? "sin ubicación" : item.location), \(item.status.label)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var thumbnail: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 10).fill(thumbFill)
            Image(systemName: thumbSymbol)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(thumbIconColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            badge.padding(8)
        }
        .frame(height: 115)
    }

    private var thumbFill: AnyShapeStyle {
        switch item.status {
        case .noSignal: AnyShapeStyle(Theme.thumbDark)
        case .disconnected, .rebooting: AnyShapeStyle(Theme.thumbOff)
        default: AnyShapeStyle(Theme.sourceGradient(item.source?.colorIndex ?? 1))
        }
    }

    private var thumbSymbol: String {
        switch item.status {
        case .disconnected: "wifi.slash"
        case .rebooting: "arrow.triangle.2.circlepath"
        default: "tv"
        }
    }

    private var thumbIconColor: Color {
        switch item.status {
        case .noSignal: .orange
        case .disconnected, .rebooting: .secondary
        default: .white.opacity(0.9)
        }
    }

    @ViewBuilder private var badge: some View {
        if selected {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24).background(Color.accentColor, in: Circle())
        } else if item.status == .changing {
            ProgressView().controlSize(.small).frame(width: 24, height: 24).background(.white.opacity(0.95), in: Circle())
        } else if item.status == .error {
            Image(systemName: "exclamationmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24).background(.red, in: Circle())
        }
    }

    private var errorRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.red)
            Text("No respondió").font(.system(size: 11, weight: .medium)).foregroundStyle(.red)
            Spacer(minLength: 0)
            Button("Reintentar", action: onRetry)
                .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct SourceChip: View {
    let source: SourceRecord?

    var body: some View {
        let color = Theme.source(source?.colorIndex ?? 3)
        HStack(spacing: 6) {
            Circle().fill(source == nil ? Color.gray : color).frame(width: 8, height: 8)
            Text(source?.name ?? "Sin fuente").font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
        .padding(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 10))
        .background((source == nil ? Color.gray : color).opacity(0.14), in: Capsule())
    }
}

struct StatusLabel: View {
    let status: ScreenStatus

    var body: some View {
        HStack(spacing: 6) {
            if status.isBusy {
                ProgressView().controlSize(.mini)
            } else {
                Circle().fill(color).frame(width: 8, height: 8)
            }
            Text(status.label).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private var color: Color {
        switch status {
        case .online: .green
        case .noSignal: .orange
        case .error, .noResponse: .red
        default: .gray
        }
    }
}
