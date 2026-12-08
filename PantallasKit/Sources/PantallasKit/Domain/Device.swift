import Foundation

public enum DeviceRole: String, Codable, Sendable, Hashable {
    case tx, rx
}

/// A video device (TX source or RX receiver) as seen on the network.
public struct Device: Hashable, Sendable, Codable, Identifiable {
    public enum Origin: String, Codable, Sendable, Hashable { case nodeQuery, multicast, known }
    public enum Reachability: String, Codable, Sendable, Hashable { case online, unreachable }

    public var ip: IPv4Address
    public var role: DeviceRole
    /// 12 uppercase hex chars, no separators. See `Device.normalizeMAC`.
    public var mac: String?
    public var state: String?
    public var hostname: String?
    public var channel: Channel?
    public var reachability: Reachability
    public var origins: Set<Origin>

    public var id: IPv4Address { ip }

    public init(ip: IPv4Address, role: DeviceRole, mac: String? = nil, state: String? = nil, hostname: String? = nil,
                channel: Channel? = nil, reachability: Reachability = .online, origins: Set<Origin> = []) {
        self.ip = ip
        self.role = role
        self.mac = mac.flatMap(Device.normalizeMAC)
        self.state = state
        self.hostname = hostname
        self.channel = channel
        self.reachability = reachability
        self.origins = origins
    }

    /// Key that survives IP changes: the MAC when known, else the IP.
    public var stableKey: String { mac ?? "ip-\(ip)" }

    /// "02:00:00:00:00:01" for display.
    public var displayMAC: String? {
        guard let mac else { return nil }
        return stride(from: 0, to: 12, by: 2).map { i in
            let start = mac.index(mac.startIndex, offsetBy: i)
            return String(mac[start..<mac.index(start, offsetBy: 2)])
        }.joined(separator: ":")
    }

    /// Accepts "020000000001", "02:00:00:00:00:01" or "46-58-...". Returns 12 uppercase hex chars, or nil.
    public static func normalizeMAC(_ text: String) -> String? {
        let cleaned = text.filter { $0 != ":" && $0 != "-" }.uppercased()
        guard cleaned.count == 12, cleaned.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return cleaned
    }

    /// Fills the fields this device is missing from `other` and unions the origins. Does not overwrite known values.
    public mutating func absorb(_ other: Device) {
        mac = mac ?? other.mac
        state = state ?? other.state
        hostname = hostname ?? other.hostname
        channel = channel ?? other.channel
        if other.reachability == .online { reachability = .online }
        origins.formUnion(other.origins)
    }
}

/// Technical details of one device: `cat /etc/version` + `lmparam dump` (+ `lmparam g CH_SELECT_V`).
public struct DeviceInfo: Hashable, Sendable, Codable {
    public var ip: IPv4Address
    public var role: DeviceRole
    public var hostnameID: String?
    public var mac: String?
    public var firmware: String?
    public var channel: Channel?
    public var ipMode: String?
    public var netmask: String?
    public var gateway: String?
    public var linkState: String?
    public var linkMode: String?
    public var multicastOn: String?
    public var jumboMTU: String?

    public func asDevice(state: String? = nil) -> Device {
        Device(ip: ip, role: role, mac: mac, state: state, hostname: nil, channel: channel,
               reachability: .online, origins: [.nodeQuery])
    }
}

public enum NetworkLocation: String, Sendable, Codable, Hashable {
    case office, vpn, offline
}

public struct NetworkSettings: Sendable, Hashable {
    public var ip: IPv4Address
    public var netmask: IPv4Address
    public var gateway: IPv4Address
    public init(ip: IPv4Address, netmask: IPv4Address, gateway: IPv4Address) {
        self.ip = ip; self.netmask = netmask; self.gateway = gateway
    }
}

public enum PantallasError: Error, Equatable, Sendable {
    case commandNotAllowed(String)
    case confirmationRequired
    case connectionFailed(host: String, reason: String)
    case noLoginPrompt(host: String)
    case unsupportedStorageVersion(found: Int, supported: Int)
}
