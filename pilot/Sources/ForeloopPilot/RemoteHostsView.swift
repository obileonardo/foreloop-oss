import ForeloopCore
import SwiftUI

struct RemoteHostsView: View {
    @ObservedObject var model: PilotModel
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage("ssh.savedHosts", store: BuildVariant.preferences) private var saved = ""
    @State private var draft = ""
    @State private var aliases: [SSHHost] = []
    @State private var selection: SSHHost?
    @State private var removing: SSHHost?
    @State private var problem: String?
    private var style: WorkspaceStyle { model.workspaceStyle }
    private var hosts: [SSHHost] { saved.split(separator: "\n").compactMap { SSHHost(String($0)) } }
    private var typed: SSHHost? { SSHHost(draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SurfaceTitle(InterfaceLanguage.text("Remote Hosts"), style: style)
            Text(InterfaceLanguage.text("Open a new Shell tab with the Mac’s SSH client. Sign in and verify host keys in the terminal."))
                .foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField(InterfaceLanguage.text("Alias or user@host:port"), text: $draft).workspaceField(style)
                    .onChange(of: draft) { _, next in if !next.isEmpty { selection = nil } }
                Button(InterfaceLanguage.text("Save")) {
                    guard let host = typed, !hosts.contains(host) else { return }
                    saved = (hosts + [host]).map(\.id).joined(separator: "\n")
                    draft = ""
                    selection = host
                }.disabled(typed == nil || hosts.contains { $0 == typed })
            }
            if !draft.isEmpty && typed == nil {
                Text(InterfaceLanguage.text("Use a host name, SSH alias or [IPv6] with an optional user and port."))
                    .foregroundStyle(style.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    section(InterfaceLanguage.text("Saved on This Mac"), entries: hosts, editable: true)
                    section(InterfaceLanguage.text("From ~/.ssh/config"), entries: aliases.filter { !hosts.contains($0) }, editable: false)
                }.padding(12)
            }.background(style.terminal)
            if let problem { Text(problem).foregroundStyle(style.alert) }
            HStack {
                Button(InterfaceLanguage.text("Cancel")) { dismissWindow(id: "remote-hosts") }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(InterfaceLanguage.text("Connect in New Tab")) {
                    guard let host = typed ?? selection else { return }
                    guard model.connectSSH(host) else {
                        problem = InterfaceLanguage.text("Return to an open workspace and finish any pending approval before connecting.")
                        return
                    }
                    draft = ""
                    selection = nil
                    dismissWindow(id: "remote-hosts")
                }.disabled(typed == nil && selection == nil)
                    .help((typed ?? selection).map { InterfaceLanguage.format("Connect to %@", $0.id) } ?? InterfaceLanguage.text("Select an SSH destination"))
            }
        }
        .padding(20).frame(width: 520, height: 478)
        .foregroundStyle(style.ink).background(style.sidebar).surfaceChrome(style)
        .preferredColorScheme(style.isDark ? .dark : .light)
        .task {
            guard !ProcessInfo.processInfo.arguments.contains("--probe-dir") else {
                aliases = SSHHost.aliases(in: "Host staging build-mac")
                return
            }
            aliases = await Task.detached(priority: .utility) {
                let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/config")
                guard let attributes = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      attributes.isRegularFile == true, attributes.isSymbolicLink == false,
                      let handle = try? FileHandle(forReadingFrom: url) else { return [SSHHost]() }
                defer { try? handle.close() }
                guard let bytes = try? handle.read(upToCount: 1_048_577), bytes.count <= 1_048_576,
                      let text = String(data: bytes, encoding: .utf8) else { return [] }
                return SSHHost.aliases(in: text)
            }.value
        }
        .confirmationDialog(InterfaceLanguage.text("Remove saved host?"), isPresented: Binding(get: { removing != nil },
            set: { if !$0 { removing = nil } }), presenting: removing) { host in
                Button(InterfaceLanguage.format("Remove %@", host.id), role: .destructive) {
                    saved = hosts.filter { $0 != host }.map(\.id).joined(separator: "\n")
                    if selection == host { selection = nil }
                }
                Button(InterfaceLanguage.text("Cancel"), role: .cancel) {}
            } message: { _ in Text(InterfaceLanguage.text("Your SSH configuration stays unchanged.")) }
    }

    private func section(_ title: String, entries: [SSHHost], editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(style.uiFont(size: 12, weight: .semibold)).padding(.vertical, 5)
            if entries.isEmpty {
                Text(editable ? InterfaceLanguage.text("No saved hosts yet.") : InterfaceLanguage.text("No additional aliases found. You can enter an alias above."))
                    .foregroundStyle(style.secondary)
            }
            ForEach(entries) { host in
                HStack {
                    Button {
                        draft = ""
                        selection = host
                        problem = nil
                    } label: {
                        Text(verbatim: host.id).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(7).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(host.id)
                        .accessibilityAddTraits(selection == host ? .isSelected : [])
                    if editable { Button(InterfaceLanguage.text("Remove…")) { removing = host }.quietButton(style) }
                }
                .background(selection == host ? style.elevated : .clear, in: .rect(cornerRadius: style.controlRadius))
                .overlay(alignment: .leading) {
                    if selection == host { Rectangle().fill(style.focus).frame(width: 2) }
                }
            }
        }
    }
}
