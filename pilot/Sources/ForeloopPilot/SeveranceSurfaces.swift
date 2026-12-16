import ForeloopCore
import SwiftUI

/// Metadata describing a Severance modal's Retro-OS Dossier title bar (`sev-panels-retro-os-dossier`).
struct SeveranceModalChrome {
    var title: String = "Terminal"
    var icon: WorkspaceIcon = .terminal
    var closeLabel: String = "Close"
    var onClose: (() -> Void)? = nil
}

private struct SeveranceModalExpandedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var severanceModalExpanded: Bool {
        get { self[SeveranceModalExpandedKey.self] }
        set { self[SeveranceModalExpandedKey.self] = newValue }
    }
}

/// Severance's modals and confirmations dressed in the same Retro-OS Dossier chrome as floating windows
/// (`FORELOOP // APPROVALS`, `Settings`, `Looks`), with a brushed steel-teal title bar, miniature square emblem,
/// dossier path, telemetry code and larger interactive square controls (`[]` expand and `x` close/cancel).
struct SeveranceModalFrame: ViewModifier {
    static let titleBarHeight = Height.bar

    var chrome = SeveranceModalChrome()
    @State private var isExpanded = false
    @Environment(\.workspaceStyle) private var style
    @Environment(\.severanceProgramSize) private var programSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let clipShape = CRTCurvedBox(bow: -1.1, cornerRadius: 2)
        let innerProgramSize = programSize.map {
            CGSize(
                width: max(260, $0.width - 4),
                height: max(180, $0.height - Self.titleBarHeight - 4)
            )
        }

        content
            .environment(\.severanceModalExpanded, isExpanded)
            .environment(\.severanceProgramSize, innerProgramSize)
            .environment(\.windowIsNamed, true)
            .padding(.top, Self.titleBarHeight)
            .overlay(alignment: .top) {
                titleBar
            }
            .background(SeveranceDossierPalette.body)
            .clipShape(clipShape)
            .overlay {
                ZStack {
                    clipShape
                        .stroke(Color(hex: "#010810").opacity(Light.full), lineWidth: LineWeight.heavy)
                    clipShape
                        .stroke(SeveranceDossierPalette.frameActive, lineWidth: LineWeight.rule)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .background { clipShape.fill(SeveranceDossierPalette.body).castShadow(.window, style).accessibilityHidden(true) }
    }

    private var titleBar: some View {
        WindowBar(title: InterfaceLanguage.text(chrome.title), icon: chrome.icon, closeLabel: InterfaceLanguage.text(chrome.closeLabel),
                  onClose: chrome.onClose) {
            RetroOSWindowButton(symbol: .expand(isExpanded), isFront: true,
                                label: isExpanded ? "Restore dialog size" : "Expand dialog",
                                help: isExpanded ? "Restore default size" : "Expand dialog") {
                withAnimation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.state)) { isExpanded.toggle() }
            }
        }
    }
}

/// The show's open bin lid (#94, #96, Love `sev-meters-show-bins`): two angled hollow double-line blades
/// rising outward from a box's top corners, capped cleanly at their outer tips. Drawn in a band of its
/// own height above the box, since a view of no height is never drawn.
struct SeveranceLid: View {
    let ink: Color
    let open: Double
    let riser: Double
    let glow: Double

    var body: some View {
        let blades = SeveranceLidFlaps(open: open, riser: riser)
        ZStack {
            if glow > 0 {
                blades.stroke(Color(hex: SeverancePalette.halo).opacity(0.65 * glow), lineWidth: LineWeight.heavy)
                    .blur(radius: 2.2)
            }
            blades.stroke(ink, style: StrokeStyle(lineWidth: SeveranceLidBlade.stroke, lineCap: .butt,
                                                 lineJoin: .miter, miterLimit: 2))
        }
        .frame(height: SeveranceLidBlade.height)
        .offset(y: -SeveranceLidBlade.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The riser changes the length and reach of both doors. Animate it with the
/// opening angle so the tips and their glow stay together through intake.
private struct SeveranceLidFlaps: Shape {
    var open: Double
    var riser: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(open, riser) }
        set { (open, riser) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard open > 0.02 else { return path }
        let blade = SeveranceLidBlade(open: open, riser: riser)
        for side: CGFloat in [1, -1] {
            let edge = side == 1 ? rect.minX : rect.maxX
            let x = edge + side * SeveranceLidBlade.hingeInset
            let inner = x + side * SeveranceLidBlade.thickness
            // Seat both legs into the bowed top stroke by half a point.
            let y = rect.maxY + 0.5
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + side * blade.dx, y: y - blade.dy))
            path.addLine(to: CGPoint(x: inner + side * blade.dx, y: y - blade.dy))
            path.addLine(to: CGPoint(x: inner, y: y))
        }
        return path
    }
}
