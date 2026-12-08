import SwiftUI
import PantallasKit

/// F6 · Escenas: list of scenes on the left, detail with apply / result table on the right.
struct ScenesView: View {
    @Environment(ScenesModel.self) private var scenes
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var scenes = scenes
        HSplitView {
            SceneList()
                .frame(minWidth: 240, idealWidth: 280, maxWidth: 340)
            Group {
                if let scene = scenes.selectedScene {
                    SceneDetail(scene: scene)
                } else {
                    ContentUnavailableView("Sin escenas", systemImage: "film.stack",
                                           description: Text("Guarda lo que muestran las pantallas ahora para repetirlo con un clic."))
                }
            }
            .frame(minWidth: 380, maxWidth: .infinity)
        }
        .alert(promptTitle, isPresented: Binding(get: { scenes.namePrompt != nil }, set: { if !$0 { scenes.namePrompt = nil } })) {
            TextField("Nombre", text: $scenes.nameText)
            Button("Guardar") { scenes.commitName() }
                .disabled(scenes.nameText.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(scenes.namePrompt == .create ? "Se guarda la fuente actual de cada pantalla en línea." : "")
        }
    }

    private var promptTitle: String { scenes.namePrompt == .create ? "Nueva escena" : "Renombrar escena" }
}

private struct SceneList: View {
    @Environment(ScenesModel.self) private var scenes
    @State private var pendingDelete: OfficeScene?
    @State private var pendingUpdate: OfficeScene?

