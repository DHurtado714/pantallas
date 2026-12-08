import SwiftUI
import AppKit
import PantallasKit

/// Named coordinate space of the (zoomed, not transformed) plane frame. Gesture and drop positions are divided by the zoom.
private let outerSpace = "planeOuter"

/// The 1400x700 pt virtual plane: grid, areas and TVs, with all edit gestures.
struct PlaneView: View {
    @Environment(AppModel.self) private var app
    @FocusState private var focused: Bool
    @State private var tvDrag: TVDrag?
    @State private var areaDrag: AreaDrag?
    @State private var resizeDrag: AreaDrag?
    @State private var hover: CGPoint?

    private struct TVDrag: Equatable { var key: String; var translation: CGSize }
    private struct AreaDrag: Equatable { var id: String; var translation: CGSize }

    private var plan: PlanModel { app.plan }
    private var zoom: Double { plan.zoom }
    private var editing: Bool { plan.isEditing }

    private var snapped: Bool { plan.snapEnabled && !NSEvent.modifierFlags.contains(.option) }

    var body: some View {
        let snap = snapped
        let current = plan.plan
        let areas = displayedAreas(current, snapped: snap)
        ZStack(alignment: .topLeading) {
            PlanStyle.plane
            PlanGrid()
            ForEach(areas) { area in
                AreaShape(area: area, selected: plan.selectedAreaID == area.id, editing: editing,
                          onMove: { translation, ended in moveArea(area.id, translation, ended: ended) },
                          onResize: { translation, ended in resizeArea(area.id, translation, ended: ended) })
            }
            ForEach(plan.placedScreens, id: \.item.id) { entry in
                tile(entry.item, placement: entry.placement)
            }
            overlays(current, snapped: snap)
        }
        .frame(width: PlanGeometry.width, height: PlanGeometry.height, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { focused = true; plan.clearSelection() }
        .scaleEffect(zoom, anchor: .topLeading)
        .frame(width: PlanGeometry.width * zoom, height: PlanGeometry.height * zoom, alignment: .topLeading)
        .coordinateSpace(name: outerSpace)
        .onDrop(of: [.plainText], delegate: PlaneDrop(plan: plan, hover: $hover, zoom: zoom, snapped: { snapped }))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .delete, .deleteForward]) { press in
            guard editing else { return .ignored }
            switch press.key {
            case .leftArrow: plan.nudgeSelection(dx: -1, dy: 0)
            case .rightArrow: plan.nudgeSelection(dx: 1, dy: 0)
            case .upArrow: plan.nudgeSelection(dx: 0, dy: -1)
            case .downArrow: plan.nudgeSelection(dx: 0, dy: 1)
            default: deleteSelection()
            }
            return .handled
        }
        .onChange(of: editing) { _, now in if now { focused = true } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Plano de \(plan.floor?.name ?? "piso")")
    }

    // MARK: Tiles

