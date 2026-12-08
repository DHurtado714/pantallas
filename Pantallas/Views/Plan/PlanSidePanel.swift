import SwiftUI
import UniformTypeIdentifiers
import PantallasKit

/// Edit mode side panel: "Sin ubicar" (draggable screens), "Áreas", grid toggle and the keyboard hint.
struct PlanSidePanel: View {
    @Environment(AppModel.self) private var app

    private var plan: PlanModel { app.plan }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                unplacedSection
                Divider()
                areasSection
                Divider()
                @Bindable var plan = plan
                Toggle("Anclar a la cuadrícula", isOn: $plan.snapEnabled).toggleStyle(.checkbox)
                Text("Mantén ⌥ al arrastrar para moverla libremente. Flechas: mover 1 celda.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .frame(width: 270)
        .background(Theme.content)
        .overlay(alignment: .leading) { Divider() }
    }

    // MARK: Sin ubicar

    private var unplacedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Sin ubicar").font(.headline)
                Text("\(plan.unplacedCount)").font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 1)
                    .background(Theme.control2, in: Capsule())
                    .accessibilityLabel("\(plan.unplacedCount) sin ubicar")
                Spacer()
            }
            Text("Pantallas que todavía no están en el plano. Arrástralas a su lugar.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if plan.unplacedCount == 0 {
                Label("Todas las pantallas están en el plano", systemImage: "checkmark.circle")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                ForEach(plan.unplacedOnFloor) { UnplacedRow(item: $0) }
                if !plan.unplacedWithoutFloor.isEmpty {
                    Text("Sin piso").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 4)
                    Text("Aún no tienen piso asignado (se asigna en el inspector). Puedes ubicarlas aquí igual.")
                        .font(.system(size: 11)).foregroundStyle(.tertiary)
                    ForEach(plan.unplacedWithoutFloor) { UnplacedRow(item: $0) }
                }
                Button { plan.placeUnplacedInRow() } label: { Label("Colocar en fila", systemImage: "rectangle.split.3x1") }
                    .buttonStyle(.glass).controlSize(.small)
            }
        }
    }

    // MARK: Áreas

    private var areasSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Áreas").font(.headline)
            if plan.plan.areas.isEmpty {
                Text("Aún no hay áreas en este piso.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(plan.plan.areas) { area in
                HStack(spacing: 8) {
                    Circle().fill(PlanStyle.areaTint(area.id)).frame(width: 8, height: 8)
                    Text(area.name).font(.system(size: 12)).lineLimit(1)
                    Spacer()
                    Button { plan.renamingAreaID = area.id; plan.selectArea(area.id) } label: { Image(systemName: "pencil") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Renombrar").accessibilityLabel("Renombrar \(area.name)")
                    Button { requestDelete(area) } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Eliminar área").accessibilityLabel("Eliminar \(area.name)")
                }
                .padding(.vertical, 3).padding(.horizontal, 8)
                .background(plan.selectedAreaID == area.id ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
                .onTapGesture { plan.selectArea(area.id) }
            }
            Button { plan.addingArea = true } label: { Label("Agregar área", systemImage: "plus") }
                .buttonStyle(.glass).controlSize(.small)
        }
    }

    private func requestDelete(_ area: PlanArea) {
        if plan.screenCount(inArea: area.id) > 0 { plan.pendingDeleteAreaID = area.id } else { plan.removeArea(id: area.id) }
    }
}

/// A screen waiting to be placed: draggable onto the canvas, or placed in the next free slot with the button (keyboard friendly).
private struct UnplacedRow: View {
    @Environment(AppModel.self) private var app
    let item: ScreenItem

    var body: some View {
        let key = item.device.stableKey
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 5).fill(Theme.sourceGradient(item.source?.colorIndex ?? 1))
                .frame(width: 28, height: 21)
                .overlay(Image(systemName: "tv").font(.system(size: 10)).foregroundStyle(.white.opacity(0.9)))
            Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Spacer()
            Button { app.plan.edit { $0.placeInRow(screenKeys: [key]) } } label: { Image(systemName: "plus.circle") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help("Colocar en el plano").accessibilityLabel("Colocar \(item.name) en el plano")
        }
        .padding(6)
        .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onDrag {
            app.plan.draggingKey = key
            return NSItemProvider(object: "pantallas-tv:\(key)" as NSString)
        } preview: {
            Text(item.name).font(.system(size: 12, weight: .semibold)).padding(8).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name), sin ubicar")
        .accessibilityAction(named: "Colocar en el plano") { app.plan.edit { $0.placeInRow(screenKeys: [key]) } }
    }
}
