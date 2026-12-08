import Foundation

/// A device the user told us about (needed over VPN, where discovery does not work).
public struct KnownDevice: Codable, Sendable, Hashable {
    public var ip: IPv4Address
    public var role: DeviceRole
    public init(ip: IPv4Address, role: DeviceRole) { self.ip = ip; self.role = role }
}

public struct DeviceSnapshot: Sendable, Equatable {
    public enum Stage: Sendable, Equatable { case seeds, multicast, finished }
    public var devices: [Device]
    public var failedSeeds: [IPv4Address]
    public var stage: Stage
    public var date: Date
}

/// Builds the device list by joining `node_query` from several seeds, multicast discovery and known devices.
public actor DeviceStore {
    private let commands: CommandService
    private let discovery: any DeviceDiscovering
    private let now: @Sendable () -> Date
    private var seeds: [IPv4Address]
    private var known: [KnownDevice]
    public private(set) var latest: DeviceSnapshot?

    public init(commands: CommandService, discovery: any DeviceDiscovering, seeds: [IPv4Address], known: [KnownDevice],
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.commands = commands
        self.discovery = discovery
        self.seeds = seeds
        self.known = known
        self.now = now
    }

    public func update(seeds: [IPv4Address], known: [KnownDevice]) {
        self.seeds = seeds
        self.known = known
    }

    /// Runs a refresh and returns the final snapshot.
    public func refresh() async -> DeviceSnapshot {
        await refresh(onProgress: { _ in })
    }

    /// Runs a refresh, reporting a snapshot after the seeds stage and after the multicast stage.
    public func refresh(onProgress: @Sendable (DeviceSnapshot) -> Void) async -> DeviceSnapshot {
        var map: [IPv4Address: Device] = [:]
        func add(_ device: Device) {
            if var existing = map[device.ip] { existing.absorb(device); map[device.ip] = existing } else { map[device.ip] = device }
        }
        func snapshot(_ stage: DeviceSnapshot.Stage, failed: [IPv4Address]) -> DeviceSnapshot {
            DeviceSnapshot(devices: map.values.sorted { $0.ip < $1.ip }, failedSeeds: failed, stage: stage, date: now())
        }

        // 1. node_query on every seed (the command service limits concurrency to 4).
        let commands = self.commands
        let seedList = seeds
        let results = await withTaskGroup(of: (Int, [Device]?).self) { group in
            for (index, seed) in seedList.enumerated() {
                group.addTask { (index, try? await commands.nodeList(from: seed)) }
            }
            var collected: [(Int, [Device]?)] = []
            for await result in group { collected.append(result) }
            return collected.sorted { $0.0 < $1.0 }
        }
        var failed: [IPv4Address] = []
        for (index, devices) in results {
            if let devices { devices.forEach(add) } else { failed.append(seedList[index]) }
        }
        onProgress(snapshot(.seeds, failed: failed))

        // 2. Multicast discovery: complete what node_query missed. Silent when nobody answers (VPN).
        let discovered = (try? await discovery.discover(timeout: .seconds(2))) ?? []
        let missing = discovered.filter { map[$0.ip] == nil }
        let extra = await withTaskGroup(of: Device.self) { group in
            for item in missing {
                group.addTask {
                    if let info = try? await commands.deviceInfo(host: item.ip) {
                        var device = info.asDevice(state: item.response.state)
                        device.hostname = item.response.hostname
                        device.origins = [.multicast]
                        return device
                    }
                    return Device(ip: item.ip, role: item.response.role ?? .rx, state: item.response.state,
                                  hostname: item.response.hostname, reachability: .online, origins: [.multicast])
                }
            }
            var devices: [Device] = []
            for await device in group { devices.append(device) }
            return devices
        }
        extra.forEach(add)
        // Devices both found and discovered gain the multicast origin.
        for item in discovered where !missing.contains(item) {
            add(Device(ip: item.ip, role: item.response.role ?? .rx, origins: [.multicast]))
        }
        onProgress(snapshot(.multicast, failed: failed))

        // 3. Known devices nobody reported appear as unreachable placeholders.
        for item in known where map[item.ip] == nil {
            add(Device(ip: item.ip, role: item.role, reachability: .unreachable, origins: [.known]))
        }
        let final = snapshot(.finished, failed: failed)
        latest = final
        return final
    }
}
