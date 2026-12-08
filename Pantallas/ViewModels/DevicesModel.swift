import Foundation
import Observation
import AppKit
import PantallasKit

enum DeviceFilter: String, CaseIterable, Identifiable {
    case all, sources, screens, online, offline
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "Todos"
        case .sources: "Fuentes (TX)"
        case .screens: "Pantallas (RX)"
        case .online: "En línea"
        case .offline: "Sin conexión"
        }
    }
}

/// One row of the Equipos table. Sort keys are plain comparable values.
struct DeviceRow: Identifiable, Hashable {
    let device: Device
    let role: String
    let name: String
    let mac: String
    let channel: String
    let status: String
    let firmware: String
    let netmask: String
    let gateway: String
    var id: IPv4Address { device.ip }
    var ip: IPv4Address { device.ip }
    var isOnline: Bool { device.reachability == .online }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return [name, device.ip.description, mac, channel]
            .contains { $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// Phases of the "Configurar red" flow. Only `.confirming` -> `apply()` reaches the device.
enum NetworkConfigStep: Equatable {
    case editing, confirming, applying
}

/// State of the Equipos screen: filter, selection, the network sheet and the backup run. Talks to
/// `PantallasKit` through `AppModel.services` only.
@MainActor @Observable
final class DevicesModel {
    var filter: DeviceFilter = .all
    var selection: Set<IPv4Address> = []

    // Network configuration sheet
    var configTarget: DeviceRow?
    var step: NetworkConfigStep = .editing
    var ipText = ""
    var maskText = ""
    var gatewayText = ""
    var configError: String?
    /// Copied from the settings when the sheet opens, for the validation warnings.
    private var officeNetwork: Subnet?
    private var officeGateway: IPv4Address?
    @ObservationIgnored private var inFlightInfo: Set<IPv4Address> = []

    // Backup
    enum BackupState { case idle, running(done: Int, total: Int, current: String), finished(BackupSummary), failed(String) }
    var backup: BackupState = .idle
    var showsBackup = false

    // MARK: Rows

    func rows(app: AppModel) -> [DeviceRow] {
        app.devices.map { row(for: $0, app: app) }.filter { include($0) }
    }

    private func include(_ row: DeviceRow) -> Bool {
        switch filter {
        case .all: true
        case .sources: row.device.role == .tx
        case .screens: row.device.role == .rx
        case .online: row.isOnline
        case .offline: !row.isOnline
        }
    }

    func row(for device: Device, app: AppModel) -> DeviceRow {
        let info = app.infoCache[device.ip]
        let name: String
        if device.role == .tx {
            name = device.channel.map { channel in
                app.catalog.source(for: channel)?.name ?? Defaults.sourceName(for: channel)
            } ?? "Fuente .\(device.ip.lastTwoOctets)"
        } else {
            let record = app.catalog.screen(for: device)
            let base = record?.name ?? Defaults.screenName(for: device.ip)
            name = (record?.location.isEmpty ?? true) ? base : "\(base) · \(record!.location)"
        }
        let channel = device.channel?.rawValue ?? info?.channel?.rawValue ?? "—"
        return DeviceRow(device: device, role: device.role == .tx ? "TX" : "RX", name: name,
                         mac: device.displayMAC ?? info?.mac ?? "—", channel: channel,
                         status: status(for: device, app: app),
                         firmware: info?.firmware ?? "—", netmask: info?.netmask ?? "—", gateway: info?.gateway ?? "—")
    }

    private func status(for device: Device, app: AppModel) -> String {
        if app.operations[device.ip] == .rebooting { return "Reiniciando" }
        if device.reachability == .unreachable { return "Sin conexión" }
        if let state = device.state, state != "s_srv_on" { return "Sin señal" }
        return "En línea"
    }

    /// The single online device that "Configurar red…" would act on.
    func configurable(app: AppModel) -> DeviceRow? {
        guard selection.count == 1, let ip = selection.first, let device = app.devices.first(where: { $0.ip == ip }),
              device.reachability == .online, app.operations[ip] != .rebooting else { return nil }
        return row(for: device, app: app)
    }

    // MARK: Lazy info

    func loadInfo(for device: Device, app: AppModel) async {
        let ip = device.ip
        guard device.reachability == .online, app.infoCache[ip] == nil, !inFlightInfo.contains(ip) else { return }
        inFlightInfo.insert(ip)
        defer { inFlightInfo.remove(ip) }
        if let info = try? await app.services.commands.deviceInfo(host: ip) { app.infoCache[ip] = info }
    }

    // MARK: Network configuration

    func beginConfigure(_ row: DeviceRow, app: AppModel) {
        let info = app.infoCache[row.ip]
        ipText = row.ip.description
        maskText = info?.netmask ?? ""
        gatewayText = info?.gateway ?? ""
        officeNetwork = app.settings.officeNetwork
        officeGateway = app.settings.officeGateway
        configError = nil
        step = .editing
        configTarget = row
    }

    var validation: NetworkSettingsValidator.Result {
        NetworkSettingsValidator.validate(ip: ipText, netmask: maskText, gateway: gatewayText,
                                          office: officeNetwork, usualGateway: officeGateway)
    }

    /// Valid and different from what the device has now.
    func canApply(app: AppModel) -> Bool {
        guard let target = configTarget, let settings = validation.settings, validation.isValid else { return false }
        let info = app.infoCache[target.ip]
        return !(settings.ip == target.ip && settings.netmask.description == info?.netmask
                 && settings.gateway.description == info?.gateway)
    }

    func requestConfirmation(app: AppModel) {
        guard canApply(app: app) else { return }
        step = .confirming
    }

    func cancelConfigure() {
        guard step != .applying else { return }
        configTarget = nil
        step = .editing
    }

    /// Called by the "Aplicar y reiniciar" button of the confirmation dialog. The step changes synchronously, before the
    /// dialog's own dismissal can reset it, and `apply` only runs after the user really confirmed.
    func confirmApply(app: AppModel) {
        guard step == .confirming, validation.isValid else { return }
        step = .applying
        Task { await apply(app: app) }
    }

    private func apply(app: AppModel) async {
        guard step == .applying, let target = configTarget, let settings = validation.settings, validation.isValid else { return }
        configError = nil
        let commands = app.services.commands
        do {
            try await commands.configureNetwork(host: target.ip, settings: settings, confirmed: true)
        } catch {
            configError = "No se pudo aplicar la configuración: \(describe(error))"
            step = .editing
            return
        }
        configTarget = nil
        step = .editing
        markRebooting(target.ip, app: app)
    }

    private func markRebooting(_ ip: IPv4Address, app: AppModel) {
        app.operations[ip] = .rebooting
        let wait: Duration = app.isDemo ? .seconds(30) : .seconds(60)
        Task { [weak app] in
            try? await Task.sleep(for: wait)
            guard let app else { return }
            app.operations[ip] = nil
            app.infoCache[ip] = nil
            await app.refresh()
        }
    }

    private func describe(_ error: Error) -> String {
        switch error as? PantallasError {
        case .connectionFailed(_, let reason): return reason
        case .noLoginPrompt: return "el equipo no respondió."
        case .confirmationRequired: return "falta la confirmación."
        default: return error.localizedDescription
        }
    }

    // MARK: Backup

    var isBackingUp: Bool { if case .running = backup { true } else { false } }

    func startBackup(app: AppModel) {
        guard !isBackingUp else { return }
        let devices = app.devices.sorted { $0.ip < $1.ip }
        let services = app.services
        backup = .running(done: 0, total: devices.count, current: "")
        showsBackup = true
        Task {
            // Progress callbacks are @Sendable and not isolated: hop to the main actor.
            let hop: @Sendable (BackupProgress) -> Void = { [weak self] progress in
                Task { @MainActor in
                    guard let self, self.isBackingUp else { return }
                    let done = if case .finished = progress.phase { progress.index } else { progress.index - 1 }
                    self.backup = .running(done: done, total: progress.total, current: progress.ip.description)
                }
            }
            do {
                let summary = try await services.backup.backupAll(
                    devices: devices, baseDirectory: services.directory.appendingPathComponent("Respaldos", isDirectory: true),
                    now: Date(), onProgress: hop)
                backup = .finished(summary)
            } catch {
                backup = .failed(error.localizedDescription)
            }
        }
    }

    func revealBackup(_ summary: BackupSummary) {
        NSWorkspace.shared.activateFileViewerSelecting([summary.folder])
    }
}
