import SwiftUI
import PantallasKit

/// Floating Liquid Glass bar shown while screens are selected.
struct SelectionBar: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false
    @State private var confirmingReboot = false

    var body: some View {
        let selected = model.selectedScreens
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Text("\(selected.count) \(selected.count == 1 ? "pantalla seleccionada" : "pantallas seleccionadas")")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.leading, 10).padding(.trailing, 6)
                Button { picking = true } label: { Label("Cambiar fuente", systemImage: "tv") }
                    .buttonStyle(.glassProminent)
                    .popover(isPresented: $picking, arrowEdge: .top) {
                        SourcePicker(screens: selected) { picking = false }
                    }
                Button { requestReboot(selected) } label: { Label("Reiniciar", systemImage: "arrow.clockwise") }
                    .buttonStyle(.glass)
                Button { model.clearSelection() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Cerrar selección")
            }
            .padding(8)
            .glassEffect(.regular, in: .capsule)
        }
        .onChange(of: model.showSourcePicker) { _, requested in if requested { picking = true; model.showSourcePicker = false } }
        .onChange(of: model.requestReboot) { _, requested in if requested { requestReboot(selected); model.requestReboot = false } }
        .confirmationDialog("¿Reiniciar \(pluralScreens(selected.count))?", isPresented: $confirmingReboot) {
            Button("Reiniciar", role: .destructive) { model.reboot(selected) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se cortará el video en esas pantallas durante unos segundos.")
        }
    }

    private func requestReboot(_ screens: [ScreenItem]) {
        if model.settings.confirmBeforeRestart { confirmingReboot = true } else { model.reboot(screens) }
    }
}

/// "3 cambiadas · 1 en curso · 1 no respondió" with Deshacer.
struct ProgressToast: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            if model.toastInProgress { ProgressView().controlSize(.small) }
            Text(model.toastText).font(.system(size: 13, weight: .medium))
            if model.undoBatch != nil, !model.toastInProgress {
                Divider().frame(height: 16)
                Button("Deshacer  ⌘Z") { model.undo() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
            }
            Button { model.dismissToast() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Cerrar aviso")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
    }
}
