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
        VStack(spacing: 3) {
            ZStack {
                SiloHeaderBandFill()
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        if let badge {
                            CapsaGlyph(icon: badge, size: 22, layout: .silo, framed: true)
                        } else if mark {
                            Text(verbatim: "+/--")
                                .font(SiloType.mono(11, .bold))
                                .foregroundStyle(colors.dim)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: title.uppercased())
                            .font(SiloType.display(12.5, .bold))
                            .tracking(1.6)
                            .foregroundStyle(colors.ink)
                            .lineLimit(1)
                            .accessibilityLabel(title)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 10)
                    Text(verbatim: source.uppercased())
                        .font(SiloType.mono(10, .bold))
                        .tracking(1.2)
                        .foregroundStyle(colors.dim)
                        .lineLimit(1)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)

                // Centred outlined ESC closing key on the deep phosphor band.
                SiloButton(action: close) { hovered, pressed, focused in
                    Text(verbatim: "ESC")
                        .font(SiloType.mono(10, .bold))
                        .tracking(1.2)
                        .foregroundStyle(pressed ? colors.ground : hovered ? colors.ink : colors.ink.opacity(0.9))
                        .padding(.horizontal, 14)
                        .frame(height: 22)
                        .background(pressed ? colors.plate : hovered ? colors.selectFill : colors.ground.opacity(0.65))
                        .siloOutline(hovered ? colors.ink : colors.rule.opacity(0.85), width: 1)
                        .siloFocusRing(focused, outset: 2)
                }
                .accessibilityLabel(closeLabel)
                .help(closeHelp ?? closeLabel)
            }
            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)

            // Thin second sub-strip under the lit plate.
            HStack(spacing: 10) {
                Text(verbatim: "ESC CLOSE")
                    .font(SiloType.mono(10, .semibold))
                    .tracking(0.8)
                    .foregroundStyle(colors.dim)
                Spacer(minLength: 8)
                if let detail {
                    Text(verbatim: detail.uppercased())
                        .font(SiloType.mono(10, .semibold))
                        .tracking(0.8)
                        .foregroundStyle(colors.ink)
                        .lineLimit(1)
                        .accessibilityLabel(detailLabel ?? detail)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 18, maxHeight: 18)
            .background(colors.panel.opacity(0.75))
            .siloOutline(colors.rule.opacity(0.65), width: 1)
        }
    }
}

/// A footer plate under a sheet.
struct SiloFooterPlate<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.siloColors) private var colors

    var body: some View {
        HStack(spacing: 10) { content }
            .font(SiloType.mono(10, .bold))
            .tracking(0.7)
            .lineLimit(1)
            .foregroundStyle(colors.ink)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: SiloGrid.sheetKeyStripHeight + 4, maxHeight: SiloGrid.sheetKeyStripHeight + 4,
                   alignment: .leading)
            .background { SiloHeaderBandFill() }
    }
}

/// A button drawn as one of Silo's keys: pure square 0 pt corners, label in tracked monospace capitals.
struct SiloKeyButton: View {
    let title: String
    var icon: WorkspaceIcon? = nil
    var kind: SiloKey.Kind = .secondary
    var returnKey = false
    var accessibilityLabel: String? = nil
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        SiloButton(action: action) { hovered, pressed, focused in
            SiloKey(title: title, icon: icon, kind: kind, hovered: hovered, pressed: pressed, focused: focused,
                    enabled: enabled, returnKey: returnKey)
        }
        .accessibilityLabel(accessibilityLabel ?? title)
    }
}

/// Compact scan-progress bar (`r2-silo-sheets-show-scan-progress`, mint and sage only) for active installs.
struct SiloProgressBar: View {
    let caption: String
    @Environment(\.siloColors) private var colors