    var body: some View {
        VStack(spacing: 0) {
            List(selection: Binding(get: { scenes.selectedID }, set: { scenes.selectedID = $0 })) {
                ForEach(scenes.book.scenes) { scene in
                    HStack {
                        Text(scene.name).lineLimit(1)
                        Spacer()
                        if let shortcut = scene.shortcut {
                            Text("⌘\(shortcut)")
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.control, in: RoundedRectangle(cornerRadius: 5))
                                .accessibilityLabel("Atajo comando \(shortcut)")
                        }
                    }
                    .tag(scene.id)
                    .contextMenu { contextMenu(for: scene) }
                }
            }
            .listStyle(.inset)
            Divider()
            Button { scenes.beginCreate() } label: { Label("Nueva escena", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(!scenes.canCapture)
                .help(scenes.canCapture ? "Guarda lo que muestran las pantallas ahora" : "Busca las pantallas primero")
                .padding(12)
        }
        .confirmationDialog("¿Eliminar la escena «\(pendingDelete?.name ?? "")»?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Eliminar", role: .destructive) { if let scene = pendingDelete { scenes.delete(scene) } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("No se puede deshacer.") }
        .confirmationDialog("¿Actualizar «\(pendingUpdate?.name ?? "")» con lo actual?", isPresented: Binding(get: { pendingUpdate != nil }, set: { if !$0 { pendingUpdate = nil } })) {
            Button("Actualizar") { if let scene = pendingUpdate { scenes.updateFromCurrent(scene) } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Reemplaza la fuente guardada de cada pantalla por la que muestra ahora.") }
    }

    @ViewBuilder private func contextMenu(for scene: OfficeScene) -> some View {
        Button("Renombrar…") { scenes.beginRename(scene) }
        Menu("Atajo") {
            ForEach(OfficeScene.shortcutRange, id: \.self) { number in
                Button("⌘\(number)") { scenes.setShortcut(number, for: scene) }
            }
            Divider()
            Button("Quitar atajo") { scenes.setShortcut(nil, for: scene) }.disabled(scene.shortcut == nil)
        }
        Button("Actualizar con lo actual…") { pendingUpdate = scene }.disabled(!scenes.canCapture)
        Divider()
        Button("Eliminar…", role: .destructive) { pendingDelete = scene }
    }
}

private struct SceneDetail: View {
    @Environment(ScenesModel.self) private var scenes
    let scene: OfficeScene
    @State private var confirmingDelete = false
    @State private var confirmingUpdate = false

    var body: some View {
        let applying = scenes.applyingID == scene.id
        VStack(alignment: .leading, spacing: 14) {
            header(applying: applying)
            if let result = scenes.result, scenes.resultSceneID == scene.id, !applying { banner(result) }
            table
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .confirmationDialog("¿Eliminar la escena «\(scene.name)»?", isPresented: $confirmingDelete) {
            Button("Eliminar", role: .destructive) { scenes.delete(scene) }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("No se puede deshacer.") }
        .confirmationDialog("¿Actualizar «\(scene.name)» con lo actual?", isPresented: $confirmingUpdate) {
            Button("Actualizar") { scenes.updateFromCurrent(scene) }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Reemplaza la fuente guardada de cada pantalla por la que muestra ahora.") }
    }

    private func header(applying: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(scene.name).font(.title2.bold())
                Text(scenes.summary(of: scene)).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("Renombrar…") { scenes.beginRename(scene) }
                Menu("Atajo") {
                    ForEach(OfficeScene.shortcutRange, id: \.self) { number in
                        Button("⌘\(number)") { scenes.setShortcut(number, for: scene) }
                    }
                    Divider()
                    Button("Quitar atajo") { scenes.setShortcut(nil, for: scene) }.disabled(scene.shortcut == nil)
                }
                Button("Actualizar con lo actual…") { confirmingUpdate = true }.disabled(!scenes.canCapture)
                Divider()
                Button("Eliminar…", role: .destructive) { confirmingDelete = true }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.glass).menuIndicator(.hidden)
                .accessibilityLabel("Más acciones de la escena")
            Button { scenes.apply(scene.id) } label: {
                if applying {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Aplicando…") }
                } else {
                    Label("Aplicar escena", systemImage: "play.fill")
                }
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(!scenes.canApplyAny)
        }
    }

    private func banner(_ result: SceneResult) -> some View {
        let ok = result.failedCount == 0
        return HStack(spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? Color.green : Color.orange)
            Text(result.summary).font(.system(size: 13, weight: .medium))
            Spacer()
            if !ok {
                Button("Reintentar") { scenes.apply(scene.id, retryFailed: true) }
                    .buttonStyle(.glass)
                    .disabled(!scenes.canApplyAny)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .glassEffect(.regular.tint((ok ? Color.green : Color.orange).opacity(0.18)), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private var table: some View {
        let groups = scenes.groups(for: scene)
        return ScrollView {
            if groups.isEmpty {
                ContentUnavailableView("La escena está vacía", systemImage: "tv.slash",
                                       description: Text("Usa «Actualizar con lo actual» cuando haya pantallas en línea."))
            } else {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    SceneTableRow(cells: ["Pantalla", "Ubicación", "Fuente", "Resultado"]) { Text($0).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                    Divider()
                    ForEach(groups) { group in
                        Text(group.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                            .padding(.top, 14).padding(.bottom, 4)
                        ForEach(group.rows) { row in
                            SceneResultLine(row: row)
                            Divider().opacity(0.5)
                        }
                    }
                }
            }
        }
    }
}

private struct SceneTableRow<Cell: View>: View {
    let cells: [String]
    @ViewBuilder let cell: (String) -> Cell
    var body: some View {
        HStack(spacing: 12) {
            cell(cells[0]).frame(maxWidth: .infinity, alignment: .leading)
            cell(cells[1]).frame(maxWidth: .infinity, alignment: .leading)
            cell(cells[2]).frame(width: 170, alignment: .leading)
            cell(cells[3]).frame(width: 120, alignment: .leading)
        }
        .padding(.vertical, 6)
    }
}

private struct SceneResultLine: View {
    let row: ScenesModel.Row

    var body: some View {
        HStack(spacing: 12) {
            Text(row.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(row.location.isEmpty ? "—" : row.location).foregroundStyle(.secondary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            SourceChip(source: row.source).frame(width: 170, alignment: .leading)
            resultLabel.frame(width: 120, alignment: .leading)
        }
        .font(.system(size: 13))
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var resultLabel: some View {
        switch row.state {
        case .changing:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Cambiando…").foregroundStyle(.secondary) }
        case .changed: label("Cambiada", color: .green)
        case .noResponse: label("No respondió", color: .red)
        case .failed: label("Error", color: .red)
        default: Text("—").foregroundStyle(.tertiary)
        }
    }

    private func label(_ text: String, color: Color) -> some View {
        HStack(spacing: 6) { Circle().fill(color).frame(width: 8, height: 8); Text(text).foregroundStyle(.secondary) }
    }
}
