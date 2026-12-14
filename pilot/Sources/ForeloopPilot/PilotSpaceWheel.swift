import AppKit
import ForeloopCore
import SwiftUI

/// A fixed instrument housing and a rolling row of agent keys. Space selection, including terminal
/// focus, is immediate. Only the keys travel, and only while a change is in flight.
struct PilotSpaceWheel: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var turn: PilotWheelMotion?

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var body: some View {
        let spaces = model.barSpaces
        let ids = spaces.map(\.id)
        let index = ids.firstIndex(of: model.activeSpaceID) ?? 0
        GeometryReader { geometry in
            let width = geometry.size.width
            let radius = (spaces.count > 3 && width >= 850) ? 2 : 1
            let step = min(224, width / (radius == 2 ? 5.22 : 3.31))
            ZStack {
                PilotClusterSeat(style: style, count: spaces.count, index: index)
                    .frame(width: step * 1.27, height: 84)
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: turn == nil || reduceMotion)) { _ in
                    let position = turn?.position(at: now) ?? Double(index)
                    belt(spaces, position: position, step: step, radius: radius)
                        .frame(width: width, height: geometry.size.height)
                        .overlay {
                            PilotWheelInput(position: position) { direction in
                                rotate(direction, ids: ids)
                            }
                            .accessibilityHidden(true)
                        }
                }
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.032),
                                           .init(color: .black, location: 0.968), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                }
                .clipped()
                .contentShape(Rectangle())
            }
            .frame(width: width, height: geometry.size.height)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(InterfaceLanguage.text("Spaces"))
        .accessibilityValue(model.activeSpace.definition.name)
        .accessibilityAdjustableAction { direction in
            rotate(direction == .increment ? 1 : -1, ids: ids)
        }
        .onChange(of: ids) { _, _ in turn = nil }
        .onChange(of: reduceMotion) { _, _ in turn = nil }
        .onChange(of: model.activeSpaceID) { previous, next in
            guard let old = ids.firstIndex(of: previous), let new = ids.firstIndex(of: next) else { turn = nil; return }
            let start = turn?.destination ?? old
            guard PilotWheelMotion.index(start, count: ids.count) != new else { return }
            travel(to: PilotWheelMotion.nearest(new, from: start, count: ids.count), from: start)
        }
        .task(id: turn) {
            guard let turn else { return }
            do {
                try await Task.sleep(for: .seconds(turn.duration))
                if self.turn == turn { self.turn = nil }
            } catch {}
        }
    }

    private func travel(to slot: Int, from initial: Int) {
        guard slot != initial, !reduceMotion else { turn = nil; return }
        let time = now
        turn = PilotWheelMotion(start: turn?.position(at: time) ?? Double(initial), destination: slot, began: time)
    }

    private func rotate(_ direction: Int, ids: [String]) {
        guard ids.count > 1, let current = ids.firstIndex(of: model.activeSpaceID) else { return }
        let start = turn?.destination ?? current
        let slot = start + direction
        travel(to: slot, from: start)
        model.selectSpace(id: ids[PilotWheelMotion.index(slot, count: ids.count)])
    }

    private func belt(_ spaces: [SpaceRuntime], position: Double, step: CGFloat, radius: Int) -> some View {
        let centre = Int(position.rounded())
        let span = spaces.count > 1 ? radius + 1 : 0
        let slots = spaces.isEmpty ? [] : Array((centre - span)...(centre + span))
        return ZStack {
            ForEach(slots, id: \.self) { slot in
                let index = PilotWheelMotion.index(slot, count: spaces.count)
                let distance = Double(slot) - position
                let depth = abs(distance)
                let edge = min(Double(radius + 1), Double(spaces.count + 1) / 2)
                if depth < edge {
                    let space = spaces[index]
                    let duplicate = PilotWheelMotion.nearest(index, from: centre, count: spaces.count) != slot
                    let prominence = max(0, 1 - depth)
                    let fade = min(1, (edge - depth) * 2)
                    let dim = contrast == .increased ? 1 : max(0.48, 1 - depth * 0.36)
                    PilotWheelKey(space: space, model: model, style: style, prominence: prominence,
                                  meter: model.spaceMeter(for: space.id), duplicate: duplicate) {
                        travel(to: slot, from: turn?.destination ?? centre)
                        model.selectSpace(id: space.id)
                    }
                    .frame(width: step * (0.97 + 0.21 * prominence), height: 66)
                    .scaleEffect(1 - min(0.2, depth * 0.11))
                    .opacity(dim * fade)
                    .offset(x: step * distance * (1.25 - 0.105 * depth), y: -3 + min(8, depth * 5))
                    .accessibilityHidden(duplicate || depth > Double(radius) + 0.5)
                    .zIndex(-depth)
                }
            }
        }
    }
}

