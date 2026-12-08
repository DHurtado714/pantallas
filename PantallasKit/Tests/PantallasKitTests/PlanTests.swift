import Foundation
import Testing
@testable import PantallasKit

@Suite("Plan")
struct PlanTests {
    private func plan() -> FloorPlan { FloorPlan(floorID: "piso-2") }

    @Test func screenKeysInsideAreaUsesCenter() {
        var p = plan()
        let id = p.addArea(name: "A", at: (0, 0), size: (216, 168)).id
        p.place(screenKey: "in", at: (24, 24))
        p.place(screenKey: "out", at: (480, 480))
        #expect(p.screenKeys(insideArea: id) == ["in"])
        #expect(p.screenKeys(insideArea: "nope").isEmpty)
    }

    @Test func snapRoundsToCell() {
        let p = plan()
        #expect(p.snap(11) == 0)
        #expect(p.snap(13) == 24)
        #expect(p.snap(100) == 96)
    }

    @Test func addAreaDefaultsSnappedAndClamped() {
        var p = plan()
        let a = p.addArea(name: "  Recepción ", at: (30, 50))
        #expect(a.name == "Recepción")
        #expect(a.x == 24 && a.y == 48)
        #expect(a.width == 216 && a.height == 168)
        #expect(!a.id.isEmpty && UUID(uuidString: a.id) != nil)
        let far = p.addArea(name: "", at: (5000, 5000))
        #expect(far.name == "Área")
        #expect(far.x + far.width <= PlanGeometry.width)
        #expect(far.y + far.height <= PlanGeometry.height)
        let free = p.addArea(name: "Libre", at: (13, 7), size: (100, 60), snap: false)
        #expect(free.x == 13 && free.y == 7 && free.width == 100 && free.height == 60)
        let tiny = p.addArea(name: "Chico", at: (0, 0), size: (1, 1))
        #expect(tiny.width == 48 && tiny.height == 48)
        #expect(p.areas.count == 4)
    }

    @Test func moveAndResizeAreaStayInCanvas() {
        var p = plan()
        let id = p.addArea(name: "A", at: (0, 0)).id
        let moved = p.moveArea(id: id, to: (-100, 9999))
        #expect(moved?.x == 0)
        #expect((moved?.y ?? 0) + 168 <= PlanGeometry.height)
        let r1 = p.moveArea(id: "nope", to: (0, 0))
        #expect(r1 == nil)

        p.moveArea(id: id, to: (1000, 0))
        let size = p.resizeArea(id: id, to: (2000, 10))
        #expect(size?.width == 384)  // 1000 -> 1400 leaves 400, floored to 16 cells
        #expect(size?.height == 48)
        #expect(p.areas[0].x + p.areas[0].width <= PlanGeometry.width)
        let r2 = p.resizeArea(id: "nope", to: (1, 1))
        #expect(r2 == nil)

    }

    @Test func renameAndRemoveArea() {
        var p = plan()
        let id = p.addArea(name: "A").id
        let r3 = p.renameArea(id: id, to: " Sala ")
        #expect(r3)

        #expect(p.areas[0].name == "Sala")
        let r4 = p.renameArea(id: id, to: "  ")
        #expect(!r4)

        let r5 = p.renameArea(id: "nope", to: "X")
        #expect(!r5)

        p.removeArea(id: id)
        #expect(p.areas.isEmpty)
    }

    @Test func placeSnapsAndClamps() {
        var p = plan()
        let pos = p.place(screenKey: "A", at: (50, 31))
        #expect(pos.x == 48 && pos.y == 24)
        let edge = p.place(screenKey: "B", at: (9999, 9999))
        #expect(edge.x + 96 <= PlanGeometry.width && edge.y + 72 <= PlanGeometry.height)
        #expect(edge.x.truncatingRemainder(dividingBy: 24) == 0)
        var q = plan()
        let neg = q.place(screenKey: "C", at: (-50, -50))
        #expect(neg.x == 0 && neg.y == 0)
        let free = p.place(screenKey: "D", at: (301, 203), snap: false)
        #expect(free.x == 301 && free.y == 203)
    }

    @Test func placeAvoidsOverlapWithNearestFreeSpot() {
        var p = plan()
        p.place(screenKey: "A", at: (240, 240))
        let b = p.place(screenKey: "B", at: (240, 240))
        #expect(b.x != 240 || b.y != 240)
        // All placements are overlap free and B is one cell away on a non-overlapping axis.
        let dx = abs(b.x - 240), dy = abs(b.y - 240)
        #expect(dx >= 96 || dy >= 72)
        #expect(dx <= 96 && dy <= 72)
        // Touching edges is allowed.
        let c = p.place(screenKey: "C", at: (336, 240))
        #expect(c.x == 336 && c.y == 240)
    }

    @Test func movingPlacedScreenReplacesPosition() {
        var p = plan()
        p.place(screenKey: "A", at: (0, 0))
        p.place(screenKey: "A", at: (240, 120))
        #expect(p.placements.count == 1)
        #expect(p.placement(for: "A")?.x == 240)
        // Dropping onto its own old spot does not collide with itself.
        let same = p.place(screenKey: "A", at: (240, 120))
        #expect(same.x == 240 && same.y == 120)
    }

