#if DEBUG
import AppKit
import Foundation
import PantallasKit

/// Debug-only launch flags to put the UI in a known state for visual review:
/// `-select N` (select the first N screens), `-floor <floor id, e.g. piso-1>`, `-list` / `-plan` (view mode),
/// `-seedplan` (demo only: sample areas and TVs on the plan floor), `-edit` (plan edit mode).
@MainActor
enum DebugLaunch {
    private static func value(_ flag: String) -> String? {
        guard let index = CommandLine.arguments.firstIndex(of: flag), index + 1 < CommandLine.arguments.count else { return nil }
        return CommandLine.arguments[index + 1]
    }

    private static func seedPlan(_ model: AppModel) {
        let plan = model.plan
        let keys = model.allScreens.filter { $0.floorID == plan.floorID }.map { $0.device.stableKey }
        plan.edit { p in
            p.addArea(name: "Recepción", at: (24, 24))
            p.addArea(name: "Sala de juntas", at: (288, 24))
            p.addArea(name: "Salón 13", at: (552, 24), size: (312, 168))
            p.addArea(name: "Pasillo", at: (24, 240), size: (840, 72))
            for (i, key) in keys.prefix(6).enumerated() {
                let areaX = [48.0, 312, 576, 696, 48, 168][i], areaY = [48.0, 48, 48, 48, 240, 240][i]
                p.place(screenKey: key, at: (areaX, areaY))
            }
        }
        plan.finishEditing()
    }

    static func apply(to model: AppModel, scenes: ScenesModel) async {
        while model.isLoading || !model.hasSearched { try? await Task.sleep(for: .milliseconds(300)) }
        if CommandLine.arguments.contains("-light") { NSApp.appearance = NSAppearance(named: .aqua) }
        if let id = value("-floor") { model.sidebar = .floor(id); model.planFloorID = id }
        switch value("-sidebar") {
        case "sources": model.sidebar = .sources
        case "scenes": model.sidebar = .scenes
        case "devices": model.sidebar = .devices
        default: break
        }
        if model.isDemo, let n = value("-applyscene").flatMap(Int.init), let scene = scenes.book.scene(forShortcut: n) {
            scenes.selectedID = scene.id
            scenes.apply(scene.id)
        }
        if CommandLine.arguments.contains("-list") { model.viewMode = .list }
        if CommandLine.arguments.contains("-plan") { model.viewMode = .plan }
        if CommandLine.arguments.contains("-seedplan"), model.isDemo { seedPlan(model) }
        if CommandLine.arguments.contains("-edit") { model.plan.startEditing() }
        if let count = value("-select").flatMap(Int.init) { model.selection = Set(model.visibleScreens.prefix(count).map(\.id)) }
    }
}
#endif
