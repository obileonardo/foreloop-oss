import AppKit
import ForeloopCore
import SwiftUI

// Roadster uses solid neutral plates. A filled key names the default answer.
// Red and a separate glyph identify a warning. A 2 pt outside ring shows keyboard focus.

/// The window's ground, edge to edge (D-034).
struct PilotBackdrop: View {
    let style: WorkspaceStyle
    var body: some View { style.rail.accessibilityHidden(true) }
}

/// A row with a separate action or preview keeps its ink and shows selection at its edge.
struct PilotRowSignal: ViewModifier {
    let selected: Bool
    let style: WorkspaceStyle

    func body(content: Content) -> some View {
        content.overlay {
            if selected && style.chrome == .pilotHUD {
                Rectangle().strokeBorder(style.bracket, lineWidth: LineWeight.rule)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(style.signal).frame(width: 4).padding(.vertical, Gap.tight)
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Buttons

// MARK: - The warning

/// A question about something that can't be undone: the sign in its own bay, then the question on a lit band with the
/// signal bars at its end (`r2-road-sheets-cpweb-warning`).
struct PilotWarning: View {
    let title: String
    let style: WorkspaceStyle

    var body: some View {
        HStack(spacing: Gap.hair) {
            CapsaGlyph(icon: .alert, style: .line, size: style.glyphs.feature, layout: .roadster)
                .foregroundStyle(style.signal)
                .frame(width: Height.header + style.gaps.section, height: Height.header + style.gaps.section)
                .background {
                    Canvas { ctx, size in
                        for row in stride(from: 1.0, to: size.height, by: 4) {
                            ctx.fill(Path(CGRect(x: 0, y: row, width: size.width, height: 1)), with: .color(style.signal.opacity(Light.soft)))
                        }
                    }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Gap.tight) {
                Text(InterfaceLanguage.text("Warning"))
                    .font(PilotType.title(.text, weight: .semibold)).foregroundStyle(style.signal)
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(PilotType.title(.heading)).foregroundStyle(style.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.leading, style.gaps.group)
            .padding(.trailing, style.gaps.page)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(style.signal.opacity(Light.soft))
            .overlay(alignment: .trailing) {
                PilotSignalBars(style: style).frame(width: 28).padding(.trailing, Gap.close)
                    .allowsHitTesting(false)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(Gap.close)
    }
}

/// The small capital line over a sheet's title, as SPACES sits over Explore agents in the study.
struct PilotOverline: View {
    let text: String
    let style: WorkspaceStyle
    var body: some View { PilotKey(text: text, color: style.mist).accessibilityHidden(true) }
}

/// A Space's mark in a list (Explore agents): a square outlined in the bracket, as in the study's sheet.
struct PilotMarkTile: View {
    let spaceID: String
    let style: WorkspaceStyle
    var size: CGFloat = 34

    var body: some View {
        SpaceMark(spaceID: spaceID, size: size * 0.5, iconStyle: style.look.icons)
            .foregroundStyle(style.ink)
            .frame(width: size - 4, height: size - 4)
            .overlay { Rectangle().strokeBorder(style.bracket, lineWidth: LineWeight.rule) }
            .accessibilityHidden(true)
    }
}
