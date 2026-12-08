import Foundation
import Observation
import AppKit
import PantallasKit

/// The only object the views talk to. It owns UI state and calls the PantallasKit services; the app target
/// never touches the network directly.
@MainActor @Observable
final class AppModel {
    enum SidebarItem: Hashable { case all, floor(String), sources, scenes, devices, settings }
    /// The toolbar's view toggle: cards, table, or the floor plan canvas.
    enum ViewMode: Hashable { case grid, list, plan }

    struct SourceInfo: Identifiable, Hashable {
        let channel: Channel
        let name: String
        let colorIndex: Int
        let screenCount: Int
        var id: Channel { channel }
    }

    struct Section: Identifiable {
        let id: String
        let title: String
        let items: [ScreenItem]
    }

    let services: AppServices
    var settings = AppSettings()
    var catalog = Catalog()
    var devices: [Device] = []
    var location: NetworkLocation?
    var hasSearched = false
    var isLoading = false
    var foundCount = 0
    var sidebar: SidebarItem = .all
    var searchText = ""
    var viewMode: ViewMode = .grid
    var planFloorID: String?
    var selection: Set<IPv4Address> = []
    var inspectorHidden = false
    var operations: [IPv4Address: ScreenOperationState] = [:]
    var batchResults: [IPv4Address: ScreenOperationState] = [:]
    var toastVisible = false
    var undoBatch: SwitchBatch?
    var infoCache: [IPv4Address: DeviceInfo] = [:]
    var lastRefresh: Date?
    /// One-shot requests from the app menus (observed and cleared by SelectionBar / RootView).
    var showSourcePicker = false
    var requestReboot = false
    var focusSearch = false

    @ObservationIgnored private var anchor: IPv4Address?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var toastToken = 0
    @ObservationIgnored private var lastTarget: [IPv4Address: Channel] = [:]

    /// Floor plan canvas state (own file, `PlanModel.swift`).
    @ObservationIgnored lazy var plan = PlanModel(app: self)

    init(services: AppServices) { self.services = services }

    var isDemo: Bool { services.isDemo }

    // MARK: Lifecycle

    func start() async {
        if let saved = try? await services.settingsStore.load() { settings = saved }
        if let saved = try? await services.catalogStore.load() { catalog = saved }
        await services.store.update(seeds: settings.seeds, known: settings.knownDevices)
        await services.commands.setTimeout(.seconds(settings.timeoutSeconds))
        // First use waits for the user to press "Buscar pantallas"; afterwards it refreshes by itself.
        if !catalog.screens.isEmpty || CommandLine.arguments.contains("-autosearch") { await refresh() }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        foundCount = 0
        defer { isLoading = false; hasSearched = true }
        let services = self.services
        async let detected = services.locationDetector.detect()
        let snapshot = await services.store.refresh { [weak self] partial in
            Task { @MainActor in self?.apply(partial) }
        }
        apply(snapshot)
        location = await detected
        catalog.register(snapshot.devices)
        scheduleSave()
        lastRefresh = Date()
    }

    private func apply(_ snapshot: DeviceSnapshot) {
        devices = snapshot.devices
        foundCount = snapshot.devices.filter { $0.role == .rx && $0.reachability == .online }.count
        selection = selection.filter { ip in snapshot.devices.contains { $0.ip == ip } }
    }

    // MARK: Derived data

    private func status(for device: Device) -> ScreenStatus {
        switch operations[device.ip] {
        case .changing: return .changing
        case .rebooting: return .rebooting
        case .noResponse: return .noResponse
        case .failed: return .error
        default: break
        }
        if device.reachability == .unreachable { return .disconnected }
        if let state = device.state, state != "s_srv_on" { return .noSignal }
        return .online
    }

    private func item(for device: Device) -> ScreenItem {
        let record = catalog.screen(for: device)
        let source = device.channel.map { channel in
            catalog.source(for: channel) ?? SourceRecord(channel: channel, name: Defaults.sourceName(for: channel),
                                                         colorIndex: Defaults.sourceColorIndex(for: channel))
        }
        return ScreenItem(device: device, name: record?.name ?? Defaults.screenName(for: device.ip),
                          location: record?.location ?? "", floorID: record?.floorID,
                          source: source, status: status(for: device))
    }

