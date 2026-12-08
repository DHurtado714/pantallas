import SwiftUI
import PantallasKit

@main
struct PantallasApp: App {
    @State private var model: AppModel
    @State private var settingsModel: SettingsModel
    @State private var scenes: ScenesModel

    init() {
        let demo = CommandLine.arguments.contains("-demo")
        let services: AppServices
        do {
            services = try demo ? AppServices.demo() : AppServices.live()
        } catch {
            // Application Support unavailable: keep working with a throw-away folder rather than crash.
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("Pantallas", isDirectory: true)
            services = (try? AppServices.live(directory: temp)) ?? (try! AppServices.demo(directory: temp))
        }
        let appModel = AppModel(services: services)
        _model = State(initialValue: appModel)
        _settingsModel = State(initialValue: SettingsModel(app: appModel))
        _scenes = State(initialValue: ScenesModel(app: appModel))
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environment(model)
                .environment(settingsModel)
                .environment(scenes)
                .frame(minWidth: 900, minHeight: 600)
                .task {
                    await model.start()
                    await scenes.load()
                    #if DEBUG
                    await DebugLaunch.apply(to: model, scenes: scenes)
                    #endif
                }
        }
        .defaultSize(width: 1280, height: 800)
        .windowToolbarStyle(.unified)

        Settings { SettingsView().environment(model).environment(settingsModel) }
        .commands { MenuCommands(model: model, scenes: scenes) }

        MenuBarExtra("Pantallas", systemImage: "tv", isInserted: Binding(get: { model.settings.showInMenuBar }, set: { _ in })) {
            MenuBarPanel().environment(model).environment(scenes)
        }
        .menuBarExtraStyle(.window)
    }
}
