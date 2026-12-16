import ForeloopCore
import SwiftUI

struct MCPInventoryView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var entries: [MCPInventory.Entry] = []
    @State private var selected: String?
    @State private var query = ""
    @State private var loading = false
    @State private var pending: Request?
    @State private var checking = Set<String>()
    @State private var reports: [String: MCPHealth.Report] = [:]
    @State private var connections: [String: MCPHealthConnection] = [:]
    @State private var feedback: String?

    private enum Action { case check, reconnect, stage }
    private struct Request {
        let server: MCPInventory.Entry
        let project: String
        let action: Action
    }

    private var grouped: [String: [MCPInventory.Entry]] { Dictionary(grouping: entries, by: \.name) }
    private var names: [String] {
        let term = query.trimmingCharacters(in: .whitespaces)
        return grouped.keys.filter { name in
            term.isEmpty || name.localizedStandardContains(term)
                || grouped[name]?.contains { $0.platform.rawValue.localizedStandardContains(term) } == true
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        SheetFrame("MCP Servers", icon: .mcp, onClose: close) {
            WorkspaceIconButton(icon: .refresh, label: "Refresh MCP Server Configurations") { Task { await refresh() } }
                .disabled(loading)
        } side: {
            SheetList("Find servers", query: $query, onSubmit: { selected = names.first }) {
                SheetRow(title: InterfaceLanguage.text("All servers"), icon: .presets, selected: selected == nil) { selected = nil }
                ForEach(names, id: \.self) { name in
                    SheetRow(title: name, detail: summary(of: name), selected: selected == name) { selected = name }
                }
                if names.isEmpty, !loading, !entries.isEmpty {
                    SheetNote("No matching connections").frame(maxWidth: .infinity, alignment: .leading).padding(Gap.inside)
                }
            }
        } content: {
            detail
        } foot: {
            SheetStatus(feedback ?? model.settingsError
                        ?? InterfaceLanguage.format(names.count == 1 ? "%@ server" : "%@ servers", names.count.formatted()), alert: feedback == nil && model.settingsError != nil)
            Toggle(isOn: Binding(get: { model.terminalSettings.codexMCPKeychain == true }, set: model.setCodexMCPKeychain)) {
                Text(verbatim: InterfaceLanguage.text("Use Keychain for new Codex sessions"))
            }
            .fixedSize()
            .disabled(!model.spaces.contains(where: { $0.id == "codex" && $0.resolution.isInstalled }))
        }
        .onChange(of: query) { _, _ in
            if let selected, !names.contains(selected) { self.selected = nil }
        }
        .task { await refresh() }
        .onDisappear {
            let opened = Array(connections.values)
            Task { for connection in opened { await connection.close() } }
        }
        .workspaceModal(isPresented: pending != nil, style: style) {
            if let request = pending {
                ConfirmationSheet(title: title(request), message: explanation(request), confirmTitle: confirm(request),
                                  returnCancels: true, style: style,
                                  onConfirm: { pending = nil; Task { await perform(request) } },
                                  onCancel: { pending = nil })
                    .surfaceChrome(style)
            }
        }
    }

    /// Every server as a card, the way he liked a connector directory (`mobbin-claude-directory-11`).
    private var directory: some View {
        WorkspaceScroll {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Gap.inside), GridItem(.flexible())], spacing: Gap.inside) {
                ForEach(names, id: \.self) { name in
                    Button { InterfaceSounds.shared.press(.tab) { selected = name } } label: {
                        HStack(spacing: Gap.inside) {
                            CapsaGlyph(icon: .mcp, size: style.glyphs.control).foregroundStyle(style.secondary)
                            VStack(alignment: .leading, spacing: Gap.hair) {
                                Text(verbatim: name).font(style.uiFont(.text, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                Text(verbatim: summary(of: name)).font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            CapsaGlyph(icon: .chevronRight, size: style.glyphs.inline).foregroundStyle(style.secondary)
                        }
                        .padding(style.gaps.group)
                        .background { CardFace() }
                    }
                    .buttonStyle(WorkspaceBareStyle()).help(name)
                }
            }
            .padding(style.gaps.group)
        }
    }

    /// Which agents know it, and whether it is off: what tells one row from the next.
    private func summary(of name: String) -> String {
        let servers = grouped[name] ?? []
        var parts = Set(servers.map(\.platform.rawValue)).sorted()
        if servers.allSatisfy(\.disabled) { parts.append(InterfaceLanguage.text("Disabled")) }
        else if servers.contains(where: \.disabled) { parts.append(InterfaceLanguage.text("Partly disabled")) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var detail: some View {
        if let selected, let servers = grouped[selected] {
            SheetPage {
                Text(verbatim: selected).font(style.titleFont(.heading)).lineLimit(2).accessibilityAddTraits(.isHeader)
                ForEach(servers) { server in
                    VStack(alignment: .leading, spacing: Gap.inside) {
                        HStack(spacing: Gap.close) {
                            VStack(alignment: .leading, spacing: Gap.hair) {
                                Text(verbatim: "\(server.platform.rawValue) · \(server.scope)").font(style.uiFont(.text, weight: .medium))
                                SheetNote([server.transport.rawValue, server.host].compactMap { $0 }.joined(separator: " · "))
                            }
                            Spacer(minLength: Gap.close)
                            WorkspaceTag(text: InterfaceLanguage.text(server.disabled ? "Disabled" : "Configured"), lit: !server.disabled)
                        }
                        diagnostics(server)
                        if !server.allowedTools.isEmpty {
                            VStack(alignment: .leading, spacing: Gap.tight) {
                                FieldLabel("Allowed tools in configuration")
                                Text(verbatim: server.allowedTools.joined(separator: ", "))
                                    .font(style.monoFont(.label)).textSelection(.enabled)
                            }
                        }
                        if server.platform == .codex && MCPInventory.isCodexOverrideName(server.name) {
                            HStack(spacing: Gap.inside) {
                                Toggle(isOn: Binding(
                                    get: { !model.isCodexMCPExcluded(server.name) },
                                    set: { model.setCodexMCPExcluded(server.name, excluded: !$0) })) {
                                        Text(verbatim: InterfaceLanguage.text("Allow in new Codex sessions"))
                                    }
                                    .disabled(server.disabled)
                                Spacer(minLength: 0)
                                if servers.filter({ $0.platform == .codex }).count == 1,
                                   let plan = model.mcpLoginPlan(for: server) {
                                    WorkspaceButton("Review Sign-In…") { model.queueMCPLogin(plan) }
                                }
                            }
                        }
                    }
                    .padding(style.gaps.group)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { CardFace() }
                }
            }
        } else if !names.isEmpty {
            directory
        } else if loading {
            WorkspaceProgress(label: "Reading MCP server configurations")
        } else {
            WorkspaceEmpty(icon: .mcp, title: "MCP Servers", message: "No MCP servers found in supported local configurations.") { EmptyView() }
        }
    }

    private func useClaude(_ server: MCPInventory.Entry) -> Bool {
        server.platform == .claude && MCPInventory.isCodexOverrideName(server.name)
            && entries.filter { $0.platform == .claude && $0.name == server.name }.count == 1
            && model.spaces.first(where: { $0.id == "claude" })?.resolution.binaryPath != nil
    }

    private func claudePane(_ server: MCPInventory.Entry) -> TerminalPane? {
        guard useClaude(server), server.name.lowercased() != "all",
              let runtime = model.spaces.first(where: { $0.id == "claude" }),
              let pane = runtime.activePane, pane.runsAgent, !runtime.turnPanes.contains(pane.id),
              URL(fileURLWithPath: pane.directory).resolvingSymlinksInPath().path
                == URL(fileURLWithPath: model.activeProjectPath).resolvingSymlinksInPath().path else { return nil }
        return pane
    }

    @ViewBuilder private func diagnostics(_ server: MCPInventory.Entry) -> some View {
        let viaClaude = useClaude(server)
        let canCheck = viaClaude || server.diagnosticEndpoint != nil
        if !server.disabled && canCheck {
            VStack(alignment: .leading, spacing: Gap.close) {
                if let report = reports[server.id] {
                    Text(verbatim: InterfaceLanguage.text(report.status.rawValue) + " · " + report.at.formatted(date: .omitted, time: .shortened))
                        .font(style.uiFont(.text, weight: .medium))
                }
                HStack(spacing: Gap.close) {
                    WorkspaceButton(checking.contains(server.id) ? "Checking…" : "Check Health…") { review(.check, server) }
                        .accessibilityIdentifier("mcp.check." + server.id)
                    if !viaClaude, connections[server.id] != nil {
                        WorkspaceButton("Reconnect…") { review(.reconnect, server) }
                    } else if viaClaude, claudePane(server) != nil {
                        WorkspaceButton("Reconnect in Claude…") { review(.stage, server) }
                    }
                    if let report = reports[server.id] {
                        WorkspaceButton("Copy Redacted Log") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(report.redactedLog, forType: .string)
                            feedback = "Diagnostic log copied."
                        }
                    }
                }
                .controls(about: server.platform.rawValue)
                .disabled(checking.contains(server.id))
                SheetNote(viaClaude ? "Checked by Claude Code using its server approval settings."
                              : "Anonymous MCP diagnostic session. Provider credentials stay with the provider.")
                if viaClaude && claudePane(server) == nil {
                    SheetNote("Reconnect is available in an idle Claude Space for this project.")
                }
            }
        } else if !server.disabled {
            SheetNote(InterfaceLanguage.format("Live diagnostics unavailable for this registration. Manage it in %@.", server.platform.rawValue))
        }
    }

    private func review(_ action: Action, _ server: MCPInventory.Entry) {
        pending = Request(server: server, project: model.activeProjectPath, action: action)
    }

    private func title(_ request: Request) -> String {
        InterfaceLanguage.format(request.action == .check ? "Check %@" : "Reconnect %@", request.server.name)
    }

    private func confirm(_ request: Request) -> String {
        switch request.action {
        case .stage: "Stage in Claude"
        case .check: "Check Health"
        case .reconnect: "Reconnect"
        }
    }

    private func explanation(_ request: Request) -> String {
        let server = request.server
        if request.action == .stage {
            return "Add /mcp reconnect \(server.name) to the current Claude input. Review the input and press Return to restart this server in that Space."
        }
        if useClaude(server) {
            return "Run claude mcp get \(server.name) in \(request.project). Claude may start this configured server or use its saved sign-in to check the connection."
        }
        let endpoint = server.diagnosticEndpoint?.absoluteString ?? ""
        let action = request.action == .reconnect ? "Close the current diagnostic session and open a new connection" : "Check the connection"
        return "\(action) to \(endpoint). Foreloop sends MCP protocol messages without credentials. This session belongs to the MCP Servers window."
    }

    private func perform(_ request: Request) async {
        let server = request.server
        guard !checking.contains(server.id) else { return }
        checking.insert(server.id)
        defer { checking.remove(server.id) }
        feedback = nil
        let current = await model.readMCPInventory(for: model.projects.entry(at: request.project))
        guard model.workspaceSheet == .mcpInventory, model.activeProjectPath == request.project,
              current.contains(server), !server.disabled,
              current.filter({ $0.name == server.name && $0.platform == server.platform }).count
                == entries.filter({ $0.name == server.name && $0.platform == server.platform }).count else {
            feedback = "Server configuration changed. Refresh and review it again."
            return
        }
        if request.action == .stage {
            guard let pane = claudePane(server), pane.state.paste(text: "/mcp reconnect " + server.name) else {
                feedback = "An idle Claude session in this project is required."
                return
            }
            model.workspaceSheet = nil
            model.selectSpace(id: "claude")
            return
        }
        if useClaude(server), let binary = model.spaces.first(where: { $0.id == "claude" })?.resolution.binaryPath {
            reports[server.id] = await MCPHealth.claude(binary: binary, name: server.name, project: URL(fileURLWithPath: request.project))
        } else if let endpoint = server.diagnosticEndpoint,
                  let connection = connections[server.id] ?? MCPHealthConnection(endpoint: endpoint) {
            connections[server.id] = connection
            reports[server.id] = await connection.check(reconnect: request.action == .reconnect)
        }
    }

    private func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let project = model.projects.entry(at: model.activeProjectPath)
        let current = await model.readMCPInventory(for: project)
        for old in entries where !current.contains(old) {
            reports[old.id] = nil
            if let connection = connections.removeValue(forKey: old.id) { await connection.close() }
        }
        entries = current
        if let selected, !names.contains(selected) { self.selected = nil }
    }

    private func close() { model.closeSheet() }
}
