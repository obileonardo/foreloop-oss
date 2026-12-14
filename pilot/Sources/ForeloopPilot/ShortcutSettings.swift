import AppKit
import Carbon.HIToolbox
import ForeloopCore
import SwiftUI

struct ShortcutSettings: View {
    @ObservedObject var model: PilotModel
    var style: WorkspaceStyle? = nil
    @State private var recording: WorkspaceCommand?
    @State private var keyMonitor: Any?
    @State private var error: String?

    private var activeStyle: WorkspaceStyle { style ?? model.workspaceStyle }

    var body: some View {
        let s = activeStyle
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(WorkspaceCommand.allCases.enumerated()), id: \.element.id) { index, command in
                HStack(spacing: 10) {
                    Text(s.onCRT ? command.title.uppercased() : command.title)
                        .font(s.onCRT ? SeveranceFace.font(12) : s.uiFont(size: 12.5, weight: .medium))
                        .foregroundStyle(s.ink)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if model.terminalSettings.shortcuts?[command.rawValue] != nil {
                        Button(InterfaceLanguage.text("Reset")) { update(nil, command: command) }
                            .buttonStyle(.plain)
                            .font(s.uiFont(size: 11, weight: .medium))
                            .foregroundStyle(s.secondary)
                            .padding(.horizontal, 6)
                            .frame(height: 22)
                            .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(s.border, lineWidth: 1))
                            .accessibilityLabel("Reset \(command.title) shortcut")
                    }
                    let binding = model.shortcut(command)
                    Button(recording == command ? "Press Shortcut…" : (binding.isValid ? binding.label : "Set shortcut")) {
                        startRecording(command)
                    }
                    .buttonStyle(.plain)
                    .font(s.monoFont(size: 11.5, weight: .semibold))
                    .foregroundStyle(recording == command ? s.accentInk : s.ink)
                    .padding(.horizontal, 9)
                    .frame(minWidth: 78, minHeight: 24, alignment: .center)
                    .background(recording == command ? s.accent : s.elevated, in: .rect(cornerRadius: s.controlRadius))
                    .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(recording == command ? s.focus : s.border, lineWidth: 1))
                    .accessibilityLabel("Change \(command.title) shortcut")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                if index < WorkspaceCommand.allCases.count - 1 {
                    Rectangle().fill(s.border.opacity(0.6)).frame(height: 1)
                }
            }
            if let error {
                Text(error)
                    .font(s.uiFont(size: 11.5))
                    .foregroundStyle(s.alert)
                    .padding(10)
            }
        }
        .background(s.terminal.opacity(s.onCRT ? 0.62 : 0.85), in: .rect(cornerRadius: s.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(s.border, lineWidth: 1))
        .onDisappear(perform: stopRecording)
    }

    private func startRecording(_ command: WorkspaceCommand) {
        stopRecording()
        guard let window = NSApp.keyWindow else { return }
        recording = command
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak window] event in
            guard let window, event.window === window else { return event }
            if event.keyCode != kVK_Escape, let binding = TerminalShortcut(event: event) {
                update(binding, command: command)
            }
            stopRecording()
            return nil
        }
    }

    private func update(_ binding: TerminalShortcut?, command: WorkspaceCommand) {
        error = model.setShortcut(binding, for: command) ? nil : model.settingsError
    }

    private func stopRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        recording = nil
    }
}
