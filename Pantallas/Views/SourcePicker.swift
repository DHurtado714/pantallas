import SwiftUI
import PantallasKit

/// "Elegir fuente" popover. Choosing a source switches every screen in `screens`.
struct SourcePicker: View {
    @Environment(AppModel.self) private var model
    let screens: [ScreenItem]
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Elegir fuente").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            ForEach(model.sources) { source in
                let isCurrent = !screens.isEmpty && screens.allSatisfy { $0.device.channel == source.channel }
                Button {
                    model.switchSource(to: source.channel, screens: screens)
                    onDone()
                } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 8).fill(Theme.sourceGradient(source.colorIndex))
                            .frame(width: 56, height: 36)
                            .overlay { Image(systemName: "play.rectangle").foregroundStyle(.white) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.name).font(.system(size: 13, weight: .semibold))
                            Text("\(pluralScreens(source.screenCount)) \(source.screenCount == 1 ? "la muestra" : "la muestran")")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isCurrent { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                    .padding(10)
                    .background(isCurrent ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .draggable(SourceDrag(channel: source.channel)) { DragChip(name: source.name, colorIndex: source.colorIndex) }
                .accessibilityLabel("\(source.name), \(pluralScreens(source.screenCount))\(isCurrent ? ", actual" : "")")
            }
            if model.sources.isEmpty {
                Text("Todavía no hay fuentes disponibles.").font(.callout).foregroundStyle(.secondary).padding(10)
            }
            Text("También puedes arrastrar una fuente sobre una pantalla.")
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 2)
        }
        .padding(10)
        .frame(width: 320)
    }
}
