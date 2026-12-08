import Foundation

public enum DataExportError: Error, Equatable, Sendable, LocalizedError {
    case unsupportedVersion(found: Int, supported: Int)
    case invalidFile

    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let found, let supported):
            "Este archivo es de una versión más nueva (\(found)) que la que entiende esta app (\(supported)). Actualiza Pantallas."
        case .invalidFile:
            "El archivo no es un respaldo válido de Pantallas."
        }
    }
}

/// Names, colors, floors and scenes in one portable file ("Exportar…" / "Importar…").
public struct DataBundle: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    public var exportedAt: Date
    public var catalog: Catalog
    public var scenes: SceneBook

    public init(version: Int = DataBundle.currentVersion, exportedAt: Date = Date(), catalog: Catalog, scenes: SceneBook) {
        self.version = version; self.exportedAt = exportedAt; self.catalog = catalog; self.scenes = scenes
    }

    private enum CodingKeys: String, CodingKey { case version, exportedAt, catalog, scenes }

    /// Older files may lack scenes (or even a date): those fall back to empty/now.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        catalog = try c.decodeIfPresent(Catalog.self, forKey: .catalog) ?? Catalog()
        scenes = try c.decodeIfPresent(SceneBook.self, forKey: .scenes) ?? SceneBook()
    }
}

public enum DataExporter {
    public static func encode(catalog: Catalog, scenes: SceneBook, date: Date = Date()) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(DataBundle(exportedAt: date, catalog: catalog, scenes: scenes))
    }

    /// Throws `DataExportError.unsupportedVersion` for a file from the future and `.invalidFile` for anything unreadable.
    public static func decode(_ data: Data) throws -> DataBundle {
        struct Header: Decodable { var version: Int }
        let header: Header
        do { header = try JSONDecoder().decode(Header.self, from: data) } catch { throw DataExportError.invalidFile }
        guard header.version <= DataBundle.currentVersion else {
            throw DataExportError.unsupportedVersion(found: header.version, supported: DataBundle.currentVersion)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do { return try decoder.decode(DataBundle.self, from: data) } catch { throw DataExportError.invalidFile }
    }
}
