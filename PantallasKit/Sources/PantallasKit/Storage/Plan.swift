import Foundation

/// Plan units are points on a 24 pt grid.
public enum PlanGeometry {
    public static let cellSize: Double = 24
    public static let width: Double = 1400
    public static let height: Double = 700
    public static let tvWidth: Double = 96   // 4 cells
    public static let tvHeight: Double = 72  // 3 cells
    public static let minAreaWidth: Double = 48
    public static let minAreaHeight: Double = 48
    public static let defaultAreaWidth: Double = 216   // 9 cells
    public static let defaultAreaHeight: Double = 168  // 7 cells
}

public struct PlanArea: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(id: String = UUID().uuidString, name: String, x: Double, y: Double, width: Double, height: Double) {
        self.id = id; self.name = name; self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public struct PlanPlacement: Codable, Sendable, Hashable {
    public var screenKey: String
    public var x: Double
    public var y: Double
    public init(screenKey: String, x: Double, y: Double) { self.screenKey = screenKey; self.x = x; self.y = y }
}

/// The canvas of one floor: named rectangles plus positioned screens.
public struct FloorPlan: Codable, Sendable, Hashable {
    public var floorID: String
    public var areas: [PlanArea] = []
    public var placements: [PlanPlacement] = []
    public init(floorID: String, areas: [PlanArea] = [], placements: [PlanPlacement] = []) {
        self.floorID = floorID; self.areas = areas; self.placements = placements
    }

    // MARK: Geometry helpers

    /// Rounds to the nearest grid cell.
    public func snap(_ value: Double) -> Double {
        (value / PlanGeometry.cellSize).rounded() * PlanGeometry.cellSize
    }

    private func floorToCell(_ value: Double) -> Double {
        (value / PlanGeometry.cellSize).rounded(.down) * PlanGeometry.cellSize
    }

    private func clamp(_ value: Double, max upper: Double, snap: Bool) -> Double {
        let top = snap ? floorToCell(upper) : upper
        return min(max(value, 0), max(top, 0))
    }

    private func clampedTV(_ x: Double, _ y: Double, snap: Bool) -> (x: Double, y: Double) {
        (clamp(x, max: PlanGeometry.width - PlanGeometry.tvWidth, snap: snap),
         clamp(y, max: PlanGeometry.height - PlanGeometry.tvHeight, snap: snap))
    }

    private func overlapsTV(_ x: Double, _ y: Double, ignoring key: String?) -> Bool {
        placements.contains { other in
            other.screenKey != key
                && x < other.x + PlanGeometry.tvWidth && other.x < x + PlanGeometry.tvWidth
                && y < other.y + PlanGeometry.tvHeight && other.y < y + PlanGeometry.tvHeight
        }
    }

    // MARK: Areas

    /// Adds an area (name trimmed, empty becomes "Área"). Position and size are snapped when `snap`, then kept in the canvas.
    @discardableResult
    public mutating func addArea(name: String, at origin: (x: Double, y: Double) = (0, 0),
                                 size: (width: Double, height: Double) = (PlanGeometry.defaultAreaWidth, PlanGeometry.defaultAreaHeight),
                                 snap: Bool = true) -> PlanArea {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let (w, h) = fitSize(size.width, size.height, x: 0, y: 0, snap: snap)
        let x = clamp(snap ? self.snap(origin.x) : origin.x, max: PlanGeometry.width - w, snap: snap)
        let y = clamp(snap ? self.snap(origin.y) : origin.y, max: PlanGeometry.height - h, snap: snap)
        let area = PlanArea(name: clean.isEmpty ? "Área" : clean, x: x, y: y, width: w, height: h)
        areas.append(area)
        return area
    }

    @discardableResult
    public mutating func moveArea(id: String, to origin: (x: Double, y: Double), snap: Bool = true) -> (x: Double, y: Double)? {
        guard let i = areas.firstIndex(where: { $0.id == id }) else { return nil }
        areas[i].x = clamp(snap ? self.snap(origin.x) : origin.x, max: PlanGeometry.width - areas[i].width, snap: snap)
        areas[i].y = clamp(snap ? self.snap(origin.y) : origin.y, max: PlanGeometry.height - areas[i].height, snap: snap)
        return (areas[i].x, areas[i].y)
    }

