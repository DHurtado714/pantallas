import Foundation

/// A saved combination of source per screen, applied with one click.
/// Keys of `assignments` are `Device.stableKey` (MAC, else `ip-x.x.x.x`).
public struct OfficeScene: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// Keyboard shortcut ⌘1...⌘9, owned by at most one scene.
    public var shortcut: Int?
    public var assignments: [String: Channel]

    public init(id: String = UUID().uuidString, name: String, shortcut: Int? = nil, assignments: [String: Channel]) {
        self.id = id
        self.name = name
        self.shortcut = shortcut
        self.assignments = assignments
    }

    public static let shortcutRange = 1...9

    /// "Nueva escena desde lo actual": the current channel of every online RX that has one.
    public static func capture(name: String, from devices: [Device]) -> OfficeScene {
        var assignments: [String: Channel] = [:]
        for device in devices where device.role == .rx && device.reachability == .online {
            if let channel = device.channel { assignments[device.stableKey] = channel }
        }
        return OfficeScene(name: name.trimmingCharacters(in: .whitespacesAndNewlines), assignments: assignments)
    }

    /// Number of distinct sources used by the scene.
    public var sourceCount: Int { Set(assignments.values).count }
}

/// The user's scenes. Pure operations; saved in the config file.
public struct SceneBook: Codable, Sendable, Equatable {
    public var scenes: [OfficeScene]

    public init(scenes: [OfficeScene] = []) { self.scenes = scenes }

    /// Adds a scene. Returns nil when the trimmed name is empty. A repeated name gets " 2" (then " 3", ...).
    @discardableResult
    public mutating func add(name: String, assignments: [String: Channel]) -> OfficeScene? {
        guard let clean = Self.clean(name) else { return nil }
        let scene = OfficeScene(name: uniqueName(clean, excluding: nil), assignments: assignments)
        scenes.append(scene)
        return scene
    }

    /// Returns false when the scene does not exist or the name is empty.
    @discardableResult
    public mutating func rename(id: String, to name: String) -> Bool {
        guard let clean = Self.clean(name), let index = scenes.firstIndex(where: { $0.id == id }) else { return false }
        scenes[index].name = uniqueName(clean, excluding: id)
        return true
    }

    @discardableResult
    public mutating func remove(id: String) -> Bool {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return false }
        scenes.remove(at: index)
        return true
    }

    /// A shortcut belongs to one scene: assigning it steals it from the previous owner. nil clears.
    /// Returns false (and changes nothing) for an unknown scene or a value outside 1...9.
    @discardableResult
    public mutating func setShortcut(id: String, shortcut: Int?) -> Bool {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return false }
        if let shortcut {
            guard OfficeScene.shortcutRange.contains(shortcut) else { return false }
            for i in scenes.indices where scenes[i].shortcut == shortcut { scenes[i].shortcut = nil }
        }
        scenes[index].shortcut = shortcut
        return true
    }

    public func scene(forShortcut shortcut: Int) -> OfficeScene? { scenes.first { $0.shortcut == shortcut } }

    /// Replaces the assignments of a scene ("Actualizar con lo actual").
    @discardableResult
    public mutating func update(id: String, assignments: [String: Channel]) -> Bool {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return false }
        scenes[index].assignments = assignments
        return true
    }

    private static func clean(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func uniqueName(_ name: String, excluding id: String?) -> String {
        let taken = Set(scenes.filter { $0.id != id }.map(\.name))
        guard taken.contains(name) else { return name }
        var n = 2
        while taken.contains("\(name) \(n)") { n += 1 }
        return "\(name) \(n)"
    }
}

// MARK: - Applying

public struct SceneResultRow: Sendable, Equatable {
    public var screenKey: String
    /// nil when no online device matches the key.
    public var host: IPv4Address?
    public var target: Channel
    public var state: ScreenOperationState
}

public struct SceneResult: Sendable, Equatable {
    public var rows: [SceneResultRow]
    /// What the apply changed, for "Deshacer". Its `target` is the most used channel of the scene;
    /// `ChannelSwitcher.revert` only uses `requests[].previous`.
    public var batch: SwitchBatch

    public var changedCount: Int { rows.filter { $0.state == .changed }.count }
    public var failedCount: Int { rows.count - changedCount }
    public var totalCount: Int { rows.count }

    /// "26 de 28 pantallas cambiadas · 2 no respondieron"
    public var summary: String {
        let total = totalCount, changed = changedCount, failed = failedCount
        var text = "\(changed) de \(total) \(total == 1 ? "pantalla cambiada" : "pantallas cambiadas")"
        if failed > 0 { text += " · \(failed) \(failed == 1 ? "no respondió" : "no respondieron")" }
        return text
    }
}

public enum SceneApplier {
    private struct Item { var key: String; var request: ChannelSwitchRequest; var target: Channel }

    private static func resolve(_ scene: OfficeScene, devices: [Device]) -> (items: [Item], missing: [String]) {
        var byKey: [String: Device] = [:]
        for device in devices where device.role == .rx && device.reachability == .online { byKey[device.stableKey] = device }
        var items: [Item] = []
        var missing: [String] = []
        for key in scene.assignments.keys.sorted() {
            guard let device = byKey[key], let target = scene.assignments[key] else { missing.append(key); continue }
            items.append(Item(key: key, request: ChannelSwitchRequest(host: device.ip, previous: device.channel), target: target))
        }
        return (items, missing)
    }

    /// Pure: which screens to command (with their current channel as `previous`) and which keys have no online RX.
    public static func plan(_ scene: OfficeScene, devices: [Device]) -> (requests: [ChannelSwitchRequest], missing: [String]) {
        let resolved = resolve(scene, devices: devices)
        return (resolved.items.map(\.request), resolved.missing)
    }

    /// Switches every screen of the scene (one `switchChannel` per target channel, run concurrently).
    public static func apply(
        _ scene: OfficeScene, devices: [Device], switcher: ChannelSwitcher,
        onUpdate: @escaping @Sendable (IPv4Address, ScreenOperationState) -> Void
    ) async -> SceneResult {
        let (items, missing) = resolve(scene, devices: devices)
        let groups = Dictionary(grouping: items, by: \.target)
        var states: [IPv4Address: ScreenOperationState] = [:]
        await withTaskGroup(of: [IPv4Address: ScreenOperationState].self) { taskGroup in
            for (target, groupItems) in groups {
                let requests = groupItems.map(\.request)
                taskGroup.addTask { await switcher.switchChannel(requests, to: target, onUpdate: onUpdate).states }
            }
            for await partial in taskGroup { states.merge(partial) { $1 } }
        }
        var rows = items.map { item in
            SceneResultRow(screenKey: item.key, host: item.request.host, target: item.target,
                           state: states[item.request.host] ?? .failed)
        }
        for key in missing {
            if let target = scene.assignments[key] {
                rows.append(SceneResultRow(screenKey: key, host: nil, target: target, state: .noResponse))
            }
        }
        let common = groups.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key ?? Channel(number: 0)!
        let batch = SwitchBatch(target: common, requests: items.map(\.request))
        return SceneResult(rows: rows, batch: batch)
    }
}
