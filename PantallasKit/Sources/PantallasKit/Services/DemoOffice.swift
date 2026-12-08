import Foundation

/// The made up office behind `-demo`: 2 TX and 28 RX on two floors.
public enum DemoOffice {
    public static let localAddress = IPv4Address(rawValue: 0x0A00_0078) // 10.0.0.120

    public static let knownDevices: [KnownDevice] = {
        var list: [KnownDevice] = []
        func add(_ prefix: String, _ numbers: [Int], _ role: DeviceRole) {
            for number in numbers { if let ip = IPv4Address("\(prefix).\(number)") { list.append(KnownDevice(ip: ip, role: role)) } }
        }
        add("10.0.0", [49], .tx)
        add("10.0.0", Array(39...48) + Array(51...54), .rx)
        add("10.0.1", [1], .tx)
        add("10.0.1", Array(2...15), .rx)
        return list
    }()

    public static let config: AppConfig = {
        var settings = AppSettings()
        settings.officeNetwork = Subnet("10.0.0.0/20")
        settings.officeGateway = IPv4Address("10.0.0.254")
        settings.seeds = ["10.0.1.2", "10.0.0.53"].compactMap(IPv4Address.init)
        settings.knownDevices = knownDevices
        let screens = knownDevices.filter { $0.role == .rx }.map { device in
            ScreenRecord(key: "ip-\(device.ip)", name: Defaults.screenName(for: device.ip),
                         floorID: device.ip.octets[2] == 0 ? "piso-1" : "piso-2", lastIP: device.ip)
        }
        let sources = [SourceRecord(channel: Channel("0003")!, name: "Presentación Piso 1", colorIndex: 1),
                       SourceRecord(channel: Channel("0001")!, name: "Presentación Piso 2", colorIndex: 2)]
        let floors = [Floor(id: "piso-1", name: "Piso 1"), Floor(id: "piso-2", name: "Piso 2")]
        return AppConfig(settings: settings, catalog: Catalog(screens: screens, sources: sources, floors: floors))
    }()

    /// Written once, so edits made while trying the demo are kept.
    static func writeConfigIfMissing(in directory: URL) {
        let url = directory.appendingPathComponent(AppConfig.fileName)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONStore<AppConfig>.encode(config, version: 1).write(to: url, options: .atomic)
    }
}
