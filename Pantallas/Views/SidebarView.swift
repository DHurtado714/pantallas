import SwiftUI
import PantallasKit

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(SettingsModel.self) private var settingsModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        List(selection: Binding(get: { model.sidebar }, set: { if let value = $0 { model.sidebar = value } })) {
            Section {
                Label("Todas las pantallas", systemImage: "tv")
                    .badge(Text(String(model.allScreens.count)))
                    .tag(AppModel.SidebarItem.all)
                ForEach(model.floors) { floor in
                    Label(floor.name, systemImage: "square.stack.3d.up")
                        .badge(Text(String(model.count(in: floor))))
                        .tag(AppModel.SidebarItem.floor(floor.id))
                        .contextMenu { FloorContextMenu(floor: floor) }
                }
                Button { settingsModel.floorEdit = .new } label: { Label("Nuevo piso…", systemImage: "plus") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Section {
                Label("Fuentes", systemImage: "play.rectangle").tag(AppModel.SidebarItem.sources)
                Label("Escenas", systemImage: "film.stack").tag(AppModel.SidebarItem.scenes)
            }
            Section {
                Label("Equipos", systemImage: "network").tag(AppModel.SidebarItem.devices)
                Button { settingsModel.open(.general, using: openSettings) } label: { Label("Ajustes", systemImage: "gearshape") }
                    .buttonStyle(.plain)
            }
        }
        .listStyle(.sidebar)
        .floorEditing()
    }
}
