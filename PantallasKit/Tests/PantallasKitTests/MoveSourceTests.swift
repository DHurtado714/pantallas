import Testing
@testable import PantallasKit

@Suite("Catalog.moveSource")
struct MoveSourceTests {
    @Test func movesKeepingNameAndColor() {
        var catalog = Catalog(sources: [SourceRecord(channel: channel("0003"), name: "Mi fuente", colorIndex: 2)])
        let moved = catalog.moveSource(from: channel("0003"), to: channel("0007"))
        #expect(moved)
        #expect(catalog.sources == [SourceRecord(channel: channel("0007"), name: "Mi fuente", colorIndex: 2)])
    }

    @Test func rejectsExistingTargetAndSameChannel() {
        var catalog = Catalog(sources: [SourceRecord(channel: channel("0003"), name: "A", colorIndex: 1),
                                        SourceRecord(channel: channel("0001"), name: "B", colorIndex: 2)])
        let before = catalog
        let clash = catalog.moveSource(from: channel("0003"), to: channel("0001"))
        let same = catalog.moveSource(from: channel("0003"), to: channel("0003"))
        #expect(!clash)
        #expect(!same)
        #expect(catalog == before)
    }

    @Test func createsDefaultRecordWhenOldChannelHadNone() {
        var catalog = Catalog()
        let moved = catalog.moveSource(from: channel("0003"), to: channel("0009"))
        #expect(moved)
        #expect(catalog.sources == [SourceRecord(channel: channel("0009"), name: "Fuente 0003", colorIndex: 3)])
    }
}
