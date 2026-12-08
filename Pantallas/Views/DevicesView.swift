import SwiftUI
import PantallasKit

/// Design frames 7, 7b and 7c: technical table of every TX and RX, network configuration and backup.
struct DevicesView: View {
    @Environment(AppModel.self) private var app
    @State private var state = DevicesModel()
    @State private var sortOrder = [KeyPathComparator(\DeviceRow.ip)]

    var body: some View {
        @Bindable var state = state
        let rows = state.rows(app: app).filter { $0.matches(app.searchText) }.sorted(using: sortOrder)
        VStack(spacing: 0) {
            notice
            Table(rows, selection: $state.selection, sortOrder: $sortOrder) {
                TableColumn("Rol", value: \.role) { row in
                    Text(row.role).font(.system(.body, design: .monospaced).weight(.semibold))
                        .foregroundStyle(row.device.role == .tx ? Color.accentColor : .secondary)
                }.width(40)
                TableColumn("Nombre", value: \.name) { Text($0.name) }.width(min: 120, ideal: 170)
                TableColumn("IP", value: \.ip) { Text($0.ip.description).monospacedDigit() }.width(min: 100, ideal: 110)
                TableColumn("MAC", value: \.mac) { Text($0.mac).monospaced() }.width(min: 140, ideal: 150)
                TableColumn("Canal", value: \.channel) { Text($0.channel).monospacedDigit() }.width(50)
                TableColumn("Estado", value: \.status) { row in StatusCell(text: row.status) }.width(min: 90, ideal: 100)
                TableColumn("Firmware", value: \.firmware) { row in
                    Text(row.firmware).task { await state.loadInfo(for: row.device, app: app) }
                }.width(min: 100, ideal: 130)
                TableColumn("Máscara", value: \.netmask) { Text($0.netmask).monospacedDigit() }.width(min: 90, ideal: 110)
                TableColumn("Gateway", value: \.gateway) { Text($0.gateway).monospacedDigit() }.width(min: 100, ideal: 110)
            }
            .accessibilityLabel("Tabla de equipos")
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView(app.devices.isEmpty ? "Sin equipos" : "Sin resultados",
                                           systemImage: "network",
                                           description: Text(app.devices.isEmpty ? "Busca pantallas desde la sección Pantallas." : "Prueba con otro filtro o búsqueda."))
                }
            }
        }
        .toolbar { toolbar }
        .sheet(isPresented: Binding(get: { state.configTarget != nil }, set: { if !$0 { state.cancelConfigure() } })) {
            NetworkConfigSheet(state: state)
        }
        .sheet(isPresented: $state.showsBackup) { BackupSheet(state: state) }
    }

    private var notice: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            Text("Vista técnica. Cambiar la red de un equipo puede dejarlo inaccesible.")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Picker("Filtrar", selection: Bindable(state).filter) {
                    ForEach(DeviceFilter.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.inline)
            } label: {
                Label(state.filter == .all ? "Filtrar" : state.filter.label, systemImage: "line.3.horizontal.decrease")
            }
            .help("Filtrar equipos")
            Button { state.startBackup(app: app) } label: {
                Label("Respaldar configuración", systemImage: "externaldrive.badge.timemachine")
            }
            .disabled(state.isBackingUp || app.devices.isEmpty)
            .help("Guarda la configuración de todos los equipos en línea")
            Button {
                if let row = state.configurable(app: app) { state.beginConfigure(row, app: app) }
            } label: { Label("Configurar red…", systemImage: "network") }
            .disabled(state.configurable(app: app) == nil)
            .help("Selecciona un equipo en línea para cambiar su red")
        }
    }
}

private struct StatusCell: View {
    let text: String
    private var color: Color {
        switch text {
        case "En línea": .green
        case "Reiniciando": .orange
        case "Sin señal": .yellow
        default: .red
        }
    }
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(text)
        }
    }
}

/// Frame 7b plus the confirmation of 7c.
private struct NetworkConfigSheet: View {
    @Environment(AppModel.self) private var app
    @Bindable var state: DevicesModel
    @FocusState private var focus: NetworkSettingsValidator.Field?

