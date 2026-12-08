import SwiftUI
import PantallasKit

struct ScreensView: View {
    @Environment(AppModel.self) private var model
    @Environment(SettingsModel.self) private var settingsModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ZStack(alignment: .bottom) {
            content
            if model.toastVisible { ProgressToast().padding(.top, 8).frame(maxHeight: .infinity, alignment: .top).transition(.move(edge: .top).combined(with: .opacity)) }
            if !model.selection.isEmpty { SelectionBar().padding(.bottom, 20).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.snappy, value: model.selection.isEmpty)
        .animation(.snappy, value: model.toastVisible)
    }

    @ViewBuilder private var content: some View {
        if model.showsFirstUse {
            EmptyStateView(symbol: "tv", title: "Busca las pantallas de tu oficina",
                           message: "Pantallas encuentra solo los televisores y fuentes conectados a la red. Tarda unos segundos.",
                           action: ("Buscar pantallas", { Task { await model.refresh() } }),
                           footnote: "¿Trabajas desde casa? Agrega los equipos en Ajustes › Red.")
        } else if model.showsOffline {
            EmptyStateView(symbol: "wifi.slash", title: "No hay conexión con las pantallas",
                           message: "Revisa que esta Mac esté conectada a la red de la oficina o a la VPN. Las pantallas siguen mostrando lo último que eligieron.",
                           action: ("Reintentar", { Task { await model.refresh() } }), footnote: nil)
        } else if model.isLoading && model.allScreens.isEmpty {
            VStack(spacing: 12) {
                ProgressView()
                Text("Buscando pantallas…").foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                banner
                switch model.viewMode {
                case .grid: ScreenGrid()
                case .list: ScreenTable()
                case .plan: PlanView()
                }
            }
        }
    }

    @ViewBuilder private var banner: some View {
        if model.isLoading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Buscando pantallas… \(model.foundCount) encontradas").font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        } else if model.location == .vpn {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield").foregroundStyle(.orange)
                Text("Estás fuera de la oficina: la búsqueda automática no funciona, se usan los equipos conocidos.")
                    .font(.callout)
                Spacer()
                Button("Editar equipos conocidos") { settingsModel.open(.network, using: openSettings) }.buttonStyle(.glass)
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        }
    }
}

struct ScreenGrid: View {
    @Environment(AppModel.self) private var model
    private var columns: [GridItem] {
        let minimum = AppSettings.gridMinimumWidth(for: model.settings.cardSize)
        return [GridItem(.adaptive(minimum: minimum, maximum: minimum + 60), spacing: 16, alignment: .top)]
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ForEach(model.sections) { section in
                    SectionHeader(section: section)
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(section.items) { item in
                            ScreenCard(item: item, selected: model.selection.contains(item.id)) { model.retry(item) }
                                .dropDestination(for: SourceDrag.self) { drops, _ in
                                    guard let drop = drops.first else { return false }
                                    model.dropSource(drop.channel, on: item)
                                    return true
                                }
                                .onTapGesture {
                                    let flags = NSEvent.modifierFlags
                                    model.select(item.id, command: flags.contains(.command), shift: flags.contains(.shift))
                                }
                        }
                    }
                }
                if model.sections.isEmpty {
                    ContentUnavailableView.search(text: model.searchText).frame(maxWidth: .infinity)
                }
            }
            .padding(EdgeInsets(top: 12, leading: 20, bottom: 90, trailing: 20))
        }
        .contentShape(Rectangle())
        .onTapGesture { model.clearSelection() }
    }
}

struct SectionHeader: View {
    @Environment(AppModel.self) private var model
    let section: AppModel.Section
    @State private var picking = false
    @State private var dropTargeted = false

    var body: some View {
        HStack(spacing: 8) {
            Text(section.title).font(.title3.bold())
            Text("· \(pluralScreens(section.items.count))").foregroundStyle(.secondary)
            Spacer()
            if dropTargeted {
                Text("Suelta para mostrar en las \(section.items.count) pantallas")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.accentColor)
            }
            Button("Cambiar todas") { picking = true }
                .buttonStyle(.glass)
                .controlSize(.small)
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    SourcePicker(screens: section.items) { picking = false }
                }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(dropTargeted ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay { if dropTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2) } }
        .dropDestination(for: SourceDrag.self) { drops, _ in
            guard let drop = drops.first else { return false }
            model.switchSource(to: drop.channel, screens: section.items)
            return true
        } isTargeted: { dropTargeted = $0 }
        .accessibilityElement(children: .contain)
    }
}

struct ScreenTable: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Table(model.visibleScreens, selection: Binding(get: { model.selection }, set: { model.selection = $0 })) {
            TableColumn("Pantalla", value: \.name)
            TableColumn("Ubicación") { Text($0.location.isEmpty ? "—" : $0.location).foregroundStyle(.secondary) }
            TableColumn("Fuente") { SourceChip(source: $0.source) }
            TableColumn("Estado") { StatusLabel(status: $0.status) }
            TableColumn("IP") { Text($0.device.ip.description).monospacedDigit().foregroundStyle(.secondary) }
        }
    }
}
