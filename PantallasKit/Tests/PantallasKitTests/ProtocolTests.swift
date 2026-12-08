import Foundation
import Testing
@testable import PantallasKit

@Suite("TelnetSession")
struct TelnetSessionTests {
    @Test func answersNegotiation() {
        var session = TelnetSession(commands: [])
        // IAC DO 1, IAC DONT 3, IAC WILL 5, IAC WONT 24
        let reply = session.receive(Data([255, 253, 1, 255, 254, 3, 255, 251, 5, 255, 252, 24]))
        #expect(Array(reply) == [255, 252, 1, 255, 252, 3, 255, 254, 5, 255, 254, 24])
        #expect(session.output == "")
        #expect(!session.didLogin)
    }

    @Test func logsInAndSendsCommandsThenExit() {
        var session = TelnetSession(commands: ["cat /etc/version", "lmparam dump"])
        #expect(session.receive(Data("\r\nast3-client020000000001 ".utf8)).isEmpty)
        let reply = session.receive(Data("login: ".utf8))
        #expect(String(decoding: reply, as: UTF8.self) == "root\r\ncat /etc/version\r\nlmparam dump\r\nexit\r\n")
        #expect(session.didLogin)
        #expect(session.receive(Data("login: again".utf8)).isEmpty)
    }

    @Test func negotiationSplitAcrossChunksAndMixedWithText() {
        var session = TelnetSession(commands: [])
        #expect(session.receive(Data([255])).isEmpty)
        #expect(Array(session.receive(Data([253, 1]))) == [255, 252, 1])
        _ = session.receive(Data([72, 255, 253]))
        #expect(Array(session.receive(Data([31, 105]))) == [255, 252, 31])
        #expect(session.output == "Hi")
    }

    @Test func escapedIACIsLiteralAndSubnegotiationIsDropped() {
        var session = TelnetSession(commands: [])
        _ = session.receive(Data([65, 255, 255, 255, 250, 24, 1, 255, 240, 66]))
        #expect(session.output == "A\u{FF}B")
    }

    @Test func loginDetectionToleratesTrailingWhitespaceBetweenChunks() {
        var session = TelnetSession(commands: ["reboot"])
        _ = session.receive(Data("ast3 log".utf8))
        let reply = session.receive(Data("in:\r\n".utf8))
        #expect(String(decoding: reply, as: UTF8.self) == "root\r\nreboot\r\nexit\r\n")
    }
}

@Suite("Parsers with real recordings")
struct LmparamParserTests {
    @Test func rxInfoFromRealTranscript() throws {
        let info = try #require(LmparamParser.parseInfo(ip: ip("10.0.0.53"), transcript: Fixture.load("rx-10.0.0.53.txt")))
        #expect(info.role == .rx)
        #expect(info.mac == "020000000001")
        #expect(info.hostnameID == "020000000001")
        #expect(info.firmware == "A7.1.0 Build 3104")
        #expect(info.ipMode == "static")
        #expect(info.netmask == "255.255.240.0")
        #expect(info.gateway == "10.0.0.254")
        #expect(info.linkState == "on")
        #expect(info.linkMode == "1G")
        #expect(info.multicastOn == "y")
        #expect(info.jumboMTU == "8000")
    }

    /// In the real dump of RX .99.53, CH_SELECT=0000 although the real channel is 0003.
    @Test func rxChannelNeverComesFromChSelect() throws {
        let text = Fixture.load("rx-10.0.0.53.txt")
        #expect(text.contains("CH_SELECT=0000"))
        let info = try #require(LmparamParser.parseInfo(ip: ip("10.0.0.53"), transcript: text))
        #expect(info.channel == nil)
        let withReadback = text + "\nlmparam g CH_SELECT_V\n0003\n/ # "
        #expect(LmparamParser.parseInfo(ip: ip("10.0.0.53"), transcript: withReadback)?.channel == channel("0003"))
    }

