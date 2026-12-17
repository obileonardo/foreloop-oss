import ForeloopCore
import SwiftUI

extension WorkspaceStyle {
    /// The monitor supplies its own background and the page lets it show through.
    var pageGround: Color { palette == nil ? terminal : .clear }
    var pageRail: Color { palette == nil ? sidebar : sidebar.opacity(onCRT ? Light.mid : Light.half) }
    var pageHeaderHeight: CGFloat { onCRT ? 44 : 50 }
}

/// A page stands on the layout's own screen, under its header, so this adds only the page's edge: the drawing's frame,
/// the register's rule, the tube's lower double rule, or nothing on the cockpit's glass.
struct WorkspacePageFrame: ViewModifier {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    private var glow: CGFloat {
        SeverancePalette.glowStrength(percent: model.severanceGlowPercent, increasedContrast: contrast == .increased,
                                       reduceTransparency: opaque)
    }

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            let bow = min(50, max(22, geometry.size.width * 0.033))
            Group {
                if model.workspaceMode != .studio {
                    // Classic and Focus have no screen of their own, so the page brings the ground.
                    content.background { WindowBackdrop(style: style) }
                } else {
                    switch style.layout {
                    case .workstation:
                        content.background(style.drawingSurface).overlay { DrawingFrame(style: style) }
                    case .silo:
                        content.background(style.pageGround).overlay {
                            Rectangle().strokeBorder(style.frameRule, lineWidth: LineWeight.rule).allowsHitTesting(false)
                            SiloCornerTicks(color: style.ink, length: 12).padding(LineWeight.rule).allowsHitTesting(false)
                        }
                    case .severance:
                        VStack(spacing: Gap.tight) {
                            content
                            CRTDoubleRule(bow: -6.5, color: style.ink, strength: glow)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                        .padding(.top, Gap.inside)
                        .padding(.bottom, Gap.close)
                    case .roadster:
                        content
                            .padding(.horizontal, Gap.inside)
                            .padding(.bottom, bow * 0.5 + Gap.tight)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.severanceProgramStrength, style.onCRT ? glow : 0)
        }
    }
}

/// A page's line across: the frame's own rule, except on the tube, where a straight line would cut the glass. There it
/// bends with it and fades before the edge.
struct PageRule: View {
    enum Edge { case top, bottom }
    let edge: Edge
    @Environment(\.workspaceStyle) private var style

    init(_ edge: Edge) { self.edge = edge }

    var body: some View {
        if style.onCRT {
            GlassLine(bow: edge == .top ? -2 : 2)
                .stroke(style.frameRule, lineWidth: LineWeight.rule)
                .frame(height: LineWeight.rule)
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                                           .init(color: .black, location: 0.96), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .padding(.vertical, -Gap.tight)
                }
                .accessibilityHidden(true)
        } else {
            WorkspaceRule(.frame)
        }
    }

    private struct GlassLine: Shape {
        let bow: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY), control: CGPoint(x: rect.midX, y: rect.midY + 2 * bow))
            return path
        }
    }
}

/// A page's parts, in the same place on every page: its name over the side list, its views over the content, its
/// actions at the far end, and its answers along the foot. Each takes the layout's one side width and margins.
struct WorkspacePage<Views: View, Actions: View, Side: View, Content: View, Foot: View>: View {
    let title: String
    let icon: WorkspaceIcon
    /// A page with nothing to answer leaves its foot out.
    var footed = true
    /// A page whose list is still empty gives its content the whole width. Its name and views stay where they were.
    var listed = true
    @ViewBuilder let views: Views
    @ViewBuilder let actions: Actions
    @ViewBuilder let side: Side
    @ViewBuilder let content: Content
    @ViewBuilder let foot: Foot
    @Environment(\.workspaceStyle) private var style

    private var sided: Bool { Side.self != EmptyView.self }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                PageTitle(title, icon: icon)
                    .padding(.leading, style.gaps.group)
                    .padding(.trailing, Gap.close)
                    .frame(width: sided ? style.grid.sideList + LineWeight.rule : nil, alignment: .leading)
                views.padding(.leading, sided ? style.gaps.group - Gap.close : 0)
                Spacer(minLength: Gap.close)
                HStack(spacing: Gap.close) { actions }.padding(.trailing, style.gaps.group)
            }
            .frame(height: Height.header)
            .gridBand()
            .background { RailSurface(style: style) }
            PageRule(.top)
            HStack(spacing: 0) {
                if sided, listed {
                    side.frame(width: style.grid.sideList).frame(maxHeight: .infinity, alignment: .top).gridBand()
                        .background { RailSurface(style: style, side: true) }
                    WorkspaceRule(.frame, vertical: true)
                }
                content.frame(maxWidth: .infinity, maxHeight: .infinity).background(style.pageGround)
            }
            .frame(maxHeight: .infinity)
            if footed, Foot.self != EmptyView.self {
                PageRule(.bottom)
                HStack(spacing: Gap.close) { foot }
                    .padding(.horizontal, style.gaps.group)
                    .frame(height: Height.header)
                    .gridBand()
                    .background { RailSurface(style: style) }
            }
        }
        .foregroundStyle(style.ink).background(style.pageRail)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A list or a form in a page: one reading width, centred once the window is wider, with the page's own margins.
struct PageColumn: ViewModifier {
    @Environment(\.workspaceStyle) private var style

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: style.grid.content, alignment: .leading)
            .gridBand()
            .padding(style.compact ? style.gaps.group : style.gaps.page)
            .frame(maxWidth: .infinity)
    }
}
