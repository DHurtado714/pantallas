import SwiftUI
import PantallasKit

/// Shared floor editing UI: the name sheet (new / rename) and the delete confirmation.
/// Apply `.floorEditing()` once per window; trigger it through `SettingsModel.floorEdit` / `floorPendingDelete`.
private struct FloorEditingModifier: ViewModifier {
    @Environment(SettingsModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .sheet(item: $model.floorEdit) { edit in FloorNameSheet(edit: edit) }
            .confirmationDialog(
                "¿Eliminar \(model.floorPendingDelete?.name ?? "el piso")?",
                isPresented: Binding(get: { model.floorPendingDelete != nil }, set: { if !$0 { model.floorPendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Eliminar piso", role: .destructive) { model.confirmDeleteFloor() }
                Button("Cancelar", role: .cancel) { model.floorPendingDelete = nil }
            } message: {
                Text("Las pantallas de este piso quedarán sin piso y se borrará su plano.")
            }
    }
}

extension View {
    func floorEditing() -> some View { modifier(FloorEditingModifier()) }
}

private struct FloorNameSheet: View {
    @Environment(SettingsModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let edit: SettingsModel.FloorEdit
    @State private var name = ""
    @State private var error: String?

    private var title: String {
        if case .new = edit { "Nuevo piso" } else { "Renombrar piso" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            TextField("Nombre del piso", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .accessibilityLabel("Nombre del piso")
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Guardar", action: save).keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear { if case .rename(let floor) = edit { name = floor.name } }
    }

    private func save() {
        error = model.commitFloor(edit, name: name)
        if error == nil { dismiss() }
    }
}

/// Context menu of a floor row in the sidebar.
struct FloorContextMenu: View {
    @Environment(SettingsModel.self) private var model
    let floor: Floor

    var body: some View {
        Button("Renombrar…") { model.floorEdit = .rename(floor) }
        Button("Eliminar…", role: .destructive) { model.floorPendingDelete = floor }
    }
}