    /// Every screen (RX), unfiltered.
    var allScreens: [ScreenItem] {
        devices.filter { $0.role == .rx }.sorted { $0.ip < $1.ip }.map(item(for:))
    }

    var floors: [Floor] { catalog.floors }
    func floor(id: String?) -> Floor? { id.flatMap { id in catalog.floors.first { $0.id == id } } }
    func count(in floor: Floor) -> Int { allScreens.filter { $0.floorID == floor.id }.count }

    // MARK: Floors (configurable)

    @discardableResult func addFloor(named name: String) -> Floor? {
        let floor = catalog.addFloor(name: name)
        if floor != nil { scheduleSave() }
        return floor
    }

    func renameFloor(_ id: String, to name: String) {
        if catalog.renameFloor(id: id, to: name) { scheduleSave() }
    }

    func removeFloor(_ id: String) {
        catalog.removeFloor(id: id)
        if sidebar == .floor(id) { sidebar = .all }
        if planFloorID == id { planFloorID = catalog.floors.first?.id }
        scheduleSave()
        removePlan(for: id)
    }

    /// Deleting a floor also drops its plan (failures are ignored: an orphan plan is harmless).
    private func removePlan(for floorID: String) {
        let store = services.planStore
        Task {
            guard var document = try? await store.load() else { return }
            document.removePlan(for: floorID)
            try? await store.save(document)
        }
    }

    /// Replaces names, colors and floors wholesale (data import / undo) and saves.
    func replaceCatalog(_ newCatalog: Catalog) {
        catalog = newCatalog
        if case .floor(let id) = sidebar, !catalog.floors.contains(where: { $0.id == id }) { sidebar = .all }
        if let id = planFloorID, !catalog.floors.contains(where: { $0.id == id }) { planFloorID = catalog.floors.first?.id }
        scheduleSave()
    }

    func moveFloor(from: Int, to: Int) {
        catalog.moveFloor(from: from, to: to)
        scheduleSave()
    }

    func assign(_ item: ScreenItem, toFloor id: String?) {
        catalog.update(item.device) { $0.floorID = id }
        scheduleSave()
    }

    /// Screens of the current sidebar item and search text, grouped by floor.
    var sections: [Section] {
        let filtered = allScreens.filter { $0.matches(searchText) }
        func section(_ floor: Floor?) -> Section? {
            let items = filtered.filter { $0.floorID == floor?.id }
            guard !items.isEmpty else { return nil }
            return Section(id: floor?.id ?? "none", title: floor?.name ?? "Sin piso", items: items)
        }
        switch sidebar {
        case .floor(let id): return [section(floor(id: id))].compactMap { $0 }
        default: return (catalog.floors.map { section($0) } + [section(nil)]).compactMap { $0 }
        }
    }

    var visibleScreens: [ScreenItem] { sections.flatMap(\.items) }

    var selectedScreens: [ScreenItem] { allScreens.filter { selection.contains($0.id) } }

    var sources: [SourceInfo] {
        let screens = allScreens
        let channels = Set(devices.filter { $0.role == .tx }.compactMap(\.channel)).union(catalog.sources.map(\.channel))
        return channels.sorted().map { channel in
            let record = catalog.source(for: channel)
            return SourceInfo(channel: channel, name: record?.name ?? Defaults.sourceName(for: channel),
                              colorIndex: record?.colorIndex ?? Defaults.sourceColorIndex(for: channel),
                              screenCount: screens.filter { $0.device.channel == channel }.count)
        }
    }

    var showsFirstUse: Bool { !hasSearched && !isLoading && devices.isEmpty && catalog.screens.isEmpty }
    var showsOffline: Bool { hasSearched && !isLoading && (location == .offline || devices.isEmpty) && allScreens.allSatisfy { $0.status == .disconnected } }

    // MARK: Selection

