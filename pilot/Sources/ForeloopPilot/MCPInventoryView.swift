import ForeloopCore
import SwiftUI

struct MCPInventoryView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var entries: [MCPInventory.Entry] = []
    @State private var selected: String?
    @State private var browsing = false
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
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SurfaceTitle("MCP Servers", style: style, icon: .mcp)
                Spacer()
                Button(InterfaceLanguage.text(browsing ? "Details" : "Directory")) { browsing.toggle() }
                    .quietButton(style)
                WorkspaceIconButton(icon: .refresh, label: "Refresh MCP Server Configurations", style: style, size: 27) {
                    Task { await refresh() }
                }
                .disabled(loading)
                WorkspaceIconButton(icon: .close, label: "Close MCP Servers", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            if browsing {
                directory
            } else {
                serverList
            }
            rule
            HStack {
                Text(feedback ?? model.settingsError ?? "\(names.count) \(names.count == 1 ? "server" : "servers")")
                    .font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                Spacer()
                Toggle("Use Keychain for new Codex sessions", isOn: Binding(
                    get: { model.terminalSettings.codexMCPKeychain == true }, set: model.setCodexMCPKeychain))
                    .font(style.uiFont(size: 11.5))
                    .disabled(!model.spaces.contains(where: { $0.id == "codex" && $0.resolution.isInstalled }))
            }
            .padding(.horizontal, 16).frame(height: 40)
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: 780, height: 486)
        .task { await refresh() }
        .onExitCommand(perform: close)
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

    private var serverList: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                TextField(InterfaceLanguage.text("Find servers"), text: $query).workspaceField(style).padding(.horizontal, 10)
                    .onSubmit { selected = names.first }
                ScrollView {
                    LazyVStack(spacing: 2) { ForEach(names, id: \.self, content: row) }
                        .padding(.horizontal, 10)
                }
            }
            .padding(.vertical, 12).frame(width: 242)
            Rectangle().fill(style.border).frame(width: 1)
            detail
        }
        .onChange(of: query) { _, _ in
            if !names.contains(selected ?? "") { selected = names.first }
        }
    }

    private var directory: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField(InterfaceLanguage.text("Find servers"), text: $query).workspaceField(style)
            if names.isEmpty {
                Text(InterfaceLanguage.text(loading ? "Reading MCP server configurations" : "No matching connections"))
                    .foregroundStyle(style.secondary)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(names, id: \.self) { name in
                        let servers = grouped[name] ?? []
                        Button {
                            selected = name
                            browsing = false
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    CapsaGlyph(icon: .mcp, style: style.look.icons, size: 17)
                                    Spacer()
                                    let label = servers.allSatisfy(\.disabled) ? "Disabled"
                                        : (servers.contains(where: \.disabled) ? "Partly disabled" : "Configured")
                                    instrumentLabel(InterfaceLanguage.text(label), style: style)
                                }
                                Text(verbatim: name).font(style.uiFont(size: 14, weight: .semibold))
                                    .lineLimit(1).truncationMode(.middle)
                                Text(verbatim: Set(servers.map(\.platform.rawValue)).sorted().joined(separator: " · "))
                                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary).lineLimit(1)
                                rule
                                HStack {
                                    Text(InterfaceLanguage.text("Details")).font(style.uiFont(size: 12, weight: .medium))
                                    Spacer()
                                    CapsaGlyph(icon: .chevron, style: style.look.icons, size: 12).rotationEffect(.degrees(-90))
                                }
                            }
                            .padding(14).background(style.terminal).overlay(Rectangle().strokeBorder(style.border))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).surfaceFocusRing(style).help(name)
                    }
                }
                .padding(3)
            }
        }
        .padding(16)
        .onChange(of: query) { _, _ in
            if !names.contains(selected ?? "") { selected = names.first }
        }
    }

    private func row(_ name: String) -> some View {
        Button { selected = name } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(style.uiFont(size: 12, weight: .semibold)).lineLimit(1)
                let platforms = Set(grouped[name]?.map(\.platform.rawValue) ?? []).sorted()
                Text(platforms.joined(separator: " · "))
                    .font(style.uiFont(size: 11)).foregroundStyle(style.secondary).lineLimit(1)
            }
            .padding(.vertical, 7).padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected == name ? style.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: style.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityAddTraits(selected == name ? .isSelected : [])
    }

    @ViewBuilder private var detail: some View {
        if let selected, let servers = grouped[selected] {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(selected).font(style.uiFont(size: 17, weight: .semibold)).lineLimit(2)
                    ForEach(servers) { server in
                        rule
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(server.platform.rawValue) · \(server.scope)")
                                .font(style.uiFont(size: 12, weight: .semibold))
                            Spacer()
                            Text(server.disabled ? "Disabled" : "Configured")
                                .font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                        }
                        Text([server.transport.rawValue, server.host].compactMap { $0 }.joined(separator: " · "))
                            .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                        diagnostics(server)
                        if !server.allowedTools.isEmpty {
                            instrumentLabel("Allowed tools in configuration", style: style)
                            Text(server.allowedTools.joined(separator: ", "))
                                .font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                        }
                        if server.platform == .codex && MCPInventory.isCodexOverrideName(server.name) {
                            HStack {
                                Toggle("Allow in new Codex sessions", isOn: Binding(
                                    get: { !model.isCodexMCPExcluded(server.name) },
                                    set: { model.setCodexMCPExcluded(server.name, excluded: !$0) }))
                                    .disabled(server.disabled)
                                Spacer()
                                if servers.filter({ $0.platform == .codex }).count == 1,
                                   let plan = model.mcpLoginPlan(for: server) {
                                    Button("Review Sign-In…") { model.queueMCPLogin(plan) }
                                }
                            }
                            .font(style.uiFont(size: 11.5))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .background(style.terminal)
        } else if loading {
            ProgressView().controlSize(.small).accessibilityLabel("Reading MCP server configurations")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text("No MCP servers found in supported local configurations.")
                .font(style.uiFont(size: 12.5)).foregroundStyle(style.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            VStack(alignment: .leading, spacing: 6) {
                if let report = reports[server.id] {
                    Text("\(report.status.rawValue) · \(report.at.formatted(date: .omitted, time: .shortened))")
                        .font(style.uiFont(size: 12, weight: .semibold))
                }
                Text(viaClaude ? "Checked by Claude Code using its server approval settings."
                               : "Anonymous MCP diagnostic session. Provider credentials stay with the provider.")
                    .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                HStack {
                    Button(checking.contains(server.id) ? "Checking…" : "Check Health…") { review(.check, server) }
                        .accessibilityIdentifier("mcp.check." + server.id)
                    if !viaClaude, connections[server.id] != nil {
                        Button("Reconnect…") { review(.reconnect, server) }
                    } else if viaClaude, claudePane(server) != nil {
                        Button("Reconnect in Claude…") { review(.stage, server) }
                    }
                    if let report = reports[server.id] {
                        Button("Copy Redacted Log") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(report.redactedLog, forType: .string)
                            feedback = "Diagnostic log copied."
                        }
                    }
                }
                .font(style.uiFont(size: 11.5)).disabled(checking.contains(server.id))
                if viaClaude && claudePane(server) == nil {
                    Text("Reconnect is available in an idle Claude Space for this project.")
                        .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                }
            }
        } else if !server.disabled {
            Text("Live diagnostics unavailable for this registration. Manage it in \(server.platform.rawValue).")
                .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
        }
    }

    private func review(_ action: Action, _ server: MCPInventory.Entry) {
        pending = Request(server: server, project: model.activeProjectPath, action: action)
    }

    private func title(_ request: Request) -> String {
        request.action == .check ? "Check \(request.server.name)" : "Reconnect \(request.server.name)"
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
        if !names.contains(selected ?? "") { selected = names.first }
    }

    private func close() { model.workspaceSheet = nil }
    private var rule: some View { SurfaceRule(style: style) }
}