    @Test func placementsNeverOverlap() {
        var p = plan()
        for i in 0..<40 { p.place(screenKey: "S\(i)", at: (500, 300)) }
        for (i, a) in p.placements.enumerated() {
            for b in p.placements[(i + 1)...] {
                let overlap = a.x < b.x + 96 && b.x < a.x + 96 && a.y < b.y + 72 && b.y < a.y + 72
                #expect(!overlap)
            }
        }
        #expect(p.placements.count == 40)
    }

    @Test func unplaceAndUnplaced() {
        var p = plan()
        p.place(screenKey: "B", at: (0, 0))
        #expect(p.unplaced(from: ["C", "B", "A"]) == ["C", "A"])
        p.unplace(screenKey: "B")
        #expect(p.unplaced(from: ["C", "B", "A"]) == ["C", "B", "A"])
    }

    @Test func nudgeMovesOneCellAndClamps() {
        var p = plan()
        p.place(screenKey: "A", at: (0, 0))
        let r = p.nudge(screenKey: "A", dx: 1, dy: 1)
        #expect(r?.x == 24 && r?.y == 24)
        p.nudge(screenKey: "A", dx: -5, dy: -5)
        #expect(p.placement(for: "A")?.x == 0 && p.placement(for: "A")?.y == 0)
        let r6 = p.nudge(screenKey: "ghost", dx: 1, dy: 0)
        #expect(r6 == nil)

        p.place(screenKey: "B", at: (96, 0))
        let blocked = p.nudge(screenKey: "A", dx: 1, dy: 0)
        #expect(blocked?.x == 0)  // would overlap B: stays
        let r7 = p.nudge(screenKey: "B", dx: 0, dy: 1)
        #expect(r7?.y == 24)

    }

    @Test func areaContainingPlacement() {
        var p = plan()
        p.addArea(name: "Pasillo", at: (0, 0), size: (432, 240))
        p.addArea(name: "Sala", at: (48, 48), size: (192, 144))
        let inSala = PlanPlacement(screenKey: "A", x: 72, y: 72)
        #expect(p.area(containing: inSala) == "Sala")  // smallest area wins
        let inPasillo = PlanPlacement(screenKey: "B", x: 288, y: 120)
        #expect(p.area(containing: inPasillo) == "Pasillo")
        #expect(p.area(containing: PlanPlacement(screenKey: "C", x: 900, y: 500)) == nil)
    }

    @Test func placeInRowLaysOutAndWraps() {
        var p = plan()
        let keys = (0..<14).map { "S\($0)" }
        let made = p.placeInRow(screenKeys: keys)
        #expect(made.count == 14)
        #expect(made[0].x == 24 && made[0].y == 24)
        #expect(made[1].x == 144 && made[1].y == 24)  // 96 + 24 gap
        // Row 1 holds floor((1400 - 24 - 96) / 120) + 1 = 11 screens; 12th wraps.
        #expect(made[10].y == 24)
        #expect(made[11].x == 24 && made[11].y == 120)
        for m in made { #expect(m.x + 96 <= PlanGeometry.width) }
    }

    @Test func placeInRowSkipsOccupiedAndAlreadyPlaced() {
        var p = plan()
        p.place(screenKey: "X", at: (144, 24))
        p.place(screenKey: "A", at: (792, 504))
        let made = p.placeInRow(screenKeys: ["A", "B", "C"])
        #expect(made.map(\.screenKey) == ["B", "C"])
        #expect(made[0].x == 24)
        #expect(made[1].x == 264)  // 144 occupied by X, so the slot after it
        #expect(p.placement(for: "A")?.x == 792)
    }

    @Test func placeInRowStopsWhenCanvasIsFull() {
        var p = plan()
        let keys = (0..<500).map { "S\($0)" }
        let made = p.placeInRow(screenKeys: keys)
        #expect(made.count < 500)
        #expect(p.placements.count == made.count)
    }

    @Test func pruneMissing() {
        var p = plan()
        p.place(screenKey: "A", at: (0, 0))
        p.place(screenKey: "B", at: (200, 0))
        p.pruneMissing(validScreenKeys: ["B"])
        #expect(p.placements.map(\.screenKey) == ["B"])
    }

    @Test func documentPlansAndRemoval() {
        var doc = PlanDocument()
        #expect(doc.plan(for: "piso-2").areas.isEmpty)
        var p = doc.plan(for: "piso-2")
        p.addArea(name: "Recepción")
        doc.setPlan(p)
        p.addArea(name: "Otra")
        doc.setPlan(p)
        #expect(doc.plans.count == 1)
        #expect(doc.plan(for: "piso-2").areas.count == 2)
        doc.setPlan(FloorPlan(floorID: "piso-3"))
        doc.removePlan(for: "piso-2")
        #expect(doc.plans.map(\.floorID) == ["piso-3"])
    }
}
