import SwiftUI
import PantallasKit

/// Floor plan canvas (design frames P1 to P3): operational by default, "Editar distribución" to arrange it.
/// State lives in `PlanModel` (`AppModel.plan`); the geometry rules live in PantallasKit (`FloorPlan`).
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @State private var viewport: CGSize = .zero
    @State private var newAreaName = ""

    private var plan: PlanModel { model.plan }

    var body: some View {
        @Bindable var plan = plan
        VStack(spacing: 0) {
            if model.floors.isEmpty {
                ContentUnavailableView {
                    Label("No hay pisos", systemImage: "building.2")
                } description: {
                    Text("Agrega un piso en Ajustes para armar su plano.")
                } actions: {
                    Button("Abrir Ajustes") { model.sidebar = .settings }.buttonStyle(.glass)
                }
            } else {
                PlanBar(viewport: viewport)
                if plan.isEditing {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.draw").foregroundStyle(Color.accentColor)
                        Text("Arrastra cada pantalla a donde está en la oficina. Se ancla sola a la cuadrícula.").font(.callout)
                        Spacer()
                    }
                    .padding(.horizontal, 20).padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.10))
                }
                HStack(spacing: 0) {
                    canvasArea
                    if plan.isEditing { PlanSidePanel().transition(.move(edge: .trailing)) }
                }
            }
        }
        .animation(.snappy, value: plan.isEditing)
        .task { await plan.load() }
        .onAppear { plan.reconcile() }
        .onChange(of: model.devices.map(\.stableKey)) { plan.reconcile() }
        .onChange(of: model.isLoading) { plan.reconcile() }
        .onChange(of: model.floors.map(\.id)) { plan.reconcile() }
        .alert("Nueva área", isPresented: $plan.addingArea) {
            TextField("Nombre (Recepción, Salón 13…)", text: $newAreaName)
            Button("Agregar") { plan.startEditing(); plan.addArea(named: newAreaName); newAreaName = "" }
            Button("Cancelar", role: .cancel) { newAreaName = "" }
        } message: {
            Text("Es un rectángulo con nombre dentro del plano de \(plan.floor?.name ?? "este piso").")
        }
        .confirmationDialog("¿Eliminar esta área?", isPresented: Binding(get: { plan.pendingDeleteAreaID != nil },
                                                                         set: { if !$0 { plan.pendingDeleteAreaID = nil } }),
                            titleVisibility: .visible) {
            Button("Eliminar área", role: .destructive) {
                if let id = plan.pendingDeleteAreaID { plan.removeArea(id: id) }
                plan.pendingDeleteAreaID = nil
            }
            Button("Cancelar", role: .cancel) { plan.pendingDeleteAreaID = nil }
        } message: {
            let count = plan.pendingDeleteAreaID.map { plan.screenCount(inArea: $0) } ?? 0
            Text("Tiene \(pluralScreens(count)) dentro. Las pantallas se quedan en el plano; solo se borra el rectángulo.")
        }
    }

    @ViewBuilder private var canvasArea: some View {
        // The selection bar and the progress toast are drawn by `ScreensView` on top of every view mode.
        Group {
            if !plan.isEditing && !plan.hasContent {
                emptyState
            } else {
                ScrollView([.horizontal, .vertical]) {
                    PlaneView()
                }
                .background(PlanStyle.plane)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Arma el plano del \(plan.floor?.name ?? "piso")", systemImage: "map")
        } description: {
            Text("Agrega las áreas (salones, recepción…) y arrastra cada pantalla desde la lista a su lugar. Todo se ancla a la cuadrícula.")
        } actions: {
            HStack {
                Button("Agregar área") { plan.addingArea = true }.buttonStyle(.glassProminent)
                Button("Colocar en fila") { plan.startEditing(); plan.placeUnplacedInRow() }
                    .buttonStyle(.glass).disabled(plan.unplacedCount == 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PlanStyle.plane)
    }
}

/// Plan bar: floor selector, source legend, zoom and the edit-mode buttons.
private struct PlanBar: View {
    @Environment(AppModel.self) private var model
    let viewport: CGSize

    private var plan: PlanModel { model.plan }

    var body: some View {
        HStack(spacing: 16) {
            floorPicker
            legend
            Spacer(minLength: 8)
            if !plan.isEditing && plan.unplacedCount > 0 && plan.hasContent {
                Text("\(plan.unplacedCount) sin ubicar").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            zoomControls
            if plan.isEditing {
                Button { plan.undo() } label: { Label("Deshacer", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.glass)
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!plan.canUndo)
                Button("Listo") { plan.finishEditing() }.buttonStyle(.glassProminent).keyboardShortcut(.return, modifiers: .command)
            } else {
                Button { plan.startEditing() } label: { Label("Editar distribución", systemImage: "square.and.pencil") }
                    .buttonStyle(.glass)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
    }

    @ViewBuilder private var floorPicker: some View {
        let binding = Binding<String?>(get: { plan.floorID }, set: { plan.selectFloor($0) })
        if model.floors.count <= 4 {
            Picker("Piso", selection: binding) {
                ForEach(model.floors) { Text($0.name).tag(Optional($0.id)) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        } else {
            Picker("Piso", selection: binding) {
                ForEach(model.floors) { Text($0.name).tag(Optional($0.id)) }
            }
            .pickerStyle(.menu).fixedSize()
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            ForEach(model.sources) { source in
                HStack(spacing: 6) {
                    Circle().fill(Theme.source(source.colorIndex)).frame(width: 8, height: 8)
                    Text(source.name).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Fuente \(source.name)")
            }
        }
    }

    private var zoomControls: some View {
        HStack(spacing: 2) {
            Button { plan.zoomOut() } label: { Image(systemName: "minus") }
                .disabled(plan.zoom <= PlanModel.zoomRange.lowerBound).help("Alejar").accessibilityLabel("Alejar")
            Text("\(Int((plan.zoom * 100).rounded())) %").font(.system(size: 11)).monospacedDigit().frame(width: 44)
                .accessibilityLabel("Zoom \(Int((plan.zoom * 100).rounded())) por ciento")
            Button { plan.zoomIn() } label: { Image(systemName: "plus") }
                .disabled(plan.zoom >= PlanModel.zoomRange.upperBound).help("Acercar").accessibilityLabel("Acercar")
            Button { plan.fit(in: viewport) } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                .help("Ajustar a la ventana").accessibilityLabel("Ajustar a la ventana")
        }
        .buttonStyle(.borderless)
    }
}
