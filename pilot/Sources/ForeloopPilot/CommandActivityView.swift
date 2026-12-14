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
    @Environment(\.severanceProgramSize) private var programSize

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("Command Activity", style: style)
                Spacer()
                if !style.onCRT { WorkspaceIconButton(icon: .close, label: "Close Command Activity", style: style, size: 27, action: close) }
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Capture command output in new zsh panes", isOn: Binding(
                        get: { model.terminalSettings.captureCommandOutput == true }, set: model.setCommandOutputCapture))
                    Text("Start a new Shell pane after enabling capture. Commands beginning with a space stay private.")
                        .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    if model.terminalSettings.captureCommandOutput == true && model.terminalSettings.restoresWorkspace {
                        Toggle("Keep recent redacted output on this Mac", isOn: Binding(
                            get: { model.terminalSettings.retainsShellOutput }, set: model.setRetainShellOutput))
                        Text("Keeps up to 8 KB per Shell pane from completed commands. Redaction can miss sensitive text. Turning this off clears saved output.")
                            .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    }
                    if let id = model.activeSpace.activePane?.id, let text = model.previousShellOutput[id] {
                        rule
                        instrumentLabel("Previous Shell output", style: style)
                        Text(verbatim: text).font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        rule
                    }
                    if !cards.isEmpty {
                        ForEach(cards.reversed()) { card in
                            Button {
                                if expanded.contains(card.id) { expanded.remove(card.id) } else { expanded.insert(card.id) }
                            } label: {
                                HStack {
                                    CapsaGlyph(icon: expanded.contains(card.id) ? .chevron : .chevronRight,
                                               style: style.look.icons, size: 12, layout: style.layout)
                                    Text(card.command).lineLimit(2)
                                    Spacer()
                                    Text("Exit " + String(card.status)).foregroundStyle(card.status == 0 ? style.secondary : style.alert)
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("CommandCard-" + card.id.uuidString)
                            .accessibilityValue(expanded.contains(card.id) ? "Expanded" : "Collapsed")
                            if expanded.contains(card.id) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(card.directory).foregroundStyle(style.secondary)
                                    Text(card.interactive ? "Interactive output omitted." : card.output.isEmpty ? "No output." : card.output)
                                        .font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                                    if card.truncated { Text("Output clipped at 32 KB.").foregroundStyle(style.secondary) }
                                    HStack {
                                        Button("Copy") {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(card.text, forType: .string)
                                        }
                                        ShareLink(item: card.text) { Text("Share") }.accessibilityLabel("Share command card")
                                        Button("Rerun…") { model.rerunCommandCard(card) }
                                            .help("Review the command and run it in a new pane in its original folder.")
                                        sendButton(for: card)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                            }
                            rule
                        }
                    }
                    if cards.isEmpty, let duration = terminal.lastCommandDurationNanos {
                        VStack(alignment: .leading, spacing: 13) {
                            instrumentLabel("Last completed command", style: style)
                            HStack(alignment: .top, spacing: 22) {
                                reading("Exit status", terminal.lastCommandExitCode.map(String.init) ?? "Unknown",
                                        tint: terminal.lastCommandExitCode.map { $0 == 0 ? style.ink : style.alert } ?? style.secondary)
                                reading("Duration", Double(duration) / 1_000_000_000 < 1
                                        ? "\((Double(duration) / 1_000_000).formatted(.number.precision(.fractionLength(0)))) ms"
                                        : "\((Double(duration) / 1_000_000_000).formatted(.number.precision(.fractionLength(2)))) s",
                                        tint: style.ink)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    } else if terminal.lastCommandDurationNanos == nil && cards.isEmpty
                                && model.activeSpace.activePane.flatMap({ model.previousShellOutput[$0.id] }) == nil {
                        Text("No command completion reported by this terminal.")
                            .font(style.uiFont(size: 12.5)).foregroundStyle(style.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: min(560, programSize?.width ?? 560), height: min(385, programSize?.height ?? 385))
        .onExitCommand(perform: close)
    }

    @ViewBuilder private func sendButton(for card: CommandOutputCard) -> some View {
        let targets = model.spaces.compactMap { model.commandCardTarget(in: $0) }
        if targets.count > 1 {
            Menu("Send to Agent") {
                ForEach(targets) { target in
                    Button(target.label) { model.reviewCommandCard(card, for: target) }
                }
            }
        } else {
            Button("Send to Agent") {
                if let target = targets.first { model.reviewCommandCard(card, for: target) }
            }.disabled(targets.isEmpty)
        }
    }

    private var cards: [CommandOutputCard] { model.activeSpace.activePane.flatMap { model.commandCards[$0.id] } ?? [] }

    private func reading(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
            Text(value).font(.system(size: 22, weight: .semibold, design: .monospaced)).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var rule: some View { SurfaceRule(style: style) }
}
