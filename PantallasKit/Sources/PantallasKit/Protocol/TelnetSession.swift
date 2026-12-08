import Foundation

/// Pure state machine for one Telnet operation: bytes in, bytes to send out. No I/O, so it is testable.
///
/// Flow: answer IAC negotiation (DO/DONT -> WONT, WILL/WONT -> DONT), wait for "login:", send `root`,
/// then every command and finally `exit`. Output is decoded as Latin-1 with the negotiation removed.
public struct TelnetSession: Sendable {
    public enum Phase: Sendable, Equatable { case waitingForLogin, running }

    private static let iac: UInt8 = 255
    private static let will: UInt8 = 251, wont: UInt8 = 252, doCmd: UInt8 = 253, dont: UInt8 = 254
    private static let sb: UInt8 = 250, se: UInt8 = 240

    private let commands: [String]
    private var carry: [UInt8] = []
    private var inSubnegotiation = false
    private var outputBytes: [UInt8] = []
    public private(set) var phase: Phase = .waitingForLogin

    public init(commands: [String]) { self.commands = commands }

    public var didLogin: Bool { phase == .running }
    public var output: String { String(decoding: outputBytes.map { UInt16($0) }, as: UTF16.self) }

    /// Feeds received bytes; returns the bytes that must be sent back (possibly empty).
    public mutating func receive(_ data: Data) -> Data {
        let bytes = carry + Array(data)
        carry = []
        var reply: [UInt8] = []
        var i = 0
        while i < bytes.count {
            let byte = bytes[i]
            guard byte == Self.iac else {
                if !inSubnegotiation { outputBytes.append(byte) }
                i += 1
                continue
            }
            guard i + 1 < bytes.count else { carry = [byte]; break }
            let command = bytes[i + 1]
            switch command {
            case Self.iac:
                if !inSubnegotiation { outputBytes.append(Self.iac) }
                i += 2
            case Self.will, Self.wont, Self.doCmd, Self.dont:
                guard i + 2 < bytes.count else { carry = Array(bytes[i...]); i = bytes.count; continue }
                let answer = (command == Self.doCmd || command == Self.dont) ? Self.wont : Self.dont
                reply += [Self.iac, answer, bytes[i + 2]]
                i += 3
            case Self.sb:
                inSubnegotiation = true
                i += 2
            case Self.se:
                inSubnegotiation = false
                i += 2
            default:
                i += 2
            }
        }
        if phase == .waitingForLogin, endsWithLoginPrompt {
            phase = .running
            let script = "root\r\n" + commands.map { $0 + "\r\n" }.joined() + "exit\r\n"
            reply += Array(script.utf8)
        }
        return Data(reply)
    }

    private var endsWithLoginPrompt: Bool {
        let tail = outputBytes.suffix(64).map { Character(UnicodeScalar($0)) }
        var text = String(tail)
        while let last = text.last, last.isWhitespace { text.removeLast() }
        return text.hasSuffix("login:")
    }
}
