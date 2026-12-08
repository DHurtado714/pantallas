import Foundation

public struct BackupProgress: Sendable, Equatable {
    public enum Phase: Sendable, Equatable { case started, finished(String) }
    public var ip: IPv4Address
    public var index: Int
    public var total: Int
    public var phase: Phase
}

public struct BackupEntry: Sendable, Equatable, Codable {
    public var ip: String
    public var rol: String
    public var canal: String?
    public var estado: String?
    public var mac: String?
    /// "ok", "omitido: sin conexión" or "error: ...".
    public var respaldo: String
}

public struct BackupSummary: Sendable, Equatable {
    public var folder: URL
    public var okCount: Int
    public var failedCount: Int
    public var skippedCount: Int
    public var entries: [BackupEntry]
}

/// Reads only: never writes to a device.
public actor BackupService {
    private let commands: CommandService

    public init(commands: CommandService) { self.commands = commands }

    /// "yyyy-MM-dd_HH-mm", POSIX locale, Gregorian calendar, current time zone.
    public static func folderName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        return formatter.string(from: date)
    }

    public func backupAll(
        devices: [Device], baseDirectory: URL, now: Date,
        onProgress: @Sendable (BackupProgress) -> Void
    ) async throws -> BackupSummary {
        let folder = baseDirectory.appendingPathComponent(Self.folderName(for: now), isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var entries: [BackupEntry] = []
        var ok = 0, failed = 0, skipped = 0
        for (offset, device) in devices.enumerated() {
            let role = device.role == .tx ? "TX" : "RX"
            var entry = BackupEntry(ip: device.ip.description, rol: role.lowercased(), canal: device.channel?.rawValue,
                                    estado: device.state, mac: device.displayMAC, respaldo: "ok")
            if device.reachability == .unreachable {
                entry.respaldo = "omitido: sin conexión"
                skipped += 1
            } else {
                onProgress(BackupProgress(ip: device.ip, index: offset + 1, total: devices.count, phase: .started))
                do {
                    let text = try await commands.backup(host: device.ip)
                    try text.write(to: folder.appendingPathComponent("\(role)-\(device.ip).txt"),
                                   atomically: true, encoding: .utf8)
                    ok += 1
                } catch {
                    entry.respaldo = "error: \(error)"
                    failed += 1
                }
            }
            entries.append(entry)
            onProgress(BackupProgress(ip: device.ip, index: offset + 1, total: devices.count,
                                      phase: .finished(entry.respaldo)))
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(entries).write(to: folder.appendingPathComponent("resumen.json"), options: .atomic)
        return BackupSummary(folder: folder, okCount: ok, failedCount: failed, skippedCount: skipped, entries: entries)
    }
}
