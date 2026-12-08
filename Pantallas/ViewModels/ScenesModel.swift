import Foundation
import Observation
import PantallasKit

/// State of the Escenas screen, the menu bar panel and the Escenas menu. Talks only to `AppModel` and the kit.
@MainActor @Observable
final class ScenesModel {
    enum NamePrompt: Equatable { case create, rename(String) }

    /// One row of the result table.
    struct Row: Identifiable {
        let key: String
        let name: String
        let location: String
        let source: SourceRecord
        let state: ScreenOperationState?
        var id: String { key }
    }

    struct FloorGroup: Identifiable {
        let id: String
        let title: String
        let rows: [Row]
    }

    let app: AppModel
    var book = SceneBook()
    var selectedID: String?
    var result: SceneResult?
    var resultSceneID: String?
    var progress: [IPv4Address: ScreenOperationState] = [:]
    var applyingID: String?
    var namePrompt: NamePrompt?
    var nameText = ""

    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var observer: Task<Void, Never>?

    init(app: AppModel) { self.app = app }

    // MARK: Loading and saving

    func load() async {
        guard !loaded else { return }
        loaded = true
        if let saved = try? await app.services.sceneStore.load() { book = saved }
        if selectedID == nil { selectedID = book.scenes.first?.id }
        // Data import (Ajustes › Datos) and its undo rewrite scenes.json; declared by name so it works before the merge.
        observer = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .pantallasDataImported).map({ _ in () }) {
                await self?.reloadFromDisk()
            }
        }
        if app.isDemo, book.scenes.isEmpty { await seedDemo() }
    }

    private func reloadFromDisk() async {
        guard let saved = try? await app.services.sceneStore.load() else { return }
        book = saved
        if !book.scenes.contains(where: { $0.id == selectedID }) { selectedID = book.scenes.first?.id }
        result = nil; resultSceneID = nil
    }

    private func save() {
        let store = app.services.sceneStore
        let snapshot = book
        Task { try? await store.save(snapshot) }
    }

    /// Demo office only (its own folder): three scenes like the design, once the first search is done.
    private func seedDemo() async {
        while !app.hasSearched || app.isLoading { try? await Task.sleep(for: .milliseconds(300)) }
        let current = OfficeScene.capture(name: "Mañana normal", from: app.devices)
        func all(_ number: Int) -> [String: Channel] {
            Dictionary(uniqueKeysWithValues: current.assignments.keys.map { ($0, Channel(number: number)!) })
        }
        let first = book.add(name: "Mañana normal", assignments: current.assignments)
        let second = book.add(name: "Evento Piso 1 en todas", assignments: all(3))
        let third = book.add(name: "Todo apagado a fuente 3", assignments: all(1))
        for (index, scene) in [first, second, third].enumerated() {
            if let scene { book.setShortcut(id: scene.id, shortcut: index + 1) }
        }
        selectedID = first?.id
        save()
    }

    // MARK: Derived

    var selectedScene: OfficeScene? { book.scenes.first { $0.id == selectedID } }
    var isApplying: Bool { applyingID != nil }
    /// Scenes with a shortcut, in ⌘1...⌘9 order (menus and the menu bar panel).
    var shortcutScenes: [OfficeScene] { book.scenes.filter { $0.shortcut != nil }.sorted { ($0.shortcut ?? 0) < ($1.shortcut ?? 0) } }
    var canCapture: Bool { app.devices.contains { $0.role == .rx && $0.reachability == .online && $0.channel != nil } }

    func summary(of scene: OfficeScene) -> String {
        var text = "\(pluralScreens(scene.assignments.count)) · \(scene.sourceCount) \(scene.sourceCount == 1 ? "fuente" : "fuentes")"
        if let shortcut = scene.shortcut { text += " · Atajo ⌘\(shortcut)" }
        return text
    }

    /// Rows of the selected scene grouped by floor, with live progress or the last result.
    func groups(for scene: OfficeScene) -> [FloorGroup] {
        let screens = Dictionary(app.allScreens.map { ($0.device.stableKey, $0) }, uniquingKeysWith: { $1 })
        let resultRows = resultSceneID == scene.id ? Dictionary((result?.rows ?? []).map { ($0.screenKey, $0) }, uniquingKeysWith: { $1 }) : [:]
        var byFloor: [String?: [Row]] = [:]
        for key in scene.assignments.keys {
            guard let channel = scene.assignments[key] else { continue }
            let item = screens[key]
            let record = item == nil ? app.catalog.screen(forKey: key) : nil
            let host = item?.device.ip ?? resultRows[key]?.host
            let state = host.flatMap { progress[$0] } ?? resultRows[key]?.state
            let source = app.catalog.source(for: channel)
                ?? SourceRecord(channel: channel, name: Defaults.sourceName(for: channel), colorIndex: Defaults.sourceColorIndex(for: channel))
            let row = Row(key: key, name: item?.name ?? record?.name ?? key, location: item?.location ?? record?.location ?? "",
                          source: source, state: state)
            byFloor[item?.floorID ?? record?.floorID, default: []].append(row)
        }
        func group(_ floor: Floor?) -> FloorGroup? {
            guard let rows = byFloor[floor?.id], !rows.isEmpty else { return nil }
            let sorted = rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return FloorGroup(id: floor?.id ?? "none", title: "\(floor?.name ?? "Sin piso") · \(sorted.count)", rows: sorted)
        }
        return (app.floors.map { group($0) } + [group(nil)]).compactMap { $0 }
    }

    // MARK: Editing

    func beginCreate() {
        guard canCapture else { return }
        nameText = ""
        namePrompt = .create
        app.sidebar = .scenes
    }

    func beginRename(_ scene: OfficeScene) {
        nameText = scene.name
        namePrompt = .rename(scene.id)
    }

    func commitName() {
        defer { namePrompt = nil }
        switch namePrompt {
        case .create:
            let captured = OfficeScene.capture(name: nameText, from: app.devices)
            if let scene = book.add(name: nameText, assignments: captured.assignments) { selectedID = scene.id; save() }
        case .rename(let id):
            if book.rename(id: id, to: nameText) { save() }
        case nil: break
        }
    }

    func delete(_ scene: OfficeScene) {
        let index = book.scenes.firstIndex { $0.id == scene.id }
        guard book.remove(id: scene.id) else { return }
        if resultSceneID == scene.id { result = nil; resultSceneID = nil }
        if selectedID == scene.id {
            selectedID = book.scenes.indices.contains(index ?? 0) ? book.scenes[index ?? 0].id : book.scenes.last?.id
        }
        save()
    }

    func setShortcut(_ number: Int?, for scene: OfficeScene) {
        if book.setShortcut(id: scene.id, shortcut: number) { save() }
    }

    func updateFromCurrent(_ scene: OfficeScene) {
        let captured = OfficeScene.capture(name: scene.name, from: app.devices)
        if book.update(id: scene.id, assignments: captured.assignments) {
            if resultSceneID == scene.id { result = nil; resultSceneID = nil }
            save()
        }
    }

    // MARK: Applying

    /// Applies a scene (also from the menu bar and ⌘1...⌘9). With `retryFailed` only the rows that failed are re-sent.
    func apply(_ id: String, retryFailed: Bool = false) {
        guard applyingID == nil, let scene = book.scenes.first(where: { $0.id == id }) else { return }
        let previousResult = retryFailed && resultSceneID == id ? result : nil
        let toSend = previousResult.map { scene.restricted(to: $0.failedKeys) } ?? scene
        guard !toSend.assignments.isEmpty else { return }
        applyingID = id
        progress = [:]
        if previousResult == nil { result = nil }
        resultSceneID = id
        let devices = app.devices, switcher = app.services.switcher
        Task {
            let outcome = await SceneApplier.apply(toSend, devices: devices, switcher: switcher) { [weak self] host, state in
                Task { @MainActor in self?.progress[host] = state }
            }
            let merged = previousResult?.merged(withRetry: outcome) ?? outcome
            result = merged
            progress = [:]
            applyingID = nil
            var states: [IPv4Address: ScreenOperationState] = [:]
            for row in merged.rows { if let host = row.host { states[host] = row.state } }
            app.registerUndo(merged.batch, states: states)
            await app.refresh()
        }
    }

    var canApplyAny: Bool { !isApplying && !app.toastInProgress && app.devices.contains { $0.role == .rx && $0.reachability == .online } }
}