    var body: some View {
        VStack(spacing: 4) {
            Text(verbatim: caption.uppercased())
                .font(SiloType.mono(9, .bold))
                .tracking(0.9)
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
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(colors.ground)
        .siloOutline(colors.rule.opacity(0.8), width: 1)
    }
}

// MARK: - Explore agents

struct SiloExploreAgents: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.embeddedInFloatingWindow) private var embedded

    var body: some View {
        let theme = style.siloTheme
        let colors = SiloColors(theme)
        let catalogue = model.agentCatalogue
        let installed = catalogue.filter(\.resolution.isInstalled).count
        let inBar = catalogue.filter { model.isInBar($0.id) }.count
        let slots = WorkspaceCommand.spaceCommands.count
        VStack(spacing: 10) {
            if !embedded {
                SiloSheetTitle(title: InterfaceLanguage.text("Explore agents"), badge: .bot,
                               detail: "Space bar \(SiloGrid.twoDigits(model.barSpaces.count)) / \(SiloGrid.twoDigits(slots))",
                               detailLabel: "\(model.barSpaces.count) of \(slots) Space keys used",
                               source: InterfaceLanguage.text("Agents").uppercased(),
                               closeLabel: "Close Explore Agents", closeHelp: "Close (Esc)", close: close)
            }
            VStack(alignment: .leading, spacing: 14) {
                Text("Choose the agents in your bar, or install the ones you don’t have yet.")
                    .font(SiloType.mono(12))
                    .foregroundStyle(colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .vertical) {
                    rows(catalogue)
                    ScrollView { rows(catalogue) }.scrollIndicators(.hidden)
                }
                .padding(-3)
                Text("Shell always stays in the bar. Removing an agent never uninstalls it.")
                    .font(SiloType.mono(11))
                    .foregroundStyle(colors.dim)
                    .fixedSize(horizontal: false, vertical: true)
                SiloKeyButton(title: InterfaceLanguage.text("Add Custom Space") + "…", icon: .plus, action: model.showCustomSpaceEditor)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .siloSheetFrame(theme)
            HStack(spacing: 10) {
                SiloFooterPlate { Text(verbatim: "ESC CLOSE") }
                    .frame(width: 180)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Escape closes")
                SiloFooterPlate {
                    Text(verbatim: "\(catalogue.count) AGENTS : \(installed) INSTALLED : \(inBar) IN THE BAR")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(catalogue.count) agents, \(installed) installed, \(inBar) in the bar")
            }
        }
        .padding(12)
        .frame(maxWidth: embedded ? .infinity : 800, maxHeight: embedded ? .infinity : 740)
        .foregroundStyle(colors.ink)
        .environment(\.siloTheme, theme)
        .preference(key: SiloDrawsOwnFrame.self, value: true)
        .onExitCommand(perform: close)
    }

    private func rows(_ catalogue: [SpaceRuntime]) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(catalogue.enumerated()), id: \.element.id) { index, space in
                SiloAgentRow(model: model, space: space, index: index + 1)
            }
        }
        .padding(3)
    }

    private func close() { model.closeWindowOrSheet(.exploreAgents) }
}

private struct SiloAgentRow: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let index: Int
    @Environment(\.siloColors) private var colors
    @Environment(\.siloTheme) private var theme

    var body: some View {
        let installed = space.resolution.isInstalled
        let inBar = model.isInBar(space.id)
        let name = space.definition.name
        HStack(spacing: 14) {
            Text(verbatim: "[\(SiloGrid.twoDigits(index))]")
                .font(SiloType.mono(10.5, .bold))
                .foregroundStyle(installed ? colors.rule : colors.dim)
                .frame(width: 30, alignment: .leading)
                .accessibilityHidden(true)
            SpaceMark(spaceID: space.id, size: 17)
                .foregroundStyle(installed ? colors.ink : colors.dim)
                .frame(width: 31, height: 31)
                .siloOutline(colors.rule, form: installed ? .solid : .dotted)
                .accessibilityHidden(true)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    SiloCaps(name, font: SiloType.name(13.5, theme: theme), tracking: 0.5)
                        .foregroundStyle(installed ? colors.ink : colors.dim)
                    Text(verbatim: space.definition.commandName)
                        .font(SiloType.mono(11.5))
                        .foregroundStyle(colors.dim)
                        .lineLimit(1)
                }
                .frame(width: 152, alignment: .leading)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        installation(installed)
                        Text(verbatim: "·").foregroundStyle(colors.dim)
                        bar(inBar)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        installation(installed)
                        bar(inBar)
                    }
                }
                .font(SiloType.mono(10.5, .semibold))
                .tracking(0.8)
                .lineLimit(1)
            }
            .help(space.resolution.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath }
                  ?? space.definition.installHint)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue("\(installed ? InterfaceLanguage.text("Installed") : InterfaceLanguage.text("Not installed")), \(inBar ? "in the bar" : "not in the bar")")
            .accessibilityHint(space.definition.summary)
            Spacer(minLength: 10)
            keys(installed: installed, inBar: inBar, name: name)
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(minHeight: 60)
        .background(colors.ground.opacity(0.62))
        .siloOutline(colors.rule.opacity(installed ? 0.85 : 0.6), width: 1, form: installed ? .solid : .dotted)
    }

    private func installation(_ installed: Bool) -> some View {
        HStack(spacing: 5) {
            if !installed { CapsaGlyph(icon: .download, size: 11) }
            Text(verbatim: (installed ? InterfaceLanguage.text("Installed") : InterfaceLanguage.text("Not installed")).uppercased())
        }
        .foregroundStyle(installed ? colors.ink : colors.dim)
    }

    private func bar(_ inBar: Bool) -> some View {
        Text(verbatim: (inBar ? "In the bar" : "Not in the bar").uppercased())
            .foregroundStyle(inBar ? colors.ink : colors.dim)
    }

    @ViewBuilder
    private func keys(installed: Bool, inBar: Bool, name: String) -> some View {
        HStack(spacing: 10) {
            if model.installingSpaceIDs.contains(space.id) {
                SiloProgressBar(caption: "Installing")
            } else if !installed, model.installPlan(for: space.id) != nil {
                SiloKeyButton(title: InterfaceLanguage.text("Install") + "…", icon: .download, kind: inBar ? .primary : .secondary,
                              accessibilityLabel: "Install \(space.definition.cliName)") {
                    model.requestInstall(spaceID: space.id)
                }
            } else if !installed, let guide = CLIInstallPlan.guide(for: space.id) {
                SiloKeyButton(title: "Install Guide", icon: .externalLink,
                              accessibilityLabel: "Open the \(space.definition.cliName) install guide") {
                    model.openTerminalLink(.browser(guide))
                }
            }
            if inBar {
                SiloKeyButton(title: InterfaceLanguage.text("Remove"), accessibilityLabel: "Remove \(name) from the bar") {
                    model.removeSpace(id: space.id)
                }
            } else {
                SiloKeyButton(title: "Add to Bar", icon: .plus, kind: installed ? .primary : .secondary,
                              accessibilityLabel: "Add \(name) to the bar") {
                    model.addSpace(id: space.id)
                }
            }
        }
    }
}

