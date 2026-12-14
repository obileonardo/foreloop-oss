import ForeloopCore
import SwiftUI

/// Per-layout Foreloop theme marks derived from Elvis's taste-board App Icon Loves (D-054, D-059):
/// - Severance: engraved meridian globe crest framing Foreloop's o_o mark (`ic-sev-crest-emblem`)
/// - One Silo: split console housing with upper keyway plate and lower phosphor waveform (`ic-silo-logicsplitter-icon`)
/// - Roadster: twin signal arcs over a circular HUD ring with a forward core (`ic-road-car-ring-beam-appicon`)
/// - Workstation: rugged handheld field terminal with top bail, viewport and three rocker keys (`ic-ws-rugged-terminal-render`)
struct ThemeLogoMark: View {
    let layout: WorkspaceLayout
    let color: Color
    var secondary: Color? = nil
    var size: CGFloat = 18

    var body: some View {
        let dim = secondary ?? color.opacity(0.48)
        Canvas { context, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let rect = CGRect(
                x: (canvasSize.width - side) / 2,
                y: (canvasSize.height - side) / 2,
                width: side,
                height: side
            )
            switch layout {
            case .severance:
                drawSeveranceCrest(in: rect, context: &context, ink: color, dim: dim)
            case .silo:
                drawSiloConsole(in: rect, context: &context, ink: color, dim: dim)
            case .roadster:
                drawRoadsterBeam(in: rect, context: &context, ink: color, dim: dim)
            case .workstation:
                drawWorkstationUnit(in: rect, context: &context, ink: color, dim: dim)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Severance engraved meridian crest: outer oval globe, latitude/longitude engraving and Foreloop's o_o center.
    private func drawSeveranceCrest(in rect: CGRect, context: inout GraphicsContext, ink: Color, dim: Color) {
        let stroke = max(1.0, rect.width * 0.068)
        let fine = max(0.75, rect.width * 0.044)
        let globe = CGRect(
            x: rect.minX + rect.width * 0.06,
            y: rect.minY + rect.height * 0.16,
            width: rect.width * 0.88,
            height: rect.height * 0.68
        )
        // Outer and inner meridian ovals
        context.stroke(Path(ellipseIn: globe), with: .color(ink), lineWidth: stroke)
        let innerMeridian = globe.insetBy(dx: globe.width * 0.24, dy: 0)
        context.stroke(Path(ellipseIn: innerMeridian), with: .color(dim), lineWidth: fine)

        // Subtle curved latitude lines clipped inside the globe
        var latitudes = Path()
        for factor in [-0.24, 0.24] as [CGFloat] {
            let y = globe.midY + globe.height * factor
            let inset = globe.width * 0.10
            latitudes.move(to: CGPoint(x: globe.minX + inset, y: y))
            latitudes.addQuadCurve(
                to: CGPoint(x: globe.maxX - inset, y: y),
                control: CGPoint(x: globe.midX, y: y + (factor < 0 ? -globe.height * 0.08 : globe.height * 0.08))
            )
        }
        context.stroke(latitudes, with: .color(dim), lineWidth: fine)

        // Polar engraved ticks at top and bottom of the crest
        var ticks = Path()
        ticks.move(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.04))
        ticks.addLine(to: CGPoint(x: rect.midX, y: globe.minY))
        ticks.move(to: CGPoint(x: rect.midX, y: globe.maxY))
        ticks.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.04))
        context.stroke(ticks, with: .color(ink.opacity(0.8)), lineWidth: fine)

        // Foreloop o_o face inside the crest center
        let eyeD = globe.height * 0.24
        let eyeY = globe.midY - eyeD * 0.56
        let eyeOffset = globe.width * 0.16
        let leftEye = CGRect(x: globe.midX - eyeOffset - eyeD / 2, y: eyeY, width: eyeD, height: eyeD)
        let rightEye = CGRect(x: globe.midX + eyeOffset - eyeD / 2, y: eyeY, width: eyeD, height: eyeD)
        context.stroke(Path(ellipseIn: leftEye), with: .color(ink), lineWidth: stroke)
        context.stroke(Path(ellipseIn: rightEye), with: .color(ink), lineWidth: stroke)
        let cursor = CGRect(
            x: globe.midX - globe.width * 0.08,
            y: globe.midY + globe.height * 0.10,
            width: globe.width * 0.16,
            height: max(1.2, globe.height * 0.10)
        )
        context.fill(Path(cursor), with: .color(ink))
    }

