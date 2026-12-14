import ForeloopCore
import SwiftUI

struct ApprovalsView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var selectedID: UUID?
    @Environment(\.embeddedInFloatingWindow) private var embedded

    private var selected: WorkspaceApproval? {
        model.approvals.first { $0.id == selectedID } ?? model.approvals.first { $0.state == .pending } ?? model.approvals.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if style.onCRT {
                SeveranceDossierBanner(
                    title: InterfaceLanguage.text("Approvals"),
                    subtitle: InterfaceLanguage.text("Outward & Destructive Action Gate"),
                    badgeCode: model.channelPolicy.displayName.uppercased(),
                    icon: .approval,
                    iconStyle: style.look.icons
                )
            } else if !embedded {
                HStack {
                    SurfaceTitle(InterfaceLanguage.text("Approvals"), style: style, icon: .approval)
                    Spacer()
                    WorkspaceIconButton(icon: .close, label: InterfaceLanguage.text("Close Approvals"), style: style, size: 27, action: close)
                }
                .padding(.horizontal, 16).frame(height: 52)
                rule
            }
            HStack(spacing: 16) {
                WorkspaceMenuPicker(label: InterfaceLanguage.text("Channel approvals"), selection: $model.channelPolicy,
                                    options: ChannelPolicy.allCases.map { .init(value: $0, title: $0.displayName) },
                                    style: style, showsLabel: true)
                    .fixedSize().accessibilityIdentifier("approvals.policy")
                Text(model.channelPolicy.explanation)
                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            rule
            HStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(model.approvals) { approval in
                            Button { selectedID = approval.id } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(approval.title)
                                        .font(style.onCRT ? SeveranceFace.font(13.5) : style.uiFont(size: 13, weight: .semibold))
                                        .lineLimit(2)
                                    Text(style.onCRT ? InterfaceLanguage.text(approval.state.rawValue).uppercased() : InterfaceLanguage.text(approval.state.rawValue))
                                        .font(style.onCRT ? SeveranceFace.font(11.5) : style.uiFont(size: 11.5))
                                        .foregroundStyle(style.secondary)
                                }
                                .padding(.vertical, 12).padding(.horizontal, 14).frame(maxWidth: .infinity, alignment: .leading)
                                .background(selected?.id == approval.id && style.chrome != .controlPanel ? style.accent.opacity(0.16) : .clear,
                                            in: .rect(cornerRadius: style.controlRadius))
                                .workstationRegister(style, selected: selected?.id == approval.id)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).surfaceFocusRing(style)
                            .accessibilityAddTraits(selected?.id == approval.id ? .isSelected : [])
                        }
                    }
                    .padding(16)
                }
                .frame(width: 276)
                Rectangle().fill(style.onCRT ? SeveranceDossierPalette.divider : style.border).frame(width: 1)
                if let selected {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(selected.title)
                                .font(style.onCRT ? SeveranceFace.font(17.5) : style.uiFont(size: 17, weight: .semibold))
                            if let detail = selected.statusDetail {
                                Text(verbatim: detail)
                                    .font(style.onCRT ? SeveranceFace.font(13.5) : style.uiFont(size: 13))
                                    .foregroundStyle(selected.state == .failed ? style.alert : style.secondary)
                            }
                            if case .managedRun(let plan) = selected.action {
                                let role = plan.agent.model.isEmpty ? InterfaceLanguage.text("Provider default") : plan.agent.model
                                Text(verbatim: [plan.provider.title, role, "#" + plan.channel.name].joined(separator: " · "))
                                    .font(style.uiFont(size: 12, weight: .medium)).foregroundStyle(style.secondary)
                                Text(verbatim: plan.ticket.text)
                                    .font(style.uiFont(size: 14, weight: .medium)).textSelection(.enabled)
                                if plan.budget.reason != nil {
                                    Text(verbatim: plan.budget.message).foregroundStyle(style.alert)
                                }
                                if let edit = plan.edit {
                                    if selected.state == .pending {
                                        Text(InterfaceLanguage.text("This turn proposes changes. You decide whether to apply them."))
                                    }
                                    Text(verbatim: edit.paths.joined(separator: "\n")).font(style.monoFont(size: 12))
                                } else {
                                    Text(InterfaceLanguage.text("This turn sends text to the listed provider. It cannot edit your project."))
                                }
                                DisclosureGroup(InterfaceLanguage.text("Exact request and command")) {
                                    Text(verbatim: selected.target).font(.system(size: 12, design: .monospaced))
                                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                }.id(selected.id)
                            } else if style.chrome == .controlPanel {
                                VStack(alignment: .leading, spacing: 0) {
                                    specification(InterfaceLanguage.text("Target"), value: selected.target, icon: .folder)
                                    specification(InterfaceLanguage.text("Requested"), value: selected.requested.formatted(date: .abbreviated, time: .shortened), icon: .clock)
                                }
                                .overlay { Rectangle().strokeBorder(style.panelHairline).accessibilityHidden(true) }
                            } else {
                                Text(verbatim: selected.target)
                                    .font(.system(size: 13, design: .monospaced))
                                    .textSelection(.enabled)
                                Text(selected.requested.formatted(date: .abbreviated, time: .shortened))
                                    .font(style.uiFont(size: 12.5).monospacedDigit())
                                    .foregroundStyle(style.secondary)
                            }
                            if selected.state == .unconfirmed {
                                Text(InterfaceLanguage.text("Check GitHub before trying this action again."))
                                    .font(style.uiFont(size: 12.5))
                                    .foregroundStyle(style.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(24)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(style.onCRT ? SeveranceDossierPalette.card : style.terminal)
                } else {
                    LayoutEmptyState(category: .approvals, message: InterfaceLanguage.text("No approval requests this session."), style: style)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if style.onCRT {
                SeveranceDossierFooter(status: selected.map { InterfaceLanguage.text($0.state.rawValue) } ?? model.channelPolicy.displayName) {
                    HStack(spacing: 10) {
                        if let selected, selected.state == .pending {
                            SeveranceDossierActionButton(title: InterfaceLanguage.text("Decline"), iconStyle: style.look.icons) {
                                model.resolveApproval(selected.id, allow: false)
                            }
                            SeveranceDossierActionButton(title: InterfaceLanguage.text(selected.allowLabel), primary: true, iconStyle: style.look.icons) {
                                model.resolveApproval(selected.id, allow: true)
                            }
                        } else if let selected, selected.state == .waiting {
                            SeveranceDossierActionButton(title: InterfaceLanguage.text("Cancel Waiting Run"), iconStyle: style.look.icons) {
                                model.cancelWaitingRun(selected.id)
                            }
                        } else if embedded {
                            SeveranceDossierActionButton(title: InterfaceLanguage.text("Done"), primary: true, iconStyle: style.look.icons, action: close)
                        }
                    }
                }
            } else {
                rule
                HStack {
                    Text(selected.map { InterfaceLanguage.text($0.state.rawValue) } ?? model.channelPolicy.displayName)
                        .font(style.uiFont(size: 12.5)).foregroundStyle(selected?.state == .failed ? style.alert : style.secondary)
                    Spacer()
                    if let selected, selected.state == .pending {
                        Button(InterfaceLanguage.text("Decline")) { model.resolveApproval(selected.id, allow: false) }
                        Button(InterfaceLanguage.text(selected.allowLabel)) { model.resolveApproval(selected.id, allow: true) }
                    } else if let selected, selected.state == .waiting {
                        Button(InterfaceLanguage.text("Cancel Waiting Run")) { model.cancelWaitingRun(selected.id) }
                    }
                }
                .padding(.leading, 20)
                .padding(.trailing, 28)
                .frame(height: 50)
            }
        }
        .foregroundStyle(style.ink).background(style.onCRT ? SeveranceDossierPalette.body : style.sidebar)
        .frame(maxWidth: embedded ? .infinity : 740, maxHeight: embedded ? .infinity : 425)
        .onChange(of: model.approvals.first?.id) { _, id in
            if model.approvals.first?.state == .pending { selectedID = id }
        }
        .onExitCommand(perform: close)
    }

    private func close() { model.closeWindowOrSheet(.approvals) }
    private var rule: some View { SurfaceRule(style: style) }

    private func specification(_ label: String, value: String, icon: WorkspaceIcon) -> some View {
        LabeledContent {
            Text(verbatim: value).font(style.monoFont(size: 11.5))
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        } label: {
            HStack(spacing: 5) {
                CapsaGlyph(icon: icon, style: style.look.icons, size: 13)
                Text(label).font(style.uiFont(size: 11, weight: .medium))
            }
            .foregroundStyle(style.mist)
        }
        .padding(9)
        .workstationRegister(style, selected: false)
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