    /// Resizes keeping the origin: at least the minimum size, at most what fits in the canvas.
    @discardableResult
    public mutating func resizeArea(id: String, to size: (width: Double, height: Double), snap: Bool = true) -> (width: Double, height: Double)? {
        guard let i = areas.firstIndex(where: { $0.id == id }) else { return nil }
        let (w, h) = fitSize(size.width, size.height, x: areas[i].x, y: areas[i].y, snap: snap)
        areas[i].width = w; areas[i].height = h
        return (w, h)
    }

    private func fitSize(_ w: Double, _ h: Double, x: Double, y: Double, snap: Bool) -> (Double, Double) {
        var width = max(snap ? self.snap(w) : w, PlanGeometry.minAreaWidth)
        var height = max(snap ? self.snap(h) : h, PlanGeometry.minAreaHeight)
        var maxW = PlanGeometry.width - x, maxH = PlanGeometry.height - y
        if snap { maxW = floorToCell(maxW); maxH = floorToCell(maxH) }
        width = min(width, max(maxW, PlanGeometry.minAreaWidth))
        height = min(height, max(maxH, PlanGeometry.minAreaHeight))
        return (width, height)
    }

    /// Returns false when the id is unknown or the name is empty after trimming.
    @discardableResult
    public mutating func renameArea(id: String, to name: String) -> Bool {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = areas.firstIndex(where: { $0.id == id }) else { return false }
        areas[i].name = clean
        return true
    }

    public mutating func removeArea(id: String) { areas.removeAll { $0.id == id } }

    /// Name of the area containing the screen's center (the smallest one when areas nest), else nil.
    public func area(containing placement: PlanPlacement) -> String? {
        let cx = placement.x + PlanGeometry.tvWidth / 2, cy = placement.y + PlanGeometry.tvHeight / 2
        return areas
            .filter { cx >= $0.x && cx < $0.x + $0.width && cy >= $0.y && cy < $0.y + $0.height }
            .min { $0.width * $0.height < $1.width * $1.height }?.name
    }

    /// Screens whose center lies inside the given area (used to warn before deleting an area).
    public func screenKeys(insideArea id: String) -> [String] {
        guard let area = areas.first(where: { $0.id == id }) else { return [] }
        return placements.filter { p in
            let cx = p.x + PlanGeometry.tvWidth / 2, cy = p.y + PlanGeometry.tvHeight / 2
            return cx >= area.x && cx < area.x + area.width && cy >= area.y && cy < area.y + area.height
        }.map(\.screenKey)
    }

    // MARK: Screens

    public func placement(for screenKey: String) -> PlanPlacement? { placements.first { $0.screenKey == screenKey } }

    /// Places (or moves) a screen. If the target overlaps another screen, the nearest free spot in grid-cell steps is used.
    /// If the canvas has no free spot at all, the clamped target is used even if it overlaps.
    @discardableResult
    public mutating func place(screenKey: String, at target: (x: Double, y: Double), snap: Bool = true) -> (x: Double, y: Double) {
        let start = clampedTV(snap ? self.snap(target.x) : target.x, snap ? self.snap(target.y) : target.y, snap: snap)
        let spot = nearestFreeSpot(to: start, ignoring: screenKey) ?? start
        if let i = placements.firstIndex(where: { $0.screenKey == screenKey }) {
            placements[i].x = spot.x; placements[i].y = spot.y
        } else {
            placements.append(PlanPlacement(screenKey: screenKey, x: spot.x, y: spot.y))
        }
        return spot
    }