private struct PilotWheelKey: View {
    @ObservedObject var space: SpaceRuntime
    let model: PilotModel
    let style: WorkspaceStyle
    let prominence: Double
    let meter: SpaceMeterReading?
    let duplicate: Bool
    let action: () -> Void
    @State private var hovered = false
    @FocusState private var focused: Bool

    private var warning: Bool {
        guard let meter else { return false }
        switch meter.kind {
        case .memory: return model.systemMemory?.pressure == .critical
        case .quota: return model.usageWarningPercent.map { meter.percent >= Double($0) } ?? false
        }
    }

    var body: some View {
        let selected = space.id == model.activeSpaceID
        Button(action: action) {
            PilotSpaceTabFace(spaceID: space.id, name: space.definition.name, selected: selected, hovered: hovered,
                              focused: focused, installed: space.resolution.isInstalled,
                              shortcutLabel: model.spaceShortcut(for: space.id)?.label, style: style,
                              attention: space.attention, meter: meter, prominence: prominence, warning: warning)
        }
        .buttonStyle(.plain)
        .focusable(!duplicate)
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .accessibilityLabel(InterfaceLanguage.format("%@ Space", space.definition.name))
        .accessibilityValue(spaceStatusLabel(space, meter))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .spaceKeyDetails(space, model: model, showsAttentionOverlay: false)
    }
}

/// A fixed recess in the centre. The keys travel behind the two sloping shoulders.
struct PilotHousing: Shape {
    var recess: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: w * x, y: h * y)
        }
        p.move(to: at(0.024, 0.47))
        p.addLine(to: at(0.093, 0.115))
        p.addQuadCurve(to: at(0.15, 0.043), control: at(0.107, 0.052))
        p.addQuadCurve(to: at(0.85, 0.043), control: at(0.5, -0.036))
        p.addQuadCurve(to: at(0.907, 0.115), control: at(0.893, 0.052))
        p.addLine(to: at(0.976, 0.47))
        p.addQuadCurve(to: at(0.976, 0.64), control: at(0.997, 0.554))
        p.addLine(to: at(0.912, 0.92))
        p.addQuadCurve(to: at(0.847, 0.98), control: at(0.90, 0.98))
        p.addLine(to: at(0.72, 0.98))
        p.addCurve(to: at(0.28, 0.98), control1: at(0.57, 0.98 - recess), control2: at(0.43, 0.98 - recess))
        p.addLine(to: at(0.153, 0.98))
        p.addQuadCurve(to: at(0.088, 0.92), control: at(0.1, 0.98))
        p.addLine(to: at(0.024, 0.64))
        p.addQuadCurve(to: at(0.024, 0.47), control: at(0.003, 0.554))
        p.closeSubpath()
        return p
    }
}

struct PilotClusterSeat: View {
    let style: WorkspaceStyle
    let count: Int
    let index: Int

    var body: some View {
        ZStack {
            PilotHousing(recess: 0.085)
                .fill(LinearGradient(colors: [Color(hex: style.pilot.rule), Color(hex: style.pilot.trough),
                                              Color(hex: style.pilot.rule)],
                                     startPoint: .top, endPoint: .bottom))
            PilotHousing().fill(Color.black).padding(.horizontal, 9).padding(.top, 6).padding(.bottom, 11)
            // The gear strip reads the actual Space order even across the wrap.
            HStack(spacing: 3) {
                ForEach(0..<count, id: \.self) { slot in
                    Rectangle()
                        .fill(slot == index ? style.focus : style.ink.opacity(0.31))
                        .frame(width: slot == index ? 9 : 4, height: slot == index ? 3 : 2)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 9)
        }
        .accessibilityHidden(true)
    }
}

/// Only wheel events hit this view. Clicks, context menus and keyboard actions stay on the real buttons.
struct PilotWheelInput: NSViewRepresentable {
    let position: Double
    let rotate: (Int) -> Void

    func makeNSView(context: Context) -> Receiver { Receiver() }
    func updateNSView(_ view: Receiver, context: Context) {
        view.position = position
        view.rotate = rotate
    }

    final class Receiver: NSView {
        var position: Double = 0
        var rotate: ((Int) -> Void)?
        private var travel: CGFloat = 0
        private var last: TimeInterval = 0

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard NSApp.currentEvent?.type == .scrollWheel else { return nil }
            return super.hitTest(point)
        }

        override func scrollWheel(with event: NSEvent) {
            guard event.momentumPhase.isEmpty else { return }
            let x = event.scrollingDeltaX, y = event.scrollingDeltaY
            let delta = abs(x) > abs(y) ? x : y
            guard delta != 0 else { return }
            if event.phase == .began || event.timestamp - last > 0.22 || travel * delta < 0 { travel = 0 }
            last = event.timestamp
            travel += delta
            let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 40 : 1
            guard abs(travel) >= threshold else { return }
            rotate?(travel < 0 ? 1 : -1)
            travel = 0
        }
    }
}
