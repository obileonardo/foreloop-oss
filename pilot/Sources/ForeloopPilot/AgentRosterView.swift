import ForeloopCore
import SwiftUI

struct AgentRosterView: View {
    @State private var filter = ""
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var draft = AgentProfile()
    @State private var selected: UUID?
    @State private var contextPaths = ""
    @State private var writeFolders = ""
    @State private var budget = ""
    @State private var showArchived = false
    @State private var error: String?
    @State private var starter: AgentProfile?
    @State private var showModels = false
    @State private var showPolicy = false
    @State private var seats: [WorkMethodProject.Seat] = []

    private var profiles: [AgentProfile] {
        model.agentRoster.profiles.filter {
            (showArchived || $0.archivedAt == nil) && (filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter)
                || $0.role.localizedCaseInsensitiveContains(filter) || $0.platformID.localizedCaseInsensitiveContains(filter))
        }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var source: AgentProfile? { model.agentRoster.profiles.first { $0.id == selected } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SurfaceTitle(InterfaceLanguage.text("Agents"), style: style, icon: .agents)
                Spacer()
                if !seats.isEmpty {
                    Menu(InterfaceLanguage.text("Templates")) {
                        ForEach(seats) { seat in Button(seat.name) { load(seat.draft, existing: false) } }
                    }.fixedSize()
                }
                Button(InterfaceLanguage.text("New Agent")) {
                    filter = ""
                    load(nil)
                    InterfaceSounds.shared.play(.newAgent)
                }.accessibilityIdentifier("agent.new")
            }
            .padding(.horizontal, 16).frame(height: style.pageHeaderHeight)
            rule
            HStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack {
                        instrumentLabel(InterfaceLanguage.text("Saved agents"), style: style)
                        Spacer(minLength: 4)
                        Text(profiles.count.formatted()).font(style.monoFont(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 14)
                    TextField(InterfaceLanguage.text("Find an agent"), text: $filter)
                        .workspaceField(style).padding(.horizontal, 12)
                    rule
                    ScrollView {
                        if profiles.isEmpty && !filter.isEmpty {
                            Text(InterfaceLanguage.text("No matching agents")).foregroundStyle(style.secondary).padding(12)
                        } else if profiles.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                AgentPortrait(portrait: draft.displayedPortrait, style: style, size: 48)
                                Text(verbatim: draft.name.isEmpty ? InterfaceLanguage.text("New Agent") : draft.name)
                                    .font(style.uiFont(size: 16, weight: .semibold)).lineLimit(2)
                                Text(InterfaceLanguage.text("Save an agent to reuse its role and instructions across projects."))
                                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(15)
                        } else {
                            LazyVStack(spacing: 2) { ForEach(profiles, content: row) }
                                .padding(.horizontal, 10)
                        }
                    }
                    Toggle(InterfaceLanguage.text("Show archived"), isOn: $showArchived)
                        .font(style.uiFont(size: 11.5)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
                }
                .padding(.vertical, 12).frame(width: 222)
                Rectangle().fill(style.border).frame(width: 1)
                GeometryReader { geometry in profileSheet(geometry.size) }
                    .background(style.pageGround)
            }
            rule
            HStack(spacing: 9) {
                Button(InterfaceLanguage.text(showPolicy ? "Profile" : "Context and permissions")) {
                    showPolicy.toggle()
                    InterfaceSounds.shared.play(showPolicy ? .agentPolicy : .profile)
                }
                .accessibilityIdentifier("agent.policy")
                if let error = error ?? model.agentError {
                    Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert).lineLimit(2)
                }
                Spacer()
                if let source {
                    Button(InterfaceLanguage.text(source.archivedAt == nil ? "Archive" : "Restore")) {
                        model.setAgentArchived(source.id, archived: source.archivedAt == nil)
                        InterfaceSounds.shared.play(source.archivedAt == nil ? .archive : .restore)
                        if source.archivedAt == nil { load(nil) }
                    }
                    Button(InterfaceLanguage.text("Duplicate")) { duplicate(source.id) }
                }
                AgentActionButton(title: InterfaceLanguage.text("Save Agent"), kind: .primary, style: style, action: save)
                    .accessibilityIdentifier("agent.save")
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 16).frame(height: 46)
        }
        .foregroundStyle(style.ink).background(style.pageRail)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            load(profiles.first)
            let templates = model.workMethodTemplates
            seats = (try? await Task.detached { try WorkMethodProject.seats(in: templates) }.value) ?? []
        }
        .onExitCommand(perform: close)
    }

    private func profileSheet(_ size: CGSize) -> some View {
        let compact = size.height < 553 || size.width < 883
        let inset: CGFloat = compact ? 16 : 30
        return ScrollView {
            VStack(alignment: .leading, spacing: compact ? 11 : 18) {
                if showPolicy {
                    HStack(spacing: compact ? 17 : 36) {
                        PortraitIdentity(agent: draft, style: style, compact: compact, animated: model.workspaceSheet == .agents)
                        Rectangle().fill(style.rim).frame(width: 1)
                        VStack(alignment: .leading, spacing: compact ? 10 : 18) {
                            editor("Extra context files", text: $contextPaths, height: compact ? 46 : 80)
                            editor("Writable project folders", text: $writeFolders, height: compact ? 46 : 80)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    PortraitEditor(agent: $draft, style: style, compact: compact, animated: model.workspaceSheet == .agents)
                }
                rule
                if showPolicy {
                    policy(compact: compact)
                } else {
                    if selected == nil { starters }
                    identityFields
                    editor("Instructions", text: $draft.instructions, height: max(86, min(212,
                        size.height - (compact ? 344 : 475) - (selected == nil ? 60 : 0))))
                }
            }
            .frame(maxWidth: 940, alignment: .leading)
            .padding(inset)
            .frame(maxWidth: .infinity)
        }
        .id(showPolicy)
    }

    private var identityFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    instrumentLabel(InterfaceLanguage.text("Agent name"), style: style)
                    TextField(InterfaceLanguage.text("Agent name"), text: $draft.name)
                        .workspaceField(style).accessibilityIdentifier("agent.name")
                }
                VStack(alignment: .leading, spacing: 5) {
                    instrumentLabel(InterfaceLanguage.text("Role"), style: style)
                    TextField(InterfaceLanguage.text("Role"), text: $draft.role).workspaceField(style)
                }
            }
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    instrumentLabel(InterfaceLanguage.text("Platform"), style: style)
                    WorkspaceMenuPicker(label: InterfaceLanguage.text("Platform"), selection: Binding(
                        get: { draft.platformID },
                        set: { if draft.platformID != $0 { draft.platformID = $0; draft.model = ""; showModels = false } }
                    ),
                                        options: model.spaces.filter { $0.id != "shell" }.map {
                                            .init(value: $0.id, title: $0.definition.name)
                                        }, style: style, showsLabel: false, fillWidth: true)
                }
                VStack(alignment: .leading, spacing: 5) {
                    instrumentLabel(InterfaceLanguage.text("Default model"), style: style)
                    HStack(spacing: 6) {
                        AgentModelPicker(platform: draft.platformID,
                                         binary: model.spaces.first { $0.id == draft.platformID }?.resolution.binaryPath,
                                         profiles: model.agentRoster.profiles, value: $draft.model, style: style)
                            .id(draft.platformID)
                        Button(InterfaceLanguage.text(showModels ? "Hide models" : "Saved models")) {
                            showModels.toggle()
                            InterfaceSounds.shared.play(showModels ? .modelList : .fold)
                        }
                        .quietButton(style).fixedSize().accessibilityIdentifier("agent.models")
                    }
                }
            }
            if showModels {
                SavedModelsView(profiles: profiles, platform: draft.platformID,
                                provider: model.spaces.first { $0.id == draft.platformID }?.definition.name ?? draft.platformID,
                                current: draft.model, style: style) {
                    draft.model = $0
                    showModels = false
                }
                .id(draft.platformID)
            }
        }
    }

    private func policy(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 16) {
            instrumentLabel(InterfaceLanguage.text("Run policy"), style: style)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: compact ? 9 : 15) {
                Toggle(InterfaceLanguage.text("Allow shell commands"), isOn: $draft.permissions.shell)
                Toggle(InterfaceLanguage.text("Allow network"), isOn: $draft.permissions.network)
                Toggle(InterfaceLanguage.text("Allow computer use"), isOn: $draft.permissions.computerUse)
                Toggle(InterfaceLanguage.text("Allow local commits"), isOn: $draft.permissions.commit)
                Toggle(InterfaceLanguage.text("Allow approved pushes"), isOn: $draft.permissions.push)
            }
            rule
            HStack(spacing: 12) {
                instrumentLabel(InterfaceLanguage.text("Budget percent"), style: style)
                TextField(InterfaceLanguage.text("Budget percent"), text: $budget).workspaceField(style)
                    .frame(width: 150)
                if !budget.isEmpty {
                    Text(InterfaceLanguage.text("Managed runs pause for approval when the provider cannot measure this agent’s share."))
                        .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                }
            }
        }
    }

    private func row(_ agent: AgentProfile) -> some View {
        let active = selected == agent.id
        return Button { if selected != agent.id { load(agent); InterfaceSounds.shared.play(.profile) } } label: {
            HStack(spacing: 10) {
                AgentPortrait(portrait: active ? draft.displayedPortrait : agent.displayedPortrait, style: style, size: 41)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: agent.name).font(style.uiFont(size: 13.5, weight: .semibold))
                        .foregroundStyle(active ? style.collaborationInk : style.ink).lineLimit(1)
                    Text(agent.archivedAt != nil ? InterfaceLanguage.text("Archived") : (agent.role.isEmpty ? agent.platformID.capitalized : agent.role))
                        .font(style.uiFont(size: 12)).foregroundStyle(active ? style.collaborationInk : style.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7).padding(.horizontal, 8)
            .background(active ? style.collaborationFill : .clear, in: .rect(cornerRadius: style.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func editor(_ label: String, text: Binding<String>, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            instrumentLabel(InterfaceLanguage.text(label), style: style)
            TextEditor(text: text)
                .font(style.monoFont(size: 13)).lineSpacing(3).scrollContentBackground(.hidden)
                .padding(9).frame(height: height)
                .background(style.elevated, in: .rect(cornerRadius: style.controlRadius))
                .overlay { RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.collaborationFill.opacity(0.55)) }
                .accessibilityLabel(InterfaceLanguage.text(label))
        }
    }

    private var starters: some View {
        HStack(spacing: 8) {
            ForEach(AgentProfile.Avatar.allCases) { preset in
                let role = switch preset {
                case .terminal: InterfaceLanguage.text("Builder")
                case .review: InterfaceLanguage.text("Reviewer")
                case .research: InterfaceLanguage.text("Researcher")
                case .release: InterfaceLanguage.text("Release manager")
                }
                var template: AgentProfile {
                    var value = AgentProfile()
                    value.avatar = preset
                    value.role = role
                    value.instructions = InterfaceLanguage.text(starterInstructions(preset))
                    return value
                }
                Button {
                    draft.avatar = preset
                    starter = template
                    draft.role = role
                    draft.instructions = template.instructions
                    InterfaceSounds.shared.play(.starter)
                } label: {
                    HStack(spacing: 6) {
                        AgentPortrait(portrait: template.displayedPortrait, style: style, size: 30)
                        Text(role).lineLimit(2).font(style.uiFont(size: 12, weight: .medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .padding(.horizontal, 4)
                    .background(style.collaborationFill.opacity(starter?.avatar == preset ? 0.16 : 0.035))
                    .overlay { RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(starter?.avatar == preset ? style.collaborationFill : style.rim) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).surfaceFocusRing(style)
                .accessibilityIdentifier("agent.starter." + preset.rawValue)
            }
        }
        .disabled((!draft.role.isEmpty || !draft.instructions.isEmpty) && (draft.role != starter?.role || draft.instructions != starter?.instructions))
    }

    private func starterInstructions(_ preset: AgentProfile.Avatar) -> String {
        switch preset {
        case .terminal: "Implement the requested change and report what you tested."
        case .review: "Review changes for bugs and missing tests. Cite files and lines."
        case .research: "Compare the evidence, cite sources and flag open questions."
        case .release: "Check release readiness and report blockers before publishing."
        }
    }

    private func load(_ profile: AgentProfile?, existing: Bool = true) {
        showModels = false
        showPolicy = false
        starter = nil
        selected = existing ? profile?.id : nil
        draft = profile ?? AgentProfile()
        contextPaths = draft.contextFiles.joined(separator: "\n")
        writeFolders = draft.permissions.writeFolders.joined(separator: "\n")
        budget = draft.budgetPercent.map(String.init) ?? ""
        error = nil
    }

    private func save() {
        let value = budget.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty && Int(value) == nil {
            error = "Use a whole budget percentage."
            return
        }
        let context = contextPaths.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let folders = writeFolders.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        var candidate = draft
        candidate.contextFiles = context.filter { !$0.isEmpty }
        candidate.permissions.writeFolders = folders.filter { !$0.isEmpty }
        candidate.budgetPercent = Int(value)
        do { if let agent = try model.saveAgent(candidate) { load(agent); filter = ""; InterfaceSounds.shared.play(.saved) } }
        catch { self.error = error.localizedDescription }
    }

    private func duplicate(_ id: UUID) {
        do { if let agent = try model.duplicateAgent(id) { load(agent); InterfaceSounds.shared.play(.duplicate) } }
        catch { self.error = error.localizedDescription }
    }

    private func close() { if model.workspaceSheet == .agents { model.workspaceSheet = nil } }
    private var rule: some View { SurfaceRule(style: style) }
}

private struct AgentModelPicker: View {
    let platform: String
    let binary: String?
    let profiles: [AgentProfile]
    @Binding var value: String
    let style: WorkspaceStyle
    @State private var models = [ProviderModel]()
    @State private var refresh = 0
    @State private var loading = false
    @State private var custom = false

    private var choices: [WorkspaceMenuPicker<String>.Option] {
        var items = [WorkspaceMenuPicker<String>.Option(value: "", title: InterfaceLanguage.text("Provider default"))]
        for model in models {
            let title = model.name == model.id ? model.id : model.name + " · " + model.id
            items.append(.init(value: model.id, title: title))
        }
        for id in [value] + SavedModel.list(profiles, platform: platform, matching: "").map(\.name)
            where !items.contains(where: { $0.value == id }) {
            items.append(.init(value: id, title: id))
        }
        items.append(.init(value: "\0", title: InterfaceLanguage.text("Enter model ID…")))
        return items
    }

    var body: some View {
        HStack(spacing: 5) {
            if custom || ChannelProvider(rawValue: platform) == nil {
                TextField(InterfaceLanguage.text("Default model"), text: $value).workspaceField(style)
                    .onSubmit { custom = false }
                if custom {
                    Button(InterfaceLanguage.text("Done")) { custom = false }.quietButton(style)
                }
            } else {
                WorkspaceMenuPicker(label: InterfaceLanguage.text("Default model"), selection: Binding(
                    get: { value }, set: { if $0 == "\0" { custom = true } else { value = $0 } }
                ), options: choices, style: style, showsLabel: false, fillWidth: true)
                    .accessibilityIdentifier("agent.provider-model")
                if loading {
                    ProgressView().controlSize(.small).accessibilityLabel(InterfaceLanguage.text("Loading models"))
                } else {
                    WorkspaceIconButton(icon: .refresh, label: InterfaceLanguage.text("Refresh models"), style: style,
                                        size: 24, action: { refresh += 1 })
                        .help(InterfaceLanguage.text(models.isEmpty ? "Model list unavailable. Choose a saved model or enter its ID." : "Refresh models"))
                }
            }
        }
        .task(id: "\(binary ?? ""):\(refresh)") {
            models = []
            loading = false
            guard let provider = ChannelProvider(rawValue: platform), let binary,
                  !ProcessInfo.processInfo.arguments.contains("--probe-dir") else { return }
            loading = true
            let job = Task.detached(priority: .utility) { ProviderDiscovery.load(provider, binary: binary) }
            let rows = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            guard !Task.isCancelled else { return }
            models = rows
            loading = false
        }
    }
}
