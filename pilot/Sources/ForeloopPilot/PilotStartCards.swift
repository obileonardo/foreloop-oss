import ForeloopCore
import SwiftUI

/// A stopped Space is the only time a launch key belongs in the terminal well.
/// Adjacent cards select a Space. Starting a process takes a separate action.
struct PilotStartCards: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let meterError: Bool

    var body: some View {
        GeometryReader { geometry in
            let area = geometry.size
            let spaces = model.barSpaces
            let index = spaces.firstIndex { $0.id == space.id } ?? 0
            let canFlank = area.width >= 560 && spaces.count >= 3 && model.spacePair == nil
            let offsets = canFlank ? [-1, 0, 1] : [0]
            let width = min(184, max(112, area.width / (canFlank ? 3.75 : 1.25)), max(114, area.height - 94))
            let row = HStack(alignment: .top, spacing: max(style.gaps.group, width * 0.16)) {
                ForEach(offsets, id: \.self) { offset in
                    let agent = offset == 0 ? space : spaces[PilotWheelMotion.index(index + offset, count: spaces.count)]
                    PilotStartKey(space: agent, style: style, width: width, current: offset == 0,
                                  shortcut: model.spaceShortcut(for: agent.id)?.label) {
                        model.selectSpace(id: agent.id)
                        if offset == 0, model.activeSpaceID == agent.id { model.startActiveSpace() }
                    }
                }
            }
            VStack(spacing: style.gaps.group) {
                row
                if meterError {
                    Text(InterfaceLanguage.text("Couldn’t start the status-line meters."))
                        .font(PilotType.body(.text)).foregroundStyle(style.alert)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: width + 64)
            .modifier(PilotStartFit(scroll: area.height < width + (meterError ? 106 : 64)))
        }
    }
}

private struct PilotStartFit: ViewModifier {
    let scroll: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if scroll { ScrollView { content } } else { content }
    }
}

private struct PilotStartKey: View {
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let width: CGFloat
    let current: Bool
    let shortcut: String?
    let action: () -> Void
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        let red = style.signal
        let label = space.definition.name
        let ink = current ? Color.black : red
        let bright = hovered || focused
        Button(action: action) {
            VStack(spacing: current ? Gap.tight : 0) {
                VStack(spacing: width * 0.08) {
                    SpaceMark(spaceID: space.id, size: width * 0.296, iconStyle: style.look.icons)
                        .frame(width: width * 0.38, height: width * 0.38)
                        .background(current ? Color.black.opacity(Light.soft) : red.opacity(Light.soft),
                                    in: PilotPlate(cut: 7, shoulder: true))
                    Text(verbatim: label.uppercased())
                        .font(.system(size: 14, weight: .semibold).width(.condensed))
                        .tracking(Tracking.caps).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
                        .padding(.horizontal, style.gaps.group)
                }
                .foregroundStyle(ink)
                .frame(width: width, height: width)
                .background {
                    PilotIdentityPlate().fill(current ? red : red.opacity(bright ? Light.mid : Light.soft))
                    if bright { PilotIdentityPlate().stroke(current ? Color.black : red, lineWidth: LineWeight.frame) }
                }
                HStack {
                    Text(verbatim: InterfaceLanguage.text(current ? "Start" : space.terminalStatus.label).uppercased())
                        .font(PilotType.micro(.label)).tracking(Tracking.caps).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: Gap.hair)
                    if current {
                        CapsaGlyph(icon: .play, style: .solid, size: 18, layout: .roadster)
                    } else if let shortcut {
                        Text(verbatim: shortcut).font(PilotType.value(.label))
                    }
                }
                .foregroundStyle(current && bright ? Color.black : current ? style.ink : style.secondary)
                .padding(.horizontal, Gap.inside)
                .frame(width: width, height: current ? 40 : 44)
                .background(red.opacity(current ? bright ? 1 : Light.mid : Light.faint), in: PilotPlate(cut: 10))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .accessibilityLabel(current ? InterfaceLanguage.format("Start %@", label) : InterfaceLanguage.switchTo(label))
        .accessibilityValue(space.terminalStatus.label)
        .help(current ? InterfaceLanguage.format("Start %@", label) : InterfaceLanguage.switchTo(label))
    }
}

/// A diagonal shoulder and a left finger cut, measured on the selected ID plate.
private struct PilotIdentityPlate: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to: .zero)
        for point in [(0.79, 0.0), (1, 0.21), (1, 1), (0, 1), (0, 0.71),
                      (0.058, 0.65), (0.058, 0.35), (0, 0.29)] {
            path.addLine(to: CGPoint(x: w * point.0, y: h * point.1))
        }
        path.closeSubpath()
        return path
    }
}
