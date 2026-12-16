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
                    .frame(maxWidth: .infinity)
                    .layoutPriority(1)
                cellRule
                TitleSwitches(model: model, showsInstruments: showsInstruments)
                cellRule
                clockCell(compact: compact)
                    .frame(width: compact ? 108 : 124)
            }
            .frame(height: stripHeight)
            .background(colors.ground.opacity(Light.full), in: Rectangle())
            .overlay(alignment: .top) {
                Rectangle().fill(colors.rule).frame(height: LineWeight.frame).accessibilityHidden(true)
            }
            .siloOutline(colors.rule, width: 1)
            .padding(.leading, leadingInset)
            .padding(.trailing, SiloGrid.margin)
            .padding(.top, top)
        }
    }

    private var cellRule: some View {
        WorkspaceRule(.frame, vertical: true)
    }

    private func brandCell(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? Gap.hair : Gap.tight) {
            HStack(alignment: .center, spacing: Gap.close) {
                ThemeLogoMark(layout: .silo, color: colors.ink, secondary: colors.dim, size: compact ? 15 : 17)
                Text(verbatim: "FORELOOP")
                    .font(SiloType.label(.text, .bold))
                    .tracking(Tracking.caps)
                    .foregroundStyle(colors.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityLabel("Foreloop")
                    .accessibilityAddTraits(.isHeader)
                if !BuildVariant.isDaily {
                    Text(verbatim: "TEST")
                        .font(SiloType.mono(.label, .bold))
                        .tracking(Tracking.caps)
                        .foregroundStyle(colors.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, Gap.tight)
                        .padding(.vertical, Gap.hair)
                        .background(colors.bandFill, in: Rectangle())
                        .siloOutline(colors.rule.opacity(Light.full), width: 1)
                        .help(InterfaceLanguage.text("Separate test build with its own data. Your daily Foreloop is unaffected."))
                        .accessibilityLabel(InterfaceLanguage.text("Test build"))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, compact ? Gap.close : Gap.inside)
        .padding(.vertical, compact ? Gap.tight : Gap.close)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func numberedControls(compact: Bool) -> some View {
        let approvalCount = model.pendingApprovalCount
        return HStack(spacing: 0) {
            SiloNumberedControl(
                index: "01", key: InterfaceLanguage.text("Project"), value: model.activeProjectName,
                monospaced: true, chevron: true, selected: model.showProjects, compact: compact
            ) {
                model.siloPopover = nil
                model.toggleProjects()
            }
            .accessibilityLabel(InterfaceLanguage.text("Project") + ": " + model.activeProjectName)
            .help("\(model.activeProjectName) · \(InterfaceLanguage.text("Find Project")) (\(model.shortcut(.projects).label))")

            controlDivider

            layoutControl(compact: compact)
                .anchorPreference(key: SiloLayoutAnchorKey.self, value: .bounds) { $0 }
                .accessibilityLabel(InterfaceLanguage.text("Layout") + ": " + model.workspaceLayout.name)
                .accessibilityValue(model.siloPopover == .layout ? "Expanded" : "Collapsed")
                .accessibilityHint(InterfaceLanguage.text("Shows the four layouts"))
                .help(InterfaceLanguage.text("Choose the terminal layout"))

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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// It lights only while its menu is open, as its neighbours do: the lit plate says where you are.
    private func layoutControl(compact: Bool) -> some View {
        let open = model.siloPopover == .layout
        return SiloNumberedControl(
            index: "02", key: InterfaceLanguage.text("Layout"), value: model.workspaceLayout.name.uppercased(),
            monospaced: true, chevron: true, selected: open, compact: compact
        ) {
            InterfaceSounds.shared.play(open ? .dismissPicker : .layoutPicker)
            model.siloPopover = open ? nil : .layout
        }
    }

    private var controlDivider: some View {
        WorkspaceRule(.quiet, vertical: true).padding(.vertical, Gap.tight)
    }

    /// Condensed local Mac clock ticking once per second without motion (D-058).
    private func clockCell(compact: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let text = Self.clockString(for: timeline.date)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(verbatim: text)
                    .font(SiloType.clock(compact ? .heading : .display))
                    .tracking(compact ? Tracking.caps : Tracking.wide)
                    .foregroundStyle(colors.ink)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .transaction { $0.animation = nil }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InterfaceLanguage.text("Local time"))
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
            VStack(alignment: .leading, spacing: compact ? Gap.hair : Gap.tight) {
                HStack(spacing: compact ? Gap.hair : Gap.tight) {
                    Text(verbatim: index)
                        .font(SiloType.mono(.label, .bold))
                        .foregroundStyle(alert ? colors.alert : selected || pressed ? colors.ink : colors.rule)
                        .fixedSize()
                    Text(verbatim: key.uppercased())
                        .font(SiloType.label(.label, .bold))
                        .fontWidth(compact ? .condensed : .standard)
                        .tracking(compact ? Tracking.caps : Tracking.caps)
                        .foregroundStyle(selected || hovered ? colors.ink.opacity(Light.full) : colors.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                }
                HStack(spacing: Gap.tight) {
                    if lamp {
                        Rectangle()
                            .fill(colors.barBright)
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                    }
                    Group {
                        if monospaced {
                            Text(verbatim: value).font(SiloType.mono(.label, .semibold))
                        } else if let shortValue, shortValue != value {
                            ViewThatFits(in: .horizontal) {
                                Text(verbatim: value.uppercased()).fixedSize()
                                Text(verbatim: shortValue.uppercased())
                            }
                            .font(SiloType.mono(.label, .bold)).tracking(Tracking.caps)
                        } else {
                            Text(verbatim: value.uppercased()).font(SiloType.mono(.label, .bold))
                                .tracking(compact ? Tracking.caps : Tracking.caps)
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
            .padding(.horizontal, compact ? Gap.tight : Gap.close)
            .padding(.vertical, Gap.tight)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                pressed ? colors.bandFill.opacity(Light.full)
                    : selected ? colors.selectFill.opacity(Light.full)
                    : hovered ? colors.panel.opacity(Light.strong) : .clear, in: Rectangle()
            )
            .overlay(alignment: .bottom) {
                if selected || pressed {
                    Rectangle()
                        .fill(alert ? colors.alert : colors.rule.opacity(Light.full))
                        .frame(height: 1.5)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if focused {
                    Rectangle().inset(by: 1).strokeBorder(colors.focus, lineWidth: LineWeight.frame).accessibilityHidden(true)
                }
            }
        }
    }
}
