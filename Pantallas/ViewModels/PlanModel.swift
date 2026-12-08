import Foundation
import Observation
import PantallasKit

/// State of the floor plan canvas: the saved `PlanDocument`, edit mode, undo, zoom and the plan selection.
/// Screens come from `AppModel` (keys are `Device.stableKey`); it never touches the network.
@MainActor @Observable
final class PlanModel {
    static let zoomRange: ClosedRange<Double> = 0.5...2.0

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var undoStack = UndoStack<FloorPlan>(limit: 50)
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private(set) var document = PlanDocument()
    private(set) var loaded = false
    private(set) var canUndo = false

    var isEditing = false
    var snapEnabled = true
    var zoom: Double = 1.0
    var selectedAreaID: String?
    /// Dialog state (the alerts live in `PlanView`).
    var addingArea = false
    var renamingAreaID: String?
    var pendingDeleteAreaID: String?
    /// Screen key being dragged out of the "Sin ubicar" panel.
    var draggingKey: String?

    @ObservationIgnored private var importObserver: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
        // Posted by data import / its undo (`Notification.Name.pantallasDataImported`); matched by name so this tree builds without the symbol.
        importObserver = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .pantallasDataImported).map({ _ in () }) {
                await self?.reload()
            }
        }
    }

    deinit { importObserver?.cancel() }

    // MARK: Floor

    /// The floor being shown: the shared `AppModel.planFloorID` if it still exists, else the first floor.
    var floorID: String? {
        if let id = app.planFloorID, app.floors.contains(where: { $0.id == id }) { return id }
        return app.floors.first?.id
    }

    var floor: Floor? { app.floor(id: floorID) }

    func selectFloor(_ id: String?) {
        guard id != floorID else { return }
        app.planFloorID = id
        resetEditSession()
    }

    var plan: FloorPlan { floorID.map { document.plan(for: $0) } ?? FloorPlan(floorID: "") }

    // MARK: Screens

    private var screens: [ScreenItem] { app.allScreens }

    func screen(forKey key: String) -> ScreenItem? { screens.first { $0.device.stableKey == key } }

    /// Placed screens of the current plan with their position, in placement order.
    var placedScreens: [(item: ScreenItem, placement: PlanPlacement)] {
        let byKey = Dictionary(screens.map { ($0.device.stableKey, $0) }, uniquingKeysWith: { first, _ in first })
        return plan.placements.compactMap { p in byKey[p.screenKey].map { ($0, p) } }
    }

    /// "Sin ubicar": screens of this floor not on the plan, then screens that have no floor at all.
    var unplacedOnFloor: [ScreenItem] { unplaced { $0.floorID == floorID } }
    var unplacedWithoutFloor: [ScreenItem] { unplaced { $0.floorID == nil } }
    var unplacedCount: Int { unplacedOnFloor.count + unplacedWithoutFloor.count }

    private func unplaced(where belongs: (ScreenItem) -> Bool) -> [ScreenItem] {
        let candidates = screens.filter(belongs)
        let free = Set(plan.unplaced(from: candidates.map { $0.device.stableKey }))
        return candidates.filter { free.contains($0.device.stableKey) }
    }

    var hasContent: Bool { !plan.areas.isEmpty || !plan.placements.isEmpty }

    // MARK: Load / save / housekeeping

    func load() async {
        guard !loaded else { return }
        if let saved = try? await app.services.planStore.load() { document = saved }
        loaded = true
        reconcile()
    }

    /// Drops placements of screens that no longer exist and plans of deleted floors. Call after refreshes and floor edits.
    func reconcile() {
        guard loaded else { return }
        pruneOrphanPlans()
        guard app.hasSearched, !app.isLoading, !app.devices.isEmpty else { return }
        let valid = Set(app.devices.filter { $0.role == .rx }.map(\.stableKey)).union(app.catalog.screens.map(\.key))
        var changed = document
        for i in changed.plans.indices { changed.plans[i].pruneMissing(validScreenKeys: valid) }
        if changed != document { document = changed; scheduleSave() }
    }

    private func pruneOrphanPlans() {
        let ids = Set(app.floors.map(\.id))
        let orphans = document.plans.map(\.floorID).filter { !ids.contains($0) }
        guard !orphans.isEmpty else { return }
        // `AppModel.removeFloor` already removed these from plan.json; only forget them in memory, never write them back.
        for id in orphans { document.removePlan(for: id) }
    }

    /// Reloads plan.json (after a data import or its undo).
    func reload() async {
        saveTask?.cancel()
        loaded = false
        undoStack.clear()
        canUndo = false
        selectedAreaID = nil
        document = PlanDocument()
        await load()
    }

    private func scheduleSave() {
        pruneOrphanPlans()
        saveTask?.cancel()
        let store = app.services.planStore
        let snapshot = document
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            try? await store.save(snapshot)
        }
    }

    // MARK: Editing

    func startEditing() { isEditing = true }

    func finishEditing() {
        isEditing = false
        resetEditSession()
    }

    private func resetEditSession() {
        undoStack.clear()
        canUndo = false
        selectedAreaID = nil
    }

    /// Applies one edit to the current floor's plan; the previous state is pushed to the undo stack first.
    @discardableResult
    func edit(_ change: (inout FloorPlan) -> Void) -> Bool {
        guard let id = floorID else { return false }
        let before = document.plan(for: id)
        var after = before
        change(&after)
        guard after != before else { return false }
        undoStack.push(before)
        canUndo = true
        document.setPlan(after)
        scheduleSave()
        return true
    }

    func undo() {
        guard let previous = undoStack.pop() else { return }
        canUndo = !undoStack.isEmpty
        document.setPlan(previous)
        if let id = selectedAreaID, !previous.areas.contains(where: { $0.id == id }) { selectedAreaID = nil }
        scheduleSave()
    }

    // MARK: Plan operations

    /// Index-based offset so successive new areas do not stack exactly on top of each other.
    func addArea(named name: String) {
        var createdID: String?
        edit { plan in
            let step = Double(plan.areas.count % 8) * PlanGeometry.cellSize
            let origin = PlanGeometry.cellSize + step
            createdID = plan.addArea(name: name, at: (origin, origin), snap: true).id
        }
        selectedAreaID = createdID
        app.selection = []
    }

    func moveArea(id: String, to origin: (x: Double, y: Double), snapped: Bool) {
        edit { $0.moveArea(id: id, to: origin, snap: snapped) }
    }

    func resizeArea(id: String, to size: (width: Double, height: Double), snapped: Bool) {
        edit { $0.resizeArea(id: id, to: size, snap: snapped) }
    }

    func renameArea(id: String, to name: String) { edit { $0.renameArea(id: id, to: name) } }

    func removeArea(id: String) {
        edit { $0.removeArea(id: id) }
        if selectedAreaID == id { selectedAreaID = nil }
    }

    func screenCount(inArea id: String) -> Int { plan.screenKeys(insideArea: id).count }

    func place(key: String, at origin: (x: Double, y: Double), snapped: Bool) {
        edit { $0.place(screenKey: key, at: origin, snap: snapped) }
    }

    func unplace(keys: [String]) { edit { plan in keys.forEach { plan.unplace(screenKey: $0) } } }

    func placeUnplacedInRow() {
        let keys = (unplacedOnFloor + unplacedWithoutFloor).map { $0.device.stableKey }
        edit { $0.placeInRow(screenKeys: keys) }
    }

    /// Arrow keys: moves the selected area or screens by whole cells.
    func nudgeSelection(dx: Int, dy: Int) {
        if let id = selectedAreaID, let area = plan.areas.first(where: { $0.id == id }) {
            let cell = PlanGeometry.cellSize
            moveArea(id: id, to: (area.x + Double(dx) * cell, area.y + Double(dy) * cell), snapped: false)
            return
        }
        let keys = app.selectedScreens.map(\.device.stableKey)
        edit { plan in keys.forEach { plan.nudge(screenKey: $0, dx: dx, dy: dy) } }
    }

    // MARK: Selection

    func selectArea(_ id: String?) {
        selectedAreaID = id
        if id != nil { app.selection = [] }
    }

    func selectScreen(_ item: ScreenItem, command: Bool, shift: Bool) {
        selectedAreaID = nil
        app.select(item.id, command: command, shift: shift)
    }

    func clearSelection() {
        selectedAreaID = nil
        app.clearSelection()
    }

    /// Selected screens that are placed on this plan.
    var selectedPlacedKeys: [String] {
        let placed = Set(plan.placements.map(\.screenKey))
        return app.selectedScreens.map(\.device.stableKey).filter { placed.contains($0) }
    }

    // MARK: Zoom

    func setZoom(_ value: Double) { zoom = min(max(value, Self.zoomRange.lowerBound), Self.zoomRange.upperBound) }
    func zoomIn() { setZoom((zoom * 4).rounded() / 4 + 0.25) }
    func zoomOut() { setZoom((zoom * 4).rounded() / 4 - 0.25) }

    func fit(in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        setZoom(min(size.width / PlanGeometry.width, size.height / PlanGeometry.height))
    }

    // MARK: Geometry helpers for views

    /// Where a dragged screen would land (and the area it would be in), for the snap hint.
    func landing(for origin: (x: Double, y: Double), snapped: Bool) -> (x: Double, y: Double, area: String?) {
        var preview = plan
        let spot = preview.place(screenKey: "__preview__", at: origin, snap: snapped)
        let area = preview.placement(for: "__preview__").flatMap { preview.area(containing: $0) }
        return (spot.x, spot.y, area)
    }
}
