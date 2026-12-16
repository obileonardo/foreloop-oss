import AppKit
import ForeloopCore
import SwiftUI

/// Every saved version down the side, and what going back to one would change beside it.
struct ProjectVersionsView<Tabs: View>: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    var requested: UUID? = nil
    @ViewBuilder let tabs: Tabs

    @State private var history: [ProjectVersions.Checkpoint] = []
    @State private var review: ProjectVersions.Review?
    @State private var move: Set<String> = []
    @State private var receipt: ProjectVersions.Receipt?
    @State private var commitID: UUID?
    @State private var pushID: UUID?
    @State private var busy = false
    @State private var message: String?
    @State private var failure: String?

    private var store: ProjectVersions? {
        model.terminalSettingsURL.map {
            ProjectVersions(storage: $0.deletingLastPathComponent().appendingPathComponent("Versions", isDirectory: true))
        }
    }

    var body: some View {
        WorkspacePage(title: "Work", icon: .layers, footed: review != nil, listed: !history.isEmpty) {
            tabs
        } actions: {
            if busy { WorkspaceProgress() }
            WorkspaceIconButton(icon: .refresh, label: "Refresh") {
                InterfaceSounds.shared.play(.refresh)
                load()
            }
            WorkspaceButton("Save Checkpoint", icon: .plus) {
                InterfaceSounds.shared.play(.checkpoint)
                load(save: true)
            }
            .accessibilityIdentifier("versions.capture")
        } side: {
            WorkspaceScroll {
                LazyVStack(spacing: 0) { ForEach(history) { row($0) } }.padding(.vertical, Gap.inside)
            }
        } content: {
            if review == nil && receipt == nil && message == nil && failure == nil {
                WorkspaceEmpty(icon: .history, title: history.isEmpty && !busy ? "No checkpoints yet" : "Choose a checkpoint",
                               message: "Up to 30 local versions of text files up to 1 MB each. Hidden, ignored, sensitive and binary files are skipped.") { EmptyView() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(busy && history.isEmpty ? 0 : 1)
            } else {
                WorkspaceScroll {
                    LazyVStack(alignment: .leading, spacing: Gap.inside) {
                        if let failure { note(failure, color: style.alert) }
                        if let review {
                            preview(review)
                        } else {
                            if let receipt { result(receipt) }
                            if let message { note(message, color: style.ink) }
                        }
                    }
                    .modifier(PageColumn())
                }
                .id(review?.checkpoint.id)
            }
        } foot: {
            if let review {
                Spacer(minLength: Gap.close)
                WorkspaceButton("Cancel") { reset(); InterfaceSounds.shared.play(.cancel) }
                WorkspaceButton("Restore", role: .primary) { restore(review) }
                    .disabled(move.isEmpty && !review.changes.contains { $0.kind != .addition })
                    .accessibilityIdentifier("versions.restore")
            }
        }
        .disabled(busy)
        .task(id: requested) { load(open: requested) }
    }

    private func row(_ checkpoint: ProjectVersions.Checkpoint) -> some View {
        let active = review?.checkpoint.id == checkpoint.id
        let minute = checkpoint.date.formatted(.dateTime.month().day().hour().minute())
        let needsSeconds = history.filter { $0.date.formatted(.dateTime.month().day().hour().minute()) == minute }.count > 1
        let stamp = needsSeconds ? checkpoint.date.formatted(.dateTime.month().day().hour().minute().second()) : minute
        return Button {
            InterfaceSounds.shared.play(.reviewRestore)
            load(open: checkpoint.id)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(InterfaceLanguage.text(title(checkpoint))).font(style.uiFont(.text, weight: .semibold))
                Text(verbatim: stamp)
                    .font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit()
            }
            .lineLimit(1)
        }
        .buttonStyle(WorkspaceRowStyle(selected: active, tall: true))
        .help(checkpoint.date.formatted(date: .long, time: .standard))
        .accessibilityHint(InterfaceLanguage.text("Review Restore"))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("versions.review." + checkpoint.id.uuidString)
    }

    private func title(_ checkpoint: ProjectVersions.Checkpoint) -> String {
        switch checkpoint.reason {
        case .prompt: "Before prompt"
        case .manual: "Manual checkpoint"
        case .safety: "Before restore"
        }
    }

    @ViewBuilder private func preview(_ review: ProjectVersions.Review) -> some View {
        SectionHeader(title: review.checkpoint.date.formatted(date: .abbreviated, time: .shortened)) {
            HStack(spacing: Gap.close) {
                if let branch = review.checkpoint.branch {
                    CapsaGlyph(icon: .branch, size: style.glyphs.inline).accessibilityHidden(true)
                    Text(verbatim: branch).lineLimit(1).truncationMode(.middle)
                }
                Text(verbatim: String.localizedStringWithFormat(InterfaceLanguage.text("Files %ld · Skipped %ld"),
                                                               review.checkpoint.count, review.checkpoint.skipped)).fixedSize()
            }
            .font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit()
        }
        if review.changes.isEmpty {
            note("The saved files already match this project.")
        } else {
            note("Restore saves a safety checkpoint first, then replaces the listed files. Only the first changed lines are shown.")
            if review.changes.contains(where: { $0.kind == .addition }) {
                note(review.canSetAside
                     ? "New files stay in the project unless you select them to move to a private recovery folder."
                     : "New files stay in the project because the recovery folder is on another volume.")
            }
            ForEach(review.changes) { change in
                WorkspaceRule(.quiet)
                VStack(alignment: .leading, spacing: Gap.close) {
                    HStack(spacing: Gap.inside) {
                        Text(verbatim: change.path).font(style.monoFont(.text, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Spacer(minLength: 0)
                        if change.kind == .addition && review.canSetAside {
                            Toggle(InterfaceLanguage.text("Move to recovery"), isOn: Binding(get: { move.contains(change.path) }, set: { selected in
                                if selected { move.insert(change.path) } else { move.remove(change.path) }
                                InterfaceSounds.shared.play(selected ? .archive : .restore)
                            })).toggleStyle(WorkspaceToggleStyle(kind: .check)).fixedSize()
                                .accessibilityIdentifier("versions.move." + change.path)
                        } else {
                            note(change.kind == .addition ? "Keep" : change.kind == .update ? "Replace" : "Recreate")
                        }
                    }
                    if !change.excerpt.isEmpty && (change.kind != .addition || move.contains(change.path)) {
                        Text(verbatim: change.excerpt)
                            .font(style.monoFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(Gap.inside)
                            .background { FieldFace(state: ControlState()) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func result(_ receipt: ProjectVersions.Receipt) -> some View {
        note("Restored locally. Use the safety checkpoint below to undo.", color: style.ink)
            .accessibilityIdentifier("versions.restored")
        if receipt.setAside != nil || receipt.commit != nil { recoveryActions(receipt) }
    }

    private func recoveryActions(_ receipt: ProjectVersions.Receipt) -> some View {
        HStack(spacing: Gap.inside) {
            if let folder = receipt.setAside {
                WorkspaceButton("Show Recovery Folder", icon: .folder) {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                    InterfaceSounds.shared.play(.files)
                }
            }
            if let commit = receipt.commit {
                let committed = state(commitID) == .approved
                let status = state(committed ? pushID : commitID)
                if committed && status == .approved {
                    note("Pushed to GitHub.")
                } else {
                    WorkspaceButton(committed ? "Review Push" : "Review Commit", icon: committed ? .upload : .branch) {
                        prepare(commit, push: committed)
                    }
                    .disabled(status == .pending || status == .running || status == .waiting)
                    .accessibilityIdentifier(committed ? "versions.push" : "versions.commit")
                }
            }
        }
    }

    private func state(_ id: UUID?) -> WorkspaceApproval.State? {
        model.approvals.first { $0.id == id }?.state
    }

    private func note(_ key: String, color: Color? = nil) -> some View {
        Text(InterfaceLanguage.text(key)).font(style.uiFont(.text)).foregroundStyle(color ?? style.secondary)
            .lineSpacing(style.scale.lineSpacing(.text)).fixedSize(horizontal: false, vertical: true)
    }

    private func reset() {
        review = nil
        move = []
        message = nil
        failure = nil
    }

    private func load(save: Bool = false, open: UUID? = nil) {
        guard !busy else { return }
        // The version already open stays until the next one is read, so the page never blinks empty.
        if open == nil { reset() } else { move = []; message = nil; failure = nil }
        let project = project
        let previous = history.first?.id
        perform { store in
            let checkpoint = save ? try store.capture(project: project, reason: .manual) : nil
            return (try store.history(project: project), try open.map { try store.review(project: project, id: $0) }, checkpoint)
        } success: { loaded in
            history = loaded.0
            review = loaded.1
            if let saved = loaded.2 {
                message = saved.id == previous ? "The latest checkpoint already matches." : "Checkpoint saved."
            }
        }
    }

    private func restore(_ preview: ProjectVersions.Review) {
        guard model.workspaceSheet == .projectWork, model.inspectedProject?.path == preview.project.path else { return }
        let additions = move
        InterfaceSounds.shared.play(.revertFiles)
        perform { store in
            let receipt = try store.restore(preview, settingAside: additions)
            let latest = try? store.history(project: preview.project)
            return (receipt, latest)
        } success: { result in
            reset()
            receipt = result.0
            history = result.1 ?? [result.0.safety] + history
            commitID = nil
            pushID = nil
        }
    }

    private func perform<T: Sendable>(_ operation: @escaping @Sendable (ProjectVersions) throws -> T,
                                      success: @escaping @MainActor (T) -> Void) {
        guard let store else { failure = errorText(.unavailable); return }
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do { success(try await Task.detached { try operation(store) }.value) }
            catch {
                let issue = error as? ProjectVersions.Failure ?? .unavailable
                if issue == .interrupted {
                    reset()
                    receipt = nil
                    let project = project
                    history = await Task.detached { try? store.history(project: project) }.value ?? history
                }
                failure = errorText(issue)
            }
        }
    }

    private func errorText(_ error: ProjectVersions.Failure) -> String {
        switch error {
        case .stale: "Files or branch changed. Refresh and review the checkpoint again."
        case .unsafe: "A folder or file is unsafe to restore. Check the project path and file permissions."
        case .interrupted: "Restore stopped after some files changed. Review the safety checkpoint before continuing."
        case .busy: "A checkpoint or file is busy. Try again in a moment."
        case .oversized: "This project exceeds the local checkpoint limits."
        case .unavailable: "Checkpoint unavailable. Check storage and project access."
        }
    }

    private func prepare(_ commit: ProjectVersions.Commit, push: Bool) {
        guard !busy else { return }
        busy = true
        failure = nil
        InterfaceSounds.shared.play(push ? .approval : .reviewCommit)
        Task {
            defer { busy = false }
            let result = await Task.detached { () -> ProjectGitAction.RestorePlan in
                if !push { return ProjectGitAction.commitRestore(commit) }
                guard let gh = CLIResolver.resolve(candidates: ["gh"]).binaryPath,
                      let plan = ProjectGitAction.pushRestore(commit, gh: gh) else { return .unavailable }
                return .ready(plan)
            }.value
            guard model.workspaceSheet == .projectWork, model.inspectedProject?.path == commit.project.path else { return }
            switch result {
            case .unchanged:
                message = "Restored files already match Git. No commit is needed."
            case .unavailable:
                failure = push
                    ? "Check the GitHub CLI, origin and feature branch before pushing."
                    : "Check Git identity and branch. Only tracked changes without staged edits can be committed here."
            case .ready(let plan):
                model.queueProjectGitApproval(plan)
                if push { pushID = model.approvals.first?.id } else { commitID = model.approvals.first?.id }
            }
        }
    }
}
