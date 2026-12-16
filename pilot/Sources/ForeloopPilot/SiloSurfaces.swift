import ForeloopCore
import SwiftUI

// One Silo's sheets, approvals and confirmations (D-058):
// - SiloMail lit plate header with centred outlined ESC key and right source label, plus a thin ruled sub-strip.
// - Opened message panel for approvals and confirmations: heavy lit outline on near-black, metadata row, large caps
//   headline, mono body, and Approve/Cancel keys with safe default.
// - Scan-progress bar for active installs; search-form outlined fields for inputs.
// Zero rounded corners on UI surfaces (D-036); mint and sage only, alert red for destructive/warning states.

/// SiloMail-style lit plate header (`silo-sheets-show-silomail`, D-058): left count/title, centred outlined `ESC` key,
/// right source label, and a thin ruled sub-strip underneath.
struct SiloSheetTitle: View {
    let title: String
    var mark = true
    var badge: WorkspaceIcon? = nil
    var detail: String? = nil
    var detailLabel: String? = nil
    var source: String = "FORELOOP"
    let closeLabel: String
    var closeHelp: String? = nil
    let close: () -> Void
    @Environment(\.siloColors) private var colors

    var body: some View {
        VStack(spacing: Gap.hair) {
            ZStack {
                SiloHeaderBandFill()
                HStack(spacing: Gap.inside) {
                    HStack(spacing: Gap.close) {
                        if let badge {
                            CapsaGlyph(icon: badge, size: 22, layout: .silo, framed: true)
                        } else if mark {
                            Text(verbatim: "+/--")
                                .font(SiloType.mono(.label, .bold))
                                .foregroundStyle(colors.dim)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: title.uppercased())
                            .font(SiloType.display(.text, .bold))
                            .tracking(Tracking.wide)
                            .foregroundStyle(colors.ink)
                            .lineLimit(1)
                            .accessibilityLabel(title)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: Gap.inside)
                    Text(verbatim: source.uppercased())
                        .font(SiloType.mono(.label, .bold))
                        .tracking(Tracking.wide)
                        .foregroundStyle(colors.dim)
                        .lineLimit(1)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, DesignScale.silo.gaps.group)

                // Centred outlined ESC closing key on the deep phosphor band.
                SiloButton(action: close) { hovered, pressed, focused in
                    Text(verbatim: "ESC")
                        .font(SiloType.mono(.label, .bold))
                        .tracking(Tracking.wide)
                        .foregroundStyle(pressed ? colors.ground : hovered ? colors.ink : colors.ink.opacity(Light.full))
                        .padding(.horizontal, DesignScale.silo.gaps.group)
                        .frame(height: 22)
                        .background(pressed ? colors.plate : hovered ? colors.selectFill : colors.ground.opacity(Light.strong))
                        .siloOutline(hovered ? colors.ink : colors.rule.opacity(Light.full), width: 1)
                        .siloFocusRing(focused, outset: 2)
                }
                .accessibilityLabel(closeLabel)
                .help(closeHelp ?? closeLabel)
            }
            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)

            // Thin second sub-strip under the lit plate.
            HStack(spacing: Gap.inside) {
                Text(verbatim: "ESC " + InterfaceLanguage.text("Close").uppercased())
                    .font(SiloType.mono(.label, .semibold))
                    .tracking(Tracking.caps)
                    .foregroundStyle(colors.dim)
                Spacer(minLength: Gap.close)
                if let detail {
                    Text(verbatim: detail.uppercased())
                        .font(SiloType.mono(.label, .semibold))
                        .tracking(Tracking.caps)
                        .foregroundStyle(colors.ink)
                        .lineLimit(1)
                        .accessibilityLabel(detailLabel ?? detail)
                }
            }
            .padding(.horizontal, Gap.inside)
            .frame(maxWidth: .infinity, minHeight: 18, maxHeight: 18)
            .background(colors.panel.opacity(Light.strong))
            .siloOutline(colors.rule.opacity(Light.strong), width: 1)
        }
    }
}

/// A footer plate under a sheet.
struct SiloFooterPlate<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.siloColors) private var colors

    var body: some View {
        HStack(spacing: Gap.inside) { content }
            .font(SiloType.mono(.label, .bold))
            .tracking(Tracking.caps)
            .lineLimit(1)
            .foregroundStyle(colors.ink)
            .padding(.horizontal, Gap.inside)
            .frame(maxWidth: .infinity, minHeight: SiloGrid.sheetKeyStripHeight + 4, maxHeight: SiloGrid.sheetKeyStripHeight + 4,
                   alignment: .leading)
            .background { SiloHeaderBandFill() }
    }
}

/// Compact scan-progress bar (`r2-silo-sheets-show-scan-progress`, mint and sage only) for active installs.
struct SiloProgressBar: View {
    let caption: String
    @Environment(\.siloColors) private var colors

    var body: some View {
        VStack(spacing: Gap.tight) {
            Text(verbatim: caption.uppercased())
                .font(SiloType.mono(.label, .bold))
                .tracking(Tracking.caps)
                .foregroundStyle(colors.ink)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(colors.barTrack)
                    Rectangle().fill(colors.barBright).frame(width: geometry.size.width * 0.62)
                    Rectangle().fill(colors.select).frame(width: 4).offset(x: geometry.size.width * 0.62 - 4)
                }
            }
            .frame(width: 112, height: 6)
            .siloOutline(colors.rule, width: 1)
        }
        .padding(.horizontal, Gap.close)
        .padding(.vertical, Gap.tight)
        .background(colors.ground)
        .siloOutline(colors.rule.opacity(Light.full), width: 1)
    }
}

extension View {
    /// Opened message panel frame (`r2-silo-sheets-show-silomail-open`, D-058): heavy lit outline on near-black with
    /// a thin lit accent bar along the inner foot, in mint and sage.
    @ViewBuilder
    func siloSheetFrame(_ theme: SiloTheme) -> some View {
        let colors = SiloColors(theme)
        background(colors.ground.opacity(Light.full))
            .overlay(alignment: .bottom) {
                Rectangle().fill(colors.plate).frame(height: 2.5).padding(.horizontal, Gap.hair).padding(.bottom, Gap.hair)
                    .accessibilityHidden(true)
            }
            .siloOutline(colors.plate, width: 2.5)
    }
}
