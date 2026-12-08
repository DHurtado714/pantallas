import Foundation

/// A configurable floor/zone of the office ("Piso 1", "Sala de eventos"...).
public struct Floor: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }

    public static let defaults: [Floor] = [Floor(id: "piso-1", name: "Piso 1")]

    /// Lowercase ASCII slug: "Sala de eventos" -> "sala-de-eventos"; empty result falls back to "piso".
    static func slug(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
        var out = "", lastDash = true
        for scalar in folded.lowercased().unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) { out.unicodeScalars.append(scalar); lastDash = false }
            else if !lastDash { out.append("-"); lastDash = true }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "piso" : out
    }
}

public struct ScreenRecord: Codable, Sendable, Hashable, Identifiable {
    /// `Device.stableKey`: the MAC when known, else the IP.
    public var key: String
    public var name: String
    public var location: String
    public var floorID: String?
    /// Last IP seen, to find the record again while the device is unreachable (no MAC known).
    public var lastIP: IPv4Address?
    public var id: String { key }
    public init(key: String, name: String, location: String = "", floorID: String? = nil, lastIP: IPv4Address? = nil) {
        self.key = key; self.name = name; self.location = location; self.floorID = floorID; self.lastIP = lastIP
    }
}

public struct SourceRecord: Codable, Sendable, Hashable, Identifiable {
    public var channel: Channel
    public var name: String
    /// 1...3, maps to the design's src1...src3 colors.
    public var colorIndex: Int
    public var id: Channel { channel }
    public init(channel: Channel, name: String, colorIndex: Int) {
        self.channel = channel; self.name = name; self.colorIndex = colorIndex
    }
}

/// First-launch defaults.
public enum Defaults {
    /// "RX .0.39"
    public static func screenName(for ip: IPv4Address) -> String { "RX .\(ip.lastTwoOctets)" }

    public static func sourceName(for channel: Channel) -> String { "Fuente \(channel)" }

    /// Cycles through the three source colors: channel 1 -> 1, 2 -> 2, 3 -> 3, 4 -> 1...
    public static func sourceColorIndex(for channel: Channel) -> Int {
        let number = Int(channel.rawValue) ?? 0
        return (max(number, 1) - 1) % 3 + 1
    }
}

/// Names, locations and colors the user edits. Saved as JSON.
public struct Catalog: Codable, Sendable, Equatable {
    public var screens: [ScreenRecord] = []
    public var sources: [SourceRecord] = []
    public var floors: [Floor] = Floor.defaults
    public init(screens: [ScreenRecord] = [], sources: [SourceRecord] = [], floors: [Floor] = Floor.defaults) {
        self.screens = screens; self.sources = sources; self.floors = floors
    }

    private enum CodingKeys: String, CodingKey { case screens, sources, floors }

