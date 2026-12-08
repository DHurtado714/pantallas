import SwiftUI
import PantallasKit

/// "En la oficina" / "Por VPN" / "Sin conexión" (or "Demostración" when running with simulated devices).
struct ConnectionPill: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Conexión: \(label)")
    }

    private var label: String {
        if model.isDemo { return "Demostración" }
        switch model.location {
        case .office: return "En la oficina"
        case .vpn: return "Por VPN"
        case .offline: return "Sin conexión"
        case nil: return "Buscando…"
        }
    }

    private var color: Color {
        if model.isDemo { return .blue }
        switch model.location {
        case .office: return .green
        case .vpn: return .orange
        case .offline: return .red
        case nil: return .gray
        }
    }
}
