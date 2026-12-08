import Foundation
import Observation
import CoreTransferable
import UniformTypeIdentifiers
import PantallasKit

/// Payload carried by a dragged source. Only the channel travels; the drop target looks the rest up.
struct SourceDrag: Codable, Hashable, Transferable {
    let channel: Channel

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .pantallasSource)
    }
}

extension UTType {
    /// Declared in `project.yml` (UTExportedTypeDeclarations).
    static let pantallasSource = UTType(exportedAs: "com.naranjo.pantallas.source", conformingTo: .data)
}

/// State and actions of the Fuentes screen. Writes go through `CommandService` via `AppModel.services`.
@MainActor @Observable
final class SourcesModel {
    enum Operation: Equatable {
        case rebooting
        case failed(String)
        case channelChanging
        case channelMessage(String)
    }

    var operations: [Channel: Operation] = [:]

    /// The TX device that owns `channel`, if it was found.
    func transmitter(for channel: Channel, in model: AppModel) -> Device? {
        model.devices.first { $0.role == .tx && $0.channel == channel }
    }

    func isOnline(_ channel: Channel, in model: AppModel) -> Bool {
        transmitter(for: channel, in: model)?.reachability == .online
    }

    /// Reboots the source. `confirmed` must only be true after the user accepted the dialog.
    func reboot(_ channel: Channel, in model: AppModel, confirmed: Bool) {
        guard confirmed, let host = transmitter(for: channel, in: model)?.ip, operations[channel] != .rebooting else { return }
        operations[channel] = .rebooting
        let commands = model.services.commands
        let wait: Duration = model.isDemo ? .seconds(3) : .seconds(25)
        Task {
            do {
                try await commands.rebootSource(host: host, confirmed: confirmed)
                try? await Task.sleep(for: wait)
                operations[channel] = nil
                await model.refresh()
            } catch {
                operations[channel] = .failed("No respondió. Revisa que la fuente esté encendida y conectada.")
            }
        }
    }

    /// Changes the channel of the TX itself. The caller already asked for confirmation.
    func changeChannel(_ old: Channel, to new: Channel, in model: AppModel) {
        guard let host = transmitter(for: old, in: model)?.ip else {
            operations[old] = .channelMessage("No se encontró la fuente en la red.")
            return
        }
        if model.sources.contains(where: { $0.channel == new }) {
            operations[old] = .channelMessage("Ya existe una fuente con el canal \(new).")
            return
        }
        operations[old] = .channelChanging
        let commands = model.services.commands
        Task {
            do {
                switch try await commands.changeChannel(host: host, to: new) {
                case .confirmed:
                    operations[old] = nil
                    model.retargetSource(from: old, to: new)
                case .mismatch(_, let actual):
                    let shown = actual.map { "Canal \($0)" } ?? "sin lectura"
                    operations[old] = .channelMessage("La fuente no confirmó el cambio (quedó en \(shown)).")
                }
            } catch {
                operations[old] = .channelMessage("La fuente no respondió. El canal pudo no cambiar.")
            }
        }
    }

    func dismissMessage(_ channel: Channel) {
        switch operations[channel] {
        case .failed, .channelMessage: operations[channel] = nil
        default: break
        }
    }
}
