import Foundation
import Testing
@testable import PantallasKit

private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [BackupProgress] = []
    func add(_ p: BackupProgress) { lock.withLock { items.append(p) } }
    var count: Int { lock.withLock { items.count } }
}

@Suite("Backup")
struct BackupTests {
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)")
    }

    @Test func writesFilesAndSummary() async throws {
        let fixture = Fixture.load("rx-10.0.0.53.txt")
        let transport = FakeTransport { host, _ in
            if host == "10.0.0.54" { throw PantallasError.noLoginPrompt(host: host) }
            return fixture
        }
        let service = BackupService(commands: makeCommands(transport))
        let devices = [
            Device(ip: ip("10.0.0.53"), role: .rx, mac: "020000000001", state: "CONNECTED", channel: channel("0003")),
            Device(ip: ip("10.0.0.54"), role: .rx),
            Device(ip: ip("10.0.0.49"), role: .tx, channel: channel("0003")),
            Device(ip: ip("10.0.0.60"), role: .rx, reachability: .unreachable),
        ]
        let base = tempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let progress = ProgressLog()
        let summary = try await service.backupAll(devices: devices, baseDirectory: base, now: now) { progress.add($0) }

        #expect(summary.folder.lastPathComponent == BackupService.folderName(for: now))
        #expect(summary.folder.lastPathComponent.wholeMatch(of: /\d{4}-\d{2}-\d{2}_\d{2}-\d{2}/) != nil)
        #expect(summary.okCount == 2 && summary.failedCount == 1 && summary.skippedCount == 1)
        let rxFile = summary.folder.appendingPathComponent("RX-10.0.0.53.txt")
        #expect(try String(contentsOf: rxFile, encoding: .utf8) == fixture.replacingOccurrences(of: "\r", with: ""))
        #expect(FileManager.default.fileExists(atPath: summary.folder.appendingPathComponent("TX-10.0.0.49.txt").path))
        #expect(!FileManager.default.fileExists(atPath: summary.folder.appendingPathComponent("RX-10.0.0.54.txt").path))
        #expect(!FileManager.default.fileExists(atPath: summary.folder.appendingPathComponent("RX-10.0.0.60.txt").path))

        let data = try Data(contentsOf: summary.folder.appendingPathComponent("resumen.json"))
        let decoded = try JSONDecoder().decode([BackupEntry].self, from: data)
        #expect(decoded == summary.entries)
        #expect(decoded[0].rol == "rx" && decoded[0].canal == "0003" && decoded[0].mac == "02:00:00:00:00:01"
                && decoded[0].estado == "CONNECTED" && decoded[0].respaldo == "ok")
        #expect(decoded[1].respaldo.hasPrefix("error: "))
        #expect(decoded[2].rol == "tx")
        #expect(decoded[3].respaldo == "omitido: sin conexión")
        #expect(progress.count == 7)  // 3 contacted x (started + finished) + 1 skipped (finished)
        // Reads only, and the unreachable device is never contacted.
        #expect(transport.calls.allSatisfy { $0.host != "10.0.0.60" })
        #expect(transport.calls.allSatisfy { $0.commands == ["cat /etc/version", "lmparam dump", "astparam dump"] })
    }

    @Test func throwsWhenBaseDirectoryCannotBeCreated() async throws {
        let base = tempDir()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let blocker = base.appendingPathComponent("file")
        try Data().write(to: blocker)
        let service = BackupService(commands: makeCommands(FakeTransport()))
        await #expect(throws: (any Error).self) {
            _ = try await service.backupAll(devices: [], baseDirectory: blocker.appendingPathComponent("sub"),
                                            now: Date()) { _ in }
        }
    }
}
