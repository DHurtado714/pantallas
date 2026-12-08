import Foundation

/// Everything the app remembers, in one file: `Application Support/Pantallas/config.json`.
public struct AppConfig: Codable, Sendable, Equatable {
    public var settings: AppSettings
    public var catalog: Catalog
    public var scenes: SceneBook
    public var plan: PlanDocument

    public static let fileName = "config.json"

    public init(settings: AppSettings = AppSettings(), catalog: Catalog = Catalog(), scenes: SceneBook = SceneBook(),
                plan: PlanDocument = PlanDocument()) {
        self.settings = settings; self.catalog = catalog; self.scenes = scenes; self.plan = plan
    }

    private enum CodingKeys: String, CodingKey { case settings, catalog, scenes, plan }

    /// Every section is optional, so a hand written file can hold only what it needs.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
        catalog = try c.decodeIfPresent(Catalog.self, forKey: .catalog) ?? Catalog()
        scenes = try c.decodeIfPresent(SceneBook.self, forKey: .scenes) ?? SceneBook()
        plan = try c.decodeIfPresent(PlanDocument.self, forKey: .plan) ?? PlanDocument()
    }
}

/// One section of the config file, read and written on its own.
public struct SectionStore<Value: Codable & Sendable>: Sendable {
    private let file: JSONStore<AppConfig>
    private let section: WritableKeyPath<AppConfig, Value> & Sendable

    public init(file: JSONStore<AppConfig>, section: WritableKeyPath<AppConfig, Value> & Sendable) {
        self.file = file
        self.section = section
    }

    /// nil when there is no config file yet.
    public func load() async throws -> Value? { try await file.load()?[keyPath: section] }

    public func save(_ value: Value) async throws {
        let section = section
        try await file.update(or: AppConfig()) { $0[keyPath: section] = value }
    }
}