// MARK: - Confirmation (SiloMail opened message panel, D-058)

struct SiloConfirmation: View {
    let sheet: ConfirmationSheet

    var body: some View {
        let theme = sheet.style.siloTheme
        let colors = SiloColors(theme)
        let kindLabel = sheet.returnCancels ? "APPROVAL" : "CONFIRMATION"
        VStack(alignment: .leading, spacing: 10) {
            SiloSheetTitle(title: kindLabel, mark: false, detail: sheet.returnCancels ? "Action requires review" : "Confirm action",
                           source: "FORELOOP", closeLabel: "Dismiss", closeHelp: "Cancel (Esc)", close: sheet.onCancel)
            VStack(alignment: .leading, spacing: 14) {
                // Metadata row (opened SiloMail panel Love): reference left, kind centred, sender right.
                HStack(spacing: 8) {
                    Text(verbatim: "REF // \(sheet.returnCancels ? "GATE" : "PROMPT")")
                        .foregroundStyle(colors.dim)
                    Spacer(minLength: 8)
                    Text(verbatim: kindLabel)
                        .foregroundStyle(colors.ink)
                    Spacer(minLength: 8)
                    Text(verbatim: "FORELOOP")
                        .foregroundStyle(colors.dim)
                }
                .font(SiloType.mono(9.5, .bold))
                .tracking(1.0)
                .accessibilityHidden(true)

                Rectangle().fill(colors.rule.opacity(0.55)).frame(height: 1).accessibilityHidden(true)

                // Large uppercase headline
                HStack(spacing: 8) {
                    CapsaGlyph(icon: sheet.returnCancels ? .approval : .shield, style: sheet.style.look.icons,
                               size: 24, layout: .silo, framed: true)
                    Text(verbatim: sheet.title.uppercased())
                        .font(SiloType.display(15, .bold))
                        .tracking(1.2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(sheet.title)
                        .accessibilityAddTraits(.isHeader)
                }
                .foregroundStyle(colors.select)

                // Mono body
                Text(sheet.message)
                    .font(SiloType.mono(12))
                    .foregroundStyle(colors.ink)
                    .fixedSize(horizontal: false, vertical: true)

                if let field = sheet.field {
                    TextField(field.prompt, text: field.text)
                        .workspaceField(sheet.style)
                        .onSubmit(sheet.onConfirm)
                }
                if let rememberPaste = sheet.rememberPaste {
                    RememberPasteToggle(isOn: rememberPaste, style: sheet.style)
                }

                Rectangle().fill(colors.rule.opacity(0.45)).frame(height: 1).accessibilityHidden(true)

                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    if sheet.returnCancels {
                        SiloKeyButton(title: sheet.confirmTitle, kind: .destructive, action: sheet.onConfirm)
                        SiloKeyButton(title: sheet.cancelTitle, kind: .primary, returnKey: true, action: sheet.onCancel)
                            .keyboardShortcut(.defaultAction)
                    } else {
                        SiloKeyButton(title: sheet.cancelTitle, action: sheet.onCancel)
                            .keyboardShortcut(.cancelAction)
                        SiloKeyButton(title: sheet.confirmTitle, kind: .primary, returnKey: true, action: sheet.onConfirm)
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .background {
                    if sheet.returnCancels {
                        Button(sheet.cancelTitle, action: sheet.onCancel)
                            .keyboardShortcut(.cancelAction)
                            .opacity(0)
                            .frame(width: 0, height: 0)
                            .focusable(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .siloSheetFrame(theme)
        }
        .padding(12)
        .frame(width: 520, alignment: .leading)
        .foregroundStyle(colors.ink)
        .environment(\.siloTheme, theme)
        .preference(key: SiloDrawsOwnFrame.self, value: true)
        .onExitCommand(perform: sheet.onCancel)
    }
}

extension View {
    /// Opened message panel frame (`r2-silo-sheets-show-silomail-open`, D-058): heavy lit outline on near-black with
    /// a thin lit accent bar along the inner foot, in mint and sage.
    @ViewBuilder
    func siloSheetFrame(_ theme: SiloTheme) -> some View {
        let colors = SiloColors(theme)
        background(colors.ground.opacity(0.96))
            .overlay(alignment: .bottom) {
                Rectangle().fill(colors.plate).frame(height: 2.5).padding(.horizontal, 3).padding(.bottom, 3)
                    .accessibilityHidden(true)
            }
            .siloOutline(colors.plate, width: 2.5)
    }
}
