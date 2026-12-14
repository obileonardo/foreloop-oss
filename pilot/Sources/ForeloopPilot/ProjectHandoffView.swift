import ForeloopCore
import SwiftUI

struct ProjectHandoffView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @Environment(\.severanceProgramSize) private var programSize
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
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SurfaceTitle("Move \(project.name)", style: style, icon: .workflow)
                    .lineLimit(1)
                Spacer(minLength: 12)
                WorkspaceMenuPicker(label: "Destination", selection: $targetID,
                                    options: destinations.isEmpty
                                        ? [.init(value: "", title: "No installed target Spaces")]
                                        : destinations.map { space in
                                            let fresh = space.id == model.activeSpaceID && model.handoffDraft == nil
                                            return .init(value: space.id, title: space.definition.name + (fresh ? " · New tab" : ""))
                                        },
                                    style: style)
                    .fixedSize()
                if !style.onCRT {
                    WorkspaceIconButton(icon: .close, label: "Close Handoff", style: style, size: 27) {
                        model.workspaceSheet = nil
                    }
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            rule
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !destinations.isEmpty { headroom }
                        VStack(alignment: .leading, spacing: 6) {
                            instrumentLabel("Context files", style: style)
                            editor("Context files, one project-relative path per line", text: $paths, height: 88)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            instrumentLabel("Handoff notes", style: style)
                            editor("What should the next agent know?", text: $notes, height: 85)
                            if let pane = sourcePane {
                                Button("Add recent output") {
                                    let excerpt = SessionSummaryOffer.excerpt(for: pane)
                                    guard !excerpt.isEmpty else { error = "No terminal output available."; return }
                                    notes += (notes.isEmpty ? "" : "\n\n") + "Recent terminal output (reference only)\n" + excerpt
                                    addedOutput = true
                                    error = nil
                                }
                                .disabled(addedOutput)
                                .help("Append the current terminal excerpt to the notes for editing before preview.")
                            }
                        }
                        Toggle("Include GitHub PR", isOn: $includePullRequest)
                            .toggleStyle(.checkbox)
                            .help("Look up open pull requests for this branch on GitHub when you preview.")
                    }
                    .font(style.uiFont(size: 12))
                    .padding(16)
                }
                .frame(width: 264)
                Rectangle().fill(style.border).frame(width: 1)
                Group {
                    if let prepared {
                        ScrollView {
                            Text(verbatim: prepared.markdown)
                                .font(.system(size: 11.5, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        }
                    } else if preparing {
                        ProgressView("Preparing context…").controlSize(.small)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Text(freshTab ? "Review the handoff before opening a new tab.\nYour current session stays open."
                             : "Preview the context before opening the target Space.")
                            .font(style.uiFont(size: 13)).foregroundStyle(style.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .background(style.terminal)
            }
            rule
            HStack(spacing: 10) {
                if let error = error ?? model.handoffError {
                    Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert)
                } else if let prepared {
                    Text("\(prepared.sources.count) files · ≈ \(((prepared.markdown.utf8.count + 3) / 4).formatted()) tokens"
                         + (prepared.omitted.isEmpty ? "" : " · \(prepared.omitted.count) omitted"))
                        .font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                }
                Spacer(minLength: 0)
                Button("Preview Handoff", action: prepare)
                    .disabled(target == nil || preparing)
                Button(freshTab ? "Open New Tab" : "Open in \(target?.definition.name ?? "Space")", action: open)
                    .disabled(prepared == nil || target == nil)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
        }
        .foregroundStyle(style.ink)
        .background(style.sidebar)
        .frame(width: min(expanded ? 940 : 740, programSize?.width ?? 740),
               height: min(expanded ? 620 : 476, programSize?.height ?? 476))
        .onAppear {
            targetID = model.handoffDraft?.target ?? destinations.first(where: { $0.id != model.activeSpaceID })?.id
                ?? destinations.first?.id ?? ""
        }
        .onChange(of: includePullRequest) { _, _ in prepared = nil; error = nil }
        .onChange(of: targetID) { _, _ in prepared = nil }
        .onChange(of: paths) { _, _ in prepared = nil }
        .onChange(of: notes) { _, _ in prepared = nil }
        .onExitCommand { model.workspaceSheet = nil }
    }

    private var headroom: some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            let readings = destinations.compactMap { space -> (SpaceRuntime, Double)? in
                guard let sample = model.usage(for: space.id, at: timeline.date),
                      let percent = sample.headroom(at: timeline.date) else { return nil }
                return (space, percent)
            }
            .sorted { $0.1 == $1.1 ? $0.0.definition.name < $1.0.definition.name : $0.1 > $1.1 }
            VStack(alignment: .leading, spacing: 5) {
                instrumentLabel("Quota headroom", style: style)
                ForEach(readings, id: \.0.id) { space, percent in
                    HStack(spacing: 5) {
                        Text(space.definition.name).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("\(percent.formatted(.number.precision(.fractionLength(0))))% left").monospacedDigit()
                    }
                    .foregroundStyle(space.id == targetID ? style.ink : style.secondary)
                }
                if let target, !readings.contains(where: { $0.0.id == target.id }) {
                    Text("No fresh quota for \(target.definition.name)").foregroundStyle(style.secondary).lineLimit(1)
                }
            }
            .font(style.uiFont(size: 11))
            .help("Based on the most-used quota window from each fresh provider sample.")
        }
    }

    private func editor(_ label: String, text: Binding<String>, height: CGFloat) -> some View {
        TextEditor(text: text)
            .font(.system(size: 11.5, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(5)
            .frame(height: height)
            .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
            .overlay { RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border).allowsHitTesting(false) }
            .accessibilityLabel(label)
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

    private var rule: some View { SurfaceRule(style: style) }
}
