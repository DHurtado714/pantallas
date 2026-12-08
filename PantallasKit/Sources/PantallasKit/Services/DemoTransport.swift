import Foundation
import os

/// Simulated office for running the app without the real network (launch with `-demo`). No sockets.
/// 2 TX and 28 RX like the installation, with a few misbehaving screens so every UI state can be seen:
/// .0.54 never answers (writes fail), .0.45 is not listed (shows as disconnected), .0.41 has no signal.
public final class DemoTransport: TelnetTransport, @unchecked Sendable {
    private struct Node { var ip: IPv4Address; var role: DeviceRole; var channel: Channel; var state: String }
    private let nodes: OSAllocatedUnfairLock<[IPv4Address: Node]>
    private let latency: Duration
    private let silent: Set<IPv4Address>
    private let hidden: Set<IPv4Address>

    public init(latency: Duration = .milliseconds(450)) {
        self.latency = latency
        silent = Set(["10.0.0.54"].compactMap(IPv4Address.init))
        hidden = Set(["10.0.0.45"].compactMap(IPv4Address.init))
        var map: [IPv4Address: Node] = [:]
        for known in DemoOffice.knownDevices {
            let isSecond = known.ip.octets[2] == 0
            let channel = Channel(isSecond ? "0003" : "0001")!
            let state = known.ip.description == "10.0.0.41" ? "s_srv_off" : "s_srv_on"
            map[known.ip] = Node(ip: known.ip, role: known.role, channel: channel, state: state)
        }
        nodes = OSAllocatedUnfairLock(initialState: map)
    }

    public func run(host: String, commands: [String], timeout: Duration) async throws -> String {
        try await Task.sleep(for: latency)
        guard let ip = IPv4Address(host), let node = nodes.withLock({ $0[ip] }), !silent.contains(ip), !hidden.contains(ip) else {
            throw PantallasError.noLoginPrompt(host: host)
        }
        var out = "\nast3-demo login: root\n"
        for command in commands {
            out += "/ # \(command)\n"
            out += respond(to: command, node: node)
        }
        return out + "/ # \n"
    }

    private func respond(to command: String, node: Node) -> String {
        switch command {
        case "node_query --dump":
            return nodes.withLock { map in
                map.values.filter { !hidden.contains($0.ip) }.sorted { $0.ip < $1.ip }.map { n in
                    let mac = Self.mac(n.ip)
                    let hostname = n.role == .tx ? "ast3-gateway\(n.channel)" : "ast3-client\(mac)"
                    return "--------------------------------\nMY_IP=\(n.ip)\nIS_HOST=\(n.role == .tx ? "y" : "n")\nMY_MAC=\(mac)\nSTATE=\(n.state)\nHOSTNAME=\(hostname)\n"
                        + (n.role == .rx ? "CH_SELECT_V=\(n.channel)\n" : "")
                }.joined()
            }
        case "cat /etc/version":
            return "Tue, 31 Oct 2017 18:38:54 +0800\nA7.1.0 Build 3104\n\n"
        case "lmparam g CH_SELECT_V":
            return "\(nodes.withLock { $0[node.ip]?.channel ?? node.channel })\n"
        case "lmparam dump":
            let n = nodes.withLock { $0[node.ip] ?? node }
            return "IS_HOST=\(n.role == .tx ? "y" : "n")\nSTATE=\(n.state)\nHOSTNAME_ID=\(n.role == .tx ? n.channel.rawValue : Self.mac(n.ip))\n"
                + "IP_MODE=static\nIPADDR=\(n.ip)\nNETMASK=255.255.240.0\nGATEWAYIP=10.0.0.254\nMY_MAC=\(Self.mac(n.ip))\n"
                + "ETH_LINK_STATE=on\nETH_LINK_MODE=1G\nMULTICAST_ON=y\nJUMBO_MTU=8000\n"
        default:
            if command.hasPrefix("e e_reconnect::"), let channel = Channel(String(command.dropFirst("e e_reconnect::".count))) {
                nodes.withLock { $0[node.ip]?.channel = channel }
            }
            return ""
        }
    }

    /// Synthetic MAC derived from the IP (not a real device MAC).
    static func mac(_ ip: IPv4Address) -> String {
        String(format: "DE40%02X%02X%02X%02X", ip.octets[0], ip.octets[1], ip.octets[2], ip.octets[3])
    }
}

public struct EmptyDiscovery: DeviceDiscovering {
    public init() {}
    public func discover(timeout: Duration) async throws -> [DiscoveredDevice] { [] }
}
