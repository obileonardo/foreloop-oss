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
    @Environment(\.severanceProgramSize) private var programSize
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SurfaceTitle(delivery.staged ? "Command card draft" : "Send command card", style: style)
            Text(delivery.target.label).font(style.uiFont(size: 14, weight: .semibold))
            Text(delivery.target.directory).lineLimit(2).foregroundStyle(style.secondary)
                .help(delivery.target.directory)
            ScrollView {
                Text(delivery.card.text).font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .topLeading).padding(9)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1))
            if failed {
                Text("This pane changed or its agent ended. Choose a running pane again.").foregroundStyle(style.alert)
            } else {
                Text(delivery.staged ? "Copy the draft, then paste it into this agent when ready." :
                        "Stage this text beside the agent’s prompt. You choose when to paste and submit it.")
                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
            }
            HStack {
                Button(delivery.staged ? "Close" : "Cancel", action: model.closeCommandCardReview)
                Spacer()
                if delivery.staged {
                    Button("Copy Draft") { if !model.copyCommandCardDraft() { failed = true } }
                } else {
                    Button("Stage Draft") { if !model.approveCommandCard() { failed = true } }
                        .disabled(failed)
                }
            }
        }
        .padding(14).foregroundStyle(style.ink).font(style.uiFont(size: 13))
        .frame(width: min(580, programSize?.width ?? 580), height: min(400, programSize?.height ?? 400))
        .background(style.sidebar)
        .onExitCommand(perform: model.closeCommandCardReview)
    }
}

struct CommandCardDraftBar: View {
    @ObservedObject var model: PilotModel
    let delivery: CommandCardDelivery
    let style: WorkspaceStyle

    var body: some View {
        HStack(spacing: 8) {
            Text("Command card draft").font(style.uiFont(size: 12, weight: .semibold))
            Text(delivery.card.command).font(.system(size: 12, design: .monospaced))
                .foregroundStyle(style.secondary).lineLimit(1)
            Spacer()
            Button("Review Draft") { model.showStagedCommandCard() }
            Button("Copy Draft") { _ = model.copyCommandCardDraft() }
            WorkspaceIconButton(icon: .close, label: "Dismiss command card draft", style: style, size: 24,
                                action: model.dismissCommandCardDraft)
        }
        .padding(.horizontal, 10).padding(.vertical, 5).background(style.sidebar).foregroundStyle(style.ink)
    }
}
