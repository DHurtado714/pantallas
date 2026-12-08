import Foundation
import Testing
@testable import PantallasKit

@Suite("CommandService")
struct CommandServiceTests {
    @Test func changeChannelSendsExactSequenceAndConfirms() async throws {
        let transport = FakeTransport { _, _ in "login: root\n/ # lmparam g CH_SELECT_V\r\n0001\r\n/ # " }
        let audit = MemoryAuditLog()
        let service = makeCommands(transport, audit: audit)
        let result = try await service.changeChannel(host: ip("10.0.0.53"), to: channel("0001"))
        #expect(result == .confirmed(channel("0001")))
        #expect(transport.calls.count == 1)
        #expect(transport.calls[0].host == "10.0.0.53")
        #expect(transport.calls[0].commands == [
            "astparam s reset_ch_on_boot n", "astparam save", "e e_reconnect::0001", "lmparam g CH_SELECT_V",
        ])
        let entries = await audit.entries
        #expect(entries.count == 1)
        #expect(entries[0].outcome == "ok")
        #expect(entries[0].host == "10.0.0.53")
    }

    @Test func changeChannelReportsMismatchAndMissingReadback() async throws {
        let wrong = makeCommands(FakeTransport { _, _ in "lmparam g CH_SELECT_V\r\n0003\r\n" })
        #expect(try await wrong.changeChannel(host: ip("10.0.0.53"), to: channel("0001"))
                == .mismatch(requested: channel("0001"), actual: channel("0003")))
        let silent = makeCommands(FakeTransport { _, _ in "login: root\n" })
        #expect(try await silent.changeChannel(host: ip("10.0.0.53"), to: channel("0001"))
                == .mismatch(requested: channel("0001"), actual: nil))
    }

    @Test func txChannelUsesTheSameCommands() async throws {
        let transport = FakeTransport { _, _ in "lmparam g CH_SELECT_V\n0004\n" }
        let service = makeCommands(transport)
        _ = try await service.changeChannel(host: ip("10.0.0.49"), to: channel("0004"))
        #expect(transport.calls[0].commands.contains("e e_reconnect::0004"))
    }

    @Test func readsAreNotAudited() async throws {
        let transport = FakeTransport { _, _ in Fixture.load("rx-10.0.0.53.txt") }
        let audit = MemoryAuditLog()
        let service = makeCommands(transport, audit: audit)
        let info = try await service.deviceInfo(host: ip("10.0.0.53"))
        #expect(info?.firmware == "A7.1.0 Build 3104")
        #expect(transport.calls[0].commands == ["cat /etc/version", "lmparam g CH_SELECT_V", "lmparam dump"])
        _ = try await service.backup(host: ip("10.0.0.53"))
        #expect(transport.calls[1].commands == ["cat /etc/version", "lmparam dump", "astparam dump"])
        _ = try await service.nodeList(from: ip("10.0.1.2"))
        #expect(transport.calls[2].commands == ["node_query --dump"])
        #expect(transport.calls[2].timeout >= .seconds(10))
        #expect(await audit.entries.isEmpty)
    }

    @Test func rebootSourceAndNetworkRequireConfirmation() async throws {
        let transport = FakeTransport()
        let service = makeCommands(transport)
        await #expect(throws: PantallasError.confirmationRequired) {
            try await service.rebootSource(host: ip("10.0.0.49"), confirmed: false)
        }
        let settings = NetworkSettings(ip: ip("10.0.0.54"), netmask: ip("255.255.240.0"), gateway: ip("10.0.0.254"))
        await #expect(throws: PantallasError.confirmationRequired) {
            try await service.configureNetwork(host: ip("10.0.0.54"), settings: settings, confirmed: false)
        }
        #expect(transport.calls.isEmpty)

        try await service.rebootSource(host: ip("10.0.0.49"), confirmed: true)
        try await service.configureNetwork(host: ip("10.0.0.54"), settings: settings, confirmed: true)
        #expect(transport.calls[0].commands == ["reboot"])
        #expect(transport.calls[1].commands == [
            "astparam s ipaddr 10.0.0.54", "astparam s netmask 255.255.240.0", "astparam s gatewayip 10.0.0.254",
            "astparam s ip_mode static", "astparam save", "reboot",
        ])
    }

    @Test func rebootScreenSendsOnlyReboot() async throws {
        let transport = FakeTransport()
        try await makeCommands(transport).rebootScreen(host: ip("10.0.0.53"))
        #expect(transport.calls.map(\.commands) == [["reboot"]])
    }

    @Test func failedWriteIsAuditedAndRethrown() async throws {
        let transport = FakeTransport { _, _ in throw PantallasError.connectionFailed(host: "10.0.0.53", reason: "refused") }
        let audit = MemoryAuditLog()
        let service = makeCommands(transport, audit: audit)
        await #expect(throws: PantallasError.connectionFailed(host: "10.0.0.53", reason: "refused")) {
            try await service.rebootScreen(host: ip("10.0.0.53"))
        }
        let entries = await audit.entries
        #expect(entries.count == 1)
        #expect(entries[0].commands == ["reboot"])
        #expect(entries[0].outcome.hasPrefix("error"))
    }

    @Test func canReachReflectsTransportResult() async {
        let up = makeCommands(FakeTransport { _, _ in "login:" })
        #expect(await up.canReach(ip("10.0.0.53")))
        let down = makeCommands(FakeTransport { _, _ in throw PantallasError.noLoginPrompt(host: "x") })
        #expect(await !down.canReach(ip("10.0.0.53")))
    }

    @Test func neverMoreThanFourConnectionsAtOnce() async throws {
        let transport = FakeTransport(delay: .milliseconds(30))
        let service = makeCommands(transport)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for n in 1...12 {
                group.addTask { _ = try await service.channel(of: ip("10.0.0.\(n)")) }
            }
            try await group.waitForAll()
        }
        #expect(transport.calls.count == 12)
        #expect(transport.maxInFlight <= 4)
        #expect(transport.maxInFlight > 1)
    }
}