    /// One Silo split metal housing over a glowing phosphor waveform screen.
    private func drawSiloConsole(in rect: CGRect, context: inout GraphicsContext, ink: Color, dim: Color) {
        let s = rect.width
        let stroke = max(1.0, s * 0.068)
        let cut = s * 0.16
        let outer = rect.insetBy(dx: s * 0.06, dy: s * 0.06)
        let frame = chamferedRect(outer, cut: cut)
        context.stroke(frame, with: .color(ink), lineWidth: stroke)

        // Upper housing plate with vertical keyway slot and side notches
        let splitY = outer.minY + outer.height * 0.48
        var divider = Path()
        divider.move(to: CGPoint(x: outer.minX, y: splitY))
        divider.addLine(to: CGPoint(x: outer.maxX, y: splitY))
        context.stroke(divider, with: .color(ink), lineWidth: stroke)

        let upperPlate = CGRect(x: outer.minX + stroke, y: outer.minY + stroke,
                                width: outer.width - stroke * 2, height: splitY - outer.minY - stroke)
        context.fill(chamferedTopRect(upperPlate, cut: max(1, cut - stroke)), with: .color(dim.opacity(0.32)))

        // Center vertical keyway slot
        let slotW = max(1.6, s * 0.11)
        let slotH = outer.height * 0.22
        let slot = CGRect(x: outer.midX - slotW / 2, y: outer.minY + outer.height * 0.14, width: slotW, height: slotH)
        context.fill(Path(roundedRect: slot, cornerRadius: slotW / 2), with: .color(ink))

        // Lower phosphor display well with symmetric waveform bars
        let screenTop = splitY + outer.height * 0.08
        let screenHeight = outer.maxY - screenTop - outer.height * 0.09
        let barCount = 5
        let widths: [CGFloat] = [0.28, 0.56, 0.78, 0.48, 0.22]
        let step = screenHeight / CGFloat(barCount)
        for i in 0..<barCount {
            let bw = (outer.width - stroke * 4) * widths[i]
            let bh = max(1.0, step * 0.52)
            let bar = CGRect(x: outer.midX - bw / 2, y: screenTop + CGFloat(i) * step, width: bw, height: bh)
            context.fill(Path(bar), with: .color(i == 2 ? ink : ink.opacity(0.72)))
        }
    }

    /// Roadster HUD ring under twin concentric signal/radar arcs.
    private func drawRoadsterBeam(in rect: CGRect, context: inout GraphicsContext, ink: Color, dim: Color) {
        let s = rect.width
        let stroke = max(1.1, s * 0.072)
        let center = CGPoint(x: rect.midX, y: rect.minY + s * 0.64)
        let ringR = s * 0.29

        // Outer circular HUD ring
        let ringRect = CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2)
        context.stroke(Path(ellipseIn: ringRect), with: .color(ink), lineWidth: stroke)

        // Forward telemetry chevron core inside the ring
        var chevron = Path()
        chevron.move(to: CGPoint(x: center.x, y: center.y - ringR * 0.52))
        chevron.addLine(to: CGPoint(x: center.x + ringR * 0.42, y: center.y + ringR * 0.36))
        chevron.addLine(to: CGPoint(x: center.x, y: center.y + ringR * 0.14))
        chevron.addLine(to: CGPoint(x: center.x - ringR * 0.42, y: center.y + ringR * 0.36))
        chevron.closeSubpath()
        context.fill(chevron, with: .color(ink))