    func select(_ ip: IPv4Address, command: Bool, shift: Bool) {
        inspectorHidden = false
        if shift, let anchor, let a = visibleScreens.firstIndex(where: { $0.id == anchor }),
           let b = visibleScreens.firstIndex(where: { $0.id == ip }) {
            selection = Set(visibleScreens[min(a, b)...max(a, b)].map(\.id))
        } else if command {
            if selection.contains(ip) { selection.remove(ip) } else { selection.insert(ip) }
            anchor = ip
        } else {
            selection = selection == [ip] ? [] : [ip]
            anchor = ip
        }
    }

    func selectAll() { selection = Set(visibleScreens.map(\.id)) }
    func clearSelection() { selection = [] }

    // MARK: Editing (saved in config.json)

    func rename(_ item: ScreenItem, to name: String) {
        catalog.update(item.device) { $0.name = name }
        scheduleSave()
    }

    func setLocation(_ item: ScreenItem, to text: String) {
        catalog.update(item.device) { $0.location = text }
        scheduleSave()
    }

    /// Fuentes screen: name/color of a source (creates the record if the TX has none yet).
    func updateSource(channel: Channel, name: String? = nil, colorIndex: Int? = nil) {
        var record = catalog.source(for: channel) ?? SourceRecord(channel: channel, name: Defaults.sourceName(for: channel),
                                                                  colorIndex: Defaults.sourceColorIndex(for: channel))
        if let name { let clean = name.trimmingCharacters(in: .whitespacesAndNewlines); if !clean.isEmpty { record.name = clean } }
        if let colorIndex { record.colorIndex = colorIndex }
        if let index = catalog.sources.firstIndex(where: { $0.channel == channel }) { catalog.sources[index] = record } else { catalog.sources.append(record) }
        scheduleSave()
    }

    /// After a TX confirmed its new channel: update the device locally and move the catalog record.
    func retargetSource(from old: Channel, to new: Channel) {
        for index in devices.indices where devices[index].role == .tx && devices[index].channel == old { devices[index].channel = new }
        catalog.moveSource(from: old, to: new)
        scheduleSave()
    }