@Suite("FileAuditLog")
struct FileAuditLogTests {
    @Test func appendsOneJSONLinePerEntry() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pantallas-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = FileAuditLog(fileURL: dir.appendingPathComponent("audit.log"))
        await log.record(AuditEntry(date: Date(timeIntervalSince1970: 0), host: "10.0.0.53", commands: ["reboot"], outcome: "ok"))
        await log.record(AuditEntry(date: Date(timeIntervalSince1970: 60), host: "10.0.0.54", commands: ["reboot"], outcome: "ok"))
        let lines = try String(contentsOf: dir.appendingPathComponent("audit.log"), encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[0].contains("\"host\":\"10.0.0.53\""))
    }
}

@Suite("DeviceStore")
struct DeviceStoreTests {
    static func dump(_ nodes: [(String, String, String)]) -> String {
        nodes.map { ip, role, extra in
            "--------------------------------\nMY_IP=\(ip)\nIS_HOST=\(role)\nMY_MAC=46584E10\(ip.suffix(4).replacingOccurrences(of: ".", with: "").padding(toLength: 4, withPad: "0", startingAt: 0))\nSTATE=s_srv_on\n\(extra)"
        }.joined(separator: "\n")
    }

    @Test func joinsSeedsDiscoveryAndKnownDevices() async throws {
        // Seed .100.2 only lists the piso 3 group; seed .99.53 lists the piso 2 group but misses .99.54.
        let transport = FakeTransport { host, commands in
            switch (host, commands.first) {
            case ("10.0.1.2", "node_query --dump"):
                return Self.dump([("10.0.1.1", "y", "HOSTNAME=ast3-gateway0001"), ("10.0.1.2", "n", "CH_SELECT_V=0001")])
            case ("10.0.0.53", "node_query --dump"):
                return Self.dump([("10.0.0.49", "y", "HOSTNAME=ast3-gateway0003"), ("10.0.0.53", "n", "CH_SELECT_V=0003")])
            case ("10.0.0.54", "cat /etc/version"):
                return Fixture.load("rx-10.0.0.53.txt").replacingOccurrences(of: "10.0.0.53", with: "10.0.0.54")
                    + "\nlmparam g CH_SELECT_V\n0003\n"
            default:
                throw PantallasError.connectionFailed(host: host, reason: "down")
            }
        }
        let discovery = FakeDiscovery(devices: [
            DiscoveredDevice(ip: ip("10.0.0.53"), response: DiscoveryResponse(rawType: 2, role: .rx, state: "s_srv_on", hostname: "ast3-client020000000001")),
            DiscoveredDevice(ip: ip("10.0.0.54"), response: DiscoveryResponse(rawType: 2, role: .rx, state: "s_srv_on", hostname: "ast3-client020000000003")),
        ])
        let known = [KnownDevice(ip: ip("10.0.0.54"), role: .rx), KnownDevice(ip: ip("10.0.0.40"), role: .rx)]
        let store = DeviceStore(commands: makeCommands(transport), discovery: discovery,
                                seeds: [ip("10.0.1.2"), ip("10.0.0.53"), ip("10.0.0.200")], known: known)
        let progress = ProgressRecorder()
        let snapshot = await store.refresh { progress.add($0.stage) }

        #expect(snapshot.stage == .finished)
        #expect(snapshot.failedSeeds == [ip("10.0.0.200")])
        #expect(snapshot.devices.map(\.ip.description) == [
            "10.0.0.40", "10.0.0.49", "10.0.0.53", "10.0.0.54", "10.0.1.1", "10.0.1.2",
        ])
        #expect(progress.stages == [.seeds, .multicast])

        let byIP = Dictionary(uniqueKeysWithValues: snapshot.devices.map { ($0.ip.description, $0) })
        #expect(byIP["10.0.0.54"]?.origins.contains(.multicast) == true)
        #expect(byIP["10.0.0.54"]?.reachability == .online)
        #expect(byIP["10.0.0.54"]?.channel == channel("0003"))
        #expect(byIP["10.0.0.53"]?.origins == [.nodeQuery, .multicast])
        #expect(byIP["10.0.0.40"]?.reachability == .unreachable)
        #expect(byIP["10.0.0.40"]?.origins == [.known])
        #expect(byIP["10.0.0.49"]?.channel == channel("0003"))
        #expect(await store.latest == snapshot)
    }

    @Test func multicastFailureAndDeviceInfoFailureDoNotBreakRefresh() async {
        let transport = FakeTransport { host, commands in
            if commands.first == "node_query --dump" { return Self.dump([("10.0.0.53", "n", "CH_SELECT_V=0003")]) }
            throw PantallasError.connectionFailed(host: host, reason: "down")
        }
        let failing = DeviceStore(commands: makeCommands(transport), discovery: FakeDiscovery(fails: true),
                                  seeds: [ip("10.0.0.53")], known: [])
        #expect(await failing.refresh().devices.count == 1)

        let onlyMulticast = DeviceStore(
            commands: makeCommands(transport),
            discovery: FakeDiscovery(devices: [DiscoveredDevice(ip: ip("10.0.0.60"), response: DiscoveryResponse(rawType: 1, role: .tx, state: "s_srv_on", hostname: "ast3-gateway0009"))]),
            seeds: [ip("10.0.0.53")], known: [])
        let devices = await onlyMulticast.refresh().devices
        let extra = devices.first { $0.ip == ip("10.0.0.60") }
        #expect(extra?.role == .tx)
        #expect(extra?.hostname == "ast3-gateway0009")
        #expect(extra?.channel == nil)
    }

    @Test func noSourcesGivesOnlyKnownPlaceholders() async {
        let transport = FakeTransport { host, _ in throw PantallasError.noLoginPrompt(host: host) }
        let store = DeviceStore(commands: makeCommands(transport), discovery: FakeDiscovery(),
                                seeds: [ip("10.0.0.53")], known: DemoOffice.knownDevices)
        let snapshot = await store.refresh()
        #expect(snapshot.devices.count == 30)
        #expect(snapshot.devices.allSatisfy { $0.reachability == .unreachable })
        #expect(snapshot.devices.filter { $0.role == .tx }.count == 2)
    }
}

final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _stages: [DeviceSnapshot.Stage] = []
    func add(_ stage: DeviceSnapshot.Stage) { lock.withLock { _stages.append(stage) } }
    var stages: [DeviceSnapshot.Stage] { lock.withLock { _stages } }
}

@Suite("NetworkLocationDetector")
struct NetworkLocationTests {
    @Test func officeWhenAnInterfaceIsInTheOfficeNetwork() async {
        let detector = NetworkLocationDetector(localAddresses: { [ip("10.0.0.2"), ip("10.0.0.120")] }, office: { Subnet("10.0.0.0/20") }, probe: { false })
        #expect(await detector.detect() == .office)
    }

    @Test func vpnWhenOutsideButProbeAnswers() async {
        let detector = NetworkLocationDetector(localAddresses: { [ip("10.8.0.5")] }, office: { Subnet("10.0.0.0/20") }, probe: { true })
        #expect(await detector.detect() == .vpn)
    }

    @Test func offlineWhenNothingAnswers() async {
        let detector = NetworkLocationDetector(localAddresses: { [] }, office: { Subnet("10.0.0.0/20") }, probe: { false })
        #expect(await detector.detect() == .offline)
    }
}
