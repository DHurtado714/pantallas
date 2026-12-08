import Foundation

/// Runs one Telnet operation: connect, log in, send the commands, return everything the device printed.
public protocol TelnetTransport: Sendable {
    func run(host: String, commands: [String], timeout: Duration) async throws -> String
}

/// Finds devices on the office network (UDP multicast). Does not work over VPN.
public protocol DeviceDiscovering: Sendable {
    func discover(timeout: Duration) async throws -> [DiscoveredDevice]
}

/// At most N Telnet connections at the same time (4 in the app).
public actor ConnectionLimiter {
    private let limit: Int
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(limit: Int = 4) { self.limit = max(1, limit) }

    public func withPermit<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        await acquire()
        do {
            let value = try await body()
            release()
            return value
        } catch {
            release()
            throw error
        }
    }

    private func acquire() async {
        if active < limit { active += 1; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty { active -= 1 } else { waiters.removeFirst().resume() }
    }
}

public struct AuditEntry: Codable, Sendable, Equatable {
    public var date: Date
    public var host: String
    public var commands: [String]
    public var outcome: String
    public init(date: Date, host: String, commands: [String], outcome: String) {
        self.date = date; self.host = host; self.commands = commands; self.outcome = outcome
    }
}

public protocol AuditSink: Sendable {
    func record(_ entry: AuditEntry) async
}

/// Appends one JSON line per write command batch to a local file.
public actor FileAuditLog: AuditSink {
    private let fileURL: URL
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    public init(fileURL: URL) { self.fileURL = fileURL }

    public func record(_ entry: AuditEntry) {
        guard var line = try? encoder.encode(entry) else { return }
        line.append(0x0A)
        let manager = FileManager.default
        try? manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: fileURL)
        }
    }
}

/// In-memory audit log for tests and previews.
public actor MemoryAuditLog: AuditSink {
    public private(set) var entries: [AuditEntry] = []
    public init() {}
    public func record(_ entry: AuditEntry) { entries.append(entry) }
}