    @ViewBuilder private func tile(_ item: ScreenItem, placement: PlanPlacement) -> some View {
        let key = item.device.stableKey
        let selected = app.selection.contains(item.id)
        let dragging = tvDrag?.key == key
        let offset = dragging ? rawOrigin(placement, tvDrag?.translation ?? .zero) : (placement.x, placement.y)
        let base = PlanTile(item: item, selected: selected)
            .opacity(dragging ? 0.85 : 1)
            .scaleEffect(dragging ? 1.04 : 1)
            .offset(x: offset.0, y: offset.1)
            .zIndex(dragging ? 10 : 1)
            .onTapGesture {
                focused = true
                let flags = NSEvent.modifierFlags
                plan.selectScreen(item, command: flags.contains(.command), shift: flags.contains(.shift))
            }
        if editing {
            base
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(outerSpace))
                    .onChanged { tvDrag = TVDrag(key: key, translation: $0.translation) }
                    .onEnded { value in
                        tvDrag = nil
                        let origin = rawOrigin(placement, value.translation)
                        plan.place(key: key, at: origin, snapped: snapped)
                        if !app.selection.contains(item.id) { plan.selectScreen(item, command: false, shift: false) }
                    })
                .contextMenu {
                    Button("Quitar del plano", systemImage: "rectangle.badge.minus") { plan.unplace(keys: [key]) }
                }
                .accessibilityAction(named: "Quitar del plano") { plan.unplace(keys: [key]) }
        } else {
            base
                .dropDestination(for: SourceDrag.self) { drops, _ in
                    guard let drop = drops.first else { return false }
                    app.dropSource(drop.channel, on: item)
                    return true
                }
        }
    }

    private func rawOrigin(_ placement: PlanPlacement, _ translation: CGSize) -> (Double, Double) {
        (placement.x + translation.width / zoom, placement.y + translation.height / zoom)
    }

    /// Operational mode: a source dropped on a TV switches it (and the selection if the TV is part of it).
    /// Expects the channel string (`Channel.rawValue`, e.g. "0003") as plain text.
    // MARK: Areas

    private func displayedAreas(_ current: FloorPlan, snapped: Bool) -> [PlanArea] {
        var preview = current
        if let drag = areaDrag, let area = current.areas.first(where: { $0.id == drag.id }) {
            preview.moveArea(id: drag.id, to: (area.x + drag.translation.width / zoom, area.y + drag.translation.height / zoom), snap: snapped)
        }
        if let drag = resizeDrag, let area = current.areas.first(where: { $0.id == drag.id }) {
            preview.resizeArea(id: drag.id, to: (area.width + drag.translation.width / zoom, area.height + drag.translation.height / zoom), snap: snapped)
        }
        return preview.areas
    }

    private func moveArea(_ id: String, _ translation: CGSize, ended: Bool) {
        if !ended { areaDrag = AreaDrag(id: id, translation: translation); return }
        areaDrag = nil
        guard let area = plan.plan.areas.first(where: { $0.id == id }) else { return }
        plan.moveArea(id: id, to: (area.x + translation.width / zoom, area.y + translation.height / zoom), snapped: snapped)
    }

    private func resizeArea(_ id: String, _ translation: CGSize, ended: Bool) {
        if !ended { resizeDrag = AreaDrag(id: id, translation: translation); return }
        resizeDrag = nil
        guard let area = plan.plan.areas.first(where: { $0.id == id }) else { return }
        plan.resizeArea(id: id, to: (area.width + translation.width / zoom, area.height + translation.height / zoom), snapped: snapped)
    }

    // MARK: Overlays (landing outline, hint, drag chip)

    @ViewBuilder private func overlays(_ current: FloorPlan, snapped snap: Bool) -> some View {
        if let drag = tvDrag, let placement = current.placement(for: drag.key) {
            let origin = rawOrigin(placement, drag.translation)
            landing(origin: origin, snapped: snap)
        }
        if let hover, let key = plan.draggingKey {
            let origin = (Double(hover.x / zoom) - PlanGeometry.tvWidth / 2, Double(hover.y / zoom) - PlanGeometry.tvHeight / 2)
            landing(origin: origin, snapped: snap)
            Text("\(plan.screen(forKey: key)?.name ?? "Pantalla") · arrastrando…")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .glassEffect(.regular, in: .capsule)
                .offset(x: Double(hover.x / zoom) + 12, y: Double(hover.y / zoom) + 26)
                .allowsHitTesting(false)
                .zIndex(30)
        }
    }

    @ViewBuilder private func landing(origin: (Double, Double), snapped snap: Bool) -> some View {
        let spot = plan.landing(for: origin, snapped: snap)
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            .frame(width: PlanGeometry.tvWidth, height: PlanGeometry.tvHeight)
            .offset(x: spot.x, y: spot.y)
            .allowsHitTesting(false)
            .zIndex(20)
        Text(hint(area: spot.area, snapped: snap))
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.accentColor, in: Capsule())
            .fixedSize()
            .offset(x: spot.x, y: max(spot.y - 24, 2))
            .allowsHitTesting(false)
            .zIndex(21)
            .accessibilityHidden(true)
    }

    private func hint(area: String?, snapped: Bool) -> String {
        guard snapped else { return "Posición libre" }
        return area.map { "\($0) · se ancla aquí" } ?? "Se ancla aquí"
    }

    // MARK: Delete

    private func deleteSelection() {
        if let id = plan.selectedAreaID {
            if plan.screenCount(inArea: id) > 0 { plan.pendingDeleteAreaID = id } else { plan.removeArea(id: id) }
        } else {
            let keys = plan.selectedPlacedKeys
            if !keys.isEmpty { plan.unplace(keys: keys) }
        }
    }
}

