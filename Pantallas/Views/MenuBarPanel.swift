import SwiftUI
import AppKit
import PantallasKit

/// F9 · Barra de menú: content of the `MenuBarExtra` window. Scenes apply without opening the main window.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(ScenesModel.self) private var scenes
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().padding(.vertical, 8)
            Text("Aplicar escena").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.bottom, 2)
            if scenes.shortcutScenes.isEmpty && scenes.book.scenes.isEmpty {
                Text("Aún no hay escenas").font(.callout).foregroundStyle(.secondary).padding(8)
            }
            ForEach(scenes.book.scenes.sorted { ($0.shortcut ?? 10) < ($1.shortcut ?? 10) }) { scene in
                PanelButton(title: scene.name, hint: scene.shortcut.map { "⌘\($0)" }, busy: scenes.applyingID == scene.id) {
                    scenes.apply(scene.id)
                }
                .disabled(!scenes.canApplyAny)
            }
            Divider().padding(.vertical, 8)
            PanelButton(title: "Abrir Pantallas", hint: "⌘O", busy: false) { openMain() }
                .keyboardShortcut("o", modifiers: .command)
            PanelButton(title: "Actualizar", hint: "⌘R", busy: model.isLoading) { Task { await model.refresh() } }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.isLoading)
            PanelButton(title: "Salir", hint: "⌘Q", busy: false) { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
        .padding(12)
        .frame(width: 300)
        .task { await scenes.load() }
    }

    private var online: Int { model.devices.filter { $0.role == .rx && $0.reachability == .online }.count }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(online) \(online == 1 ? "pantalla en línea" : "pantallas en línea")")
                .font(.system(size: 14, weight: .semibold))
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(subtitle(now: context.date)).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    private func subtitle(now: Date) -> String {
        let place: String
        if model.isDemo { place = "Demostración" } else {
            switch model.location {
            case .office: place = "En la oficina"
            case .vpn: place = "Por VPN"
            case .offline: place = "Sin conexión"
            case nil: place = "Buscando…"
            }
        }
        guard let last = model.lastRefresh else { return place }
        return "\(place) · actualizado \(relativeAge(from: last, to: now))"
    }

    private func openMain() {
        NSApp.activate(ignoringOtherApps: true)
        // WindowGroup would open a second window on every call, so reuse the existing one.
        if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }
}

private struct PanelButton: View {
    let title: String
    let hint: String?
    let busy: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if busy { ProgressView().controlSize(.mini) }
                else if let hint { Text(hint).foregroundStyle(.secondary) }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(hovering ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