    /// Drag & drop: a source dropped on a screen applies to the whole selection when that screen is part of it.
    func dropSource(_ channel: Channel, on item: ScreenItem) {
        switchSource(to: channel, screens: selection.contains(item.id) ? selectedScreens : [item])
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let store = services.catalogStore
        let snapshot = catalog
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            try? await store.save(snapshot)
        }
    }

    // MARK: Operations

    func switchSource(to channel: Channel, screens: [ScreenItem]) {
        // Never send two writes to the same screen at once (a second batch would also steal the undo slot).
        let requests = screens.filter { operations[$0.id] != .changing }
            .map { ChannelSwitchRequest(host: $0.id, previous: $0.device.channel) }
        guard !requests.isEmpty else { return }
        for request in requests { lastTarget[request.host] = channel }
        batchResults = Dictionary(uniqueKeysWithValues: requests.map { ($0.host, ScreenOperationState.changing) })
        showToast()
        let switcher = services.switcher
        Task {
            let outcome = await switcher.switchChannel(requests, to: channel) { [weak self] host, state in
                Task { @MainActor in self?.record(host, state) }
            }
            undoBatch = outcome.batch
            finish(outcome.states, channel: channel)
        }
    }

    /// Makes ⌘Z revert a batch applied elsewhere (e.g. a scene). `states` feeds the toast.
    func registerUndo(_ batch: SwitchBatch, states: [IPv4Address: ScreenOperationState] = [:]) {
        undoBatch = batch
        guard !states.isEmpty else { return }
        batchResults = states
        showToast()
        scheduleToastDismiss()
    }

    func retry(_ item: ScreenItem) {
        guard let channel = lastTarget[item.id] else { return }
        operations[item.id] = nil
        switchSource(to: channel, screens: [item])
    }

    func undo() {
        guard let batch = undoBatch else { return }
        undoBatch = nil
        batchResults = Dictionary(uniqueKeysWithValues: batch.requests.filter { $0.previous != nil }.map { ($0.host, .changing) })
        showToast()
        let switcher = services.switcher
        Task {
            let states = await switcher.revert(batch) { [weak self] host, state in
                Task { @MainActor in self?.record(host, state) }
            }
            for request in batch.requests where states[request.host] == .changed {
                if let channel = request.previous { setChannel(channel, for: request.host) }
            }
            clearTransient(states)
            scheduleToastDismiss()
        }
    }

    func reboot(_ screens: [ScreenItem]) {
        let hosts = screens.map(\.id)
        let switcher = services.switcher
        let wait: Duration = isDemo ? .seconds(4) : .seconds(25)
        Task {
            let states = await switcher.reboot(hosts: hosts) { [weak self] host, state in
                Task { @MainActor in self?.operations[host] = state }
            }
            try? await Task.sleep(for: wait)
            for (host, state) in states where state == .rebooting { operations[host] = nil }
            await refresh()
        }
    }

    private func record(_ host: IPv4Address, _ state: ScreenOperationState) {
        operations[host] = state
        batchResults[host] = state
    }

    private func finish(_ states: [IPv4Address: ScreenOperationState], channel: Channel) {
        for (host, state) in states where state == .changed { setChannel(channel, for: host) }
        clearTransient(states)
        scheduleToastDismiss()
    }

    private func setChannel(_ channel: Channel, for host: IPv4Address) {
        if let index = devices.firstIndex(where: { $0.ip == host }) { devices[index].channel = channel }
    }

    /// "Cambiada" is only a flash: the card goes back to "En línea" after a moment. Failures stay until retried.
    private func clearTransient(_ states: [IPv4Address: ScreenOperationState]) {
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            for (host, state) in states where state == .changed && operations[host] == .changed { operations[host] = nil }
        }
    }

    // MARK: Toast

    var toastInProgress: Bool { batchResults.values.contains(.changing) }

    var toastText: String {
        func count(_ state: ScreenOperationState) -> Int { batchResults.values.filter { $0 == state }.count }
        let changed = count(.changed), running = count(.changing), silent = count(.noResponse), failed = count(.failed)
        var parts: [String] = []
        if changed > 0 { parts.append("\(changed) \(changed == 1 ? "cambiada" : "cambiadas")") }
        if running > 0 { parts.append("\(running) en curso") }
        if silent > 0 { parts.append("\(silent) \(silent == 1 ? "no respondió" : "no respondieron")") }
        if failed > 0 { parts.append("\(failed) con error") }
        return parts.joined(separator: " · ")
    }

    private func showToast() {
        toastToken += 1
        toastVisible = true
    }

    private func scheduleToastDismiss() {
        toastToken += 1
        let token = toastToken
        Task {
            try? await Task.sleep(for: .seconds(8))
            if token == toastToken, !toastInProgress { toastVisible = false }
        }
    }

    func dismissToast() { toastVisible = false }

    // MARK: Inspector data

    func loadInfo(for item: ScreenItem) async {
        guard infoCache[item.id] == nil, item.device.reachability == .online else { return }
        if let info = try? await services.commands.deviceInfo(host: item.id) { infoCache[item.id] = info }
    }

    func diagnostic(for item: ScreenItem) -> String {
        let info = infoCache[item.id]
        var lines = ["\(item.name) · \(item.location.isEmpty ? "sin ubicación" : item.location)",
                     "Estado: \(item.status.label)", "Fuente: \(item.source?.name ?? "—")", "IP: \(item.device.ip)",
                     "MAC: \(item.device.displayMAC ?? "—")"]
        if let info {
            lines += ["Firmware: \(info.firmware ?? "—")", "Canal: \(info.channel?.rawValue ?? "—")",
                      "Máscara: \(info.netmask ?? "—")", "Gateway: \(info.gateway ?? "—")",
                      "Enlace: \(info.linkMode ?? "—")", "MTU: \(info.jumboMTU ?? "—")"]
        }
        return lines.joined(separator: "\n")
    }

    func copyDiagnostic(for item: ScreenItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diagnostic(for: item), forType: .string)
    }
}