/// Accepts a screen dragged out of the "Sin ubicar" panel (`PlanModel.draggingKey`) and places it where it was dropped.
private struct PlaneDrop: DropDelegate {
    let plan: PlanModel
    @Binding var hover: CGPoint?
    let zoom: Double
    let snapped: () -> Bool

    func validateDrop(info: DropInfo) -> Bool { plan.isEditing && plan.draggingKey != nil }

    func dropEntered(info: DropInfo) { hover = info.location }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        hover = info.location
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) { hover = nil }

    func performDrop(info: DropInfo) -> Bool {
        defer { hover = nil; plan.draggingKey = nil }
        guard let key = plan.draggingKey else { return false }
        let origin = (Double(info.location.x / zoom) - PlanGeometry.tvWidth / 2, Double(info.location.y / zoom) - PlanGeometry.tvHeight / 2)
        plan.place(key: key, at: origin, snapped: snapped())
        return true
    }
}

/// A room on the plan: tinted rounded rectangle with a label; draggable and resizable in edit mode.
private struct AreaShape: View {
    @Environment(AppModel.self) private var app
    let area: PlanArea
    let selected: Bool
    let editing: Bool
    let onMove: (CGSize, Bool) -> Void
    let onResize: (CGSize, Bool) -> Void

    private var plan: PlanModel { app.plan }
    private var tint: Color { PlanStyle.areaTint(area.id) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14).fill(tint.opacity(0.10))
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(selected ? Color.accentColor : tint.opacity(0.45),
                              style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: selected ? [] : [6, 4]))
            Text(area.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint.mix(with: .primary, by: 0.35))
                .padding(.horizontal, 10).padding(.top, 7).lineLimit(1)
            if editing && selected {
                Circle().fill(Color.accentColor).frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .frame(width: 28, height: 28).contentShape(Rectangle())
                    .position(x: area.width - 4, y: area.height - 4)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(outerSpace))
                        .onChanged { onResize($0.translation, false) }
                        .onEnded { onResize($0.translation, true) })
                    .accessibilityLabel("Cambiar tamaño de \(area.name)")
                    .accessibilityHint("Usa las flechas del teclado para mover el área")
            }
        }
        .frame(width: area.width, height: area.height)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .offset(x: area.x, y: area.y)
        .onTapGesture(count: 2) { if editing { plan.selectArea(area.id); plan.renamingAreaID = area.id } }
        .onTapGesture { plan.selectArea(area.id) }
        .gesture(editing ? DragGesture(minimumDistance: 3, coordinateSpace: .named(outerSpace))
            .onChanged { if !selected { plan.selectArea(area.id) }; onMove($0.translation, false) }
            .onEnded { onMove($0.translation, true) } : nil)
        .popover(isPresented: Binding(get: { plan.renamingAreaID == area.id },
                                      set: { if !$0, plan.renamingAreaID == area.id { plan.renamingAreaID = nil } }),
                 arrowEdge: .bottom) {
            RenameAreaForm(area: area)
        }
        .contextMenu {
            if editing {
                Button("Renombrar…", systemImage: "pencil") { plan.selectArea(area.id); plan.renamingAreaID = area.id }
                Button("Eliminar área", systemImage: "trash", role: .destructive) {
                    if plan.screenCount(inArea: area.id) > 0 { plan.pendingDeleteAreaID = area.id } else { plan.removeArea(id: area.id) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Área \(area.name)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .zIndex(0)
    }
}

private struct RenameAreaForm: View {
    @Environment(AppModel.self) private var app
    let area: PlanArea
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nombre del área").font(.headline)
            TextField("Nombre", text: $name).textFieldStyle(.roundedBorder).frame(width: 220).onSubmit(save)
            HStack {
                Spacer()
                Button("Cancelar") { app.plan.renamingAreaID = nil }.keyboardShortcut(.cancelAction)
                Button("Guardar", action: save).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(14)
        .onAppear { name = area.name }
    }

    private func save() {
        app.plan.renameArea(id: area.id, to: name)
        app.plan.renamingAreaID = nil
    }
}
