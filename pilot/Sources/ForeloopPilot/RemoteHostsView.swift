import ForeloopCore
import SwiftUI

struct RemoteHostsView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @AppStorage("ssh.savedHosts", store: BuildVariant.preferences) private var saved = ""
    @State private var draft = ""
    @State private var aliases: [SSHHost] = []
    @State private var selection: SSHHost?
    @State private var problem: String?
    private var hosts: [SSHHost] { saved.split(separator: "\n").compactMap { SSHHost(String($0)) } }
    private var typed: SSHHost? { SSHHost(draft) }

    var body: some View {
        SheetFrame("Remote Hosts", icon: .terminal, width: \.form, height: SheetHeight.tall, onClose: model.closeSheet) {
            SheetPage {
                SheetNote("Open a new Shell tab with the Mac’s SSH client. Sign in and verify host keys in the terminal.")
                VStack(alignment: .leading, spacing: Gap.close) {
                    HStack(spacing: Gap.close) {
                        WorkspaceField("Alias or user@host:port", text: $draft)
                            .onChange(of: draft) { _, next in if !next.isEmpty { selection = nil } }
                        WorkspaceButton("Save") {
                            guard let host = typed, !hosts.contains(host) else { return }
                            saved = (hosts + [host]).map(\.id).joined(separator: "\n")
                            draft = ""
                            selection = host
                        }.disabled(typed == nil || hosts.contains { $0 == typed })
                    }
                    if !draft.isEmpty && typed == nil {
                        SheetNote("Use a host name, SSH alias or [IPv6] with an optional user and port.")
                    }
                }
                section("Saved on This Mac", entries: hosts, editable: true)
                section("From ~/.ssh/config", entries: aliases.filter { !hosts.contains($0) }, editable: false)
            }
        } foot: {
            SheetStatus(problem, alert: true)
            WorkspaceButton("Cancel", action: model.closeSheet).keyboardShortcut(.cancelAction)
            WorkspaceButton("Connect in New Tab", role: .primary) {
                guard let host = typed ?? selection else { return }
                if !model.connectSSH(host) { problem = "Return to an open workspace and finish any pending approval before connecting." }
            }.disabled(typed == nil && selection == nil)
                .help((typed ?? selection).map { InterfaceLanguage.format("Connect to %@", $0.id) } ?? InterfaceLanguage.text("Select an SSH destination"))
        }
        .task {
            guard !ProcessInfo.processInfo.arguments.contains("--probe-dir") else {
                aliases = SSHHost.aliases(in: "Host staging build-mac")
                return
            }
            aliases = await Task.detached(priority: .utility) {
                SSHHost.aliases(inFile: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/config"))
            }.value
        }
    }

    private func remove(_ host: SSHHost) {
        model.ask(WorkspaceConfirmation(title: "Remove saved host?", message: InterfaceLanguage.text("Your SSH configuration stays unchanged."),
                                        confirmTitle: InterfaceLanguage.format("Remove %@", host.id), confirm: {
            saved = hosts.filter { $0 != host }.map(\.id).joined(separator: "\n")
            if selection == host { selection = nil }
        }))
    }

    private func section(_ title: String, entries: [SSHHost], editable: Bool) -> some View {
        SheetSection(title) {
            if entries.isEmpty {
                SheetNote(editable ? "No saved hosts yet." : "No additional aliases found. You can enter an alias above.")
            } else {
                VStack(spacing: 0) {
                    ForEach(entries) { host in
                        HStack(spacing: Gap.tight) {
                            SheetRow(title: host.id, selected: selection == host) {
                                draft = ""
                                selection = host
                                problem = nil
                            }
                            if editable {
                                WorkspaceButton("Remove…", role: .quiet, size: .small) { remove(host) }.controls(about: host.id).padding(.trailing, Gap.close)
                            }
                        }
                    }
                }
                .background { CardFace(list: true) }
            }
        }
    }
}
