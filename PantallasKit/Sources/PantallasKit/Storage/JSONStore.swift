import Foundation

private struct Envelope<Value: Codable & Sendable>: Codable, Sendable {
    var version: Int
    var value: Value
}

/// One JSON file holding a `{version, value}` envelope. Writes are atomic.
public actor JSONStore<Value: Codable & Sendable> {
    private let fileURL: URL
    private let version: Int

    public init(fileURL: URL, version: Int = 1) {
        self.fileURL = fileURL
        self.version = version
    }

    /// `Application Support/Pantallas`
    public static func defaultDirectory() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Pantallas", isDirectory: true)
    }

    /// Returns nil when the file does not exist. Throws on corrupt data or a newer file version; before throwing it
    /// copies the unreadable file to `<name>.unreadable-<timestamp>` so the next save cannot destroy the user's data.
    public func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let envelope = try JSONDecoder().decode(Envelope<Value>.self, from: Data(contentsOf: fileURL))
            guard envelope.version <= version else {
                throw PantallasError.unsupportedStorageVersion(found: envelope.version, supported: version)
            }
            return envelope.value
        } catch {
            keepUnreadableCopy()
            throw error
        }
    }

    /// The bytes `save` writes.
    static func encode(_ value: Value, version: Int) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Envelope(version: version, value: value))
    }

    private func keepUnreadableCopy() {
        let stamp = String(Int(Date().timeIntervalSince1970))
        let backup = fileURL.deletingLastPathComponent()
            .appendingPathComponent("\(fileURL.lastPathComponent).unreadable-\(stamp)")
        try? FileManager.default.copyItem(at: fileURL, to: backup)
    }

    /// Read-modify-write in one actor turn, so two sections saved at once cannot lose each other. An unreadable file
    /// has already been copied aside by `load()`, so starting again from `fallback` is safe.
    public func update(or fallback: Value, _ change: @Sendable (inout Value) -> Void) throws {
        var value = (try? load()) ?? fallback
        change(&value)
        try save(value)
    }

    public func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encode(value, version: version).write(to: fileURL, options: .atomic)
    }
}
