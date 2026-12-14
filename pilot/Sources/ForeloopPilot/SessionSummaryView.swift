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
    @Environment(\.severanceProgramSize) private var programSize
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
        VStack(alignment: .leading, spacing: 10) {
            SurfaceTitle(InterfaceLanguage.format("%@ session summary", offer.summary.agent), style: style)
            if !reviewing {
                SummaryModePicker(mode: $mode, style: style)
                    .disabled(generation != nil)
                    .onChange(of: mode) { _, _ in error = nil }
            }
            Text(explanation).foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
            if reviewing {
                editor($draft, label: InterfaceLanguage.text("Reviewed session summary"), id: "summary.draft")
                Button(project.map { InterfaceLanguage.format("Project · %@", $0.lastPathComponent) }
                    ?? InterfaceLanguage.text("Choose project folder…"), action: chooseProject)
                    .help(project?.path ?? InterfaceLanguage.text("Choose where to save the summary"))
            } else if mode != .off {
                editor($source, label: InterfaceLanguage.text("Terminal excerpt for summary"), id: "summary.excerpt")
                    .disabled(generation != nil)
                if mode == .ask { generationOptions }
            }
            if let error { Text(error).foregroundStyle(style.alert).accessibilityLabel(error) }
            ViewThatFits(in: .horizontal) {
                HStack { cancelActions; Spacer(); primaryActions }
                VStack(alignment: .trailing, spacing: 8) {
                    HStack { cancelActions; Spacer() }
                    HStack { primaryActions }
                }
            }
        }
        .font(style.uiFont(size: 13)).foregroundStyle(style.ink)
        .padding(programSize.map { $0.height < 340 } == true ? 12 : 18)
        .frame(width: min(560, programSize?.width ?? 560), height: mode == .off ? nil : min(430, programSize?.height ?? 430))
        .background(style.sidebar)
        .onExitCommand { generation?.cancel(); model.finishCurrentSummary(cancel: canCancel) }
        .onDisappear { generation?.cancel() }
    }

    private var explanation: String {
        if reviewing { return InterfaceLanguage.text("Review the summary before adding it to project memory and NOW.md.") }
        if mode != .ask { return mode.disclosure }
        return InterfaceLanguage.text("Choose what the model can read. Skip to close this session without generating a summary.")
    }

    private var generationOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(InterfaceLanguage.text("Generate with"), selection: $provider) {
                Text(InterfaceLanguage.text("On this Mac")).tag(SessionSummaryProvider.local)
                    .disabled(!SessionSummaryGenerator.localAvailable)
                Text(InterfaceLanguage.text("Codex plan")).tag(SessionSummaryProvider.codex).disabled(codex == nil)
                if offer.spaceID == "claude" {
                    Text(InterfaceLanguage.text("Claude plan")).tag(SessionSummaryProvider.claude).disabled(claude == nil)
                }
            }.pickerStyle(.segmented).disabled(generation != nil)
            Text(providerDisclosure).font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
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

    @ViewBuilder private var cancelActions: some View {
        if canCancel {
            Button(InterfaceLanguage.text("Keep Session")) { generation?.cancel(); model.finishCurrentSummary(cancel: true) }
        }
        if mode == .ask {
            Button(InterfaceLanguage.text("Skip")) { generation?.cancel(); model.finishCurrentSummary() }
        }
    }

    @ViewBuilder private var primaryActions: some View {
        if mode != .ask {
            Button(InterfaceLanguage.text("Back")) { mode = .ask }
            Button(InterfaceLanguage.text("Apply and Close")) {
                if !model.applySummaryMode(mode, offerID: offer.id, excerpt: source) {
                    error = InterfaceLanguage.text("Couldn’t save the summary preference.")
                }
            }
        } else if reviewing {
            Button(InterfaceLanguage.text("Back")) { reviewing = false; error = nil }
            Button(InterfaceLanguage.text("Save and Close"), action: save)
                .disabled(project == nil || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else if generation != nil {
            ProgressView().controlSize(.small).accessibilityLabel(InterfaceLanguage.text("Generating summary"))
            Button(InterfaceLanguage.text("Cancel Generation")) { generation?.cancel() }
        } else {
            Button(InterfaceLanguage.text("Write Manually")) { reviewing = true; error = nil }
            Button(InterfaceLanguage.text("Generate"), action: generate)
                .disabled(source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !providerAvailable)
        }
    }

    private func editor(_ text: Binding<String>, label: String, id: String) -> some View {
        TextEditor(text: text).accessibilityLabel(label).accessibilityIdentifier(id)
            .font(.system(size: 12, design: .monospaced)).scrollContentBackground(.hidden)
            .padding(5).frame(minHeight: 40, maxHeight: .infinity)
            .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1))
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
