import Foundation

/// A strictly validated IPv4 address. Used everywhere an IP can reach a command line.
public struct IPv4Address: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UInt32

    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// Parses dotted-quad text. Rejects missing/extra parts, non-digits, leading zeros and octets over 255.
    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard (1...3).contains(part.count),
                  part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  part == "0" || !part.hasPrefix("0"),
                  let octet = UInt8(part) else { return nil }
            value = value << 8 | UInt32(octet)
        }
        rawValue = value
    }

    public var octets: [UInt8] {
        [UInt8(rawValue >> 24 & 255), UInt8(rawValue >> 16 & 255), UInt8(rawValue >> 8 & 255), UInt8(rawValue & 255)]
    }

    public var description: String { octets.map(String.init).joined(separator: ".") }

    /// "0.39" for 10.0.0.39: used in default screen names.
    public var lastTwoOctets: String { "\(octets[2]).\(octets[3])" }

    public static func < (lhs: IPv4Address, rhs: IPv4Address) -> Bool { lhs.rawValue < rhs.rawValue }

    public func isInside(network: IPv4Address, prefixLength: Int) -> Bool {
        guard (0...32).contains(prefixLength) else { return false }
        let mask: UInt32 = prefixLength == 0 ? 0 : ~UInt32(0) << UInt32(32 - prefixLength)
        return rawValue & mask == network.rawValue & mask
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let ip = IPv4Address(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid IPv4 address: \(text)"))
        }
        self = ip
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// An IPv4 network in CIDR notation, e.g. "10.0.0.0/20".
public struct Subnet: Hashable, Sendable, Codable, CustomStringConvertible {
    public let network: IPv4Address
    public let prefixLength: Int

    /// Rejects a missing or out of range prefix. Host bits are cleared: "10.0.0.7/24" is "10.0.0.0/24".
    public init?(_ string: String) {
        let parts = string.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let address = IPv4Address(String(parts[0])),
              let length = Int(parts[1]), (1...32).contains(length) else { return nil }
        network = IPv4Address(rawValue: address.rawValue & (~UInt32(0) << UInt32(32 - length)))
        prefixLength = length
    }

    public var description: String { "\(network)/\(prefixLength)" }

    public func contains(_ ip: IPv4Address) -> Bool { ip.isInside(network: network, prefixLength: prefixLength) }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let subnet = Subnet(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid subnet: \(text)"))
        }
        self = subnet
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
