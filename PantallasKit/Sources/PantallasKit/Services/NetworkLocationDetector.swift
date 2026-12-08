import Foundation
import Darwin

/// Local IPv4 addresses of the interfaces that are up (no loopback).
public enum LocalInterfaces {
    public static func ipv4Addresses() -> [IPv4Address] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(first) }
        var result: [IPv4Address] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = pointer.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(pointer.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let raw = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            result.append(IPv4Address(rawValue: UInt32(bigEndian: raw)))
        }
        return result
    }
}

/// Office = an interface has an IP in the configured office network. VPN = not in the office but a Telnet probe
/// answers. Otherwise offline. Without a configured network any interface counts as the office.
public struct NetworkLocationDetector: Sendable {
    private let localAddresses: @Sendable () -> [IPv4Address]
    private let office: @Sendable () async -> Subnet?
    private let probe: @Sendable () async -> Bool

    public init(localAddresses: @escaping @Sendable () -> [IPv4Address] = LocalInterfaces.ipv4Addresses,
                office: @escaping @Sendable () async -> Subnet?,
                probe: @escaping @Sendable () async -> Bool) {
        self.localAddresses = localAddresses
        self.office = office
        self.probe = probe
    }

    public func detect() async -> NetworkLocation {
        let addresses = localAddresses()
        guard let network = await office() else { return addresses.isEmpty ? .offline : .office }
        if addresses.contains(where: network.contains) { return .office }
        return await probe() ? .vpn : .offline
    }
}
