import SwiftUI
import PantallasKit

/// Sidebar "Fuentes": one card per source (TX) with rename, color, channel and reboot.
struct SourcesView: View {
    @Environment(AppModel.self) private var model
    @State private var sourcesModel = SourcesModel()

    private var filtered: [AppModel.SourceInfo] {
        let query = model.searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return model.sources }
        return model.sources.filter {
            $0.name.localizedStandardContains(query) || $0.channel.rawValue.contains(query)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Las fuentes son las computadoras o presentaciones que envían video. Arrastra una a una pantalla para mostrarla.")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                ForEach(filtered) { source in
                    SourceRow(source: source).environment(sourcesModel)
                }
                if model.sources.isEmpty {
                    ContentUnavailableView("Sin fuentes", systemImage: "play.rectangle",
                                           description: Text("Busca las pantallas para encontrar las fuentes de la red."))
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: model.searchText).frame(maxWidth: .infinity)
                }
            }
            .padding(EdgeInsets(top: 12, leading: 20, bottom: 24, trailing: 20))
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SourceRow: View {
    @Environment(AppModel.self) private var model
    @Environment(SourcesModel.self) private var sources
    let source: AppModel.SourceInfo

    @State private var name = ""
    @State private var confirmingReboot = false
    @State private var editingChannel = false
    @FocusState private var nameFocused: Bool

    private var operation: SourcesModel.Operation? { sources.operations[source.channel] }
    private var online: Bool { sources.isOnline(source.channel, in: model) }
    private var rebooting: Bool { operation == .rebooting }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 10).fill(Theme.sourceGradient(source.colorIndex))
                    .frame(width: 72, height: 48)
                    .overlay { Image(systemName: "play.rectangle").font(.title3).foregroundStyle(.white) }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Nombre de la fuente", text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 17, weight: .semibold))
                        .focused($nameFocused)
                        .onSubmit(commitName)
                        .onChange(of: nameFocused) { _, focused in if !focused { commitName() } }
                        .accessibilityLabel("Nombre de la fuente")
                    Text("\(pluralScreens(source.screenCount)) \(source.screenCount == 1 ? "la muestra" : "la muestran") · Canal \(source.channel.rawValue)")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    statusLabel
                }
                Spacer(minLength: 12)
                controls
            }
            if case .failed(let text) = operation { message(text) }
            if case .channelMessage(let text) = operation { message(text) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.content, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.separator, lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
        .draggable(SourceDrag(channel: source.channel)) { DragChip(name: source.name, colorIndex: source.colorIndex) }
        .accessibilityElement(children: .contain)
        .onAppear { name = source.name }
        .onChange(of: source.name) { _, new in if !nameFocused { name = new } }
        .confirmationDialog("¿Reiniciar \"\(source.name)\"?", isPresented: $confirmingReboot, titleVisibility: .visible) {
            Button("Reiniciar fuente", role: .destructive) { sources.reboot(source.channel, in: model, confirmed: true) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se cortará el video en \(pluralScreens(source.screenCount)) durante unos segundos.")
        }
    }

    private func commitName() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { name = source.name } else if clean != source.name { model.updateSource(channel: source.channel, name: clean) }
    }

    @ViewBuilder private var statusLabel: some View {
        HStack(spacing: 6) {
            if rebooting || operation == .channelChanging {
                ProgressView().controlSize(.mini)
                Text(rebooting ? "Reiniciando…" : "Cambiando canal…").font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                Circle().fill(online ? Color.green : Color.gray).frame(width: 8, height: 8)
                Text(online ? "Enviando video" : "Sin conexión").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text("Color").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize()
                ForEach(1...3, id: \.self) { index in
                    Button { model.updateSource(channel: source.channel, colorIndex: index) } label: {
                        Circle().fill(Theme.source(index)).frame(width: 20, height: 20)
                            .overlay { if source.colorIndex == index { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Color \(index)")
                    .accessibilityAddTraits(source.colorIndex == index ? .isSelected : [])
                }
            }
            Button("Editar canal…") { editingChannel = true }
                .buttonStyle(.glass).controlSize(.small)
                .disabled(!online || operation == .channelChanging || rebooting)
                .popover(isPresented: $editingChannel, arrowEdge: .bottom) {
                    ChannelEditor(source: source) { editingChannel = false }
                }
            Button("Reiniciar fuente") { confirmingReboot = true }
                .buttonStyle(.glass).controlSize(.small)
                .disabled(!online || rebooting || operation == .channelChanging)
        }
        .fixedSize()
    }

    private func message(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.red)
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(.red)
            Spacer(minLength: 0)
            Button("Cerrar") { sources.dismissMessage(source.channel) }
                .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Popover to change the channel of a source (TX). Asks for confirmation before sending anything.
private struct ChannelEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(SourcesModel.self) private var sources
    let source: AppModel.SourceInfo
    let onDone: () -> Void

    @State private var text = ""
    @State private var confirming = false

    private var target: Channel? { Channel(text) }
    private var clash: Bool {
        guard let target, target != source.channel else { return false }
        return model.sources.contains { $0.channel == target }
    }
    private var valid: Bool { target != nil && target != source.channel && !clash }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Canal de \"\(source.name)\"").font(.system(size: 13, weight: .semibold))
            TextField("4 dígitos", text: $text)
                .textFieldStyle(.roundedBorder).frame(width: 120)
                .onSubmit { if valid { confirming = true } }
                .accessibilityLabel("Canal nuevo, 4 dígitos")
            if !text.isEmpty && target == nil {
                Text("El canal debe tener 4 dígitos, por ejemplo 0005.").font(.system(size: 11)).foregroundStyle(.red)
            } else if clash {
                Text("Ya existe una fuente con ese canal.").font(.system(size: 11)).foregroundStyle(.red)
            }
            Label("Cambiar el canal de una fuente desconecta las pantallas que la muestran hasta que se vuelvan a asignar.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancelar", action: onDone)
                Button("Cambiar canal") { confirming = true }
                    .buttonStyle(.borderedProminent).disabled(!valid)
            }
        }
        .padding(14).frame(width: 300)
        .onAppear { text = source.channel.rawValue }
        .confirmationDialog("¿Cambiar el canal de \"\(source.name)\" a \(text)?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Cambiar canal", role: .destructive) {
                if let target { sources.changeChannel(source.channel, to: target, in: model) }
                onDone()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Las \(pluralScreens(source.screenCount)) que la muestran dejarán de verla hasta que se vuelvan a asignar.")
        }
    }
}

/// The floating chip that follows a dragged source (design E6).
struct DragChip: View {
    let name: String
    let colorIndex: Int

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Theme.source(colorIndex)).frame(width: 10, height: 10)
            Text(name).font(.system(size: 13, weight: .semibold))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassEffect(.regular, in: Capsule())
    }
}
