import SwiftUI
import PantallasKit

/// The Ajustes window: General, Red and Datos.
struct SettingsView: View {
    @Environment(SettingsModel.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        TabView(selection: $settings.selectedTab) {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsModel.Tab.general)
            NetworkSettingsTab()
                .tabItem { Label("Red", systemImage: "network") }
                .tag(SettingsModel.Tab.network)
            DataSettingsTab()
                .tabItem { Label("Datos", systemImage: "externaldrive") }
                .tag(SettingsModel.Tab.data)
        }
        .frame(width: 560, height: 640)
        .floorEditing()
        .onAppear { settings.syncLoginItem() }
    }
}

// MARK: General

private struct GeneralSettingsTab: View {
    @Environment(SettingsModel.self) private var model

    var body: some View {
        Form {
            Section {
                toggleRow("Abrir al iniciar sesión", "Pantallas se abre al encender la computadora.",
                          isOn: Binding(get: { model.settings.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                if let error = model.loginError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
                toggleRow("Mostrar en la barra de menú", "Aplica escenas sin abrir la ventana.",
                          isOn: Binding(get: { model.settings.showInMenuBar }, set: { v in model.update { $0.showInMenuBar = v } }))
                toggleRow("Confirmar antes de reiniciar", "Siempre activo para fuentes y cambios de red.",
                          isOn: Binding(get: { model.settings.confirmBeforeRestart }, set: { v in model.update { $0.confirmBeforeRestart = v } }))
            }
            Section("Apariencia") {
                Picker("Tamaño de las tarjetas", selection: Binding(get: { model.settings.cardSize }, set: { v in model.update { $0.cardSize = v } })) {
                    Text("Pequeño").tag(CardSize.small)
                    Text("Mediano").tag(CardSize.medium)
                    Text("Grande").tag(CardSize.large)
                }
                .pickerStyle(.segmented)
            }
            FloorsSection()
        }
        .formStyle(.grouped)
    }

    private func toggleRow(_ title: String, _ caption: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Pisos: rename inline, reorder with arrows, delete with confirmation, add.
private struct FloorsSection: View {
    @Environment(AppModel.self) private var app
    @Environment(SettingsModel.self) private var model

    var body: some View {
        Section {
            ForEach(Array(app.floors.enumerated()), id: \.element.id) { index, floor in
                FloorRow(floor: floor, index: index, count: app.floors.count)
            }
            Button { model.floorEdit = .new } label: { Label("Agregar piso", systemImage: "plus") }
                .accessibilityLabel("Agregar piso")
        } header: {
            Text("Pisos")
        } footer: {
            Text("Los pisos agrupan las pantallas. Puedes renombrarlos, cambiar su orden o borrarlos.")
        }
    }
}

private struct FloorRow: View {
    @Environment(AppModel.self) private var app
    @Environment(SettingsModel.self) private var model
    let floor: Floor
    let index: Int
    let count: Int
    @State private var name = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                TextField("Nombre del piso", text: $name)
                    .textFieldStyle(.plain).labelsHidden()
                    .focused($focused)
                    .onSubmit(commit)
                    .accessibilityLabel("Nombre del piso \(floor.name)")
                Button { app.moveFloor(from: index, to: index - 1) } label: { Image(systemName: "chevron.up") }
                    .disabled(index == 0).accessibilityLabel("Subir \(floor.name)")
                Button { app.moveFloor(from: index, to: index + 2) } label: { Image(systemName: "chevron.down") }
                    .disabled(index >= count - 1).accessibilityLabel("Bajar \(floor.name)")
                Button(role: .destructive) { model.floorPendingDelete = floor } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Eliminar \(floor.name)")
            }
            .buttonStyle(.borderless)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .onAppear { name = floor.name }
        .onChange(of: floor.name) { _, new in if !focused { name = new } }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
    }

    private func commit() {
        guard name != floor.name else { error = nil; return }
        error = model.commitFloor(.rename(floor), name: name)
        if error != nil { name = floor.name }
        else { name = app.floors.first { $0.id == floor.id }?.name ?? name }
    }
}

// MARK: Red

private struct NetworkSettingsTab: View {
    @Environment(SettingsModel.self) private var model
    @State private var seedsText = ""
    @State private var seedsError: String?
    @State private var showAll = false
    @State private var newIP = ""
    @State private var newRole: DeviceRole = .rx
    @State private var addError: String?
    @FocusState private var seedsFocused: Bool

    private let collapsedCount = 6
    @State private var networkText = ""
    @State private var networkError: String?
    @State private var gatewayText = ""
    @State private var gatewayError: String?
    @FocusState private var officeFocus: OfficeField?

    private enum OfficeField { case network, gateway }

    var body: some View {
        Form {
            Section {
                TextField("Red", text: $networkText, prompt: Text("10.0.0.0/24"))
                    .focused($officeFocus, equals: .network)
                    .onSubmit(commitNetwork)
                    .monospacedDigit()
                if let networkError { Text(networkError).font(.caption).foregroundStyle(.red) }
                TextField("Gateway", text: $gatewayText, prompt: Text("10.0.0.1"))
                    .focused($officeFocus, equals: .gateway)
                    .onSubmit(commitGateway)
                    .monospacedDigit()
                if let gatewayError { Text(gatewayError).font(.caption).foregroundStyle(.red) }
            } header: {
                Text("Red de la oficina")
            } footer: {
                Text("Sirve para saber si estás en la oficina o por VPN, y para avisar al configurar un equipo. Opcional.")
            }
            Section {
                TextField("IPs", text: $seedsText, prompt: Text("10.0.0.20, 10.0.0.21"), axis: .vertical)
                    .labelsHidden()
                    .focused($seedsFocused)
                    .onSubmit(commitSeeds)
                    .font(.body.monospacedDigit())
                    .accessibilityLabel("Equipos semilla")
                if let seedsError {
                    Label(seedsError, systemImage: "exclamationmark.circle.fill").font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Equipos semilla")
            } footer: {
                Text("IPs para empezar la búsqueda, separadas por comas.")
            }
            Section {
                let devices = model.settings.knownDevices
                ForEach(showAll ? devices : Array(devices.prefix(collapsedCount)), id: \.self) { device in
                    HStack {
                        Text(model.displayName(for: device))
                        Text(device.role == .tx ? "TX" : "RX")
                            .font(.caption2.weight(.semibold)).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.quaternary, in: .capsule)
                        Spacer()
                        Text(device.ip.description).foregroundStyle(.secondary).monospacedDigit()
                        Button { model.removeKnownDevice(device) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Quitar \(model.displayName(for: device))")
                    }
                }
                if devices.count > collapsedCount {
                    Button(showAll ? "Mostrar menos" : "\(devices.count - collapsedCount) más…") { showAll.toggle() }
                        .buttonStyle(.borderless)
                }
                HStack {
                    TextField("IP", text: $newIP, prompt: Text("10.0.0.60")).labelsHidden().onSubmit(addDevice).monospacedDigit()
                        .accessibilityLabel("IP del equipo nuevo")
                    Picker("Tipo", selection: $newRole) {
                        Text("RX").tag(DeviceRole.rx)
                        Text("TX").tag(DeviceRole.tx)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 90)
                    Button("Agregar", action: addDevice).buttonStyle(.glass)
                }
                if let addError { Text(addError).font(.caption).foregroundStyle(.red) }
            } header: {
                Text("Equipos conocidos (para VPN)")
            } footer: {
                Text("Fuera de la oficina no hay búsqueda automática: se consultan estos equipos.")
            }
            Section("Tiempo de espera") {
                Stepper(value: Binding(get: { model.settings.timeoutSeconds }, set: { v in model.update { $0.timeoutSeconds = v } }),
                        in: 2...30) {
                    Text("\(model.settings.timeoutSeconds) segundos")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            seedsText = SeedParser.format(model.settings.seeds)
            networkText = model.settings.officeNetwork?.description ?? ""
            gatewayText = model.settings.officeGateway?.description ?? ""
        }
        .onChange(of: officeFocus) { old, _ in
            if old == .network { commitNetwork() }
            if old == .gateway { commitGateway() }
        }
        .onChange(of: seedsFocused) { _, focused in if !focused { commitSeeds() } }
    }

    private func commitNetwork() {
        networkError = model.applyOfficeNetwork(text: networkText)
        if networkError == nil { networkText = model.settings.officeNetwork?.description ?? "" }
    }

    private func commitGateway() {
        gatewayError = model.applyOfficeGateway(text: gatewayText)
        if gatewayError == nil { gatewayText = model.settings.officeGateway?.description ?? "" }
    }

    private func commitSeeds() {
        seedsError = model.applySeeds(text: seedsText)
        // Invalid text stays visible with the error, but the saved value is untouched.
        if seedsError == nil { seedsText = SeedParser.format(model.settings.seeds) }
    }

    private func addDevice() {
        addError = model.addKnownDevice(ip: newIP, role: newRole)
        if addError == nil { newIP = ""; showAll = true }
    }
}

// MARK: Datos

private struct DataSettingsTab: View {
    @Environment(SettingsModel.self) private var model
    @State private var pendingImport: DataBundle?

    var body: some View {
        Form {
            Section("Nombres y escenas") {
                LabeledContent {
                    Button("Exportar…") { Task { await model.exportData() } }.buttonStyle(.glass)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Exportar")
                        Text("Guarda nombres de pantallas, colores y escenas en un archivo JSON.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                LabeledContent {
                    Button("Importar…") { pendingImport = model.chooseImportFile() }.buttonStyle(.glass)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Importar")
                        Text("Reemplaza los nombres y escenas actuales. Podrás deshacerlo.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let message = model.dataMessage {
                    Label(message.text, systemImage: message.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(message.kind == .success ? Color.green : Color.red)
                }
                if model.canUndoImport {
                    Button("Deshacer importación") { Task { await model.undoImport() } }.buttonStyle(.glass)
                }
            }
            Section("Archivo de configuración") {
                LabeledContent {
                    Button("Mostrar en Finder") { model.revealConfigFile() }.buttonStyle(.glass)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("config.json")
                        Text("Ajustes, nombres, escenas y plano se guardan en este archivo de tu Mac.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Text(model.lastBackupText).font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .alert("¿Importar este archivo?", isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } })) {
            Button("Importar", role: .destructive) {
                if let bundle = pendingImport { Task { await model.applyImport(bundle) } }
                pendingImport = nil
            }
            Button("Cancelar", role: .cancel) { pendingImport = nil }
        } message: {
            Text("Se reemplazarán los nombres y escenas actuales. Podrás deshacerlo.")
        }
    }
}
