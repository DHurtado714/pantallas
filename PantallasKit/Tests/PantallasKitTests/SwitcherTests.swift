import Foundation
import Testing
@testable import PantallasKit

private final class Updates: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [(IPv4Address, ScreenOperationState)] = []
    func add(_ host: IPv4Address, _ state: ScreenOperationState) { lock.withLock { items.append((host, state)) } }
    func states(for host: IPv4Address) -> [ScreenOperationState] { lock.withLock { items.filter { $0.0 == host }.map(\.1) } }
}

@Suite("ChannelSwitcher")
struct ChannelSwitcherTests {
    @Test func reportsPerScreenProgressAndOutcome() async {
        // .99.54 never answers, .99.55 reads back the wrong channel, the rest work.
        let transport = FakeTransport { host, commands in
            switch host {
            case "10.0.0.54": throw PantallasError.noLoginPrompt(host: host)
            case "10.0.0.55": return "lmparam g CH_SELECT_V\n0003\n"
            default: return "lmparam g CH_SELECT_V\n0001\n"
            }
        }
        let switcher = ChannelSwitcher(commands: makeCommands(transport))
        let updates = Updates()
        let requests = ["10.0.0.53", "10.0.0.54", "10.0.0.55"].map {
            ChannelSwitchRequest(host: ip($0), previous: channel("0003"))
        }
        let (batch, states) = await switcher.switchChannel(requests, to: channel("0001")) { updates.add($0, $1) }
        #expect(states[ip("10.0.0.53")] == .changed)
        #expect(states[ip("10.0.0.54")] == .noResponse)
        #expect(states[ip("10.0.0.55")] == .failed)
        #expect(updates.states(for: ip("10.0.0.53")) == [.changing, .changed])
        #expect(updates.states(for: ip("10.0.0.54")) == [.changing, .noResponse])
        #expect(batch.target == channel("0001"))
        #expect(batch.requests == requests)
    }

    @Test func revertRestoresPreviousChannelsAndSkipsUnknown() async {
        let transport = FakeTransport { _, commands in
            "lmparam g CH_SELECT_V\n\(commands.first { $0.hasPrefix("e e_reconnect::") }!.suffix(4))\n"
        }
        let switcher = ChannelSwitcher(commands: makeCommands(transport))
        let batch = SwitchBatch(target: channel("0001"), requests: [
            ChannelSwitchRequest(host: ip("10.0.0.53"), previous: channel("0003")),
            ChannelSwitchRequest(host: ip("10.0.0.54"), previous: nil),
        ])
        let states = await switcher.revert(batch) { _, _ in }
        #expect(states == [ip("10.0.0.53"): .changed])
        #expect(transport.calls.count == 1)
        #expect(transport.calls[0].commands.contains("e e_reconnect::0003"))
    }

    @Test func rebootKeepsSuccessfulHostsRebootingAndFlagsSilentOnes() async {
        let transport = FakeTransport { host, _ in
            if host == "10.0.0.54" { throw PantallasError.noLoginPrompt(host: host) }
            return ""
        }
        let switcher = ChannelSwitcher(commands: makeCommands(transport))
        let states = await switcher.reboot(hosts: [ip("10.0.0.53"), ip("10.0.0.54")]) { _, _ in }
        #expect(states[ip("10.0.0.53")] == .rebooting)
        #expect(states[ip("10.0.0.54")] == .noResponse)
        #expect(transport.calls.allSatisfy { $0.commands == ["reboot"] })
    }
}

@Suite("Demo office")
struct DemoTests {
    @Test func demoOfficeLooksLikeTheInstallation() async throws {
        let services = try AppServices.demo(directory: FileManager.default.temporaryDirectory.appendingPathComponent("demo-\(UUID().uuidString)"))
        // Use a fast copy of the transport through the store for speed.
        let commands = CommandService(transport: DemoTransport(latency: .zero), audit: MemoryAuditLog())
        let store = DeviceStore(commands: commands, discovery: EmptyDiscovery(), seeds: DemoOffice.config.settings.seeds,
                                known: DemoOffice.knownDevices)
        let snapshot = await store.refresh()
        #expect(services.isDemo)
        #expect(snapshot.devices.count == 30)
        #expect(snapshot.devices.filter { $0.role == .tx }.count == 2)
        #expect(snapshot.devices.first { $0.ip == ip("10.0.0.45") }?.reachability == .unreachable)
        #expect(snapshot.devices.first { $0.ip == ip("10.0.0.41") }?.state == "s_srv_off")
        #expect(snapshot.devices.first { $0.ip == ip("10.0.1.2") }?.channel == channel("0001"))
    }

    @Test func demoChannelChangeSticks() async throws {
        let commands = CommandService(transport: DemoTransport(latency: .zero), audit: MemoryAuditLog())
        #expect(try await commands.changeChannel(host: ip("10.0.0.53"), to: channel("0001")) == .confirmed(channel("0001")))
        #expect(try await commands.channel(of: ip("10.0.0.53")) == channel("0001"))
        await #expect(throws: PantallasError.noLoginPrompt(host: "10.0.0.54")) {
            _ = try await commands.changeChannel(host: ip("10.0.0.54"), to: channel("0001"))
        }
    }
}
