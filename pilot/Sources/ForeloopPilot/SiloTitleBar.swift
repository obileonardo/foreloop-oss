import AppKit
import ForeloopCore
import SwiftUI

/// Anchors Silo's `02 LAYOUT` title-strip control so the square Layout popover opens directly beneath it.
struct SiloLayoutAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

/// One Silo's title bar (D-058): traffic lights on the dark console housing at left, beside a three-cell 1 px ruled
/// strip carrying Foreloop and the project at left, PACT's two-row numbered controls (`01` to `05`) in the centre, and
/// a condensed live Mac clock (`HH:MM:SS`) at right. Mint and sage only.
struct SiloTitleBar: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let metrics: WindowDragRegion.Metrics
    let showsInstruments: Bool

    var body: some View {
        SiloRuledTitleStrip(model: model, style: style, metrics: metrics, showsInstruments: showsInstruments)
            .environment(\.siloTheme, style.siloTheme)
    }
}

private struct SiloRuledTitleStrip: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let metrics: WindowDragRegion.Metrics
    let showsInstruments: Bool
    @Environment(\.siloColors) private var colors

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let compact = SiloGrid.isCompact(width: width)
            let stripHeight = style.look.compactTitleBar == true ? SiloGrid.compactPlateHeight : SiloGrid.plateHeight
            let top = SiloGrid.plateTop(lightsCentre: metrics.controlCenter, plateHeight: stripHeight)
            let leadingInset = max(SiloGrid.margin, metrics.leadingInset)

            HStack(spacing: 0) {
                brandCell(compact: compact)
                    .frame(width: compact ? 156 : 198)
                cellRule
                numberedControls(compact: compact)
                    // Keep the complete preset name legible on a standard desktop while
                    // leaving room for named Agents and Channels keys in the next cell.
                    .frame(maxWidth: max(640, width - 1120))
                    .layoutPriority(1)
                cellRule
                WorkspaceActions(model: model, style: style)
                    .padding(.horizontal, compact ? 4 : 8)
                    .frame(maxWidth: .infinity)
                cellRule
                SoundControl(style: style)
                cellRule
                clockCell(compact: compact)
                    .frame(width: compact ? 90 : 114)
            }
            .frame(height: stripHeight)
            .background(colors.ground.opacity(0.95), in: Rectangle())
            .overlay(alignment: .top) {
                Rectangle().fill(colors.rule.opacity(0.7)).frame(height: 1.5).accessibilityHidden(true)
            }
            .siloOutline(colors.rule, width: 1)
            .padding(.leading, leadingInset)
            .padding(.trailing, SiloGrid.margin)
            .padding(.top, top)
        }
    }

    private var cellRule: some View {
        Rectangle().fill(colors.rule).frame(width: 1).accessibilityHidden(true)
    }

    private func brandCell(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 3.5) {
            HStack(alignment: .center, spacing: 7) {
                ThemeLogoMark(layout: .silo, color: colors.ink, secondary: colors.dim, size: compact ? 15 : 17)
                Text(verbatim: "FORELOOP")
                    .font(SiloType.label(compact ? 12.5 : 13.5, .bold))
                    .tracking(0.55)
                    .foregroundStyle(colors.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityLabel("Foreloop")
                    .accessibilityAddTraits(.isHeader)
                if !BuildVariant.isDaily {
                    Text(verbatim: "TEST")
                        .font(SiloType.mono(9, .bold))
                        .tracking(0.4)
                        .foregroundStyle(colors.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(colors.bandFill, in: Rectangle())
                        .siloOutline(colors.rule.opacity(0.8), width: 1)
                        .help("Separate test build with its own data. Your daily Foreloop is unaffected.")
                        .accessibilityLabel(InterfaceLanguage.text("Test build"))
                }
                Spacer(minLength: 0)
            }
            Text(verbatim: "PRJ // \(model.activeProjectName.uppercased())")
                .font(SiloType.mono(compact ? 9 : 9.5, .medium))
                .tracking(0.65)
                .foregroundStyle(colors.dim)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, compact ? 9 : 12)
        .padding(.vertical, compact ? 4 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func numberedControls(compact: Bool) -> some View {
        let approvalCount = model.siloPendingApprovalCount
        let lookName = compact
            ? String(style.look.preset.name.split(separator: " ").first ?? Substring(style.look.preset.name))
            : style.look.preset.name
        return HStack(spacing: 0) {
            SiloNumberedControl(
                index: "01", key: InterfaceLanguage.text("Project"), value: model.activeProjectName,
                monospaced: true, chevron: true, selected: model.showProjects, compact: compact
            ) {
                model.siloPopover = nil
                model.toggleProjects()
            }
            .accessibilityLabel("Project: \(model.activeProjectName)")
            .help("\(model.activeProjectName) · \(InterfaceLanguage.text("Find Project")) (\(model.shortcut(.projects).label))")

            controlDivider

            layoutControl(compact: compact)
                .anchorPreference(key: SiloLayoutAnchorKey.self, value: .bounds) { $0 }
                .accessibilityLabel("Layout: \(model.workspaceLayout.name)")
                .accessibilityValue(model.siloPopover == .layout ? "Expanded" : "Collapsed")
                .accessibilityHint("Shows the four layouts")
                .help("Choose the terminal layout")

            controlDivider

            SiloNumberedControl(
                index: "03", key: InterfaceLanguage.text("Approvals"),
                value: approvalCount > 0 ? "\(approvalCount) " + InterfaceLanguage.text("Wait") : model.channelPolicy.indicator,
                chevron: true, selected: model.openWindows.contains(.approvals), alert: approvalCount > 0, compact: compact
            ) {
                model.siloPopover = nil
                model.showApprovals()
            }
            .accessibilityLabel(approvalCount > 0 ? "Approvals: \(approvalCount) waiting" : "Approvals: \(model.channelPolicy.displayName)")
            .help(model.channelPolicy.explanation)

            controlDivider

            SiloNumberedControl(
                index: "04", key: InterfaceLanguage.text("Instruments"), value: showsInstruments ? InterfaceLanguage.text("On") : InterfaceLanguage.text("Off"),
                lamp: showsInstruments, selected: false, compact: compact
            ) {
                model.siloPopover = nil
                model.toggleInstruments()
            }
            .accessibilityLabel(InterfaceLanguage.text("Instruments"))
            .accessibilityValue(showsInstruments ? InterfaceLanguage.text("Shown") : InterfaceLanguage.text("Hidden"))
            .help(Text(verbatim: "Toggle Instruments (\(model.shortcut(.instruments).label))"))

            controlDivider

            SiloNumberedControl(
                index: "05", key: InterfaceLanguage.text("Look"), value: lookName,
                shortValue: String(lookName.prefix(while: { $0 != " " })),
                chevron: true, selected: model.showThemeInspector, compact: compact
            ) {
                model.siloPopover = nil
                model.showThemeInspector.toggle()
            }
            .accessibilityLabel("Look: \(style.look.preset.name)")
            .help("Toggle Looks (\(model.shortcut(.looks).label))")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The Layout key stays lit even when the selector is closed.
    private func layoutControl(compact: Bool) -> some View {
        let open = model.siloPopover == .layout
        return SiloButton(action: {
            InterfaceSounds.shared.play(open ? .dismissPicker : .layoutPicker)
            model.siloPopover = open ? nil : .layout
        }) { hovered, pressed, focused in
            let recessed = open || pressed
            VStack(alignment: .leading, spacing: compact ? 3 : 4) {
                HStack(spacing: compact ? 3 : 4) {
                    Text(verbatim: "02")
                        .font(SiloType.mono(9, .bold))
                        .fixedSize()
                    Text(verbatim: InterfaceLanguage.text("Layout").uppercased())
                        .font(SiloType.label(9.5, .bold))
                        .fontWidth(compact ? .condensed : .standard)
                        .tracking(compact ? 0.2 : 0.75)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                HStack(spacing: compact ? 3 : 4) {
                    CapsaGlyph(icon: .presets, size: compact ? 13 : 15)
                    Text(verbatim: model.workspaceLayout.name.uppercased())
                        .font(SiloType.mono(compact ? 10.5 : 11, .bold))
                        .tracking(0.35)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    CapsaGlyph(icon: .chevron, size: compact ? 11 : 12)
                }
            }
            .foregroundStyle(recessed ? colors.ink : colors.ground)
            .padding(.horizontal, compact ? 5 : 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                if recessed { colors.bandFill }
                else { SiloPlateFill(level: hovered ? .pale : .bright) }
            }
            .siloOutline(recessed ? colors.select : colors.ink, width: 1)
            .siloFocusRing(focused, outset: 1)
            .padding(.horizontal, 3)
            .padding(.vertical, 4)
        }
    }

    private var controlDivider: some View {
        Rectangle().fill(colors.rule.opacity(0.45)).frame(width: 1).padding(.vertical, 4).accessibilityHidden(true)
    }

    /// Condensed local Mac clock ticking once per second without motion (D-058).
    private func clockCell(compact: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let text = Self.clockString(for: timeline.date)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(verbatim: text)
                    .font(SiloType.clock(compact ? 17 : 20))
                    .tracking(compact ? 0.6 : 1.0)
                    .foregroundStyle(colors.ink)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .transaction { $0.animation = nil }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Local time")
            .accessibilityValue(text)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private static func clockString(for date: Date) -> String {
        let components = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return "\(SiloGrid.twoDigits(components.hour ?? 0)):\(SiloGrid.twoDigits(components.minute ?? 0)):\(SiloGrid.twoDigits(components.second ?? 0))"
    }
}

private struct SiloNumberedControl: View {
    let index: String
    let key: String
    let value: String
    var shortValue: String? = nil
    var monospaced = false
    var chevron = false
    var lamp = false
    var selected = false
    var alert = false
    let compact: Bool
    let action: () -> Void
    @Environment(\.siloColors) private var colors

    var body: some View {
        SiloButton(action: action) { hovered, pressed, focused in
            VStack(alignment: .leading, spacing: compact ? 3 : 4) {
                HStack(spacing: compact ? 3 : 4) {
                    Text(verbatim: index)
                        .font(SiloType.mono(9, .bold))
                        .foregroundStyle(alert ? colors.alert : selected || pressed ? colors.ink : colors.rule)
                        .fixedSize()
                    Text(verbatim: key.uppercased())
                        .font(SiloType.label(9.5, .bold))
                        .fontWidth(compact ? .condensed : .standard)
                        .tracking(compact ? 0.2 : 0.75)
                        .foregroundStyle(selected || hovered ? colors.ink.opacity(0.82) : colors.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                }
                HStack(spacing: 4) {
                    if lamp {
                        Rectangle()
                            .fill(colors.barBright)
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                    }
                    Group {
                        if monospaced {
                            Text(verbatim: value).font(SiloType.mono(compact ? 11 : 11.5, .semibold))
                        } else if let shortValue, shortValue != value {
                            ViewThatFits(in: .horizontal) {
                                Text(verbatim: value.uppercased()).fixedSize()
                                Text(verbatim: shortValue.uppercased())
                            }
                            .font(SiloType.mono(11, .bold)).tracking(0.35)
                        } else {
                            Text(verbatim: value.uppercased()).font(SiloType.mono(compact ? 10.5 : 11, .bold))
                                .tracking(compact ? 0.1 : 0.35)
                                .minimumScaleFactor(0.86)
                        }
                    }
                    .foregroundStyle(alert ? colors.alert : colors.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    if chevron {
                        CapsaGlyph(icon: .chevron, size: 9.5)
                            .foregroundStyle(selected || hovered ? colors.ink : colors.dim)
                    }
                }
            }
            .padding(.horizontal, compact ? 5 : 8)
            .padding(.vertical, compact ? 4 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                pressed ? colors.bandFill.opacity(0.92)
                    : selected ? colors.selectFill.opacity(0.85)
                    : hovered ? colors.panel.opacity(0.75) : .clear, in: Rectangle()
            )
            .overlay(alignment: .bottom) {
                if selected || pressed {
                    Rectangle()
                        .fill(alert ? colors.alert : colors.rule.opacity(0.95))
                        .frame(height: 1.5)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if focused {
                    Rectangle().inset(by: 1).strokeBorder(colors.focus, lineWidth: 1.5).accessibilityHidden(true)
                }
            }
        }
    }
}
