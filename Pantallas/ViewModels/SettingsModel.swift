import Foundation
import Observation
import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import PantallasKit

extension Notification.Name {
    /// Posted after a data import (or its undo) replaced the scenes file: models that keep scenes in memory reload.
    static let pantallasDataImported = Notification.Name("com.naranjo.pantallas.dataImported")
}

/// State of the Settings window and of the floor editor. Edits `AppModel.settings` and applies the side effects
/// (device store, command timeout, login item, debounced save). The views never touch the network.
@MainActor @Observable
final class SettingsModel {
    enum Tab: Hashable { case general, network, data }

    struct Message: Equatable {
        enum Kind { case success, error }
        var kind: Kind
        var text: String
    }

    /// What the floor sheet is doing.
    enum FloorEdit: Identifiable {
        case new
        case rename(Floor)
        var id: String { switch self { case .new: "new"; case .rename(let floor): "rename-\(floor.id)" } }
    }

    let app: AppModel
    var selectedTab: Tab = .general
    var loginError: String?
    var dataMessage: Message?
    var floorEdit: FloorEdit?
    var floorPendingDelete: Floor?
    @ObservationIgnored private var previousData: (catalog: Catalog, scenes: SceneBook)?
    private(set) var canUndoImport = false

    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(app: AppModel) { self.app = app }

    var settings: AppSettings { app.settings }

    func open(_ tab: Tab, using openSettings: OpenSettingsAction) {
        selectedTab = tab
        openSettings()
    }

    // MARK: Settings

