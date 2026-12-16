import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

struct CommandActivityView: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var terminal: TerminalViewState
    let style: WorkspaceStyle
    let close: () -> Void
    @State private var expanded: Set<UUID> = []

    var body: some View {
        SheetFrame("Command Activity", icon: .activity, width: \.sheet, height: SheetHeight.medium, onClose: close) {
            SheetPage {
                SettingsGroup("Capture") {
                    SettingSwitch("Capture command output in new zsh panes",
                                  note: "Start a new Shell pane after enabling capture. Commands beginning with a space stay private.",
                                  isOn: Binding(get: { model.terminalSettings.captureCommandOutput == true }, set: model.setCommandOutputCapture))
                    if model.terminalSettings.captureCommandOutput == true && model.terminalSettings.restoresWorkspace {
                        SettingSwitch("Keep recent redacted output on this Mac",
                                      note: "Keeps up to 8 KB per Shell pane from completed commands. Redaction can miss sensitive text. Turning this off clears saved output.",
                                      isOn: Binding(get: { model.terminalSettings.retainsShellOutput }, set: model.setRetainShellOutput))
                    }
                }
                if let id = model.activeSpace.activePane?.id, let text = model.previousShellOutput[id] {
                    SheetSection("Previous Shell output") { SheetText(text: text, inset: true) }
                }
                if !cards.isEmpty {
                    SheetSection("Commands") {
                        VStack(spacing: 0) {
                            ForEach(cards.reversed()) { card in
                                row(card)
                                WorkspaceRule()
                            }
                        }
                    }
                } else if let duration = terminal.lastCommandDurationNanos {
                    SheetSection("Last completed command") {
                        HStack(alignment: .top, spacing: style.gaps.group) {
                            reading("Exit status", terminal.lastCommandExitCode.map(String.init) ?? InterfaceLanguage.text("Unknown"),
                                    tint: terminal.lastCommandExitCode.map { $0 == 0 ? style.ink : style.alert } ?? style.secondary)
                            reading("Duration", Double(duration) / 1_000_000_000 < 1
                                    ? "\((Double(duration) / 1_000_000).formatted(.number.precision(.fractionLength(0)))) ms"
                                    : "\((Double(duration) / 1_000_000_000).formatted(.number.precision(.fractionLength(2)))) s",
                                    tint: style.ink)
                        }
                    }
                } else if model.activeSpace.activePane.flatMap({ model.previousShellOutput[$0.id] }) == nil {
                    SheetNote("No command completion reported by this terminal.")
                }
            }
        }
    }

    @ViewBuilder private func row(_ card: CommandOutputCard) -> some View {
        let open = expanded.contains(card.id)
        Button {
            if open { expanded.remove(card.id) } else { expanded.insert(card.id) }
        } label: {
            HStack(spacing: Gap.close) {
                CapsaGlyph(icon: .chevronRight, size: style.glyphs.inline).rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(style.secondary)
                Text(verbatim: card.command).font(style.monoFont(.text)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: Gap.close)
                Text(verbatim: InterfaceLanguage.format("Exit %@", String(card.status))).font(style.uiFont(.label)).monospacedDigit()
                    .foregroundStyle(card.status == 0 ? style.secondary : style.alert)
            }
        }
        .buttonStyle(WorkspaceRowStyle(selected: open))
        .accessibilityIdentifier("CommandCard-" + card.id.uuidString)
        .accessibilityValue(InterfaceLanguage.text(open ? "Expanded" : "Collapsed"))
        if open {
            VStack(alignment: .leading, spacing: Gap.close) {
                Text(verbatim: card.directory).font(style.monoFont(.label)).foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle).help(card.directory)
                SheetText(text: card.interactive ? InterfaceLanguage.text("Interactive output omitted.")
                          : card.output.isEmpty ? InterfaceLanguage.text("No output.") : card.output, inset: true)
                if card.truncated { SheetNote("Output clipped at 32 KB.") }
                HStack(spacing: Gap.close) {
                    WorkspaceIconButton(icon: .copy, label: "Copy", role: .secondary) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(card.text, forType: .string)
                    }
                    ShareLink(item: card.text) { Text(verbatim: InterfaceLanguage.text("Share")) }
                        .accessibilityLabel(InterfaceLanguage.text("Share command card"))
                    WorkspaceButton("Rerun…") { model.rerunCommandCard(card) }
                        .workspaceHelp("Review the command and run it in a new pane in its original folder.")
                    Spacer(minLength: 0)
                    sendButton(for: card)
                }
                .controls(about: card.command)
            }
            .padding(Gap.inside)
        }
    }

    @ViewBuilder private func sendButton(for card: CommandOutputCard) -> some View {
        let targets = model.spaces.compactMap { model.commandCardTarget(in: $0) }
        if targets.count > 1 {
            WorkspaceMenuButton("Send to Agent") {
                targets.map { target in PickerMenuItem(title: target.label, selected: false) { model.reviewCommandCard(card, for: target) } }
            } label: {
                Text(verbatim: InterfaceLanguage.text("Send to Agent"))
            }
        } else {
            WorkspaceButton("Send to Agent") {
                if let target = targets.first { model.reviewCommandCard(card, for: target) }
            }.disabled(targets.isEmpty)
        }
    }

    private var cards: [CommandOutputCard] { model.activeSpace.activePane.flatMap { model.commandCards[$0.id] } ?? [] }

    private func reading(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            FieldLabel(label)
            Text(value).font(style.monoFont(.display, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
