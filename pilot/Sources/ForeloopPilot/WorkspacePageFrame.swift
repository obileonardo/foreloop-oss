import ForeloopCore
import SwiftUI

extension WorkspaceStyle {
    /// The monitor supplies its own background and the page lets it show through.
    var pageGround: Color { palette == nil ? terminal : .clear }
    var pageRail: Color { palette == nil ? sidebar : sidebar.opacity(onCRT ? 0.36 : 0.52) }
    var pageHeaderHeight: CGFloat { onCRT ? 44 : 50 }
}

/// Share the terminal's exact display contours and controls. Changes in layout or size
/// change only the margins and optics, keeping the same fields alive inside the frame.
struct WorkspacePageFrame: ViewModifier {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    private var glow: CGFloat {
        SeverancePalette.glowStrength(percent: model.severanceGlowPercent, increasedContrast: contrast == .increased,
                                       reduceTransparency: opaque)
    }

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            let roomy = WindowChrome.severanceRoomy(height: geometry.size.height)
            let bezel = WindowChrome.severanceBezel(roomy: roomy)
            let radius = CGFloat(SiloGrid.glassCornerRadius(compact: SiloGrid.isCompact(width: geometry.size.width)))
            let bow = min(50, max(22, geometry.size.width * 0.033))
            let inner: EdgeInsets = switch style.layout {
            case .workstation: EdgeInsets()
            case .severance: .init(top: 23 + 7 * roomy, leading: 38 + 8 * roomy, bottom: 23 + 7 * roomy, trailing: 38 + 8 * roomy)
            case .silo: .init(top: SiloGrid.glassPadding, leading: SiloGrid.glassPadding, bottom: SiloGrid.glassPadding, trailing: SiloGrid.glassPadding)
            case .roadster: .init(top: bow + 5, leading: 16, bottom: bow * 0.5 + 9, trailing: 16)
            }
            let outer: EdgeInsets = switch style.layout {
            case .workstation: .init(top: 14, leading: 18, bottom: 18, trailing: 18)
            case .severance: .init(top: bezel.top, leading: bezel.sides, bottom: bezel.bottom, trailing: bezel.sides)
            case .silo: .init(top: 4, leading: SiloGrid.margin, bottom: SiloGrid.margin, trailing: SiloGrid.margin)
            case .roadster: .init(top: 3, leading: 8, bottom: 8, trailing: 8)
            }
            VStack(spacing: 4) {
                if style.onCRT { rule(6) }
                content
                    .background(style.pageGround)
                    .overlay {
                        if style.layout == .workstation { DrawingFrame(style: style) }
                        if style.layout == .silo {
                            Rectangle().strokeBorder(style.rim)
                            SiloCornerTicks(color: style.ink, length: 12).padding(1)
                        }
                    }
                if style.onCRT { rule(-6) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(inner)
            .background {
                switch style.layout {
                case .workstation: style.drawingSurface
                case .severance:
                    CRTGlass(strength: glow).clipShape(CRTTube()).background { CRTRecess() }
                case .silo: SiloCRTGlass(theme: style.siloTheme, cornerRadius: radius)
                case .roadster: PilotGlass(style: style, showsInstruments: false, bow: bow, showsSessionRule: false)
                }
            }
            .overlay {
                if style.layout == .silo {
                    SiloGlassOverlay(theme: style.siloTheme, cornerRadius: radius)
                } else if style.onCRT && glow > 0 {
                    SeveranceProgramRaster(strength: glow).clipShape(CRTTube())
                }
            }
            .padding(outer)
            .background {
                if style.layout == .workstation { DrawingPaper(style: style) }
                if style.layout == .roadster { Color.black }
            }
            .environment(\.severanceProgramStrength, style.onCRT ? glow : 0)
        }
    }

    private func rule(_ bow: CGFloat) -> some View {
        CRTDoubleRule(bow: bow, color: style.ink, strength: glow, reduceMotion: reduceMotion)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
