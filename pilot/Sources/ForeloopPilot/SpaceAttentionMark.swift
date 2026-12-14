import ForeloopCore
import SwiftUI

/// The colours of the three waits in the layout on screen (Elvis, 6 Dec 2026): an approval in the layout's alert red,
/// a question in the Look's accent, a finished turn in the layout's green. Roadster takes the car's own red and green,
/// and white for a question, since its car palette makes every accent red and the Looks' blues read 2.7:1 on its
/// black (Elvis, 6 Dec 2026). Silo's palettes are one phosphor hue, so a question takes the theme's own wait ink and a
/// finished turn the sage Elvis picked for Silo.
struct AttentionPalette: Equatable {
    let approval: Color
    let question: Color
    let finished: Color
    /// Where the glyph sits: in the corner the tab leaves empty, or in place of a one-line tab's key hint.
    private(set) var glyphAlignment: Alignment = .topTrailing
    private(set) var glyphInset: CGFloat = 3
    private(set) var onCRT = false

    init(style: WorkspaceStyle) {
        switch style.layout {
        case .roadster:
            approval = Color(hex: "#FF0000")
            question = Color(hex: "#F5F7FA")
            finished = Color(hex: "#33A042")
            glyphAlignment = .trailing
            glyphInset = 13
        case .silo:
            let colors = SiloColors(.relicRegister)
            approval = colors.alert
            question = colors.wait
            finished = colors.dim
            glyphAlignment = .topTrailing
            glyphInset = 4
        case .workstation, .severance:
            onCRT = style.onCRT
            approval = style.alert
            question = style.accent
            finished = style.ok
        }
    }

    func color(for state: SpaceAttention) -> Color {
        switch state {
        case .approval: approval
        case .question: question
        case .finished: finished
        }
    }
}

/// Each wait's rhythm, repeating every five seconds: an approval two quick pulses, a question one, a finished turn one
/// slow, dimmer pulse. Opacity only, nothing moves. Rising on the strong ease-out, falling on the strong ease-in-out.
enum AttentionPulse {
    struct Beat {
        let rise: Double
        let hold: Double
        let fall: Double
        let gap: Double
        let peak: Double
    }

    static let period: Double = 5

    static func beats(for state: SpaceAttention) -> [Beat] {
        switch state {
        case .approval:
            [Beat(rise: 0.12, hold: 0.08, fall: 0.25, gap: 0.1, peak: 1),
             Beat(rise: 0.12, hold: 0.08, fall: 0.3, gap: 0, peak: 1)]
        case .question:
            [Beat(rise: 0.2, hold: 0.2, fall: 0.55, gap: 0, peak: 1)]
        case .finished:
            [Beat(rise: 0.6, hold: 0.3, fall: 1.3, gap: 0, peak: 0.55)]
        }
    }

    static func rise(_ duration: Double) -> Animation { .timingCurve(0.23, 1, 0.32, 1, duration: duration) }
    static func fall(_ duration: Double) -> Animation { .timingCurve(0.77, 0, 0.175, 1, duration: duration) }

    static func glyph(for state: SpaceAttention) -> WorkspaceIcon {
        switch state {
        case .approval: .approval
        case .question: .question
        case .finished: .done
        }
    }
}

/// Drawn over a Space tab while its agent waits on the person: a tint and an outline in the wait's colour that pulse in
/// its rhythm, with its glyph in the corner. The outline and glyph stay between pulses, so a glance at any moment finds
/// it. Reduce Motion holds a steady highlight; Increase Contrast draws the outline solid and thicker.
struct SpaceAttentionMark: View {
    @ObservedObject var space: SpaceRuntime
    let palette: AttentionPalette
    let radius: CGFloat
    let icons: WorkspaceLook.IconStyle
    /// Probes hold a pulse at its peak or at rest, and stand in for Reduce Motion.
    static var probeLevel: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var glow: Double = 0

    var body: some View {
        if let state = space.attention {
            let color = palette.color(for: state)
            let level = Self.probeLevel ?? (reduceMotion ? 0.6 : glow)
            let increased = contrast == .increased
            ZStack(alignment: palette.glyphAlignment) {
                let highlight = color.opacity(0.2 * level)
                let edge = color.opacity(increased ? 1 : 0.5 + 0.5 * level)
                let weight: CGFloat = increased ? 2 : 1.5
                if palette.onCRT {
                    let bin = CRTCurvedBox(bow: -1.3, cornerRadius: radius)
                    bin.fill(highlight)
                    bin.stroke(edge, lineWidth: weight)
                } else {
                    let plate = RoundedRectangle(cornerRadius: radius, style: .continuous)
                    plate.fill(highlight)
                    plate.strokeBorder(edge, lineWidth: weight)
                }
                CapsaGlyph(icon: AttentionPulse.glyph(for: state), style: icons, size: 11)
                    .foregroundStyle(color)
                    .padding(.horizontal, palette.glyphInset)
                    .padding(.vertical, 3)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: state) { await pulse(state) }
        }
    }

    private func pulse(_ state: SpaceAttention) async {
        let beats = AttentionPulse.beats(for: state)
        let busy = beats.reduce(0) { $0 + $1.rise + $1.hold + $1.fall + $1.gap }
        do {
            while true {
                if reduceMotion || Self.probeLevel != nil {
                    try await Task.sleep(for: .seconds(AttentionPulse.period))
                    continue
                }
                for beat in beats {
                    withAnimation(AttentionPulse.rise(beat.rise)) { glow = beat.peak }
                    try await Task.sleep(for: .seconds(beat.rise + beat.hold))
                    withAnimation(AttentionPulse.fall(beat.fall)) { glow = 0 }
                    try await Task.sleep(for: .seconds(beat.fall + beat.gap))
                }
                try await Task.sleep(for: .seconds(AttentionPulse.period - busy))
            }
        } catch {
            glow = 0
        }
    }
}
