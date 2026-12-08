import Foundation
import Testing
@testable import PantallasKit

@Suite("DataExport")
struct DataExportTests {
    private func sample() -> (Catalog, SceneBook) {
        var catalog = Catalog()
        catalog.screens = [ScreenRecord(key: "020000000001", name: "TV 11", location: "Salón 13", floorID: "piso-2")]
        catalog.sources = [SourceRecord(channel: channel("0003"), name: "Presentación", colorIndex: 1)]
        _ = catalog.addFloor(name: "Sala de eventos")
        var book = SceneBook()
        book.add(name: "Reunión", assignments: ["020000000001": channel("0003")])
        return (catalog, book)
    }

    @Test func roundTrips() throws {
        let (catalog, book) = sample()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let data = try DataExporter.encode(catalog: catalog, scenes: book, date: date)
        let bundle = try DataExporter.decode(data)
        #expect(bundle.catalog == catalog)
        #expect(bundle.scenes == book)
        #expect(bundle.version == DataBundle.currentVersion)
        #expect(bundle.exportedAt == date)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\n") && text.contains("2027-"))
    }

    @Test func rejectsFutureVersion() {
        let json = #"{"version": 99, "catalog": {}, "scenes": {"scenes": []}}"#
        #expect(throws: DataExportError.unsupportedVersion(found: 99, supported: DataBundle.currentVersion)) {
            try DataExporter.decode(Data(json.utf8))
        }
    }

    @Test func rejectsGarbage() {
        #expect(throws: DataExportError.invalidFile) { try DataExporter.decode(Data("hola".utf8)) }
        #expect(throws: DataExportError.invalidFile) { try DataExporter.decode(Data(#"{"version": 1, "catalog": 5}"#.utf8)) }
    }

    @Test func decodesOlderMinimalFile() throws {
        let bundle = try DataExporter.decode(Data(#"{"version": 0}"#.utf8))
        #expect(bundle.scenes.scenes.isEmpty)
        #expect(bundle.catalog.floors == Floor.defaults)
    }
}

@Suite("AppSettings compatibility")
struct AppSettingsCompatTests {
    @Test func oldSettingsFileWithoutNewFieldsLoads() throws {
        let json = #"{"launchAtLogin": true, "cardSize": "large", "timeoutSeconds": 5}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.launchAtLogin && settings.cardSize == .large && settings.timeoutSeconds == 5)
        #expect(settings.lastExportDate == nil && settings.lastExportName == nil)
        #expect(settings.seeds.isEmpty && settings.officeNetwork == nil)
    }

    @Test func exportFieldsRoundTrip() throws {
        var settings = AppSettings()
        settings.lastExportDate = Date(timeIntervalSince1970: 1_800_000_000)
        settings.lastExportName = "pantallas-oficina.json"
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(back == settings)
    }

    @Test func seedParsing() {
        #expect(SeedParser.parse("10.0.0.53, 10.0.1.2 ,10.0.0.53") == .success([IPv4Address("10.0.0.53")!, IPv4Address("10.0.1.2")!]))
        #expect(SeedParser.parse("  ") == .failure(.empty))
        #expect(SeedParser.parse("192.168.1.1, 300.1.1.1, abc") == .failure(.invalid(["300.1.1.1", "abc"])))
        #expect(SeedParser.format([IPv4Address("10.0.0.1")!, IPv4Address("10.0.0.2")!]) == "10.0.0.1, 10.0.0.2")
    }

    @Test func gridWidths() {
        #expect(AppSettings.gridMinimumWidth(for: .small) == 170)
        #expect(AppSettings.gridMinimumWidth(for: .large) == 250)
    }
}
