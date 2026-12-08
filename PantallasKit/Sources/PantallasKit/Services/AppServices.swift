import Foundation

/// Everything the app needs, wired once. The UI layer talks only to this (never to Network.framework).
public struct AppServices: Sendable {
    public var commands: CommandService
    public var store: DeviceStore
    public var switcher: ChannelSwitcher
    public var locationDetector: NetworkLocationDetector
    public var catalogStore: SectionStore<Catalog>
    public var settingsStore: SectionStore<AppSettings>
    public var auditLog: FileAuditLog
    public var sceneStore: SectionStore<SceneBook>
    public var planStore: SectionStore<PlanDocument>
    public var backup: BackupService
    /// Folder holding the config file, the audit log and the backups.
    public var directory: URL
    public var isDemo: Bool

    public var configURL: URL { directory.appendingPathComponent(AppConfig.fileName) }

    public static func live(settings: AppSettings = AppSettings(), directory: URL? = nil) throws -> AppServices {
        let dir = try directory ?? JSONStore<Catalog>.defaultDirectory()
        return make(transport: NWTelnetTransport(), discovery: UDPDiscovery(), settings: settings, directory: dir, isDemo: false,
                    localAddresses: LocalInterfaces.ipv4Addresses)
    }

    /// Simulated office, no network. Uses its own folder so real data is never mixed in.
    public static func demo(directory: URL? = nil) throws -> AppServices {
        let dir = try directory ?? JSONStore<Catalog>.defaultDirectory().deletingLastPathComponent()
            .appendingPathComponent("Pantallas-Demo", isDirectory: true)
        DemoOffice.writeConfigIfMissing(in: dir)
        return make(transport: DemoTransport(), discovery: EmptyDiscovery(), settings: DemoOffice.config.settings, directory: dir,
                    isDemo: true, localAddresses: { [DemoOffice.localAddress] })
    }

    private static func make(transport: any TelnetTransport, discovery: any DeviceDiscovering, settings: AppSettings,
                             directory: URL, isDemo: Bool,
                             localAddresses: @escaping @Sendable () -> [IPv4Address]) -> AppServices {
        let audit = FileAuditLog(fileURL: directory.appendingPathComponent("audit.log"))
        let commands = CommandService(transport: transport, audit: audit, timeout: .seconds(settings.timeoutSeconds))
        let config = JSONStore<AppConfig>(fileURL: directory.appendingPathComponent(AppConfig.fileName))
        let saved: @Sendable () async -> AppSettings = { (try? await config.load())?.settings ?? settings }
        let detector = NetworkLocationDetector(localAddresses: localAddresses, office: { await saved().officeNetwork }, probe: {
            let seeds = await saved().seeds
            return await withTaskGroup(of: Bool.self) { group in
                for seed in seeds.prefix(2) { group.addTask { await commands.canReach(seed) } }
                for await reachable in group where reachable { group.cancelAll(); return true }
                return false
            }
        })
        return AppServices(
            commands: commands,
            store: DeviceStore(commands: commands, discovery: discovery, seeds: settings.seeds, known: settings.knownDevices),
            switcher: ChannelSwitcher(commands: commands), locationDetector: detector,
            catalogStore: SectionStore(file: config, section: \.catalog),
            settingsStore: SectionStore(file: config, section: \.settings),
            auditLog: audit, sceneStore: SectionStore(file: config, section: \.scenes),
            planStore: SectionStore(file: config, section: \.plan),
            backup: BackupService(commands: commands), directory: directory, isDemo: isDemo)
    }
}
