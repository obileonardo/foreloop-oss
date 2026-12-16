import ForeloopCore
import SwiftUI

/// One sweep per real reporting window. Keep the value readable independently of the ticks.
struct WorkstationGauge: View {
    let value: Double
    let style: WorkspaceStyle
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            Circle().fill(style.mist.opacity(0.055))
            Circle().strokeBorder(LinearGradient(colors: [style.bracket.opacity(0.8), style.border],
                                                startPoint: .top, endPoint: .bottom), lineWidth: 1)
            Circle().fill(LinearGradient(colors: [style.mist.opacity(0.09), style.drawingSurface],
                                         startPoint: .top, endPoint: .bottom))
                .overlay { Circle().strokeBorder(style.bracket.opacity(0.22), lineWidth: 1) }
                .padding(15)
            Sweep(fraction: min(1, max(0, value / 100)), ink: style.mist,
                  quiet: style.bracket.opacity(contrast == .increased ? 0.55 : 0.28))
                .animation(reduceMotion ? nil : WorkspaceMotion.enter(MotionStep.panel), value: value)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value.formatted(.number.precision(.fractionLength(0...1))))
                    .font(style.monoFont(size: compact ? 21 : 27, weight: .semibold))
                    .tracking(-1)
                Text("%").font(style.monoFont(size: compact ? 10 : 12)).foregroundStyle(style.mist)
            }
            .foregroundStyle(style.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.62)
            .padding(.horizontal, compact ? 14 : 18)
        }
        .frame(width: compact ? 80 : 104, height: compact ? 80 : 104)
        .accessibilityHidden(true)
    }

    private struct Sweep: View, Animatable {
        nonisolated var fraction: Double
        let ink: Color
        let quiet: Color
        nonisolated var animatableData: Double {
            get { fraction }
            set { fraction = newValue }
        }

        var body: some View {
            Canvas { context, size in
                let r = size.width / 2
                let center = CGPoint(x: r, y: r)
                func point(_ ratio: Double, _ radius: CGFloat) -> CGPoint {
                    let angle = (135 + 270 * ratio) * .pi / 180
                    return CGPoint(x: r + radius * cos(angle), y: r + radius * sin(angle))
                }
                for i in 0..<50 {
                    let ratio = (Double(i) + 0.5) / 50
                    var tick = Path()
                    tick.move(to: point(ratio, r - 5))
                    tick.addLine(to: point(ratio, r - (i.isMultiple(of: 5) ? 14 : 11)))
                    context.stroke(tick, with: .color(ratio <= fraction ? ink : quiet), lineWidth: r * 0.047)
                }
                guard fraction > 0 else { return }
                var arc = Path()
                arc.addArc(center: center, radius: r - 2, startAngle: .degrees(135),
                           endAngle: .degrees(135 + 270 * fraction), clockwise: false)
                context.stroke(arc, with: .color(ink), lineWidth: 1.5)
                let end = point(fraction, r - 4)
                context.fill(Path(ellipseIn: .init(x: end.x - 3, y: end.y - 3, width: 6, height: 6)), with: .color(ink))
            }
        }
    }
}
