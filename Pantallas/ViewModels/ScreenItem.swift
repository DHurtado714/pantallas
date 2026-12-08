import Foundation
import PantallasKit

enum ScreenStatus: Equatable {
    case online, noSignal, disconnected, rebooting, changing, error, noResponse

    var label: String {
        switch self {
        case .online: "En línea"
        case .noSignal: "Sin señal"
        case .disconnected: "Desconectada"
        case .rebooting: "Reiniciando"
        case .changing: "Cambiando…"
        case .error: "Error"
        case .noResponse: "No respondió"
        }
    }

    var isBusy: Bool { self == .rebooting || self == .changing }
}

/// A screen (RX) as the views see it: device + user-edited catalog data + current operation.
struct ScreenItem: Identifiable, Hashable {
    let device: Device
    let name: String
    let location: String
    let floorID: String?
    let source: SourceRecord?
    let status: ScreenStatus

    var id: IPv4Address { device.ip }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return [name, location, source?.name ?? "", device.ip.description]
            .contains { $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
