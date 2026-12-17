import ForeloopCore
import SwiftUI

struct ProjectHandoffView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @Environment(\.severanceModalExpanded) private var expanded
    @State private var targetID = ""
    @State private var paths: String
    @State private var notes = ""
    @State private var includePullRequest = false
    @State private var addedOutput = false
    @State private var prepared: ProjectHandoff?
    @State private var previewRules = ""
    @State private var preparing = false
    @State private var error: String?

    init(model: PilotModel, project: RegisteredProject, style: WorkspaceStyle) {
        self.model = model
        self.project = project
        self.style = style
        let draft = model.handoffDraft
        _paths = State(initialValue: (draft?.files ?? project.contextFiles ?? ProjectHandoff.defaultContext).joined(separator: "\n"))
        _notes = State(initialValue: draft?.notes ?? "")
    }

    private var destinations: [SpaceRuntime] {
        model.spaces.filter { $0.id != "shell" && $0.resolution.isInstalled }
    }

    private var target: SpaceRuntime? { destinations.first { $0.id == targetID } }
    private var freshTab: Bool { targetID == model.activeSpaceID && model.handoffDraft == nil }
    private var sourcePane: TerminalPane? {
        guard model.handoffDraft == nil, let pane = model.activeSpace.activePane,
              pane.runsAgent, pane.directory == project.path,
              (pane.state.workingDirectory ?? pane.directory) == project.path else { return nil }
        return pane
    }

    var body: some View {
        SheetFrame(InterfaceLanguage.format("Move %@", project.name), icon: .workflow, height: expanded ? 620 : SheetHeight.tall, onClose: { model.closeSheet() }) {
            WorkspacePicker(label: "Destination", selection: $targetID, options: destinations.isEmpty
                ? [.init(value: "", title: InterfaceLanguage.text("No installed target Spaces"))]
                : destinations.map { space in
                    let fresh = space.id == model.activeSpaceID && model.handoffDraft == nil
                    return .init(value: space.id, title: space.definition.name + (fresh ? " · " + InterfaceLanguage.text("New Tab") : ""))
                })
                .fixedSize()
        } content: {
            HStack(spacing: 0) {
                SheetPage {
                    if !destinations.isEmpty { headroom }
                    SheetSection("Context files") {
                        WorkspaceEditor("Context files, one project-relative path per line", text: $paths, code: true).frame(height: 96)
                    }
                    SheetSection("Handoff notes") {
                        WorkspaceEditor("What should the next agent know?", prompt: "What should the next agent know?", text: $notes).frame(height: 96)
                        if let pane = sourcePane {
                            WorkspaceButton("Add Recent Output") {
                                let excerpt = SessionSummaryOffer.excerpt(for: pane)
                                guard !excerpt.isEmpty else { error = "No terminal output available."; return }
                                notes += (notes.isEmpty ? "" : "\n\n") + "Recent terminal output (reference only)\n" + excerpt
                                addedOutput = true
                                error = nil
                            }
                            .disabled(addedOutput)
                            .workspaceHelp("Append the current terminal excerpt to the notes for editing before preview.")
                        }
                    }
                    Toggle(isOn: $includePullRequest) { Text(verbatim: InterfaceLanguage.text("Include GitHub PR")) }
                        .workspaceHelp("Look up open pull requests for this branch on GitHub when you preview.")
                }
                .frame(width: 280)
                WorkspaceRule(.frame, vertical: true)
                Group {
                    if let prepared {
                        SheetText(text: prepared.markdown)
                    } else if preparing {
                        WorkspaceProgress(label: "Preparing context…")
                    } else {
                        WorkspaceEmpty(icon: .workflow, title: "Preview Handoff",
                                       message: freshTab ? "Review the handoff before opening a new tab. Your current session stays open."
                                           : "Preview the context before opening the target Space.") { EmptyView() }
                            .padding(style.gaps.group)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } foot: {
            SheetStatus(error ?? model.handoffError ?? prepared.map { packet in
                InterfaceLanguage.format("%@ files", packet.sources.count.formatted()) + " · ≈ "
                    + InterfaceLanguage.format("%@ tokens", ((packet.markdown.utf8.count + 3) / 4).formatted())
                    + (packet.omitted.isEmpty ? "" : " · " + InterfaceLanguage.format("%@ omitted", packet.omitted.count.formatted()))
            }, alert: error != nil || model.handoffError != nil)
            WorkspaceButton("Preview Handoff", role: prepared == nil ? .primary : .secondary, action: prepare)
                .accessibilityIdentifier("handoff.preview")
                .disabled(target == nil || preparing)
            WorkspaceButton(freshTab ? "Open New Tab" : InterfaceLanguage.format("Open in %@", target?.definition.name ?? "Space"),
                            role: prepared == nil ? .secondary : .primary, action: open)
                .disabled(prepared == nil || target == nil)
        }
        .onAppear {
            targetID = model.handoffDraft?.target ?? destinations.first(where: { $0.id != model.activeSpaceID })?.id
                ?? destinations.first?.id ?? ""
        }
        .onChange(of: includePullRequest) { _, _ in prepared = nil; error = nil }
        .onChange(of: targetID) { _, _ in prepared = nil }
        .onChange(of: paths) { _, _ in prepared = nil }
        .onChange(of: notes) { _, _ in prepared = nil }
    }

    private var headroom: some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            let readings = destinations.compactMap { space -> (SpaceRuntime, Double)? in
                guard let sample = model.usage(for: space.id, at: timeline.date),
                      let percent = sample.headroom(at: timeline.date) else { return nil }
                return (space, percent)
            }
            .sorted { $0.1 == $1.1 ? $0.0.definition.name < $1.0.definition.name : $0.1 > $1.1 }
            SheetSection("Quota headroom") {
                ForEach(readings, id: \.0.id) { space, percent in
                    HStack(spacing: Gap.tight) {
                        Text(space.definition.name).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(verbatim: InterfaceLanguage.format("%@ left", (percent / 100).formatted(.percent.precision(.fractionLength(0))))).monospacedDigit()
                    }
                    .foregroundStyle(space.id == targetID ? style.ink : style.secondary)
                }
                if let target, !readings.contains(where: { $0.0.id == target.id }) {
                    SheetNote(InterfaceLanguage.format("No fresh quota for %@", target.definition.name))
                }
            }
            .font(style.uiFont(.label))
            .workspaceHelp("Based on the most-used quota window from each fresh provider sample.")
        }
    }

    private var contextPaths: [String] {
        ProjectHandoff.contextPaths(from: paths)
    }

    private func prepare() {
        guard let target else { return }
        let project = project
        let from = model.handoffDraft?.source ?? model.activeSpace.definition.name
        let to = target.definition.name
        let id = target.id
        let files = contextPaths
        let summary = notes
        let rules = model.globalRules
        let fetchPR = includePullRequest
        guard summary.count <= 16_384 else { error = "Shorten the notes to 16,384 characters."; return }
        prepared = nil
        preparing = true
        error = nil
        Task {
            defer { preparing = false }
            do {
                let packet = try await ProjectHandoff.preview(project: project, from: from, to: to, paths: files,
                                                              notes: summary, rules: rules, includePullRequest: fetchPR)
                if targetID == id && contextPaths == files && notes == summary && includePullRequest == fetchPR
                    && model.globalRules == rules {
                    previewRules = rules
                    prepared = packet
                }
            } catch ProjectHandoff.PreviewError.unavailable {
                if includePullRequest { error = "GitHub unavailable. Retry or deselect Include GitHub PR." }
            } catch {
                self.error = "Couldn’t prepare the project context."
            }
        }
    }

    private func open() {
        guard let prepared, let target else { return }
        guard model.globalRules == previewRules else {
            self.prepared = nil
            error = "Global rules changed. Preview again."
            return
        }
        _ = model.openHandoff(prepared, targetID: target.id, contextPaths: contextPaths)
    }
}
