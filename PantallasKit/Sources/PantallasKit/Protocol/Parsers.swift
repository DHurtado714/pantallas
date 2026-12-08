import Foundation

/// Shared `KEY=value` extraction for `node_query --dump` and `lmparam dump` transcripts.
enum KeyValueParser {
    /// Lines like `MY_IP=10.0.0.53`. Keys are upper-case; the echoed commands and `astparam dump`
    /// (lower-case keys, `CRC = ...`) never match. The last occurrence of a key wins.
    static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let equals = line.firstIndex(of: "="), equals != line.startIndex else { continue }
            let key = line[line.startIndex..<equals]
            guard let first = key.first, first.isASCII, first.isUppercase,
                  key.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber || $0 == "_") }) else { continue }
            result[String(key)] = String(line[line.index(after: equals)...])
        }
        return result
    }
}

/// `node_query --dump`: blocks separated by lines of dashes or ">" with KEY=value lines.
public enum NodeQueryParser {
    public static func parse(_ text: String) -> [Device] {
        var byIP: [IPv4Address: Device] = [:]
        for block in text.split(separator: /-{10,}|>{10,}/) {
            let kv = KeyValueParser.parse(String(block))
            guard let ip = kv["MY_IP"].flatMap(IPv4Address.init), let isHost = kv["IS_HOST"], !isHost.isEmpty else { continue }
            let role: DeviceRole = isHost == "y" ? .tx : .rx
            let hostname = kv["HOSTNAME"]
            let channelText: String? = role == .tx
                ? hostname.flatMap { $0.firstMatch(of: /(\d{4})$/)?.1 }.map(String.init)
                : kv["CH_SELECT_V"]
            let device = Device(ip: ip, role: role, mac: kv["MY_MAC"], state: kv["STATE"], hostname: hostname,
                                channel: channelText.flatMap(Channel.init), reachability: .online, origins: [.nodeQuery])
            if byIP[ip] == nil { byIP[ip] = device }
        }
        return byIP.values.sorted { $0.ip < $1.ip }
    }
}

/// `lmparam dump`, `lmparam g CH_SELECT_V` and `cat /etc/version` outputs.
public enum LmparamParser {
    public static func parseKeyValues(_ text: String) -> [String: String] { KeyValueParser.parse(text) }

    /// The channel printed after the *last* `lmparam g CH_SELECT_V` in the transcript.
    /// Never uses `CH_SELECT` from `lmparam dump`: it can disagree with the real channel (0000 vs 0003 on RX .99.53).
    public static func parseChannelReadback(_ text: String) -> Channel? {
        // Line based: "\r\n" is a single Character in Swift, so a regex with \r?\n would not match real output.
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        var result: Channel?
        for index in lines.indices.dropLast() where lines[index].hasSuffix("lmparam g CH_SELECT_V") {
            if let channel = Channel(lines[index + 1]) { result = channel }
        }
        return result
    }

    public static func parseFirmware(_ text: String) -> String? {
        text.firstMatch(of: /A\d+\.\d+\.\d+ Build \d+/).map { String($0.0) }
    }

    /// Builds a `DeviceInfo` from a transcript of `cat /etc/version`, `lmparam g CH_SELECT_V` and `lmparam dump`.
    /// Returns nil when the transcript has no `IS_HOST` (the dump is missing).
    public static func parseInfo(ip: IPv4Address, transcript: String) -> DeviceInfo? {
        let kv = parseKeyValues(transcript)
        guard let isHost = kv["IS_HOST"] else { return nil }
        let role: DeviceRole = isHost == "y" ? .tx : .rx
        let channel: Channel? = role == .tx
            ? kv["HOSTNAME_ID"].flatMap(Channel.init)
            : (parseChannelReadback(transcript) ?? kv["CH_SELECT_V"].flatMap(Channel.init))
        return DeviceInfo(
            ip: ip, role: role, hostnameID: kv["HOSTNAME_ID"], mac: kv["MY_MAC"].flatMap(Device.normalizeMAC),
            firmware: parseFirmware(transcript), channel: channel, ipMode: kv["IP_MODE"],
            netmask: kv["NETMASK"] ?? kv["MY_NETMASK"], gateway: kv["GATEWAYIP"] ?? kv["MY_GATEWAYIP"],
            linkState: kv["ETH_LINK_STATE"], linkMode: kv["ETH_LINK_MODE"],
            multicastOn: kv["MULTICAST_ON"], jumboMTU: kv["JUMBO_MTU"])
    }
}

public struct DiscoveryResponse: Sendable, Hashable {
    public var rawType: UInt32
    public var role: DeviceRole?
    public var state: String
    public var hostname: String
}

public struct DiscoveredDevice: Sendable, Hashable {
    public var ip: IPv4Address
    public var response: DiscoveryResponse
    public init(ip: IPv4Address, response: DiscoveryResponse) { self.ip = ip; self.response = response }
}

/// UDP discovery: the request is 8 zero bytes; each reply is 296 bytes:
/// uint32 LE type at byte 0 (1 = TX, 2 = RX), C-string state at 8 (32 bytes), C-string hostname at 40 (64 bytes).
public enum DiscoveryPacket {
    public static let requestPayload = Data(count: 8)
    public static let expectedLength = 296
    static let minimumLength = 72

    public static func decode(_ data: Data) -> DiscoveryResponse? {
        let bytes = Array(data)
        guard bytes.count >= minimumLength else { return nil }
        let type = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
        return DiscoveryResponse(
            rawType: type, role: type == 1 ? .tx : type == 2 ? .rx : nil,
            state: cString(bytes, start: 8, length: 32), hostname: cString(bytes, start: 40, length: 64))
    }

    private static func cString(_ bytes: [UInt8], start: Int, length: Int) -> String {
        let slice = bytes[start..<min(start + length, bytes.count)]
        let content = slice.prefix { $0 != 0 }
        return String(decoding: content.map { UInt16($0) }, as: UTF16.self)
    }
}
