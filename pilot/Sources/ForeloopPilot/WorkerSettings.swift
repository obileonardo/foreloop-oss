import AppKit
import ForeloopCore
import SwiftUI

struct WorkerSettings: View {
    let style: WorkspaceStyle
    @State private var selected: SubagentHooks?
    @State private var notice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(InterfaceLanguage.text("Subagent activity")).font(style.uiFont(size: 13, weight: .semibold))
            Text(InterfaceLanguage.text("Open Activity in the window header to see agents across Spaces. Claude and Grok connect at launch. Other clients may need hooks."))
                .foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), alignment: .leading)], alignment: .leading) {
                ForEach(SubagentHooks.allCases, id: \.self) { provider in
                    Button(InterfaceLanguage.format("%@ hooks…", provider.rawValue)) {
                        selected = provider
                        notice = nil
                    }
                }
            }
            if let provider = selected, let executable = Bundle.main.executableURL {
                let url = provider.destination(home: FileManager.default.homeDirectoryForCurrentUser,
                                               codexHome: ProcessInfo.processInfo.environment["CODEX_HOME"])
                let exists = FileManager.default.fileExists(atPath: url.path)
                Text(verbatim: url.path).font(style.monoFont(size: 11)).textSelection(.enabled)
                let file = url.lastPathComponent
                Text(exists ? InterfaceLanguage.text("A file already exists. Copy the configuration to review and merge manually.") :
                        InterfaceLanguage.format("Create %@ here for new sessions. It calls this app only in Foreloop. Review the hooks in the CLI.", file))
                    .foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if !exists {
                        Button(InterfaceLanguage.format("Create %@", file)) {
                            do {
                                let created = try provider.create(at: url, executable: executable)
                                notice = created ? InterfaceLanguage.format("Created. Review hooks in a new %@ session.", provider.rawValue) :
                                    InterfaceLanguage.text("The file already exists. No changes made.")
                            } catch { notice = InterfaceLanguage.text("Could not create the hooks file.") }
                            selected = nil
                        }
                    }
                    Button(InterfaceLanguage.text("Copy configuration")) {
                        if let bytes = try? provider.template(executable: executable) {
                            NSPasteboard.general.clearContents()
                            notice = NSPasteboard.general.setString(String(decoding: bytes, as: UTF8.self), forType: .string)
                                ? InterfaceLanguage.text("Configuration copied.") : InterfaceLanguage.text("Could not copy configuration.")
                        }
                    }
                    Button(InterfaceLanguage.text("Cancel")) { selected = nil; notice = nil }
                }
            }
            if let notice { Text(notice).foregroundStyle(style.secondary) }
        }
        .font(style.uiFont(size: 12)).foregroundStyle(style.ink)
    }
}
