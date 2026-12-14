import ForeloopCore
import SwiftUI

/// Animated Severance Rolodex / file-cabinet flip-folder loader (`sev-panels-show-rollerdeck`, Elvis's Love pick):
/// glowing cyan line-art folder deck where the top tabbed folder subtly flips around the central twin binder clips
/// and drops cleanly into the bottom folder card, accompanied by gently stepping wheel depth ticks.
struct SeveranceRolodexLoader: View {
    /// Allows visual probes to pin an exact mid-flip animation frame (`0...1`).
    static var probePhase: Double?
    /// Allows visual probes to showcase the CRT loading overlay cleanly inside the active viewport.
    static var probeLoadingOverlay = false

    let label: String
    var subtitle: String? = "INITIALIZING SESSION"
    var tabCode: String = "01"
    var scale: CGFloat = 1.0
    var cycleDuration: Double = 2.1
    var animated: Bool = true
    var ink: Color = Color(hex: SeverancePalette.ink)
    var glow: Color = Color(hex: SeverancePalette.halo)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 14 * scale) {
            SeveranceRolodexDeck(
                tabCode: tabCode,
                cardLabel: label.uppercased(),
                scale: scale,
                cycleDuration: cycleDuration,
                animated: animated && !reduceMotion,
                ink: ink,
                glow: contrast == .increased ? .clear : glow
            )
            if let subtitle, !subtitle.isEmpty {
                VStack(spacing: 4) {
                    Text(label.uppercased())
                        .font(SeveranceFace.font(13 * max(0.85, scale)))
                        .tracking(1.3)
                        .foregroundStyle(ink)
                    Text(subtitle.uppercased())
                        .font(SeveranceFace.font(10.5 * max(0.85, scale)))
                        .tracking(1.1)
                        .foregroundStyle(Color(hex: SeverancePalette.secondary))
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(subtitle.map { "\(label), \($0)" } ?? label)
    }
}

/// Core perspective-projected flip-folder Rolodex deck (`sev-panels-show-rollerdeck`).
/// Draws exact perspective-projected 3D folder geometry around the central twin binder hinge so every frame
/// stays razor-sharp and mathematically centered both live at 60 fps and in native AppKit captures.
struct SeveranceRolodexDeck: View {
    let tabCode: String
    let cardLabel: String
    var scale: CGFloat = 1.0
    var cycleDuration: Double = 2.2
    var animated: Bool = true
    var ink: Color = Color(hex: SeverancePalette.ink)
    var glow: Color = Color(hex: SeverancePalette.halo)

    var body: some View {
        if let fixed = SeveranceRolodexLoader.probePhase {
            deckFrame(phase: fixed)
        } else if animated {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let seconds = timeline.date.timeIntervalSinceReferenceDate
                let phase = (seconds.truncatingRemainder(dividingBy: cycleDuration)) / cycleDuration
                let positive = phase < 0 ? phase + 1 : phase
                deckFrame(phase: positive)
            }
        } else {
            deckFrame(phase: 0)
        }
    }

    private func deckFrame(phase: Double) -> some View {
        // Calm pause (0...0.26), weighted folder drop (0.26...0.86), brief settle pulse (0.86...1.0).
        let flipRaw: Double = if phase < 0.26 {
            0
        } else if phase < 0.86 {
            (phase - 0.26) / 0.60
        } else {
            1
        }
        let eased = flipRaw < 0.5
            ? 2 * flipRaw * flipRaw
            : 1 - pow(-2 * flipRaw + 2, 2) / 2
        let settlePulse: Double = phase >= 0.84 && phase <= 0.98
            ? sin((phase - 0.84) / 0.14 * .pi)
            : 0

        let cardW: CGFloat = 78 * scale
        let cardH: CGFloat = 44 * scale
        let totalW: CGFloat = 118 * scale
        let totalH: CGFloat = 108 * scale
        let lineW = max(1.0, 1.5 * scale)
        let fill = Color(hex: "#021829")
        let flipFill = Color(hex: "#04253B")
        let bright = Color(hex: SeverancePalette.focus)

        return Canvas { context, size in
            let cx = size.width / 2
            let midY = size.height / 2
            let gap = 1.5 * scale
            let halfW = cardW / 2
            let tabW = 20 * scale
            let tabH = 10 * scale
            let lowerTabW = 22 * scale
            let lowerTabH = 7.5 * scale
            let bevel = 2.2 * scale

            // 1. Flanking horizontal index-wheel depth ticks stepping gently downward during each turn.
            let tickCount = 7
            let step = 6.0 * scale
            let shift = CGFloat(eased) * step
            let railTop = midY - CGFloat(tickCount - 1) * step / 2
            let tickInner = 5.5 * scale
            let tickOuter = 14.5 * scale
            var ticks = Path()
            for i in -1..<(tickCount + 1) {
                let y = railTop + CGFloat(i) * step + shift - step
                guard y >= railTop - step * 0.4, y <= railTop + CGFloat(tickCount - 1) * step + step * 0.4 else { continue }
                let distFromCenter = abs(y - midY) / (CGFloat(tickCount) * step * 0.6)
                let lengthScale = max(0.55, 1.0 - distFromCenter * 0.35)
                let len = (tickOuter - tickInner) * lengthScale
                ticks.move(to: CGPoint(x: cx - halfW - tickInner - len, y: y))
                ticks.addLine(to: CGPoint(x: cx - halfW - tickInner, y: y))
                ticks.move(to: CGPoint(x: cx + halfW + tickInner, y: y))
                ticks.addLine(to: CGPoint(x: cx + halfW + tickInner + len, y: y))
            }
            context.stroke(ticks, with: .color(ink.opacity(0.84)), lineWidth: max(1.0, 1.25 * scale))

            // Helper: project a point `(lx, ly)` relative to the central hinge (`ly = 0` at hinge, `ly = +cardH` at outer top)
            // rotated forward toward the viewer by `theta` radians (`0` = upright top card, `pi` = flat bottom card).
            func project(lx: CGFloat, ly: CGFloat, theta: Double) -> CGPoint {
                let focal: CGFloat = 175 * scale
                let yWorld = ly * CGFloat(cos(theta))
                let zWorld = ly * CGFloat(sin(theta)) // positive z comes toward viewer
                let persp = focal / max(focal * 0.45, focal - zWorld)
                return CGPoint(
                    x: cx + lx * persp,
                    y: midY - gap - yWorld * persp
                )
            }

            func upperCardPath(theta: Double) -> Path {
                let pts: [(CGFloat, CGFloat)] = [
                    (-halfW, 0),
                    (-halfW, cardH - tabH),
                    (-halfW + bevel, cardH),
                    (-halfW + tabW, cardH),
                    (-halfW + tabW + bevel, cardH - tabH),
                    (halfW, cardH - tabH),
                    (halfW, 0)
                ]
                var p = Path()
                for (idx, pt) in pts.enumerated() {
                    let mapped = project(lx: pt.0, ly: pt.1, theta: theta)
                    if idx == 0 { p.move(to: mapped) } else { p.addLine(to: mapped) }
                }
                p.closeSubpath()
                return p
            }

            func lowerCardPath(yOffset: CGFloat = 0) -> Path {
                let top = midY + gap + yOffset
                let bot = top + cardH
                var p = Path()
                p.move(to: CGPoint(x: cx - halfW, y: top))
                p.addLine(to: CGPoint(x: cx + halfW, y: top))
                p.addLine(to: CGPoint(x: cx + halfW, y: bot - lowerTabH))
                p.addLine(to: CGPoint(x: cx + halfW - bevel, y: bot))
                p.addLine(to: CGPoint(x: cx + halfW - lowerTabW, y: bot))
                p.addLine(to: CGPoint(x: cx + halfW - lowerTabW - bevel, y: bot - lowerTabH))
                p.addLine(to: CGPoint(x: cx - halfW, y: bot - lowerTabH))
                p.closeSubpath()
                return p
            }

            // 2. Static underlying next upper folder waiting behind the flipping top card.
            let backUpper = upperCardPath(theta: 0)
            let backInk = ink.opacity(flipRaw > 0.01 ? (0.62 + 0.38 * eased) : 1.0)
            context.fill(backUpper, with: .color(fill))
            context.stroke(backUpper, with: .color(backInk), style: StrokeStyle(lineWidth: lineW, lineJoin: .miter))
            var backRule = Path()
            let ruleY = midY - gap - (cardH - tabH - 3.5 * scale)
            backRule.move(to: CGPoint(x: cx - halfW + 4.5 * scale, y: ruleY))
            backRule.addLine(to: CGPoint(x: cx + halfW - 4.5 * scale, y: ruleY))
            context.stroke(backRule, with: .color(backInk.opacity(0.42)), lineWidth: max(0.75, 1.0 * scale))

            // Draw tab code & folder label onto the upright upper card.
            let tabText = Text(verbatim: tabCode).font(SeveranceFace.font(8.5 * scale)).foregroundStyle(backInk)
            context.draw(tabText, at: CGPoint(x: cx - halfW + tabW * 0.54, y: midY - gap - cardH + tabH * 0.54), anchor: .center)
            let labelText = Text(verbatim: cardLabel)
                .font(SeveranceFace.font(10 * scale))
                .tracking(0.6 * scale)
                .foregroundStyle(backInk)
            context.draw(labelText, at: CGPoint(x: cx, y: midY - gap - (cardH - tabH) * 0.45), anchor: .center)

            // 3. Static lower folder stack waiting to receive the dropping card.
            let stackEdge = lowerCardPath(yOffset: 3.5 * scale)
            context.fill(stackEdge, with: .color(fill))
            context.stroke(stackEdge, with: .color(ink.opacity(0.42)), style: StrokeStyle(lineWidth: lineW * 0.9, lineJoin: .miter))

            let lowerPath = lowerCardPath(yOffset: 0)
            let lowerInk = settlePulse > 0 ? bright : ink.opacity(0.92)
            context.fill(lowerPath, with: .color(fill))
            context.stroke(lowerPath, with: .color(lowerInk), style: StrokeStyle(lineWidth: lineW, lineJoin: .miter))

            // Subtle ledger lines inside the lower flipped folder card.
            var ledger = Path()
            let l1Y = midY + gap + 12 * scale
            let l2Y = midY + gap + 18 * scale
            ledger.move(to: CGPoint(x: cx - halfW + 8 * scale, y: l1Y))
            ledger.addLine(to: CGPoint(x: cx + halfW - 8 * scale, y: l1Y))
            ledger.move(to: CGPoint(x: cx - halfW + 8 * scale, y: l2Y))
            ledger.addLine(to: CGPoint(x: cx + halfW * 0.15, y: l2Y))
            context.stroke(ledger, with: .color(lowerInk.opacity(0.26)), lineWidth: max(0.75, 0.95 * scale))

            // 4. Live 3D perspective-projected flipping folder card pivoting from 0 to pi around the hinge!
            if flipRaw > 0.005 && flipRaw < 0.995 {
                let theta = eased * Double.pi
                let flipping = upperCardPath(theta: theta)
                let facing = abs(cos(theta))
                let activeInk = bright.opacity(0.72 + 0.28 * facing)

                // Soft shadow cast onto the lower card as the folder sweeps downward.
                if theta > 0.2 {
                    let shadowHeight = min(cardH * 0.55, CGFloat(sin(theta)) * 18 * scale)
                    let shadowRect = CGRect(x: cx - halfW + 2, y: midY + gap, width: cardW - 4, height: shadowHeight)
                    context.fill(Path(shadowRect), with: .color(Color.black.opacity(0.45 * sin(theta))))
                }

                context.fill(flipping, with: .color(flipFill))
                context.stroke(flipping, with: .color(activeInk), style: StrokeStyle(lineWidth: lineW * 1.05, lineJoin: .miter))

                // Foreshortened inner rule & label on the turning card face.
                let ruleStart = project(lx: -halfW + 4.5 * scale, ly: cardH - tabH - 3.5 * scale, theta: theta)
                let ruleEnd = project(lx: halfW - 4.5 * scale, ly: cardH - tabH - 3.5 * scale, theta: theta)
                var fRule = Path()
                fRule.move(to: ruleStart)
                fRule.addLine(to: ruleEnd)
                context.stroke(fRule, with: .color(activeInk.opacity(0.55)), lineWidth: max(0.75, 0.95 * scale))

                if theta < Double.pi * 0.44 {
                    // Front face foreshortened label while flipping past horizontal toward viewer.
                    let centerPt = project(lx: 0, ly: (cardH - tabH) * 0.45, theta: theta)
                    let tabPt = project(lx: -halfW + tabW * 0.54, ly: cardH - tabH * 0.48, theta: theta)
                    let scaleY = max(0.18, CGFloat(cos(theta)))
                    context.drawLayer { layer in
                        layer.translateBy(x: centerPt.x, y: centerPt.y)
                        layer.scaleBy(x: 1.0 + 0.08 * CGFloat(sin(theta)), y: scaleY)
                        let txt = Text(verbatim: cardLabel)
                            .font(SeveranceFace.font(10 * scale))
                            .tracking(0.6 * scale)
                            .foregroundStyle(activeInk)
                        layer.draw(txt, at: .zero, anchor: .center)
                    }
                    context.drawLayer { layer in
                        layer.translateBy(x: tabPt.x, y: tabPt.y)
                        layer.scaleBy(x: 1.0, y: scaleY)
                        let txt = Text(verbatim: tabCode)
                            .font(SeveranceFace.font(8.5 * scale))
                            .foregroundStyle(activeInk)
                        layer.draw(txt, at: .zero, anchor: .center)
                    }
                } else if theta > Double.pi * 0.56 {
                    // Underside subtle ledger rule as the card lands into the lower folder deck.
                    let u1L = project(lx: -halfW + 8 * scale, ly: 14 * scale, theta: theta)
                    let u1R = project(lx: halfW - 8 * scale, ly: 14 * scale, theta: theta)
                    let u2L = project(lx: -halfW + 8 * scale, ly: 22 * scale, theta: theta)
                    let u2R = project(lx: halfW * 0.15, ly: 22 * scale, theta: theta)
                    var under = Path()
                    under.move(to: u1L); under.addLine(to: u1R)
                    under.move(to: u2L); under.addLine(to: u2R)
                    context.stroke(under, with: .color(activeInk.opacity(0.32)), lineWidth: max(0.75, 0.9 * scale))
                }
            }

            // 5. Twin central binder hinge clips clamping the spine cleanly over both cards.
            for sign in [-1.0, 1.0] as [CGFloat] {
                let clipX = cx + sign * (cardW * 0.21)
                let outer = CGRect(x: clipX - 3.25 * scale, y: midY - 6.5 * scale, width: 6.5 * scale, height: 13 * scale)
                let core = CGRect(x: clipX - 1.25 * scale, y: midY - 4.0 * scale, width: 2.5 * scale, height: 8 * scale)
                context.fill(Path(roundedRect: outer, cornerRadius: 1 * scale), with: .color(fill))
                context.stroke(Path(roundedRect: outer, cornerRadius: 1 * scale), with: .color(ink), lineWidth: max(1.1, 1.45 * scale))
                context.fill(Path(core), with: .color(ink))
            }
        }
        .frame(width: totalW, height: totalH)
        .shadow(color: glow.opacity(0.65), radius: 5 * scale)
        .shadow(color: glow.opacity(0.28), radius: 12 * scale)
        .accessibilityHidden(true)
    }
}
