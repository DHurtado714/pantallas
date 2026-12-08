import Foundation
import Testing
@testable import PantallasKit

private let twoFloors = [Floor(id: "piso-2", name: "Piso 2"), Floor(id: "piso-3", name: "Piso 3")]

@Suite("Floors")
struct FloorTests {
    private func catalog() -> Catalog {
        Catalog(screens: [
            ScreenRecord(key: "A", name: "A", floorID: "piso-2"),
            ScreenRecord(key: "B", name: "B", floorID: "piso-3"),
            ScreenRecord(key: "C", name: "C"),
        ], floors: twoFloors)
    }

    @Test func defaultsExist() {
        #expect(Catalog().floors == Floor.defaults)
        #expect(Floor.defaults.map(\.name) == ["Piso 1"])
    }

    @Test func oldFileWithoutFloorsFallsBackToDefaults() throws {
        let json = #"{"screens":[{"key":"A","name":"TV","location":"","floor":2}],"sources":[]}"#
        let decoded = try JSONDecoder().decode(Catalog.self, from: Data(json.utf8))
        #expect(decoded.floors == Floor.defaults)
        #expect(decoded.screens.count == 1)
        #expect(decoded.screens[0].floorID == nil)
    }

    @Test func customFloorsRoundTrip() throws {
        var c = Catalog(floors: twoFloors)
        c.addFloor(name: "Sala de eventos")
        let data = try JSONEncoder().encode(c)
        #expect(try JSONDecoder().decode(Catalog.self, from: data) == c)
    }

    @Test func addFloorGeneratesUniqueSlugs() {
        var c = Catalog(floors: twoFloors)
        let r1 = c.addFloor(name: "  Piso 4 ")
        #expect(r1?.id == "piso-4")

        let r2 = c.addFloor(name: "Sala de eventos")
        #expect(r2?.id == "sala-de-eventos")

        let r3 = c.addFloor(name: "Planta Baja")
        #expect(r3?.id == "planta-baja")

        let r4 = c.addFloor(name: "Cocina!")
        #expect(r4?.id == "cocina")

        #expect(c.floors.map(\.name).last == "Cocina!")
        // Slug clash with a different name.
        let r5 = c.addFloor(name: "Piso-4")
        #expect(r5?.id == "piso-4-2")

    }

    @Test func addFloorRejectsEmptyAndDuplicates() {
        var c = Catalog(floors: twoFloors)
        let r6 = c.addFloor(name: "   ")
        #expect(r6 == nil)

        let r7 = c.addFloor(name: "piso 2")
        #expect(r7 == nil)

        let r8 = c.addFloor(name: "PISO 3")
        #expect(r8 == nil)

        #expect(c.floors.count == 2)
    }

    @Test func renameFloor() {
        var c = Catalog(floors: twoFloors)
        let r9 = c.renameFloor(id: "piso-2", to: " Recepción ")
        #expect(r9)

        #expect(c.floors[0].name == "Recepción")
        #expect(c.floors[0].id == "piso-2")
        let r10 = c.renameFloor(id: "piso-2", to: "piso 3")
        #expect(!r10)

        let r11 = c.renameFloor(id: "piso-2", to: "")
        #expect(!r11)

        let r12 = c.renameFloor(id: "nope", to: "X")
        #expect(!r12)

        // Renaming to the same name with different case is allowed (it is its own name).
        let r13 = c.renameFloor(id: "piso-3", to: "PISO 3")
        #expect(r13)

    }

    @Test func removeFloorUnassignsScreens() {
        var c = catalog()
        c.removeFloor(id: "piso-2")
        #expect(c.floors.map(\.id) == ["piso-3"])
        #expect(c.screen(forKey: "A")?.floorID == nil)
        #expect(c.screen(forKey: "B")?.floorID == "piso-3")
        #expect(c.screens.count == 3)
    }

    @Test func moveFloorMatchesArrayMove() {
        var c = Catalog(floors: ["a", "b", "c", "d"].map { Floor(id: $0, name: $0) })
        c.moveFloor(from: 0, to: 3)  // a goes between c and d
        #expect(c.floors.map(\.id) == ["b", "c", "a", "d"])
        c.moveFloor(from: 3, to: 0)
        #expect(c.floors.map(\.id) == ["d", "b", "c", "a"])
        c.moveFloor(from: 1, to: 99)  // clamped to the end
        #expect(c.floors.map(\.id) == ["d", "c", "a", "b"])
        c.moveFloor(from: 2, to: -5)  // clamped to the start
        #expect(c.floors.map(\.id) == ["a", "d", "c", "b"])
        c.moveFloor(from: 9, to: 0)   // invalid source: no-op
        #expect(c.floors.map(\.id) == ["a", "d", "c", "b"])
    }

    @Test func assignRequiresExistingFloor() {
        var c = catalog()
        let r14 = c.assign(screenKey: "C", floorID: "piso-3")
        #expect(r14)

        #expect(c.screen(forKey: "C")?.floorID == "piso-3")
        let r15 = c.assign(screenKey: "C", floorID: "nope")
        #expect(!r15)

        #expect(c.screen(forKey: "C")?.floorID == "piso-3")
        let r16 = c.assign(screenKey: "C", floorID: nil)
        #expect(r16)

        #expect(c.screen(forKey: "C")?.floorID == nil)
        let r17 = c.assign(screenKey: "missing", floorID: nil)
        #expect(!r17)

    }

    @Test func floorLookupAndScreensIn() {
        var c = catalog()
        #expect(c.floor(for: c.screens[0])?.name == "Piso 2")
        #expect(c.floor(for: c.screens[2]) == nil)
        #expect(c.screens(in: "piso-2").map(\.key) == ["A"])
        #expect(c.screens(in: nil).map(\.key) == ["C"])
        c.screens[2].floorID = "ghost"
        #expect(c.floor(for: c.screens[2]) == nil)
        #expect(c.screens(in: nil).map(\.key) == ["C"])
    }

    @Test func newScreensStartWithoutFloor() {
        var catalog = Catalog()
        catalog.register([Device(ip: IPv4Address("10.0.0.39")!, role: .rx, mac: "02000000000A")])
        #expect(catalog.screens.first?.floorID == nil)
    }
}
