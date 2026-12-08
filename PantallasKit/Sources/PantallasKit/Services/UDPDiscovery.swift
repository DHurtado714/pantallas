import Foundation
import Network

/// Real discovery on Network.framework: a UDP listener on 3334 receives the unicast replies to the
/// 8-zero-byte request sent to 225.1.0.0:3333. Not yet verified against real devices.
public struct UDPDiscovery: DeviceDiscovering {
    public static let requestHost = "225.1.0.0"
    public static let requestPort: UInt16 = 3333
    public static let replyPort: UInt16 = 3334

    public init() {}

    public func discover(timeout: Duration) async throws -> [DiscoveredDevice] {
        try await DiscoveryRun().run(timeout: timeout)
    }
}

private final class Latch: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func once(_ body: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard !done else { return }
        done = true
        body()
    }
}

private final class DiscoveryRun: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.naranjo.pantallas.discovery")
    private var found: [IPv4Address: DiscoveryResponse] = [:]

    func run(timeout: Duration) async throws -> [DiscoveredDevice] {
        let parameters = NWParameters.udp
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: UDPDiscovery.replyPort)!)
        listener.newConnectionHandler = { [self] connection in accept(connection) }
        try await start(listener)

        let sender = NWConnection(host: NWEndpoint.Host(UDPDiscovery.requestHost),
                                  port: NWEndpoint.Port(rawValue: UDPDiscovery.requestPort)!, using: .udp)
        sender.start(queue: queue)
        sender.send(content: DiscoveryPacket.requestPayload, completion: .contentProcessed { _ in })

        defer { sender.cancel(); listener.cancel() }
        try await Task.sleep(for: timeout)
        return queue.sync { found.map { DiscoveredDevice(ip: $0.key, response: $0.value) }.sorted { $0.ip < $1.ip } }
    }

    private func start(_ listener: NWListener) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let latch = Latch()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: latch.once { continuation.resume() }
                case .failed(let error): latch.once { continuation.resume(throwing: error) }
                case .cancelled: latch.once { continuation.resume(throwing: CancellationError()) }
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection)
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [self] data, _, _, error in
            if let data, let ip = Self.ip(of: connection.endpoint), let response = DiscoveryPacket.decode(data) {
                found[ip] = response
            }
            if error == nil { receive(on: connection) }
        }
    }

    private static func ip(of endpoint: NWEndpoint) -> IPv4Address? {
        guard case let .hostPort(host, _) = endpoint else { return nil }
        switch host {
        case .ipv4(let address):
            return IPv4Address(String(address.debugDescription.split(separator: "%").first ?? ""))
        case .ipv6(let address):
            // IPv4-mapped form: ::ffff:10.0.0.53
            let text = String(address.debugDescription.split(separator: "%").first ?? "")
            return IPv4Address(String(text.split(separator: ":").last ?? ""))
        default:
            return nil
        }
    }
}
