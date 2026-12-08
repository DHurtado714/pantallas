import Foundation

public enum ChannelChangeResult: Sendable, Equatable {
    /// The readback matches the requested channel.
    case confirmed(Channel)
    /// The commands ran but the readback differs (or could not be read).
    case mismatch(requested: Channel, actual: Channel?)
}

/// All device operations. Reads are free; every write goes through the single audited `write` function.
public actor CommandService {
    private let transport: any TelnetTransport
    private let limiter: ConnectionLimiter
    private let audit: any AuditSink
    private let now: @Sendable () -> Date
    public var timeout: Duration

    public init(transport: any TelnetTransport, limiter: ConnectionLimiter = ConnectionLimiter(limit: 4),
                audit: any AuditSink, timeout: Duration = .seconds(8), now: @escaping @Sendable () -> Date = { Date() }) {
        self.transport = transport
        self.limiter = limiter
        self.audit = audit
        self.timeout = timeout
        self.now = now
    }

    public func setTimeout(_ value: Duration) { timeout = value }

    // MARK: Reads

    /// `node_query --dump` on one device: the video network as that device sees it.
    public func nodeList(from host: IPv4Address) async throws -> [Device] {
        let text = try await read([.nodeQueryDump], host: host, timeout: max(timeout, .seconds(10)))
        return NodeQueryParser.parse(text)
    }

    /// Info of one device (`cat /etc/version`, `lmparam g CH_SELECT_V`, `lmparam dump`).
    public func deviceInfo(host: IPv4Address) async throws -> DeviceInfo? {
        let text = try await read([.version, .readChannel, .lmparamDump], host: host, timeout: timeout)
        return LmparamParser.parseInfo(ip: host, transcript: text)
    }

    public func channel(of host: IPv4Address) async throws -> Channel? {
        LmparamParser.parseChannelReadback(try await read([.readChannel], host: host, timeout: timeout))
    }

    /// Configuration backup of one device: `cat /etc/version`, `lmparam dump`, `astparam dump` (CRs removed).
    public func backup(host: IPv4Address) async throws -> String {
        try await read([.version, .lmparamDump, .astparamDump], host: host, timeout: max(timeout, .seconds(10)))
            .replacingOccurrences(of: "\r", with: "")
    }

    /// True when a Telnet session to `host` reaches the login prompt (used to tell VPN from offline).
    public func canReach(_ host: IPv4Address, timeout probeTimeout: Duration = .seconds(3)) async -> Bool {
        (try? await read([.version], host: host, timeout: probeTimeout)) != nil
    }

    // MARK: Writes

    /// Changes the channel of an RX (which source it shows) or a TX (its channel number), then reads it back.
    public func changeChannel(host: IPv4Address, to channel: Channel) async throws -> ChannelChangeResult {
        let text = try await write(
            [.disableResetChannelOnBoot, .saveParams, .reconnect(channel)], thenRead: [.readChannel],
            host: host, timeout: timeout)
        let actual = LmparamParser.parseChannelReadback(text)
        return actual == channel ? .confirmed(channel) : .mismatch(requested: channel, actual: actual)
    }

    /// Reboots a screen (RX). Whether the UI asks first is a user setting.
    public func rebootScreen(host: IPv4Address) async throws {
        _ = try await write([.reboot], host: host, timeout: .seconds(4))
    }

    /// Reboots a source (TX). Always requires confirmation.
    public func rebootSource(host: IPv4Address, confirmed: Bool) async throws {
        guard confirmed else { throw PantallasError.confirmationRequired }
        _ = try await write([.reboot], host: host, timeout: .seconds(4))
    }

    /// Writes a static network configuration and reboots the device. Always requires confirmation.
    public func configureNetwork(host: IPv4Address, settings: NetworkSettings, confirmed: Bool) async throws {
        guard confirmed else { throw PantallasError.confirmationRequired }
        _ = try await write(
            [.setIPAddress(settings.ip), .setNetmask(settings.netmask), .setGateway(settings.gateway),
             .setStaticIPMode, .saveParams, .reboot],
            host: host, timeout: timeout)
    }

    // MARK: Private

    private func read(_ commands: [DeviceCommand], host: IPv4Address, timeout: Duration) async throws -> String {
        guard commands.allSatisfy({ !$0.isWrite }) else { throw PantallasError.commandNotAllowed("write in read") }
        return try await execute(commands, host: host, timeout: timeout)
    }

    /// The ONLY function that sends write commands. Logs every attempt and its outcome to the audit log.
    private func write(_ writes: [DeviceCommand], thenRead reads: [DeviceCommand] = [], host: IPv4Address,
                       timeout: Duration) async throws -> String {
        guard writes.allSatisfy(\.isWrite), reads.allSatisfy({ !$0.isWrite }) else {
            throw PantallasError.commandNotAllowed("mixed read/write")
        }
        let commands = writes + reads
        do {
            let text = try await execute(commands, host: host, timeout: timeout)
            await audit.record(AuditEntry(date: now(), host: host.description, commands: commands.map(\.text), outcome: "ok"))
            return text
        } catch {
            await audit.record(AuditEntry(date: now(), host: host.description, commands: commands.map(\.text),
                                          outcome: "error: \(error)"))
            throw error
        }
    }

    private func execute(_ commands: [DeviceCommand], host: IPv4Address, timeout: Duration) async throws -> String {
        let texts = commands.map(\.text)
        for text in texts where !AllowList.permits(text) { throw PantallasError.commandNotAllowed(text) }
        let transport = self.transport
        return try await limiter.withPermit {
            try await transport.run(host: host.description, commands: texts, timeout: timeout)
        }
    }
}
