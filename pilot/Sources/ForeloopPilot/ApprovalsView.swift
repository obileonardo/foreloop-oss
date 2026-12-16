import ForeloopCore
import SwiftUI

/// What agents have asked to do. The requests stand down the side, the one you are reading beside them, and your answer
/// along the foot.
struct ApprovalsView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var selectedID: UUID?

    private static let side: CGFloat = 248

    private var selected: WorkspaceApproval? {
        model.approvals.first { $0.id == selectedID } ?? model.approvals.first { $0.state == .pending } ?? model.approvals.first
    }

    var body: some View {
        VStack(spacing: 0) {
            policy
            WorkspaceRule(.frame)
            if let selected {
                HStack(spacing: 0) {
                    WorkspaceScroll {
                        LazyVStack(spacing: 0) { ForEach(model.approvals) { row($0, selected: $0.id == selected.id) } }
                            .padding(.vertical, Gap.close)
                    }
                    .frame(width: Self.side)
                    WorkspaceRule(.frame, vertical: true)
                    WorkspaceScroll { detail(selected).padding(style.gaps.group) }
                        .id(selected.id)
                        .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity)
                if selected.state == .pending || selected.state == .waiting {
                    WorkspaceRule(.frame)
                    answers(selected)
                }
            } else {
                WorkspaceEmpty(icon: .approval, title: "Nothing to approve", message: "When an agent asks to send, push or edit, its request waits here.") { EmptyView() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(style.ink)
        .background(style.onCRT ? SeveranceDossierPalette.body : style.sidebar)
        .onChange(of: model.approvals.first?.id) { _, id in
            if model.approvals.first?.state == .pending { selectedID = id }
        }
        .onExitCommand { model.closeWindowOrSheet(.approvals) }
    }

    private var policy: some View {
        HStack(spacing: Gap.inside) {
            WorkspacePicker(label: "Channel approvals", selection: $model.channelPolicy,
                            options: ChannelPolicy.allCases.map { .init(value: $0, title: $0.displayName) }, fills: true)
                .frame(width: Self.side - Gap.inside - style.gaps.group)
                .accessibilityIdentifier("approvals.policy")
            Text(model.channelPolicy.explanation).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, style.gaps.group).padding(.vertical, Gap.close)
        .frame(minHeight: Height.header)
    }

    private func row(_ approval: WorkspaceApproval, selected: Bool) -> some View {
        Button { InterfaceSounds.shared.press(.tab) { selectedID = approval.id } } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(approval.title).font(style.uiFont(.text, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: Gap.tight) {
                    CapsaGlyph(icon: approval.state.icon, size: style.glyphs.inline)
                    Text(InterfaceLanguage.text(approval.state.rawValue)).font(style.uiFont(.label))
                }
                .foregroundStyle(approval.state == .failed ? style.alert : style.secondary)
            }
            .padding(.vertical, Gap.close)
        }
        .buttonStyle(WorkspaceRowStyle(selected: selected, tall: true))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func detail(_ approval: WorkspaceApproval) -> some View {
        VStack(alignment: .leading, spacing: style.gaps.group) {
            VStack(alignment: .leading, spacing: Gap.tight) {
                SectionTitle(approval.title).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                if let detail = approval.statusDetail {
                    Text(verbatim: detail).foregroundStyle(approval.state == .failed ? style.alert : style.secondary)
                }
            }
            if case .managedRun(let plan) = approval.action {
                fact("Agent", [plan.provider.title, plan.agent.model.isEmpty ? InterfaceLanguage.text("Provider default") : plan.agent.model,
                               "#" + plan.channel.name].joined(separator: " · "))
                fact("Task", plan.ticket.text)
                if plan.budget.reason != nil { Text(verbatim: plan.budget.message).foregroundStyle(style.alert) }
                if let edit = plan.edit {
                    if approval.state == .pending { say("This turn proposes changes. You decide whether to apply them.") }
                    fact("Files", edit.paths.joined(separator: "\n"), code: true)
                } else {
                    say("This turn sends text to the listed provider. It cannot edit your project.")
                }
                WorkspaceDisclosure("Exact request and command") {
                    Text(verbatim: approval.target).font(style.monoFont(.label)).lineSpacing(style.scale.lineSpacing(.label))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(approval.id)
            } else {
                fact("Target", approval.target, code: true)
                fact("Requested", approval.requested.formatted(date: .abbreviated, time: .shortened))
            }
            if approval.state == .unconfirmed { say("Check GitHub before trying this action again.") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ label: String, _ value: String, code: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            FieldLabel(label)
            Text(verbatim: value).font(code ? style.monoFont(.text) : style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text))
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func say(_ text: String) -> some View {
        Text(InterfaceLanguage.text(text)).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func answers(_ approval: WorkspaceApproval) -> some View {
        HStack(spacing: Gap.close) {
            Spacer(minLength: 0)
            if approval.state == .pending {
                WorkspaceButton("Decline") { model.resolveApproval(approval.id, allow: false) }
                WorkspaceButton(approval.allowLabel, role: .primary) { model.resolveApproval(approval.id, allow: true) }
            } else {
                WorkspaceButton("Cancel Waiting Run") { model.cancelWaitingRun(approval.id) }
            }
        }
        .padding(.horizontal, style.gaps.group)
        .frame(height: Height.header)
    }
}

private extension WorkspaceApproval.State {
    var icon: WorkspaceIcon {
        switch self {
        case .pending: .question
        case .waiting: .clock
        case .running: .play
        case .approved: .done
        case .declined: .close
        case .failed, .unconfirmed: .alert
        }
    }
}

extension ChannelPolicy {
    var displayName: String { InterfaceLanguage.text(rawValue) }
    var indicator: String {
        switch self {
        case .ask: InterfaceLanguage.text("Ask")
        case .balanced: InterfaceLanguage.text("Balanced")
        case .autonomous: InterfaceLanguage.text("Auto")
        }
    }

    var explanation: String {
        switch self {
        case .ask: InterfaceLanguage.text("Review each request before it uses your provider account. Review edits separately.")
        case .balanced: InterfaceLanguage.text("Send starts the listed agents. You review file changes before they apply.")
        case .autonomous: InterfaceLanguage.text("Send starts the listed agents. Small edits to files you explicitly select can apply automatically.")
        }
    }
}
