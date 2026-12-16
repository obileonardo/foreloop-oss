import AppKit
import ForeloopCore
import SwiftUI

struct CommandCardTarget: Identifiable, Equatable {
    let spaceID: String
    let tabID: UUID
    let id: UUID
    let processID: pid_t
    let directory: String
    let label: String
}

struct CommandCardDelivery {
    let card: CommandOutputCard
    let target: CommandCardTarget
    var staged = false
}

/// The reviewed bytes stay in Foreloop's pane-bound draft until the person chooses to copy them.
/// This also works with agents whose input treats a pasted newline as an immediate submit.
struct CommandCardReview: View {
    @ObservedObject var model: PilotModel
    let delivery: CommandCardDelivery
    let style: WorkspaceStyle
    @State private var failed = false

    var body: some View {
        SheetFrame(delivery.staged ? "Command Card Draft" : "Send Command Card", icon: .terminal, width: \.sheet, height: SheetHeight.medium,
                   onClose: model.closeCommandCardReview) {
            VStack(alignment: .leading, spacing: Gap.inside) {
                VStack(alignment: .leading, spacing: Gap.hair) {
                    SectionTitle(delivery.target.label)
                    Text(verbatim: delivery.target.directory).font(style.monoFont(.label)).foregroundStyle(style.secondary)
                        .lineLimit(1).truncationMode(.middle).help(delivery.target.directory)
                }
                WorkspaceScroll { SheetText(text: delivery.card.text, inset: true) }
                SheetNote(delivery.staged ? "Copy the draft, then paste it into this agent when ready."
                              : "Stage this text beside the agent’s prompt. You choose when to paste and submit it.")
            }
            .padding(style.gaps.group)
        } foot: {
            SheetStatus(failed ? "This pane changed or its agent ended. Choose a running pane again." : nil, alert: true)
            WorkspaceButton(delivery.staged ? "Close" : "Cancel", action: model.closeCommandCardReview)
            if delivery.staged {
                WorkspaceButton("Copy Draft", role: .primary) { if !model.copyCommandCardDraft() { failed = true } }
            } else {
                WorkspaceButton("Stage Draft", role: .primary) { if !model.approveCommandCard() { failed = true } }
                    .disabled(failed)
            }
        }
    }
}

struct CommandCardDraftBar: View {
    @ObservedObject var model: PilotModel
    let delivery: CommandCardDelivery
    let style: WorkspaceStyle

    var body: some View {
        HStack(spacing: Gap.close) {
            Text(verbatim: InterfaceLanguage.text("Command Card Draft")).font(style.uiFont(.text, weight: .medium)).lineLimit(1)
            Text(verbatim: delivery.card.command).font(style.monoFont(.label))
                .foregroundStyle(style.secondary).lineLimit(1).truncationMode(.tail).help(delivery.card.command)
            Spacer(minLength: Gap.close)
            WorkspaceButton("Review Draft", size: .small) { model.showStagedCommandCard() }
            WorkspaceButton("Copy Draft", size: .small) { _ = model.copyCommandCardDraft() }
            WorkspaceIconButton(icon: .close, label: "Dismiss command card draft", size: .small, action: model.dismissCommandCardDraft)
        }
        .padding(.horizontal, Gap.inside).frame(height: Height.bar).background(style.sidebar).foregroundStyle(style.ink)
        .overlay(alignment: .top) { WorkspaceRule() }
    }
}
