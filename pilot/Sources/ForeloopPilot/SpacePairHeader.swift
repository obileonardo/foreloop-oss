import ForeloopCore
import SwiftUI

extension WorkspaceStyle {
    var spacePairRule: Color {
        switch chrome {
        case .siloRegister: SiloColors(siloTheme).rule
        case .severanceHousing: ink.opacity(Light.strong)
        case .controlPanel, .pilotHUD: bracket
        }
    }
}

struct SpacePairHeader: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let right: Bool
    @FocusState private var keyFocus: Bool
    @FocusState private var exitFocus: Bool

    static func height(for chrome: WindowChrome) -> CGFloat {
        switch chrome {
        case .controlPanel: 42
        case .siloRegister: 73
        case .severanceHousing: 36
        case .pilotHUD: 34
        }
    }

    private var focused: Bool { space.id == model.activeSpaceID }
    private var roadster: Bool { style.chrome == .pilotHUD }
    private var workstation: Bool { style.chrome == .controlPanel }
    private var plate: Color { workstation ? style.drawingStamp : style.ink }
    private var ink: Color { focused && !roadster ? style.rail : style.ink }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Gap.close) {
                Button { model.selectSpace(id: space.id) } label: {
                    HStack(spacing: Gap.close) {
                        SpaceMark(spaceID: space.id, size: 14, iconStyle: style.look.icons)
                        Text(verbatim: workstation ? space.definition.name : space.definition.name.uppercased())
                            .font(style.uiFont(.text, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    }
                    .padding(.horizontal, Gap.close).frame(height: 24)
                    .foregroundStyle(ink)
                    .background(focused && !roadster ? plate : .clear)
                    .overlay {
                        if focused && roadster { brackets }
                        if keyFocus { Rectangle().strokeBorder(style.focus, lineWidth: LineWeight.strong) }
                    }
                }
                .buttonStyle(.plain).focused($keyFocus)
                .accessibilityLabel(InterfaceLanguage.format("Focus %@ Space", space.definition.name))
                .accessibilityAddTraits(focused ? .isSelected : [])
                if focused {
                    ViewThatFits(in: .horizontal) {
                        Text(InterfaceLanguage.text("Focused").uppercased()).font(style.monoFont(.label, weight: .semibold)).tracking(Tracking.caps)
                            .foregroundStyle(style.secondary).fixedSize()
                        Color.clear.frame(width: 0)
                    }.accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                if right {
                    let exitText = InterfaceLanguage.text("Exit split")
                    Button(action: model.closeSpacePair) {
                        Text(verbatim: workstation ? exitText : exitText.uppercased())
                            .font(style.uiFont(.label, weight: .semibold)).fixedSize()
                            .padding(.horizontal, Gap.close).frame(height: Height.small)
                            .foregroundStyle(style.ink)
                            .overlay {
                                Rectangle().strokeBorder(exitFocus ? style.focus : style.spacePairRule,
                                                         lineWidth: exitFocus ? LineWeight.strong : LineWeight.rule)
                            }
                    }
                    .buttonStyle(.plain).focused($exitFocus).focusEffectDisabled()
                    .accessibilityLabel(exitText)
                }
            }
            .padding(.horizontal, Gap.close)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(workstation ? style.drawingSurface : style.chrome == .siloRegister ? SiloColors(style.siloTheme).panel : .clear)
            WorkspaceRule(.frame)
            if style.chrome == .siloRegister {
                TerminalTabStrip(model: model, space: space)
            }
        }
    }

    private var brackets: some View {
        GeometryReader { g in
            Path { p in
                for x in [CGFloat(1), g.size.width - 1] {
                    let inset: CGFloat = x == 1 ? 6 : -6
                    p.move(to: CGPoint(x: x + inset, y: 1))
                    p.addLine(to: CGPoint(x: x, y: 1))
                    p.addLine(to: CGPoint(x: x, y: g.size.height - 1))
                    p.addLine(to: CGPoint(x: x + inset, y: g.size.height - 1))
                }
            }.stroke(style.ink, lineWidth: LineWeight.frame)
        }.allowsHitTesting(false)
    }
}