        // Twin signal arcs above the ring
        for (radiusFactor, opacity) in [(0.45, 0.92), (0.61, 0.58)] as [(CGFloat, Double)] {
            var arc = Path()
            arc.addArc(
                center: center,
                radius: s * radiusFactor,
                startAngle: .degrees(-136),
                endAngle: .degrees(-44),
                clockwise: false
            )
            context.stroke(
                arc,
                with: .color(opacity > 0.7 ? ink : dim),
                style: StrokeStyle(lineWidth: stroke, lineCap: .square)
            )
        }
    }

    /// Workstation rugged field terminal with carry bail, viewport face and three rocker keys.
    private func drawWorkstationUnit(in rect: CGRect, context: inout GraphicsContext, ink: Color, dim: Color) {
        let s = rect.width
        let stroke = max(1.0, s * 0.068)
        let fine = max(0.8, s * 0.048)

        // Top carry bail handle
        let bail = CGRect(x: rect.midX - s * 0.18, y: rect.minY + s * 0.04, width: s * 0.36, height: s * 0.12)
        var bailPath = Path()
        bailPath.move(to: CGPoint(x: bail.minX, y: bail.maxY))
        bailPath.addLine(to: CGPoint(x: bail.minX, y: bail.minY + s * 0.03))
        bailPath.addLine(to: CGPoint(x: bail.maxX, y: bail.minY + s * 0.03))
        bailPath.addLine(to: CGPoint(x: bail.maxX, y: bail.maxY))
        context.stroke(bailPath, with: .color(dim), lineWidth: stroke)

        // Rugged outer chassis
        let body = CGRect(x: rect.minX + s * 0.14, y: rect.minY + s * 0.16, width: s * 0.72, height: s * 0.78)
        context.stroke(Path(roundedRect: body, cornerRadius: s * 0.07), with: .color(ink), lineWidth: stroke)

        // Upper recessed display screen
        let screen = CGRect(x: body.minX + body.width * 0.13, y: body.minY + body.height * 0.11,
                            width: body.width * 0.74, height: body.height * 0.44)
        context.fill(Path(roundedRect: screen, cornerRadius: s * 0.03), with: .color(dim.opacity(0.28)))
        context.stroke(Path(roundedRect: screen, cornerRadius: s * 0.03), with: .color(ink), lineWidth: fine)

        // Mini o_o prompt inside the viewport
        let eye = max(1.3, screen.height * 0.24)
        let eyeY = screen.midY - eye * 0.6
        context.fill(Path(ellipseIn: CGRect(x: screen.midX - screen.width * 0.22 - eye / 2, y: eyeY, width: eye, height: eye)), with: .color(ink))
        context.fill(Path(ellipseIn: CGRect(x: screen.midX + screen.width * 0.22 - eye / 2, y: eyeY, width: eye, height: eye)), with: .color(ink))
        context.fill(Path(CGRect(x: screen.midX - screen.width * 0.10, y: screen.midY + screen.height * 0.14,
                                 width: screen.width * 0.20, height: max(1.0, fine))), with: .color(ink))

        // Three precision rocker keys along the lower deck
        let keyY = body.minY + body.height * 0.64
        let keyH = body.height * 0.24
        let totalW = body.width * 0.74
        let gap = body.width * 0.06
        let keyW = (totalW - gap * 2) / 3
        for idx in 0..<3 {
            let kx = body.minX + body.width * 0.13 + CGFloat(idx) * (keyW + gap)
            let keyRect = CGRect(x: kx, y: keyY, width: keyW, height: keyH)
            context.fill(Path(keyRect), with: .color(idx == 0 ? ink : dim.opacity(0.55)))
            context.stroke(Path(keyRect), with: .color(ink), lineWidth: fine * 0.85)
        }
    }

    private func chamferedRect(_ rect: CGRect, cut: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + cut, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cut))
        p.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + cut, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cut))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cut))
        p.closeSubpath()
        return p
    }

    private func chamferedTopRect(_ rect: CGRect, cut: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + cut, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cut))
        p.closeSubpath()
        return p
    }
}

/// Severance header right-hand seal: combines Elvis's engraved meridian crest pick (`ic-sev-crest-emblem`)
/// with the Lumon-style project seal (D-039) so the emblem and active project live in one CRT mark.
struct SeveranceCrestSeal: View {
    let projectName: String
    let width: CGFloat
    let height: CGFloat
    let ink: Color
    let secondary: Color
    let canvas: Color

    var body: some View {
        ZStack {
            // Solid glass backing so the header frame lines terminate cleanly against the seal rim
            Ellipse()
                .fill(canvas)

            // Engraved meridian arcs inside the oval rim
            Canvas { context, size in
                let outer = CGRect(origin: .zero, size: size).insetBy(dx: 1.0, dy: 1.0)
                let inner = outer.insetBy(dx: 3.5, dy: 3.5)
                context.stroke(Path(ellipseIn: outer), with: .color(ink), lineWidth: 1.35)
                context.stroke(Path(ellipseIn: inner), with: .color(ink.opacity(0.5)), lineWidth: 0.75)

                // Left and right engraved globe meridian flourishes inside the oval
                let leftArc = CGRect(x: inner.minX + 6, y: inner.minY, width: inner.height * 0.56, height: inner.height)
                let rightArc = CGRect(x: inner.maxX - 6 - inner.height * 0.56, y: inner.minY, width: inner.height * 0.56, height: inner.height)
                context.clip(to: Path(ellipseIn: inner))
                context.stroke(Path(ellipseIn: leftArc), with: .color(ink.opacity(0.28)), lineWidth: 0.75)
                context.stroke(Path(ellipseIn: rightArc), with: .color(ink.opacity(0.28)), lineWidth: 0.75)

                // Horizontal meridian ticks at left and right equators
                var eq = Path()
                eq.move(to: CGPoint(x: inner.minX, y: inner.midY))
                eq.addLine(to: CGPoint(x: inner.minX + 10, y: inner.midY))
                eq.move(to: CGPoint(x: inner.maxX - 10, y: inner.midY))
                eq.addLine(to: CGPoint(x: inner.maxX, y: inner.midY))
                context.stroke(eq, with: .color(ink.opacity(0.42)), lineWidth: 0.75)
            }
            .allowsHitTesting(false)

            HStack(spacing: 6) {
                ThemeLogoMark(layout: .severance, color: ink, secondary: secondary.opacity(0.65), size: 15)
                Text(projectName.uppercased())
                    .font(SeveranceFace.font(12.5))
                    .tracking(1.1)
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 18)
        }
        .frame(width: width, height: height)
    }
}
