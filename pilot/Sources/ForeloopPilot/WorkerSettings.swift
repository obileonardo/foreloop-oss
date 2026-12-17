import AppKit
import ForeloopCore
import SwiftUI

/// Which clients say what their subagents do. Those that need a hooks file get it from here.
struct WorkerSettings: View {
    @State private var open: SubagentHooks?
    @State private var notice: String?
    @State private var reviewed: SubagentHooks?
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        SettingsGroup("Subagent activity") {
            SettingRow("Claude, Grok", note: InterfaceLanguage.text("Connect by themselves at launch.")) {
                CapsaGlyph(icon: .done, size: style.glyphs.control).foregroundStyle(style.secondary).accessibilityHidden(true)
            }
            ForEach(SubagentHooks.allCases, id: \.self) { provider in
                SettingRow(provider.rawValue, note: InterfaceLanguage.text("Needs a hooks file.")) {
                    WorkspaceButton("Hooks…", selected: open == provider, spoken: InterfaceLanguage.format("Review %@ hooks", provider.rawValue)) {
                        open = open == provider ? nil : provider
                        notice = nil
                        reviewed = nil
                        InterfaceSounds.shared.play(.settings)
                    }
                }
                if open == provider, let executable = Bundle.main.executableURL { hooks(provider, executable) }
            }
        }
    }

    private func hooks(_ provider: SubagentHooks, _ executable: URL) -> some View {
        let url = provider.destination(home: FileManager.default.homeDirectoryForCurrentUser,
                                       codexHome: ProcessInfo.processInfo.environment["CODEX_HOME"])
        let exists = FileManager.default.fileExists(atPath: url.path)
        let file = url.lastPathComponent
        return VStack(alignment: .leading, spacing: Gap.close) {
            Text(verbatim: url.path).font(style.monoFont(.label)).textSelection(.enabled).lineLimit(2)
            Text(notice ?? (exists ? InterfaceLanguage.text("A file already exists. Copy the configuration to review and merge manually.")
                                : InterfaceLanguage.format("Create %@ here for new sessions. It calls this app only in Foreloop. Review the hooks in the CLI.", file)))
                .lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
            if let bytes = try? provider.template(executable: executable) {
                Text(verbatim: String(decoding: bytes, as: UTF8.self))
                    .font(style.monoFont(.label)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if !exists {
                    Toggle(InterfaceLanguage.text("I reviewed these hooks"), isOn: Binding(
                        get: { reviewed == provider },
                        set: { reviewed = $0 ? provider : nil }
                    ))
                }
            }
            HStack(spacing: Gap.close) {
                Spacer(minLength: 0)
                WorkspaceButton("Copy Configuration", icon: .copy) {
                    guard let bytes = try? provider.template(executable: executable) else { return }
                    NSPasteboard.general.clearContents()
                    let copied = NSPasteboard.general.setString(String(decoding: bytes, as: UTF8.self), forType: .string)
                    notice = InterfaceLanguage.text(copied ? "Configuration copied." : "Could not copy configuration.")
                    InterfaceSounds.shared.play(copied ? .copyTasks : .warning)
                }
                if !exists {
                    WorkspaceButton(InterfaceLanguage.format("Create %@", file), role: .primary) {
                        do {
                            guard reviewed == provider else { return }
                            reviewed = nil
                            let created = try provider.create(at: url, executable: executable)
                            notice = created ? InterfaceLanguage.format("Created. Review hooks in a new %@ session.", provider.rawValue)
                                : InterfaceLanguage.text("The file already exists. No changes made.")
                            InterfaceSounds.shared.play(created ? .created : .warning)
                        } catch { notice = InterfaceLanguage.text("Could not create the hooks file.") }
                    }
                    .disabled(reviewed != provider)
                }
            }
        }
        .settingRow()
    }
}
