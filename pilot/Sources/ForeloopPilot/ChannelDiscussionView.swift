import ForeloopCore
import SwiftUI

struct ChannelDiscussionView: View {
    typealias Item = ChannelStore.DiscussionItem
    let agents: [AgentProfile]
    let items: [Item]
    let style: WorkspaceStyle
    @Binding var parent: Item?
    let showOlder: (() -> Void)?
    /// Puts the typing cursor in the note below.
    let answer: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if items.isEmpty {
                WorkspaceEmpty(icon: .channel, title: "Nothing here yet", message: "Tasks, replies and handoffs will appear here.") { EmptyView() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { reader in
                    WorkspaceScroll {
                        LazyVStack(alignment: .leading, spacing: style.gaps.section) {
                            if let showOlder {
                                WorkspaceButton("Earlier activity", role: .quiet, action: showOlder).frame(maxWidth: .infinity)
                            }
                            ForEach(items) { item in
                                row(item).id(item.id)
                            }
                        }
                        .modifier(PageColumn())
                    }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: items.last?.id) { _, id in
                        if let id, items.last?.kind == .note { reader.scrollTo(id, anchor: .bottom) }
                    }
                }
            }
            if let parent {
                HStack(spacing: Gap.close) {
                    quote(parent.text.isEmpty ? title(parent) : parent.text)
                    WorkspaceIconButton(icon: .close, label: "Cancel reply", size: .small) {
                        self.parent = nil
                        InterfaceSounds.shared.play(.cancel)
                    }
                }
                .padding(.horizontal, style.gaps.group).padding(.vertical, Gap.close)
                .overlay(alignment: .top) { WorkspaceRule(.quiet) }
            }
        }
    }

    private func title(_ item: Item) -> String {
        let name = agents.first(where: { $0.id == item.agent })?.name ?? InterfaceLanguage.text("Unassigned")
        switch item.kind {
        case .task: return InterfaceLanguage.format("Task · %@", name)
        case .run: return name
        case .handoff: return InterfaceLanguage.format("Handed to %@", name)
        case .note: return InterfaceLanguage.text("You")
        }
    }

    private func quote(_ text: String) -> some View {
        Text(verbatim: text).font(style.uiFont(.text)).foregroundStyle(style.secondary)
            .lineLimit(2).padding(.leading, Gap.inside)
            .frame(maxWidth: .infinity, alignment: .leading)
            .quoteMark(style)
    }

    private func row(_ item: Item) -> some View {
        HStack(alignment: .top, spacing: Gap.inside) {
            if let agent = agents.first(where: { $0.id == item.agent }) {
                AgentPortrait(portrait: agent.displayedPortrait, style: style, size: PortraitSize.row)
            } else {
                CapsaGlyph(icon: item.kind == .note ? .pencil : .activity, size: style.glyphs.control)
                    .foregroundStyle(style.secondary)
                    .frame(width: PortraitSize.row, height: PortraitSize.row)
                    .background { style.controlOutline.strokeBorder(style.quietRule, lineWidth: LineWeight.rule) }
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Gap.close) {
                HStack(spacing: Gap.close) {
                    Text(verbatim: title(item)).font(style.uiFont(.text, weight: .semibold)).lineLimit(1)
                    if let status = item.status {
                        let state = ChannelStore.Run.State(rawValue: status)
                        WorkspaceTag(text: ChannelStore.Ticket.State(rawValue: status)?.title ?? InterfaceLanguage.text(status), icon: state?.sign.icon, alert: state == .failed)
                    }
                    Spacer(minLength: Gap.close)
                    Text(item.date, format: .dateTime.month().day().hour().minute())
                        .foregroundStyle(style.secondary).font(style.uiFont(.label)).monospacedDigit()
                    WorkspaceButton("Reply", role: .quiet, size: .small) {
                        InterfaceSounds.shared.play(.reply)
                        parent = item
                        answer()
                    }
                    .accessibilityIdentifier("reply." + item.id)
                    .padding(.trailing, -Gap.close)
                }
                .frame(height: Height.small)
                if let source = item.quote, !source.isEmpty { quote(source) }
                if !item.text.isEmpty {
                    Text(verbatim: item.text).font(style.uiFont(.text)).textSelection(.enabled)
                        .lineSpacing(style.scale.lineSpacing(.text)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .controls(about: [title(item), item.text].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}