    @Test func txChannelIsHostnameID() throws {
        let tx2 = try #require(LmparamParser.parseInfo(ip: ip("10.0.0.49"), transcript: Fixture.load("tx-10.0.0.49.txt")))
        #expect(tx2.role == .tx)
        #expect(tx2.channel == channel("0003"))
        let tx3 = try #require(LmparamParser.parseInfo(ip: ip("10.0.1.1"), transcript: Fixture.load("tx-10.0.1.1.txt")))
        #expect(tx3.channel == channel("0001"))
    }

    @Test func channelReadbackUsesTheLastOccurrenceAndIgnoresEchoedCommands() {
        let text = "lmparam g CH_SELECT_V\nlmparam dump\n/ # lmparam g CH_SELECT_V\r\n0001\r\n/ # lmparam g CH_SELECT_V\r\n0003\r\n"
        #expect(LmparamParser.parseChannelReadback(text) == channel("0003"))
        #expect(LmparamParser.parseChannelReadback("lmparam g CH_SELECT_V\nlmparam dump\n") == nil)
    }

    @Test func astparamDumpAndCRCLinesAreNotParsedAsKeys() {
        let kv = LmparamParser.parseKeyValues(Fixture.load("rx-10.0.0.53.txt"))
        #expect(kv["ch_select_v"] == nil)
        #expect(kv["CRC"] == nil)
        #expect(kv["IS_HOST"] == "n")
    }

    @Test func missingDumpGivesNoInfo() {
        #expect(LmparamParser.parseInfo(ip: ip("10.0.0.53"), transcript: "login: root\n") == nil)
    }
}

@Suite("node_query parser (synthetic fixture)")
struct NodeQueryParserTests {
    @Test func parsesBothSeparatorsSortedAndDeduplicated() {
        let devices = NodeQueryParser.parse(Fixture.load("node_query_dump.txt"))
        #expect(devices.map(\.ip.description) == ["10.0.0.49", "10.0.0.53", "10.0.1.1", "10.0.1.2"] .sorted { ip($0) < ip($1) })
        let rx = devices.first { $0.ip == ip("10.0.0.53") }
        #expect(rx?.role == .rx)
        #expect(rx?.channel == channel("0003"))
        #expect(rx?.mac == "020000000001")
        #expect(rx?.state == "s_srv_on")
        #expect(rx?.origins == [.nodeQuery])
    }

    @Test func txChannelComesFromHostnameDigits() {
        let devices = NodeQueryParser.parse(Fixture.load("node_query_dump.txt"))
        #expect(devices.first { $0.ip == ip("10.0.0.49") }?.channel == channel("0003"))
        #expect(devices.first { $0.ip == ip("10.0.1.1") }?.channel == channel("0001"))
    }

    @Test func blocksWithoutIPAreSkipped() {
        #expect(NodeQueryParser.parse("SOMETHING=else\n-----------\nIS_HOST=y\n").isEmpty)
    }
}

@Suite("Discovery packet (synthetic)")
struct DiscoveryPacketTests {
    static func packet(type: UInt32, state: String, hostname: String) -> Data {
        var bytes = [UInt8](repeating: 0, count: DiscoveryPacket.expectedLength)
        for i in 0..<4 { bytes[i] = UInt8(type >> UInt32(8 * i) & 255) }
        for (i, b) in state.utf8.enumerated() { bytes[8 + i] = b }
        for (i, b) in hostname.utf8.enumerated() { bytes[40 + i] = b }
        return Data(bytes)
    }

    @Test func decodesTXAndRX() throws {
        let rx = try #require(DiscoveryPacket.decode(Self.packet(type: 2, state: "s_srv_on", hostname: "ast3-client020000000001")))
        #expect(rx.role == .rx)
        #expect(rx.state == "s_srv_on")
        #expect(rx.hostname == "ast3-client020000000001")
        let tx = try #require(DiscoveryPacket.decode(Self.packet(type: 1, state: "s_srv_on", hostname: "ast3-gateway0003")))
        #expect(tx.role == .tx)
        #expect(tx.hostname == "ast3-gateway0003")
    }

