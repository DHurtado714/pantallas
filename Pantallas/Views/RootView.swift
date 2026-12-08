import SwiftUI
import PantallasKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        @FocusState var searchFocused: Bool
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 280)
        } detail: {
            detail
                .navigationTitle(title)
                // Toolbar and search must hang off the detail column, not the split view:
                // on the split view root macOS collapses every item into the `»` overflow.
                .searchable(text: $model.searchText, placement: .toolbar, prompt: searchPrompt)
                .searchFocused($searchFocused)
                .onChange(of: model.focusSearch) { _, requested in if requested { searchFocused = true; model.focusSearch = false } }
                .toolbar { toolbarContent }
        }
        .inspector(isPresented: inspectorBinding) {
            if let item = inspectedItem {
                InspectorView(item: item)
                    .inspectorColumnWidth(min: 260, ideal: 300, max: 340)
            }
        }
    }

    @ViewBuilder private var detail: some View {
        switch model.sidebar {
        case .all, .floor: ScreensView()
        case .sources: SourcesView()
        case .scenes: ScenesView()
        case .devices: DevicesView()
        case .settings: PlaceholderView(title: "Ajustes", symbol: "gearshape")
        }
    }

    private var title: String {
        switch model.sidebar {
        case .all: "Pantallas"
        case .floor(let id): model.floor(id: id)?.name ?? "Piso"
        case .sources: "Fuentes"
        case .scenes: "Escenas"
        case .devices: "Equipos"
        case .settings: "Ajustes"
        }
    }

    private var searchPrompt: String {
        switch model.sidebar {
        case .sources: "Buscar fuentes"
        case .devices: "Buscar equipos"
        case .scenes, .settings: "Buscar"
        default: "Buscar pantallas"
        }
    }

    /// The grid/list/plan toggle only means something on the screens views.
    private var showsViewModes: Bool {
        switch model.sidebar {
        case .all, .floor: true
        default: false
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) { ConnectionPill() }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button { Task { await model.refresh() } } label: { Label("Actualizar", systemImage: "arrow.clockwise") }
                .help("Actualizar (⌘R)")
                .disabled(model.isLoading)
            if showsViewModes {
                Picker("Vista", selection: Bindable(model).viewMode) {
                    Image(systemName: "square.grid.2x2").tag(AppModel.ViewMode.grid).accessibilityLabel("Cuadrícula")
                    Image(systemName: "list.bullet").tag(AppModel.ViewMode.list).accessibilityLabel("Lista")
                    Image(systemName: "map").tag(AppModel.ViewMode.plan).accessibilityLabel("Plano")
                }
                .pickerStyle(.segmented)
                .help("Cuadrícula, lista o plano")
            }
        }
    }

    private var inspectedItem: ScreenItem? {
        guard model.selection.count == 1, let ip = model.selection.first else { return nil }
        return model.allScreens.first { $0.id == ip }
    }

    private var inspectorBinding: Binding<Bool> {
        Binding(get: { inspectedItem != nil && !model.inspectorHidden },
                set: { model.inspectorHidden = !$0 })
    }
}

struct PlaceholderView: View {
    let title: String
    let symbol: String

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text("Esta sección llega en una próxima fase."))
    }
}
