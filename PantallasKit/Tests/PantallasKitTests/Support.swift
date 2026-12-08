import Foundation
import os
import PantallasKit

enum Fixture {
    static func load(_ name: String) -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"),
              let text = try? String(contentsOf: url, encoding: .isoLatin1) else {
            fatalError("Missing fixture \(name)")
        }
        return text
    }
}

func ip(_ text: String) -> IPv4Address { IPv4Address(text)! }
func channel(_ text: String) -> Channel { Channel(text)! }

/// Fake transport: no network. Records every call and answers from a closure.
final class FakeTransport: TelnetTransport, @unchecked Sendable {
    struct Call: Equatable { var host: String; var commands: [String]; var timeout: Duration }
    private struct State { var calls: [Call] = []; var inFlight = 0; var maxInFlight = 0 }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let delay: Duration
    private let handler: @Sendable (String, [String]) throws -> String

    init(delay: Duration = .zero, handler: @escaping @Sendable (String, [String]) throws -> String = { _, _ in "" }) {
        self.delay = delay
        self.handler = handler
    }

    var calls: [Call] { state.withLock { $0.calls } }
    var maxInFlight: Int { state.withLock { $0.maxInFlight } }

    func run(host: String, commands: [String], timeout: Duration) async throws -> String {
        state.withLock {
            $0.calls.append(Call(host: host, commands: commands, timeout: timeout))
            $0.inFlight += 1
            $0.maxInFlight = max($0.maxInFlight, $0.inFlight)
        }
        defer { state.withLock { $0.inFlight -= 1 } }
        if delay > .zero { try await Task.sleep(for: delay) }
        return try handler(host, commands)
    }
}

struct FakeDiscovery: DeviceDiscovering {
    var devices: [DiscoveredDevice] = []
    var fails = false
    func discover(timeout: Duration) async throws -> [DiscoveredDevice] {
        if fails { throw PantallasError.connectionFailed(host: "225.1.0.0", reason: "fake") }
        return devices
    }
}

func makeCommands(_ transport: FakeTransport, audit: MemoryAuditLog = MemoryAuditLog(), limit: Int = 4) -> CommandService {
    CommandService(transport: transport, limiter: ConnectionLimiter(limit: limit), audit: audit)
}
