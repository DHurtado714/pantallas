import Foundation

/// A 4-digit channel such as "0003". A TX is identified by it; an RX shows the TX with that channel.
public struct Channel: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: String

    public init?(_ string: String) {
        guard string.count == 4, string.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        rawValue = string
    }

    public init?(number: Int) {
        guard (0...9999).contains(number) else { return nil }
        rawValue = String(format: "%04d", number)
    }

    public var description: String { rawValue }

    public static func < (lhs: Channel, rhs: Channel) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let channel = Channel(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid channel: \(text)"))
        }
        self = channel
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
