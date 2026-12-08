import Foundation

/// Every command the app may send. Anything not in this enum cannot be built, and `AllowList`
/// double-checks the final text right before it is sent.
public enum DeviceCommand: Sendable, Hashable {
    // Reads
    case nodeQueryDump
    case version
    case lmparamDump
    case astparamDump
    case readChannel
    // Writes
    case disableResetChannelOnBoot
    case saveParams
    case reconnect(Channel)
    case reboot
    case setIPAddress(IPv4Address)
    case setNetmask(IPv4Address)
    case setGateway(IPv4Address)
    case setStaticIPMode

    public var text: String {
        switch self {
        case .nodeQueryDump: "node_query --dump"
        case .version: "cat /etc/version"
        case .lmparamDump: "lmparam dump"
        case .astparamDump: "astparam dump"
        case .readChannel: "lmparam g CH_SELECT_V"
        case .disableResetChannelOnBoot: "astparam s reset_ch_on_boot n"
        case .saveParams: "astparam save"
        case .reconnect(let channel): "e e_reconnect::\(channel)"
        case .reboot: "reboot"
        case .setIPAddress(let ip): "astparam s ipaddr \(ip)"
        case .setNetmask(let mask): "astparam s netmask \(mask)"
        case .setGateway(let gateway): "astparam s gatewayip \(gateway)"
        case .setStaticIPMode: "astparam s ip_mode static"
        }
    }

    public var isWrite: Bool {
        switch self {
        case .nodeQueryDump, .version, .lmparamDump, .astparamDump, .readChannel: false
        default: true
        }
    }
}

/// Text-level allow-list of the protocol commands (see docs/protocolo.md).
public enum AllowList {
    private static let fixed: Set<String> = [
        "node_query --dump", "cat /etc/version", "lmparam dump", "astparam dump", "lmparam g CH_SELECT_V",
        "astparam s reset_ch_on_boot n", "astparam save", "reboot", "astparam s ip_mode static",
    ]

    public static func permits(_ text: String) -> Bool {
        if fixed.contains(text) { return true }
        if text.hasPrefix("e e_reconnect::") {
            return Channel(String(text.dropFirst("e e_reconnect::".count))) != nil
        }
        for prefix in ["astparam s ipaddr ", "astparam s netmask ", "astparam s gatewayip "] where text.hasPrefix(prefix) {
            return IPv4Address(String(text.dropFirst(prefix.count))) != nil
        }
        return false
    }
}
