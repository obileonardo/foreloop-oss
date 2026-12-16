import AppKit
import ForeloopCore
import SwiftUI

struct SessionSummaryPage: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var flow: SessionSummaryFlow
    let style: WorkspaceStyle

    var body: some View {
        if let offer = flow.current {
            SessionSummaryView(model: model, offer: offer, canCancel: flow.canCancel, style: style).id(offer.id)
        }
    }
}

private struct SessionSummaryView: View {
    @ObservedObject var model: PilotModel
    let offer: SessionSummaryOffer
    let canCancel: Bool
    let style: WorkspaceStyle
    @State private var source: String
    @State private var draft = ""
    @State private var project: URL?
    @State private var provider: SessionSummaryGenerator.Provider
    @State private var mode = SessionSummaryMode.ask
    @State private var reviewing = false
    @State private var generation: Task<Void, Never>?
    @State private var error: String?

    init(model: PilotModel, offer: SessionSummaryOffer, canCancel: Bool, style: WorkspaceStyle) {
        self.model = model
        self.offer = offer
        self.canCancel = canCancel
        self.style = style
        _source = State(initialValue: offer.excerpt)
        _project = State(initialValue: offer.project)
        let plan = SessionSummaryMode.agentPlan.automaticProvider(for: offer.spaceID) ?? .codex
        _provider = State(initialValue: SessionSummaryGenerator.localAvailable ? .local : plan)
    }

    var body: some View {
        SheetFrame(InterfaceLanguage.format("%@ Session Summary", offer.summary.agent), icon: .memory, width: \.sheet,
                   height: mode == .off ? 260 : SheetHeight.medium, onClose: { generation?.cancel(); model.finishCurrentSummary(cancel: canCancel) }) {
            VStack(alignment: .leading, spacing: Gap.inside) {
                if !reviewing {
                    HStack(spacing: Gap.close) {
                        FieldLabel("Session summaries")
                        SummaryModePicker(mode: $mode, style: style).frame(width: 280)
                    }
                    .disabled(generation != nil)
                    .onChange(of: mode) { _, _ in error = nil }
                }
                SheetNote(explanation)
                if reviewing {
                    WorkspaceEditor("Reviewed session summary", text: $draft, identifier: "summary.draft")
                    WorkspaceButton(project.map { InterfaceLanguage.format("Project · %@", $0.lastPathComponent) } ?? "Choose project folder…", icon: .folder, action: chooseProject)
                        .help(project?.path ?? InterfaceLanguage.text("Choose where to save the summary"))
                } else if mode != .off {
                    WorkspaceEditor("Terminal excerpt for summary", text: $source, code: true, identifier: "summary.excerpt")
                        .disabled(generation != nil)
                    if mode == .ask { generationOptions }
                }
            }
            .padding(style.gaps.group)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } foot: {
            SheetStatus(error, alert: true)
            if generation != nil { WorkspaceProgress(label: "Generating summary") }
            answers
        }
        .onDisappear { generation?.cancel() }
    }

    private var explanation: String {
        if reviewing { return InterfaceLanguage.text("Review the summary before adding it to project memory and NOW.md.") }
        if mode != .ask { return mode.disclosure }
        return InterfaceLanguage.text("Choose what the model can read. Skip to close this session without generating a summary.")
    }

    @ViewBuilder private var generationOptions: some View {
        if providers.isEmpty {
            SheetNote("No model is available for a summary. Write it yourself.")
        } else {
            VStack(alignment: .leading, spacing: Gap.tight) {
                HStack(spacing: Gap.close) {
                    FieldLabel("Generate with")
                    WorkspaceSegmentedPicker(label: "Generate with", selection: $provider, options: providers)
                        .fixedSize()
                        .disabled(generation != nil)
                }
                SheetNote(providerDisclosure)
            }
        }
    }

    /// Only what can write one now: a choice that cannot be taken is not offered.
    private var providers: [WorkspaceChoice<SessionSummaryProvider>] {
        var found: [WorkspaceChoice<SessionSummaryProvider>] = []
        if SessionSummaryGenerator.localAvailable { found.append(.init(value: .local, title: InterfaceLanguage.text("On this Mac"))) }
        if codex != nil { found.append(.init(value: .codex, title: InterfaceLanguage.text("Codex plan"))) }
        if offer.spaceID == "claude", claude != nil { found.append(.init(value: .claude, title: InterfaceLanguage.text("Claude plan"))) }
        return found
    }

    private var providerDisclosure: String {
        switch provider {
        case .local: InterfaceLanguage.text("Generating uses Apple Intelligence on this Mac.")
        case .codex: InterfaceLanguage.text("Generating sends this excerpt to Codex and uses a turn on your ChatGPT plan.")
        case .claude: InterfaceLanguage.text("Generating sends this excerpt to Claude and uses a turn on your Claude plan.")
        }
    }

    private var providerAvailable: Bool {
        switch provider {
        case .local: SessionSummaryGenerator.localAvailable
        case .codex: codex != nil
        case .claude: claude != nil
        }
    }

    /// Ways out first, the answer last.
    @ViewBuilder private var answers: some View {
        if mode != .ask {
            WorkspaceButton("Back") { mode = .ask }
            WorkspaceButton("Apply and Close", role: .primary) {
                if !model.applySummaryMode(mode, offerID: offer.id, excerpt: source) { error = "Couldn’t save the summary preference." }
            }
        } else if reviewing {
            WorkspaceButton("Back") { reviewing = false; error = nil }
            WorkspaceButton("Save and Close", role: .primary, action: save)
                .disabled(project == nil || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else if generation != nil {
            WorkspaceButton("Cancel Generation") { generation?.cancel() }
        } else {
            if canCancel { WorkspaceButton("Keep Session", role: .quiet) { model.finishCurrentSummary(cancel: true) } }
            WorkspaceButton("Skip", role: .quiet) { model.finishCurrentSummary() }
            WorkspaceButton("Write Manually") { reviewing = true; error = nil }
            WorkspaceButton("Generate", role: .primary, action: generate)
                .disabled(source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !providerAvailable)
        }
    }

    private var codex: String? { model.spaces.first(where: { $0.id == "codex" })?.resolution.binaryPath }
    private var claude: String? { model.spaces.first(where: { $0.id == "claude" })?.resolution.binaryPath }

    private func chooseProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = project
        panel.begin { result in
            if result == .OK, let url = panel.url {
                if let safe = ProjectRegistry.existingFolder(url) { project = safe; error = nil }
                else { error = InterfaceLanguage.text("Choose an accessible project folder.") }
            }
        }
    }

    private func generate() {
        InterfaceSounds.shared.play(.generate)
        error = nil
        generation = Task { @MainActor in
            defer { generation = nil }
            do {
                let text = try await SessionSummaryGenerator.generate(source, provider: provider, codex: codex, claude: claude)
                try Task.checkCancellation()
                draft = text
                reviewing = true
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func save() {
        guard let project else { return }
        do { try offer.summary.save(reviewed: draft, to: project); InterfaceSounds.shared.play(.saveSummary); model.finishCurrentSummary() }
        catch { self.error = InterfaceLanguage.text("Couldn’t save the reviewed summary.") }
    }
}