    /// Applies `change`, runs the side effects of whatever changed, and saves (debounced).
    func update(_ change: (inout AppSettings) -> Void) {
        let old = app.settings
        var new = old
        change(&new)
        guard new != old else { return }
        app.settings = new
        let services = app.services
        if new.seeds != old.seeds || new.knownDevices != old.knownDevices {
            Task { await services.store.update(seeds: new.seeds, known: new.knownDevices) }
        }
        if new.timeoutSeconds != old.timeoutSeconds {
            Task { await services.commands.setTimeout(.seconds(new.timeoutSeconds)) }
        }
        scheduleSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let store = app.services.settingsStore
        let snapshot = app.settings
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            try? await store.save(snapshot)
        }
    }

    // MARK: Login item

    /// Reflects the real state of the login item (the user can change it in System Settings).
    func syncLoginItem() {
        let enabled = SMAppService.mainApp.status == .enabled
        if enabled != app.settings.launchAtLogin { update { $0.launchAtLogin = enabled } }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            update { $0.launchAtLogin = enabled }
        } catch {
            loginError = "No se pudo cambiar la apertura al iniciar sesión. Revisa Ajustes del Sistema › General › Ítems de inicio."
            update { $0.launchAtLogin = SMAppService.mainApp.status == .enabled }
        }
    }

    // MARK: Network

    /// Returns an error message, or nil when the seeds were valid and applied. Invalid text keeps the old value.
    func applySeeds(text: String) -> String? {
        switch SeedParser.parse(text) {
        case .success(let seeds):
            update { $0.seeds = seeds }
            return nil
        case .failure(.empty):
            update { $0.seeds = [] }
            return nil
        case .failure(.invalid(let bad)):
            return "Dirección no válida: \(bad.joined(separator: ", ")). Usa el formato 10.0.0.53."
        }
    }

    /// Empty text clears the value. Returns an error message, or nil when applied.
    func applyOfficeNetwork(text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespaces)
        let subnet = Subnet(clean)
        guard clean.isEmpty || subnet != nil else { return "Red no válida. Usa el formato 10.0.0.0/24." }
        update { $0.officeNetwork = subnet }
        return nil
    }

    func applyOfficeGateway(text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespaces)
        let gateway = IPv4Address(clean)
        guard clean.isEmpty || gateway != nil else { return "Dirección IP no válida." }
        update { $0.officeGateway = gateway }
        return nil
    }

    func revealConfigFile() {
        let url = app.services.configURL
        let exists = FileManager.default.fileExists(atPath: url.path)
        NSWorkspace.shared.activateFileViewerSelecting([exists ? url : app.services.directory])
    }

    /// Returns an error message, or nil when added.
    func addKnownDevice(ip text: String, role: DeviceRole) -> String? {
        guard let ip = IPv4Address(text.trimmingCharacters(in: .whitespaces)) else { return "Dirección IP no válida." }
        guard !app.settings.knownDevices.contains(where: { $0.ip == ip }) else { return "Ese equipo ya está en la lista." }
        update { $0.knownDevices.append(KnownDevice(ip: ip, role: role)) }
        return nil
    }

    func removeKnownDevice(_ device: KnownDevice) {
        update { $0.knownDevices.removeAll { $0 == device } }
    }

    /// "Pantalla 11" style name from the catalog, else the default "RX .0.39".
    func displayName(for device: KnownDevice) -> String {
        if device.role == .rx, let record = app.catalog.screens.first(where: { $0.lastIP == device.ip }) { return record.name }
        return "\(device.role == .tx ? "TX" : "RX") .\(device.ip.lastTwoOctets)"
    }

    // MARK: Floors

    /// Adds or renames; returns an error message or nil on success.
    func commitFloor(_ edit: FloorEdit, name: String) -> String? {
        switch edit {
        case .new:
            return app.addFloor(named: name) == nil ? Self.floorNameProblem(name) : nil
        case .rename(let floor):
            let before = app.floors.first { $0.id == floor.id }?.name
            app.renameFloor(floor.id, to: name)
            let after = app.floors.first { $0.id == floor.id }?.name
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return after == clean || before == clean ? nil : Self.floorNameProblem(name)
        }
    }

    private static func floorNameProblem(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "El nombre no puede estar vacío." : "Ya existe un piso con ese nombre."
    }

    func confirmDeleteFloor() {
        if let floor = floorPendingDelete { app.removeFloor(floor.id) }
        floorPendingDelete = nil
    }

    // MARK: Data export / import

    static let exportFileName = "pantallas-oficina.json"

    private func currentScenes() async -> SceneBook {
        (try? await app.services.sceneStore.load()) ?? SceneBook()
    }

    func exportData() async {
        dataMessage = nil
        let panel = NSSavePanel()
        panel.title = "Exportar nombres y escenas"
        panel.nameFieldStringValue = Self.exportFileName
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let now = Date()
            let data = try DataExporter.encode(catalog: app.catalog, scenes: await currentScenes(), date: now)
            try data.write(to: url, options: .atomic)
            update { $0.lastExportDate = now; $0.lastExportName = url.lastPathComponent }
            dataMessage = Message(kind: .success, text: "Se guardó \(url.lastPathComponent).")
        } catch {
            dataMessage = Message(kind: .error, text: "No se pudo guardar el archivo: \(error.localizedDescription)")
        }
    }

    /// Reads and validates a file chosen by the user. Returns nil (and sets `dataMessage`) when it is not usable.
    func chooseImportFile() -> DataBundle? {
        dataMessage = nil
        let panel = NSOpenPanel()
        panel.title = "Importar nombres y escenas"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            return try DataExporter.decode(Data(contentsOf: url))
        } catch {
            dataMessage = Message(kind: .error, text: error.localizedDescription)
            return nil
        }
    }

    /// Replaces the current names/scenes with `bundle`, keeping the previous ones for `undoImport()`.
    func applyImport(_ bundle: DataBundle) async {
        previousData = (app.catalog, await currentScenes())
        canUndoImport = true
        await replaceData(catalog: bundle.catalog, scenes: bundle.scenes)
        dataMessage = Message(kind: .success, text: "Importación lista.")
    }

    func undoImport() async {
        guard let previous = previousData else { return }
        previousData = nil
        canUndoImport = false
        await replaceData(catalog: previous.catalog, scenes: previous.scenes)
        dataMessage = Message(kind: .success, text: "Se restauraron los nombres y escenas anteriores.")
    }

    private func replaceData(catalog: Catalog, scenes: SceneBook) async {
        app.replaceCatalog(catalog)
        try? await app.services.sceneStore.save(scenes)
        NotificationCenter.default.post(name: .pantallasDataImported, object: nil)
    }

    /// "Último respaldo: hoy a las 9:42 · pantallas-oficina.json"
    var lastBackupText: String {
        guard let date = app.settings.lastExportDate else { return "Aún no has exportado un respaldo." }
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "es_MX")))
        let day: String
        if Calendar.current.isDateInToday(date) { day = "hoy" }
        else if Calendar.current.isDateInYesterday(date) { day = "ayer" }
        else { day = date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Locale(identifier: "es_MX"))) }
        let name = app.settings.lastExportName.map { " · \($0)" } ?? ""
        return "Último respaldo: \(day) a las \(time)\(name)"
    }
}
