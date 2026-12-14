import ForeloopCore
import SwiftUI

/// Bespoke panel empty states per layout (D-054):
/// - **Severance:** MDR file-cabinet / rollerdeck emblem (`sev-panels-show-rollerdeck`) in glowing cyan line art with
///   Foreloop's own category tab and label.
/// - **Silo:** Dithered phosphor schematic emblem (`ic-silo-badge-emblems`) with spaced uppercase label and square-node
///   leader ticks.
/// - **Workstation / Roadster:** Clean secondary text as before until their custom sets are built.
struct LayoutEmptyState: View {
    enum Category {
        case projects, files, approvals, history, search

        var tabLetter: String {
            switch self {
            case .projects: "P"
            case .files: "F"
            case .approvals: "A"
            case .history: "H"
            case .search: "S"
            }
        }

        var cardLabel: String {
            switch self {
            case .projects: "PROJECTS"
            case .files: "FILES"
            case .approvals: "APPROVALS"
            case .history: "HISTORY"
            case .search: "SEARCH"
            }
        }
    }

    let category: Category
    let message: String
    let style: WorkspaceStyle
    var isError = false

    var body: some View {
        switch style.layout {
        case .severance:
            severanceBody
        case .silo:
            siloBody
        case .workstation, .roadster:
            Text(message)
                .font(style.surfaceFont(size: 12.5))
                .foregroundStyle(isError ? style.alert : style.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var severanceBody: some View {
        VStack(spacing: 14) {
            SeveranceRollerdeckEmblem(
                tabLetter: category.tabLetter,
                cardLabel: category.cardLabel,
                ink: isError ? style.alert : style.ink,
                glow: isError ? style.alert : style.focus,
                style: style
            )
            Text(message)
                .font(SeveranceFace.font(14))
                .tracking(0.4)
                .foregroundStyle(isError ? style.alert : style.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var siloBody: some View {
        let colors = SiloColors(style.siloTheme)
        return VStack(spacing: 12) {
            SiloDitherEmblem(
                category: category,
                ink: isError ? colors.alert : colors.ink,
                rule: isError ? colors.alert : colors.rule
            )
            Text(verbatim: message.uppercased())
                .font(SiloType.mono(10.5, .semibold))
                .tracking(1.6)
                .foregroundStyle(isError ? colors.alert : colors.dim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .accessibilityLabel(message)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// MDR file-cabinet / rollerdeck empty-state emblem for Severance (`sev-panels-show-rollerdeck`, Foreloop copy only):
/// shares the 3D flip-folder `SeveranceRolodexDeck` with a calm, subtle flip cadence so empty dossier views feel alive.
struct SeveranceRollerdeckEmblem: View {
    let tabLetter: String
    let cardLabel: String
    let ink: Color
    let glow: Color
    let style: WorkspaceStyle
    var animated: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        SeveranceRolodexDeck(
            tabCode: tabLetter,
            cardLabel: cardLabel,
            scale: 0.96,
            cycleDuration: 3.4,
            animated: animated && !reduceMotion,
            ink: ink,
            glow: contrast == .increased ? .clear : glow
        )
    }
}

/// Dithered phosphor schematic emblem for One Silo empty states (`ic-silo-badge-emblems` + square-node leaders).
struct SiloDitherEmblem: View {
    let category: LayoutEmptyState.Category
    let ink: Color
    let rule: Color

    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 2.0
            let cols = Int(size.width / cell)
            let rows = Int(size.height / cell)
            let cx = Double(cols) / 2.0
            let cy = Double(rows) / 2.0
            var solidPixels = Path()
            var ditherPixels = Path()

            for y in 0..<rows {
                for x in 0..<cols {
                    let dx = Double(x) + 0.5 - cx
                    let dy = Double(y) + 0.5 - cy
                    let dist = hypot(dx, dy)
                    let rect = CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell)

                    // Outer crisp 1-bit pixel ring (r ~ 13..14 cells) and inner ring (r ~ 8..9 cells).
                    if (dist >= 12.6 && dist <= 13.7) || (dist >= 7.6 && dist <= 8.6) {
                        solidPixels.addRect(rect)
                    } else if dist <= 4.4 {
                        // Central 50% checkerboard dither core.
                        if (x + y).isMultiple(of: 2) {
                            solidPixels.addRect(rect)
                        }
                    } else if dist > 8.6 && dist < 12.6 {
                        // Subtle sparse cardinal register dots inside the outer track.
                        if (abs(dx) < 0.8 || abs(dy) < 0.8) && Int(dist).isMultiple(of: 2) {
                            ditherPixels.addRect(rect)
                        }
                    }
                }
            }

            // Scattered orbital pixel ticks around the perimeter (`ic-silo-badge-emblems`).
            for (ox, oy) in [(-15, -7), (15, -8), (-14, 9), (14, 10), (0, -16), (0, 16)] {
                let px = (CGFloat(cols) / 2 + CGFloat(ox)) * cell
                let py = (CGFloat(rows) / 2 + CGFloat(oy)) * cell
                ditherPixels.addRect(CGRect(x: px, y: py, width: cell, height: cell))
            }

            context.fill(solidPixels, with: .color(ink))
            context.fill(ditherPixels, with: .color(rule))

            // Two crisp square-node schematic leaders extending top-right and bottom-left.
            let midX = size.width / 2
            let midY = size.height / 2
            var leaders = Path()
            leaders.move(to: CGPoint(x: midX + 20, y: midY - 20))
            leaders.addLine(to: CGPoint(x: midX + 28, y: midY - 28))
            leaders.addLine(to: CGPoint(x: midX + 34, y: midY - 28))
            leaders.move(to: CGPoint(x: midX - 20, y: midY + 20))
            leaders.addLine(to: CGPoint(x: midX - 28, y: midY + 28))
            leaders.addLine(to: CGPoint(x: midX - 34, y: midY + 28))
            context.stroke(leaders, with: .color(rule.opacity(0.85)), lineWidth: 1)

            context.fill(Path(CGRect(x: midX + 33, y: midY - 29.5, width: 3, height: 3)), with: .color(ink))
            context.fill(Path(CGRect(x: midX - 36, y: midY + 26.5, width: 3, height: 3)), with: .color(ink))
        }
        .frame(width: 76, height: 76)
        .accessibilityHidden(true)
    }
}
