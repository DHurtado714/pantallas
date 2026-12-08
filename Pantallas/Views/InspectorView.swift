import SwiftUI
import PantallasKit

struct InspectorView: View {
    @Environment(AppModel.self) private var model
    let item: ScreenItem
    @State private var showDetails = true
    @State private var confirmingReboot = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                preview
                field("Nombre") {
                    TextField("Nombre", text: Binding(get: { item.name }, set: { model.rename(item, to: $0) }))
                        .textFieldStyle(.roundedBorder).font(.system(size: 15, weight: .semibold))
                }
                field("Ubicación") {
                    TextField("Ubicación", text: Binding(get: { item.location }, set: { model.setLocation(item, to: $0) }),
                              prompt: Text("Salón, recepción…"))
                        .textFieldStyle(.roundedBorder)
                }
                field("Piso") { floorMenu }
                field("Fuente que muestra") { sourceMenu }
                HStack {
                    Text("Estado").foregroundStyle(.secondary)
                    Spacer()
                    StatusLabel(status: item.status)
                }
                .font(.system(size: 13))
                Button { requestReboot() } label: { Label("Reiniciar pantalla", systemImage: "arrow.clockwise").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
                    .disabled(item.device.reachability == .unreachable)
                Divider()
                DisclosureGroup(isExpanded: $showDetails) { details.padding(.top, 6) } label: {
                    Text("Detalles técnicos").font(.system(size: 13, weight: .semibold))
                }
                Button { model.copyDiagnostic(for: item) } label: { Label("Copiar diagnóstico", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
            }
            .padding(16)
        }
        .task(id: item.id) { await model.loadInfo(for: item) }
        .confirmationDialog("¿Reiniciar «\(item.name)»?", isPresented: $confirmingReboot) {
            Button("Reiniciar", role: .destructive) { model.reboot([item]) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("La pantalla se apagará unos segundos.")
        }
    }

    private var preview: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Theme.sourceGradient(item.source?.colorIndex ?? 1))
            .frame(height: 150)
            .overlay { Image(systemName: "tv").font(.system(size: 36)).foregroundStyle(.white.opacity(0.9)) }
            .accessibilityHidden(true)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            content()
        }
    }

    private var sourceMenu: some View {
        Menu {
            ForEach(model.sources) { source in
                Button(source.name) { model.switchSource(to: source.channel, screens: [item]) }
            }
        } label: {
            HStack(spacing: 8) {
                Circle().fill(Theme.source(item.source?.colorIndex ?? 3)).frame(width: 10, height: 10)
                Text(item.source?.name ?? "Sin fuente").font(.system(size: 13, weight: .medium))
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
        }
        .menuStyle(.button).buttonStyle(.plain)
        .disabled(item.device.reachability == .unreachable)
    }

    private var floorMenu: some View {
        Menu {
            ForEach(model.floors) { floor in
                Button(floor.name) { model.assign(item, toFloor: floor.id) }
            }
            Divider()
            Button("Sin piso") { model.assign(item, toFloor: nil) }
        } label: {
            HStack(spacing: 8) {
                Text(model.floor(id: item.floorID)?.name ?? "Sin piso").font(.system(size: 13, weight: .medium))
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
        }
        .menuStyle(.button).buttonStyle(.plain)
    }

    private var details: some View {
        let info = model.infoCache[item.id]
        return VStack(spacing: 0) {
            row("IP", item.device.ip.description)
            row("MAC", item.device.displayMAC)
            row("Firmware", info?.firmware)
            row("Canal", (info?.channel ?? item.device.channel)?.rawValue)
            row("Máscara", info?.netmask)
            row("Gateway", info?.gateway)
            row("Enlace", info?.linkMode)
            row("MTU", info?.jumboMTU)
        }
    }

    private func row(_ key: String, _ value: String?) -> some View {
        HStack {
            Text(key).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            Text(value ?? "—").monospacedDigit().textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
        .frame(height: 24)
        .accessibilityElement(children: .combine)
    }

    private func requestReboot() {
        if model.settings.confirmBeforeRestart { confirmingReboot = true } else { model.reboot([item]) }
    }
}