    private var target: DeviceRow? { state.configTarget }
    private var result: NetworkSettingsValidator.Result { state.validation }
    private var shortName: String { (target?.name ?? "").components(separatedBy: " · ").first ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Configurar red de \"\(target?.name ?? "")\"").font(.title3.weight(.semibold))
                Text("MAC \(target?.mac ?? "—") · Canal \(target?.channel ?? "—")")
                    .font(.callout).foregroundStyle(.secondary)
            }
            field("Dirección IP", text: $state.ipText, kind: .ip)
            field("Máscara", text: $state.maskText, kind: .netmask)
            field("Gateway", text: $state.gatewayText, kind: .gateway)
            Label("El equipo se reiniciará para aplicar los cambios.", systemImage: "arrow.clockwise")
                .font(.callout).foregroundStyle(.secondary)
            if let error = state.configError {
                Text(error).font(.callout).foregroundStyle(.red).accessibilityLabel("Error: \(error)")
            }
            HStack {
                if state.step == .applying { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancelar", role: .cancel) { state.cancelConfigure() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(state.step == .applying)
                Button("Aplicar…") { state.requestConfirmation(app: app) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!state.canApply(app: app) || state.step == .applying)
            }
        }
        .padding(24)
        .frame(width: 440)
        .confirmationDialog("¿Aplicar la nueva configuración de red?", isPresented: Binding(
            get: { state.step == .confirming }, set: { if !$0 && state.step == .confirming { state.step = .editing } }),
            titleVisibility: .visible) {
            Button("Aplicar y reiniciar", role: .destructive) { state.confirmApply(app: app) }
            Button("Cancelar", role: .cancel) { state.step = .editing }
        } message: {
            Text("Si la IP, máscara o gateway son incorrectos, «\(shortName)» dejará de responder y habrá que configurarla de nuevo en sitio.")
        }
        .onAppear { focus = .ip }
    }

    private func field(_ title: String, text: Binding<String>, kind: NetworkSettingsValidator.Field) -> some View {
        let issues = result.issues(for: kind)
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout.weight(.medium))
            TextField(title, text: text, prompt: Text("10.0.0.10"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.body.monospacedDigit())
                .focused($focus, equals: kind)
                .disabled(state.step == .applying)
                .accessibilityLabel(title)
            ForEach(issues, id: \.self) { issue in
                Label(issue.message, systemImage: issue.severity == .error ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(issue.severity == .error ? Color.red : Color.orange)
            }
        }
    }
}

private struct BackupSheet: View {
    @Environment(AppModel.self) private var app
    @Bindable var state: DevicesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Respaldar configuración").font(.title3.weight(.semibold))
            switch state.backup {
            case .idle:
                EmptyView()
            case .running(let done, let total, let current):
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                Text("\(min(done + 1, total)) de \(total)\(current.isEmpty ? "" : " · \(current)")")
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    .accessibilityLabel("Respaldando equipo \(min(done + 1, total)) de \(total)")
            case .finished(let summary):
                VStack(alignment: .leading, spacing: 6) {
                    Label("\(summary.okCount) respaldados", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    if summary.failedCount > 0 {
                        Label("\(summary.failedCount) con error", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                    }
                    if summary.skippedCount > 0 {
                        Label("\(summary.skippedCount) omitidos (sin conexión)", systemImage: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    Text(summary.folder.path(percentEncoded: false)).font(.caption).foregroundStyle(.secondary)
                        .textSelection(.enabled).lineLimit(2)
                }
            case .failed(let message):
                Label("No se pudo respaldar: \(message)", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            }
            HStack {
                Spacer()
                if case .finished(let summary) = state.backup {
                    Button("Mostrar en el Finder") { state.revealBackup(summary) }
                }
                Button(state.isBackingUp ? "En curso…" : "Listo") { state.showsBackup = false }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(state.isBackingUp)
            }
        }
        .padding(24)
        .frame(width: 400)
        .interactiveDismissDisabled(state.isBackingUp)
    }
}