    /// Files saved before floors were configurable have no `floors`: fall back to the defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        screens = try c.decodeIfPresent([ScreenRecord].self, forKey: .screens) ?? []
        sources = try c.decodeIfPresent([SourceRecord].self, forKey: .sources) ?? []
        floors = try c.decodeIfPresent([Floor].self, forKey: .floors) ?? Floor.defaults
    }

    // MARK: Floors

    /// Adds a floor. Returns nil for an empty or case-insensitively duplicate name.
    @discardableResult
    public mutating func addFloor(name: String) -> Floor? {
        guard let clean = validFloorName(name, excluding: nil) else { return nil }
        let base = Floor.slug(clean)
        var id = base, n = 2
        while floors.contains(where: { $0.id == id }) { id = "\(base)-\(n)"; n += 1 }
        let floor = Floor(id: id, name: clean)
        floors.append(floor)
        return floor
    }

    /// Renames a floor (the id never changes). Returns false when the id is unknown or the name is invalid.
    @discardableResult
    public mutating func renameFloor(id: String, to name: String) -> Bool {
        guard let index = floors.firstIndex(where: { $0.id == id }),
              let clean = validFloorName(name, excluding: id) else { return false }
        floors[index].name = clean
        return true
    }

    /// Removes a floor; its screens become unassigned (they are not deleted).
    public mutating func removeFloor(id: String) {
        floors.removeAll { $0.id == id }
        for index in screens.indices where screens[index].floorID == id { screens[index].floorID = nil }
    }

    /// Reorders with `Array.move` semantics (`destination` is an insertion offset in the original array), clamped.
    public mutating func moveFloor(from source: Int, to destination: Int) {
        guard floors.indices.contains(source) else { return }
        let target = min(max(destination, 0), floors.count)
        let item = floors.remove(at: source)
        floors.insert(item, at: min(target > source ? target - 1 : target, floors.count))
    }

    /// Assigns a screen to a floor. Returns false for an unknown screen or a floor id that does not exist.
    @discardableResult
    public mutating func assign(screenKey: String, floorID: String?) -> Bool {
        guard let index = screens.firstIndex(where: { $0.key == screenKey }) else { return false }
        if let floorID, !floors.contains(where: { $0.id == floorID }) { return false }
        screens[index].floorID = floorID
        return true
    }

    public func floor(for screen: ScreenRecord) -> Floor? {
        guard let id = screen.floorID else { return nil }
        return floors.first { $0.id == id }
    }

    /// Screens of a floor; `nil` returns the unassigned ones (including those pointing to a missing floor).
    public func screens(in floorID: String?) -> [ScreenRecord] {
        screens.filter { record in
            if let floorID { return record.floorID == floorID }
            return floor(for: record) == nil
        }
    }

    private func validFloorName(_ name: String, excluding id: String?) -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let clash = floors.contains { $0.id != id && $0.name.compare(clean, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        return clash ? nil : clean
    }

    /// Adds default records for devices not yet in the catalog and refreshes `lastIP`. Never overwrites what the
    /// user edited. A record created while the device had no MAC (key `ip-...`) moves to the MAC key once it is known.
    public mutating func register(_ devices: [Device]) {
        for device in devices {
            switch device.role {
            case .rx:
                if let index = screens.firstIndex(where: { $0.key == device.stableKey }) {
                    screens[index].lastIP = device.ip
                } else if device.mac != nil, let index = screens.firstIndex(where: { $0.key == "ip-\(device.ip)" }) {
                    screens[index].key = device.stableKey
                    screens[index].lastIP = device.ip
                } else if device.mac != nil || device.reachability == .online {
                    screens.append(ScreenRecord(key: device.stableKey, name: Defaults.screenName(for: device.ip), lastIP: device.ip))
                }
            case .tx:
                guard let channel = device.channel, !sources.contains(where: { $0.channel == channel }) else { continue }
                sources.append(SourceRecord(channel: channel, name: Defaults.sourceName(for: channel),
                                            colorIndex: Defaults.sourceColorIndex(for: channel)))
            }
        }
    }

    /// The record of a device: by stable key, else by last known IP (unreachable devices have no MAC).
    public func screen(for device: Device) -> ScreenRecord? {
        screens.first { $0.key == device.stableKey } ?? screens.first { $0.lastIP == device.ip }
    }

    /// Creates or updates the record of `device` (used when the user renames or relocates a screen).
    public mutating func update(_ device: Device, _ change: (inout ScreenRecord) -> Void) {
        let index = screens.firstIndex(where: { $0.key == device.stableKey })
            ?? screens.firstIndex(where: { $0.key.hasPrefix("ip-") && $0.lastIP == device.ip })
        if let index {
            change(&screens[index])
        } else {
            var record = ScreenRecord(key: device.stableKey, name: Defaults.screenName(for: device.ip), lastIP: device.ip)
            change(&record)
            screens.append(record)
        }
    }

    public func screen(forKey key: String) -> ScreenRecord? { screens.first { $0.key == key } }
    public func source(for channel: Channel) -> SourceRecord? { sources.first { $0.channel == channel } }

    /// Re-registers a source under a new channel keeping its name and color (creating the default record if the
    /// old channel had none). Returns false when the channels are equal or the target channel is already registered.
    @discardableResult
    public mutating func moveSource(from old: Channel, to new: Channel) -> Bool {
        guard old != new, !sources.contains(where: { $0.channel == new }) else { return false }
        if let index = sources.firstIndex(where: { $0.channel == old }) {
            sources[index].channel = new
        } else {
            sources.append(SourceRecord(channel: new, name: Defaults.sourceName(for: old),
                                        colorIndex: Defaults.sourceColorIndex(for: old)))
        }
        return true
    }
}

public enum CardSize: String, Codable, Sendable, CaseIterable { case small, medium, large }

public struct AppSettings: Codable, Sendable, Equatable {
    public var launchAtLogin = false
    public var showInMenuBar = true
    public var confirmBeforeRestart = true
    public var cardSize: CardSize = .medium
    /// The office subnet: being inside it means discovery works. nil = not configured.
    public var officeNetwork: Subnet?
    /// The usual router; "Configurar red" warns when a different one is typed.
    public var officeGateway: IPv4Address?
    public var seeds: [IPv4Address] = []
    public var knownDevices: [KnownDevice] = []
    public var timeoutSeconds = 8
    /// Last "Exportar…" (date and file name). Optional so settings files saved before this existed still load.
    public var lastExportDate: Date?
    public var lastExportName: String?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case launchAtLogin, showInMenuBar, confirmBeforeRestart, cardSize, officeNetwork, officeGateway, seeds, knownDevices, timeoutSeconds
        case lastExportDate, lastExportName
    }

    /// Lenient: every key is optional so older settings files keep working when fields are added.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? launchAtLogin
        showInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? showInMenuBar
        confirmBeforeRestart = try c.decodeIfPresent(Bool.self, forKey: .confirmBeforeRestart) ?? confirmBeforeRestart
        cardSize = try c.decodeIfPresent(CardSize.self, forKey: .cardSize) ?? cardSize
        officeNetwork = try c.decodeIfPresent(Subnet.self, forKey: .officeNetwork)
        officeGateway = try c.decodeIfPresent(IPv4Address.self, forKey: .officeGateway)
        seeds = try c.decodeIfPresent([IPv4Address].self, forKey: .seeds) ?? seeds
        knownDevices = try c.decodeIfPresent([KnownDevice].self, forKey: .knownDevices) ?? knownDevices
        timeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? timeoutSeconds
        lastExportDate = try c.decodeIfPresent(Date.self, forKey: .lastExportDate)
        lastExportName = try c.decodeIfPresent(String.self, forKey: .lastExportName)
    }

    /// Minimum card width of the screen grid for each size.
    public static func gridMinimumWidth(for size: CardSize) -> Double {
        switch size { case .small: 170; case .medium: 200; case .large: 250 }
    }
}
