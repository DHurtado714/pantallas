import Foundation
import Testing
@testable import PantallasKit

private func tempFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("pantallas-tests-\(UUID().uuidString)/data.json")
}

@Suite("JSONStore")
struct JSONStoreTests {
    @Test func roundTripsCatalogAndSettings() async throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = JSONStore<Catalog>(fileURL: url)
        #expect(try await store.load() == nil)

        var catalog = Catalog()
        catalog.screens = [ScreenRecord(key: "020000000001", name: "TV 11", location: "Salón 13", floorID: "piso-2")]
        catalog.sources = [SourceRecord(channel: channel("0003"), name: "Presentación Piso 2", colorIndex: 1)]
        try await store.save(catalog)
        #expect(try await store.load() == catalog)

        let settingsStore = JSONStore<AppSettings>(fileURL: tempFile())
        var settings = AppSettings()
        settings.cardSize = .large
        settings.timeoutSeconds = 5
        try await settingsStore.save(settings)
        #expect(try await settingsStore.load() == settings)
    }

    @Test func fileHasVersionEnvelope() async throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try await JSONStore<Catalog>(fileURL: url, version: 3).save(Catalog())
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(json["version"] as? Int == 3)
        #expect(json["value"] != nil)
    }

    @Test func newerFileVersionThrowsInsteadOfOverwriting() async throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try await JSONStore<Catalog>(fileURL: url, version: 2).save(Catalog())
        await #expect(throws: PantallasError.unsupportedStorageVersion(found: 2, supported: 1)) {
            _ = try await JSONStore<Catalog>(fileURL: url, version: 1).load()
        }
    }

    @Test func unreadableFileIsCopiedBeforeAnySave() async throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        let store = JSONStore<Catalog>(fileURL: url)
        await #expect(throws: (any Error).self) { _ = try await store.load() }
        let copies = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
            .filter { $0.contains("unreadable") }
        #expect(copies.count == 1)
        let copy = url.deletingLastPathComponent().appendingPathComponent(copies[0])
        #expect(try String(contentsOf: copy, encoding: .utf8) == "not json")
    }

    @Test func corruptFileThrows() async throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        await #expect(throws: (any Error).self) { _ = try await JSONStore<Catalog>(fileURL: url).load() }
    }
}

@Suite("Catalog defaults")
struct CatalogTests {
    private func devices() -> [Device] {
        [
            Device(ip: ip("10.0.0.39"), role: .rx, mac: "02000000000A"),
            Device(ip: ip("10.0.1.2"), role: .rx, mac: "020000000002"),
            Device(ip: ip("10.1.1.5"), role: .rx),
            Device(ip: ip("10.0.0.49"), role: .tx, channel: channel("0003")),
            Device(ip: ip("10.0.1.1"), role: .tx, channel: channel("0001")),
            Device(ip: ip("10.0.0.99"), role: .tx),
        ]
    }

    @Test func firstLaunchNamesAndFloors() {
        var catalog = Catalog()
        catalog.register(devices())
        #expect(catalog.screen(forKey: "02000000000A")?.name == "RX .0.39")
        #expect(catalog.screen(forKey: "02000000000A")?.floorID == nil)
        #expect(catalog.screen(forKey: "020000000002")?.name == "RX .1.2")
        #expect(catalog.screen(forKey: "020000000002")?.floorID == nil)
        #expect(catalog.screen(forKey: "ip-10.1.1.5")?.floorID == nil)
        #expect(catalog.source(for: channel("0003"))?.name == "Fuente 0003")
        #expect(catalog.source(for: channel("0001"))?.name == "Fuente 0001")
        #expect(catalog.source(for: channel("0003"))?.colorIndex == 3)
        #expect(catalog.sources.count == 2)
        #expect(catalog.screens.count == 3)
    }

    @Test func registeringAgainNeverOverwritesUserEdits() {
        var catalog = Catalog()
        catalog.register(devices())
        catalog.screens[0].name = "TV 11"
        catalog.screens[0].location = "Salón 13"
        catalog.sources[0].name = "Sala"
        catalog.register(devices())
        #expect(catalog.screens[0].name == "TV 11")
        #expect(catalog.screens[0].location == "Salón 13")
        #expect(catalog.sources[0].name == "Sala")
        #expect(catalog.screens.count == 3)
    }

    @Test func renameWhileUnreachableSurvivesTheDeviceComingOnline() {
        var catalog = Catalog()
        let offline = Device(ip: ip("10.0.0.45"), role: .rx, reachability: .unreachable, origins: [.known])
        catalog.update(offline) { $0.name = "TV 5"; $0.location = "Sala" }
        #expect(catalog.screen(for: offline)?.name == "TV 5")
        let online = Device(ip: ip("10.0.0.45"), role: .rx, mac: "02000000000B")
        catalog.register([online])
        #expect(catalog.screens.count == 1)
        #expect(catalog.screen(for: online)?.name == "TV 5")
        #expect(catalog.screens[0].key == "02000000000B")
    }

    @Test func unreachablePlaceholdersAreNotRegisteredOnTheirOwn() {
        var catalog = Catalog()
        catalog.register([Device(ip: ip("10.0.0.45"), role: .rx, reachability: .unreachable, origins: [.known])])
        #expect(catalog.screens.isEmpty)
    }

    @Test func unknownChannelGetsGenericSource() {
        var catalog = Catalog()
        catalog.register([Device(ip: ip("10.0.0.60"), role: .tx, channel: channel("0007"))])
        #expect(catalog.sources.first?.name == "Fuente 0007")
        #expect(catalog.sources.first?.colorIndex == 1)
    }

    @Test func defaultSettingsCarryNoOfficeData() {
        let settings = AppSettings()
        #expect(settings.officeNetwork == nil && settings.officeGateway == nil)
        #expect(settings.seeds.isEmpty && settings.knownDevices.isEmpty)
        #expect(settings.timeoutSeconds == 8)
        #expect(settings.confirmBeforeRestart)
    }
}

@Suite("Config file")
struct ConfigFileTests {
    private func temporaryConfig() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("pantallas-\(UUID().uuidString)/config.json")
    }

    @Test func sectionsShareOneFileWithoutOverwritingEachOther() async throws {
        let url = temporaryConfig()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = JSONStore<AppConfig>(fileURL: url)
        let settingsStore = SectionStore(file: file, section: \.settings)
        let sceneStore = SectionStore(file: file, section: \.scenes)
        #expect(try await settingsStore.load() == nil)

        var settings = AppSettings()
        settings.officeNetwork = Subnet("10.0.0.0/20")
        var book = SceneBook()
        book.add(name: "A", assignments: ["020000000001": channel("0003")])
        let (savedSettings, savedBook) = (settings, book)
        async let first: Void = settingsStore.save(savedSettings)
        async let second: Void = sceneStore.save(savedBook)
        _ = try await (first, second)

        #expect(try await settingsStore.load() == settings)
        #expect(try await sceneStore.load() == book)
        #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == ["config.json"])
    }

    @Test func handWrittenPartialFileLoads() async throws {
        let url = temporaryConfig()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"version": 1, "value": {"settings": {"seeds": ["10.0.0.20"]}}}"#.utf8).write(to: url)
        let config = try await JSONStore<AppConfig>(fileURL: url).load()
        #expect(config?.settings.seeds.map(\.description) == ["10.0.0.20"])
        #expect(config?.catalog == Catalog())
    }
}