    @Test func requestIsEightZeroBytes() {
        #expect(DiscoveryPacket.requestPayload == Data(repeating: 0, count: 8))
    }

    @Test func rejectsShortPacketsAndKeepsUnknownTypes() throws {
        #expect(DiscoveryPacket.decode(Data(count: 20)) == nil)
        let unknown = try #require(DiscoveryPacket.decode(Self.packet(type: 7, state: "x", hostname: "y")))
        #expect(unknown.role == nil)
        #expect(unknown.rawType == 7)
    }
}

@Suite("Value types and allow-list")
struct ValueTests {
    @Test func ipv4Validation() {
        #expect(IPv4Address("10.0.0.53")?.description == "10.0.0.53")
        for bad in ["", "1.2.3", "1.2.3.4.5", "256.1.1.1", "1.2.3.-4", "01.2.3.4", "a.b.c.d", "1.2.3.4; reboot", "1..3.4"] {
            #expect(IPv4Address(bad) == nil, "\(bad)")
        }
    }

    @Test func subnetParsingAndContains() {
        let office = Subnet("10.0.0.7/20")!
        #expect(office.description == "10.0.0.0/20")
        #expect(office.contains(ip("10.0.15.255")))
        #expect(!office.contains(ip("10.0.16.1")))
        for bad in ["", "10.0.0.0", "10.0.0.0/0", "10.0.0.0/33", "10.0.0/24", "10.0.0.0/a"] { #expect(Subnet(bad) == nil, "\(bad)") }
    }

    @Test(arguments: [
        ("10.0.0.0/20", "10.0.0.9", false, NetworkLocation.office),
        ("10.0.0.0/20", "172.16.0.9", true, .vpn),
        ("10.0.0.0/20", "172.16.0.9", false, .offline),
        ("", "172.16.0.9", false, .office),
    ])
    func locationDetection(network: String, local: String, reachable: Bool, expected: NetworkLocation) async {
        let address = ip(local)
        let detector = NetworkLocationDetector(localAddresses: { [address] }, office: { Subnet(network) }, probe: { reachable })
        #expect(await detector.detect() == expected)
    }

    @Test func channelValidation() {
        #expect(Channel("0003") != nil)
        #expect(Channel(number: 3)?.rawValue == "0003")
        for bad in ["3", "00003", "abcd", "00 3", ""] { #expect(Channel(bad) == nil) }
        #expect(Channel(number: 10000) == nil)
    }

    @Test func macNormalization() {
        #expect(Device.normalizeMAC("02:00:00:00:00:01") == "020000000001")
        #expect(Device(ip: ip("10.0.0.53"), role: .rx, mac: "020000000001").displayMAC == "02:00:00:00:00:01")
        #expect(Device.normalizeMAC("nonsense") == nil)
    }

    @Test func everyTypedCommandIsAllowed() {
        let all: [DeviceCommand] = [
            .nodeQueryDump, .version, .lmparamDump, .astparamDump, .readChannel, .disableResetChannelOnBoot, .saveParams,
            .reconnect(channel("0003")), .reboot, .setIPAddress(ip("10.0.0.54")), .setNetmask(ip("255.255.240.0")),
            .setGateway(ip("10.0.0.254")), .setStaticIPMode,
        ]
        for command in all { #expect(AllowList.permits(command.text), "\(command.text)") }
    }

    @Test func dangerousOrUnknownCommandsAreRejected() {
        let bad = [
            "reset_to_default", "factory_reset", "astparam s reset_ch_on_boot y", "lmparam s CH_SELECT_V 0001",
            "e e_reconnect::3", "e e_reconnect::0003; reboot", "astparam s ipaddr 999.1.1.1", "astparam s ipaddr 1.2.3.4 ; reboot",
            "astparam s ip_mode dhcp", "upgrade firmware.bin", "rm -rf /", "reboot -f", "astparam save ", "",
            "astparam s ipaddr", "cat /etc/passwd",
        ]
        for text in bad { #expect(!AllowList.permits(text), "\(text)") }
    }
}
