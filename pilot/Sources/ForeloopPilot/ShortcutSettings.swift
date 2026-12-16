import AppKit
import Carbon.HIToolbox
import ForeloopCore
import SwiftUI

struct ShortcutSettings: View {
    @ObservedObject var model: PilotModel
    @State private var recording: WorkspaceCommand?
    @State private var keyMonitor: Any?
    @State private var error: String?
    @Environment(\.workspaceStyle) private var style

    private static let key: CGFloat = 136

    /// The keys in the order people look for them.
    private static let groups: [(name: String, commands: [WorkspaceCommand])] = {
        let named: [(String, [WorkspaceCommand])] = [
            ("Pages", [.agents, .channels, .work, .activity]),
            ("Spaces", [.spaceOverview, .spaceBeside, .previousSpace, .nextSpace] + WorkspaceCommand.spaceCommands),
            ("Tabs and panes", [.newTab, .previousTab, .nextTab, .splitRight, .splitBelow, .closePane]),
            ("Find", [.find, .findNext, .findPrevious, .history, .search, .projects, .openFolder]),
        ]
        let rest = WorkspaceCommand.allCases.filter { command in !named.contains { $0.1.contains(command) } }
        return named + [("Windows", rest)]
    }()

    var body: some View {
        if let error { WorkspaceNotice(text: error, icon: .alert, alert: true, onClose: { self.error = nil }) { EmptyView() } }
        ForEach(Self.groups, id: \.name) { group in
            SettingsGroup(group.name) { ForEach(group.commands) { row($0) } }
        }
        .onDisappear(perform: stopRecording)
    }

    private func row(_ command: WorkspaceCommand) -> some View {
        let binding = model.shortcut(command)
        let pressing = recording == command
        return SettingRow(command.title) {
            HStack(spacing: Gap.close) {
                if model.terminalSettings.shortcuts?[command.rawValue] != nil {
                    WorkspaceButton("Reset", role: .quiet) {
                        update(nil, command: command)
                        InterfaceSounds.shared.play(.back)
                    }
                }
                WorkspaceButton(pressing ? "Press Shortcut…" : binding.isValid ? binding.label : "Set Shortcut",
                                selected: pressing, fills: true, spoken: "Shortcut") {
                    startRecording(command)
                    InterfaceSounds.shared.play(.shortcuts)
                }
                .accessibilityValue(pressing ? InterfaceLanguage.text("Press Shortcut…") : binding.isValid ? binding.label : "")
                .help(InterfaceLanguage.text("Press to record another shortcut"))
                .frame(width: Self.key)
            }
        }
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
