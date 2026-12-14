import AppKit
import ForeloopCore
import SwiftUI

struct ProjectVersionsView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    var requested: UUID? = nil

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
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CapsaGlyph(icon: .history, style: style.look.icons, size: 17)
                Text(InterfaceLanguage.text(review == nil ? "Local checkpoints" : "Review Restore"))
                    .font(style.uiFont(size: 14, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 4)
                if busy { ProgressView().controlSize(.small) }
                if let review {
                    Button(InterfaceLanguage.text("Cancel")) { reset(); InterfaceSounds.shared.play(.cancel) }
                        .quietButton(style)
                    Button(InterfaceLanguage.text("Restore")) { restore(review) }
                        .disabled(move.isEmpty && !review.changes.contains { $0.kind != .addition })
                        .accessibilityIdentifier("versions.restore")
                } else {
                    Button(InterfaceLanguage.text("Refresh")) {
                        InterfaceSounds.shared.play(.refresh)
                        load()
                    }.quietButton(style)
                    Button(InterfaceLanguage.text("Save Checkpoint")) {
                        InterfaceSounds.shared.play(.checkpoint)
                        load(save: true)
                    }.accessibilityIdentifier("versions.capture")
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            SurfaceRule(style: style)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let failure { note(failure, color: style.alert) }
                    if let review {
                        preview(review)
                    } else {
                        if let receipt { result(receipt) }
                        if let message { note(message, color: style.ink) }
                        note("Up to 30 local versions of text files up to 1 MB each. Hidden, ignored, sensitive and binary files are skipped.")
                        if history.isEmpty && !busy && failure == nil {
                            LayoutEmptyState(category: .history, message: InterfaceLanguage.text("Save your first checkpoint before making changes."), style: style)
                                .frame(maxWidth: .infinity, minHeight: 190)
                        }
                        ForEach(history) { checkpoint in
                            SurfaceRule(style: style)
                            row(checkpoint)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
            .id(review?.checkpoint.id)
        }
        .foregroundStyle(style.ink)
        .disabled(busy)
        .task(id: requested) { load(open: requested) }
    }

    private func row(_ checkpoint: ProjectVersions.Checkpoint) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(InterfaceLanguage.text(title(checkpoint)))
                    .font(style.uiFont(size: 13, weight: .semibold))
                Text(checkpoint.date.formatted(date: .abbreviated, time: .standard))
                    .font(style.monoFont(size: 11.5)).foregroundStyle(style.secondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                if let branch = checkpoint.branch {
                    Text(verbatim: branch).lineLimit(1).truncationMode(.middle)
                }
                Text(verbatim: String.localizedStringWithFormat(InterfaceLanguage.text("Files %ld · Skipped %ld"),
                                                               checkpoint.count, checkpoint.skipped))
            }
            .font(style.monoFont(size: 11.5)).foregroundStyle(style.secondary)
            Button(InterfaceLanguage.text("Review Restore")) {
                InterfaceSounds.shared.play(.reviewRestore)
                load(open: checkpoint.id)
            }.accessibilityIdentifier("versions.review." + checkpoint.id.uuidString)
        }
    }

    private func title(_ checkpoint: ProjectVersions.Checkpoint) -> String {
        switch checkpoint.reason {
        case .prompt: "Before prompt"
        case .manual: "Manual checkpoint"
        case .safety: "Before restore"
        }
    }

    @ViewBuilder private func preview(_ review: ProjectVersions.Review) -> some View {
        Text(review.checkpoint.date.formatted(date: .long, time: .standard))
            .font(style.uiFont(size: 15, weight: .semibold))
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
                SurfaceRule(style: style)
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 12) {
                        Text(verbatim: change.path).font(style.monoFont(size: 12.5, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Spacer(minLength: 0)
                        if change.kind == .addition && review.canSetAside {
                            Toggle(InterfaceLanguage.text("Move to recovery"), isOn: Binding(get: { move.contains(change.path) }, set: { selected in
                                if selected { move.insert(change.path) } else { move.remove(change.path) }
                                InterfaceSounds.shared.play(selected ? .archive : .restore)
                            })).accessibilityIdentifier("versions.move." + change.path)
                        } else {
                            note(change.kind == .addition ? "Keep" : change.kind == .update ? "Replace" : "Recreate")
                        }
                    }
                    if !change.excerpt.isEmpty && (change.kind != .addition || move.contains(change.path)) {
                        Text(verbatim: change.excerpt)
                            .font(style.monoFont(size: 11.5)).lineSpacing(3).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10).background(style.pageRail)
                            .overlay(Rectangle().strokeBorder(style.border))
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
        HStack(spacing: 12) {
            if let folder = receipt.setAside {
                Button(InterfaceLanguage.text("Show recovery folder")) {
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
                    Button(InterfaceLanguage.text(committed ? "Review Push" : "Review Commit")) {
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
        Text(InterfaceLanguage.text(key)).font(style.uiFont(size: 12.5)).foregroundStyle(color ?? style.secondary)
            .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }

    private func reset() {
        review = nil
        move = []
        message = nil
        failure = nil
    }

    private func load(save: Bool = false, open: UUID? = nil) {
        guard !busy else { return }
        reset()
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