    private func nearestFreeSpot(to start: (x: Double, y: Double), ignoring key: String?) -> (x: Double, y: Double)? {
        if !overlapsTV(start.x, start.y, ignoring: key) { return start }
        let cell = PlanGeometry.cellSize
        let maxX = PlanGeometry.width - PlanGeometry.tvWidth, maxY = PlanGeometry.height - PlanGeometry.tvHeight
        let maxRing = Int(max(PlanGeometry.width, PlanGeometry.height) / cell) + 1
        for ring in 1...maxRing {
            var best: (x: Double, y: Double, d: Double)?
            for dy in -ring...ring {
                for dx in -ring...ring where max(abs(dx), abs(dy)) == ring {
                    let x = start.x + Double(dx) * cell, y = start.y + Double(dy) * cell
                    guard x >= 0, y >= 0, x <= maxX, y <= maxY, !overlapsTV(x, y, ignoring: key) else { continue }
                    let d = Double(dx * dx + dy * dy)
                    // Ties: smaller y, then smaller x, for deterministic results.
                    if let b = best, d > b.d || (d == b.d && (y, x) >= (b.y, b.x)) { continue }
                    best = (x, y, d)
                }
            }
            if let best { return (best.x, best.y) }
        }
        return nil
    }

    public mutating func unplace(screenKey: String) { placements.removeAll { $0.screenKey == screenKey } }

    /// Moves a placed screen by whole cells (arrow keys). Stays in the canvas; a move onto another screen is refused.
    /// Returns the final position, or nil when the screen is not placed.
    @discardableResult
    public mutating func nudge(screenKey: String, dx: Int, dy: Int) -> (x: Double, y: Double)? {
        guard let i = placements.firstIndex(where: { $0.screenKey == screenKey }) else { return nil }
        let current = placements[i]
        let moved = clampedTV(current.x + Double(dx) * PlanGeometry.cellSize, current.y + Double(dy) * PlanGeometry.cellSize, snap: false)
        if overlapsTV(moved.x, moved.y, ignoring: screenKey) { return (current.x, current.y) }
        placements[i].x = moved.x; placements[i].y = moved.y
        return moved
    }

    /// "Colocar en fila": lays out screens that are not placed yet left to right with a one-cell gap, wrapping to the
    /// next row at the canvas edge and skipping occupied spots. Screens that do not fit stay unplaced.
    /// Returns the placements it made.
    @discardableResult
    public mutating func placeInRow(screenKeys: [String],
                                    startingAt start: (x: Double, y: Double) = (PlanGeometry.cellSize, PlanGeometry.cellSize)) -> [PlanPlacement] {
        let origin = clampedTV(snap(start.x), snap(start.y), snap: true)
        let stepX = PlanGeometry.tvWidth + PlanGeometry.cellSize, stepY = PlanGeometry.tvHeight + PlanGeometry.cellSize
        var x = origin.x, y = origin.y
        var made: [PlanPlacement] = []
        for key in screenKeys where placement(for: key) == nil {
            var found = false
            while y + PlanGeometry.tvHeight <= PlanGeometry.height {
                if x + PlanGeometry.tvWidth > PlanGeometry.width { x = origin.x; y += stepY; continue }
                if overlapsTV(x, y, ignoring: nil) { x += stepX; continue }
                let p = PlanPlacement(screenKey: key, x: x, y: y)
                placements.append(p); made.append(p)
                x += stepX
                found = true
                break
            }
            if !found { break }
        }
        return made
    }

    /// Keys not placed on this plan, preserving the input order.
    public func unplaced(from allScreenKeys: [String]) -> [String] {
        let placed = Set(placements.map(\.screenKey))
        return allScreenKeys.filter { !placed.contains($0) }
    }

    /// Drops placements of screens that no longer exist.
    public mutating func pruneMissing(validScreenKeys: Set<String>) {
        placements.removeAll { !validScreenKeys.contains($0.screenKey) }
    }
}

/// All floor plans. The `plan` section of the config file.
public struct PlanDocument: Codable, Sendable, Equatable {
    public var plans: [FloorPlan] = []
    public init(plans: [FloorPlan] = []) { self.plans = plans }

    /// The plan of a floor, or an empty one when none was saved yet.
    public func plan(for floorID: String) -> FloorPlan {
        plans.first { $0.floorID == floorID } ?? FloorPlan(floorID: floorID)
    }

    public mutating func setPlan(_ plan: FloorPlan) {
        if let i = plans.firstIndex(where: { $0.floorID == plan.floorID }) { plans[i] = plan } else { plans.append(plan) }
    }

    public mutating func removePlan(for floorID: String) { plans.removeAll { $0.floorID == floorID } }
}
