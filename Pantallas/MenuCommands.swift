import SwiftUI
import PantallasKit

/// F10 · E7: Edición, Pantallas and Escenas menus. Standard Undo / Select All keep working in text fields because
/// these items are added next to the system ones (a disabled system item lets the shortcut fall through to ours).
struct MenuCommands: Commands {
    let model: AppModel
    let scenes: ScenesModel

    private var canUndo: Bool { model.undoBatch != nil && !model.toastInProgress && !scenes.isApplying }
    private var hasSelection: Bool { !model.selection.isEmpty && model.sidebar != .scenes }

    var body: some Commands {
        // One window only; frees ⌘N for "Nueva escena desde lo actual".
        CommandGroup(replacing: .newItem) {}

        CommandGroup(after: .undoRedo) {
            Button("Deshacer cambio de fuente") { model.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!canUndo || model.plan.isEditing)
        }

        CommandMenu("Pantallas") {
            Button("Actualizar") { Task { await model.refresh() } }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.isLoading)
            Button("Buscar") { model.focusSearch = true }
                .keyboardShortcut("f", modifiers: .command)
            Divider()
            Button("Seleccionar todas") { model.selectAll() }
                .keyboardShortcut("a", modifiers: .command)
                .disabled(!isScreensList)
            Button("Cambiar fuente…") { model.showSourcePicker = true }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!hasSelection)
            Button("Reiniciar selección") { model.requestReboot = true }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!hasSelection)
        }

        CommandMenu("Escenas") {
            ForEach(scenes.shortcutScenes) { scene in
                if let number = scene.shortcut, let key = Character("\(number)").asKey {
                    Button(scene.name) { scenes.apply(scene.id) }
                        .keyboardShortcut(key, modifiers: .command)
                        .disabled(!scenes.canApplyAny)
                }
            }
            if scenes.shortcutScenes.isEmpty { Text("Sin atajos asignados") }
            Divider()
            Button("Nueva escena desde lo actual") { scenes.beginCreate() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!scenes.canCapture)
            Button("Editar escenas…") { model.sidebar = .scenes }
                .keyboardShortcut("e", modifiers: .command)
        }
    }

    private var isScreensList: Bool {
        switch model.sidebar {
        case .all, .floor: true
        default: false
        }
    }
}

private extension Character {
    var asKey: KeyEquivalent? { isASCII && isNumber ? KeyEquivalent(self) : nil }
}
