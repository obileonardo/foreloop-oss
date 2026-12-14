import ForeloopCore
import SwiftUI

extension WorkspaceStyle {
    var spacePairRule: Color {
        switch chrome {
        case .siloRegister: SiloColors(siloTheme).rule
        case .severanceHousing: ink.opacity(0.67)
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
            HStack(spacing: 8) {
                Button { model.selectSpace(id: space.id) } label: {
                    HStack(spacing: 6) {
                        SpaceMark(spaceID: space.id, size: 14, iconStyle: style.look.icons)
                        Text(verbatim: workstation ? space.definition.name : space.definition.name.uppercased())
                            .font(style.uiFont(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    }
                    .padding(.horizontal, 7).frame(height: 24)
                    .foregroundStyle(ink)
                    .background(focused && !roadster ? plate : .clear)
                    .overlay {
                        if focused && roadster { brackets }
                        if keyFocus { Rectangle().strokeBorder(style.focus, lineWidth: 2) }
                    }
                }
                .buttonStyle(.plain).focused($keyFocus)
                .accessibilityLabel("Focus \(space.definition.name) Space")
                .accessibilityAddTraits(focused ? .isSelected : [])
                if focused {
                    ViewThatFits(in: .horizontal) {
                        Text("FOCUSED").font(style.monoFont(size: 8.5, weight: .semibold)).tracking(0.5)
                            .foregroundStyle(style.secondary).fixedSize()
                        Color.clear.frame(width: 0)
                    }.accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                if right {
                    Button(action: model.closeSpacePair) {
                        Text(verbatim: workstation ? "Exit split" : "EXIT SPLIT")
                            .font(style.uiFont(size: 10.5, weight: .semibold)).fixedSize()
                            .padding(.horizontal, 6).frame(height: 24)
                            .foregroundStyle(style.ink)
                            .overlay { Rectangle().strokeBorder(style.spacePairRule) }
                    }
                    .buttonStyle(.plain).accessibilityLabel("Exit split")
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(workstation ? style.drawingSurface : style.chrome == .siloRegister ? SiloColors(style.siloTheme).panel : .clear)
            Rectangle().fill(style.spacePairRule).frame(height: 1).accessibilityHidden(true)
            if style.chrome == .siloRegister {
                SiloTabHeaders(model: model, space: space)
                    .environment(\.siloTheme, style.siloTheme)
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
            }.stroke(style.ink, lineWidth: 1.5)
        }.allowsHitTesting(false)
    }
}
